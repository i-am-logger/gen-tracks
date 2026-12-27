use super::{Brief, MIX};
use crate::{audio, config::Config, domain::Track, engine, library::Library};
use anyhow::{Result, ensure};
use std::{collections::HashSet, fs, process::Command};

#[test]
fn random_set_keeps_its_random_policy_and_records_every_seed() -> Result<()> {
    let brief = Brief {
        seed: None,
        ..example()
    };
    let plan = brief.plan()?;
    assert!(plan.brief.seed.is_none());
    let seeds = plan
        .parts
        .iter()
        .map(|p| p.recipe.seed.unwrap())
        .collect::<HashSet<_>>();
    assert_eq!(seeds.len(), plan.parts.len());
    assert!(plan.brief.bridge(4, 40)?.seed.is_some());
    Ok(())
}

#[test]
fn fixed_set_seed_includes_extra_bridges() -> Result<()> {
    let mut brief = example();
    brief.same_seed = true;
    let plan = brief.plan()?;
    assert!(
        plan.parts
            .iter()
            .all(|p| p.recipe.seed == Some(0x7fff_ffff))
    );
    assert_eq!(plan.brief.bridge(4, 40)?.seed, Some(0x7fff_ffff));
    Ok(())
}

fn example() -> Brief {
    Brief {
        title: "Current".into(),
        prompt: "Liquid drum and bass".into(),
        model: "minimax-gguf".into(),
        minutes: Some(2),
        seed: Some(0x7fff_ffff),
        ..Default::default()
    }
}

#[test]
fn runtime_and_sections_are_planned_before_rendering() -> Result<()> {
    for (expression, minutes, count) in [
        ("one hour", 60, 13),
        ("an hour and a half", 90, 19),
        ("Half an hour", 30, 7),
        ("ninety minutes", 90, 19),
        ("90 mins", 90, 19),
        ("1.5 hours", 90, 19),
        ("1h30", 90, 19),
        ("1 hour and 30 minutes", 90, 19),
        ("one-hour", 60, 13),
        ("2 hours", 120, 26),
        ("two minutes", 2, 3),
    ] {
        let brief = Brief {
            prompt: format!(
                "{expression} sunset deep house 123 BPM. Intro: warm field recordings; Mid: bright percussion | Outro: resolve to strings"
            ),
            minutes: None,
            ..example()
        };
        let plan = brief.plan()?;
        assert_eq!(plan.seconds, minutes * 60);
        assert_eq!(plan.parts.len(), count);
        assert_eq!(
            plan.source_seconds,
            minutes * 60 + (count as u32 - 1) * plan.brief.crossfade
        );
        assert_eq!(plan.brief.bpm, 123);
        let mut seeds = HashSet::new();
        let mut titles = HashSet::new();
        let mut start = 0;
        for part in &plan.parts {
            let r = &part.recipe;
            assert_eq!(part.start, start);
            assert!((10..=300).contains(&r.seconds));
            assert!(r.instrumental && !r.key.is_empty() && r.settings.is_none());
            assert!(seeds.insert(r.seed.unwrap()) && titles.insert(&r.title));
            assert!(!r.prompt.contains(expression));
            assert!(r.prompt.contains(match part.section {
                "intro" => "field recordings",
                "middle" => "bright percussion",
                "ending" => "resolve to strings",
                _ => unreachable!(),
            }));
            start += r.seconds - plan.brief.crossfade;
        }
        assert_eq!(start + plan.brief.crossfade, plan.seconds);
        assert_eq!(plan.parts.first().unwrap().section, "intro");
        assert_eq!(plan.parts.last().unwrap().section, "ending");
        assert_eq!(plan.parts[1].recipe.seed, Some(0));
    }
    assert_eq!(example().plan()?.brief.bpm, 174);
    let sections = Brief {
        prompt: "Dub set. Intro: a two minute drum build. Mid: filtered chords. End: bass solo."
            .into(),
        minutes: None,
        ..example()
    }
    .plan()?;
    assert_eq!(sections.seconds, 3600);
    assert!(sections.parts[0].recipe.prompt.contains("two minute"));
    assert_eq!(sections.brief.ending, "bass solo.");
    for (prompt, minutes) in [
        ("90 minutter med house", 90),
        ("٩٠ دقيقة من الموسيقى", 90),
        ("en time og 20 minutter", 80),
        ("a 90-minute set", 90),
        ("two hours", 120),
        ("1 hr 45 min", 105),
    ] {
        let local = Brief {
            prompt: format!("{prompt} ambient"),
            minutes: None,
            ..example()
        }
        .plan()?;
        assert_eq!(local.seconds, minutes * 60, "{prompt}");
    }
    let corrected = Brief {
        prompt: "dub in D minor, 120 BPM".into(),
        bpm: 126,
        ..example()
    }
    .plan()?;
    assert_eq!(corrected.brief.key, "D minor");
    assert!(
        corrected
            .parts
            .iter()
            .all(|p| p.recipe.prompt.contains("126 BPM") && !p.recipe.prompt.contains("120 BPM"))
    );
    let b = Brief {
        prompt: "90min ambient dub".into(),
        minutes: Some(52),
        key: "D minor".into(),
        ..example()
    };
    let plan = b.plan()?;
    assert_eq!(plan.seconds, 52 * 60);
    assert!(plan.parts.iter().all(|p| p.recipe.key == "D minor"));
    Ok(())
}

