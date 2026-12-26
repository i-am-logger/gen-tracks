use super::*;
use crate::{cloud, domain::Reference};
use base64::{Engine as _, engine::general_purpose::STANDARD};

// Replace only the paid request boundary. Use real SQLite, FFmpeg and the
// actual cloud response readers. No DNS, keyring, GPU or live key is needed.
struct Mock {
    audio: Vec<u8>,
    requests: u32,
    ids: Vec<String>,
    fail_download: bool,
    pending_google: bool,
    saw_reference: bool,
    poll: u32,
}

fn silence(path: &Path, seconds: u32) -> Result<Vec<u8>> {
    let status = Command::new("ffmpeg")
        .args([
            "-nostdin",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "anullsrc=channel_layout=stereo:sample_rate=48000",
            "-t",
        ])
        .arg(seconds.to_string())
        .args(["-metadata", "title=NEVER_SHARE_FILENAME"])
        .arg(path)
        .status()?;
    ensure!(status.success(), "Could not prepare test audio.");
    Ok(fs::read(path)?)
}

impl Mock {
    fn new(dir: &Path) -> Result<Self> {
        Ok(Self {
            audio: silence(&dir.join("test.wav"), 1)?,
            requests: 0,
            ids: vec![],
            fail_download: false,
            pending_google: false,
            saw_reference: false,
            poll: 0,
        })
    }
}

impl Transport for Mock {
    fn credits(&self) -> Option<f64> {
        Some(97.5)
    }
    fn wait(&self, _: u64, report: &mut Report<'_>) -> Result<()> {
        report("", 0.)
    }
    fn request(
        &mut self,
        endpoint: Endpoint<'_>,
        body: Option<&Value>,
        report: &mut Report<'_>,
    ) -> Result<Vec<u8>> {
        report("", 0.)?;
        if let Some(body) = body {
            self.requests += 1;
            let s = body.to_string();
            for word in [
                "PRIVATE",
                "NEVER_SHARE_FILENAME",
                "playlist",
                "title",
                "seed",
                "settings",
            ] {
                assert!(!s.contains(word));
            }
        }
        let value = match endpoint {
            Endpoint::AceStart(nonce) => {
                assert_eq!(nonce.len(), 32);
                self.ids.push(nonce.to_string());
                assert_eq!(body.unwrap()["capability"], "song_generate");
                json!({"task_id":"task-123","status":"queued"})
            }
            Endpoint::AceTask(id) => {
                assert_eq!(id, "task-123");
                assert!(body.is_none());
                self.poll += 1;
                if self.poll == 1 {
                    json!({"status":"running"})
                } else {
                    json!({"status":"succeeded","price_usd":"0.14","result":{"songs":[{"flac_url":"https://media.example.org/track?signature=PRIVATE"}]}})
                }
            }
            Endpoint::Audio(url) => {
                assert!(url.contains("signature=PRIVATE") && body.is_none());
                ensure!(!self.fail_download, "Transfer interrupted.");
                return Ok(self.audio.clone());
            }
            Endpoint::Google(id) => {
                if let Some(id) = id {
                    assert_eq!(id, "v1_result");
                    ensure!(
                        !(self.pending_google && self.fail_download),
                        "Transfer interrupted."
                    );
                    self.pending_google = false;
                    assert!(body.is_none());
                } else {
                    let b = body.unwrap();
                    if b["input"].is_array() {
                        let wav = STANDARD.decode(b["input"][1]["data"].as_str().unwrap())?;
                        assert_eq!(&wav[..4], b"RIFF");
                        assert!((5_760_000..5_761_024).contains(&wav.len()));
                        assert!(!String::from_utf8_lossy(&wav).contains("NEVER_SHARE_FILENAME"));
                        self.saw_reference = true;
                    }
                }
                if self.pending_google {
                    json!({"id":"v1_result","status":"in_progress"})
                } else {
                    json!({"id":"v1_result","steps":[{"type":"model_output","content":[{"type":"audio","data":STANDARD.encode(&self.audio)}]}],
                        "usage":{"total_tokens":123}})
                }
            }
            Endpoint::Eleven => {
                assert_eq!(body.unwrap()["force_instrumental"], true);
                assert_eq!(body.unwrap()["music_length_ms"], 60000);
                return Ok(self.audio.clone());
            }
            _ => bail!("Unexpected endpoint"),
        };
        Ok(serde_json::to_vec(&value)?)
    }
}

fn recipe(id: &str) -> Recipe {
    Recipe {
        model: id.to_owned(),
        title: "PRIVATE".into(),
        prompt: "Glassy plucks at dusk".into(),
        seconds: 60,
        genre: "Ambient".into(),
        ..Default::default()
    }
}

