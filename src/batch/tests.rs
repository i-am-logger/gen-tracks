use super::*;
use crate::domain::Track;

fn request(mode: Mode, count: u32) -> Request {
    Request {
        recipe: Recipe {
            prompt: "Sunlight through a train window".into(),
            genre: "Deep House".into(),
            seed: Some(12),
            ..Default::default()
        },
        mode,
        count,
        diversity: 75,
        writer: String::new(),
        remote: String::new(),
        allow_cloud: false,
    }
}

#[test]
fn one_hundred_songs_keep_a_genre_and_change_the_music() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let lib = Library::open(dir.path())?;
    let mut req = request(Mode::Collection, 100);
    let plan = req.plan(&lib, &mut |_, _| Ok(()))?;
    assert_eq!(plan.tracks.len(), 100);
    let keys = plan.tracks.iter().map(|t| &t.key).collect::<HashSet<_>>();
    let tempos = plan.tracks.iter().map(|t| t.bpm).collect::<HashSet<_>>();
    assert!(keys.len() > 5 && tempos.len() > 8);
    assert!(
        plan.tracks
            .iter()
            .all(|t| (113..=127).contains(&t.bpm) && t.prompt.contains(&req.recipe.prompt))
    );
    assert!(
        plan.tracks
            .iter()
            .any(|t| t.prompt.contains("electric piano"))
    );
    req.diversity = 0;
    let subtle = req.plan(&lib, &mut |_, _| Ok(()))?;
    assert!(
        subtle
            .tracks
            .iter()
            .all(|t| t.bpm == 120 && t.key == subtle.tracks[0].key)
    );
    assert_ne!(plan.tracks[0].prompt, subtle.tracks[0].prompt);
    assert!(lib.playlists()?.is_empty() && lib.jobs()?.is_empty());
    Ok(())
}

#[test]
fn album_tags_seeds_and_order_survive_serial_generation() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut lib = Library::open(dir.path())?;
    let mut req = request(Mode::Album, 6);
    req.recipe.title = "Window Seat".into();
    req.recipe.same_seed = true;
    req.recipe.instrumental = false;
    req.recipe.lyrics = "My own words".into();
    let mut plan = req.plan(&lib, &mut |_, _| Ok(()))?;
    assert!(plan.tracks[0].prompt.contains("Opening track"));
    assert!(plan.tracks[4].prompt.contains("Emotional peak"));
    assert!(plan.tracks[5].prompt.contains("Closing reprise"));
    assert_eq!(plan.tracks[0].key, plan.tracks[5].key);
    plan.tracks[2].title = "Window Lights".into();
    plan.tracks[2].prompt = "An electric piano over a muted bass pulse".into();
    let (ids, dest) =
        lib.enqueue_batch(req.recipe.clone(), req.count, None, &[], &[], Some(&plan))?;
    assert_eq!(lib.playlists()?[0].name, "Window Seat");
    let mut members = vec![];
    for (i, id) in ids.iter().enumerate() {
        let job = lib.claim()?.unwrap();
        assert_eq!(job.id, *id);
        assert!(lib.claim()?.is_none() && !job.dj_set);
        assert_eq!(job.playlist, dest);
        assert_eq!(job.batch, ids[0]);
        assert_eq!(job.recipe.seed, Some(12));
        assert_eq!(job.recipe.album, plan.name);
        assert_eq!(job.recipe.title, plan.tracks[i].title);
        assert_eq!(job.recipe.prompt, plan.tracks[i].prompt);
        assert_eq!(job.recipe.genre, req.recipe.genre);
        assert_eq!(job.recipe.lyrics, req.recipe.lyrics);
        assert_eq!(job.recipe.tuning(), req.recipe.tuning());
        members.push(lib.finish_track(
            *id,
            &Track {
                path: format!("song-{i}.flac").into(),
                recipe: job.recipe,
                ..Default::default()
            },
        )?);
    }
    assert!(lib.claim()?.is_none());
    assert_eq!(lib.playlists()?[0].members, members);
    assert_eq!(lib.track(members[2])?.recipe.title, "Window Lights");
    Ok(())
}

