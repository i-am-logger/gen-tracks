//! Updates belong to the user installation, never to a music library.
//! Downloads are staged as untrusted data. Only a later, idle launch can
//! activate a signed build, after checking the bytes a second time.
mod channel;
mod github;
pub use channel::Channel;
#[cfg(test)]
mod tests;

use crate::config;
use anyhow::{Context, Result, ensure};
use base64::{Engine, engine::general_purpose::STANDARD};
use ring::{digest, signature};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    env, fmt,
    fs::{self, File},
    io::{Read, Write},
    os::unix::{
        fs::{DirBuilderExt, MetadataExt, PermissionsExt},
        process::CommandExt,
    },
    path::{Path, PathBuf},
    process::{Command, Stdio},
};
use tempfile::tempdir_in;

const REPO: &str = "marcho78/gen-tracks";
const VERSION: &str = env!("CARGO_PKG_VERSION");
const ASSET: &str = "gen-tracks-linux-x86_64";
const MANIFEST: &str = "release.json";
const SIGNATURE: &str = "release.sig";
const MAX_BYTES: usize = 96 * 1024 * 1024;
const PUBLIC_KEY: &str = include_str!("../../share/update-signing.pub");

fn build() -> u64 {
    option_env!("GEN_TRACKS_BUILD")
        .and_then(|s| s.parse().ok())
        .unwrap_or_default()
}

#[derive(Clone, Copy, Debug, Default, Deserialize, clap::Subcommand, PartialEq)]
#[serde(rename_all = "camelCase")]
pub enum Request {
    /// Show the installed version and any staged update without connecting.
    Status,
    /// Verify the latest release metadata without downloading the application.
    Check,
    /// Verify and stage the latest release for the next desktop launch.
    #[default]
    Download,
    /// Follow stable builds only or opt into beta builds. Does not contact GitHub.
    Channel {
        #[arg(value_enum)]
        name: Channel,
    },
    /// Automatically check for signed releases on desktop launch.
    Enable,
    /// Stop automatic checks and remove any pending update.
    Disable,
    /// Delete the pending download, keeping the installed version.
    Discard,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
enum Issue {
    Login,
    Network,
    Invalid,
    Busy,
    Unsupported,
    Incompatible,
    Storage,
}
impl fmt::Display for Issue {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::Login => {
                "GitHub declined the release request. Try again later. Public updates need no login."
            }
            Self::Network => "Cannot reach the Gen Tracks release service.",
            Self::Invalid => "Update failed signature or integrity verification.",
            Self::Busy => "An update check is already in progress.",
            Self::Unsupported => {
                "Only a user installation at ~/.local/bin/gen-tracks can update itself."
            }
            Self::Incompatible => "The new build cannot run with the installed system libraries.",
            Self::Storage => "Could not save updates in your home directory.",
        })
    }
}
impl std::error::Error for Issue {}

#[derive(Deserialize)]
struct Manifest {
    schema: u32,
    repository: String,
    version: String,
    build: u64,
    tag: String,
    // Manifests from before channel selection were always stable.
    #[serde(default)]
    channel: Channel,
    #[serde(default)]
    commit: String,
    binary: Binary,
}
#[derive(Deserialize)]
struct Binary {
    name: String,
    size: usize,
    sha256: String,
}

fn version(s: &str) -> Result<[u32; 3]> {
    let mut numbers = [0; 3];
    let mut parts = s.split('.');
    for n in &mut numbers {
        let part = parts.next().context(Issue::Invalid)?;
        *n = part.parse().context(Issue::Invalid)?;
        ensure!(part == n.to_string(), Issue::Invalid);
    }
    ensure!(parts.next().is_none(), Issue::Invalid);
    Ok(numbers)
}

fn publisher() -> Result<Vec<u8>> {
    let der = STANDARD.decode(PUBLIC_KEY.lines().nth(1).context(Issue::Invalid)?)?;
    // RFC 8410 SubjectPublicKeyInfo for an Ed25519 public key.
    let bytes = der
        .strip_prefix(&[0x30, 0x2a, 0x30, 5, 6, 3, 0x2b, 0x65, 0x70, 3, 0x21, 0])
        .context(Issue::Invalid)?;
    ensure!(bytes.len() == 32, Issue::Invalid);
    Ok(bytes.to_vec())
}