#[test]
fn limits_and_cloud_consent_are_checked_before_mutation() -> Result<()> {
    let root = tempfile::tempdir()?;
    let mut lib = Library::open(root.path())?;
    for b in [
        Brief::default(),
        Brief {
            minutes: Some(0),
            ..example()
        },
        Brief {
            minutes: Some(241),
            ..example()
        },
        Brief {
            track_seconds: 29,
            ..example()
        },
        Brief {
            minutes: Some(240),
            track_seconds: 60,
            ..example()
        },
        Brief {
            crossfade: 33,
            ..example()
        },
        Brief {
            model: MIX.into(),
            ..example()
        },
        Brief {
            model: "lyria-4".into(),
            ..example()
        },
    ] {
        assert!(lib.plan_set(b).is_err());
    }
    let cloud = lib.plan_set(Brief {
        seed: None,
        model: "lyria-3.5".into(),
        minutes: Some(60),
        ..example()
    })?;
    assert_eq!(cloud.parts.len(), 22);
    assert!(
        cloud
            .parts
            .iter()
            .all(|p| p.recipe.seconds <= 180 && p.recipe.seed.is_none())
    );
    assert!(lib.enqueue_set(&cloud, false, None).is_err());
    assert!(lib.jobs()?.is_empty() && lib.playlists()?.is_empty());
    let q = lib.enqueue_set(&cloud, true, None)?;
    assert_eq!(
        lib.db
            .query_row("SELECT count(*) FROM cloud_requests", [], |r| r
                .get::<_, usize>(0))?,
        22
    );
    assert!(lib.enqueue_set(&cloud, true, None).is_err());
    assert_eq!(lib.jobs()?.len(), 23);
    // Fake a provider returning very short files. Never create additional
    // billable generation requests, even though the runtime is insufficient.
    while let Some(job) = lib.claim()? {
        if job.id == q.mix_job {
            break;
        }
        lib.finish_track(
            job.id,
            &Track {
                path: format!("{}.flac", job.id).into(),
                duration: 3.,
                ..Default::default()
            },
        )?;
    }
    assert_eq!(lib.jobs()?.len(), 23);
    Ok(())
}

