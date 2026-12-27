//! Immutable local catalog. The UI and CLI send identifiers, never commands,
//! download URLs, model revisions or paths relative to the managed directory.
pub mod minimax;
use crate::{
    config::{Config, installed, is_executable},
    domain::{MODELS, model_name},
    library::Library,
    local,
};
use anyhow::{Context, Result, ensure};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    fs::{self, File},
    io::Write,
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::{Path, PathBuf},
    sync::LazyLock,
};

const OWNER: &str = "gen-tracks-v1\n";
const MANAGED: &str = "Gen-Tracks";
const RUNTIME: &str = ".runtime-v1";

#[derive(Deserialize, serde::Serialize)]
struct Group {
    repo: String,
    rev: String,
    prefix: String,
    #[serde(default)]
    remote: String,
    files: BTreeMap<String, (u64, String)>,
}

// Image models share one versioned Vulkan runtime. They must never become
// music recipes, even when both catalogs are visible in the same window.
pub const ARTWORK_MODELS: [(&str, &str); 2] =
    [("flux", "FLUX.2 klein 4B"), ("qwen-image", "Qwen-Image Q4")];

pub fn is_artwork(id: &str) -> bool {
    ARTWORK_MODELS.iter().any(|m| m.0 == id)
}

#[derive(Deserialize, serde::Serialize)]
struct ImageEngine {
    version: String,
    url: String,
    size: u64,
    sha256: String,
    files: BTreeMap<String, (u64, String)>,
}

static IMAGE_ENGINE: LazyLock<ImageEngine> = LazyLock::new(|| {
    serde_json::from_str(include_str!("artwork-engine.json")).expect("invalid image engine catalog")
});

pub fn image_engine(root: &Path) -> PathBuf {
    root.join("engine").join(&IMAGE_ENGINE.version)
}

pub fn image_weights(id: &str, root: &Path) -> Result<[PathBuf; 3]> {
    ensure!(is_artwork(id), "Choose FLUX or Qwen-Image for cover art.");
    // Order is diffusion model, text encoder, decoder.
    files(id, root)
        .map(|(path, _)| path)
        .collect::<Vec<_>>()
        .try_into()
        .map_err(|_| anyhow::anyhow!("Incomplete artwork catalog."))
}

fn runtime_ready(root: &Path) -> bool {
    let marker = root.join(RUNTIME);
    let bin = image_engine(root);
    if !complete(&marker, 64)
        || fs::read_to_string(&marker).ok().as_deref() != Some(&IMAGE_ENGINE.sha256)
        || !is_executable(&bin.join("sd-cli"))
        || root.join("engine").is_symlink()
        || bin.is_symlink()
    {
        return false;
    }
    let Ok(checked) = marker.metadata().and_then(|m| m.modified()) else {
        return false;
    };
    IMAGE_ENGINE.files.iter().all(|(name, (size, _))| {
        bin.join(name).symlink_metadata().is_ok_and(|m| {
            m.is_file() && m.len() == *size && m.modified().is_ok_and(|t| t <= checked)
        })
    })
}

static CATALOG: LazyLock<BTreeMap<String, Group>> = LazyLock::new(|| {
    serde_json::from_str(include_str!("catalog.json")).expect("invalid embedded catalog")
});

pub fn is_minimax(id: &str) -> bool {
    matches!(id, "minimax" | "minimax-gguf")
}

fn family(id: &str) -> &'static str {
    match id {
        "flux" | "qwen-image" => "artwork",
        "flash" => "ace-flash",
        "minimax" => "minimax",
        "minimax-gguf" => "minimax-gguf",
        _ => "ace-step",
    }
}

fn groups(id: &str) -> impl Iterator<Item = &'static Group> {
    let names: &[&str] = match id {
        "flux" => &["flux", "flux-text", "flux-vae"],
        "qwen-image" => &["qwen-image", "qwen-text", "qwen-vae"],
        "minimax" => &["int8", "w4a8"],
        "minimax-gguf" => &["gguf"],
        "flash" => &["flash"],
        "turbo" => &["step", "small", "turbo"],
        "sft" => &["step", "small", "sft"],
        "xl-turbo" => &["step", "large", "xl-turbo"],
        "xl-sft" => &["step", "large", "xl-sft"],
        _ => &[],
    };
    names.iter().map(|key| &CATALOG[*key])
}

