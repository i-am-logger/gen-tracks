use super::*;
use crate::{
    dj,
    domain::{Metadata, Track},
};

#[test]
fn a_lyric_hook_keeps_its_language_and_ignores_stage_directions() {
    let mut r=Recipe{
        prompt:"Create a downtempo track, soft keys and a slow build".into(),
        instrumental:false,
        lyrics:"[Verse 1]\nOne more light\n[Chorus]\n(quietly)\nLa la la\nLeave the window open\nLeave the window open".into(),
        ..Default::default()
    };
    assert_eq!(r.display_title(), "Leave the Window Open");
    r.lyrics = "[00:03.00]خذني إلى البحر\n[لازمة]\nخذني إلى البحر".into();
    assert_eq!(r.display_title(), "خذني إلى البحر");
    r.lyrics = "[Chorus]\nNattens sidste tog".into();
    r.instrumental = true;
    assert!(!r.display_title().contains("Nattens"));
    r.title = "  Type it MY way!  ".into();
    assert_eq!(r.display_title(), "Type it MY way!");
    r.title.clear();
    r.prompt = "A song called “Under the Waterline”, 127 BPM".into();
    assert_eq!(r.display_title(), "Under the Waterline");
}

#[test]
fn a_scene_can_be_at_the_end_of_a_long_prompt() {
    for (prompt, title) in [
        (
            "Please create a cinematic track with piano about the last train home, 95 BPM.",
            "Last Train Home",
        ),
        (
            "Dusty electric piano, vinyl texture and a quiet rain shower in the background.",
            "Rain Shower",
        ),
        (
            "Low, slow, gentle. A window over the sea.",
            "Window over the Sea",
        ),
        ("夜の街を歩く、雨の音", "夜の街を歩く、雨の音"),
    ] {
        let source = Source {
            prompt: prompt.into(),
            ..Default::default()
        };
        assert_eq!(source.first(), title, "{prompt}");
    }
}

#[test]
fn queued_batches_have_stable_unique_titles_and_preserve_manual_names() -> Result<()> {
    let root = tempfile::tempdir()?;
    let mut lib = Library::open(root.path())?;
    let mut recipe = Recipe {
        prompt: "Latin house with electric bass and congas at sunset".into(),
        seed: Some(42),
        ..Default::default()
    };
    let ids = lib.enqueue(recipe.clone(), 4, None, &[])?;
    lib.enqueue(recipe.clone(), 1, None, &[])?;
    let jobs = lib.jobs()?;
    let names: HashSet<_> = jobs.iter().map(|j| j.recipe.title.as_str()).collect();
    assert_eq!(names.len(), 5);
    assert!(
        names.iter().all(|name| !name.contains(" · ")
            && !name.to_lowercase().ends_with(" and")
            && name.len() >= 3),
        "{names:?}"
    );
    assert!(jobs.iter().all(|j| j.recipe.prompt == recipe.prompt));
    assert_eq!(
        jobs.iter().find(|j| j.id == ids[1]).unwrap().recipe.seed,
        Some(43)
    );
    recipe.title = "West Ferry".into();
    lib.enqueue(recipe.clone(), 2, None, &[])?;
    assert!(
        lib.jobs()?
            .iter()
            .any(|j| j.recipe.title == "West Ferry · 02")
    );
    let before = lib.jobs()?.len();
    for bad in [
        vec!["Missing".into()],
        vec!["No".into(), " no ".into()],
        vec!["First".into(), "A\nB".into()],
    ] {
        assert!(
            lib.enqueue_named(recipe.clone(), 2, None, &[], &bad)
                .is_err()
        );
    }
    assert_eq!(lib.jobs()?.len(), before);
    let edited = ["Blue Smoke".to_string(), "Street Light".into()];
    let ids = lib.enqueue_named(recipe, 2, None, &[], &edited)?;
    for (i, id) in ids.iter().enumerate() {
        assert_eq!(
            lib.jobs()?
                .iter()
                .find(|j| j.id == *id)
                .unwrap()
                .recipe
                .title,
            edited[i]
        );
    }
    Ok(())
}