#[test]
fn retries_preserve_order_and_the_mix_survives_history_clear() -> Result<()> {
    let root = tempfile::tempdir()?;
    let mut lib = Library::open(root.path())?;
    let plan = lib.plan_set(example())?;
    let q = lib.enqueue_set(&plan, false, None)?;
    lib.move_next(q.mix_job)?;
    lib.move_next(q.queued[2])?;
    let job = lib.claim()?.unwrap();
    assert_eq!(job.number, 3);
    let end = lib.finish_track(
        job.id,
        &Track {
            path: "03.flac".into(),
            duration: 50.,
            ..Default::default()
        },
    )?;
    let first = lib.claim()?.unwrap();
    lib.failed(first.id, "test interruption")?;
    assert_eq!(lib.claim()?.unwrap().number, 2);
    lib.clear_history()?;
    assert_eq!(lib.jobs()?.len(), 4);
    assert_eq!(lib.job(q.mix_job)?.stage, "needsTracks");
    assert!(lib.retry(q.mix_job, false).is_err());
    drop(lib);
    let mut lib = Library::open(root.path())?;
    assert_eq!(lib.recover_jobs()?, 1);
    lib.retry(q.queued[1], false)?;
    lib.retry(first.id, false)?;
    let second = lib.claim()?.unwrap();
    let mid = lib.finish_track(
        second.id,
        &Track {
            path: "02.flac".into(),
            duration: 50.,
            ..Default::default()
        },
    )?;
    assert_eq!(lib.claim()?.unwrap().id, first.id);
    let begin = lib.finish_track(
        first.id,
        &Track {
            path: "01.flac".into(),
            duration: 50.,
            ..Default::default()
        },
    )?;
    assert_eq!(lib.playlists()?[0].members, [begin, mid, end]);
    let master = lib.claim()?.unwrap();
    assert_eq!(master.id, q.mix_job);
    assert_eq!(
        lib.sources(&master)?
            .2
            .iter()
            .map(|t| t.id)
            .collect::<Vec<_>>(),
        [begin, mid, end]
    );
    lib.cancel_job(master.id)?;
    lib.failed(master.id, "Canceled")?;
    lib.retry(master.id, false)?;
    assert_eq!(lib.claim()?.unwrap().id, master.id);
    let mix = lib.finish_track(
        master.id,
        &Track {
            path: "mix.flac".into(),
            duration: 120.,
            ..Default::default()
        },
    )?;
    lib.clear_history()?;
    assert!(lib.jobs()?.is_empty());
    let playlists = lib.playlists()?;
    assert_eq!(playlists[0].mix, Some(mix));
    assert_eq!(playlists[0].members, [begin, mid, end]);
    lib.remove_playlist(q.playlist)?;
    assert!(lib.track(mix).is_ok());
    Ok(())
}

#[test]
fn measured_shortfall_inserts_a_local_bridge_before_the_outro() -> Result<()> {
    let root = tempfile::tempdir()?;
    let mut lib = Library::open(root.path())?;
    let q = lib.enqueue_set(&lib.plan_set(example())?, false, None)?;
    let mut sources = vec![];
    for i in 1..=3 {
        let j = lib.claim()?.unwrap();
        sources.push(lib.finish_track(
            j.id,
            &Track {
                path: format!("{i}.flac").into(),
                duration: 30.,
                ..Default::default()
            },
        )?);
    }
    let bridge = lib.claim()?.unwrap();
    assert!(bridge.recipe.title.contains("Bridge"));
    assert_eq!(bridge.number, 3);
    assert_eq!(bridge.recipe.seconds, 69);
    assert_eq!(lib.job(q.mix_job)?.total, 5);
    let id = lib.finish_track(
        bridge.id,
        &Track {
            path: "bridge.flac".into(),
            duration: 69.,
            ..Default::default()
        },
    )?;
    sources.insert(2, id);
    assert_eq!(lib.playlists()?[0].members, sources);
    assert_eq!(lib.track(sources[3])?.take, 4);
    assert_eq!(lib.claim()?.unwrap().id, q.mix_job);
    Ok(())
}