fn render_one(db: &mut Library, http: &mut Mock) -> Result<()> {
    let job = db.claim()?.expect("waiting job");
    assert!(db.claim()?.is_none());
    let output = db.dir.join(format!("result-{}.flac", job.id));
    let request = Request::load(db, &job)?;
    let m = model(&job.recipe.model).unwrap();
    let result = request.render(m, http, &output, &mut |_, _| Ok(()));
    if let Err(e) = result {
        db.failed(job.id, &e.to_string())?;
        return Err(e);
    }
    let mut t = audio::inspect(&output)?;
    assert_eq!(t.format, "FLAC");
    t.recipe = job.recipe.clone();
    t.meta.title = job.recipe.display_title();
    let published = audio::publish(t, &db.dir.join("collection"), job.id, &db.dir)?;
    db.finish_track(job.id, &published)?;
    Ok(())
}

#[test]
fn paid_jobs_are_sequential_and_usage_outlives_history() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut db = Library::open(dir.path())?;
    let mut http = Mock::new(dir.path())?;
    let playlist = db.playlist(None, "Renders", &[])?;
    for name in ["ace-cloud", "lyria-4", "elevenlabs"] {
        let r = recipe(name);
        assert!(cloud::authorize(&r, false, false).is_err());
        assert!(db.enqueue(r.clone(), 1, None, &["turbo".into()]).is_err());
        db.enqueue(r, 2, Some(playlist), &[])?;
    }
    assert!(
        usage::summary(&db, 0)?["models"]
            .as_array()
            .unwrap()
            .is_empty()
    );
    for _ in 0..6 {
        render_one(&mut db, &mut http)?;
    }
    assert_eq!(http.requests, 6);
    assert_ne!(http.ids[0], http.ids[1]);
    assert_eq!(db.playlists()?[0].members.len(), 6);
    let jobs = db.jobs()?;
    assert!(
        jobs.iter().all(|j| j.state == "complete"
            && j.recipe.seed.is_none()
            && j.recipe.settings.is_none())
    );
    assert!(jobs.iter().any(|j| j.recipe.title.ends_with("02")));
    let totals = usage::summary(&db, 0)?;
    let rows = totals["models"].as_array().unwrap();
    assert_eq!(rows.len(), 3);
    for row in rows {
        assert_eq!(row["requests"], 2);
        assert_eq!(row["completed"], 2);
        assert!((row["seconds"].as_f64().unwrap() - 2.).abs() < 0.01);
        match row["provider"].as_str().unwrap() {
            "ace" => {
                assert_eq!(row["reportedCents"], 28.0);
                assert!(row["estimatedCents"].is_null())
            }
            "lyria" => {
                assert_eq!(row["estimatedCents"], 20);
                assert_eq!(row["tokens"], 246);
            }
            "elevenlabs" => assert_eq!(row["credits"], 195.0),
            _ => unreachable!(),
        }
    }
    assert!(!totals.to_string().contains("PRIVATE"));
    assert_eq!(usage::summary(&db, i64::MAX)?["models"], json!([]));
    let snapshot = crate::backup::manual(&db)?;
    assert!(!String::from_utf8_lossy(&fs::read(snapshot)?).contains("signature=PRIVATE"));
    db.clear_history()?;
    assert!(db.jobs()?.is_empty());
    assert_eq!(usage::summary(&db, 0)?, totals);
    assert_eq!(db.tracks()?.len(), 6);
    Ok(())
}

#[test]
fn retry_uses_saved_identifiers_without_resubmission() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut db = Library::open(dir.path())?;
    let mut http = Mock::new(dir.path())?;
    for id in ["ace-cloud", "lyria-4"] {
        let job = db.enqueue(recipe(id), 1, None, &[])?[0];
        http.fail_download = true;
        http.pending_google = true;
        assert!(render_one(&mut db, &mut http).is_err());
        assert_eq!(db.job(job)?.state, "failed");
        let before = http.requests;
        drop(db);
        db = Library::open(dir.path())?;
        assert!(db.job(job)?.can_recover);
        db.retry(job, true)?;
        http.fail_download = false;
        http.pending_google = false;
        render_one(&mut db, &mut http)?;
        assert_eq!(before, http.requests);
        assert_eq!(db.job(job)?.state, "complete");
    }
    for row in usage::summary(&db, 0)?["models"].as_array().unwrap() {
        assert_eq!(row["requests"], 1);
        assert_eq!(row["completed"], 1);
        assert_eq!(row["failed"], 0);
    }
    Ok(())
}

