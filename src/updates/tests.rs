use super::*;
use ring::{
    rand::SystemRandom,
    signature::{Ed25519KeyPair, KeyPair},
};

fn installation(root: &Path) -> Result<Install> {
    let dir = root.join("state");
    private_dir(&dir)?;
    let target = root.join("gen-tracks");
    fs::write(&target, b"installed version")?;
    Ok(Install { target, dir })
}

fn keypair() -> Ed25519KeyPair {
    let pair = Ed25519KeyPair::generate_pkcs8(&SystemRandom::new()).unwrap();
    Ed25519KeyPair::from_pkcs8(pair.as_ref()).unwrap()
}

fn metadata(bytes: &[u8]) -> Value {
    let hash: String = digest::digest(&digest::SHA256, bytes)
        .as_ref()
        .iter()
        .map(|n| format!("{n:02x}"))
        .collect();
    json!({"schema":1,"version":VERSION,"repository":REPO,
        "build":build()+1,"tag":format!("v{VERSION}-build.{}",build()+1),
        "binary":{"name":ASSET,"size":bytes.len(),"sha256":hash}})
}

fn signed(install: &Install, pair: &Ed25519KeyPair, bytes: &[u8]) -> Result<()> {
    let raw = serde_json::to_vec(&metadata(bytes))?;
    let sig = pair.sign(&raw);
    let meta = Manifest::verify(&raw, sig.as_ref(), pair.public_key().as_ref())?;
    install.stage(&meta, &raw, sig.as_ref(), bytes)
}

#[test]
fn requires_pinned_signer_exact_origin_and_numeric_version() -> Result<()> {
    let pair = keypair();
    let payload = metadata(b"data");
    let raw = serde_json::to_vec(&payload)?;
    let sig = pair.sign(&raw);
    let key = pair.public_key().as_ref();
    assert!(Manifest::verify(&raw, sig.as_ref(), &publisher()?).is_err());
    assert!(Manifest::verify(b"{}", sig.as_ref(), key).is_err());
    assert!(Manifest::verify(&raw, sig.as_ref(), key)?.newer()?);
    for patch in [
        json!({"repository":"elsewhere/app"}),
        json!({"tag":"nightly"}),
        json!({"schema":5}),
        json!({"build":0}),
        json!({"version":"1.0"}),
        json!({"binary":{"name":"../updater","size":4,"sha256":"a".repeat(64)}}),
    ] {
        let mut other = payload.clone();
        other
            .as_object_mut()
            .unwrap()
            .extend(patch.as_object().unwrap().clone());
        let bytes = serde_json::to_vec(&other)?;
        assert!(Manifest::verify(&bytes, pair.sign(&bytes).as_ref(), key).is_err());
    }
    let mut pinned: Manifest = serde_json::from_value(payload)?;
    pinned.build = build();
    assert!(!pinned.newer()?);
    pinned.version = "0.1.0".into();
    pinned.build = u64::MAX;
    assert!(!pinned.newer()?);
    assert!(version("0.12.0")? > version("0.9.1")?);
    for bad in ["0.1", "1.02.0", "1.2.3-rc", "1.2.3.4", "1.1.8/../../"] {
        assert!(version(bad).is_err());
    }
    Ok(())
}

#[test]
fn interrupted_download_and_tampered_stage_leave_the_current_installation_intact() -> Result<()> {
    let temp = tempfile::tempdir()?;
    let app = installation(temp.path())?;
    let pair = keypair();
    let session = app.lock("session.lock")?;
    let meta: Manifest = serde_json::from_value(metadata(b"original"))?;
    assert!(app.stage(&meta, b"", b"", b"ori").is_err());
    assert!(!app.pending().exists());
    for artifact in [ASSET, MANIFEST, SIGNATURE] {
        signed(&app, &pair, b"original")?;
        fs::write(app.pending().join(artifact), b"modified")?;
        assert!(
            app.try_activate(&session, pair.public_key().as_ref())
                .is_err()
        );
        assert!(!app.pending().exists());
        assert_eq!(app.status()["reason"], "invalid");
        assert_eq!(fs::read(&app.target)?, b"installed version");
    }
    signed(&app, &pair, b"#!/bin/sh\nexit 1\n")?;
    assert!(
        app.try_activate(&session, pair.public_key().as_ref())
            .is_err()
    );
    assert_eq!(app.status()["reason"], "incompatible");
    assert_eq!(fs::read(&app.target)?, b"installed version");
    Ok(())
}

