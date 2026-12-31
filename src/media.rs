//! Media Manager operations. Library edits never rename or remove files.
use crate::{audio, domain::Metadata, library::Library};
use anyhow::{Context, Result, ensure};
use rusqlite::{Transaction, TransactionBehavior::Immediate, params};
use serde::Deserialize;
use serde_json::Value;
use std::{
    collections::{HashMap, HashSet},
    fs,
    io::ErrorKind,
    path::Path,
};

#[derive(Debug, Default, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Transform {
    pattern: Option<String>,
    titles: Vec<TitleEdit>,
    first: u32,
    append_tags: bool,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
struct TitleEdit {
    before: String,
    title: String,
}

impl Transform {
    pub fn validate_titles(&self, ids: &[i64]) -> Result<()> {
        if !self.titles.is_empty() {
            ensure!(
                self.pattern.is_none()
                    && ids.len() == self.titles.len()
                    && ids.len() <= 100
                    && ids.iter().collect::<HashSet<_>>().len() == ids.len(),
                "Choose one title per selected song."
            );
        }
        Ok(())
    }
    /// Expand against each original inside the same transaction as the edit.
    /// A title containing braces is literal. Numbering follows visual order.
    pub fn patch(&self, old: &Metadata, fields: &Value, index: usize) -> Result<Metadata> {
        let mut data = fields.clone();
        ensure!(data.is_object(), "Expected track fields.");
        if let Some(change) = self.titles.get(index) {
            ensure!(
                old.title == change.before,
                "A title changed while you were reviewing. Reopen the suggestions."
            );
            ensure!(
                !change.title.chars().any(char::is_control),
                "Use a single line for the title."
            );
            data["title"] = change.title.clone().into();
        }
        if let Some(pattern) = &self.pattern {
            ensure!(
                self.first <= 9999 && pattern.chars().count() <= 240,
                "Shorten the title pattern or starting number."
            );
            let number = format!("{:02}", self.first as usize + index);
            data["title"] = pattern
                .replace("{number}", &number)
                .replace("{title}", &old.title)
                .into();
        }
        if self.append_tags {
            let tags = data["tags"].as_str().context("Enter tags to add.")?;
            let mut seen = HashSet::new();
            let merged = old
                .tags
                .split(',')
                .chain(tags.split(','))
                .map(str::trim)
                .filter(|s| !s.is_empty() && seen.insert(s.to_lowercase()))
                .collect::<Vec<_>>()
                .join(", ");
            data["tags"] = merged.into();
        }
        old.patch(&data)
    }
}

