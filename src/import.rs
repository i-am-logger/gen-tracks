use crate::{audio, config::Config, domain::Track, library::Library, tuning::Tuning};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{
    fs,
    io::{BufRead, BufReader},
    path::{Path, PathBuf},
    time::UNIX_EPOCH,
};

fn read_json(path: &Path) -> Option<Value> {
    let file = fs::File::open(path).ok()?;
    if file.metadata().ok()?.len() > 8_000_000 {
        return None;
    }
    serde_json::from_reader(file).ok()
}

fn model_from_label(label: &str) -> &'static str {
    let label = label.to_lowercase().replace('_', "-");
    ["xl-sft", "xl-turbo", "sft", "turbo", "flash"]
        .into_iter()
        .find(|x| label.contains(x))
        .unwrap_or("")
}

fn guess_genre(text: &str) -> String {
    let label = text.to_lowercase().replace(['_', '-'], " ");
    for (key, genre) in [
        ("jazz fusion", "Jazz Fusion"),
        ("synthwave", "Synthwave"),
        ("indie rock", "Indie Rock"),
        ("acoustic folk", "Acoustic Folk"),
        ("melodic techno", "Melodic Techno"),
        ("neo soul", "Neo-Soul"),
        ("lo fi", "Lo-Fi"),
        ("ambient", "Ambient"),
        ("classical", "Classical"),
        ("jazz", "Jazz"),
        ("house", "House"),
        ("hip hop", "Hip-Hop"),
        ("rock", "Rock"),
        ("r&b", "R&B"),
        ("techno", "Techno"),
        ("pop", "Pop"),
    ] {
        if label.contains(key) {
            return genre.into();
        }
    }
    String::new()
}

fn flash_details(id: &str, cfg: &Config, t: &mut Track) {
    if id.len() != 32 || !id.chars().all(|c| c.is_ascii_hexdigit()) {
        return;
    }
    let dir = cfg.flash().join("outputs/versions").join(id);
    let Some(session) = read_json(&dir.join("session.json")) else {
        return;
    };
    if session["id"] != id {
        return;
    }
    let opts = &session["options"];
    let r = &mut t.recipe;
    r.prompt = opts["caption"].as_str().unwrap_or_default().into();
    r.lyrics = opts["lyrics"].as_str().unwrap_or_default().into();
    r.instrumental = r.lyrics.is_empty() || r.lyrics.trim().eq_ignore_ascii_case("[instrumental]");
    r.seed = opts["seed"].as_u64().and_then(|s| u32::try_from(s).ok());
    if let Some(secs) = opts["duration"].as_f64() {
        r.seconds = secs as u32;
    }
    let mut tuning = Tuning::defaults("flash");
    if let Some(steps) = opts["steps"].as_u64() {
        tuning.steps = steps as u16;
    }
    if let Some(cfg) = opts["cfg_scale"].as_f64() {
        tuning.guidance = cfg as f32;
    }
    if let Some(name) = opts["sampler"].as_str() {
        tuning.sampler = name.into();
    }
    let sampling = &opts["sampling"]["music"];
    if let Some(v) = sampling["temperature"].as_f64() {
        tuning.temperature = v as f32;
    }
    if let Some(v) = sampling["top_k"].as_u64() {
        tuning.top_k = v as u16;
    }
    if let Some(v) = sampling["top_p"].as_f64() {
        tuning.top_p = v as f32;
    }
    tuning.streaming = opts["streaming"] != false;
    if tuning.validate("flash").is_ok() {
        r.settings = Some(tuning);
    }
    if let Ok(events) = fs::File::open(dir.join("events.jsonl")) {
        for line in BufReader::new(events)
            .lines()
            .map_while(Result::ok)
            .take(200)
        {
            let Ok(event) = serde_json::from_str::<Value>(&line) else {
                continue;
            };
            if event["event"] == "metadata" {
                let plan = &event["metadata"];
                t.meta.bpm = plan["bpm"].as_f64().unwrap_or_default().round() as u16;
                t.meta.key = plan["keyscale"].as_str().unwrap_or_default().to_owned();
                break;
            }
        }
    }
}

// Only use a report to enrich a file already discovered on disk. Never
// follow arbitrary paths, run scripts, or treat an unrelated file as audio.
fn enrich(cfg: &Config, t: &mut Track) {
    let file_name = t.path.file_name().unwrap_or_default();
    let folder = t.path.parent().unwrap_or(Path::new("."));
    let report = read_json(&folder.join("report.json")).unwrap_or_default();
    let song = report["songs"].as_array().and_then(|songs| {
        songs.iter().find(|s| {
            s["file"]
                .as_str()
                .is_some_and(|p| Path::new(p).file_name() == Some(file_name))
        })
    });
    let model = song
        .map(|_| {
            model_from_label(
                report["config"]
                    .as_str()
                    .or(report["model"].as_str())
                    .unwrap_or(""),
            )
        })
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| model_from_label(&file_name.to_string_lossy()));
    if model.is_empty() && song.is_none() {
        return;
    }
    t.source = "discovered".into();
    t.recipe.model = model.into();
    if let Some(item) = song {
        if let Some(title) = item["title"].as_str().filter(|s| !s.trim().is_empty()) {
            t.meta.title = title.trim().chars().take(220).collect();
        }
        if let Some(id) = item["id"].as_str()
            && model == "flash"
        {
            flash_details(id, cfg, t);
        }
        if let Some(prompt) = item["caption"].as_str() {
            t.recipe.prompt = prompt.into();
        }
        if let Some(seed) = item["seed"].as_u64() {
            t.recipe.seed = u32::try_from(seed).ok();
        }
        if let Some(bpm) = item["bpm"].as_u64() {
            t.meta.bpm = bpm as u16;
        }
        if let Some(genre) = item["genre"].as_str() {
            t.meta.genre = genre.into();
        }
        if model != "flash" && !model.is_empty() {
            let mut opts = Tuning::defaults(model);
            if let Some(steps) = report["steps"].as_u64() {
                opts.steps = steps as u16;
            }
            if let Some(g) = report["guidance"].as_f64() {
                opts.guidance = g as f32;
            }
            if opts.validate(model).is_ok() {
                t.recipe.settings = Some(opts);
            }
        }
    }
    if t.meta.genre.is_empty() {
        t.meta.genre = guess_genre(&format!("{} {}", t.meta.title, t.recipe.prompt));
    }
    t.recipe.genre = t.meta.genre.clone();
    t.recipe.title = t.meta.title.clone();
    t.meta.cover = audio::cover_for(&t.meta.genre, &t.meta.title);
}

