use super::{Model, Provider};
use crate::domain::Recipe;
use anyhow::{Context, Result, ensure};
use base64::{Engine as _, engine::general_purpose::STANDARD};
use serde_json::{Value, json};

fn style(r: &Recipe) -> String {
    let mut tags = vec![r.caption()];
    if r.bpm > 0 {
        tags.push(format!("{} BPM", r.bpm))
    }
    if !r.key.is_empty() {
        tags.push(format!("in {}", r.key))
    }
    if !r.instrumental && !r.language.is_empty() {
        tags.push(format!("vocal language {}", r.language))
    }
    tags.join(", ")
}

fn prompt(r: &Recipe) -> String {
    let mut text = String::new();
    if r.reference.is_some() {
        text.push_str("Use the timbre and groove of the instrumental reference as inspiration. Write a new melody and arrangement. ");
    }
    text.push_str(&format!(
        "Compose an original {}-second track. {}.",
        r.seconds,
        style(r)
    ));
    if r.instrumental {
        text.push_str(" Instrumental only, no singing or speech.");
    } else {
        text.push_str("\nSing these lyrics:\n");
        text.push_str(r.lyrics.trim());
    }
    text
}

// Reuse the outgoing payload format so the editor can account for the
// provider's extra instructions and lyric budget before submitting a song.
pub(crate) fn caption_limit(m: &Model, r: &Recipe) -> Option<usize> {
    let (limit, formatted): (usize, _) = match m.provider {
        Provider::Ace => (2000, style(r)),
        Provider::Hermes => (1000, hermes_style(r)),
        Provider::Elevenlabs => (4100, prompt(r)),
        _ => return None,
    };
    Some(limit.saturating_sub(formatted.chars().count() - r.caption().chars().count()))
}

pub(super) fn validate(m: &Model, r: &Recipe) -> Result<()> {
    match m.provider {
        Provider::Ace => ensure!(
            style(r).chars().count() <= 2000,
            "ACE Cloud accepts 2,000 characters including genre, tempo, key and language."
        ),
        Provider::Hermes => ensure!(
            hermes_style(r).chars().count() <= 1000,
            "Shorten the style to 1,000 characters for ACE via Agent DJ."
        ),
        Provider::Elevenlabs => ensure!(
            prompt(r).chars().count() <= 4100,
            "Eleven Music accepts 4,100 characters including lyrics, style and instructions."
        ),
        Provider::Lyria => {}
        Provider::Openrouter => anyhow::bail!("Select a music provider."),
    }
    Ok(())
}

fn hermes_style(r: &Recipe) -> String {
    if r.instrumental {
        format!("Instrumental, no vocals. {}", style(r))
    } else {
        style(r)
    }
}

pub(super) fn body(m: &Model, r: &Recipe, reference: Option<&[u8]>) -> Value {
    match m.provider {
        Provider::Openrouter => Value::Null,
        Provider::Ace => {
            let mut params = json!({"model":m.remote,"caption":style(r),"instrumental":r.instrumental,
                "duration_sec":r.seconds,"formats":["flac","mp3"]});
            if !r.instrumental {
                params["lyrics"] = json!(r.lyrics)
            }
            json!({"capability":"song_generate","params":params})
        }
        Provider::Hermes => {
            let tags = if r.seconds < 90 {
                "[Intro - Establish the groove]\n[Theme - Introduce the main motif]\n[Outro - Resolve the theme]"
            } else {
                "[Intro - Establish the groove]\n[Theme - Introduce the main motif]\n[Variation - Develop the arrangement]\n[Break - Thin the texture]\n[Reprise - Return to the full theme]\n[Outro - Resolve the theme]"
            };
            json!({"model":m.remote,"duration_sec":r.seconds,"style":hermes_style(r),
                "title":r.display_title().chars().take(80).collect::<String>(),
                "lyrics":if r.instrumental {tags} else {r.lyrics.as_str()}})
        }
        Provider::Lyria => {
            let input = match reference {
                Some(data) => {
                    json!([{"type":"text","text":prompt(r)},{"type":"audio","mime_type":"audio/wav","data":STANDARD.encode(data)}])
                }
                None => json!(prompt(r)),
            };
            let mut v = json!({"model":m.remote,"input":input});
            if m.id != "lyria-clip" {
                v["response_format"] = json!({"type":"audio","mime_type":"audio/wav"});
            }
            v
        }
        Provider::Elevenlabs => json!({"model_id":m.remote,"prompt":prompt(r),
            "music_length_ms":r.seconds*1000,"force_instrumental":r.instrumental}),
    }
}

