//! The two local MiniMax engines accept the same creative controls. Each
//! process owns one take so VRAM is completely released between queued jobs.
use crate::{config::Config, domain::Recipe, engine::Report, library::Library, local};
use anyhow::{Context, Result};
use serde_json::{Value, json};
use std::path::Path;

fn arrangement(seconds: u32) -> String {
    let sections = [
        "Instrumental",
        "Verse",
        "Pre-Chorus",
        "Chorus",
        "Post-Chorus",
        "Instrumental",
        "Verse",
        "Pre-Chorus",
        "Chorus",
        "Bridge",
        "Solo",
        "Instrumental",
        "Solo",
        "Break",
    ];
    let mut tags = vec!["[Intro]".to_string()];
    for section in sections.iter().cycle().take((seconds / 8).max(1) as usize) {
        tags.push(format!("[{section}]"));
    }
    tags.push("[Outro]".into());
    tags.join("\n")
}

fn parameters(r: &Recipe) -> Result<Value> {
    let seed = r.seed.context("Missing MiniMax seed.")?;
    let t = r.tuning();
    let mut metadata = vec![format!("A {}-second studio recording", r.seconds)];
    if r.bpm > 0 {
        metadata.push(format!("{} BPM", r.bpm));
    }
    if !r.key.is_empty() {
        metadata.push(r.key.clone());
    }
    let (vocals, lyrics) = if r.instrumental {
        (
            "Instrumental only, no vocals.".into(),
            arrangement(r.seconds),
        )
    } else {
        (format!("Sung in {}.", r.language), r.lyrics.clone())
    };
    let caption = format!(
        "Global Metadata\n{}.\nVocal Details\n{vocals}\nArrangement\n{}",
        metadata.join(", "),
        r.caption()
    );
    Ok(
        json!({"caption":caption,"lyrics":lyrics,"duration":r.seconds,"lm_seed":seed,
        "seed":seed+1,"steps":t.steps,"lm_cfg":t.lm_guidance,"lm_top_k":t.top_k,
        "dit_cfg":t.guidance,"lm_batch_size":1,"synth_batch_size":1,"output_format":"wav16"}),
    )
}

// Planning scales with song length, while diffusion also scales with steps.
// These rough ratios come from measuring the stages on an 8 GB RTX 3070.
// Leave the ends of the progress bar for loading, decoding and publication.
fn planning_end(gguf: bool, steps: u16) -> f64 {
    let planning = if gguf { 15.0 } else { 44.0 };
    0.06 + 0.85 * planning / (planning + f64::from(steps))
}

pub fn start(lib: &Library, cfg: &Config, id: &str) -> Result<local::Helper> {
    let root = cfg.model_path(id);
    let gguf = id == "minimax-gguf";
    let python = if gguf {
        "python3".into()
    } else {
        root.join(".venv/bin/python")
    };
    let worker = if gguf {
        include_str!("gguf.py")
    } else {
        include_str!("minimax.py")
    };
    local::Helper::start(
        &lib.dir,
        &root,
        &python,
        Some(crate::process::memory::Profile::new(id)),
        worker,
    )
}
pub fn render(
    ready: Option<local::Helper>,
    lib: &Library,
    cfg: &Config,
    r: &Recipe,
    output: &Path,
    report: &mut Report<'_>,
) -> Result<Value> {
    let gguf = r.model == "minimax-gguf";
    let tuning = r.tuning();
    let request = json!({"params":parameters(r)?, "output":output, "normalize":tuning.normalize,
              "fill":r.instrumental&&tuning.fill_duration,
              "planningEnd":planning_end(gguf,tuning.steps)});
    let helper = if let Some(helper) = ready {
        helper
    } else {
        start(lib, cfg, &r.model)?
    };
    helper.finish(request, &mut |v| local::forward(v, report))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tuning::Tuning;

    #[test]
    fn progress_reserves_more_time_for_longer_diffusion() {
        for gguf in [true, false] {
            assert!(planning_end(gguf, 2) < 0.91);
            assert!(planning_end(gguf, 100) > 0.06);
            assert!(planning_end(gguf, 30) > planning_end(gguf, 50));
        }
    }

    #[test]
    fn controls_and_duration_are_pinned_on_every_take() -> Result<()> {
        for id in ["minimax", "minimax-gguf"] {
            let mut r = Recipe {
                model: id.into(),
                seconds: 300,
                seed: Some(21),
                bpm: 114,
                key: "G minor".into(),
                genre: "Ambient".into(),
                prompt: "Soft mallets and a slow piano refrain. ".repeat(18),
                ..Default::default()
            };
            let mut tuning = Tuning::defaults(id);
            tuning.top_k = 33;
            tuning.steps = 24;
            tuning.lm_guidance = 2.3;
            r.settings = Some(tuning);
            r.validate()?;
            let v = parameters(&r)?;
            assert_eq!(v["lm_seed"], 21);
            assert_eq!(v["seed"], 22);
            assert_eq!(v["duration"], 300);
            assert_eq!(v["steps"], 24);
            assert_eq!(v["lm_top_k"], 33);
            assert!((v["lm_cfg"].as_f64().unwrap() - 2.3).abs() < 1e-5);
            assert!(v["caption"].as_str().unwrap().contains("114 BPM, G minor"));
            assert!(v["lyrics"].as_str().unwrap().contains("[Instrumental]"));
            r.instrumental = false;
            r.lyrics = "[Verse]\nMoon over an empty pier".into();
            assert_eq!(parameters(&r)?["lyrics"], r.lyrics);
            for (duration, allowed) in [
                (9, false),
                (10, true),
                (299, true),
                (300, true),
                (301, false),
            ] {
                r.seconds = duration;
                assert_eq!(r.validate().is_ok(), allowed);
            }
            r.seconds = 120;
            r.settings.as_mut().unwrap().steps = 1;
            assert_eq!(r.validate().is_ok(), id == "minimax");
            r.settings.as_mut().unwrap().steps = 30;
            r.settings.as_mut().unwrap().top_k = 0;
            assert!(r.validate().is_err());
            r.settings = None;
            r.parent = Some(10);
            r.change = Some(crate::rework::Change::Extend { seconds: 10.0 });
            assert!(r.validate().is_err());
        }
        Ok(())
    }
}
