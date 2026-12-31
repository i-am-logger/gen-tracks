use super::Brief;
use crate::{Library, cloud, wait_batch};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};

#[derive(clap::Args)]
pub struct Options {
    /// Overall direction. May include a duration and Intro:, Middle: or Ending: cues.
    prompt: String,
    /// Playlist name. By default, suggest one from the brief and genre.
    #[arg(long, default_value = "")]
    title: String,
    /// Append the new recordings to an existing regular playlist. The mix includes this batch.
    #[arg(long)]
    playlist: Option<i64>,
    #[arg(long, default_value = "flash")]
    model: String,
    /// Total mix runtime (1–240). Overrides the prompt. Defaults to 60.
    #[arg(long)]
    minutes: Option<u32>,
    #[arg(long, default_value = "")]
    intro: String,
    #[arg(long, default_value = "")]
    middle: String,
    #[arg(long, default_value = "")]
    ending: String,
    #[arg(long, default_value = "")]
    genre: String,
    /// Fixed tempo. Otherwise infer it from the prompt or genre.
    #[arg(long, default_value_t = 0)]
    bpm: u16,
    /// Keep one key throughout. Otherwise move between related keys.
    #[arg(long, default_value = "")]
    key: String,
    /// Maximum length of each track (30–300 seconds).
    #[arg(long, default_value_t = 300)]
    track_seconds: u32,
    /// Preferred transition length in seconds (2–32).
    #[arg(long, default_value_t = 16)]
    crossfade: u32,
    #[arg(long)]
    seed: Option<u32>,
    /// Reuse the provided seed for every local track, including any bridges.
    #[arg(long, requires = "seed")]
    same_seed: bool,
    /// JSON overrides for saved local model settings.
    #[arg(long)]
    settings: Option<String>,
    /// A JSON list of {title, arrangement} entries, or a reviewed DJ plan.
    #[arg(long, conflicts_with = "openrouter")]
    ideas: Option<std::path::PathBuf>,
    /// Propose track names and arrangements in a text-only preview.
    #[arg(long,requires_all=["plan","allow_cloud"])]
    openrouter: Option<String>,
    /// Preview timing, prompts and count without queueing. Offline by default.
    #[arg(long, conflicts_with = "enqueue")]
    plan: bool,
    /// Queue the playlist and mix without waiting.
    #[arg(long)]
    enqueue: bool,
    /// Authorize cloud tracks or an OpenRouter preview and possible charges.
    #[arg(long)]
    allow_cloud: bool,
}

impl Options {
    pub fn execute(self, lib: &mut Library) -> Result<Value> {
        let ideas = if let Some(path) = self.ideas {
            let raw: Value = serde_json::from_reader(std::fs::File::open(path)?)?;
            // Only import the musical edits. A saved plan cannot change the
            // provider, duration, consent or any other generation settings.
            if let Some(parts) = raw["parts"].as_array() {
                parts
                    .iter()
                    .map(|part| {
                        serde_json::from_value(json!({
                            "title":part["recipe"]["title"],
                            "arrangement":part["arrangement"]
                        }))
                        .context("Each planned track needs a title and arrangement.")
                    })
                    .collect::<Result<Vec<_>>>()?
            } else {
                serde_json::from_value(raw)
                    .context("Choose a DJ plan or a JSON list of track ideas.")?
            }
        } else {
            vec![]
        };
        let settings = if let Some(value) = self.settings {
            ensure!(
                cloud::model(&self.model).is_none(),
                "Use --settings with local models."
            );
            let mut opts = json!(lib.saved_tuning(&self.model)?);
            let new: Value = serde_json::from_str(&value)?;
            for (key, value) in new.as_object().context("Use a JSON object for settings.")? {
                opts[key] = value.clone();
            }
            Some(serde_json::from_value(opts)?)
        } else {
            None
        };
        let plan = lib.plan_set(Brief {
            prompt: self.prompt,
            title: self.title,
            model: self.model,
            minutes: self.minutes,
            intro: self.intro,
            middle: self.middle,
            ending: self.ending,
            genre: self.genre,
            key: self.key,
            bpm: self.bpm,
            track_seconds: self.track_seconds,
            crossfade: self.crossfade,
            seed: self.seed,
            same_seed: self.same_seed,
            ideas,
            settings,
        })?;
        if let Some(model) = self.openrouter {
            let value =
                cloud::router::arrange(lib, plan, &model, self.allow_cloud, &mut |_, _| Ok(()))?;
            return Ok(value["plan"].clone());
        }
        if self.plan {
            return Ok(json!(plan));
        }
        ensure!(
            self.enqueue || lib.get::<bool>("paused")? != Some(true),
            "Queue is paused. Use resume or --enqueue."
        );
        let first = &plan.parts[0].recipe;
        cloud::authorize(first, self.allow_cloud, false)?;
        lib.config()?.check(&first.model)?;
        cloud::preflight(&lib.dir, first)?;
        let queued = lib.enqueue_set(&plan, self.allow_cloud, self.playlist)?;
        if self.enqueue {
            return Ok(json!(queued));
        }
        let mut jobs = wait_batch(lib, queued.batch)?;
        let mix = jobs
            .pop()
            .context("Missing mix job.")?
            .track
            .context("Missing mix.")?;
        let tracks = jobs
            .iter()
            .map(|j| j.track.context("Missing track."))
            .collect::<Result<Vec<_>>>()?;
        let master = lib.track(mix)?;
        Ok(
            json!({"playlist":queued.playlist,"batch":queued.batch,"mix":mix,"file":master.path,
            "duration":master.duration,"tracks":tracks,"cues":master.dj.map(|set|set.cues)}),
        )
    }
}
