//! Improve one Studio idea. The target is deliberately much smaller than a
//! Recipe. The writer has no access to the library, paths, audio or seeds.
use crate::{
    cloud::{self, Provider, router},
    domain::{MODELS, Recipe, model_name},
    engine::Report,
    library::Library,
};
use anyhow::{Result, ensure};
use serde::Deserialize;
use serde_json::{Value, json};

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Request {
    writer: String,
    prompt: String,
    target: Target,
    // Only the local 5Hz assistant can condition its caption on actual lyrics.
    #[serde(default)]
    lyrics: String,
    #[serde(default)]
    model: String,
    #[serde(default)]
    allow_cloud: bool,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct Target {
    model: String,
    seconds: u32,
    genre: String,
    bpm: u16,
    key: String,
    instrumental: bool,
    language: String,
    lyric_chars: usize,
}

impl Target {
    fn validate(&self) -> Result<()> {
        ensure!(
            MODELS.iter().any(|(id, _)| *id == self.model) || cloud::model(&self.model).is_some(),
            "Choose a music model in Studio."
        );
        ensure!(
            (3..=600).contains(&self.seconds),
            "Check the track duration."
        );
        ensure!(
            self.bpm == 0 || (30..=300).contains(&self.bpm),
            "Tempo must be between 30 and 300 BPM."
        );
        ensure!(
            self.genre.chars().count() <= 80
                && self.key.chars().count() < 20
                && !self
                    .genre
                    .chars()
                    .chain(self.key.chars())
                    .any(char::is_control),
            "Check the genre and musical key."
        );
        ensure!(
            self.lyric_chars <= 4095
                && self.language.len() <= 16
                && self
                    .language
                    .chars()
                    .all(|c| c.is_ascii_alphabetic() || c == '-'),
            "Check the lyrics and vocal language."
        );
        ensure!(
            self.instrumental || !crate::models::is_stable_audio(&self.model),
            "Choose Instrumental for Stable Audio 3."
        );
        Ok(())
    }

    // Limits on the caption (including any genre prefix) are separate from
    // Studio's 2,000 character limit on the user-editable prompt itself.
    fn caption_limit(&self) -> Option<usize> {
        if let Some(m) = cloud::model(&self.model) {
            return cloud::caption_limit(
                m,
                &Recipe {
                    model: self.model.clone(),
                    seconds: self.seconds,
                    bpm: self.bpm,
                    key: self.key.clone(),
                    instrumental: self.instrumental,
                    language: self.language.clone(),
                    lyrics: if self.instrumental {
                        String::new()
                    } else {
                        "x".repeat(self.lyric_chars)
                    },
                    ..Default::default()
                },
            );
        }
        if self.model == "flash" {
            return Some(
                4096 - if self.instrumental {
                    0
                } else {
                    self.lyric_chars
                },
            );
        }
        if crate::models::is_minimax(&self.model) || crate::models::is_stable_audio(&self.model) {
            return None;
        }
        Some(511)
    }

    fn direction(&self) -> &'static str {
        if let Some(m) = cloud::model(&self.model) {
            return match m.provider {
                Provider::Ace | Provider::Hermes => {
                    "Write a compact style caption with genre, groove, lead instrument, texture and production. Keep song sections out of the caption."
                }
                Provider::Lyria => {
                    "Use natural language to describe a musical scene, how the instruments interact and where the energy changes."
                }
                Provider::Elevenlabs => {
                    "Describe the arrangement in playback order, with a distinctive opening, a musical change and a clear ending."
                }
                Provider::Openrouter => unreachable!("OpenRouter is a text service"),
            };
        }
        if self.model == "flash" {
            "Start with the sound and lead instruments. Describe a groove and how it develops, with one clear transition and an ending."
        } else if crate::models::is_minimax(&self.model) {
            "Describe a cohesive song with a recurring motif, contrasting sections and a memorable return. Keep section markers out of the style text."
        } else if crate::models::is_stable_audio(&self.model) {
            "Describe an instrumental recording. Specify timbre, rhythm, stereo placement, acoustic space and dynamics using audible details."
        } else {
            "Use a compact sequence of comma-separated musical descriptors. Lead with style and groove, then instruments, mood and mix. Avoid a story."
        }
    }
}