#[test]
fn measured_mixed_rates_produce_exact_stereo_and_portable_files() -> Result<()> {
    let root = tempfile::tempdir()?;
    let mut lib = Library::open(root.path())?;
    let mut cfg = Config::defaults()?;
    cfg.music = root.path().join("audio");
    lib.set("config", &cfg)?;
    let plan = lib.plan_set(Brief {
        minutes: Some(1),
        ..example()
    })?;
    let q = lib.enqueue_set(&plan, false, None)?;
    let mut files = vec![];
    for (i, (rate, length)) in [(44100, "23.712"), (48000, "23.309"), (32000, "24.873")]
        .iter()
        .enumerate()
    {
        let job = lib.claim()?.unwrap();
        let path = root.path().join(format!("source{i}.flac"));
        ensure!(
            Command::new("ffmpeg")
                .args(["-nostdin", "-v", "error", "-f", "lavfi", "-i"])
                .arg(format!(
                    "sine=f={}:sample_rate={rate}:duration={length}",
                    200 + i * 120
                ))
                .args(["-af", "afade=in:d=0.1"])
                .arg(&path)
                .status()?
                .success()
        );
        let mut t = audio::inspect(&path)?;
        t.meta.title = format!("Test \"{i}\"\nwith newline");
        t.recipe = job.recipe;
        lib.finish_track(job.id, &t)?;
        files.push((path.clone(), fs::read(path)?));
    }
    lib.clear_history()?;
    // An interrupted mix leaves no master or partial file. Retry uses
    // existing tracks and can run without a music model installed.
    let job = lib.claim()?.unwrap();
    let scratch = root.path().join("scratch.flac");
    let canceled = super::render(&lib, &cfg, &job, &scratch, &mut |stage, value| {
        ensure!(stage != "mixing" || value < 0.31, "Canceled");
        Ok(())
    });
    assert_eq!(canceled.unwrap_err().to_string(), "Canceled");
    assert!(lib.playlists()?[0].mix.is_none());
    assert!(!cfg.music.exists());
    lib.failed(job.id, "Canceled")?;
    lib.retry(job.id, false)?;
    let mut stages = HashSet::new();
    engine::drain(root.path(), &|_| {})?;
    let master = lib.job(q.mix_job)?;
    ensure!(master.state == "complete", "{}", master.error);
    let mix = lib.track(master.track.unwrap())?;
    let inspected = audio::inspect(&mix.path)?;
    assert_eq!(inspected.duration, 60.);
    assert_eq!((inspected.channels, inspected.sample_rate), (2, 48000));
    assert!(inspected.meta.notes.contains("00:00:00"));
    let cues = &mix.dj.as_ref().unwrap().cues;
    assert_eq!(cues.len(), 3);
    assert_eq!(cues[0].start, 0.);
    assert!(cues[1].overlap > 2. && cues[1].overlap < 6.);
    assert!(cues[2].start > cues[1].start);
    assert!(mix.wave.len() == 240 && mix.wave.bytes().all(|b| b > 50));
    let dest = root.path().join("bundle");
    lib.clear_history()?;
    assert!(lib.jobs()?.is_empty());
    let progress = std::cell::Cell::new(0);
    super::export(&lib, mix.id, &dest, "flac", |n, total| {
        assert_eq!(total, 4);
        progress.set(n)
    })?;
    assert_eq!(progress.get(), 4);
    assert!(super::export(&lib, mix.id, &dest, "flac", |_, _| {}).is_err());
    let list = fs::read_to_string(dest.join("Tracks.m3u8"))?;
    for path in list.lines().filter(|s| !s.starts_with('#')) {
        assert!(path.starts_with("Tracks/") && dest.join(path).is_file());
        stages.insert(path);
    }
    assert_eq!(stages.len(), 3);
    let sheet = fs::read_to_string(dest.join("Mix.cue"))?;
    assert_eq!(sheet.matches("INDEX 01").count(), 3);
    assert!(sheet.contains("INDEX 01 00:00:00"));
    assert_eq!(
        fs::read_to_string(dest.join("Tracklist.txt"))?
            .lines()
            .count(),
        3
    );
    assert_eq!(audio::inspect(&dest.join("Mix.flac"))?.duration, 60.);
    // Reuse those three recordings, even when the user changes the playlist
    // while the mix is queued. No provider jobs or duplicate members.
    let action = super::PlaylistMix {
        playlist: q.playlist,
        minutes: None,
        crossfade: 4,
    };
    let preview = action.preview(&lib.db)?;
    assert_eq!(preview.seconds, 63);
    assert_eq!(
        preview.tracks,
        cues.iter().map(|c| c.track).collect::<Vec<_>>()
    );
    let replay = action.enqueue(&mut lib, &preview.tracks)?;
    assert_eq!(replay.queued, [replay.mix_job]);
    let first = preview.tracks[0];
    lib.membership(q.playlist, &[first], false)?;
    assert!(action.enqueue(&mut lib, &preview.tracks).is_err());
    engine::drain(root.path(), &|_| {})?;
    let second = lib.job(replay.mix_job)?;
    ensure!(second.state == "complete", "{}", second.error);
    let second = lib.track(second.track.unwrap())?;
    assert_eq!(second.duration, 63.);
    assert_ne!(second.path, mix.path);
    assert_eq!(second.dj.as_ref().unwrap().cues[0].track, first);
    lib.clear_history()?;
    let lists = lib.playlists()?;
    assert_eq!(lists.len(), 1);
    assert_eq!(lists[0].mix, Some(second.id));
    assert_eq!(lists[0].members, &preview.tracks[1..]);
    lib.edit(second.id, &serde_json::json!({"trashed":true}))?;
    assert_eq!(lib.playlists()?[0].mix, Some(mix.id));
    lib.edit(second.id, &serde_json::json!({"trashed":false}))?;
    assert_eq!(lib.playlists()?[0].mix, Some(second.id));
    let exact = super::PlaylistMix {
        minutes: Some(1),
        ..action.clone()
    };
    assert!(exact.preview(&lib.db).is_err());
    lib.membership(q.playlist, &[first, mix.id], true)?;
    assert_eq!(exact.preview(&lib.db)?.seconds, 60);
    assert_eq!(exact.preview(&lib.db)?.tracks.len(), 3);
    lib.edit(first, &serde_json::json!({"review":"archive"}))?;
    assert_eq!(action.preview(&lib.db)?.tracks, &preview.tracks[1..]);
    lib.edit(preview.tracks[1], &serde_json::json!({"trashed":true}))?;
    assert!(action.preview(&lib.db).is_err());
    for (path, original) in files {
        assert_eq!(fs::read(path)?, original)
    }
    Ok(())
}

