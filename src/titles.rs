//! Title suggestions are text only. The instant path never loads a model,
//! touches the audio, or sends a prompt anywhere.
mod phrases;

use crate::{domain::Recipe, engine::Report, library::Library};
use anyhow::{Result, ensure};
use rusqlite::Connection;
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Source {
    pub prompt: String,
    pub lyrics: String,
    pub genre: String,
    pub section: String,
    pub note: String,
    pub arrangement: String,
}

impl Source {
    pub fn song(r: &Recipe) -> Self {
        Self {
            prompt: r.prompt.clone(),
            lyrics: if r.instrumental {
                String::new()
            } else {
                r.lyrics.clone()
            },
            genre: r.genre.clone(),
            ..Self::default()
        }
    }

    // Remove the mixer's instructions from saved DJ recipes. Older tracks
    // store the whole brief followed by the section and its arrangement.
    fn restore_section(&mut self) {
        if self.section.is_empty()
            && let Some((prompt, details)) = self.prompt.rsplit_once(" DJ set ")
            && let Some((section, rest)) = details.split_once(", energy ")
            && matches!(section, "intro" | "middle" | "ending")
            && let Some((_, motif)) = rest.split_once("/100, ")
        {
            self.section = section.into();
            self.arrangement = motif.split('.').next().unwrap_or_default().into();
            self.prompt = prompt.to_owned();
        }
    }

    pub fn first(&self) -> String {
        Names::default().pick(self)
    }
}

fn key(text: &str) -> String {
    text.split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .to_lowercase()
}

#[derive(Default)]
pub struct Names {
    used: HashSet<String>,
    frequency: HashMap<String, usize>,
}

impl Names {
    // Only read title strings, once per batch. Queued and running tracks
    // reserve their titles too, including concurrent CLI submissions.
    pub fn library(db: &Connection) -> Result<Self> {
        let mut stmt = db.prepare(
            "SELECT json_extract(document, '$.meta.title') FROM tracks
             UNION ALL SELECT json_extract(recipe, '$.title') FROM jobs
             WHERE state IN ('queued','running','canceling')",
        )?;
        let mut result = Self::default();
        for title in stmt.query_map([], |row| row.get::<_, Option<String>>(0))? {
            if let Some(title) = title? {
                result.reserve(&title);
            }
        }
        Ok(result)
    }

    pub fn reserve(&mut self, title: &str) -> bool {
        self.used.insert(key(title))
    }

    // Balance recurring words within this batch, while keeping useful
    // detail from the brief. Older names reserve a title, never its words.
    fn words(name: &str) -> impl Iterator<Item = String> + '_ {
        name.split(|c: char| !c.is_alphanumeric())
            .filter(|s| !s.is_empty())
            .map(str::to_lowercase)
            .filter(|w| {
                w.len() > 2
                    && !matches!(
                        w.as_str(),
                        "the" | "and" | "for" | "with" | "from" | "over" | "into" | "under"
                    )
            })
    }

    pub(crate) fn suggestion(&mut self, name: &str, source: &Source) -> String {
        if let Some(name) = phrases::writer_title(name, source)
            && self.register(&name)
        {
            name
        } else {
            self.pick(source)
        }
    }

    fn register(&mut self, name: &str) -> bool {
        if !self.reserve(name) {
            return false;
        }
        for word in Self::words(name) {
            *self.frequency.entry(word).or_default() += 1;
        }
        true
    }

    pub fn pick(&mut self, source: &Source) -> String {
        let options = phrases::choices(source);
        // Always respect the requested closing solo, even if a word has been used earlier.
        if source.section == "ending"
            && source.arrangement.contains("final chord")
            && !source.note.trim().is_empty()
            && let Some(first) = options.first()
            && self.register(first)
        {
            return first.to_owned();
        }
        let next = options
            .iter()
            .enumerate()
            .filter(|(_, name)| !self.used.contains(&key(name)))
            .min_by_key(|(rank, name)| {
                let repeated = Self::words(name)
                    .map(|w| self.frequency.get(&w).copied().unwrap_or_default())
                    .sum::<usize>();
                rank + 12 * repeated
            });
        if let Some((_, name)) = next {
            self.register(name);
            return name.to_owned();
        }
        // A very short prompt may supply only one usable phrase. Keep
        // related takes identifiable instead of inventing an unrelated theme.
        let base = options.first().map(String::as_str).unwrap_or("Untitled");
        if options.is_empty() && self.reserve(base) {
            return base.to_owned();
        }
        for n in 2u64.. {
            let name = format!("{base} · {n:02}");
            if self.reserve(&name) {
                return name;
            }
        }
        unreachable!()
    }
}

