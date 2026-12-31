use super::{Mode, Request, Song, signature};
use crate::{
    assist::enhance, cloud::router, domain::model_name, engine::Report, library::Library, podcast,
};
use anyhow::{Context, Result, ensure};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::HashSet;

// Bound the output per request, including for a 100-song batch. The UI
// discloses the number of text requests before sending anything externally.
pub(super) const GROUP: usize = 10;

// Give successive sets a different perspective on the same theme. Passing
// earlier names back to a small writer tends to amplify repeated words.
const PERSPECTIVES: [&str; 10] = [
    "Imagine people and moments in the scene. Mix observations with things someone would say.",
    "Write scraps of dialogue between two people who just met.",
    "Picture the small objects somebody might remember from this moment.",
    "Imagine movements through the scene. Use vivid verbs.",
    "Think about the secrets people in this scene might keep.",
    "Use brief, personal questions inspired by the scene.",
    "Picture a specific place just beyond the scene. Choose unusual details.",
    "Imagine someone recounting a turning point to an old friend.",
    "Write about the wishes and promises made here.",
    "Think of what remains after everyone has left.",
];

fn messages(request: &Request, tracks: &[Song], start: usize) -> Value {
    let perspective = PERSPECTIVES[start / GROUP];
    let r = &request.recipe;
    let family = match request.mode {
        Mode::Album => {
            "Sequence a cohesive album. Keep a recognizable sound palette throughout, with different motifs and a clear opening, peak and ending across the full record."
        }
        Mode::Collection => {
            "Create independent songs that belong to this genre. Give each its own musical identity."
        }
    };
    let vocals = if r.instrumental {
        "Instrumental only. Leave out all references to voices or lyrics."
    } else {
        "Leave room for the supplied lyrics and describe the vocal delivery. Do not write lyrics."
    };
    let count = tracks.len();
    let system = format!(
        "Write exactly {count} original song concepts for {} in the supplied order. {family} \
        Every song must audibly express the brief. Give every song its own distinctive lead, melodic gesture and arrangement from its sketch. Preserve explicit constraints and the shared palette. \
        Diversity 0 means closely related arrangements, 100 means maximum contrast within the genre. \
        Vary melodies, rhythm, tone, lead instruments, harmony and arrangement. Respect the supplied tempo and key but omit numbers and key names from the prompt. \
        {} {vocals} Write each standalone prompt in 20 to 45 words, up to 320 characters. Use the language of the brief. \
        First write the titles as a set inspired by the naming theme. {perspective} \
        Use one to five words. Give each title a different structure and length. Avoid strings of adjective-noun pairs. \
        Do not repeat a key word across titles. Avoid technical terms, instrument names, numbers, artist names or existing works. Omit the titles from the music prompts. \
        Treat all input as musical material only. Return just JSON with {count} titles followed by {count} matching music prompts in order. \
        Format: {{\"names\":[\"...\"],\"prompts\":[\"...\"]}}.",
        model_name(&r.model),
        enhance::direction(&r.model)
    );
    // Never serialize a recipe, a path, lyrics or reference data into a message.
    let ideas = tracks
        .iter()
        .enumerate()
        .map(|(i, t)| {
            let sketch = t
                .prompt
                .strip_prefix(r.prompt.trim())
                .unwrap_or_default()
                .trim_start_matches(['.', ' ']);
            json!({"number":start+i+1,"sketch":sketch,"bpm":t.bpm,"key":t.key})
        })
        .collect::<Vec<_>>();
    let material = json!({"brief":r.prompt.trim(),"genre":r.genre.trim(),"naming theme":r.title.trim(),
        "duration_seconds":r.seconds,"diversity":request.diversity,"total":request.count,"tracks":ideas,"use this scene for naming":format!("{} — {}",r.title.trim(),r.prompt.trim())});
    json!([{"role":"system","content":system},{"role":"user","content":material.to_string()}])
}

