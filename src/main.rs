mod analysis;
mod artwork;
mod assist;
mod audio;
mod autodj;
mod backup;
mod batch;
mod broadcast;
mod bulk;
mod cleanup;
mod cloud;
mod config;
mod controller;
mod dj;
mod domain;
mod edit;
mod engine;
mod flash;
mod folder;
mod gui;
mod import;
mod jobs;
mod library;
mod listen;
mod local;
mod lyrics;
mod media;
mod models;
mod pictures;
mod podcast;
mod process;
mod rework;
mod rules;
mod session;
mod stems;
mod step;
mod titles;
mod tuning;
mod updates;
mod voice_cues;

use anyhow::{Context, Result, ensure};
use clap::{Parser, Subcommand};
use config::data_dir;
use domain::Recipe;
use library::Library;
use serde_json::{Value, json};
use std::{fs, path::PathBuf, time::Duration};

#[derive(Parser)]
#[command(
    name = "gen-tracks",
    version = env!("GT_DISPLAY_VERSION"),
    about = "Music studio and library for local and cloud generation",
    disable_help_subcommand = true
)]
struct Cli {
    /// Write a JSON reply, including machine-readable errors on stderr.
    #[arg(long, global = true)]
    json: bool,
    #[command(subcommand)]
    action: Option<Command>,
}

#[derive(Subcommand)]
enum Cloud {
    /// List OpenRouter text models and USD input/output rates per million tokens.
    Models,
    /// Summarize this studio's cloud generations. Zero days includes all history.
    Usage {
        #[arg(long, default_value_t = 30)]
        days: u32,
    },
    /// Check if a key is saved, without contacting the provider.
    Status { provider: cloud::Provider },
    /// Read the new API key from piped standard input and store in the keyring.
    SetKey { provider: cloud::Provider },
    /// Send a read-only account or model request. Never generates music.
    Test { provider: cloud::Provider },
    /// Forget a saved API key for this library.
    Remove { provider: cloud::Provider },
}

#[derive(Subcommand)]
enum LocalModels {
    /// Search local music, artwork, speech and stem models offline.
    List(models::hardware::Query),
    /// Download, verify and enable a local model. Reuses existing installations.
    Install { model: String },
    /// Switch on an installed model without downloading anything.
    Enable { model: String },
    /// Stop new generations and pending covers for this model. Keep its files.
    Disable { model: String },
    /// Show or change the default local artwork model and automatic covers.
    Artwork {
        #[arg(long, value_parser=["flux","qwen-image"])]
        model: Option<String>,
        #[arg(long, action=clap::ArgAction::Set)]
        automatic: Option<bool>,
    },
}

