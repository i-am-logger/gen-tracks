use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{
    fs::File,
    io::Read,
    path::PathBuf,
    time::{SystemTime, UNIX_EPOCH},
};

pub fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as i64
}

pub fn random_seed() -> Result<u32> {
    let mut bytes = [0; 4];
    File::open("/dev/urandom")?.read_exact(&mut bytes)?;
    Ok(u32::from_ne_bytes(bytes) & 0x7fff_ffff)
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Reference {
    pub path: PathBuf,
    pub title: String,
    pub offset: Option<u32>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Recipe {
    pub title: String,
    /// Keep the album tag on retries, even if the playlist is renamed.
    #[serde(skip_serializing_if = "String::is_empty")]
    pub album: String,
    pub prompt: String,
    pub model: String,
    pub genre: String,
    pub seconds: u32,
    pub instrumental: bool,
    pub lyrics: String,
    pub language: String,
    pub bpm: u16,
    pub key: String,
    pub seed: Option<u32>,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub same_seed: bool,
    pub reference: Option<Reference>,
    /// A creative relationship, independent of the optional audio input.
    pub parent: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub change: Option<crate::rework::Change>,
    pub settings: Option<crate::tuning::Tuning>,
}

impl Default for Recipe {
    fn default() -> Self {
        Self {
            title: String::new(),
            album: String::new(),
            prompt: String::new(),
            model: "flash".into(),
            genre: String::new(),
            seconds: 120,
            instrumental: true,
            lyrics: String::new(),
            language: "en".into(),
            bpm: 0,
            key: String::new(),
            seed: None,
            same_seed: false,
            reference: None,
            parent: None,
            change: None,
            settings: None,
        }
    }
}

pub const MODELS: [(&str, &str); 12] = [
    ("flash", "ACE Music Flash"),
    ("turbo", "ACE-Step Turbo"),
    ("xl-sft", "ACE-Step XL SFT"),
    ("xl-turbo", "ACE-Step XL Turbo"),
    ("sft", "ACE-Step SFT"),
    ("minimax", "MiniMax Music 3"),
    ("minimax-gguf", "MiniMax Music 3 GGUF"),
    ("gguf-turbo", "ACE-Step Turbo GGUF"),
    ("gguf-sft", "ACE-Step SFT GGUF"),
    ("gguf-xl-sft", "ACE-Step XL SFT GGUF"),
    ("sa3-small", "Stable Audio 3 Small Music"),
    ("sa3-medium", "Stable Audio 3 Medium"),
];

pub fn model_name(id: &str) -> &'static str {
    if id == crate::dj::MIX {
        return "DJ set";
    }
    MODELS
        .iter()
        .chain(crate::models::ARTWORK_MODELS.iter())
        .find(|m| m.0 == id)
        .map(|m| m.1)
        .or_else(|| crate::cloud::model(id).map(|m| m.name))
        .unwrap_or("Imported")
}

impl Recipe {
    pub fn validate(&self) -> Result<()> {
        let cloud = crate::cloud::model(&self.model);
        if cloud.is_none() {
            ensure!(MODELS.iter().any(|m| m.0 == self.model), "Unknown model");
            self.tuning().validate(&self.model)?;
        }
        let minimax = crate::models::is_minimax(&self.model);
        let stable = crate::models::is_stable_audio(&self.model);
        if stable {
            ensure!(
                self.instrumental,
                "Stable Audio 3 supports instrumental prompts only. Choose a model with lyrics to sing these words."
            );
            ensure!(
                self.change.is_some() || (10..=300).contains(&self.seconds),
                "Choose 10 to 300 seconds for Stable Audio 3."
            );
        }
        if minimax {
            ensure!(
                (10..=300).contains(&self.seconds),
                "MiniMax Music 3 supports 10 to 300 seconds."
            );
        }
        if self.change.is_some() {
            ensure!(
                self.model != "flash" && !minimax && cloud.is_none(),
                "Use ACE-Step or Stable Audio 3 to extend or replace a section."
            );
            ensure!(
                self.parent.is_some() && self.reference.is_none(),
                "Choose one source track without a separate reference."
            );
            ensure!(
                !self.tuning().thinking,
                "Section editing does not use a language model."
            );
        }
        if let Some(reference) = &self.reference {
            ensure!(
                self.model != "flash" && !minimax && !stable,
                "Choose an ACE-Step model for local reference audio."
            );
            ensure!(
                reference.path.is_absolute()
                    && reference.path.is_file()
                    && crate::audio::audio_file(&reference.path),
                "Reference file missing or unsupported. Choose a local audio file."
            );
        }
        ensure!(
            cloud.is_some()
                || minimax
                || stable
                || self.model == "flash"
                || self.caption().chars().count() < 512,
            "ACE-Step prompts including genre must be under 512 characters."
        );
        ensure!(
            !self.prompt.trim().is_empty(),
            "Describe your track before generating."
        );
        ensure!(
            self.prompt.chars().count() <= 2000,
            "Keep the prompt within 2,000 characters."
        );
        ensure!(
            self.title.chars().count() <= 180 && self.genre.chars().count() <= 80,
            "Shorten the title or genre."
        );
        ensure!(
            self.instrumental || !self.lyrics.trim().is_empty(),
            "Add lyrics or choose Instrumental."
        );
        ensure!(
            self.lyrics.chars().count() <= 4095,
            "Keep lyrics under 4,096 characters."
        );
        ensure!(
            self.model != "flash"
                || self.caption().chars().count()
                    + if self.instrumental {
                        0
                    } else {
                        self.lyrics.chars().count()
                    }
                    <= 4096,
            "Flash accepts 4,096 characters across prompt and lyrics."
        );
        ensure!(
            cloud.is_some()
                || (if self.change.is_some() { 3 } else { 10 }..=600).contains(&self.seconds),
            "Choose a duration from 10 to 600 seconds."
        );
        ensure!(
            self.bpm == 0 || (30..=300).contains(&self.bpm),
            "Tempo must be between 30 and 300 BPM."
        );
        ensure!(
            !self.same_seed || self.seed.is_some(),
            "Choose a number for a fixed seed."
        );
        ensure!(
            self.seed.is_none_or(|n| n <= 0x7fff_ffff),
            "Seed must be between 0 and 2147483647."
        );
        ensure!(
            self.language.len() <= 16
                && self
                    .language
                    .chars()
                    .all(|c| c.is_ascii_alphabetic() || c == '-'),
            "Invalid vocal language."
        );
        ensure!(
            self.key.chars().count() < 20 && !self.key.chars().any(char::is_control),
            "Invalid musical key."
        );
        ensure!(
            self.album.chars().count() <= 90 && !self.album.chars().any(char::is_control),
            "Use a single line of up to 90 characters for the album name."
        );
        for field in [&self.title, &self.genre, &self.prompt, &self.lyrics] {
            ensure!(
                !field.contains('\0'),
                "Remove null characters from the track."
            );
        }
        if let Some(m) = cloud {
            crate::cloud::validate(m, self)?;
        }
        Ok(())
    }

    /// The model's caption budget includes the genre prefix. Studio also
    /// limits the editable part of every prompt to 2,000 characters.
    pub(crate) fn caption_limit(&self) -> Option<usize> {
        if let Some(model) = crate::cloud::model(&self.model) {
            return crate::cloud::caption_limit(model, self);
        }
        if self.model == "flash" {
            let lyrics = if self.instrumental {
                0
            } else {
                self.lyrics.chars().count()
            };
            return Some(4096usize.saturating_sub(lyrics));
        }
        if crate::models::is_minimax(&self.model) || crate::models::is_stable_audio(&self.model) {
            return None;
        }
        Some(511)
    }

    pub fn caption(&self) -> String {
        let prompt = self.prompt.trim();
        let genre = self.genre.trim();
        if genre.is_empty() || crate::assist::mentions(prompt, genre) {
            prompt.to_owned()
        } else {
            format!("{genre}, {prompt}")
        }
    }

    pub fn display_title(&self) -> String {
        if !self.title.trim().is_empty() {
            return self.title.trim().to_owned();
        }
        crate::titles::Source::song(self).first()
    }

    pub fn take(&self, offset: u32, count: u32) -> Result<Self> {
        let mut recipe = self.clone();
        if count > 1 && !self.title.trim().is_empty() {
            let suffix = format!(" · {:02}", offset + 1);
            recipe.title = self
                .display_title()
                .chars()
                .take(180 - suffix.chars().count())
                .collect::<String>()
                + &suffix;
        }
        if self.instrumental {
            recipe.lyrics.clear();
        }
        if crate::cloud::model(&self.model).is_some() {
            return Ok(recipe);
        }
        recipe.seed = Some(match self.seed {
            Some(s) if self.same_seed => s,
            Some(s) => (s + offset) & 0x7fff_ffff,
            None => random_seed()?,
        });
        Ok(recipe)
    }
}

#[derive(Debug, Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Metadata {
    #[serde(skip_serializing_if = "String::is_empty")]
    pub kind: String,
    pub title: String,
    pub genre: String,
    pub artist: String,
    pub album: String,
    pub tags: String,
    pub notes: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub cues: Vec<crate::lyrics::Cue>,
    pub bpm: u16,
    pub key: String,
    pub cover: u8,
    pub artwork: String,
    pub favorite: bool,
    pub rating: u8,
    pub review: String,
    pub trashed: bool,
}

