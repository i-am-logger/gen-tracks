use super::*;
use crate::{audio, config::Config};
use std::{
    fs,
    path::{Path, PathBuf},
    process::Command,
};

fn library() -> Result<(tempfile::TempDir, Library)> {
    let root = tempfile::tempdir()?;
    let lib = Library::open(root.path())?;
    lib.set(
        "config",
        &Config {
            music: root.path().join("audio"),
            models: root.path().join("models"),
            ..Config::defaults()?
        },
    )?;
    Ok((root, lib))
}

fn cast(n: usize) -> Project {
    Project {
        title: "The morning desk".into(),
        hosts: ["Alex", "Sam", "Jules"]
            .iter()
            .take(n)
            .map(|s| Host {
                name: (*s).into(),
                ..Host::default()
            })
            .collect(),
        ..Project::default()
    }
}

#[test]
fn pasted_scripts_preserve_words_and_assign_voices() -> Result<()> {
    let solo = writer::parse(
        &cast(1),
        "10:30 is too early.\n[ID] North radio.",
        false,
        &[],
    )?;
    assert_eq!(solo["segments"][0]["text"], "10:30 is too early.");
    assert_eq!(solo["segments"][1]["kind"], "station");
    let duo = writer::parse(
        &cast(2),
        "Anna: Hi all!\nLee: Hi Anna!\nAnna: How was your walk?",
        false,
        &[],
    )?;
    for (i, host) in [1, 2, 1].iter().enumerate() {
        assert_eq!(duo["segments"][i]["host"], *host);
    }
    let trio = writer::parse(
        &cast(3),
        "Host 1: Hello.\n[Sam]: Hi!\nH3: [ID] This is Jules.\nStation ID: Three hosts.",
        false,
        &[],
    )?;
    assert_eq!(trio["segments"][1]["host"], 2);
    assert_eq!(trio["segments"][2]["host"], 3);
    assert_eq!(trio["segments"][2]["text"], "This is Jules.");
    assert_eq!(trio["segments"][2]["kind"], "station");
    assert_eq!(trio["segments"][3]["kind"], "station");
    let long = "青".repeat(1920);
    let turns = writer::parse(&cast(2), &format!("Sam: {long}"), false, &[])?;
    let parts = turns["segments"].as_array().unwrap();
    assert_eq!(parts.len(), 3);
    assert!(parts.iter().all(|s| s["host"] == 2));
    assert_eq!(
        parts
            .iter()
            .map(|s| s["text"].as_str().unwrap())
            .collect::<String>(),
        long
    );
    for s in [
        " ",
        "Host 1:",
        "H4: Impossible",
        "first\nsecond\n".repeat(201).as_str(),
    ] {
        assert!(writer::parse(&cast(3), s, false, &[]).is_err());
    }
    Ok(())
}

#[test]
fn generated_text_has_reviewable_citations_and_no_audio_instructions() -> Result<()> {
    let source = Source {
        title: "A public report".into(),
        url: "https://example.org/one".into(),
        ..Source::default()
    };
    let sources = &[source];
    let p = cast(2);
    let out = writer::parse(
        &p,
        "H1: Alex: An observation [1].\nH2: [ID] Our station.\nH1: Play track 91 [1][1]",
        true,
        sources,
    )?;
    let turns = &out["segments"];
    assert_eq!(turns[0]["text"], "An observation.");
    assert_eq!(turns[1]["kind"], "station");
    assert_eq!(turns[2]["citations"], json!([1]));
    assert_eq!(turns[2]["track"], 0);
    assert_eq!(turns[2]["kind"], "talk");
    assert_eq!(out["sources"][0]["title"], "A public report");
    for bad in [
        "No labels.",
        "H1: Only me [1]",
        "H1: First\nH2: No evidence",
        "H1: Claim [2]\nH2: Yes [1]",
        "H1: Claim [0]\nH2: Yes [1]",
    ] {
        assert!(writer::parse(&p, bad, true, sources).is_err(), "{bad}");
    }
    assert!(
        serde_json::from_value::<Segment>(json!({"kind":"recording","path":"/tmp/arbitrary"}))
            .is_err()
    );
    Ok(())
}