#[derive(Subcommand)]
enum Command {
    /// Manage signed updates for the current user's desktop installation.
    Update {
        #[command(subcommand)]
        action: Option<updates::Request>,
    },
    /// Manage optional local models, including Hybrid Demucs for stem separation.
    Models {
        #[command(subcommand)]
        action: LocalModels,
    },
    /// Open the desktop studio and optionally import local audio.
    Open { files: Vec<PathBuf> },
    /// Manage a cloud music connection using the desktop keyring.
    Cloud {
        #[command(subcommand)]
        action: Cloud,
    },
    /// Render a local 1024px cover. Supply a prompt or use a track's saved details.
    Cover {
        #[arg(long)]
        track: Option<i64>,
        #[arg(long)]
        prompt: Option<String>,
        #[arg(long, value_parser=["flux","qwen-image"])]
        model: Option<String>,
        #[arg(long)]
        seed: Option<u32>,
        /// Assign this cover to the track. The source audio is unchanged.
        #[arg(long, requires = "track")]
        apply: bool,
    },
    /// Check all local models and FFmpeg without loading the GPU.
    Check,
    /// Create a consistent library and cover-art snapshot. Audio stays in place.
    Backup,
    /// Restore a trusted backup to a new directory with its queue paused.
    RestoreBackup {
        snapshot: PathBuf,
        destination: PathBuf,
    },
    /// Browse library metadata or filter by a search term.
    List {
        query: Option<String>,
        #[arg(long)]
        trash: bool,
    },
    /// Edit into new linked tracks. Supply trim, split, loop, join or EQ options as JSON.
    EditAudio {
        id: i64,
        #[arg(long)]
        plan: String,
    },
    /// Review a prompt enhancement or an original lyric draft. Defaults to local ACE 5Hz.
    Assist {
        prompt: String,
        /// Draft lyrics using this description.
        #[arg(long)]
        lyrics: bool,
        #[arg(long, default_value = "en")]
        language: String,
        /// Use an explicit OpenRouter text model ID. Requires --allow-cloud.
        #[arg(long, requires = "allow_cloud", conflicts_with = "large")]
        openrouter: Option<String>,
        /// Permit sending this text to OpenRouter and potential charges.
        #[arg(long)]
        allow_cloud: bool,
        /// Use the 4B planner from XL SFT GGUF or the 1.7B Python model.
        #[arg(long)]
        large: bool,
    },
    /// Read the audio and suggest genre, mood and instrumentation without changing tags.
    SuggestTags {
        id: i64,
        #[arg(long)]
        large: bool,
    },
    /// Separate with local Hybrid Demucs. Select vocals and backing, or four stems.
    Stems {
        id: i64,
        #[arg(long, default_value_t = 4)]
        count: u8,
    },
    /// Measure loudness, estimate tempo and key, optionally search the local collection.
    Analyze {
        id: i64,
        #[arg(long)]
        similar: bool,
    },
    /// Inspect a track, its recipe and its file.
    Show { id: i64 },
    /// Add files or directories by reference.
    Import {
        #[arg(required = true)]
        paths: Vec<PathBuf>,
    },
    /// Index the local ACE test_outputs directory.
    Scan,
    /// Update metadata. Pass additional fields as a JSON object with --fields.
    Edit {
        id: i64,
        #[arg(long)]
        title: Option<String>,
        #[arg(long)]
        genre: Option<String>,
        #[arg(long)]
        fields: Option<String>,
        /// Give a track one to five stars. Zero clears the rating.
        #[arg(long)]
        rating: Option<u8>,
        /// Mark a winner, shortlist, archive, or use "clear".
        #[arg(long)]
        review: Option<String>,
        /// Attach a local PNG, JPEG or WebP as the track's cover.
        #[arg(long)]
        artwork: Option<PathBuf>,
        /// Import synchronized lyrics from a UTF-8 LRC file.
        #[arg(long)]
        lrc: Option<PathBuf>,
        /// Remove synchronized lyrics from the library record.
        #[arg(long, conflicts_with = "lrc")]
        clear_lrc: bool,
    },
    /// Export a tagged FLAC, WAV or MP3 copy, LRC lyrics, or a JSON recipe.
    Export { id: i64, path: PathBuf },
    /// Export a DJ mix, its original tracks, M3U8, tracklist and CUE file.
    ExportDjSet {
        /// Library ID of the continuous mix.
        id: i64,
        destination: PathBuf,
        #[arg(long, default_value = "flac")]
        format: String,
    },
    /// List playlists in track order.
    Playlists,
    /// Create, rename or populate a playlist in the library.
    Playlist {
        #[command(subcommand)]
        action: PlaylistAction,
    },
    /// Export a selection atomically into a new directory.
    ExportMany {
        destination: PathBuf,
        #[arg(required = true)]
        ids: Vec<i64>,
        #[arg(long, default_value = "flac")]
        format: String,
        #[arg(long, default_value = "{number} - {title}")]
        pattern: String,
    },
    /// Export a playlist as M3U8.
    ExportPlaylist { id: i64, path: PathBuf },
    /// Create an instrumental playlist and one continuous, fixed-length mix.
    DjSet(Box<dj::Options>),
    /// Draft podcasts and assemble speech, station IDs and music locally.
    Podcast(podcast::cli::Options),
    /// Make a local continuous mix of the recordings in playlist order.
    MixPlaylist {
        #[command(flatten)]
        mix: dj::PlaylistMix,
        /// Preview the exact order and duration without rendering.
        #[arg(long, conflicts_with = "enqueue")]
        plan: bool,
        /// Queue the mix without waiting.
        #[arg(long)]
        enqueue: bool,
    },
    /// Check a short DJ mix. Supply the proposed count to queue the missing audio.
    FinishDjSet {
        /// Queue ID of the mix job.
        id: i64,
        #[arg(long)]
        tracks: Option<u32>,
        /// Authorize only these additional cloud tracks and possible charges.
        #[arg(long)]
        allow_cloud: bool,
    },
    /// Queue a sequential batch and wait for completion unless --enqueue is set.
    Generate {
        prompt: String,
        /// Run models list for local IDs, or check for cloud options.
        #[arg(long, default_value = "flash")]
        model: String,
        /// Permit external processing and potential provider charges for this batch.
        #[arg(long)]
        allow_cloud: bool,
        /// Send up to 30 seconds of instrumental reference audio to Lyria 4.
        #[arg(long, requires = "reference")]
        allow_reference_upload: bool,
        /// Additional models to run sequentially with the same seed per take.
        #[arg(long, value_delimiter = ',')]
        compare: Vec<String>,
        /// Link generated takes to this track as variations.
        #[arg(long)]
        parent: Option<i64>,
        #[command(flatten)]
        section: Box<rework::Options>,
        #[command(flatten)]
        batch: Box<batch::BatchOptions>,
        /// Sequential takes per model, up to 100 tracks total.
        #[arg(long, default_value_t = 1)]
        count: u32,
        /// Target duration. MiniMax accepts 10–300 seconds. Default 120, or 30 for Lyria Clip.
        #[arg(long)]
        seconds: Option<u32>,
        #[arg(long, default_value = "")]
        title: String,
        #[arg(long, default_value = "")]
        genre: String,
        #[arg(long, default_value_t = 0)]
        bpm: u16,
        #[arg(long, default_value = "")]
        key: String,
        #[arg(long, default_value = "en")]
        language: String,
        #[arg(long)]
        lyrics: Option<PathBuf>,
        /// Guide style with a local track (ACE-Step) or an instrumental clip (Lyria 4).
        #[arg(long)]
        reference: Option<PathBuf>,
        /// Use a 30-second excerpt starting here, in seconds.
        #[arg(long, requires = "reference")]
        reference_start: Option<u32>,
        #[arg(long)]
        seed: Option<u32>,
        /// Use the exact same seed for each local take instead of incrementing it.
        #[arg(long, requires = "seed")]
        same_seed: bool,
        #[arg(long)]
        playlist: Option<i64>,
        /// JSON overrides of the selected model's defaults.
        #[arg(long)]
        settings: Option<String>,
        #[arg(long)]
        enqueue: bool,
    },
    /// Sample this library's local model processes, memory, disk and GPU usage.
    Resources,
    /// Show waiting, active and previous renders.
    Queue,
    /// Clear selected local records. Active jobs and audio files are preserved.
    Clear {
        #[arg(required = true, value_enum)]
        targets: Vec<cleanup::Target>,
    },
    /// Pause before the next take. The active take can finish.
    Pause,
    /// Resume the queue and run it to completion.
    Resume,
    /// Cancel one running or pending take.
    Cancel { id: i64 },
    /// Requeue a failed or canceled take.
    Retry {
        id: i64,
        /// Only retrieve an existing provider result. Never submit a new track.
        #[arg(
            long,
            requires = "allow_cloud",
            conflicts_with = "allow_reference_upload"
        )]
        recover_only: bool,
        /// A retry can incur a new charge when no result ID was returned.
        #[arg(long)]
        allow_cloud: bool,
        /// Reaffirm permission to send the instrumental style clip to Lyria 4.
        #[arg(long)]
        allow_reference_upload: bool,
    },
    /// Install the optional command reference for local agents.
    Skill {
        #[command(subcommand)]
        action: Skill,
    },
}