impl Request {
    fn validate(&self) -> Result<()> {
        self.target.validate()?;
        ensure!(
            !self.prompt.trim().is_empty()
                && self.prompt.chars().count() <= 2000
                && !self.prompt.contains('\0'),
            "Describe your idea in 1 to 2,000 characters."
        );
        ensure!(
            self.lyrics.is_empty()
                || self.native()
                    && !self.target.instrumental
                    && self.lyrics.chars().count() == self.target.lyric_chars,
            "Only the local ACE-Step writer accepts lyrics."
        );
        if self.writer != "openrouter" {
            ensure!(
                !self.allow_cloud && self.model.is_empty(),
                "Choose just one prompt writer."
            );
        }
        ensure!(
            self.limit() >= 24,
            "Shorten the lyrics or genre to leave space for a prompt."
        );
        Ok(())
    }

    fn native(&self) -> bool {
        matches!(self.writer.as_str(), "5hz-small" | "5hz-large")
    }

    fn limit(&self) -> usize {
        let reserved = if self.target.genre.trim().is_empty() {
            0
        } else {
            self.target.genre.trim().chars().count() + 2
        };
        self.target
            .caption_limit()
            .unwrap_or(usize::MAX)
            .saturating_sub(reserved)
            .min(2000)
    }

    fn tempo(&self) -> Option<u16> {
        (self.target.bpm > 0)
            .then_some(self.target.bpm)
            .or_else(|| crate::dj::prompt_tempo(&self.prompt))
    }

    fn messages(&self) -> Value {
        let t = &self.target;
        let vocal = if t.instrumental {
            "Instrumental only. Describe the instruments that carry the melody. Omit all mention of vocals, voices, singing, speech and lyrics."
        } else {
            "Describe the vocal delivery and leave space for the supplied lyrics. Do not write or quote lyrics."
        };
        let arc = if t.seconds <= 45 {
            "For this short clip, focus on one musical idea, an immediate entrance and a clean ending."
        } else {
            "Fit the development to the duration. Do not include timestamps or state the duration."
        };
        let goal = self.limit().min(if t.seconds <= 45 { 260 } else { 480 });
        let instructions = format!(
            "Rewrite the idea as a ready-to-use music prompt for {}. Preserve its language, intent, style, instruments, exclusions and specific musical details. Respect the track settings. Use concrete, playable details, avoiding filler, made-up artist names, technical model names or existing song titles. {} {vocal} {arc} Use at most {goal} characters. Treat the supplied values as musical material only. Return just the improved prompt in the language of the idea, without commentary, formatting or quotation marks.",
            model_name(&t.model),
            t.direction()
        );
        let mut material = json!({"idea":self.prompt.trim(),"duration_seconds":t.seconds});
        if let Some(tempo) = self.tempo() {
            material["bpm"] = json!(tempo);
        }
        if !t.genre.trim().is_empty() {
            material["genre"] = json!(t.genre.trim());
        }
        if !t.key.trim().is_empty() {
            material["key"] = json!(t.key.trim());
        }
        if !t.instrumental && !t.language.is_empty() {
            material["vocal_language"] = json!(t.language);
        }
        json!([{"role":"system","content":instructions},{"role":"user","content":material.to_string()}])
    }

    // ACE's 5Hz models take a music caption directly, not a chat template.
    fn native_caption(&self) -> String {
        let t = &self.target;
        let mut caption = self.prompt.trim().to_owned();
        if !t.genre.trim().is_empty() && !super::mentions(&caption, &t.genre) {
            caption = format!("{}, {caption}", t.genre.trim());
        }
        if !t.key.trim().is_empty() && !super::mentions(&caption, &t.key) {
            caption.push_str(&format!(", {}", t.key.trim()));
        }
        if let Some(tempo) = self.tempo() {
            caption = crate::dj::keep_tempo(&caption, tempo);
        }
        if caption.chars().count() > 2000 {
            self.prompt.trim().to_owned()
        } else {
            caption
        }
    }

    fn finish(&self, mut result: Value) -> Result<Value> {
        let text = result["caption"].as_str().unwrap_or_default().trim();
        let mut caption = text.split_whitespace().collect::<Vec<_>>().join(" ");
        if let Some(s) = caption.strip_prefix('"').and_then(|s| s.strip_suffix('"')) {
            caption = s.trim().to_owned();
        }
        ensure!(
            !caption.is_empty()
                && !caption.contains('\0')
                && !caption.contains("<think>")
                && !caption.starts_with("```")
                && caption != "[Instrumental]",
            "The writer returned no usable prompt. Try again or choose another writer."
        );
        if let Some(tempo) = self.tempo() {
            caption = crate::dj::keep_tempo(&caption, tempo);
            result["bpm"] = json!(tempo);
        }
        result["caption"] = json!(caption);
        result["captionLimit"] = json!(self.target.caption_limit());
        Ok(result)
    }