#[test]
fn no_remote_lookups_or_account_calls_without_opt_in() -> Result<()> {
    let (_root, lib) = library()?;
    let mut p = cast(1);
    p.topic = "An original episode".into();
    for method in ["newsapi", "tavily", "links"] {
        p.lookup = method.into();
        let err = writer::research(&lib, &p, false, &mut |_, _| Ok(())).unwrap_err();
        assert!(err.to_string().contains("Confirm"));
    }
    p.lookup = "none".into();
    for id in ["claude", "codex", "gemini", "agy", "openrouter"] {
        p.writer = id.into();
        let err = writer::draft(&lib, &p, false, &mut |_, _| Ok(())).unwrap_err();
        assert!(err.to_string().contains("Confirm"));
    }
    assert!(writer::news_key(&lib, "unknown", "save", None).is_err());
    assert!(writer::text_models(&lib, "unknown", "", &mut |_, _| Ok(())).is_err());
    Ok(())
}

#[test]
fn validate_hosts_and_recording_placement_before_synthesis() -> Result<()> {
    let (_root, lib) = library()?;
    let engines = voice::catalog(&lib.config()?);
    assert_eq!(engines.as_array().unwrap().len(), 3);
    for e in engines.as_array().unwrap() {
        assert_eq!(e["ready"], false);
        assert!(e["space"].as_u64() > e["bytes"].as_u64());
        for name in e["voices"].as_array().unwrap() {
            voice::validate(&Host {
                engine: e["id"].as_str().unwrap().into(),
                voice: name.as_str().unwrap().into(),
                ..Default::default()
            })?;
        }
    }
    let mut p = cast(2);
    p.segments.push(Segment {
        host: 2,
        text: "Some words".into(),
        ..Default::default()
    });
    p.validate()?;
    p.hosts[1].name = "ALEX".into();
    assert!(p.validate().is_err());
    p.hosts[1].name = "New".into();
    p.segments[0].host = 3;
    assert!(p.validate().is_err());
    p.segments[0].host = 1;
    p.segments[0].placement = Placement::Intro;
    assert!(p.validate().is_err());
    p.segments[0].placement = Placement::After;
    p.hosts[0].voice = "../some-file".into();
    assert!(p.validate().is_err());
    p.hosts[0] = Host::default();
    p.hosts[0].speed = 2.;
    assert!(p.validate().is_err());
    p.hosts.clear();
    assert!(p.check_limits().is_err());
    Ok(())
}

// Two independent test signals let the test measure the bed and voice
// separately after decoding the actual FLAC master.
fn signal(lib: &Library, name: &str, length: f64, speech: bool) -> Result<(i64, PathBuf)> {
    let path = lib.dir.join(format!("{name}.flac"));
    let channels = if speech {
        "0|0.08*sin(2*PI*960*t)"
    } else {
        "0.08*sin(2*PI*480*t)|0"
    };
    let status = Command::new("ffmpeg")
        .args([
            "-v",
            "error",
            "-nostdin",
            "-f",
            "lavfi",
            "-i",
            &format!("aevalsrc={channels}:s=48000:d={length}"),
            "-metadata",
            if speech {
                "genre=Voice-over"
            } else {
                "genre=Ambient"
            },
        ])
        .arg(&path)
        .status()?;
    ensure!(status.success(), "creating fixture");
    let t = audio::inspect(&path)?;
    assert_eq!(t.meta.kind, if speech { "speech" } else { "" });
    let id = lib.add_track(&t)?.unwrap();
    Ok((id, path))
}

