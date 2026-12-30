//! Local Hybrid Demucs stem previews. A single gain keeps mix balance intact.
use crate::{
    audio,
    config::{self, Config},
    domain::Recipe,
    edit::Preview,
    engine::Report,
    library::Library,
    local,
    models::{self, gguf, hardware, verify},
};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{env, fs, path::PathBuf, process::Command};

pub const ID: &str = "htdemucs";
const FILE: &str = "hdemucs_high_trained.pt";
const SIZE: u64 = 334_697_255;
const SHA256: &str = "a004b2790d73ffeaa535db458a1a79b539dfdbafbccc31f275d07e632ebd7816";
const STAMP: &str = ".ready-htdemucs-v1";
const RUNTIME: &str = ".demucs-cpu-v1";
const RUNTIME_SPACE: u64 = 2_000_000_000;

struct Separator {
    python: PathBuf,
    private_runtime: Option<PathBuf>,
    cpu_only: bool,
    weights: PathBuf,
    managed: Option<PathBuf>,
}

fn torch_cache() -> Option<PathBuf> {
    let torch = env::var_os("TORCH_HOME").map(PathBuf::from).or_else(|| {
        let cache = env::var_os("XDG_CACHE_HOME")
            .map(PathBuf::from)
            .or_else(|| config::home().ok().map(|h| h.join(".cache")))?;
        Some(cache.join("torch"))
    })?;
    Some(torch.join("hub/torchaudio/models").join(FILE))
}

fn configured_path(name: &str) -> Option<PathBuf> {
    let path = env::var_os(name).filter(|s| !s.is_empty())?;
    // The helper runs in a private working directory.
    Some(std::path::absolute(&path).unwrap_or_else(|_| path.into()))
}

impl Separator {
    fn new(cfg: &Config) -> Self {
        let root = cfg.managed_path(ID);
        // Never install packages into an existing ACE or user environment.
        let step = cfg.step().join(".venv");
        let (python, cpu_only, private_runtime) =
            if let Some(p) = configured_path("GEN_TRACKS_DEMUCS_PYTHON") {
                (p, true, None)
            } else if config::is_executable(&step.join("bin/python"))
                && fs::read_dir(step.join("lib"))
                    .into_iter()
                    .flatten()
                    .flatten()
                    .any(|e| {
                        e.path()
                            .join("site-packages/torchaudio/models/_hdemucs.py")
                            .is_file()
                    })
            {
                (step.join("bin/python"), false, None)
            } else {
                (root.join(".venv/bin/python"), true, Some(root.clone()))
            };
        let path = root.join(FILE);
        // Explicit overrides and Torch's shared cache are read-only inputs.
        let external = configured_path("GEN_TRACKS_DEMUCS").or_else(|| {
            torch_cache().filter(|p| {
                !path.exists() && p.metadata().is_ok_and(|m| m.is_file() && m.len() == SIZE)
            })
        });
        let (weights, managed) = match external {
            Some(path) => (path, None),
            None => (path, Some(root)),
        };
        Self {
            python,
            private_runtime,
            cpu_only,
            weights,
            managed,
        }
    }

    fn runtime_ready(&self) -> bool {
        config::is_executable(&self.python)
            && self.private_runtime.as_ref().is_none_or(|root| {
                models::owned_directory(root)
                    && !root.join(".venv").is_symlink()
                    && models::complete(&root.join(RUNTIME), ID.len() as u64)
                    && fs::read_to_string(root.join(RUNTIME)).as_deref().ok() == Some(ID)
            })
    }

    fn ready(&self) -> bool {
        if let Some(root) = &self.managed {
            let stamp = root.join(STAMP);
            models::owned_directory(root)
                && models::complete(&stamp, ID.len() as u64)
                && fs::read_to_string(&stamp).is_ok_and(|s| s == ID)
                && models::complete(&self.weights, SIZE)
                && stamp
                    .metadata()
                    .and_then(|m| m.modified())
                    .is_ok_and(|checked| {
                        self.weights
                            .metadata()
                            .and_then(|m| m.modified())
                            .is_ok_and(|t| t <= checked)
                    })
        } else {
            self.weights
                .metadata()
                .is_ok_and(|m| m.is_file() && m.len() == SIZE)
        }
    }

    fn verify(&self, progress: impl FnMut(f32) -> Result<()>) -> Result<()> {
        if let Some(root) = &self.managed {
            verify::weights(
                &root.join(STAMP),
                std::iter::once((self.weights.clone(), SIZE, SHA256)),
                progress,
            )
        } else {
            ensure!(
                verify::matches_file(&self.weights, SHA256, progress)?,
                "Hybrid Demucs SHA-256 mismatch. Check {}.",
                self.weights.display()
            );
            Ok(())
        }
    }
}