fn collect(path: &Path, paths: &mut Vec<PathBuf>, depth: usize) -> Result<()> {
    ensure!(depth <= 32, "Too many nested audio folders.");
    if path.is_dir() {
        for entry in fs::read_dir(path)? {
            let entry = entry?;
            if entry.file_type()?.is_symlink()
                || entry.file_name().to_string_lossy().starts_with('.')
            {
                continue;
            }
            collect(&entry.path(), paths, depth + 1)?;
        }
    } else if audio::audio_file(path) || depth == 0 {
        paths.push(path.to_owned());
    }
    Ok(())
}

pub fn import(
    lib: &Library,
    roots: &[PathBuf],
    discover: bool,
    progress: impl Fn(usize, usize),
) -> Result<Value> {
    let cfg = lib.config()?;
    let mut paths = vec![];
    let mut errors = vec![];
    for path in roots {
        if let Err(e) = collect(path, &mut paths, 0) {
            errors.push(format!("{} · {e}", path.display()));
        }
    }
    paths.sort();
    paths.dedup();
    paths.sort_by_cached_key(|p| {
        std::cmp::Reverse(p.metadata().ok().and_then(|x| x.modified().ok()))
    });
    let mut ids = vec![];
    let total = paths.len();
    let mut duplicates = 0;
    for (i, path) in paths.into_iter().enumerate() {
        let add = || -> Result<Option<i64>> {
            let path = path.canonicalize().context("File no longer exists.")?;
            if lib.by_path(&path)?.is_some() {
                return Ok(None);
            }
            let mut t = audio::inspect(&path)?;
            if discover || path.starts_with(cfg.models.join("test_outputs")) {
                enrich(&cfg, &mut t);
                if let Ok(time) = path.metadata()?.modified()?.duration_since(UNIX_EPOCH) {
                    t.added = time.as_millis() as i64;
                }
            }
            t.wave = audio::waveform(&t)?;
            if let Some(stream) = t.attached_picture {
                // Some playable files contain damaged covers. Keep the song
                // available and use the editable preset art in that case.
                if let Ok(id) = crate::artwork::cache(&lib.dir, &path, Some(stream)) {
                    t.meta.artwork = id;
                }
            }
            lib.add_track(&t)
        };
        match add() {
            Ok(Some(id)) => ids.push(id),
            Ok(None) => duplicates += 1,
            Err(e) => errors.push(format!(
                "{} · {e:#}",
                path.file_name().unwrap_or_default().to_string_lossy()
            )),
        }
        progress(i + 1, total);
    }
    Ok(json!({"ids":ids,"added":ids.len(),"duplicates":duplicates,"errors":errors,"total":total}))
}

pub fn discover(lib: &Library, progress: impl Fn(usize, usize)) -> Result<Value> {
    let outputs = lib.config()?.models.join("test_outputs");
    if !outputs.is_dir() {
        return Ok(json!({"total":0,"added":0,"duplicates":0,"errors":[]}));
    }
    import(lib, &[outputs], true, progress)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn report_labels_and_duplicate_detection() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let lib = Library::open(dir.path())?;
        let cfg = Config {
            disabled: Default::default(),
            gguf_backend: Default::default(),
            gguf_gpu: String::new(),
            automatic_backups: true,
            notifications: false,
            models: dir.path().to_owned(),
            music: dir.path().join("audio"),
        };
        lib.set("config", &cfg)?;
        let folder = dir.path().join("test_outputs");
        fs::create_dir(&folder)?;
        let path = folder.join("test.flac");
        assert!(
            std::process::Command::new("ffmpeg")
                .args([
                    "-v",
                    "error",
                    "-f",
                    "lavfi",
                    "-i",
                    "anullsrc=r=48000",
                    "-t",
                    "0.1"
                ])
                .arg(&path)
                .status()?
                .success()
        );
        fs::write(folder.join("report.json"),json!({"config":"acestep-v15-xl-sft","songs":[{"file":"test.flac","title":"Jazz Fusion"},{"file":"/unexpected.wav"}]}).to_string())?;
        assert_eq!(discover(&lib, |_, _| {})?["added"], 1);
        let t = &lib.tracks()?[0];
        assert_eq!(t.meta.title, "Jazz Fusion");
        assert_eq!(t.recipe.model, "xl-sft");
        assert_eq!(t.meta.genre, "Jazz Fusion");
        assert_eq!(discover(&lib, |_, _| {})?["duplicates"], 1);
        Ok(())
    }
}