/// Only probe file metadata on the media thread, on demand. Unavailable
/// network drives must not block ordinary library browsing and edits.
pub fn check_files(lib: &Library) -> Result<HashMap<i64, &'static str>> {
    let files = lib
        .db
        .prepare("SELECT id,path,coalesce(json_extract(document,'$.bytes'),0) FROM tracks")?
        .query_map([], |r| {
            Ok((
                r.get::<_, i64>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, u64>(2)?,
            ))
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    let mut issues = HashMap::new();
    for (id, path, bytes) in files {
        let issue = match fs::metadata(path) {
            Err(e) if e.kind() == ErrorKind::NotFound => "missing",
            Err(_) => "unavailable",
            Ok(file) if !file.is_file() => "unavailable",
            Ok(file) if bytes > 0 && file.len() != bytes => "changed",
            _ => continue,
        };
        issues.insert(id, issue);
    }
    Ok(issues)
}

/// Match the original filenames in one chosen folder. Verify all candidates
/// before taking the write lock. A mismatch leaves the whole batch unchanged.
pub fn relink(lib: &Library, ids: &[i64], folder: &Path) -> Result<()> {
    ensure!(!ids.is_empty(), "Choose missing tracks to relink.");
    let folder = folder
        .canonicalize()
        .context("Choose an available folder.")?;
    ensure!(folder.is_dir(), "Choose an available folder.");
    let mut used = HashSet::new();
    let mut planned = Vec::with_capacity(ids.len());
    for &id in ids {
        let t = lib.track(id)?;
        ensure!(
            !t.path.try_exists()?,
            "“{}” is still available at its original path.",
            t.meta.title
        );
        let name = t.path.file_name().context("Missing filename.")?;
        let path = folder.join(name);
        ensure!(
            path.is_file(),
            "Missing {} in the selected folder.",
            name.to_string_lossy()
        );
        let candidate = audio::inspect(&path)?;
        ensure!(
            candidate.path.parent() == Some(folder.as_path())
                && used.insert(candidate.path.clone())
                && lib.by_path(&candidate.path)?.is_none(),
            "Choose a separate, unlinked recording for “{}”.",
            t.meta.title
        );
        ensure!(
            candidate.bytes == t.bytes
                && candidate.format == t.format
                && (candidate.duration - t.duration).abs() < 0.001
                && candidate.sample_rate == t.sample_rate
                && candidate.channels == t.channels
                && (t.wave.is_empty() || audio::waveform(&candidate)? == t.wave),
            "The file for “{}” does not match the original recording.",
            t.meta.title
        );
        planned.push((id, t.path, candidate.path));
    }
    let tx = Transaction::new_unchecked(&lib.db, Immediate)?;
    for (id, old, path) in planned {
        ensure!(
            !old.try_exists()? && path.is_file(),
            "The files changed. Check the folder again."
        );
        let n = tx.execute(
            "UPDATE tracks SET path=?1,document=json_set(document,'$.path',?1)
            WHERE id=?2 AND path=?3",
            params![
                path.to_str().context("Choose a UTF-8 folder name.")?,
                id,
                old.to_string_lossy()
            ],
        )?;
        ensure!(n == 1, "A recording changed. Check the files again.");
    }
    tx.commit()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::Track;
    use serde_json::json;
    use std::process::Command;

    #[test]
    fn visual_order_numbering_and_additive_tags_undo_together() -> Result<()> {
        let temp = tempfile::tempdir()?;
        let mut lib = Library::open(temp.path())?;
        for (name, tags) in [("Sun {number}", "Old, Fresh"), ("Moon", "late, BLUE")] {
            lib.add_track(&Track {
                path: temp.path().join(name),
                meta: Metadata {
                    title: name.into(),
                    genre: "Ambient".into(),
                    tags: tags.into(),
                    rating: 3,
                    ..Default::default()
                },
                ..Default::default()
            })?;
        }
        let transform = Transform {
            first: 9,
            pattern: Some("{number} – {title}".into()),
            append_tags: true,
            ..Default::default()
        };
        let changes = lib.edit_tracks(
            &[2, 1, 2],
            &json!({"artist":"A","tags":"blue, fresh, Blue"}),
            &transform,
        )?;
        assert_eq!(changes.len(), 2);
        let moon = lib.track(2)?.meta;
        assert_eq!(moon.title, "09 – Moon");
        assert_eq!(moon.tags, "late, BLUE, fresh");
        assert_eq!(moon.artist, "A");
        assert_eq!(moon.genre, "Ambient");
        assert_eq!(moon.rating, 3);
        let sun = lib.track(1)?;
        assert_eq!(sun.meta.title, "10 – Sun {number}");
        assert_eq!(sun.meta.tags, "Old, Fresh, blue");
        assert_eq!(sun.path, temp.path().join("Sun {number}"));
        lib.apply(&changes, true)?;
        assert_eq!(lib.track(1)?.meta.tags, "Old, Fresh");
        assert_eq!(lib.track(2)?.meta.title, "Moon");
        lib.apply(&changes, false)?;
        assert_eq!(lib.track(2)?.meta, moon);
        // Only the second title would exceed 240 characters.
        let long = Transform {
            first: 1,
            pattern: Some("a".repeat(229) + "{title}"),
            append_tags: false,
            ..Default::default()
        };
        assert!(
            lib.edit_tracks(&[2, 1], &json!({"genre":"New"}), &long)
                .is_err()
        );
        assert_eq!(lib.track(2)?.meta, moon);
        assert_eq!(lib.track(1)?.meta, sun.meta);
        lib.edit(2, &json!({"trashed":true}))?;
        assert!(lib.forget(&[2, 1]).is_err());
        assert!(lib.track(2)?.meta.trashed);
        Ok(())
    }

    #[test]
    fn relinking_missing_recordings_is_all_or_nothing_and_preserves_edits() -> Result<()> {
        let temp = tempfile::tempdir()?;
        let mut lib = Library::open(temp.path())?;
        let old = temp.path().join("old");
        let new = temp.path().join("new");
        fs::create_dir(&old)?;
        fs::create_dir(&new)?;
        for (file, frequency) in [("first.wav", 350), ("second.wav", 580)] {
            let path = old.join(file);
            ensure!(
                Command::new("ffmpeg")
                    .args(["-nostdin", "-v", "error", "-f", "lavfi", "-i"])
                    .arg(format!("sine=frequency={frequency}:duration=2"))
                    .arg(&path)
                    .status()?
                    .success()
            );
            let mut t = audio::inspect(&path)?;
            t.wave = audio::waveform(&t)?;
            lib.add_track(&t)?;
        }
        lib.edit(1, &json!({"title":"Keep me","rating":5}))?;
        let list = lib.playlist(None, "List", &[2, 1])?;
        let before = lib.track(1)?;
        let audio = fs::read(&before.path)?;
        assert!(check_files(&lib)?.is_empty());
        assert!(relink(&lib, &[1], &new).is_err());
        fs::rename(&before.path, new.join("first.wav"))?;
        fs::rename(old.join("second.wav"), new.join("second.wav"))?;
        assert_eq!(check_files(&lib)?.get(&1), Some(&"missing"));
        let second = fs::read(new.join("second.wav"))?;
        // Same filename, format, duration, channels and size but different dynamics.
        let mut wrong = second.clone();
        wrong[1000..10000].fill(0);
        fs::write(new.join("second.wav"), wrong)?;
        assert!(relink(&lib, &[1, 2], &new).is_err());
        assert_eq!(lib.track(1)?.path, before.path);
        fs::write(new.join("second.wav"), &second)?;
        relink(&lib, &[1, 2], &new)?;
        let after = lib.track(1)?;
        assert_eq!(after.path, new.join("first.wav"));
        assert_eq!(after.meta, before.meta);
        assert_eq!(lib.by_path(&after.path)?, Some(1));
        assert_eq!(lib.by_path(&before.path)?, None);
        assert_eq!(lib.playlists()?[0].id, list);
        assert_eq!(lib.playlists()?[0].members, [2, 1]);
        assert_eq!(fs::read(&after.path)?, audio);
        assert!(check_files(&lib)?.is_empty());
        fs::write(new.join("second.wav"), "changed")?;
        assert_eq!(check_files(&lib)?.get(&2), Some(&"changed"));
        lib.edit_many(&[1, 2], &json!({"trashed":true}))?;
        lib.forget(&[1, 2])?;
        assert!(lib.tracks()?.is_empty());
        assert!(lib.playlists()?[0].members.is_empty());
        assert_eq!(fs::read(&after.path)?, audio);
        assert!(new.join("second.wav").is_file());
        Ok(())
    }
}