fn files(id: &str, root: &Path) -> impl Iterator<Item = (PathBuf, u64)> {
    groups(id).flat_map(move |group| {
        let base = root.join(&group.prefix);
        group
            .files
            .iter()
            .map(move |(name, (bytes, _))| (base.join(name), *bytes))
    })
}

fn complete(path: &Path, size: u64) -> bool {
    path.symlink_metadata()
        .is_ok_and(|m| m.is_file() && m.len() == size)
}

fn required(id: &str) -> Vec<&'static str> {
    if is_artwork(id) {
        return vec!["ffmpeg", "python3", "curl"];
    }
    let mut tools = vec!["ffmpeg", "ffprobe", "python3", "curl", "git", "nvidia-smi"];
    if id == "minimax-gguf" {
        tools.extend(["cmake", "c++", "make", "nvcc"]);
    } else if id == "flash" {
        tools.extend(["cargo", "cc"]);
    }
    tools
}

// Graphical sessions may have a shorter PATH than interactive shells.
// Extend only the installer process, using the same check as the setup dialog.
fn tools(id: &str) -> (Vec<&'static str>, Vec<PathBuf>) {
    let mut missing = Vec::new();
    let mut extra_bins = Vec::new();
    for tool in required(id).into_iter().filter(|t| !installed(t)) {
        let fallback = match tool {
            "cargo" => std::env::var_os("CARGO_HOME")
                .map(PathBuf::from)
                .or_else(|| crate::config::home().ok().map(|p| p.join(".cargo")))
                .map(|p| p.join("bin")),
            "nvcc" => Some(PathBuf::from("/opt/cuda/bin")),
            _ => None,
        };
        if let Some(bin) = fallback.filter(|p| p.is_absolute() && is_executable(&p.join(tool))) {
            extra_bins.push(bin);
        } else {
            missing.push(tool);
        }
    }
    (missing, extra_bins)
}

fn ready_file(id: &str) -> String {
    format!(".ready-{id}-v1")
}

// Match only documented locations. A size match is a candidate, not proof.
// The installer checks the SHA-256 before publishing a private copy.
fn hub_cache() -> Option<PathBuf> {
    use std::env::var_os;
    if let Some(dir) = var_os("HF_HUB_CACHE").or_else(|| var_os("HUGGINGFACE_HUB_CACHE")) {
        return Some(dir.into());
    }
    let home = var_os("HF_HOME").map(PathBuf::from).or_else(|| {
        var_os("XDG_CACHE_HOME")
            .map(PathBuf::from)
            .or_else(|| crate::config::home().ok().map(|p| p.join(".cache")))
            .map(|p| p.join("huggingface"))
    })?;
    Some(home.join("hub"))
}

fn runtime_allowance(id: &str) -> u64 {
    if is_artwork(id) {
        IMAGE_ENGINE.size + IMAGE_ENGINE.files.values().map(|f| f.0).sum::<u64>()
    } else if id == "minimax-gguf" {
        3_000_000_000
    } else {
        12_000_000_000
    }
}

impl Config {
    fn cached_weights(&self, id: &str) -> BTreeMap<PathBuf, PathBuf> {
        let mut found = BTreeMap::new();
        let hub = hub_cache().filter(|p| p.is_absolute() && p.is_dir());
        let local: Vec<_> = match id {
            "flux" | "qwen-image" => vec![
                self.models.join("sd.cpp"),
                self.models.join("ACE-Music-V1-Flash/models/sd.cpp"),
                self.models.join("Gen-Tracks/ace-flash/models/sd.cpp"),
                self.models.clone(),
            ],
            "minimax" => vec![
                self.models.join("MiniMax-Music3"),
                self.models.join("ComfyUI/models"),
                self.models.clone(),
            ],
            "minimax-gguf" => vec![
                self.models.join("MiniMax-Music3-GGUF"),
                self.models.join("MiniMax-Music3"),
                self.models.clone(),
            ],
            "flash" => vec![self.models.join("ACE-Music-V1-Flash/models")],
            _ => vec![self.models.join("ACE-Step-1.5/checkpoints")],
        };
        for group in groups(id) {
            let repository = hub
                .as_ref()
                .map(|h| h.join(format!("models--{}", group.repo.replace('/', "--"))));
            for (name, (size, sha)) in &group.files {
                let path = Path::new(&group.prefix).join(name);
                let relative = path.iter().skip(1).collect::<PathBuf>();
                let mut candidates = local.iter().map(|p| p.join(&relative)).collect::<Vec<_>>();
                if let Some(repo) = &repository {
                    candidates.push(repo.join("blobs").join(sha));
                    candidates.push(
                        repo.join("snapshots")
                            .join(&group.rev)
                            .join(&group.remote)
                            .join(name),
                    );
                }
                if let Some(file) = candidates
                    .into_iter()
                    .find(|p| p.metadata().is_ok_and(|m| m.is_file() && m.len() == *size))
                {
                    found.insert(path, file);
                }
            }
        }
        found
    }

