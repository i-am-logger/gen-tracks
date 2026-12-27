//! Suggestions are never written to a draft or a track by the model.
use crate::{
    config::{Config, step_lm},
    engine::Report,
    library::Library,
    local,
    process::memory::Profile,
};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::process::Command;

const WORKER: &str = include_str!("step_worker.py");

fn language_root(config: &Config, model: &str) -> Option<std::path::PathBuf> {
    let managed = config.managed("turbo");
    [config.models.join("ACE-Step-1.5"), managed.clone()]
        .into_iter()
        .find(|root| {
            (root != &managed || root.join(".runtime-v1").is_file())
                && crate::config::is_executable(&root.join(".venv/bin/python"))
                && root.join("acestep/inference.py").is_file()
                && root
                    .join("checkpoints")
                    .join(model)
                    .join("model.safetensors")
                    .is_file()
        })
}

pub fn info(config: &Config) -> Value {
    json!({"small":language_root(config,step_lm("turbo")).is_some(),
           "large":language_root(config,step_lm("xl-sft")).is_some()})
}

fn check(lib: &Library, large: bool) -> Result<(&'static str, std::path::PathBuf)> {
    let model = step_lm(if large { "xl-sft" } else { "turbo" });
    let root = language_root(&lib.config()?, model)
        .context("Install the selected ACE-Step 5Hz language model and Python runtime.")?;
    Ok((model, root))
}

fn lock(lib: &Library) -> Result<std::fs::File> {
    local::gpu_lock(lib)?.context("A local render is running. Try again after the current batch.")
}

pub fn write(
    lib: &Library,
    prompt: &str,
    lyrics: &str,
    language: &str,
    draft: bool,
    large: bool,
    report: &mut Report<'_>,
) -> Result<Value> {
    ensure!(
        !prompt.trim().is_empty() && prompt.chars().count() <= 2000,
        "Describe your idea in 1 to 2,000 characters."
    );
    ensure!(
        lyrics.chars().count() <= 4095,
        "Keep lyrics under 4,096 characters."
    );
    ensure!(
        language.len() <= 16
            && language
                .chars()
                .all(|c| c.is_ascii_alphabetic() || c == '-'),
        "Invalid language."
    );
    let (model, root) = check(lib, large)?;
    let _lock = lock(lib)?;
    let result = local::run(
        lib,
        &root,
        Profile::new(model).with_language(&root.join("checkpoints"), model),
        WORKER,
        json!({"kind":if draft {"lyrics"}else{"prompt"},"prompt":prompt.trim(),
         "model":model,"lyrics":lyrics,"language":language}),
        report,
    )?;
    let text = result[if draft { "lyrics" } else { "caption" }]
        .as_str()
        .unwrap_or("")
        .trim();
    ensure!(
        !text.is_empty() && text != "[Instrumental]",
        "The language model returned no text. Try a more specific description."
    );
    Ok(result)
}

