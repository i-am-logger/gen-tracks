//! Managed, short-lived voice engines. Only catalogue IDs can select a runtime.
use super::{Host, Kind, Project, Report};
use crate::{
    audio,
    config::{Config, is_executable},
    library::Library,
    local,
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
    cfg.models.join("Gen-Tracks/speech").join(e.id)
}
fn ready(cfg: &Config, e: &Engine) -> bool {
    let p = root(cfg, e);
    !p.is_symlink()
        && fs::read_to_string(p.join(".voice-v1")).is_ok_and(|v| v == e.id)
        && is_executable(&p.join(".venv/bin/python"))
        && FILES[e.id].iter().all(|(name, (_, bytes, _))| {
            p.join("weights")
                .join(name)
                .symlink_metadata()
                .is_ok_and(|m| m.is_file() && m.len() == *bytes)
        })
}
pub fn catalog(cfg: &Config) -> Value {
    json!(
        ENGINES
            .iter()
            .map(|e| {
                let bytes = FILES[e.id].values().map(|item| item.1).sum::<u64>();
                json!({"id":e.id,"name":e.name,"voices":e.voices,"ready":ready(cfg,e),
               "bytes":bytes,"space":bytes+e.allowance})
            })
            .collect::<Vec<_>>()
    )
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
    if ready(&cfg, e) {
        return Ok(());
    }
    let dir = root(&cfg, e);
    ensure!(
        !cfg.models.join("Gen-Tracks").is_symlink(),
        "Choose a trusted models directory."
    );
    let _lock = crate::models::claim_directory(&dir)?;
    let request = json!({"family":"speech","id":id,"extraBins":[],"files":FILES[id],
        "runtimeBytes":e.allowance,"requirements":e.requirements});
    local::script(
        &lib.dir,
        &dir,
        &crate::config::system_tool("python"),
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
        let mut job = json!({"lines":lines,"engine":e.id,"cpu":project.cpu});
        if e.id == "chatterbox" {
            job["condition"] = json!(refs);
        }
        let result = local::script(
            &lib.dir,
            &p,
            &p.join(".venv/bin/python"),
            Some(Profile::new(e.id)),
            include_str!("speech.py"),
            job,
            &mut |v| {
                let pos = v["progress"].as_f64().unwrap_or_default() as f32;
                report(
                    v["stage"].as_str().unwrap_or_default(),
                    (done + pos * lines.len() as f32) / total,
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
) -> Result<(Value, tempfile::TempDir)> {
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
    synthesize(lib, &project, temp.path(), report)?;
    let path = temp.path().join("preview.flac");
    super::mix::normalize_voice(lib, &file(temp.path(), 0), &path, host.speed, report)?;
    let track = audio::inspect(&path)?;
    Ok((json!({"track":track}), temp))
}