    pub fn managed(&self, id: &str) -> PathBuf {
        self.models.join(MANAGED).join(family(id))
    }

    pub fn model_path(&self, id: &str) -> PathBuf {
        if is_minimax(id) || is_artwork(id) {
            return self.managed(id);
        }
        let existing = self.models.join(if id == "flash" {
            "ACE-Music-V1-Flash"
        } else {
            "ACE-Step-1.5"
        });
        if self.check_ace(id, &existing).is_ok() || !self.managed(id).is_dir() {
            existing
        } else {
            self.managed(id)
        }
    }

    pub fn require_enabled(&self, id: &str) -> Result<()> {
        ensure!(
            !self.disabled.contains(id),
            "{} is off. Enable it in Local models.",
            model_name(id)
        );
        Ok(())
    }

    pub fn available(&self, id: &str) -> Result<()> {
        if let Some(m) = crate::cloud::model(id) {
            return crate::cloud::check_support(m);
        }
        ensure!(
            is_artwork(id) || MODELS.iter().any(|m| m.0 == id),
            "Unknown model."
        );
        ensure!(
            installed("ffmpeg") && (is_artwork(id) || installed("ffprobe")),
            "Install FFmpeg and ffprobe to process media."
        );
        let root = self.model_path(id);
        if root == self.managed(id) {
            let stamp = root.join(ready_file(id));
            ensure!(
                complete(&stamp, id.len() as u64 + 1)
                    && fs::read_to_string(&stamp)?.trim() == id
                    && complete(&root.join(RUNTIME), if is_artwork(id) { 64 } else { 40 }),
                "Set up {} in Local models.",
                model_name(id)
            );
            self.verify_managed(id, &root, Some(stamp.metadata()?.modified()?))
        } else {
            self.check_ace(id, &root)
        }
    }

    fn verify_managed(
        &self,
        id: &str,
        root: &Path,
        verified: Option<std::time::SystemTime>,
    ) -> Result<()> {
        ensure!(
            fs::read_to_string(root.join(".gen-tracks")).as_deref().ok() == Some(OWNER),
            "Unrecognized model directory."
        );
        for (path, bytes) in files(id, root) {
            ensure!(
                complete(&path, bytes),
                "Missing or incomplete file at {}",
                path.display()
            );
            // A full hash pass over tens of gigabytes would block every
            // refresh. Recheck changed files in the background installer.
            if let Some(last_check) = verified {
                ensure!(
                    path.metadata()?.modified()? <= last_check,
                    "File changed since setup. Check it in Local models. {}",
                    path.display()
                );
            }
        }
        match id {
            "flux" | "qwen-image" => {
                ensure!(
                    !root.join("sd.cpp").is_symlink() && runtime_ready(root),
                    "The artwork engine needs repair. Check it in Local models."
                );
            }
            "minimax" => {
                ensure!(
                    is_executable(&root.join(".venv/bin/python"))
                        && root
                            .join("ui/comfy_extras/nodes_minimax_music.py")
                            .is_file()
                        && root.join("ui/comfy/ldm/minimax_music/ar.py").is_file(),
                    "The MiniMax Python runtime needs repair."
                );
            }
            "minimax-gguf" => {
                ensure!(
                    installed("python3")
                        && root.join(".cache-types-v1").is_file()
                        && is_executable(&root.join("build-mm/mm-synth")),
                    "The MiniMax GGUF runner needs repair."
                );
            }
            _ => self.check_ace(id, root)?,
        }
        Ok(())
    }

