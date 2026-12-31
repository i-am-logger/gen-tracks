//! Managed, short-lived voice engines. Only catalogue IDs can select a runtime.
use super::{Host, Kind, Project, Report};
use crate::{
    audio,
    config::{Config, is_executable},
    library::Library,
    local,
    models::{self, gguf, hardware, verify},
    process::memory::Profile,
};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
    sync::LazyLock,
};

struct Engine {
    id: &'static str,
    name: &'static str,
    voices: &'static [&'static str],
    requirements: &'static str,
    allowance: u64,
}

const ENGINES: &[Engine] = &[
    Engine {
        id: "kokoro",
        name: "Kokoro",
        voices: &[
            "af_heart",
            "am_michael",
            "bf_emma",
            "af_bella",
            "af_sarah",
            "af_nicole",
            "af_sky",
            "af_jessica",
            "af_nova",
            "am_adam",
            "am_echo",
            "am_eric",
            "am_liam",
            "am_onyx",
            "am_puck",
            "bf_alice",
            "bf_isabella",
            "bf_lily",
            "bm_daniel",
            "bm_fable",
            "bm_george",
            "bm_lewis",
            "ef_dora",
            "em_alex",
            "ff_siwis",
            "if_sara",
            "im_nicola",
            "pf_dora",
            "pm_alex",
        ],
        requirements: include_str!("kokoro-requirements.txt"),
        allowance: 650_000_000,
    },
    Engine {
        id: "qwen",
        name: "Qwen3-TTS · 0.6B",
        voices: &[
            "ryan", "aiden", "vivian", "serena", "uncle_fu", "dylan", "eric", "sohee", "ono_anna",
        ],
        requirements: include_str!("qwen-requirements.txt"),
        allowance: 11_000_000_000,
    },
    Engine {
        id: "chatterbox",
        name: "Chatterbox Turbo",
        voices: &["default", "ember", "harbor"],
        requirements: include_str!("chatterbox-requirements.txt"),
        allowance: 11_000_000_000,
    },
];

type Weights = BTreeMap<String, (String, u64, String)>;
static FILES: LazyLock<BTreeMap<String, Weights>> =
    LazyLock::new(|| serde_json::from_str(include_str!("voices.json")).expect("voice catalog"));

fn engine(id: &str) -> Result<&'static Engine> {
    ENGINES
        .iter()
        .find(|e| e.id == id)
        .context("Choose Kokoro, Qwen3-TTS or Chatterbox.")
}
fn root(cfg: &Config, e: &Engine) -> PathBuf {
    cfg.managed_path("speech").join(e.id)
}

fn ready(cfg: &Config, e: &Engine) -> bool {
    let p = root(cfg, e);
    let marker = p.join(".voice-v1");
    let Ok(checked) = marker.symlink_metadata().and_then(|m| m.modified()) else {
        return false;
    };
    models::owned_directory(&p)
        && !marker.is_symlink()
        && !p.join(".venv").is_symlink()
        && !p.join("weights").is_symlink()
        && fs::read_to_string(marker).is_ok_and(|v| v == e.id)
        && is_executable(&p.join(".venv/bin/python"))
        && FILES[e.id].iter().all(|(name, (_, bytes, _))| {
            p.join("weights")
                .join(name)
                .symlink_metadata()
                .is_ok_and(|m| {
                    m.is_file() && m.len() == *bytes && m.modified().is_ok_and(|t| t <= checked)
                })
        })
}

fn cached(e: &Engine, dir: &Path) -> BTreeMap<String, PathBuf> {
    let cache = models::model_cache("speech")
        .map(|root| root.join(e.id))
        .filter(|p| p != dir && models::owned_directory(p));
    let hub = models::hub_cache().filter(|p| p.is_absolute() && p.is_dir());
    FILES[e.id]
        .iter()
        .filter_map(|(name, (url, bytes, sha))| {
            let mut candidates = Vec::new();
            if let Some(root) = &cache {
                candidates.push(root.join("weights").join(name));
            }
            if let Some(root) = &hub
                && let Some((repo, rest)) = url
                    .strip_prefix("https://huggingface.co/")
                    .and_then(|path| path.split_once("/resolve/"))
            {
                let repo = root.join(format!("models--{}", repo.replace('/', "--")));
                candidates.push(repo.join("blobs").join(sha));
                candidates.push(repo.join("snapshots").join(rest));
            }
            candidates
                .into_iter()
                .find(|p| p.metadata().is_ok_and(|m| m.is_file() && m.len() == *bytes))
                .map(|p| (name.clone(), p))
        })
        .collect()
}