impl Manifest {
    fn verify(raw: &[u8], sig: &[u8], key: &[u8]) -> Result<Self> {
        signature::UnparsedPublicKey::new(&signature::ED25519, key)
            .verify(raw, sig)
            .map_err(|_| Issue::Invalid)?;
        let meta: Self = serde_json::from_slice(raw).context(Issue::Invalid)?;
        version(&meta.version)?;
        ensure!(
            meta.schema == 1
                && meta.repository == REPO
                && meta.build > 0
                && meta.tag == meta.channel.tag(&meta.version, meta.build, &meta.commit)?
                && meta.binary.name == ASSET
                && (1..=MAX_BYTES).contains(&meta.binary.size)
                && meta.binary.sha256.len() == 64
                && meta.binary.sha256.bytes().all(|b| b.is_ascii_hexdigit()),
            Issue::Invalid
        );
        Ok(meta)
    }
    fn display_version(&self) -> &str {
        match self.channel {
            Channel::Stable => &self.version,
            Channel::Beta => &self.tag[1..],
        }
    }
    fn newer(&self) -> Result<bool> {
        Ok((version(&self.version)?, self.build) > (version(VERSION)?, build()))
    }
    fn check(&self, bytes: &[u8]) -> Result<()> {
        let hash = digest::digest(&digest::SHA256, bytes);
        let hex: String = hash.as_ref().iter().map(|v| format!("{v:02x}")).collect();
        ensure!(
            self.binary.size == bytes.len() && self.binary.sha256 == hex,
            Issue::Invalid
        );
        Ok(())
    }
}

fn identity() -> Value {
    json!({"version":VERSION, "build":build(), "installedChannel":Channel::installed(),
        "installedTag":channel::installed_tag(), "commit":channel::COMMIT})
}

struct Install {
    target: PathBuf,
    dir: PathBuf,
}

// Keep the checked download in place while the GUI saves its draft and joins
// workers. Both locks close on exec. Normal startup rechecks the signature,
// hash and compatibility before it can replace the installed binary.
pub(crate) struct Restart {
    target: PathBuf,
    _check: CheckLock,
}

// A concurrently spawned worker can briefly inherit this descriptor before
// exec. Release the lock explicitly so the next check can start immediately.
struct CheckLock(File);
impl Drop for CheckLock {
    fn drop(&mut self) {
        let _ = self.0.unlock();
    }
}

impl Restart {
    pub(crate) fn prepare(session: &File) -> Result<Self> {
        Install::detect()?.reserve_restart(session, &publisher()?)
    }

    pub(crate) fn reopen(self) -> Result<()> {
        // Do not replay an initial file-open request on a manual restart.
        Err(Command::new(self.target).arg("open").exec()).context("Could not reopen Gen Tracks")
    }
}

fn private_dir(path: &Path) -> Result<()> {
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(path)?;
    let meta = path.symlink_metadata()?;
    ensure!(
        meta.is_dir()
            && meta.uid() == rustix::process::geteuid().as_raw()
            && meta.mode() & 0o022 == 0,
        Issue::Storage
    );
    Ok(())
}

fn read(path: &Path, limit: usize) -> Result<Vec<u8>> {
    let meta = path.symlink_metadata()?;
    ensure!(meta.is_file() && meta.len() <= limit as u64, Issue::Invalid);
    let mut data = Vec::new();
    File::open(path)?
        .take(limit as u64 + 1)
        .read_to_end(&mut data)?;
    ensure!(data.len() <= limit, Issue::Invalid);
    Ok(data)
}

fn save(path: &Path, bytes: &[u8]) -> Result<()> {
    let mut file = File::create_new(path)?;
    file.write_all(bytes)?;
    file.sync_all()?;
    Ok(())
}