impl Metadata {
    pub fn patch(&self, fields: &Value) -> Result<Self> {
        let mut current = serde_json::to_value(self)?;
        for (key, field) in fields.as_object().context("Expected track fields")? {
            current[key] = field.clone();
        }
        let mut next: Self = serde_json::from_value(current)?;
        ensure!(
            matches!(next.kind.as_str(), "" | "music" | "speech" | "show"),
            "Choose music, speech or a finished show."
        );
        if next.kind == "music" {
            next.kind.clear();
        }
        next.title = next.title.trim().to_string();
        next.genre = next.genre.trim().to_string();
        ensure!(!next.title.is_empty(), "A track needs a title.");
        ensure!(
            next.title.chars().count() <= 240 && next.genre.chars().count() <= 80,
            "Shorten the title or genre."
        );
        ensure!(next.cover < 16, "Invalid cover selection.");
        ensure!(next.rating <= 5, "Rate tracks from zero to five stars.");
        ensure!(
            matches!(
                next.review.as_str(),
                "" | "shortlist" | "winner" | "archive"
            ),
            "Choose shortlist, winner, archive, or an empty review."
        );
        ensure!(next.bpm <= 999, "Invalid BPM.");
        for text in [
            &next.title,
            &next.genre,
            &next.tags,
            &next.notes,
            &next.artist,
            &next.album,
            &next.key,
        ] {
            ensure!(
                text.len() <= 32768 && !text.contains('\0'),
                "Invalid or excessively long metadata."
            );
        }
        Ok(next)
    }
}