fn runtime_bytes(e: &Engine, cpu: bool) -> u64 {
    if cpu && e.id != "kokoro" {
        3_000_000_000
    } else {
        e.allowance
    }
}

pub fn known(id: &str) -> bool {
    engine(id).is_ok()
}

fn entry(cfg: &Config, e: &Engine) -> Value {
    let files = &FILES[e.id];
    let bytes = files.values().map(|item| item.1).sum::<u64>();
    let installed = ready(cfg, e);
    let path = root(cfg, e);
    let missing: Vec<_> = ["python3", "curl", "ffmpeg", "ffprobe"]
        .into_iter()
        .filter(|tool| (!installed || tool.starts_with("ff")) && !crate::config::installed(tool))
        .collect();
    let cached = if installed {
        BTreeMap::new()
    } else {
        cached(e, &path)
    };
    let mut reuse = 0;
    let mut download = 0;
    let mut partial = false;
    if !installed {
        let weights = path.join("weights");
        for (name, (_, size, _)) in files {
            let file = weights.join(name);
            if file
                .symlink_metadata()
                .is_ok_and(|m| m.is_file() && m.len() == *size)
            {
                continue;
            }
            if cached.contains_key(name) {
                reuse += size;
                continue;
            }
            let part = weights.join(format!("{name}.part"));
            let received = part
                .symlink_metadata()
                .ok()
                .filter(|m| m.is_file())
                .map_or(0, |m| m.len().min(*size));
            download += size - received;
            partial |= received > 0;
        }
    }
    let mut entry = json!({
        "id": e.id, "name": e.name, "voices": e.voices, "ready": installed,
        "bytes": bytes, "path": path, "weightBytes": bytes, "cachedBytes": reuse,
        "downloadBytes": download, "partial": partial, "bundled": false,
        "repair": !installed && path.join(".voice-v1").is_file(),
        "spaceFree": crate::session::free(&path), "requires": missing,
        "cpuOnly": e.id == "kokoro" || (installed && path.join(".cpu-only").is_file())
    });
    hardware::describe(cfg, e.id, &mut entry);
    let cuda = hardware::cuda_runtime(e.id);
    let upgrade = installed && entry["cpuOnly"] == true && cuda;
    let allowance = runtime_bytes(e, !cuda);
    entry["cudaUpgrade"] = json!(upgrade);
    entry["setupBackend"] = json!(if cuda { "CUDA" } else { "CPU" });
    entry["enabled"] = json!(installed && entry["compatible"] == true);
    entry["runtimeBytes"] = json!(if installed && !upgrade { 0 } else { allowance });
    entry["space"] = json!(bytes + allowance);
    entry["spaceNeeded"] = json!(if installed && !upgrade {
        0
    } else {
        download + reuse + allowance
    });
    entry
}

pub fn entries(cfg: &Config) -> impl Iterator<Item = Value> + '_ {
    ENGINES.iter().map(|engine| entry(cfg, engine))
}

pub fn catalog(cfg: &Config) -> Value {
    Value::Array(entries(cfg).collect())
}
pub fn validate(host: &Host) -> Result<()> {
    let e = engine(&host.engine)?;
    ensure!(
        e.voices.contains(&host.voice.as_str()),
        "Choose a voice for {}.",
        host.name
    );
    ensure!(
        (0.75..=1.35).contains(&host.speed),
        "Choose a voice speed between 0.75 and 1.35."
    );
    Ok(())
}
pub fn install(lib: &Library, id: &str, report: &mut Report<'_>) -> Result<()> {
    let e = engine(id)?;
    let cfg = lib.config()?;
    cfg.validate()?;
    gguf::rescan();
    let cpu = !hardware::cuda_runtime(id);
    let dir = root(&cfg, e);
    if ready(&cfg, e) && (cpu || !dir.join(".cpu-only").is_file()) {
        return Ok(());
    }
    ensure!(
        !cfg.models.join("Gen-Tracks").is_symlink() && !cfg.managed_path("speech").is_symlink(),
        "Choose a trusted models directory."
    );
    let _lock = crate::models::claim_directory(&dir)?;
    let request = json!({"family":"speech","id":id,"extraBins":[],"files":FILES[id],
        "runtimeBytes":runtime_bytes(e, cpu),"cpu":cpu, "cached":cached(e, &dir), "requirements":e.requirements});
    local::script(
        &lib.dir,
        &dir,
        Path::new("/usr/bin/python"),
        None,
        include_str!("../models/setup.py"),
        request,
        &mut |v| {
            let progress = match v["stage"].as_str() {
                Some("dependencies") => 0.02,
                Some("weights" | "verify" | "checking") => {
                    0.18 + 0.81 * v["received"].as_f64().unwrap_or_default()
                        / v["total"].as_f64().unwrap_or(1.).max(1.)
                }
                _ => 0.,
            };
            report(v["stage"].as_str().unwrap_or_default(), progress as f32)
        },
    )?;
    ensure!(
        ready(&cfg, e),
        "Voice installation is incomplete. Retry setup."
    );
    Ok(())
}