#[test]
fn generating_into_an_existing_playlist_appends_only_the_batch_sources() -> Result<()> {
    let root = tempfile::tempdir()?;
    let mut lib = Library::open(root.path())?;
    let original = lib
        .add_track(&Track {
            path: "existing.flac".into(),
            duration: 90.,
            ..Default::default()
        })?
        .unwrap();
    let list = lib.playlist(None, "Existing", &[original])?;
    let plan = lib.plan_set(example())?;
    assert!(lib.enqueue_set(&plan, false, Some(list + 1)).is_err());
    assert!(lib.jobs()?.is_empty());
    for pass in 1..=2 {
        let q = lib.enqueue_set(&plan, false, Some(list))?;
        assert_eq!(q.playlist, list);
        lib.move_next(q.queued[2])?;
        let mut ids = vec![0; 3];
        for _ in 1..=3 {
            let j = lib.claim()?.unwrap();
            ids[j.number as usize - 1] = lib.finish_track(
                j.id,
                &Track {
                    path: format!("track-{}.flac", j.id).into(),
                    duration: 60.,
                    ..Default::default()
                },
            )?;
        }
        let master = lib.claim()?.unwrap();
        assert_eq!(
            lib.sources(&master)?
                .2
                .iter()
                .map(|t| t.id)
                .collect::<Vec<_>>(),
            ids
        );
        let mix = lib.finish_track(
            master.id,
            &Track {
                path: format!("mix-{pass}.flac").into(),
                ..Default::default()
            },
        )?;
        let lists = lib.playlists()?;
        assert_eq!(lists.len(), 1);
        assert_eq!(lists[0].members[0], original);
        assert_eq!(lists[0].members.len(), 1 + 3 * pass);
        assert!(lists[0].members.ends_with(&ids));
        assert_eq!(lists[0].mix, Some(mix));
    }
    Ok(())
}