#[derive(Subcommand)]
enum PlaylistAction {
    /// Create a named playlist with optional track IDs in playback order.
    Create {
        name: String,
        ids: Vec<i64>,
    },
    /// Create a smart playlist, or replace its rules with --id.
    Smart {
        name: String,
        /// An object of criteria such as {"min_rating":4,"genre":"Jazz"}.
        #[arg(long)]
        rules: String,
        #[arg(long)]
        id: Option<i64>,
    },
    Rename {
        list: i64,
        name: String,
    },
    /// Append tracks once, ignoring existing members.
    Add {
        list: i64,
        #[arg(required = true)]
        ids: Vec<i64>,
    },
    /// Keep the tracks in the library.
    Remove {
        list: i64,
        #[arg(required = true)]
        ids: Vec<i64>,
    },
    /// Move a track into the place occupied by another track.
    Move {
        list: i64,
        id: i64,
        target: i64,
    },
    /// Remove the playlist, keeping all audio and library entries.
    Delete {
        list: i64,
    },
}

#[derive(Subcommand)]
enum Skill {
    Install,
}

fn wait_batch(lib: &Library, batch: i64) -> Result<Vec<domain::Job>> {
    loop {
        engine::drain(&lib.dir, &|event| eprintln!("{event}"))?;
        let jobs = lib.batch_jobs(batch)?;
        ensure!(!jobs.is_empty(), "The batch has been cleared.");
        if jobs
            .iter()
            .all(|j| matches!(j.state.as_str(), "failed" | "canceled" | "complete"))
        {
            for job in &jobs {
                ensure!(
                    job.state == "complete",
                    "Job {} {}. {}",
                    job.id,
                    job.state,
                    job.error
                );
            }
            return Ok(jobs);
        }
        ensure!(
            lib.get::<bool>("paused")? != Some(true),
            "Queue paused. Open Gen Tracks to review."
        );
        std::thread::sleep(Duration::from_millis(500));
    }
}