    pub fn model_info(&self, id: &str, name: &str) -> Value {
        let root = self.managed(id);
        let reason = self
            .available(id)
            .err()
            .map(|e| e.to_string())
            .unwrap_or_default();
        let ready = reason.is_empty();
        let mut total: u64 = 0;
        let mut remaining: u64 = 0;
        let cached = if ready {
            BTreeMap::new()
        } else {
            self.cached_weights(id)
        };
        let mut reuse: u64 = 0;
        let repair = !ready && root.join(ready_file(id)).exists();
        let mut partial = repair;
        for (path, bytes) in files(id, &root) {
            total += bytes;
            if !ready && !complete(&path, bytes) {
                let part = path.with_file_name(format!(
                    "{}.part",
                    path.file_name().unwrap().to_string_lossy()
                ));
                let received = part.metadata().map_or(0, |m| m.len().min(bytes));
                if cached.contains_key(path.strip_prefix(&root).unwrap()) {
                    reuse += bytes;
                } else {
                    remaining += bytes - received;
                }
                partial |= received > 0;
            }
        }
        let engine_missing = is_artwork(id) && !ready && !runtime_ready(&root);
        let extra = if !engine_missing && (ready || root.join(RUNTIME).is_file()) {
            0
        } else {
            runtime_allowance(id)
        };
        let missing_tools = if ready { Vec::new() } else { tools(id).0 };
        let source = match id {
            "flux" => "https://huggingface.co/black-forest-labs/FLUX.2-klein-4B",
            "qwen-image" => "https://huggingface.co/Qwen/Qwen-Image",
            "minimax" | "minimax-gguf" => {
                "https://huggingface.co/MiniMaxAI/MiniMax-Music3/blob/main/LICENSE"
            }
            "flash" => "https://huggingface.co/ACE-Music/ACE-Music-V1-Flash",
            _ => "https://huggingface.co/ACE-Music/Ace-Step1.5",
        };
        let mut info = json!({"id":id, "name":name, "ready":ready, "enabled":ready && !self.disabled.contains(id),
            "reason":reason, "managed":self.model_path(id)==root,
            "weightBytes":total, "downloadBytes":remaining, "cachedBytes":reuse, "partial":partial&&!ready, "repair":repair,
            "spaceNeeded":remaining+reuse+extra, "spaceFree":crate::session::free(&root),
            "requires":missing_tools,"source":source, "path":if ready {self.model_path(id)} else {root}});
        if is_artwork(id) {
            info["artwork"] = json!(true);
            info["runtimeBytes"] = json!(if engine_missing { IMAGE_ENGINE.size } else { 0 });
            info["steps"] = json!(crate::pictures::steps(id));
            info["width"] = json!(1024);
            info["height"] = json!(1024);
        } else {
            info["min"] = json!(10);
            info["max"] = json!(if is_minimax(id) { 300 } else { 600 });
            info["reference"] = json!(family(id) == "ace-step");
        }
        info
    }
}

fn private_dir(path: &Path) -> Result<()> {
    ensure!(
        !path.is_symlink(),
        "Choose a model directory without redirected subfolders."
    );
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(path)
        .with_context(|| format!("Cannot create {}", path.display()))
}

pub(crate) fn owned_directory(root: &Path) -> bool {
    let marker = root.join(".gen-tracks");
    !root.is_symlink()
        && marker
            .symlink_metadata()
            .is_ok_and(|m| m.is_file() && m.len() == OWNER.len() as u64)
        && fs::read_to_string(marker).as_deref().ok() == Some(OWNER)
}

pub(crate) fn claim_directory(root: &Path) -> Result<File> {
    let base = root.parent().context("Missing models directory")?;
    private_dir(base)?;
    let lock = File::options()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .custom_flags(libc::O_NOFOLLOW)
        .mode(0o600)
        .open(base.join(".setup.lock"))?;
    lock.try_lock()
        .context("Another model installation is running.")?;
    private_dir(root)?;
    let marker = root.join(".gen-tracks");
    if fs::read_dir(root)?.next().is_none() {
        File::options()
            .create_new(true)
            .write(true)
            .mode(0o600)
            .open(&marker)?
            .write_all(OWNER.as_bytes())?;
    }
    ensure!(
        owned_directory(root),
        "This folder contains other files. Choose a different model directory. {}",
        root.display()
    );
    Ok(lock)
}