impl Install {
    fn detect() -> Result<Self> {
        ensure!(
            cfg!(all(target_os = "linux", target_arch = "x86_64"))
                && !rustix::process::geteuid().is_root()
                && env::var_os("OMARCHY_LOOK_SCREENSHOT").is_none()
                && env::var_os("GEN_TRACKS_NO_UPDATES").is_none(),
            Issue::Unsupported
        );
        let home = config::home()?.canonicalize()?;
        let target = home.join(".local/bin/gen-tracks");
        ensure!(env::current_exe()? == target, Issue::Unsupported);
        let meta = target.symlink_metadata()?;
        let running = fs::metadata("/proc/self/exe")?;
        ensure!(
            meta.is_file()
                && meta.uid() == rustix::process::geteuid().as_raw()
                && meta.dev() == running.dev()
                && meta.ino() == running.ino()
                && meta.mode() & 0o6022 == 0,
            Issue::Unsupported
        );
        private_dir(target.parent().unwrap())?;
        let dir = home.join(".local/state/gen-tracks/updates");
        private_dir(&dir)?;
        Ok(Self { target, dir })
    }
    fn lock(&self, name: &str) -> Result<File> {
        Ok(File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(self.dir.join(name))?)
    }
    fn pending(&self) -> PathBuf {
        self.dir.join("pending")
    }
    fn discard(&self) -> Result<()> {
        if self.pending().try_exists()? {
            fs::remove_dir_all(self.pending())?
        }
        Ok(())
    }
    fn automatic(&self) -> bool {
        matches!(self.dir.join("disabled").try_exists(), Ok(false))
    }
    fn channel(&self) -> Channel {
        // An absent, damaged or unreadable preference never opts a user in.
        match read(&self.dir.join("channel"), 16).as_deref() {
            Ok(b"beta\n") => Channel::Beta,
            _ => Channel::Stable,
        }
    }
    fn select_channel(&self, channel: Channel) -> Result<()> {
        if self.channel() == channel {
            return Ok(());
        }
        let mut file = tempfile::NamedTempFile::new_in(&self.dir)?;
        file.write_all(match channel {
            Channel::Stable => b"stable\n",
            Channel::Beta => b"beta\n",
        })?;
        file.as_file().sync_all()?;
        self.discard()?;
        for name in ["checked", "failed"] {
            let path = self.dir.join(name);
            if path.try_exists()? {
                fs::remove_file(path)?;
            }
        }
        file.persist(self.dir.join("channel"))?;
        File::open(&self.dir)?.sync_all()?;
        Ok(())
    }
    fn pending_meta(&self, key: &[u8]) -> Result<Manifest> {
        let meta = Manifest::verify(
            &read(&self.pending().join(MANIFEST), 8192)?,
            &read(&self.pending().join(SIGNATURE), 64)?,
            key,
        )?;
        // Restart and startup independently recheck the user's current choice.
        ensure!(self.channel().accepts(meta.channel), Issue::Invalid);
        // A missing or truncated package must not offer a restart or
        // suppress a replacement download. Activation rechecks the hash.
        let file = self
            .pending()
            .join(ASSET)
            .symlink_metadata()
            .context(Issue::Invalid)?;
        ensure!(
            file.is_file() && file.len() == meta.binary.size as u64,
            Issue::Invalid
        );
        Ok(meta)
    }
    fn status(&self) -> Value {
        let mut result = identity();
        result["managed"] = json!(true);
        result["automatic"] = json!(self.automatic());
        result["channel"] = json!(self.channel());
        result["phase"] = json!("idle");
        if let Ok(time) = self
            .dir
            .join("checked")
            .metadata()
            .and_then(|m| m.modified())
            && let Ok(t) = time.duration_since(std::time::UNIX_EPOCH)
        {
            result["checked"] = json!(t.as_millis() as i64);
        }
        if let Ok(meta) = publisher().and_then(|k| self.pending_meta(&k))
            && meta.newer().unwrap_or(false)
        {
            result["phase"] = json!("ready");
            result["latest"] = json!(meta.tag);
        } else if let Ok(reason) = read(&self.dir.join("failed"), 64)
            && let Ok(reason) = serde_json::from_slice::<String>(&reason)
        {
            result["phase"] = json!("error");
            result["reason"] = json!(reason);
        }
        result
    }
    fn stage(&self, meta: &Manifest, raw: &[u8], sig: &[u8], data: &[u8]) -> Result<()> {
        ensure!(self.channel().accepts(meta.channel), Issue::Invalid);
        meta.check(data)?;
        let stage = tempdir_in(&self.dir)?;
        save(&stage.path().join(ASSET), data)?;
        save(&stage.path().join(MANIFEST), raw)?;
        save(&stage.path().join(SIGNATURE), sig)?;
        self.discard()?;
        fs::rename(stage.path(), self.pending())?;
        File::open(&self.dir)?.sync_all()?;
        Ok(())
    }
    fn request(&self, request: Request) -> Result<Value> {
        self.request_with_progress(request, &mut |_, _| {})
    }
    fn request_with_progress(
        &self,
        request: Request,
        progress: &mut dyn FnMut(&str, usize),
    ) -> Result<Value> {
        if request == Request::Status {
            return Ok(self.status());
        }
        let lock = self.lock("check.lock")?;
        lock.try_lock().context(Issue::Busy)?;
        let _check = CheckLock(lock);
        match request {
            Request::Channel { name } => {
                self.select_channel(name)?;
                return Ok(self.status());
            }
            Request::Enable => {
                let path = self.dir.join("disabled");
                if path.try_exists()? {
                    fs::remove_file(path)?
                }
            }
            Request::Disable => {
                File::create(self.dir.join("disabled"))?.sync_all()?;
                self.discard()?;
            }
            Request::Discard => self.discard()?,
            Request::Download | Request::Check => {
                let channel = self.channel();
                let github = github::Github::latest(channel)?;
                let raw = github.asset(MANIFEST, 8192, &mut |_| {})?;
                let sig = github.asset(SIGNATURE, 64, &mut |_| {})?;
                let key = publisher()?;
                let meta = Manifest::verify(&raw, &sig, &key)?;
                ensure!(
                    channel.accepts(meta.channel)
                        && meta.channel == github.release.channel()
                        && meta.tag == github.release.tag_name,
                    Issue::Invalid
                );
                let newer = meta.newer()?;
                let staged = self.pending_meta(&key).ok();
                let already = if let Some(p) = staged {
                    (version(&p.version)?, p.build) >= (version(&meta.version)?, meta.build)
                } else {
                    false
                };
                if newer && !already && request == Request::Download {
                    // Announce only authenticated versions. A download is never
                    // ready until all bytes have been verified and saved.
                    progress(&meta.tag, 0);
                    let mut last = 0;
                    let bytes = github.asset(ASSET, MAX_BYTES, &mut |received| {
                        let percent = (received * 100 / meta.binary.size).min(99);
                        if percent > last {
                            last = percent;
                            progress(&meta.tag, percent);
                        }
                    })?;
                    self.stage(&meta, &raw, &sig, &bytes)?;
                }
                File::create(self.dir.join("checked"))?;
                let _ = fs::remove_file(self.dir.join("failed"));
                let mut result = self.status();
                if result["phase"] != "ready" {
                    result["phase"] = json!(if newer { "available" } else { "current" });
                    result["latest"] = json!(meta.tag);
                }
                return Ok(result);
            }
            Request::Status => unreachable!(),
        }
        let _ = fs::remove_file(self.dir.join("failed"));
        Ok(self.status())
    }
    fn reserve_restart(&self, session: &File, key: &[u8]) -> Result<Restart> {
        let check = self.lock("check.lock")?;
        check.try_lock().context(Issue::Busy)?;
        let check = CheckLock(check);
        ensure!(self.pending_meta(key)?.newer()?, Issue::Invalid);
        if session.try_lock().is_err() {
            // A failed shared-to-exclusive conversion can lose our read lock.
            session.lock_shared()?;
            return Err(Issue::Busy.into());
        }
        Ok(Restart {
            target: self.target.clone(),
            _check: check,
        })
    }
    fn try_activate(&self, session: &File, key: &[u8]) -> Result<bool> {
        if !self.pending().try_exists()? || session.try_lock().is_err() {
            return Ok(false);
        }
        let lock = self.lock("check.lock")?;
        if lock.try_lock().is_err() {
            return Ok(false);
        }
        let _check = CheckLock(lock);
        let result = self.activate(key);
        let _ = self.discard();
        if let Err(err) = &result {
            let issue = err.downcast_ref::<Issue>().unwrap_or(&Issue::Storage);
            let _ = fs::write(self.dir.join("failed"), json!(issue).to_string());
        }
        result
    }
    // All files below are local and fixed-name. A downloaded manifest can
    // never choose an executable, a destination, or a command-line argument.
    fn activate(&self, key: &[u8]) -> Result<bool> {
        let meta = self.pending_meta(key)?;
        if !meta.newer()? {
            return Ok(false);
        }
        let data = read(&self.pending().join(ASSET), MAX_BYTES)?;
        meta.check(&data)?;
        let bin = self.target.parent().unwrap();
        let stage = tempdir_in(bin)?;
        let next = stage.path().join("gen-tracks");
        save(&next, &data)?;
        fs::set_permissions(&next, fs::Permissions::from_mode(0o755))?;
        // Catch missing Qt / FFmpeg sonames before replacing a working app.
        let probe = Command::new(&next)
            .arg("--version")
            .stdin(Stdio::null())
            .output()
            .context(Issue::Incompatible)?;
        ensure!(
            probe.status.success()
                && String::from_utf8_lossy(&probe.stdout).trim()
                    == format!("gen-tracks {}", meta.display_version()),
            Issue::Incompatible
        );
        let old = stage.path().join("previous");
        fs::hard_link(&self.target, &old)?;
        fs::rename(old, bin.join(".gen-tracks.previous"))?;
        fs::rename(next, &self.target)?;
        Ok(true)
    }
}