fn show(lib: &Library) -> Result<Project> {
    let (song, _) = signal(lib, "bed", 4., false)?;
    let (ad, _) = signal(lib, "id", 1., true)?;
    let mut p = cast(1);
    p.gap_ms = 250;
    p.duck_db = 14;
    p.segments = serde_json::from_value(json!([
        {"kind":"music","track":song},
        {"kind":"recording","track":ad,"placement":"intro","offsetMs":1000},
        {"kind":"music","track":song},
        {"kind":"recording","track":ad,"placement":"outro","offsetMs":500},
        {"kind":"recording","track":ad},
        {"kind":"recording","track":ad}
    ]))?;
    Ok(p)
}

fn energy(data: &[u8], second: f32, ch: usize) -> f64 {
    let start = 4 * (48000. * second) as usize;
    let block = &data[start..start + 4800 * 4];
    let mean = block
        .as_chunks::<4>()
        .0
        .iter()
        .map(|b| {
            let x = i16::from_le_bytes([b[ch * 2], b[ch * 2 + 1]]) as f64;
            x * x
        })
        .sum::<f64>()
        / 4800.;
    mean.sqrt()
}

#[test]
fn build_radio_show_measure_ducking_and_reopen_it() -> Result<()> {
    let (_root, mut lib) = library()?;
    let p = show(&lib)?;
    let out = mix::render(&lib, &p, &mut |_, _| Ok(()))?;
    let id = out["master"].as_i64().unwrap();
    let folder = Path::new(out["folder"].as_str().unwrap());
    let m = lib.track(id)?;
    assert_eq!(m.meta.kind, "show");
    assert_eq!(m.sample_rate, 48000);
    assert_eq!(m.channels, 2);
    assert_eq!(audio::inspect(&m.path)?.meta.kind, "show");
    assert!((m.duration - 10.25).abs() < 0.001, "{}", m.duration);
    let saved = episode(&lib, id)?;
    let t = &saved["timeline"];
    assert_eq!(t.as_array().unwrap().len(), 6);
    for (i, at) in [0., 1., 4., 6.5, 8., 9.25].into_iter().enumerate() {
        assert_eq!(t[i]["startFrame"], (48000. * at) as i64);
    }
    assert_eq!(
        serde_json::from_slice::<Value>(&fs::read(folder.join("timeline.json"))?)?,
        *t
    );
    assert_eq!(
        serde_json::from_slice::<Value>(&fs::read(folder.join("episode.json"))?)?,
        saved["project"]
    );
    assert!(fs::read_to_string(folder.join("transcript.txt"))?.contains("00:00:06.500"));
    let raw = Command::new("ffmpeg")
        .args(["-v", "error", "-nostdin", "-i"])
        .arg(&m.path)
        .args(["-f", "s16le", "pipe:1"])
        .output()?;
    ensure!(raw.status.success());
    let raw = raw.stdout;
    let before = energy(&raw, 0.4, 0);
    let during = energy(&raw, 1.4, 0);
    let after = energy(&raw, 2.6, 0);
    assert!(before > 1000. && (20. * (during / before).log10() + 14.).abs() < 0.3);
    assert!((after / before - 1.).abs() < 0.05);
    assert!(energy(&raw, 1.4, 1) > 1000. && energy(&raw, 6.9, 1) > 1000.);
    assert_eq!(energy(&raw, 0.4, 1), 0.);
    assert_eq!(energy(&raw, 9.1, 1), 0.);
    assert_eq!(history(&lib)?[0]["id"], id);
    let list = lib.playlists()?.pop().unwrap();
    assert_eq!(list.members, vec![p.segments[0].track, p.segments[1].track]);
    lib.remove_playlist(list.id)?;
    assert!(episode(&lib, id)?["playlist"].is_null());
    lib.edit(id, &json!({"trashed":true}))?;
    assert_eq!(history(&lib)?, json!([]));
    lib.forget(&[id])?;
    assert!(episode(&lib, id).is_err());
    assert!(m.path.is_file() && lib.tracks()?.len() == 2);
    Ok(())
}