// Use the model's description as evidence for each suggestion. Whole words
// and phrases avoid tagging "pop" from "popular", or "rap" from "trap".
fn normalized(s: &str) -> String {
    format!(
        " {} ",
        s.to_lowercase()
            .split(|c: char| !c.is_alphanumeric())
            .filter(|t| !t.is_empty())
            .collect::<Vec<_>>()
            .join(" ")
    )
}
pub(crate) fn labels(caption: &str) -> (&'static str, Vec<&'static str>) {
    let sentence = normalized(caption);
    let has = |label: &str| sentence.contains(&normalized(label));
    let genres = [
        "Drum and Bass",
        "Drum & Bass",
        "Deep House",
        "Organic House",
        "Afro House",
        "Progressive House",
        "Melodic Techno",
        "Hard Techno",
        "Amapiano",
        "Garage",
        "Jungle",
        "Lo-Fi",
        "Synthwave",
        "Hip Hop",
        "R&B",
        "K-Pop",
        "Indie Pop",
        "Indie Rock",
        "Folk Pop",
        "Pop Rock",
        "Bossa Nova",
        "Reggaeton",
        "Afrobeat",
        "Downtempo",
        "House",
        "Techno",
        "Trance",
        "Dubstep",
        "Trap",
        "Disco",
        "Gospel",
        "Metal",
        "Punk",
        "Reggae",
        "Latin",
        "Blues",
        "Jazz",
        "Funk",
        "Soul",
        "Country",
        "Folk",
        "Rock",
        "Classical",
        "Orchestral",
        "Cinematic",
        "Ambient",
        "Acoustic",
        "Electronic",
        "Dance",
        "Pop",
        "Rap",
        "EDM",
        "Instrumental",
    ];
    let genre = genres.into_iter().find(|g| has(g)).unwrap_or_default();
    let mut labels = vec![];
    for candidates in [
        &[
            "warm",
            "intimate",
            "gentle",
            "calm",
            "peaceful",
            "wistful",
            "reflective",
            "nostalgic",
            "melancholic",
            "dreamy",
            "mellow",
            "uplifting",
            "bright",
            "joyful",
            "playful",
            "upbeat",
            "energetic",
            "powerful",
            "driving",
            "aggressive",
            "moody",
            "dark",
            "tense",
            "dramatic",
            "romantic",
            "atmospheric",
            "relaxed",
            "soothing",
            "laid-back",
            "groovy",
            "emotional",
            "hopeful",
            "somber",
            "epic",
            "ethereal",
            "soulful",
            "soft",
            "slow",
            "lively",
        ][..],
        &[
            "piano",
            "keys",
            "guitar",
            "drums",
            "bass",
            "cello",
            "strings",
            "brass",
            "vocals",
            "synth",
            "synthesizer",
            "flute",
            "percussion",
            "saxophone",
            "violin",
            "trumpet",
            "pads",
            "instrumental",
        ][..],
    ] {
        let mut added = 0;
        for &word in candidates {
            if !word.eq_ignore_ascii_case(genre) && has(word) && !labels.contains(&word) {
                labels.push(word);
                added += 1;
                if added == 4 {
                    break;
                }
            }
        }
    }
    (genre, labels)
}

pub fn tags(lib: &Library, id: i64, large: bool, report: &mut Report<'_>) -> Result<Value> {
    let source = lib.track(id)?;
    let (model, root) = check(lib, large)?;
    lib.config()?.check("turbo")?;
    ensure!(
        source.path.is_file() && !source.meta.trashed,
        "Select an available recording."
    );
    let _lock = lock(lib)?;
    let scratch = tempfile::Builder::new()
        .prefix(".description-")
        .tempdir_in(&lib.dir)?;
    let clip = scratch.path().join("clip.wav");
    report("reference", 0.01)?;
    let offset = (source.duration - 60.).max(0.) / 2.;
    let output = Command::new("ffmpeg")
        .args([
            "-v",
            "error",
            "-nostdin",
            "-ss",
            &format!("{offset:.5}"),
            "-protocol_whitelist",
            "file,pipe",
            "-i",
        ])
        .arg(&source.path)
        .args([
            "-t",
            "60",
            "-map",
            "0:a:0",
            "-map_metadata",
            "-1",
            "-ac",
            "2",
            "-ar",
            "48000",
            "-c:a",
            "pcm_s16le",
        ])
        .arg(&clip)
        .output()?;
    ensure!(
        output.status.success(),
        "Could not decode audio for suggestions."
    );
    let mut result = local::run(
        lib,
        &lib.config()?.model_path("turbo"),
        Profile::new("turbo").with_language(&root.join("checkpoints"), model),
        WORKER,
        json!({"kind":"tags","clip":clip,"model":model,"lm_root":root.join("checkpoints")}),
        report,
    )?;
    let caption = result["caption"]
        .as_str()
        .context("No description returned for this track.")?;
    ensure!(
        !caption.is_empty(),
        "No description returned for this track."
    );
    let (genre, tags) = labels(caption);
    result["genre"] = json!(genre);
    result["tags"] = json!(tags);
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn labels_from_audio_description() {
        let (genre, tags) =
            labels("Warm, intimate LO-FI beat with a gentle piano and a muted TRUMPET.");
        assert_eq!(genre, "Lo-Fi");
        assert_eq!(tags, ["warm", "intimate", "gentle", "piano", "trumpet"]);
        assert_eq!(labels("Strapping, popular and brassier"), ("", vec![]));
        assert_eq!(labels("An energetic hip-hop track").0, "Hip Hop");
    }
}