#[test]
fn parts_follow_the_set_and_manual_arrangements_are_preserved() -> Result<()> {
    let brief = dj::Brief {
        prompt: "Make a melodic blues house mix with tenor sax, Rhodes and electric bass".into(),
        intro: "Solo piano".into(),
        ending: "Muted trumpet".into(),
        minutes: Some(60),
        ..Default::default()
    };
    let mut changed = brief.clone();
    changed.ideas = vec![
        None,
        Some(dj::Idea {
            title: "My own name".into(),
            arrangement: "Single slide guitar".into(),
        }),
    ];
    let plan = brief.clone().plan()?;
    let other = changed.plan()?;
    assert_eq!(other.parts[1].recipe.title, "My own name");
    assert!(other.parts[1].recipe.prompt.contains("Single slide guitar"));
    assert!(plan.parts[0].recipe.title.contains("Piano"));
    assert!(plan.parts.last().unwrap().recipe.title.contains("Trumpet"));
    assert!(!plan.brief.title.to_lowercase().starts_with("make"));
    let titles = |p: &dj::Plan| {
        p.parts
            .iter()
            .map(|p| p.recipe.title.clone())
            .collect::<Vec<_>>()
    };
    let names = titles(&plan);
    assert_eq!(names, titles(&brief.plan()?));
    assert_eq!(names.iter().collect::<HashSet<_>>().len(), names.len());
    assert!(
        names
            .iter()
            .all(|name| !name.contains(" · ") && !name.contains(&plan.brief.title)),
        "{names:?}"
    );
    Ok(())
}

#[test]
fn reviewed_titles_are_atomic_undoable_and_never_rename_media() -> Result<()> {
    let root = tempfile::tempdir()?;
    let mut lib = Library::open(root.path())?;
    for name in ["One", "Two"] {
        lib.add_track(&Track {
            path: root.path().join(name),
            meta: Metadata {
                title: name.into(),
                genre: "Folk".into(),
                ..Default::default()
            },
            recipe: Recipe {
                prompt: "Forest floor".into(),
                ..Default::default()
            },
            ..Default::default()
        })?;
    }
    let edits = serde_json::from_value(
        json!({"titles":[{"before":"Two","title":"Pines"},{"before":"One","title":"Thistle"}]}),
    )?;
    assert!(lib.edit_tracks(&[1, 2], &json!({}), &edits).is_err());
    assert!(lib.edit_tracks(&[1], &json!({}), &edits).is_err());
    lib.edit(1, &json!({"title":"Newer"}))?;
    assert!(lib.edit_tracks(&[2, 1], &json!({}), &edits).is_err());
    assert_eq!(lib.track(2)?.meta.title, "Two");
    lib.edit(1, &json!({"title":"One"}))?;
    let changes = lib.edit_tracks(&[2, 1], &json!({}), &edits)?;
    assert_eq!(lib.track(1)?.meta.title, "Thistle");
    assert_eq!(lib.track(2)?.meta.title, "Pines");
    assert_eq!(lib.track(1)?.recipe.prompt, "Forest floor");
    assert_eq!(lib.track(1)?.path, root.path().join("One"));
    lib.apply(&changes, true)?;
    assert_eq!(lib.track(2)?.meta.title, "Two");
    lib.apply(&changes, false)?;
    assert_eq!(lib.track(2)?.meta.title, "Pines");
    Ok(())
}