// Input audio can also be present in an interaction. Only inspect output
// steps. In particular, never treat an echoed reference as a generated track.
pub(super) fn lyria_audio(reply: &Value) -> Result<Vec<u8>> {
    let parts = reply["steps"]
        .as_array()
        .into_iter()
        .flatten()
        .rev()
        .filter(|s| s["type"] == "model_output")
        .flat_map(|s| s["content"].as_array().into_iter().flatten())
        .chain(reply["outputs"].as_array().into_iter().flatten())
        .filter(|p| p["type"] == "audio" || p["type"] == "output_audio");
    let data=std::iter::once(&reply["output_audio"]).chain(parts)
        .filter_map(|p|p["data"].as_str())
        .find(|s|!s.is_empty())
        .context("Lyria returned no generated audio. Check your prompt and any instrumental reference before retrying.")?;
    STANDARD
        .decode(data)
        .ok()
        .context("Google returned invalid audio data.")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cloud::model;

    #[test]
    fn payloads_only_include_supported_fields() {
        let mut r = Recipe {
            prompt: "Airy plucked strings".into(),
            bpm: 90,
            key: "C minor".into(),
            genre: "Folk".into(),
            lyrics: "PRIVATE, disabled vocal".into(),
            ..Default::default()
        };
        for m in super::super::MODELS {
            let value = body(m, &r, None);
            let s = value.to_string();
            assert!(s.contains("90 BPM") && s.contains("Folk") && s.contains("C minor"));
            for forbidden in [
                "PRIVATE",
                "seed",
                "settings",
                "path",
                "reference",
                "parent",
                "playlist",
            ] {
                assert!(!s.contains(forbidden));
            }
        }
        r.instrumental = false;
        r.lyrics = "A different morning".into();
        let ace = body(model("ace-cloud-1.1").unwrap(), &r, None);
        assert_eq!(ace["params"]["model"], "acemusic1.1-preview");
        assert_eq!(ace["params"]["lyrics"], r.lyrics);
        let eleven = body(model("elevenlabs").unwrap(), &r, None);
        assert_eq!(eleven["model_id"], "music_v2_5");
        assert_eq!(eleven["music_length_ms"], 120000);
        assert_eq!(eleven["force_instrumental"], false);
        assert!(eleven["prompt"].as_str().unwrap().contains(&r.lyrics));
        let g = body(model("lyria-4").unwrap(), &r, Some(b"sample"));
        assert_eq!(g["input"][1]["data"], "c2FtcGxl");
        assert_eq!(g["response_format"]["mime_type"], "audio/wav");
    }

    #[test]
    fn ignores_echoed_input_and_text() {
        let mut v =
            json!({"steps":[{"type":"user_input","content":[{"type":"audio","data":"aW5wdXQ="}]}]});
        assert!(lyria_audio(&v).is_err());
        v["steps"]
            .as_array_mut()
            .unwrap()
            .push(json!({"type":"model_output",
            "content":[{"type":"text","data":"aW5wdXQ="},{"type":"audio","data":"b3V0cHV0"}]}));
        assert_eq!(lyria_audio(&v).unwrap(), b"output");
        assert!(lyria_audio(&json!({"output_audio":{"data":"!"}})).is_err());
    }
}