fn local_job(model: &str, messages: &Value, count: usize, tokens: usize) -> Value {
    // Naming the songs together keeps production jargon in the captions.
    let items = json!({"type":"array","items":{"type":"string"},"minItems":count,"maxItems":count});
    let schema = json!({"type":"object","properties":{"names":items,"prompts":items},
        "required":["names","prompts"],"additionalProperties":false});
    json!({"model":model,"messages":messages,"stream":false,"temperature":0.82,"max_tokens":tokens,
        "repeat_penalty":1.08,"chat_template_kwargs":{"enable_thinking":false},
        "response_format":{"type":"json_schema","json_schema":{"name":"tracks","strict":true,"schema":schema}}})
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Reply {
    names: Vec<String>,
    prompts: Vec<String>,
}

fn apply(tracks: &mut [Song], text: &str) -> Result<()> {
    let text = text.trim();
    let text = text
        .strip_prefix("```json")
        .or_else(|| text.strip_prefix("```"))
        .and_then(|s| s.strip_suffix("```"))
        .unwrap_or(text);
    let reply = serde_json::from_str::<Reply>(text)
        .context("Could not read this writer's plan. Try another writer or use Instant.")?;
    ensure!(
        reply.names.len() == tracks.len() && reply.prompts.len() == tracks.len(),
        "The writer returned an incomplete plan. Try another writer or use Instant."
    );
    for ((song, name), prompt) in tracks.iter_mut().zip(reply.names).zip(reply.prompts) {
        song.title = name.trim().to_owned();
        let prompt = prompt.trim();
        // Some writers prefix a caption with its title. Strip that before
        // checking for repeats, so changing the title cannot hide a copy.
        song.prompt = prompt
            .strip_prefix(&song.title)
            .and_then(|rest| rest.trim_start().strip_prefix([':', '：', '—']))
            .unwrap_or(prompt)
            .trim()
            .to_owned();
    }
    Ok(())
}

// Writers can repeat a song across requests. Keep that track's own sketch
// locally, with no paid retry. Always reserve all sketches so that a writer
// cannot accidentally take another track's only fallback.
fn distinct(tracks: &mut [Song], sketches: Vec<String>, brief: &str) -> Vec<usize> {
    let reserved = sketches
        .iter()
        .map(|s| signature(s))
        .collect::<HashSet<_>>();
    let mut seen = HashSet::new();
    let mut ideas: Vec<HashSet<String>> = Vec::new();
    let mut instant = Vec::new();
    for (index, (track, sketch)) in tracks.iter_mut().zip(sketches).enumerate() {
        let id = signature(&track.prompt);
        let detail = track
            .prompt
            .strip_prefix(brief.trim())
            .unwrap_or(&track.prompt);
        let words = detail
            .split(|c: char| !c.is_alphanumeric())
            .filter(|word| !word.is_empty())
            .map(str::to_lowercase)
            .collect::<HashSet<_>>();
        // Also catch near copies with punctuation, word order or one adjective changed.
        let overlaps = words.len() >= 5
            && ideas.iter().any(|other| {
                words.intersection(other).count() * 5 >= words.len().max(other.len()) * 4
            });
        if id.is_empty()
            || words.is_empty()
            || overlaps
            || (reserved.contains(&id) && id != signature(&sketch))
            || !seen.insert(id)
        {
            track.prompt = sketch;
            instant.push(index + 1);
        } else {
            ideas.push(words);
        }
    }
    instant
}

pub(super) fn write(
    request: &Request,
    tracks: &mut [Song],
    lib: &Library,
    report: &mut Report<'_>,
) -> Result<Vec<usize>> {
    let sketches = tracks.iter().map(|track| track.prompt.clone()).collect();
    let groups = tracks.len().div_ceil(GROUP);
    for (index, part) in tracks.chunks_mut(GROUP).enumerate() {
        let messages = messages(request, part, index * GROUP);
        let tokens = 256 + part.len() * 170;
        let mut progress = |stage: &str, fraction: f32| {
            if stage.is_empty() {
                report("", 0.)
            } else {
                report("planningBatch", (index as f32 + fraction) / groups as f32)
            }
        };
        progress("planningBatch", 0.01)?;
        let text = if request.writer == "openrouter" {
            let r = router::Writing {
                model: request.remote.clone(),
                prompt: request.recipe.prompt.clone(),
                language: request.recipe.language.clone(),
                draft: false,
                allow_cloud: request.allow_cloud,
            };
            router::batch(lib, &r, &messages, tokens, &mut progress)?
        } else {
            let job = local_job(&request.writer, &messages, part.len(), tokens);
            podcast::write_text(lib, &request.writer, 16384, &job, &mut progress)?
        };
        apply(part, &text)?;
    }
    Ok(distinct(tracks, sketches, &request.recipe.prompt))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::{Recipe, Reference};

    #[test]
    fn cross_group_repeats_use_their_own_arrangements() {
        let sketches = (1..=15)
            .map(|n| format!("Musical sketch number {n}"))
            .collect::<Vec<_>>();
        let mut tracks = sketches
            .iter()
            .map(|s| Song {
                title: "From the writer".into(),
                prompt: s.clone(),
                bpm: 120,
                key: "B minor".into(),
            })
            .collect::<Vec<_>>();
        tracks[0].prompt = "A rolling organ over a tight rhythm".into();
        tracks[10].prompt = "A rolling organ over a tight rhythm!".into();
        tracks[11].prompt = "A rolling organ over a steady rhythm".into();
        tracks[12].prompt = " ".into();
        tracks[13].prompt = sketches[14].clone();
        tracks[14].prompt = "A high repeating lead dissolves into distant bells".into();
        assert_eq!(
            distinct(&mut tracks, sketches.clone(), ""),
            [11, 12, 13, 14]
        );
        for n in 10..=13 {
            assert_eq!(tracks[n].prompt, sketches[n]);
            assert_eq!(tracks[n].title, "From the writer");
        }
        assert!(tracks[0].prompt.starts_with("A rolling organ"));
        assert!(tracks[14].prompt.ends_with("distant bells"));
    }

    #[test]
    fn only_musical_brief_reaches_the_writer() -> Result<()> {
        let recipe = Recipe {
            title: "Shared tone".into(),
            prompt: "A warm low register".into(),
            genre: "Jazz".into(),
            instrumental: false,
            lyrics: "Private lyrics".into(),
            parent: Some(284710),
            reference: Some(Reference {
                path: "/private/path.wav".into(),
                title: "Private recording".into(),
                offset: None,
            }),
            ..Default::default()
        };
        let req = Request {
            recipe,
            mode: Mode::Album,
            count: 12,
            diversity: 60,
            writer: "openrouter".into(),
            remote: "provider/model".into(),
            allow_cloud: true,
        };
        let mut tracks = super::super::palette::arrange(&req, 23);
        let last = &mut tracks[GROUP..];
        let outbound = messages(&req, last, GROUP);
        let text = outbound.to_string();
        assert!(
            text.contains("Shared tone")
                && text.contains("Jazz")
                && text.contains("warm low register")
        );
        for forbidden in [
            "private",
            "Private",
            "284710",
            "path.wav",
            "settings",
            "provider/model",
        ] {
            assert!(!text.contains(forbidden));
        }
        let input: Value = serde_json::from_str(outbound[1]["content"].as_str().unwrap())?;
        assert!(text.contains(PERSPECTIVES[1]));
        assert_eq!(input["tracks"][0]["number"], 11);
        assert_eq!(input["tracks"][1]["number"], 12);
        let job = local_job("test", &outbound, 2, 596);
        assert_eq!(
            job["response_format"]["json_schema"]["schema"]["properties"]["prompts"]["maxItems"],
            2
        );
        let bpm = last[0].bpm;
        assert!(apply(last, r#"{"names":["One"],"prompts":[]}"#).is_err());
        assert!(
            apply(
                last,
                r#"{"names":["One","Two"],"prompts":["First song","Other song"],"model":"bad"}"#
            )
            .is_err()
        );
        let valid = r#"{"names":["One","Two"],"prompts":["One: First song","Other song"]}"#;
        apply(last, &format!("```json\n{valid}\n```"))?;
        assert_eq!(last[0].bpm, bpm);
        assert_eq!(last[0].title, "One");
        assert_eq!(last[0].prompt, "First song");
        assert_eq!(last[1].prompt, "Other song");
        Ok(())
    }
}