#[test]
fn waits_for_last_desktop_and_keeps_a_recovery_copy() -> Result<()> {
    let temp = tempfile::tempdir()?;
    let app = installation(temp.path())?;
    let pair = keypair();
    let key = pair.public_key().as_ref();
    let payload =
        format!("#!/bin/sh\n[ \"$1\" = --version ] || exit 2\necho 'gen-tracks {VERSION}'\n");
    signed(&app, &pair, payload.as_bytes())?;
    let reader = app.lock("session.lock")?;
    reader.lock_shared()?;
    let session = app.lock("session.lock")?;
    assert!(!app.try_activate(&session, key)?);
    assert!(app.pending().exists());
    reader.unlock()?;
    let writer = app.lock("check.lock")?;
    writer.lock()?;
    assert!(!app.try_activate(&session, key)?);
    assert!(app.request(Request::Disable).is_err());
    writer.unlock()?;
    assert!(app.try_activate(&session, key)?);
    assert_eq!(fs::read_to_string(&app.target)?, payload);
    assert_eq!(
        fs::read(app.target.with_file_name(".gen-tracks.previous"))?,
        b"installed version"
    );
    assert!(!app.pending().exists());
    Ok(())
}

#[test]
fn manual_restart_waits_for_an_idle_install_and_protects_its_download() -> Result<()> {
    let temp = tempfile::tempdir()?;
    let app = installation(temp.path())?;
    let pair = keypair();
    let key = pair.public_key().as_ref();
    let session = app.lock("session.lock")?;
    session.lock_shared()?;
    assert!(app.reserve_restart(&session, key).is_err());
    signed(&app, &pair, b"staged")?;
    let peer = app.lock("session.lock")?;
    peer.lock_shared()?;
    assert!(app.reserve_restart(&session, key).is_err());
    peer.unlock()?;
    let other = app.lock("session.lock")?;
    assert!(other.try_lock().is_err());
    let writer = app.lock("check.lock")?;
    writer.lock()?;
    assert!(app.reserve_restart(&session, key).is_err());
    writer.unlock()?;
    fs::remove_file(app.pending().join(ASSET))?;
    assert!(app.pending_meta(key).is_err());
    assert!(app.reserve_restart(&session, key).is_err());
    fs::write(app.pending().join(ASSET), b"bad length")?;
    assert!(app.pending_meta(key).is_err());
    assert!(app.reserve_restart(&session, key).is_err());
    signed(&app, &pair, b"staged")?;
    assert!(app.reserve_restart(&session, &publisher()?).is_err());
    let restart = app.reserve_restart(&session, key)?;
    assert_eq!(restart.target, app.target);
    assert!(other.try_lock_shared().is_err());
    assert!(app.request(Request::Discard).is_err());
    assert_eq!(fs::read(&app.target)?, b"installed version");
    drop(restart);
    session.unlock()?;
    assert!(app.request(Request::Discard).is_ok());
    Ok(())
}

#[test]
fn opting_out_also_removes_the_pending_download() -> Result<()> {
    let temp = tempfile::tempdir()?;
    let app = installation(temp.path())?;
    signed(&app, &keypair(), b"sample")?;
    assert_eq!(app.request(Request::Disable)?["automatic"], false);
    assert_eq!(app.request(Request::Status)?["automatic"], false);
    assert!(!app.pending().exists());
    assert_eq!(app.request(Request::Enable)?["automatic"], true);
    Ok(())
}

fn beta_metadata(bytes: &[u8]) -> Value {
    let mut meta = metadata(bytes);
    meta["channel"] = json!("beta");
    meta["commit"] = json!("a123456789".repeat(4));
    meta["tag"] = json!(format!("v{VERSION}-beta.{}+ga123456", build() + 1));
    meta
}