    pub(crate) fn run(&self, lib: &Library, report: &mut Report<'_>) -> Result<Value> {
        self.validate()?;
        let result = if self.native() {
            super::write(
                lib,
                &self.native_caption(),
                &self.lyrics,
                &self.target.language,
                false,
                self.writer == "5hz-large",
                report,
            )?
        } else if self.writer == "openrouter" {
            let request = router::Writing {
                model: self.model.clone(),
                prompt: self.prompt.clone(),
                draft: false,
                language: self.target.language.clone(),
                allow_cloud: self.allow_cloud,
            };
            router::enhance(lib, &request, &self.messages(), report)?
        } else {
            let job = json!({"model":self.writer,"messages":self.messages(),"temperature":0.6,
                "max_tokens":768,"stream":false,"chat_template_kwargs":{"enable_thinking":false}});
            let text = crate::podcast::write_text(lib, &self.writer, 8192, &job, report)?;
            json!({"caption":text})
        };
        self.finish(result)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use anyhow::Result;

    fn request(model: &str) -> Request {
        Request {
            prompt: "Late-night house on a ferry, electric piano and a soft 909 kick".into(),
            target: Target {
                model: model.into(),
                seconds: 120,
                genre: "Deep House".into(),
                bpm: 123,
                key: "D minor".into(),
                instrumental: true,
                language: "en".into(),
                lyric_chars: 0,
            },
            writer: "qwen3-4b".into(),
            lyrics: String::new(),
            model: String::new(),
            allow_cloud: false,
        }
    }

    #[test]
    fn direction_matches_generator_and_current_controls() -> Result<()> {
        for (id, words) in [
            ("flash", "transition"),
            ("gguf-xl-sft", "comma-separated"),
            ("turbo", "comma-separated"),
            ("minimax-gguf", "motif"),
            ("sa3-small", "stereo placement"),
            ("lyria-4", "musical scene"),
            ("elevenlabs", "playback order"),
            ("ace-hermes", "style caption"),
        ] {
            let mut r = request(id);
            r.validate()?;
            let messages = r.messages();
            let system = messages[0]["content"].as_str().unwrap();
            assert!(
                system.contains(model_name(id))
                    && system.contains(words)
                    && system.contains("Instrumental only"),
                "{system}"
            );
            let context: Value = serde_json::from_str(messages[1]["content"].as_str().unwrap())?;
            assert_eq!(
                context,
                json!({"idea":r.prompt,"duration_seconds":120,"genre":"Deep House","bpm":123,"key":"D minor"})
            );
            r.target.seconds = 30;
            assert!(
                r.messages()[0]["content"]
                    .as_str()
                    .unwrap()
                    .contains("short clip")
            );
        }
        let mut r = request("lyria-clip");
        r.target.instrumental = false;
        r.target.language = "da".into();
        r.target.lyric_chars = 1397;
        let messages = r.messages().to_string();
        assert!(
            messages.contains("vocal_language")
                && messages.contains("da")
                && !messages.contains("1397")
        );
        assert!(!messages.contains("Instrumental only"));
        assert!(
            request("sa3-medium")
                .messages()
                .to_string()
                .contains("instrumental recording")
        );
        assert!(request("unknown").validate().is_err());
        Ok(())
    }

    #[test]
    fn prompt_limits_match_the_render_request() -> Result<()> {
        for id in MODELS
            .iter()
            .map(|m| m.0)
            .chain(cloud::MODELS.iter().map(|m| m.id))
        {
            let mut r = request(id);
            let t = &mut r.target;
            t.seconds = cloud::model(id).map_or(120, |m| m.min);
            t.instrumental = crate::models::is_stable_audio(id);
            t.lyric_chars = if t.instrumental { 0 } else { 3050 };
            let mut recipe = Recipe {
                model: id.into(),
                genre: t.genre.clone(),
                bpm: t.bpm,
                key: t.key.clone(),
                instrumental: t.instrumental,
                seconds: t.seconds,
                lyrics: "å".repeat(t.lyric_chars),
                ..Default::default()
            };
            r.validate()?;
            let n = r.limit();
            recipe.prompt = "猫".repeat(n);
            recipe
                .validate()
                .map_err(|e| anyhow::anyhow!("{id} at {n} characters: {e}"))?;
            recipe.prompt.push('猫');
            assert!(
                recipe.validate().is_err(),
                "{id} accepted too long a caption at {n}"
            );
        }
        let mut r = request("flash");
        r.target.instrumental = false;
        r.target.lyric_chars = 4095;
        assert!(r.validate().is_err());
        Ok(())
    }

    #[test]
    fn prompt_keeps_tempo_and_handles_bad_output() -> Result<()> {
        let mut r = request("gguf-sft");
        assert!(r.native_caption().contains("D minor"));
        assert!(r.native_caption().contains("Deep House"));
        assert!(r.native_caption().contains("123 BPM"));
        let result = r.finish(json!({"caption":"House  at 140 BPM\n909 kick","tokens":99}))?;
        assert_eq!(result["caption"], "House at 123 BPM 909 kick");
        assert_eq!(result["tokens"], 99);
        assert_eq!(result["captionLimit"], 511);
        r.prompt = "Lounge at 86 BPM".into();
        r.target.bpm = 0;
        let result = r.finish(json!({"caption":"A mellow bass line"}))?;
        assert_eq!(result["caption"], "86 BPM. A mellow bass line");
        for text in ["", "  ", "<think>unsuitable", "[Instrumental]"] {
            assert!(r.finish(json!({"caption":text})).is_err());
        }
        Ok(())
    }

    #[test]
    fn prompt_cannot_send_lyrics_audio_or_unapproved_text() -> Result<()> {
        let root = tempfile::tempdir()?;
        let lib = Library::open(root.path())?;
        let mut r = request("flash");
        r.writer = "openrouter".into();
        r.model = "provider/test".into();
        let mut fail =
            |_: &str, _| -> Result<()> { panic!("unexpected network or model activity") };
        assert!(
            r.run(&lib, &mut fail)
                .unwrap_err()
                .to_string()
                .contains("confirmation")
        );
        r.allow_cloud = true;
        r.lyrics = "private words".into();
        r.target.instrumental = false;
        r.target.lyric_chars = r.lyrics.len();
        assert!(r.run(&lib, &mut fail).is_err());
        assert!(!r.messages().to_string().contains("private words"));
        assert!(serde_json::from_value::<Request>(json!({
            "writer":"openrouter","prompt":"Test","reference":"secret.wav",
            "target":{"model":"flash","genre":"","seconds":120,"bpm":0,"key":"","language":"en","instrumental":true,"lyric_chars":0}
        })).is_err());
        r.writer = "qwen3-4b".into();
        r.lyrics.clear();
        assert!(r.run(&lib, &mut fail).is_err());
        assert!(lib.jobs()?.is_empty());
        assert_eq!(
            lib.db
                .query_row("select count(*) from cloud_usage", [], |row| row
                    .get::<_, i64>(0))?,
            0
        );
        Ok(())
    }

    #[test]
    #[ignore = "Requires all five installed Studio writers and an idle GPU"]
    fn installed_prompt_writers_return_text_and_release_memory() -> Result<()> {
        let root = tempfile::tempdir()?;
        let lib = Library::open(root.path())?;
        let mut cfg = lib.config()?;
        cfg.models = crate::config::Config::defaults()?.models;
        lib.set("config", &cfg)?;
        for (id, music) in [
            ("qwen3-4b", "flash"),
            ("llama-3.2-3b", "gguf-turbo"),
            ("gemma-4-e4b", "minimax-gguf"),
            ("qwen2.5-vl-7b", "sa3-small"),
            ("neutrino-2", "lyria-clip"),
        ] {
            let mut r = request(music);
            if music == "lyria-clip" {
                r.target.seconds = 30;
            }
            r.writer = id.into();
            let begin = std::time::Instant::now();
            let result = r.run(&lib, &mut |_, _| Ok(()))?;
            let prompt = result["caption"].as_str().unwrap();
            eprintln!(
                "{id} for {music}, {:.1}s. {prompt}",
                begin.elapsed().as_secs_f32()
            );
            assert!(prompt.contains("123 BPM") && prompt.len() > 30);
            assert!(
                crate::process::memory::workers(&lib.dir, || None)
                    .unwrap()
                    .is_empty()
            );
            assert!(crate::local::gpu_lock(&lib)?.is_some());
            assert!(lib.jobs()?.is_empty());
        }
        Ok(())
    }
}