fn execute(action: Command) -> Result<Value> {
    if let Command::Update { action } = action {
        return updates::command(action.unwrap_or_default());
    }
    if let Command::RestoreBackup {
        snapshot,
        destination,
    } = action
    {
        return Ok(json!({"directory":backup::restore(&snapshot,&destination)?,"paused":true}));
    }
    let dir = data_dir()?;
    if let Command::Cloud { action } = action {
        use cloud::Operation::*;
        let (p, op, key) = match action {
            Cloud::Models => return cloud::router::models(),
            Cloud::Usage { days } => {
                let since = if days == 0 {
                    0
                } else {
                    domain::now()
                        .saturating_sub(i64::from(days) * 86_400_000)
                        .max(0)
                };
                return cloud::usage::summary(&Library::open(&dir)?, since);
            }
            Cloud::Status { provider } => (provider, Status, None),
            Cloud::Test { provider } => (provider, Test, None),
            Cloud::SetKey { provider } => (provider, Save, Some(cloud::Key::read()?)),
            Cloud::Remove { provider } => (provider, Remove, None),
        };
        return cloud::manage(&dir, p, op, key);
    }

    let mut lib = Library::open(&dir)?;
    let result = match action {
        Command::Open { .. }
        | Command::RestoreBackup { .. }
        | Command::Cloud { .. }
        | Command::Update { .. } => {
            unreachable!()
        }
        Command::Backup => json!({"file":backup::manual(&lib)?}),
        Command::Models { action } => {
            match action {
                LocalModels::List(query) => return Ok(query.list(&lib.config()?)),
                LocalModels::Install { model } if podcast::voice::known(&model) => {
                    podcast::voice::install(&lib, &model, &mut |stage, progress| {
                        eprintln!("{}", json!({"stage":stage,"progress":progress}));
                        Ok(())
                    })?;
                }
                LocalModels::Install { model } => {
                    lib.install_model(&model, &mut |event| {
                        if !event.is_null() {
                            eprintln!("{event}");
                        }
                        Ok(())
                    })?;
                }
                LocalModels::Enable { model } => lib.enable_model(&model, true)?,
                LocalModels::Disable { model } => lib.enable_model(&model, false)?,
                LocalModels::Artwork { model, automatic } => {
                    let mut prefs = lib.artwork_preferences()?;
                    if model.is_some() || automatic.is_some() {
                        if let Some(id) = model {
                            prefs.model = id;
                        }
                        if let Some(value) = automatic {
                            prefs.automatic = value;
                        }
                        lib.set_artwork_preferences(&prefs)?;
                    }
                    return Ok(json!(prefs));
                }
            }
            models::hardware::Query::default().list(&lib.config()?)
        }
        Command::Cover {
            track,
            prompt,
            model,
            seed,
            apply,
        } => {
            let source = track.map(|id| lib.track(id)).transpose()?;
            if apply {
                ensure!(
                    !source.as_ref().is_some_and(|t| t.meta.trashed),
                    "Restore the track before changing its cover."
                );
            }
            let prompt = prompt
                .or_else(|| source.as_ref().map(pictures::track_prompt))
                .context("Supply --prompt or --track to generate a cover.")?;
            let request = pictures::Request {
                model,
                prompt,
                seed,
            };
            let result = pictures::generate(&lib, &request, &mut |stage, progress| {
                if !stage.is_empty() {
                    eprintln!("{}", json!({"stage":stage, "progress":progress}));
                }
                Ok(())
            })?;
            if apply {
                lib.edit(
                    track.context("Choose a track.")?,
                    &json!({"artwork":result["id"]}),
                )?;
            }
            result
        }
        Command::Check => {
            let mut info = lib.config()?.info();
            info["artwork"] = json!(lib.artwork_preferences()?);
            json!({"status":info,"options":lib.tunings()?,"data":dir})
        }
        Command::List { query, trash } => {
            let q = query.unwrap_or_default().to_lowercase();
            let words: Vec<_> = q.split_whitespace().collect();
            let rows:Vec<_>=lib.tracks()?.into_iter().filter(|t|t.meta.trashed==trash)
                .filter(|t| {
                    if words.is_empty() { return true; }
                    let text=t.search_text();
                    words.iter().all(|word| text.contains(word))
                })
                .map(|t|json!({"id":t.id,"title":t.meta.title,"artist":t.meta.artist,"genre":t.meta.genre,"duration":t.duration,
                        "model":t.recipe.model,"favorite":t.meta.favorite,"rating":t.meta.rating,"review":t.meta.review,"path":t.path})).collect();
            json!(rows)
        }
        Command::Assist {
            prompt,
            lyrics,
            language,
            large,
            openrouter,
            allow_cloud,
        } => {
            if let Some(model) = openrouter {
                cloud::router::write(
                    &lib,
                    &cloud::router::Writing {
                        model,
                        prompt,
                        language,
                        draft: lyrics,
                        allow_cloud,
                    },
                    &mut |_, _| Ok(()),
                )?
            } else {
                assist::write(&lib, &prompt, "", &language, lyrics, large, &mut |_, _| {
                    Ok(())
                })?
            }
        }
        Command::SuggestTags { id, large } => assist::tags(&lib, id, large, &mut |_, _| Ok(()))?,
        Command::Stems { id, count } => {
            stems::prepare(&lib, id, count, 0, &mut |stage, fraction| {
                if !stage.is_empty() {
                    eprintln!("{}", json!({"stage":stage,"progress":fraction}))
                }
                Ok(())
            })?
            .save(&lib)?
        }
        Command::EditAudio { id, plan } => {
            edit::prepare(&lib, id, &serde_json::from_str(&plan)?, 0)?.save(&lib)?
        }
        Command::Analyze { id, similar } => analysis::analyze(&lib, id, similar, |_, _| true)?,
        Command::Show { id } => json!(lib.track(id)?),
        Command::Scan => {
            let r = import::discover(&lib, |_, _| {})?;
            if r["errors"].as_array().is_some_and(Vec::is_empty) {
                lib.set("indexed", &true)?;
            }
            r
        }
        Command::Import { paths } => {
            let report = import::import(&lib, &paths, false, |_, _| {})?;
            ensure!(
                report["errors"].as_array().is_none_or(Vec::is_empty),
                "{report}"
            );
            report
        }
        Command::Edit {
            id,
            title,
            genre,
            fields,
            rating,
            review,
            artwork,
            lrc,
            clear_lrc,
        } => {
            let mut data: Value = serde_json::from_str(fields.as_deref().unwrap_or("{}"))?;
            ensure!(data.is_object(), "Use a JSON object for fields.");
            if let Some(title) = title {
                data["title"] = json!(title);
            }
            if let Some(genre) = genre {
                data["genre"] = json!(genre);
            }
            if let Some(rating) = rating {
                data["rating"] = json!(rating);
            }
            if let Some(decision) = review {
                data["review"] = json!(if decision == "clear" {
                    String::new()
                } else {
                    decision
                });
            }
            if let Some(path) = lrc {
                let cues = lyrics::parse(&lyrics::read(&path)?)?;
                ensure!(!cues.is_empty(), "No timed lyrics in this file.");
                data["cues"] = json!(cues);
            } else if clear_lrc {
                data["cues"] = json!([]);
            }
            if let Some(path) = artwork {
                lib.track(id)?;
                data["artwork"] = json!(artwork::cache(&dir, &path, None)?);
            }
            json!(lib.edit(id, &data)?.after)
        }
        Command::Export { id, path } => json!({"file":audio::export(&lib.track(id)?,&path,&dir)?}),
        Command::ExportDjSet {
            id,
            destination,
            format,
        } => {
            json!({"folder":dj::export(&lib,id,&destination,&format,|_,_|{})?})
        }
        Command::Playlists => json!(lib.playlists()?),
        Command::Playlist { action } => {
            use PlaylistAction::*;
            let list = match action {
                Create { name, ids } => lib.playlist(None, &name, &ids)?,
                Smart { name, rules, id } => {
                    lib.smart(id, &name, &serde_json::from_str(&rules)?)?
                }
                Rename { list, name } => lib.playlist(Some(list), &name, &[])?,
                Add { list, ids } => {
                    lib.membership(list, &ids, true)?;
                    list
                }
                Remove { list, ids } => {
                    lib.membership(list, &ids, false)?;
                    list
                }
                Move { list, id, target } => {
                    lib.move_track(list, id, library::Destination::Track(target))?;
                    list
                }
                Delete { list } => {
                    lib.remove_playlist(list)?;
                    return Ok(json!({"removed":list}));
                }
            };
            json!(
                lib.playlists()?
                    .into_iter()
                    .find(|p| p.id == list)
                    .context("Playlist not found.")?
            )
        }
        Command::ExportMany {
            destination,
            ids,
            format,
            pattern,
        } => {
            json!({"directory":bulk::export(&lib,&ids,&destination,&format,&pattern,|_,_|{})?,"count":ids.len()})
        }
        Command::ExportPlaylist { id, path } => {
            controller::export_playlist(&lib, id, &path)?;
            json!({"file":path})
        }
        Command::DjSet(opts) => opts.execute(&mut lib)?,
        Command::Podcast(opts) => opts.execute(&lib)?,
        Command::MixPlaylist { mix, plan, enqueue } => {
            let preview = mix.preview(&lib.db)?;
            if plan {
                return Ok(json!(preview));
            }
            ensure!(
                enqueue || lib.get::<bool>("paused")? != Some(true),
                "Queue is paused. Use resume or --enqueue."
            );
            let submission = mix.enqueue(&mut lib, &preview.tracks)?;
            if enqueue {
                return Ok(json!(submission));
            }
            let jobs = wait_batch(&lib, submission.batch)?;
            let id = jobs
                .first()
                .and_then(|job| job.track)
                .context("Missing mix.")?;
            let master = lib.track(id)?;
            json!({"playlist":submission.playlist,"batch":submission.batch,"mix":id,
                "file":master.path,"duration":master.duration,"tracks":preview.tracks,
                "cues":master.dj.map(|set|set.cues)})
        }
        Command::FinishDjSet {
            id,
            tracks,
            allow_cloud,
        } => {
            let job = lib.job(id)?;
            ensure!(
                job.state == "failed" && job.stage == "shortSet",
                "Choose a mix that needs more audio."
            );
            match tracks {
                Some(n) => json!({"queued":lib.finish_set(id,n,allow_cloud)?,"mix_job":id}),
                None => json!(
                    lib.missing_audio(id)?
                        .context("This set cannot take additional tracks.")?
                ),
            }
        }
        Command::Generate {
            prompt,
            model,
            allow_cloud,
            allow_reference_upload,
            compare,
            parent,
            section,
            batch,
            count,
            seconds,
            title,
            genre,
            bpm,
            key,
            language,
            lyrics,
            reference,
            reference_start,
            seed,
            same_seed,
            playlist,
            settings,
            enqueue,
        } => {
            let cfg = lib.config()?;
            ensure!(
                !models::is_artwork(&model) && !compare.iter().any(|id| models::is_artwork(id)),
                "Use the cover command to generate artwork."
            );
            if !batch.plan {
                cfg.check(&model)?;
                for other in &compare {
                    cfg.check(other)?;
                }
            }
            let is_cloud = cloud::model(&model).is_some();
            let seconds = seconds.unwrap_or(if model == "lyria-clip" { 30 } else { 120 });
            ensure!(
                !is_cloud || settings.is_none(),
                "Use --settings with local models."
            );
            let mut opts = json!(lib.saved_tuning(&model)?);
            if let Some(data) = settings {
                let new: Value = serde_json::from_str(&data)?;
                for (key, value) in new.as_object().context("Use a JSON object for settings.")? {
                    opts[key] = value.clone();
                }
            }
            let reference = if let Some(path) = reference {
                let t = audio::inspect(&path)?;
                Some(domain::Reference {
                    path: t.path,
                    title: t.meta.title,
                    offset: reference_start,
                })
            } else {
                None
            };
            let recipe = Recipe {
                prompt,
                album: String::new(),
                change: section.change(),
                parent,
                model,
                title,
                genre,
                bpm,
                key,
                seed,
                same_seed,
                language,
                seconds,
                reference,
                instrumental: lyrics.is_none(),
                lyrics: lyrics
                    .map(fs::read_to_string)
                    .transpose()?
                    .unwrap_or_default(),
                settings: if is_cloud {
                    None
                } else {
                    Some(serde_json::from_value(opts)?)
                },
            };
            if batch.plan {
                return Ok(json!(batch.prepare(&lib, &recipe, count)?));
            }
            cloud::authorize(&recipe, allow_cloud, allow_reference_upload)?;
            if is_cloud {
                recipe.validate()?;
                cloud::preflight(&dir, &recipe)?;
            }
            if !enqueue {
                ensure!(
                    lib.get::<bool>("paused")? != Some(true),
                    "Queue is paused. Use resume or --enqueue."
                );
            }
            let plan = batch.prepare(&lib, &recipe, count)?;
            let (ids, destination) = if let Some(plan) = &plan {
                lib.enqueue_batch(
                    recipe,
                    plan.tracks.len() as u32,
                    playlist,
                    &[],
                    &[],
                    Some(plan),
                )?
            } else {
                (lib.enqueue(recipe, count, playlist, &compare)?, playlist)
            };
            if enqueue && plan.is_some() {
                json!({"queued":ids,"playlist":destination})
            } else if enqueue {
                json!({"queued":ids})
            } else {
                json!(wait_batch(&lib, ids[0])?)
            }
        }
        Command::Resources => session::resources(&lib.dir, &lib.config()?, None),
        Command::Queue => lib.snapshot()?,
        Command::Clear { targets } => lib.cleanup(&targets)?,
        Command::Pause => {
            lib.set("paused", &true)?;
            lib.snapshot()?
        }
        Command::Resume => {
            lib.set("paused", &false)?;
            while !engine::drain(&dir, &|event| eprintln!("{event}"))? {
                std::thread::sleep(Duration::from_millis(500));
            }
            lib.snapshot()?
        }
        Command::Cancel { id } => {
            lib.cancel_job(id)?;
            json!(lib.job(id)?)
        }
        Command::Retry {
            id,
            recover_only,
            allow_cloud,
            allow_reference_upload,
        } => {
            let job = lib.job(id)?;
            ensure!(
                !recover_only || job.can_recover,
                "No saved cloud result is available. No new request was made."
            );
            cloud::authorize(
                &job.recipe,
                allow_cloud,
                allow_reference_upload || recover_only,
            )?;
            cloud::preflight(&dir, &job.recipe)?;
            lib.retry(id, recover_only)?;
            json!(lib.job(id)?)
        }
        Command::Skill {
            action: Skill::Install,
        } => {
            let root = config::home()?.join(".agents/skills/gen-tracks");
            fs::create_dir_all(&root)?;
            let path = root.join("SKILL.md");
            let mut file = tempfile::NamedTempFile::new_in(root)?;
            use std::io::Write;
            file.write_all(include_bytes!("../docs/agent.md"))?;
            file.persist_noclobber(&path)?;
            json!({"file":path})
        }
    };
    Ok(result)
}