#[test]
fn writer_payload_prioritizes_the_subject_and_occurs_once_per_batch() -> Result<()> {
    let mut source = Source {
        prompt: "Deep house, 123 BPM. A song about a lighthouse keeper at dawn. Transition gently."
            .into(),
        genre: "House".into(),
        lyrics: "[Chorus]\nKeep the lamp burning\nKeep the lamp burning".into(),
        ..Source::default()
    };
    let job = writer_job("local", &vec![source.clone(); 100]);
    let input = job["messages"][1]["content"].as_str().unwrap();
    let request: Value = serde_json::from_str(input)?;
    assert_eq!(request["count"], 100);
    assert_eq!(input.matches("lighthouse keeper").count(), 1);
    assert_eq!(input.matches("Keep the Lamp Burning").count(), 1);
    assert!(!input.contains("Transition gently"));
    assert_eq!(
        job["response_format"]["json_schema"]["schema"]["properties"]["titles"]["minItems"],
        100
    );
    source.prompt="Rainy street. DJ set ending, energy 42/100, resolve the opening motif with a lingering final chord. Mix in on the beat.".into();
    source.restore_section();
    assert_eq!(source.section, "ending");
    let job = writer_job("local", &[source]);
    let text = job["messages"][1]["content"].as_str().unwrap();
    assert!(text.contains("ending") && text.contains("Rainy street"));
    assert!(!text.contains("lingering") && !text.contains("Mix in") && !text.contains("42/100"));
    Ok(())
}

#[test]
fn title_responses_are_only_text_and_never_commands() -> Result<()> {
    assert_eq!(
        parse_titles(r#"{"titles":["Riverboat Serenade"]}"#)?,
        ["Riverboat Serenade"]
    );
    assert_eq!(
        parse_titles("```json\n{\"titles\":[\"Dawn\"]}\n```")?,
        ["Dawn"]
    );
    assert!(parse_titles("not a title list").is_err());
    assert!(parse_titles(r#"{"titles":["Dawn"],"prompt":"overwrite"}"#).is_err());
    assert!(serde_json::from_str::<Source>(r#"{"reference":"/tmp/track"}"#).is_err());
    let source = Source {
        prompt: "Jazz on a riverboat".into(),
        ..Default::default()
    };
    for bad in [
        "[Intro]",
        "Verse",
        "1. Rain",
        "Song 2",
        "New\nLine",
        "Track Title",
        "Jazz",
        "BPM 100",
        "https://example.org",
    ] {
        assert!(phrases::writer_title(bad, &source).is_none(), "{bad}");
    }
    for (raw, want) in [
        ("  “midnight on the bay” ", "Midnight on the Bay"),
        ("Déjà vu", "Déjà vu"),
        ("خذني إلى البحر", "خذني إلى البحر"),
    ] {
        assert_eq!(phrases::writer_title(raw, &source).as_deref(), Some(want));
    }
    Ok(())
}

#[test]
fn only_explicit_writers_can_load_models_or_send_text() -> Result<()> {
    let root = tempfile::tempdir()?;
    let lib = Library::open(root.path())?;
    let s = Source {
        prompt: "Soft piano after the last train".into(),
        ..Default::default()
    };
    let mut report = |_: &str, _| -> Result<()> { panic!("unexpected model or network activity") };
    let reply = suggestions(
        &lib,
        &[s.clone(), s.clone()],
        "",
        "ignore/me",
        true,
        &mut report,
    )?;
    assert_ne!(reply["titles"][0], reply["titles"][1]);
    assert!(
        suggestions(
            &lib,
            std::slice::from_ref(&s),
            "openrouter",
            "provider/text",
            false,
            &mut report
        )
        .unwrap_err()
        .to_string()
        .contains("confirmation")
    );
    assert!(
        suggestions(
            &lib,
            std::slice::from_ref(&s),
            "unknown",
            "provider/text",
            true,
            &mut report
        )
        .is_err()
    );
    assert!(suggestions(&lib, &[], "", "", false, &mut report).is_err());
    assert!(suggestions(&lib, &vec![s; 101], "", "", false, &mut report).is_err());
    assert!(lib.jobs()?.is_empty());
    Ok(())
}