pub fn status() -> Value {
    match Install::detect() {
        Ok(install) => install.status(),
        Err(_) => {
            let mut result = identity();
            result["phase"] = json!("unsupported");
            result["managed"] = json!(false);
            result["automatic"] = json!(false);
            result
        }
    }
}

pub fn command(request: Request) -> Result<Value> {
    if request == Request::Status {
        return Ok(status());
    }
    Install::detect()?.request(request)
}

pub fn response(request: Request, mut download: impl FnMut(&str, usize)) -> Value {
    let mut latest = None;
    let result = if request == Request::Download {
        Install::detect().and_then(|app| {
            app.request_with_progress(request, &mut |tag, percent| {
                if percent == 0 {
                    latest = Some(tag.to_owned());
                }
                download(tag, percent);
            })
        })
    } else {
        command(request)
    };
    result.unwrap_or_else(|err| {
        let mut state = status();
        // A failed transfer can be retried from the same sidebar notice.
        if let Some(tag) = latest {
            state["latest"] = json!(tag);
        }
        state["phase"] = json!("error");
        state["reason"] = json!(err.downcast_ref::<Issue>().unwrap_or(&Issue::Storage));
        state
    })
}

// Do not block audio startup or exit on a network operation. All desktop
// instances share this lock, including ones still finishing background jobs.
pub fn launch() -> Option<File> {
    let install = Install::detect().ok()?;
    let session = install.lock("session.lock").ok()?;
    match publisher().and_then(|key| install.try_activate(&session, &key)) {
        Ok(true) => {
            let err = Command::new(&install.target)
                .args(env::args_os().skip(1))
                .exec();
            let _ = fs::rename(
                install.target.with_file_name(".gen-tracks.previous"),
                &install.target,
            );
            eprintln!("Gen Tracks: failed to start update: {err}");
        }
        Ok(false) => {}
        Err(err) => eprintln!("Gen Tracks: previous version kept: {err}"),
    }
    session.lock_shared().ok()?;
    Some(session)
}