#[test]
fn signed_channel_build_and_commit_must_match_the_beta_tag() -> Result<()> {
    let pair = keypair();
    let key = pair.public_key().as_ref();
    let check = |meta: &Value| -> Result<Manifest> {
        let raw = serde_json::to_vec(meta)?;
        Manifest::verify(&raw, pair.sign(&raw).as_ref(), key)
    };
    let meta = beta_metadata(b"data");
    assert_eq!(check(&meta)?.channel, Channel::Beta);
    assert_eq!(check(&metadata(b"data"))?.channel, Channel::Stable);
    for patch in [
        json!({"channel":"stable"}),
        json!({"channel":"nightly"}),
        json!({"commit":"a123456"}),
        json!({"commit":"b".repeat(40)}),
        json!({"build":build()+2}),
        json!({"tag":metadata(b"data")["tag"]}),
    ] {
        let mut bad = meta.clone();
        bad.as_object_mut()
            .unwrap()
            .extend(patch.as_object().unwrap().clone());
        assert!(check(&bad).is_err());
    }
    let mut no_opt_in = meta.clone();
    no_opt_in.as_object_mut().unwrap().remove("channel");
    assert!(check(&no_opt_in).is_err());
    Ok(())
}

#[test]
fn switching_channels_is_local_locked_and_does_not_enable_automatic_updates() -> Result<()> {
    let temp = tempfile::tempdir()?;
    let app = installation(temp.path())?;
    let pair = keypair();
    let beta: Request = serde_json::from_value(json!({"channel":{"name":"beta"}}))?;
    assert_eq!(app.status()["channel"], "stable");
    assert_eq!(
        app.status()["installedChannel"],
        json!(Channel::installed())
    );
    app.request(Request::Disable)?;
    signed(&app, &pair, b"stable")?;
    fs::write(app.dir.join("checked"), b"")?;
    fs::write(app.dir.join("failed"), br#""invalid""#)?;
    let lock = app.lock("check.lock")?;
    lock.lock()?;
    assert!(app.request(beta).is_err());
    assert!(app.pending().exists());
    lock.unlock()?;
    let status = app.request(beta)?;
    assert_eq!(status["channel"], "beta");
    assert_eq!(status["phase"], "idle");
    assert_eq!(status["automatic"], false);
    assert!(status.get("checked").is_none());
    assert!(!app.pending().exists());
    signed(&app, &pair, b"new stable")?;
    app.request(beta)?;
    assert!(app.pending().exists());
    app.request(Request::Channel {
        name: Channel::Stable,
    })?;
    assert!(!app.pending().exists());
    assert!(!app.automatic());
    fs::write(app.dir.join("channel"), b"anything else")?;
    assert_eq!(app.status()["channel"], "stable");
    Ok(())
}

#[test]
fn beta_requires_consent_when_staging_restarting_and_activating() -> Result<()> {
    let temp = tempfile::tempdir()?;
    let app = installation(temp.path())?;
    let pair = keypair();
    let key = pair.public_key().as_ref();
    let beta = Request::Channel {
        name: Channel::Beta,
    };
    let payload = format!(
        "#!/bin/sh\necho 'gen-tracks {VERSION}-beta.{}+ga123456'\n",
        build() + 1
    );
    let raw = serde_json::to_vec(&beta_metadata(payload.as_bytes()))?;
    let sig = pair.sign(&raw);
    let meta = Manifest::verify(&raw, sig.as_ref(), key)?;
    let stage = || app.stage(&meta, &raw, sig.as_ref(), payload.as_bytes());
    assert!(stage().is_err());
    app.request(beta)?;
    stage()?;
    let session = app.lock("session.lock")?;
    // Even if a stale download survives a lost preference, it cannot be run.
    fs::remove_file(app.dir.join("channel"))?;
    assert!(app.reserve_restart(&session, key).is_err());
    assert!(app.try_activate(&session, key).is_err());
    assert_eq!(fs::read(&app.target)?, b"installed version");
    app.request(beta)?;
    stage()?;
    assert!(app.try_activate(&session, key)?);
    assert_eq!(fs::read_to_string(&app.target)?, payload);
    Ok(())
}
