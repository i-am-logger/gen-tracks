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
    drop(reader);
    let writer = app.lock("check.lock")?;
    writer.lock()?;
    assert!(!app.try_activate(&session, key)?);
    assert!(app.request(Request::Disable).is_err());
    drop(writer);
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
    drop(peer);
    let other = app.lock("session.lock")?;
    assert!(other.try_lock().is_err());
    let writer = app.lock("check.lock")?;
    writer.lock()?;
    assert!(app.reserve_restart(&session, key).is_err());
    drop(writer);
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
    drop(session);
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