#[derive(Debug, Default, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct Track {
    pub id: i64,
    pub path: PathBuf,
    pub added: i64,
    pub played: i64,
    pub plays: u32,
    pub batch: i64,
    pub take: u32,
    pub total: u32,
    pub source: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub dj: Option<crate::dj::Set>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub edit: Option<crate::edit::Origin>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub stem: Option<String>,
    // Shared export attenuation applied by the separator to prevent clipping.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub stem_gain: Option<f64>,
    pub meta: Metadata,
    pub recipe: Recipe,
    pub duration: f64,
    pub format: String,
    pub sample_rate: u32,
    pub channels: u8,
    pub bytes: u64,
    // One printable ASCII character per bin, including silence.
    pub wave: String,
    #[serde(skip)]
    pub attached_picture: Option<u64>,
}

impl Track {
    /// Keep command-line and saved searches aligned with TrackCollection.qml.
    pub fn search_text(&self) -> String {
        let m = &self.meta;
        let recipe = &self.recipe;
        let mut text = [
            m.title.as_str(),
            &m.artist,
            &m.album,
            &m.genre,
            &m.tags,
            &m.notes,
            &m.key,
            &m.review,
            &recipe.prompt,
            &recipe.lyrics,
            &recipe.model,
            model_name(&recipe.model),
        ]
        .join(" ");
        if m.bpm != 0 {
            text.push(' ');
            text.push_str(&m.bpm.to_string());
        }
        for cue in &m.cues {
            text.push(' ');
            text.push_str(&cue.text);
        }
        text.to_lowercase()
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct Job {
    pub id: i64,
    pub recipe: Recipe,
    pub state: String,
    pub number: u32,
    pub total: u32,
    pub batch: i64,
    pub playlist: Option<i64>,
    pub created: i64,
    pub started: i64,
    pub finished: i64,
    pub error: String,
    pub track: Option<i64>,
    pub stage: String,
    pub progress: f32,
    pub can_recover: bool,
    pub dj_set: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub extra: Option<crate::dj::Extra>,
}

#[derive(Debug, Clone, Serialize)]
pub struct Playlist {
    pub id: i64,
    pub name: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub mix: Option<i64>,
    pub members: Vec<i64>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub cues: Vec<crate::voice_cues::Cue>,
    pub rule: Option<crate::rules::Rule>,
}

#[derive(Debug, Serialize)]
pub struct Preset {
    pub id: i64,
    pub name: String,
    pub recipe: Recipe,
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn takes_get_distinct_seeds_and_titles() {
        let r = Recipe {
            title: "Sun over the hills".into(),
            prompt: "sun over the hills, brass music".into(),
            seed: Some(2_147_483_647),
            ..Recipe::default()
        };
        assert_eq!(r.take(1, 2).unwrap().title, "Sun over the hills · 02");
        assert_eq!(r.take(1, 2).unwrap().seed, Some(0));
        assert!(r.validate().is_ok());
        assert!(
            Recipe {
                instrumental: false,
                ..r
            }
            .validate()
            .is_err()
        );
    }
    #[test]
    fn metadata_cannot_redirect_files() {
        let m = Metadata {
            title: "Birds".into(),
            ..Metadata::default()
        };
        assert!(m.patch(&serde_json::json!({"path":"/tmp/file"})).is_err());
        assert!(m.patch(&serde_json::json!({"title":"  "})).is_err());
        assert_eq!(
            m.patch(&serde_json::json!({"title":"雪"})).unwrap().title,
            "雪"
        );
    }
}