#[test]
#[ignore = "requires an installed offline voice under GEN_TRACKS_MODELS"]
fn voice_preview_and_save_on_cpu() -> Result<()> {
    let (_root, mut lib) = library()?;
    let mut config = lib.config()?;
    config.models = std::env::var_os("GEN_TRACKS_MODELS")
        .context("Set GEN_TRACKS_MODELS")?
        .into();
    lib.set("config", &config)?;
    let list = lib.playlist(None, "Station IDs", &[])?;
    let mut take = None;
    let mut report = |_: &str, _: f32| Ok(());
    let text = "Welcome back to Night Radio. You're listening to Gen Tracks.";
    let engine = std::env::var("GEN_TRACKS_TEST_SPEECH").unwrap_or_else(|_| "kokoro".into());
    let voice = match engine.as_str() {
        "qwen" => "ryan",
        "chatterbox" => "default",
        _ => "af_heart",
    };
    let sample = Task::Sample {
        host: Host {
            engine: engine.clone(),
            voice: voice.into(),
            ..Host::default()
        },
        text: text.into(),
        seed: Some(704),
        cpu: true,
    };
    let heard = execute(&lib, &sample, 71, &mut report, &mut take)?;
    let path = PathBuf::from(heard["track"]["path"].as_str().unwrap());
    let preview = fs::read(&path)?;
    assert!(preview.starts_with(b"fLaC"));
    assert!(lib.tracks()?.is_empty());
    let save = Task::SaveVoice {
        preview_token: 71,
        title: "Night Radio".into(),
        playlist: Some(list),
    };
    let event = execute(&lib, &save, 72, &mut report, &mut take)?;
    let stored = lib.track(event["id"].as_i64().unwrap())?;
    assert!(stored.duration > 1.);
    assert_eq!(stored.meta.kind, "speech");
    assert_eq!(stored.recipe.lyrics, text);
    assert_eq!(stored.recipe.model, engine);
    assert_eq!(stored.recipe.seed, (engine != "kokoro").then_some(704));
    assert!(!stored.wave.is_empty());
    assert_eq!(lib.playlists()?[0].members, [stored.id]);
    assert!(!path.exists());
    assert_eq!(fs::read(&stored.path)?, preview);
    Ok(())
}

#[test]
fn save_voice_preserves_the_preview_and_retries_without_synthesis() -> Result<()> {
    let (_root, mut lib) = library()?;
    let (_, source) = signal(&lib, "short-id", 0.7, true)?;
    let original = fs::read(&source)?;
    let list = lib.playlist(None, "Radio", &[])?;
    let preview = |token| -> Result<Preview> {
        let temp = tempfile::tempdir_in(&lib.dir)?;
        let path = temp.path().join("preview.flac");
        fs::copy(&source, &path)?;
        let mut track = audio::inspect(&path)?;
        track.source = "voice".into();
        track.recipe.seed = Some(731);
        track.recipe.model = "kokoro".into();
        track.recipe.lyrics = "Welcome back.".into();
        Ok(Preview {
            token,
            parts: vec![track],
            _temp: temp,
        })
    };
    let save = |token, playlist| -> Result<Task> {
        Ok(serde_json::from_value(
            json!({"action":"saveVoice","title":"Station ID",
            "previewToken":token,"playlist":playlist}),
        )?)
    };
    let mut take = Some(preview(4)?);
    let mut report = |_: &str, _: f32| Ok(());
    assert!(execute(&lib, &save(3, list)?, 5, &mut report, &mut take).is_err());
    assert!(execute(&lib, &save(4, 999)?, 6, &mut report, &mut take).is_err());
    let dir = lib.config()?.music.join("Voice-overs");
    assert_eq!(fs::read_dir(&dir)?.count(), 0);
    assert_eq!(lib.tracks()?.len(), 1);
    let mut ids = Vec::new();
    for token in [4, 8] {
        if take.is_none() {
            take = Some(preview(token)?);
        }
        let result = execute(&lib, &save(token, list)?, token + 1, &mut report, &mut take)?;
        assert!(take.is_none());
        assert_eq!(result["savedVoice"], true);
        let id = result["id"].as_i64().unwrap();
        ids.push(id);
        let stored = lib.track(id)?;
        assert_eq!(stored.meta.kind, "speech");
        assert_eq!(stored.meta.title, "Station ID");
        assert_eq!(stored.recipe.model, "kokoro");
        assert_eq!(stored.recipe.seed, Some(731));
        assert_eq!(stored.recipe.lyrics, "Welcome back.");
        assert_eq!(fs::read(&stored.path)?, original);
        assert_eq!(result["track"]["path"], json!(stored.path));
        assert!(execute(&lib, &save(token, list)?, token + 2, &mut report, &mut take).is_err());
    }
    assert_eq!(lib.playlists()?[0].members, ids);
    assert_eq!(fs::read_dir(dir)?.count(), 2);
    Ok(())
}

