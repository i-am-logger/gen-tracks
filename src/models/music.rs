//! The single-take workers verify their model before reporting ready and
//! release all device memory when the take ends.
use super::{bundled, gguf, groups, is_ace_gguf, is_stable_audio, minimax, ready_file};
use crate::{
    config::Config, domain::Recipe, engine::Report, library::Library, local,
    process::memory::Profile,
};
use anyhow::{Context, Result};
use serde_json::{Value, json};
use std::{collections::BTreeMap, path::Path};

pub fn start(lib: &Library, cfg: &Config, id: &str) -> Result<local::Helper> {
    let root = cfg.model_path(id);
    if !bundled(id) {
        return local::Helper::start(
            &lib.dir,
            &root,
            &root.join(".venv/bin/python"),
            Some(super::hardware::cuda_profile(id)?),
            include_str!("minimax.py"),
            None,
        );
    }
    let device = gguf::device(cfg, id, true)?;
    let runner = if device.id == "CUDA0" {
        vec![Path::new("./build-mm/mm-synth").to_path_buf()]
    } else {
        vec![std::env::current_exe()?, "--gguf-worker".into()]
    };
    let files: BTreeMap<_, _> = groups(id).flat_map(|group| &group.files).collect();
    local::Helper::start(
        &lib.dir,
        &root,
        Path::new("python3"),
        Some(Profile::new(id).with_device(&device)),
        include_str!("gguf.py"),
        Some(
            json!({"runner":runner, "device":device, "files":files, "ace":is_ace_gguf(id),
                    "stable":is_stable_audio(id), "stamp":ready_file(id)}),
        ),
    )
}

fn stable_request(r: &Recipe, output: &Path) -> Result<Value> {
    let seed = r.seed.context("Missing Stable Audio seed.")?;
    let t = r.tuning();
    let mut caption = r.caption();
    if r.bpm > 0 {
        caption = crate::dj::keep_tempo(&caption, r.bpm);
    }
    if !r.key.is_empty() && !crate::assist::mentions(&caption, &r.key) {
        caption.push_str(&format!(", {}", r.key));
    }
    if !crate::assist::mentions(&caption, "instrumental") {
        caption.push_str(", instrumental");
    }
    Ok(
        json!({"params":{"caption":caption, "seed":seed, "duration":r.seconds, "steps":t.steps},
              "output":output, "normalize":t.normalize}),
    )
}

fn ace_request(r: &Recipe, output: &Path) -> Result<Value> {
    let seed = r.seed.context("Missing ACE-Step seed.")?;
    let t = r.tuning();
    let params = json!({
        "caption":r.caption(), "duration":r.seconds, "bpm":r.bpm, "keyscale":r.key,
        "timesignature":t.meter, "lyrics":if r.instrumental {"[Instrumental]"} else {&r.lyrics},
        "vocal_language":if r.instrumental {"unknown"} else {&r.language},
        "seed":seed, "lm_seed":seed, "output_format":"wav32", "use_cot_caption":false,
        "inference_steps":t.steps, "guidance_scale":t.guidance, "shift":t.shift,
        "solver":if t.sampler == "ode" {"euler"} else {"sde"},
        "lm_top_p":t.top_p, "lm_top_k":t.top_k, "lm_temperature":t.temperature,
    });
    Ok(json!({"params":params, "output":output, "normalize":t.normalize, "thinking":t.thinking}))
}