fn available(cfg: &Config, id: &str) -> Result<&'static Engine> {
    let e = engine(id)?;
    ensure!(
        ready(cfg, e),
        "Install {} in Speech engines before using this voice.",
        e.name
    );
    Ok(e)
}
pub fn file(folder: &Path, index: usize) -> PathBuf {
    folder.join(format!("voice-{index:03}.wav"))
}

pub fn synthesize(
    lib: &Library,
    project: &Project,
    dir: &Path,
    report: &mut Report<'_>,
) -> Result<Vec<Option<u32>>> {
    let cfg = lib.config()?;
    let mut seeds = vec![None; project.segments.len()];
    let mut groups: BTreeMap<&str, Vec<Value>> = BTreeMap::new();
    let mut refs = BTreeMap::new();
    for (i, s) in project.segments.iter().enumerate() {
        if !matches!(s.kind, Kind::Talk | Kind::Station) {
            continue;
        }
        let host = &project.hosts[s.host - 1];
        let e = available(&cfg, &host.engine)?;
        if e.id != "kokoro" {
            seeds[i] = Some(match project.seed {
                Some(n) => n,
                None => crate::domain::random_seed()?,
            });
        }
        if e.id == "chatterbox" && host.voice != "default" {
            available(&cfg, "kokoro")
                .context("The extra Chatterbox voices use synthetic Kokoro samples.")?;
            refs.insert(
                host.voice.as_str(),
                dir.join(format!("seed-{}.wav", host.voice)),
            );
        }
        groups
            .entry(e.id)
            .or_default()
            .push(json!({"text":s.text,"voice":host.voice,"out":file(dir,i),"seed":seeds[i]}));
    }
    if groups.is_empty() {
        return Ok(seeds);
    }
    let _lock = local::gpu_lock(lib)?
        .context("Another model is rendering. Wait for it to finish or pause the queue.")?;
    // Create fixed, original synthetic speaker prompts locally. Never condition on
    // a user's recordings, references, music or the voices of real people.
    for (name, out) in &refs {
        let seed = if *name == "ember" {
            "af_heart"
        } else {
            "am_michael"
        };
        groups.entry("kokoro").or_default().push(json!({"voice":seed,"out":out,"text":
            "The studio windows look out across the harbor. Light is just starting to reach the water, and today we have a story about the people who work along its edge."}));
    }
    let total = groups.values().map(Vec::len).sum::<usize>() as f32;
    let mut done = 0.;
    for e in ENGINES {
        let Some(lines) = groups.remove(e.id) else {
            continue;
        };
        let p = root(&cfg, e);
        gguf::rescan();
        let device = hardware::audio_device(e.id, project.cpu || p.join(".cpu-only").is_file())?;
        let cpu = device.backend == "CPU";
        let files = FILES[e.id]
            .iter()
            .map(|(name, (_, size, sha))| (p.join("weights").join(name), *size, sha.as_str()));
        verify::weights(&p.join(".voice-v1"), files, |f| {
            report("verify", (done + 0.05 * f * lines.len() as f32) / total)
        })?;
        let mut job = json!({"lines":lines,"engine":e.id,"cpu":cpu});
        if e.id == "chatterbox" {
            job["condition"] = json!(refs);
        }
        let result = local::script(
            &lib.dir,
            &p,
            &p.join(".venv/bin/python"),
            Some(Profile::new(e.id).with_device(&device)),
            include_str!("speech.py"),
            job,
            &mut |v| {
                let pos = v["progress"].as_f64().unwrap_or_default() as f32;
                report(
                    v["stage"].as_str().unwrap_or_default(),
                    (done + (0.05 + 0.95 * pos) * lines.len() as f32) / total,
                )
            },
        )?;
        ensure!(
            result["clips"] == lines.len(),
            "The voice engine stopped before finishing."
        );
        done += lines.len() as f32;
    }
    Ok(seeds)
}