pub fn info(cfg: &Config) -> Value {
    let sep = Separator::new(cfg);
    let runtime = sep.runtime_ready();
    let weights = sep.ready();
    let ready = runtime && weights;
    let mut missing: Vec<_> = ["ffmpeg", "ffprobe"]
        .into_iter()
        .filter(|t| !config::installed(t))
        .collect();
    if !runtime {
        if sep.private_runtime.is_none() {
            missing.push("GEN_TRACKS_DEMUCS_PYTHON");
        } else if !config::is_executable(std::path::Path::new("/usr/bin/python")) {
            missing.push("python");
        }
    }
    if (!weights || !runtime) && !config::installed("curl") {
        missing.push("curl");
    }
    if !weights && sep.managed.is_none() {
        missing.push(FILE);
    }
    let part = sep.weights.with_file_name(format!("{FILE}.part"));
    let received = part
        .symlink_metadata()
        .ok()
        .filter(|m| sep.managed.is_some() && m.is_file() && m.len() < SIZE)
        .map_or(0, |m| m.len());
    let remaining = if weights { 0 } else { SIZE - received };
    let allowance = if !runtime && sep.private_runtime.is_some() {
        RUNTIME_SPACE
    } else {
        0
    };
    let location = sep.private_runtime.as_ref().unwrap_or(&sep.weights);
    let mut entry = json!({
        "id":ID,"name":"Hybrid Demucs","ready":ready,"path":sep.weights,
        "runtimeReady":runtime, "weightsReady":weights, "managed":sep.managed.is_some(),
        "cpuOnly":sep.cpu_only,"requires":missing, "weightBytes":SIZE,
        "downloadBytes":remaining,"runtimeBytes":allowance, "spaceNeeded":remaining+allowance,
        "spaceFree":crate::session::free(location), "partial":received>0 && !weights,
        "repair":!weights && sep.weights.exists(),
        "source":"https://docs.pytorch.org/audio/stable/tutorials/hybrid_demucs_tutorial.html"
    });
    hardware::describe(cfg, ID, &mut entry);
    entry["enabled"] = json!(ready && entry["compatible"] == true);
    entry
}

pub fn install(lib: &Library, report: &mut dyn FnMut(&Value) -> Result<()>) -> Result<()> {
    let cfg = lib.config()?;
    gguf::rescan();
    let sep = Separator::new(&cfg);
    cfg.validate()?;
    if sep.managed.is_none() {
        ensure!(
            sep.ready(),
            "Check the Hybrid Demucs checkpoint at {}.",
            sep.weights.display()
        );
    }
    let _lock = sep
        .managed
        .as_ref()
        .or(sep.private_runtime.as_ref())
        .map(|root| models::claim_directory(root))
        .transpose()?;
    hardware::audio_device(ID, sep.cpu_only)?;
    report(&json!({"stage":"checking","detail":"Hybrid Demucs"}))?;
    if !sep.runtime_ready() {
        let root = sep
            .private_runtime
            .as_ref()
            .context("Check the Hybrid Demucs runtime in GEN_TRACKS_DEMUCS_PYTHON.")?;
        let request = json!({"family":"htdemucs-runtime","extraBins":[],
            "runtimeBytes":RUNTIME_SPACE,"requirements":include_str!("models/demucs-requirements.txt")});
        local::script(
            &lib.dir,
            root,
            std::path::Path::new("/usr/bin/python"),
            None,
            include_str!("models/setup.py"),
            request,
            report,
        )?;
        ensure!(
            sep.runtime_ready(),
            "Hybrid Demucs runtime setup did not finish. Retry setup."
        );
    }
    let Some(root) = &sep.managed else {
        return sep.verify(|fraction| {
            let received = (f64::from(fraction) * SIZE as f64) as u64;
            report(&json!({"stage":"verify","received":received,"total":SIZE}))
        });
    };
    let request = json!({"family":ID, "extraBins":[], "file":FILE, "size":SIZE, "sha256":SHA256});
    local::script(
        &lib.dir,
        root,
        &sep.python,
        None,
        include_str!("models/setup.py"),
        request,
        report,
    )?;
    ensure!(
        models::complete(&sep.weights, SIZE),
        "Hybrid Demucs download is incomplete."
    );
    let mut stamp = tempfile::NamedTempFile::new_in(root)?;
    std::io::Write::write_all(&mut stamp, ID.as_bytes())?;
    stamp.persist(root.join(STAMP))?;
    ensure!(
        lib.config()?.models == cfg.models,
        "The models folder changed during setup. Rescan to use this installation."
    );
    Ok(())
}

