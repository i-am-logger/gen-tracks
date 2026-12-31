//! Plan a series of individual songs. Only four editable fields per song cross
//! the review boundary. Model, reference, seed policy, lyrics and tuning are
//! always taken from the user's Studio recipe, never from a text writer.
mod palette;
mod writer;

use crate::{
    dj,
    domain::{Recipe, random_seed},
    engine::Report,
    library::{Library, checked_name},
    titles::{self, Names, Source},
};
use anyhow::{Result, ensure};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

#[derive(Debug, Copy, Clone, PartialEq, Eq, Deserialize, Serialize, clap::ValueEnum)]
#[serde(rename_all = "lowercase")]
pub enum Mode {
    Collection,
    Album,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Request {
    pub recipe: Recipe,
    pub mode: Mode,
    pub count: u32,
    pub diversity: u8,
    #[serde(default)]
    pub writer: String,
    #[serde(default)]
    pub remote: String,
    #[serde(default)]
    pub allow_cloud: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Plan {
    pub mode: Mode,
    pub name: String,
    pub diversity: u8,
    pub tracks: Vec<Song>,
    /// One-based track numbers where the planner kept the original musical
    /// direction because a writer returned an empty or repeated caption.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub instant_prompts: Vec<usize>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Song {
    pub title: String,
    pub prompt: String,
    pub bpm: u16,
    pub key: String,
}

fn check(recipe: &Recipe, count: u32, diversity: u8) -> Result<()> {
    ensure!(
        (2..=100).contains(&count),
        "Choose 2 to 100 tracks for a collection or album."
    );
    ensure!(diversity <= 100, "Choose a diversity from 0 to 100.");
    ensure!(
        recipe.change.is_none(),
        "Use Variations to edit a section of an existing song."
    );
    recipe.validate()
}

fn signature(text: &str) -> String {
    text.chars()
        .filter(|c| c.is_alphanumeric())
        .flat_map(char::to_lowercase)
        .collect()
}

fn pinned(recipe: &Recipe) -> (Option<u16>, Option<String>) {
    let bpm = if recipe.bpm == 0 {
        dj::prompt_tempo(&recipe.prompt)
    } else {
        Some(recipe.bpm)
    };
    let key = if recipe.key.trim().is_empty() {
        dj::explicit_key(&recipe.prompt)
    } else {
        Some(recipe.key.trim().to_owned())
    };
    (bpm, key)
}

impl Plan {
    /// Revalidate after review, including edited plans loaded by the CLI.
    pub fn validate(&self, recipe: &Recipe, count: u32) -> Result<()> {
        check(recipe, count, self.diversity)?;
        checked_name(&self.name)?;
        ensure!(
            !self.name.chars().any(char::is_control),
            "Use a single line for the name."
        );
        ensure!(
            self.tracks.len() == count as usize,
            "Review one song for each track in the batch."
        );
        let titles = self
            .tracks
            .iter()
            .map(|t| t.title.clone())
            .collect::<Vec<_>>();
        titles::validate(&titles, count as usize)?;
        let mut seen = HashSet::new();
        let (bpm, key) = pinned(recipe);
        for (index, song) in self.tracks.iter().enumerate() {
            let n = index + 1;
            let id = signature(&song.prompt);
            ensure!(
                !id.is_empty() && seen.insert(id),
                "Track {n} needs its own prompt."
            );
            ensure!(
                bpm.is_none_or(|v| v == song.bpm)
                    && key.as_ref().is_none_or(|v| v == song.key.trim()),
                "Track {n} conflicts with the tempo or key set in Studio."
            );
            let mut take = recipe.clone();
            self.apply(&mut take, index);
            take.validate()
                .map_err(|e| anyhow::anyhow!("Track {n} · {e}"))?;
        }
        Ok(())
    }

    pub fn apply(&self, take: &mut Recipe, index: usize) {
        let song = &self.tracks[index];
        take.title = song.title.trim().to_owned();
        take.prompt = song.prompt.trim().to_owned();
        take.bpm = song.bpm;
        take.key = song.key.trim().to_owned();
        if self.mode == Mode::Album {
            take.album = self.name.trim().to_owned();
        }
    }
}

impl Request {
    pub fn preview(&self, lib: &Library, report: &mut Report<'_>) -> Result<serde_json::Value> {
        let plan = self.plan(lib, report)?;
        let (tempo, key) = pinned(&self.recipe);
        let mut song = self.recipe.clone();
        let limits = (0..plan.tracks.len())
            .map(|index| {
                plan.apply(&mut song, index);
                song.caption_limit()
            })
            .collect::<Vec<_>>();
        Ok(
            serde_json::json!({"plan":plan,"tempoLocked":tempo.is_some(),"keyLocked":key.is_some(),"captionLimits":limits}),
        )
    }

    pub fn plan(&self, lib: &Library, report: &mut Report<'_>) -> Result<Plan> {
        let r = &self.recipe;
        check(r, self.count, self.diversity)?;
        let name = if r.title.trim().is_empty() {
            let kind = match self.mode {
                Mode::Collection => "Collection",
                Mode::Album => "Album",
            };
            format!("{} {kind}", r.genre.trim()).trim().to_owned()
        } else {
            checked_name(&r.title)?.to_owned()
        };
        ensure!(
            !name.chars().any(char::is_control),
            "Use a single line for the name."
        );
        let seed = match r.seed {
            Some(v) => v,
            None => random_seed()?,
        };
        let mut tracks = palette::arrange(self, seed);
        let instant_prompts = if !self.writer.is_empty() && self.writer != "instant" {
            writer::write(self, &mut tracks, lib, report)?
        } else {
            Vec::new()
        };
        let mut names = Names::library(&lib.db)?;
        for song in &mut tracks {
            let source = Source {
                note: song
                    .prompt
                    .strip_prefix(r.prompt.trim())
                    .unwrap_or(&song.prompt)
                    .to_owned(),
                ..Source::song(r)
            };
            song.title = if song.title.trim().is_empty() {
                names.pick(&source)
            } else {
                names.suggestion(&song.title, &source)
            };
        }
        let plan = Plan {
            mode: self.mode,
            name,
            diversity: self.diversity,
            tracks,
            instant_prompts,
        };
        plan.validate(r, self.count)?;
        Ok(plan)
    }
}

#[derive(Debug, clap::Args)]
pub struct BatchOptions {
    /// Create distinct songs. Omit for variations of the same prompt.
    #[arg(long, value_enum, conflicts_with_all = ["compare", "from_plan"])]
    pub mode: Option<Mode>,
    /// How far the songs can diverge within the genre (0–100).
    #[arg(long, requires = "mode", value_parser = clap::value_parser!(u8).range(0..=100))]
    diversity: Option<u8>,
    /// Print the editable song plan without queuing audio or creating a playlist.
    #[arg(long, requires = "mode", conflicts_with = "enqueue")]
    pub plan: bool,
    /// Use an edited plan from --plan with the same music settings. No text requests.
    #[arg(long, conflicts_with = "compare")]
    pub from_plan: Option<std::path::PathBuf>,
    /// Installed local text writer ID. Defaults to the instant offline planner.
    #[arg(long, requires = "mode", conflicts_with = "openrouter")]
    writer: Option<String>,
    /// Model ID on OpenRouter. Sends the brief and musical direction, up to 10 tracks per request.
    #[arg(long, requires_all = ["mode","allow_cloud"])]
    openrouter: Option<String>,
}

impl BatchOptions {
    pub fn prepare(&self, lib: &Library, recipe: &Recipe, count: u32) -> Result<Option<Plan>> {
        if let Some(path) = &self.from_plan {
            let plan: Plan = serde_json::from_slice(&std::fs::read(path)?)?;
            ensure!(
                count == 1 || count as usize == plan.tracks.len(),
                "The track count must match the plan."
            );
            plan.validate(recipe, plan.tracks.len() as u32)?;
            return Ok(Some(plan));
        }
        let Some(mode) = self.mode else {
            return Ok(None);
        };
        ensure!(
            self.writer.as_deref() != Some("openrouter"),
            "Use --openrouter with a model ID and --allow-cloud."
        );
        let request = Request {
            recipe: recipe.clone(),
            mode,
            count,
            diversity: self
                .diversity
                .unwrap_or(if mode == Mode::Album { 45 } else { 75 }),
            writer: if self.openrouter.is_some() {
                "openrouter".into()
            } else {
                self.writer.clone().unwrap_or_default()
            },
            remote: self.openrouter.clone().unwrap_or_default(),
            allow_cloud: self.openrouter.is_some(),
        };
        let plan = request.plan(lib, &mut |stage, progress| {
            if !stage.is_empty() {
                eprintln!("{}", serde_json::json!({"stage":stage,"progress":progress}));
            }
            Ok(())
        })?;
        Ok(Some(plan))
    }
}

#[cfg(test)]
mod tests;