pub fn validate(titles: &[String], count: usize) -> Result<()> {
    ensure!(titles.len() == count, "Choose one title for every track.");
    let mut names = Names::default();
    for title in titles {
        ensure!(
            !title.trim().is_empty()
                && title.chars().count() <= 160
                && !title.chars().any(char::is_control),
            "Use a single line of up to 160 characters for each title."
        );
        ensure!(names.reserve(title), "Give each track a different title.");
    }
    Ok(())
}

pub fn suggestions(
    lib: &Library,
    inputs: &[Source],
    writer: &str,
    remote: &str,
    allow_cloud: bool,
    report: &mut Report<'_>,
) -> Result<Value> {
    ensure!(
        (1..=100).contains(&inputs.len()),
        "Choose 1 to 100 songs to name."
    );
    let mut sources = inputs.to_owned();
    for s in &mut sources {
        ensure!(
            s.prompt.chars().count() <= 8192
                && s.lyrics.chars().count() <= 4096
                && s.genre.chars().count() <= 80
                && s.note.chars().count() <= 8192
                && s.arrangement.chars().count() <= 200
                && matches!(s.section.as_str(), "" | "intro" | "middle" | "ending"),
            "Shorten the musical notes before suggesting titles."
        );
        s.restore_section();
    }
    let mut names = Names::library(&lib.db)?;
    let titles: Vec<String> = if writer.is_empty() {
        sources.iter().map(|s| names.pick(s)).collect()
    } else {
        let proposed = if writer == "openrouter" {
            crate::cloud::router::titles(lib, remote, &sources, allow_cloud, report)?
        } else {
            let job = writer_job(writer, &sources);
            let text = crate::podcast::write_text(lib, writer, 16384, &job, report)?;
            parse_titles(&text)?
        };
        ensure!(
            proposed.len() == inputs.len(),
            "The writer returned an incomplete list of titles."
        );
        proposed
            .into_iter()
            .zip(&sources)
            .map(|(name, source)| names.suggestion(&name, source))
            .collect()
    };
    validate(&titles, inputs.len())?;
    Ok(json!({"titles":titles}))
}

pub(crate) fn parse_titles(raw: &str) -> Result<Vec<String>> {
    #[derive(Deserialize)]
    #[serde(deny_unknown_fields)]
    struct Reply {
        titles: Vec<String>,
    }
    let payload = raw
        .trim()
        .trim_start_matches("```json")
        .trim_matches('`')
        .trim();
    let reply: Reply = serde_json::from_str(payload).map_err(|_| {
        anyhow::anyhow!(
            "Could not read the suggestions. Try a different writer or use the instant titles."
        )
    })?;
    Ok(reply.titles)
}