fn ffmpeg(cmd: &mut Command) -> Result<()> {
    let out = cmd.output().context("Cannot start FFmpeg.")?;
    ensure!(
        out.status.success(),
        "Cannot prepare stems. {}",
        String::from_utf8_lossy(&out.stderr).trim()
    );
    Ok(())
}

pub fn prepare(
    lib: &Library,
    id: i64,
    count: u8,
    token: u64,
    report: &mut Report<'_>,
) -> Result<Preview> {
    let names: &[&str] = match count {
        2 => &["Vocals", "Accompaniment"],
        4 => &["Vocals", "Drums", "Bass", "Other"],
        _ => anyhow::bail!("Select two or four stems."),
    };
    let source = lib.track(id)?;
    ensure!(
        !source.meta.trashed && source.path.is_file(),
        "Choose an available source recording."
    );
    gguf::rescan();
    let sep = Separator::new(&lib.config()?);
    ensure!(
        sep.ready(),
        "Set up Hybrid Demucs in Separate stems or run gen-tracks models install htdemucs."
    );
    ensure!(
        sep.runtime_ready(),
        "Set up the Hybrid Demucs runtime in Separate stems or run gen-tracks models install htdemucs."
    );
    let device = hardware::audio_device(ID, sep.cpu_only)?;
    let tmp = tempfile::Builder::new()
        .prefix(".stems-")
        .tempdir_in(&lib.dir)?;
    let dir = tmp.path();
    report("loading", 0.)?;
    let mix = dir.join("mix.pcm");
    ffmpeg(
        Command::new("ffmpeg")
            .args([
                "-v",
                "error",
                "-nostdin",
                "-n",
                "-protocol_whitelist",
                "file,pipe",
                "-i",
            ])
            .arg(&source.path)
            .args([
                "-vn", "-map", "0:a:0", "-ar", "44100", "-ac", "2", "-f", "f32le",
            ])
            .arg(&mix),
    )?;
    let size = mix.metadata()?.len();
    ensure!(size > 0, "No audio found in this recording.");
    sep.verify(|fraction| report("verify", 0.01 + 0.03 * fraction))?;
    let lock = if device.backend == "CUDA" {
        local::gpu_lock(lib)?
    } else {
        None
    };
    let device = if lock.is_none() {
        hardware::audio_device(ID, true)?
    } else {
        device
    };
    let result = local::script(
        &lib.dir,
        dir,
        &sep.python,
        Some(crate::process::memory::Profile::new(ID).with_device(&device)),
        include_str!("stems_worker.py"),
        json!({
            "weights":sep.weights, "dir":dir,"gpu":lock.is_some(),"count":count
        }),
        &mut |v| local::forward(v, report),
    )?;
    drop(lock);
    let gain = result["gain"]
        .as_f64()
        .filter(|v| *v > 0. && *v <= 1.)
        .context("Invalid separator output.")?;
    let mut parts = Vec::new();
    for (i, name) in names.iter().enumerate() {
        report("encoding", 0.86 + 0.13 * i as f32 / count as f32)?;
        let role = name.to_lowercase();
        let path = dir.join(format!("{role}.pcm"));
        let flac = dir.join(format!("{role}.flac"));
        ensure!(path.metadata()?.len() == size, "Incomplete {role} stem.");
        ffmpeg(
            Command::new("ffmpeg")
                .args([
                    "-v", "error", "-nostdin", "-n", "-f", "f32le", "-ar", "44100", "-ac", "2",
                    "-i",
                ])
                .arg(&path)
                .args([
                    "-af",
                    &format!("volume={gain}"),
                    "-c:a",
                    "flac",
                    "-sample_fmt",
                    "s32",
                    "-bits_per_raw_sample",
                    "24",
                ])
                .arg(&flac),
        )?;
        std::fs::remove_file(path)?;
        let mut t = audio::inspect(&flac)?;
        t.source = "stem".into();
        t.stem = Some(role);
        t.stem_gain = Some(gain);
        t.wave = audio::waveform(&t)?;
        t.meta = source.meta.clone();
        t.meta.favorite = false;
        t.meta.rating = 0;
        t.meta.review.clear();
        t.meta.cues.clear();
        t.meta.title = format!(
            "{} · {name}",
            source.meta.title.chars().take(145).collect::<String>()
        );
        t.recipe = Recipe {
            title: t.meta.title.clone(),
            genre: t.meta.genre.clone(),
            key: t.meta.key.clone(),
            bpm: t.meta.bpm,
            parent: Some(id),
            model: String::new(),
            seconds: (t.duration.round() as u32).clamp(10, 600),
            ..Default::default()
        };
        parts.push(t);
    }
    std::fs::remove_file(mix)?;
    report("encoding", 1.)?;
    Ok(Preview {
        token,
        parts,
        _temp: tmp,
    })
}