#[test]
fn short_phrases_encode_cleanly_and_media_type_is_editable() -> Result<()> {
    let (_root, mut lib) = library()?;
    let (id, src) = signal(&lib, "short", 2.92, true)?;
    let dst = lib.dir.join("speech.flac");
    mix::normalize_voice(&lib, &src, &dst, 1., &mut |_, _| Ok(()))?;
    let clip = audio::inspect(&dst)?;
    assert_eq!(clip.sample_rate, 24000);
    assert_eq!(clip.channels, 1);
    assert!((clip.duration - 2.92).abs() < 0.04);
    assert_eq!(clip.meta.kind, "speech");
    let other = lib.add_track(&clip)?.unwrap();
    let changes = lib.edit_many(&[id, other], &json!({"kind":"music"}))?;
    assert!(lib.tracks()?.iter().all(|t| t.meta.kind.is_empty()));
    lib.apply(&changes, true)?;
    assert!(lib.tracks()?.iter().all(|t| t.meta.kind == "speech"));
    assert!(lib.edit(id, &json!({"kind":"unknown"})).is_err());
    Ok(())
}

#[test]
fn overlong_overlay_and_cancel_never_publish_partial_audio() -> Result<()> {
    let (_root, lib) = library()?;
    let mut p = show(&lib)?;
    p.segments.truncate(2);
    p.segments[1].offset_ms = 3100;
    let err = mix::render(&lib, &p, &mut |_, _| Ok(())).unwrap_err();
    assert!(err.to_string().contains("After track"));
    p.segments[1].offset_ms = 2500;
    let err = mix::render(&lib, &p, &mut |stage, _| {
        ensure!(stage != "saving", "Canceled");
        Ok(())
    })
    .unwrap_err();
    assert_eq!(err.to_string(), "Canceled");
    assert_eq!(
        fs::read_dir(lib.config()?.music.join("Podcasts"))?.count(),
        0
    );
    assert!(lib.playlists()?.is_empty());
    assert_eq!(lib.tracks()?.len(), 2);
    Ok(())
}

#[test]
fn station_control_markers_are_silent_only_in_generated_lines() -> Result<()> {
    let solo = cast(1);
    let line = "H1: [ID] Platform Radio. [ID]";
    let drafted = writer::parse(&solo, line, true, &[])?;
    assert_eq!(drafted["segments"][0]["text"], "Platform Radio.");
    assert_eq!(drafted["segments"][0]["kind"], "station");
    let pasted = writer::parse(&solo, line, false, &[])?;
    assert_eq!(pasted["segments"][0]["text"], "Platform Radio. [ID]");
    let end = writer::parse(&solo, "H1: This is Platform Radio. [Id]", true, &[])?;
    assert_eq!(end["segments"][0]["text"], "This is Platform Radio.");
    assert_eq!(end["segments"][0]["kind"], "station");
    let lines = "H1: H2, how about it?\nH2: It's H2O. [ID] Platform Radio signing off.";
    let spoken = writer::parse(&cast(2), lines, true, &[])?;
    assert_eq!(spoken["segments"][0]["text"], "Sam, how about it?");
    assert_eq!(
        spoken["segments"][1]["text"],
        "It's H2O. Platform Radio signing off."
    );
    assert_eq!(spoken["segments"][1]["kind"], "talk");
    let pasted = writer::parse(&cast(2), lines, false, &[])?;
    assert_eq!(pasted["segments"][0]["text"], "H2, how about it?");
    assert_eq!(
        pasted["segments"][1]["text"],
        "It's H2O. [ID] Platform Radio signing off."
    );
    Ok(())
}