fn main() {
    if std::env::args_os().nth(1).as_deref() == Some(std::ffi::OsStr::new("--gguf-worker")) {
        std::process::exit(models::gguf::worker());
    }
    if std::env::args_os()
        .skip(1)
        .eq([std::ffi::OsStr::new("--auto-dj-worker")])
    {
        std::process::exit(autodj::worker());
    }
    // The desktop launches one isolated publisher per destination. The
    // command line is deliberately fixed, even when a stream key is in use.
    if std::env::args_os()
        .skip(1)
        .eq([std::ffi::OsStr::new("--broadcast-worker")])
    {
        std::process::exit(broadcast::worker());
    }
    let cli = Cli::try_parse().unwrap_or_else(|e| {
        if !e.use_stderr() {
            e.exit()
        }
        if std::env::args_os().any(|arg| arg == "--json") {
            eprintln!("{}", json!({"error":e.to_string()}));
        } else {
            let _ = e.print();
        }
        std::process::exit(1)
    });
    let action = cli.action.unwrap_or(Command::Open { files: Vec::new() });
    let result = if let Command::Open { files } = action {
        gui::open(files)
    } else {
        execute(action).map(|v| {
            if cli.json {
                println!("{v}")
            } else {
                println!("{v:#}")
            }
        })
    };
    if let Err(e) = result {
        if cli.json {
            eprintln!("{}", json!({"error":format!("{e:#}")}));
        } else {
            eprintln!("Gen Tracks: {e:#}");
        }
        std::process::exit(1);
    }
}