impl Library {
    pub fn enable_model(&self, id: &str, enabled: bool) -> Result<()> {
        ensure!(
            is_artwork(id) || MODELS.iter().any(|m| m.0 == id),
            "Unknown local model."
        );
        if enabled {
            self.config()?.available(id)?;
        }
        let tx = self.db.unchecked_transaction()?;
        self.set(&format!("local.disabled.{id}"), &!enabled)?;
        if !enabled && is_artwork(id) {
            self.db
                .execute("DELETE FROM cover_queue WHERE model=?1", [id])?;
            let mut prefs = self.artwork_preferences()?;
            if prefs.model == id && prefs.automatic {
                prefs.automatic = false;
                self.set("cover.defaults", &prefs)?;
            }
        }
        tx.commit()?;
        Ok(())
    }

    pub fn install_model(
        &self,
        id: &str,
        report: &mut dyn FnMut(&Value) -> Result<()>,
    ) -> Result<()> {
        ensure!(
            is_artwork(id) || MODELS.iter().any(|m| m.0 == id),
            "Unknown local model."
        );
        let cfg = self.config()?;
        if cfg.available(id).is_ok() {
            return self.enable_model(id, true);
        }
        cfg.validate()?;
        let (missing, extra_bins) = tools(id);
        ensure!(
            missing.is_empty(),
            "Install the following first — {}.",
            missing.join(", ")
        );
        let project = cfg.managed(id);
        let _lock = claim_directory(&project)?;
        report(&json!({"stage":"checking","detail":model_name(id)}))?;
        let request = json!({
            "family":family(id),"id":id, "groups":groups(id).collect::<Vec<_>>(),
            "extraBins":extra_bins,
            "cached":cfg.cached_weights(id), "runtimeBytes":runtime_allowance(id),
            "imageEngine":is_artwork(id).then_some(&*IMAGE_ENGINE),
            "requirements":if id == "minimax" { include_str!("minimax-requirements.txt") } else { "" },
            "probe":if id == "minimax" { include_str!("minimax.py") } else { "" }
        });
        local::script(
            &self.dir,
            &project,
            Path::new("python3"),
            None,
            include_str!("setup.py"),
            request,
            report,
        )?;
        cfg.verify_managed(id, &project, None)?;
        let mut ready = tempfile::NamedTempFile::new_in(&project)?;
        writeln!(ready, "{id}")?;
        ready.persist(project.join(ready_file(id)))?;
        ensure!(
            self.config()?.models == cfg.models,
            "The models folder changed during setup. Rescan to use this installation."
        );
        self.enable_model(id, true)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;
    #[test]
    fn every_public_model_has_pinned_non_overlapping_files() {
        for (id, _) in MODELS.into_iter().chain(ARTWORK_MODELS) {
            let mut paths = std::collections::HashSet::new();
            for group in groups(id) {
                assert_eq!(group.rev.len(), 40);
                assert!(group.rev.bytes().all(|c| c.is_ascii_hexdigit()));
                assert_eq!(group.repo.split('/').count(), 2);
                for (file, (size, sha)) in &group.files {
                    let path = Path::new(&group.prefix).join(file);
                    assert!(!path.is_absolute());
                    assert!(
                        path.components()
                            .all(|p| matches!(p, std::path::Component::Normal(_)))
                    );
                    assert!(paths.insert(path));
                    assert!(*size > 0);
                    assert_eq!(sha.len(), 64);
                    assert!(sha.bytes().all(|c| c.is_ascii_hexdigit()));
                }
            }
            assert!(!paths.is_empty());
        }
        assert_eq!(
            files("minimax", Path::new("")).map(|f| f.1).sum::<u64>(),
            8_627_184_576
        );
        assert_eq!(
            files("minimax-gguf", Path::new(""))
                .map(|f| f.1)
                .sum::<u64>(),
            8_760_577_408
        );
    }

    #[test]
    fn setup_owns_only_its_directory_and_locks_the_model_root() -> Result<()> {
        let temp = tempfile::tempdir()?;
        let first = temp.path().join("one");
        let second = temp.path().join("two");
        let lock = claim_directory(&first)?;
        assert!(claim_directory(&second).is_err());
        drop(lock);
        let _ = claim_directory(&first)?;
        fs::create_dir(&second)?;
        fs::write(second.join("other"), "mine")?;
        assert!(claim_directory(&second).is_err());
        assert_eq!(fs::read_to_string(second.join("other"))?, "mine");
        let link = temp.path().join("link");
        symlink(&first, &link)?;
        assert!(claim_directory(&link).is_err());
        Ok(())
    }
}