#[test]
fn consent_and_file_identity_before_reference_upload() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut db = Library::open(dir.path())?;
    let mut http = Mock::new(dir.path())?;
    let path = dir.path().join("NEVER_SHARE_FILENAME.flac");
    silence(&path, 35)?;
    let mut r = recipe("lyria-4");
    r.reference = Some(Reference {
        title: "PRIVATE".into(),
        path: path.clone(),
        offset: Some(2),
    });
    assert!(cloud::authorize(&r, true, false).is_err());
    cloud::authorize(&r, true, true)?;
    for m in cloud::MODELS.iter().filter(|m| !m.reference) {
        let other = Recipe {
            model: m.id.into(),
            seconds: m.min,
            ..r.clone()
        };
        assert!(other.validate().is_err());
    }
    db.enqueue(r, 2, None, &[])?;
    render_one(&mut db, &mut http)?;
    assert!(http.saw_reference);
    fs::write(&path, b"changed")?;
    let err = render_one(&mut db, &mut http).unwrap_err();
    assert!(err.to_string().contains("changed"));
    assert_eq!(http.requests, 1);
    assert_eq!(usage::summary(&db, 0)?["models"][0]["references"], 1);
    Ok(())
}

#[test]
fn asynchronous_google_result_is_polled_without_a_second_post() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut db = Library::open(dir.path())?;
    let mut http = Mock::new(dir.path())?;
    http.pending_google = true;
    db.enqueue(recipe("lyria-3.5"), 1, None, &[])?;
    render_one(&mut db, &mut http)?;
    assert_eq!(http.requests, 1);
    assert!(!http.pending_google);
    Ok(())
}

#[test]
fn resume_lyria_download_without_reading_or_resending_a_moved_clip() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut db = Library::open(dir.path())?;
    let mut http = Mock::new(dir.path())?;
    let path = dir.path().join("reference.flac");
    silence(&path, 31)?;
    let mut r = recipe("lyria-4");
    r.reference = Some(Reference {
        title: "PRIVATE".into(),
        path: path.clone(),
        offset: None,
    });
    let job = db.enqueue(r, 1, None, &[])?[0];
    http.pending_google = true;
    http.fail_download = true;
    assert!(render_one(&mut db, &mut http).is_err());
    assert!(http.saw_reference);
    assert_eq!(http.requests, 1);
    drop(db);
    fs::rename(&path, dir.path().join("moved.flac"))?;
    db = Library::open(dir.path())?;
    assert!(db.job(job)?.can_recover);
    db.retry(job, true)?;
    http.fail_download = false;
    http.saw_reference = false;
    render_one(&mut db, &mut http)?;
    assert!(!http.saw_reference);
    assert_eq!(http.requests, 1);
    let totals = usage::summary(&db, 0)?;
    let row = &totals["models"][0];
    assert_eq!(row["requests"], 1);
    assert_eq!(row["references"], 1);
    assert_eq!(row["completed"], 1);
    assert_eq!(row["estimatedCents"], 10);
    Ok(())
}

#[test]
fn stale_recovery_cannot_start_a_second_submission() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut db = Library::open(dir.path())?;
    let mut http = Mock::new(dir.path())?;
    let id = db.enqueue(recipe("ace-cloud"), 1, None, &[])?[0];
    http.fail_download = true;
    assert!(render_one(&mut db, &mut http).is_err());
    assert!(db.job(id)?.can_recover);
    db.db
        .execute("UPDATE cloud_requests SET remote='[]' WHERE job=?", [id])?;
    assert!(!db.job(id)?.can_recover);
    assert!(db.retry(id, true).is_err());
    assert!(db.claim()?.is_none());
    assert_eq!(http.requests, 1);
    assert_eq!(db.job(id)?.state, "failed");
    Ok(())
}

#[test]
fn invalid_data_never_becomes_a_track() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut db = Library::open(dir.path())?;
    let mut http = Mock::new(dir.path())?;
    http.audio = vec![0; 1024];
    db.enqueue(recipe("elevenlabs"), 1, None, &[])?;
    assert!(render_one(&mut db, &mut http).is_err());
    assert!(db.tracks()?.is_empty());
    let totals = usage::summary(&db, 0)?;
    let row = &totals["models"][0];
    assert_eq!(row["failed"], 1);
    assert_eq!(row["credits"], 97.5);
    Ok(())
}

#[test]
fn restored_queue_requires_new_cloud_confirmation() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let mut lib = Library::open(dir.path())?;
    lib.enqueue(recipe("ace-hermes"), 1, None, &[])?;
    lib.enqueue(recipe("turbo"), 1, None, &[])?;
    let backup = crate::backup::manual(&lib)?;
    let dest = dir.path().join("recovered");
    crate::backup::restore(&backup, &dest)?;
    let restored = Library::open(&dest)?;
    assert_eq!(restored.get::<bool>("paused")?, Some(true));
    assert_eq!(restored.job(1)?.state, "failed");
    assert_eq!(restored.job(2)?.state, "queued");
    assert_eq!(lib.job(1)?.state, "queued");
    assert_eq!(lib.job(2)?.state, "queued");
    assert!(cloud::authorize(&restored.job(1)?.recipe, false, false).is_err());
    Ok(())
}