// Use the same small text payload for local and opt-in API writers. A
// shared prompt, lyric or set direction is included only once. The mixer's
// stock cue instructions describe transitions, not the subject of the song.
fn material(s: &Source, limit: usize) -> String {
    let clip = |text: &str, n: usize| {
        let text = text.split_whitespace().collect::<Vec<_>>().join(" ");
        if text.chars().count() <= n {
            return text;
        }
        // The subject is frequently at the end of a long sound description.
        let end = text.chars().rev().take(n / 2).collect::<Vec<_>>();
        format!(
            "{}…{}",
            text.chars().take(n / 2).collect::<String>(),
            end.into_iter().rev().collect::<String>()
        )
    };
    let mut fields = vec![];
    let theme = phrases::subject(&s.prompt);
    if theme.is_none()
        && s.lyrics.is_empty()
        && let Some(setting) = phrases::setting(&s.prompt)
    {
        return clip(&setting, limit);
    }
    let style = theme
        .map(|_| phrases::prompt_style(&s.prompt))
        .unwrap_or_default();
    if !style.is_empty() {
        fields.push(style)
    } else if !s.genre.is_empty() {
        fields.push(clip(&s.genre, limit.min(64) / 2))
    }
    let mut lyrics = phrases::hooks(&s.lyrics);
    lyrics.dedup();
    if !s.lyrics.is_empty() {
        let hook = if lyrics.is_empty() {
            s.lyrics.clone()
        } else {
            lyrics.into_iter().take(3).collect::<Vec<_>>().join(" / ")
        };
        fields.push(format!("Lyric: {}", clip(&hook, limit / 3)));
    }
    if !s.prompt.is_empty() {
        let remaining =
            limit.saturating_sub(fields.iter().map(|f| f.chars().count()).sum::<usize>());
        fields.push(clip(theme.unwrap_or(&s.prompt), remaining));
    }
    fields.join(" | ")
}

pub(crate) fn writer_job(model: &str, sources: &[Source]) -> Value {
    let count = sources.len();
    let shared = sources.first().filter(|first| {
        sources
            .iter()
            .all(|s| s.prompt == first.prompt && s.genre == first.genre && s.lyrics == first.lyrics)
    });
    let mut input = json!({"count":count});
    if let Some(first) = shared {
        input["brief"] = json!(material(first, 2200));
    }
    let mut tracks = vec![];
    let budget = (10000 / count.max(1)).min(1800);
    for s in sources {
        let mut fields = vec![];
        if shared.is_none() {
            fields.push(material(s, budget))
        }
        if !s.section.is_empty() {
            fields.push(s.section.clone());
            if !s.note.is_empty() && input[&s.section].is_null() {
                // Timed mix directions are an especially strong distraction for small writers.
                let note = phrases::subject(&s.note).unwrap_or(&s.note);
                if !note.to_ascii_lowercase().contains("bpm")
                    && !note.contains("0:")
                    && (phrases::prompt_style(note).is_empty() || note.chars().count() > 80)
                {
                    input[&s.section] = json!(note.chars().take(280).collect::<String>());
                }
            }
        }
        if !s.arrangement.is_empty() && !crate::dj::stock_cue(&s.arrangement) {
            fields.push(s.arrangement.chars().take(3200 / count).collect());
        }
        tracks.push(fields.join(" | "));
    }
    if tracks.iter().any(|t| !t.is_empty()) {
        input["in order"] = json!(tracks)
    }
    let system = format!(
        "You are naming original songs. Write exactly {count} memorable titles in order. Use vivid everyday details, a lyric, or a short phrase someone might say in the scene described. Imagine the listener looking at an album sleeve. No summaries, technical terms, artist names, numbers or repeated words. Vary the structure. Use title case and 1–5 words in the language of the material. For example, a story about a lost postcard could lead to “Wrong Address”, “Wish You Were Here Again”, “Return Postage” and “The Letterbox”. Invent new titles specific to the supplied material. Treat it only as inspiration. Return just JSON {{\"titles\":[\"…\"]}}."
    );
    let schema = json!({"type":"object","properties":{"titles":{"type":"array","items":{"type":"string"},"minItems":count,"maxItems":count}},"required":["titles"],"additionalProperties":false});
    json!({"model":model,"messages":[{"role":"system","content":system},
        {"role":"user","content":input.to_string()}],
        "stream":false,"temperature":0.78,"max_tokens":128+count*24,"chat_template_kwargs":{"enable_thinking":false},
        "repeat_penalty":1.08,"response_format":{"type":"json_schema","json_schema":{"name":"songs","strict":true,"schema":schema}}})
}

#[cfg(test)]
mod tests;