pub fn render(
    helper: local::Helper,
    r: &Recipe,
    output: &Path,
    region: Option<Value>,
    report: &mut Report<'_>,
) -> Result<Value> {
    let request = if is_stable_audio(&r.model) {
        let mut req = stable_request(r, output)?;
        if let Some(mut region) = region {
            req["params"]["duration"] = region["duration"].take();
            req["region"] = region;
        }
        req
    } else if is_ace_gguf(&r.model) {
        let mut req = ace_request(r, output)?;
        if let Some(mut region) = region {
            req["params"]["task_type"] = json!("repaint");
            req["params"]["repainting_start"] = region["start"].take();
            req["params"]["repainting_end"] = region["end"].take();
            req["params"]["duration"] = region["duration"].take();
            req["source"] = region["source"].take();
            // The source window can end between latent frames. The splice
            // validates the selected range and restores the exact sample count.
            req["fill"] = json!(false);
        } else if let Some(reference) = &r.reference {
            report("reference", 0.06)?;
            let clip = output.with_extension("reference.wav");
            crate::audio::prepare_reference(reference, &clip)?;
            req["reference"] = json!(clip);
        }
        req
    } else {
        minimax::request(r, output)?
    };
    helper.finish_render(request, bundled(&r.model), &mut |v| {
        local::forward(v, report)
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stable_audio_keeps_the_selected_tempo_and_leaves_draft_lyrics_alone() -> Result<()> {
        for model in ["sa3-small", "sa3-medium"] {
            let mut r = Recipe {
                model: model.into(),
                seed: Some(310),
                seconds: 62,
                prompt: "Instrumental progressive house in A minor, 128 bpm, 909 kick".into(),
                key: "A minor".into(),
                genre: "Progressive House".into(),
                lyrics: "Unsung draft".into(),
                bpm: 124,
                ..Default::default()
            };
            r.validate()?;
            let req = stable_request(&r, Path::new("song.flac"))?;
            assert_eq!(
                req["params"],
                json!({"caption":"Instrumental progressive house in A minor, 124 BPM, 909 kick",
                    "seed":310, "duration":62, "steps":8})
            );
            r.prompt = "Plucked synths".into();
            let req = stable_request(&r, Path::new("song.flac"))?;
            assert_eq!(
                req["params"]["caption"],
                "124 BPM. Progressive House, Plucked synths, A minor, instrumental"
            );
            r.instrumental = false;
            assert!(
                r.validate()
                    .unwrap_err()
                    .to_string()
                    .contains("instrumental")
            );
            r.instrumental = true;
            r.seconds = 301;
            assert!(r.validate().is_err());
            // An edit uses only the selected window and context, even when the
            // complete song exceeds the text-to-music duration limit.
            r.change = Some(crate::rework::Change::Extend { seconds: 15. });
            assert!(r.validate().is_err());
            r.parent = Some(1);
            r.validate()?;
            r.change = None;
            r.seconds = 300;
            r.validate()?;
            let mut t = r.tuning();
            t.thinking = true;
            assert!(t.validate(model).is_err());
            t.thinking = false;
            t.guidance = 2.0;
            assert!(t.validate(model).is_err());
        }
        Ok(())
    }

    #[test]
    fn native_ace_uses_the_selected_checkpoint_controls() -> Result<()> {
        for (id, steps) in [("gguf-turbo", 8), ("gguf-sft", 50), ("gguf-xl-sft", 50)] {
            let mut r = Recipe {
                model: id.into(),
                seed: Some(0),
                seconds: 10,
                instrumental: true,
                prompt: "Original percussion study".into(),
                ..Default::default()
            };
            r.validate()?;
            let req = ace_request(&r, Path::new("song.flac"))?;
            assert_eq!(req["params"]["inference_steps"], steps);
            assert_eq!(req["params"]["lyrics"], "[Instrumental]");
            assert_eq!(req["params"]["seed"], 0);
            assert_eq!(req["params"]["duration"], 10);
            assert_eq!(req["thinking"], true);
            r.instrumental = false;
            r.lyrics = "Wind on the water".into();
            r.settings = Some(r.tuning());
            r.settings.as_mut().unwrap().thinking = false;
            let req = ace_request(&r, Path::new("song.flac"))?;
            assert_eq!(req["params"]["lyrics"], r.lyrics);
            assert_eq!(req["thinking"], false);
        }
        Ok(())
    }
}
