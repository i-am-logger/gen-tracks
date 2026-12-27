//! Local Hybrid Demucs stem previews. A single gain keeps mix balance intact.
use crate::{
    audio,
    config::{self, Config},
    domain::Recipe,
    edit::Preview,
    engine::Report,
    library::Library,
    local,
};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{env, path::PathBuf, process::Command};

fn weights() -> Result<PathBuf> {
    if let Some(path) = env::var_os("GEN_TRACKS_DEMUCS") {
        return Ok(path.into());
    }
    let cache = env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .unwrap_or(config::home()?.join(".cache"));
    let torch = env::var_os("TORCH_HOME")
        .map(PathBuf::from)
        .unwrap_or(cache.join("torch"));
    Ok(torch.join("hub/torchaudio/models/hdemucs_high_trained.pt"))
}

pub fn info(cfg: &Config) -> Value {
    let path = weights().unwrap_or_default();
    json!({"ready":path.is_file() && config::is_executable(&cfg.step().join(".venv/bin/python")),"path":path})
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
    let weights = weights()?;
    ensure!(
        weights.is_file(),
        "Add the TorchAudio Hybrid Demucs checkpoint at {}.",
        weights.display()
    );
    let tmp = tempfile::Builder::new()
        .prefix(".stems-")
        .tempdir_in(&lib.dir)?;
    let dir = tmp.path();
    report("loading", 0.01)?;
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
    let lock = local::gpu_lock(lib)?;
    let result = local::run(
        lib,
        &lib.config()?.step(),
        crate::process::memory::Profile::new("htdemucs"),
        include_str!("stems_worker.py"),
        json!({
            "weights":weights,"dir":dir,"gpu":lock.is_some(),"count":count
        }),
        report,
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