#[test]
fn recover_an_explicit_station_opening_only_when_the_writer_said_it() -> Result<()> {
    let mut p = cast(2);
    p.writer = "managed".into();
    let lines = "H1: Welcome to Platform Radio.\nH2: Here is the news.";
    for (topic, expected) in [
        (
            "Radio news. Begin with a station ID for Platform Radio.",
            "station",
        ),
        (
            "Start with an ID for Platform Radio, then introduce the news.",
            "station",
        ),
        ("Do not start with an ID for Platform Radio.", "talk"),
        ("Begin with a radio ID for Another Station.", "talk"),
        ("Discuss Platform Radio and train station IDs.", "talk"),
    ] {
        p.topic = topic.into();
        let out = writer::parse(&p, lines, true, &[])?;
        assert_eq!(out["segments"][0]["kind"], expected);
        assert_eq!(out["segments"][0]["text"], "Welcome to Platform Radio.");
        assert_eq!(
            writer::parse(&p, lines, false, &[])?["segments"][0]["kind"],
            "talk"
        );
    }
    Ok(())
}

// Opt-in hardware check. Never use the user's music library, queue or services.
// This warms the real music engine without submitting an audio request.
#[test]
#[ignore = "requires installed Neutrino-2, Gemma 4 E4B and ACE Flash on an idle NVIDIA GPU"]
fn cancel_live_writers_then_prepare_flash() -> Result<()> {
    use crate::{flash::Flash, local, process::memory};
    use std::time::{Duration, Instant};
    let (_root, lib) = library()?;
    let mut cfg = lib.config()?;
    cfg.models = Config::defaults()?.models;
    lib.set("config", &cfg)?;
    for id in ["gemma-4-e4b", "neutrino-2"] {
        let mut p = cast(3);
        p.topic = "Write a five-minute panel discussion on how creative teams work.".into();
        p.minutes = 5;
        p.writer = "managed".into();
        p.model = id.into();
        let mut writing = None;
        let begin = Instant::now();
        let result = writer::draft(&lib, &p, false, &mut |stage, _| {
            if stage == "writingShow" && writing.is_none() {
                writing = Some(Instant::now());
                ensure!(
                    local::gpu_lock(&lib)?.is_none(),
                    "Lock not held during writing"
                );
                let workers = memory::workers(&lib.dir, || None).unwrap();
                ensure!(
                    workers.iter().any(|entry| entry["model"] == id),
                    "Missing resource record"
                );
                eprintln!(
                    "Writing with {id} after {:.1}s",
                    begin.elapsed().as_secs_f32()
                );
            }
            if writing.is_some_and(|t| t.elapsed() >= Duration::from_millis(600)) {
                anyhow::bail!("Canceled")
            }
            Ok(())
        });
        assert_eq!(result.unwrap_err().to_string(), "Canceled");
        assert!(memory::workers(&lib.dir, || None).unwrap().is_empty());
        assert!(local::gpu_lock(&lib)?.is_some());
        eprintln!(
            "{id} canceled and released at {:.1}s",
            begin.elapsed().as_secs_f32()
        );
    }
    let _claim = local::gpu_lock(&lib)?.unwrap();
    let music = Flash::launch(&cfg, &lib.dir, &mut |_, _| Ok(()))?;
    music.check()?;
    eprintln!("ACE Flash warmed successfully after cancellation");
    drop(music);
    assert!(memory::workers(&lib.dir, || None).unwrap().is_empty());
    Ok(())
}