pub fn sample(
    lib: &Library,
    host: &Host,
    text: &str,
    cpu: bool,
    seed: Option<u32>,
    report: &mut Report<'_>,
) -> Result<(crate::domain::Track, tempfile::TempDir)> {
    validate(host)?;
    ensure!(
        !text.trim().is_empty() && text.chars().count() <= 320,
        "Choose a short voice sample."
    );
    let temp = tempfile::Builder::new()
        .prefix(".voice-")
        .tempdir_in(&lib.dir)?;
    let project = Project {
        hosts: vec![host.clone()],
        segments: vec![super::Segment {
            host: 1,
            text: text.to_owned(),
            ..Default::default()
        }],
        cpu,
        seed,
        ..Default::default()
    };
    let seeds = synthesize(lib, &project, temp.path(), report)?;
    let path = temp.path().join("preview.flac");
    super::mix::normalize_voice(lib, &file(temp.path(), 0), &path, host.speed, report)?;
    let mut track = audio::inspect(&path)?;
    track.source = "voice".into();
    track.meta.title = text
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .take(60)
        .collect();
    track.meta.artist = host.name.trim().into();
    track.meta.genre = "Voice-over".into();
    track.meta.kind = "speech".into();
    track.meta.cover = audio::cover_for("Speech", &host.name);
    track.recipe.model = host.engine.clone();
    track.recipe.seed = seeds[0];
    track.recipe.same_seed = seeds[0].is_some() && seed.is_some();
    track.recipe.lyrics = text.into();
    track.recipe.prompt = format!("{} · {} · {}×", host.name, host.voice, host.speed);
    track.recipe.instrumental = false;
    track.recipe.genre.clone_from(&track.meta.genre);
    track.recipe.seconds = track.duration.ceil() as u32;
    track.wave = audio::waveform(&track)?;
    Ok((track, temp))
}

// Save the exact audition, including the randomly chosen seed. The UI
// supplies a take token, never a source filename or a destination path.
pub(super) fn save(
    lib: &Library,
    take: &super::Preview,
    title: &str,
    playlist: Option<i64>,
) -> Result<Value> {
    use crate::library::{checked_name, store_new, update_members};
    let title = checked_name(title)?;
    let mut track = take
        .parts
        .first()
        .filter(|t| {
            take.parts.len() == 1
                && t.source == "voice"
                && t.meta.kind == "speech"
                && t.path == take._temp.path().join("preview.flac")
        })
        .context("Choose a generated voice preview first.")?
        .clone();
    let dir = lib.config()?.music.join("Voice-overs");
    fs::create_dir_all(&dir)?;
    let mut copy = tempfile::NamedTempFile::new_in(&dir)?;
    std::io::copy(&mut fs::File::open(&track.path)?, copy.as_file_mut())?;
    copy.as_file().sync_all()?;
    track.added = crate::domain::now();
    track.meta.title = title.into();
    track.recipe.title = title.into();
    let file = audio::safe_name(title);
    let tx = lib.db.unchecked_transaction()?;
    // Same titles are valid, including two different takes of one line.
    let mut number = 1;
    loop {
        let leaf = if number == 1 {
            format!("{file}.flac")
        } else {
            format!("{file} ({number}).flac")
        };
        track.path = dir.join(leaf);
        if !track.path.try_exists()? && lib.by_path(&track.path)?.is_none() {
            break;
        }
        number += 1;
    }
    let id = store_new(&tx, &track)?.context("A track already uses this file path.")?;
    if let Some(list) = playlist {
        update_members(&tx, list, &[id], true)?;
    }
    copy.into_temp_path().persist_noclobber(&track.path)?;
    tx.commit()
        .context("The take was saved but could not be indexed. Import the Voice-overs folder.")?;
    track.id = id;
    Ok(json!({"id":id,"track":track,"savedVoice":true}))
}