#[test]
fn explicit_musical_constraints_and_atomic_queue() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut lib = Library::open(dir.path())?;
    let mut req = request(Mode::Collection, 3);
    req.recipe.prompt = "Solo piano, 124 BPM, C major".into();
    req.recipe.genre = "Jazz".into();
    let mut plan = req.plan(&lib, &mut |_, _| Ok(()))?;
    assert!(
        plan.tracks
            .iter()
            .all(|s| s.bpm == 124 && s.key == "C major" && !s.prompt.contains("trumpet"))
    );
    plan.tracks[1].bpm = 123;
    assert!(
        lib.enqueue_batch(req.recipe.clone(), 3, None, &[], &[], Some(&plan))
            .is_err()
    );
    plan.tracks[1].bpm = 124;
    plan.tracks[2].prompt = plan.tracks[0].prompt.to_uppercase() + "!";
    assert!(
        lib.enqueue_batch(req.recipe.clone(), 3, None, &[], &[], Some(&plan))
            .is_err()
    );
    plan.tracks[2].prompt = "Another idea".into();
    assert!(
        lib.enqueue_batch(
            req.recipe.clone(),
            3,
            None,
            &["turbo".into()],
            &[],
            Some(&plan)
        )
        .is_err()
    );
    // Fail after inserting the first job and the playlist to exercise rollback.
    lib.db.execute_batch(
        "CREATE TRIGGER refuse_second BEFORE INSERT ON jobs WHEN NEW.number=2
        BEGIN SELECT RAISE(ABORT,'second job failed'); END;",
    )?;
    assert!(
        lib.enqueue_batch(req.recipe.clone(), 3, None, &[], &[], Some(&plan))
            .is_err()
    );
    assert!(lib.jobs()?.is_empty() && lib.playlists()?.is_empty());
    lib.db.execute_batch("DROP TRIGGER refuse_second;")?;
    let existing = lib.playlist(None, &plan.name, &[])?;
    assert!(
        lib.enqueue_batch(req.recipe.clone(), 3, None, &[], &[], Some(&plan))
            .is_err()
    );
    assert!(lib.jobs()?.is_empty());
    lib.enqueue_batch(req.recipe, 3, Some(existing), &[], &[], Some(&plan))?;
    assert_eq!(lib.jobs()?.len(), 3);
    Ok(())
}

#[test]
fn cloud_audio_and_text_are_separate() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut lib = Library::open(dir.path())?;
    let mut req = request(Mode::Collection, 4);
    req.recipe.model = "lyria-4".into();
    req.recipe.seed = None;
    req.writer = "openrouter".into();
    req.remote = "openrouter/free".into();
    let err = req.plan(&lib, &mut |_, _| Ok(())).unwrap_err();
    assert!(err.to_string().contains("explicit confirmation"), "{err}");
    req.writer = "instant".into();
    let plan = req.plan(&lib, &mut |_, _| Ok(()))?;
    let attempts: i64 = lib
        .db
        .query_row("SELECT count(*) FROM cloud_usage", [], |r| r.get(0))?;
    assert_eq!(attempts, 0);
    lib.enqueue_batch(req.recipe, 4, None, &[], &[], Some(&plan))?;
    let pending: i64 = lib
        .db
        .query_row("SELECT count(*) FROM cloud_requests", [], |r| r.get(0))?;
    assert_eq!(pending, 4);
    assert!(
        lib.jobs()?
            .iter()
            .all(|j| j.recipe.seed.is_none() && j.recipe.album.is_empty())
    );
    Ok(())
}

#[test]
fn caption_limits_respect_the_music_model_and_lyrics() -> Result<()> {
    let folder = tempfile::tempdir()?;
    let lib = Library::open(folder.path())?;
    let mut req = request(Mode::Album, 3);
    req.recipe.model = "turbo".into();
    req.recipe.prompt = "柔らかい音色 ".repeat(49);
    let response = req.preview(&lib, &mut |_, _| Ok(()))?;
    assert_eq!(
        response["captionLimits"],
        serde_json::json!([511, 511, 511])
    );
    for song in response["plan"]["tracks"].as_array().unwrap() {
        let prompt = song["prompt"].as_str().unwrap();
        assert!(prompt.starts_with(req.recipe.prompt.trim()) && prompt.chars().count() < 500);
    }
    req.recipe.model = "flash".into();
    req.recipe.instrumental = false;
    req.recipe.lyrics = "x".repeat(3296);
    assert_eq!(
        req.preview(&lib, &mut |_, _| Ok(()))?["captionLimits"][0],
        800
    );
    Ok(())
}

#[test]
fn genre_guidance_uses_local_instruments_and_respects_solo_briefs() {
    let mut req = request(Mode::Collection, 8);
    req.recipe.prompt = "A warm piano introduction".into();
    req.diversity = 100;
    for (genre, sound, center) in [
        ("Drum & Bass", "resonant synth", 174_u16),
        ("Deep House", "dub chords", 120),
        ("Reggae", "nylon guitar", 78),
        ("Reggaeton", "brass stabs", 96),
        ("Folk", "fiddle", 96),
        ("Jazz", "tenor sax", 90),
        ("Metal", "overdriven guitar", 144),
        ("Trap", "filtered keys", 140),
        ("Ambient", "chimes", 78),
    ] {
        req.recipe.genre = genre.to_owned();
        let songs = palette::arrange(&req, 0);
        assert!(
            songs.iter().any(|t| t.prompt.contains(sound)),
            "{genre} missing {sound}"
        );
        assert!(
            songs.iter().all(|t| t.bpm.abs_diff(center) <= 9),
            "{genre} tempo"
        );
    }
    req.recipe.genre = "Jazz".into();
    for text in [
        "Solo piano",
        "Piano only",
        "Keys without horns",
        "No brass, please",
    ] {
        req.recipe.prompt = text.into();
        assert!(
            palette::arrange(&req, 0)
                .iter()
                .all(|t| !t.prompt.contains("trumpet") && !t.prompt.contains("sax"))
        );
    }
}
