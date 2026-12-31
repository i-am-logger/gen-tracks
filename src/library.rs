use crate::{
    config::Config,
    domain::{Metadata, Playlist, Preset, Recipe, Track, now},
};
use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, OptionalExtension, TransactionBehavior::Immediate, params};
use serde::{Serialize, de::DeserializeOwned};
use serde_json::{Value, json};
use std::{
    path::{Path, PathBuf},
    time::Duration,
};

pub struct Library {
    pub dir: PathBuf,
    pub db: Connection,
}

impl Library {
    pub fn open(dir: &Path) -> Result<Self> {
        let mut db = Connection::open(dir.join("library.sqlite3"))?;
        db.busy_timeout(Duration::from_secs(8))?;
        db.execute_batch(include_str!("schema.sql"))?;
        if db.pragma_query_value(None, "user_version", |row| row.get::<_, i64>(0))? < 2 {
            let tx = db.transaction_with_behavior(Immediate)?;
            // The GUI and CLI can start together. Check again under the write lock.
            let version: i64 = tx.pragma_query_value(None, "user_version", |row| row.get(0))?;
            if version < 1 {
                tx.execute_batch(
                    "INSERT OR IGNORE INTO takes(track,batch,number,total)
                    SELECT track,batch,number,total FROM jobs WHERE track IS NOT NULL;",
                )?;
            }
            if version < 2 {
                let legacy: bool = tx.query_row(
                    "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type='table' AND name='dj_sets')",
                    [], |r|r.get(0))?;
                if legacy {
                    tx.execute_batch("ALTER TABLE dj_sets RENAME TO dj_sets_v1;")?;
                }
                tx.execute_batch(include_str!("dj/schema.sql"))?;
                if legacy {
                    tx.execute_batch(
                        "INSERT INTO dj_sets(batch,playlist,brief,planned,mix_job,mix)
                        SELECT batch,playlist,brief,planned,mix_job,mix FROM dj_sets_v1;
                        DROP TABLE dj_sets_v1;",
                    )?;
                }
                tx.pragma_update(None, "user_version", 2)?;
            }
            tx.commit()?;
        }
        Ok(Self {
            dir: dir.to_owned(),
            db,
        })
    }
    pub fn get<T: DeserializeOwned>(&self, key: &str) -> Result<Option<T>> {
        let json: Option<String> = self
            .db
            .query_row("SELECT value FROM settings WHERE key=?1", [key], |r| {
                r.get(0)
            })
            .optional()?;
        Ok(json.map(|s| serde_json::from_str(&s)).transpose()?)
    }
    pub fn set<T: Serialize>(&self, key: &str, value: &T) -> Result<()> {
        self.db.execute("INSERT INTO settings(key,value) VALUES(?1,?2) ON CONFLICT(key) DO UPDATE SET value=excluded.value", params![key,serde_json::to_string(value)?])?;
        Ok(())
    }
    pub fn config(&self) -> Result<Config> {
        let mut cfg = self.get("config")?.unwrap_or(Config::defaults()?);
        let mut disabled = self.db.prepare("SELECT substr(key,16) FROM settings WHERE key GLOB 'local.disabled.*' AND value='true'")?;
        cfg.disabled = disabled
            .query_map([], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        Ok(cfg)
    }
    pub fn by_path(&self, path: &Path) -> Result<Option<i64>> {
        Ok(self
            .db
            .query_row(
                "SELECT id FROM tracks WHERE path=?1",
                [path.to_string_lossy()],
                |r| r.get(0),
            )
            .optional()?)
    }
    pub fn add_track(&self, track: &Track) -> Result<Option<i64>> {
        store_new(&self.db, track)
    }
    pub fn track(&self, id: i64) -> Result<Track> {
        get_track(&self.db, id)
    }
    pub fn tracks(&self) -> Result<Vec<Track>> {
        let mut query = self
            .db
            .prepare(&format!("{TRACKS} ORDER BY t.added DESC,t.id DESC"))?;
        let mut rows = query.query([])?;
        let mut tracks = Vec::new();
        while let Some(row) = rows.next()? {
            tracks.push(parse_track(row)?);
        }
        Ok(tracks)
    }
    pub fn summary(&self) -> Result<Value> {
        let tracks = self.tracks()?;
        let playlists = self.lists_for(&tracks)?;
        Ok(json!({"tracks":tracks, "playlists":playlists, "presets":self.presets()?}))
    }
    pub fn edit(&mut self, id: i64, fields: &Value) -> Result<Change> {
        self.edit_many(&[id], fields)?
            .pop()
            .context("Missing track.")
    }

    // One user action, one transaction and one entry in the undo stack.
    pub fn edit_many(&mut self, ids: &[i64], fields: &Value) -> Result<Vec<Change>> {
        self.edit_tracks(ids, fields, &crate::media::Transform::default())
    }

    pub fn edit_tracks(
        &mut self,
        ids: &[i64],
        fields: &Value,
        transform: &crate::media::Transform,
    ) -> Result<Vec<Change>> {
        ensure!(!ids.is_empty(), "Select at least one track.");
        let tx = self.db.transaction_with_behavior(Immediate)?;
        transform.validate_titles(ids)?;
        let mut edits = Vec::with_capacity(ids.len());
        let mut seen = std::collections::HashSet::new();
        for &id in ids.iter().filter(|i| seen.insert(**i)) {
            let mut track = get_track(&tx, id)?;
            let before = track.meta.clone();
            track.meta = transform.patch(&before, fields, edits.len())?;
            crate::lyrics::validate(&track.meta.cues, track.duration)?;
            if !track.meta.artwork.is_empty() && track.meta.artwork != before.artwork {
                ensure!(
                    crate::artwork::file(&self.dir, &track.meta.artwork)?.is_file(),
                    "Select an available cover image."
                );
            }
            if track.meta != before {
                if before.artwork != track.meta.artwork
                    || before.cover != track.meta.cover
                    || track.meta.trashed
                {
                    tx.execute("DELETE FROM cover_queue WHERE track=?1", [id])?;
                }
                store_edit(&tx, &track)?;
            }
            edits.push(Change {
                id,
                before,
                after: track.meta,
            });
        }
        tx.commit()?;
        Ok(edits)
    }
    pub fn apply(&mut self, changes: &[Change], reverse: bool) -> Result<()> {
        let tx = self.db.transaction_with_behavior(Immediate)?;
        for change in changes {
            let mut track = get_track(&tx, change.id)?;
            let (from, to) = if reverse {
                (&change.after, &change.before)
            } else {
                (&change.before, &change.after)
            };
            // Automatic covers can arrive between an edit and its undo.
            // Leave a later image alone if this change never touched it.
            let mut expected = from.clone();
            let mut restored = to.clone();
            if from.artwork == to.artwork && from.cover == to.cover {
                expected.artwork.clone_from(&track.meta.artwork);
                restored.artwork.clone_from(&track.meta.artwork);
            }
            ensure!(
                track.meta == expected,
                "A track was edited elsewhere. Reload the library."
            );
            track.meta = restored;
            store_edit(&tx, &track)?;
        }
        tx.commit()?;
        Ok(())
    }
    pub fn record_play(&mut self, id: i64) -> Result<(i64, u32)> {
        let tx = self.db.transaction_with_behavior(Immediate)?;
        let mut t = get_track(&tx, id)?;
        t.played = now();
        t.plays = t.plays.saturating_add(1);
        store_edit(&tx, &t)?;
        tx.commit()?;
        Ok((t.played, t.plays))
    }
    pub fn forget(&mut self, ids: &[i64]) -> Result<()> {
        ensure!(!ids.is_empty(), "Select at least one track.");
        let tx = self.db.transaction_with_behavior(Immediate)?;
        for id in ids {
            let count = tx.execute(
                "DELETE FROM tracks WHERE id=? AND json_extract(document,'$.meta.trashed')=1",
                [id],
            )?;
            ensure!(count == 1, "Only tracks in Trash can be removed.");
        }
        tx.commit()?;
        Ok(())
    }

    pub fn playlists(&self) -> Result<Vec<Playlist>> {
        self.lists_for(&self.tracks()?)
    }
    fn lists_for(&self, tracks: &[Track]) -> Result<Vec<Playlist>> {
        let mut stmt = self.db.prepare(
            "SELECT p.id,p.name,s.rule,
             (SELECT d.mix FROM dj_sets d JOIN tracks t ON d.mix=t.id
              WHERE d.playlist=p.id AND coalesce(json_extract(t.document,'$.meta.trashed'),0)=0
              ORDER BY d.mix DESC LIMIT 1)
            FROM playlists p
            LEFT JOIN smart_rules s ON s.playlist=p.id ORDER BY p.name COLLATE NOCASE",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok((
                r.get::<_, i64>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, Option<String>>(2)?,
                r.get::<_, Option<i64>>(3)?,
            ))
        })?;
        let mut members = self
            .db
            .prepare("SELECT track FROM members WHERE playlist=?1 ORDER BY position, track")?;
        let mut lists = vec![];
        let mut cues = crate::voice_cues::read_all(&self.db)?;
        // Build searchable text at most once per matching track, even with
        // several smart lists. Metadata-only rules skip text indexing.
        let search = vec![std::cell::OnceCell::new(); tracks.len()];
        for pair in rows {
            let (id, name, raw, mix) = pair?;
            let rule: Option<crate::rules::Rule> =
                raw.map(|s| serde_json::from_str(&s)).transpose()?;
            let tracks = match &rule {
                Some(r) => r.members(tracks, &search),
                None => members
                    .query_map([id], |r| r.get(0))?
                    .collect::<rusqlite::Result<_>>()?,
            };
            lists.push(Playlist {
                id,
                name,
                rule,
                mix,
                members: tracks,
                cues: cues.remove(&id).unwrap_or_default(),
            });
        }
        Ok(lists)
    }

    pub fn playlist(&mut self, id: Option<i64>, name: &str, tracks: &[i64]) -> Result<i64> {
        let name = checked_name(name)?;
        let hint = "Choose a unique playlist name.";
        let tx = self.db.transaction_with_behavior(Immediate)?;
        let list = if let Some(id) = id {
            ensure!(
                tx.execute(
                    "UPDATE playlists SET name=?1 WHERE id=?2",
                    params![name, id]
                )
                .context(hint)?
                    == 1,
                "Playlist no longer exists."
            );
            id
        } else {
            tx.execute("INSERT INTO playlists(name) VALUES(?1)", [name])
                .context(hint)?;
            tx.last_insert_rowid()
        };
        update_members(&tx, list, tracks, true)?;
        tx.commit()?;
        Ok(list)
    }
    pub fn remove_playlist(&self, id: i64) -> Result<()> {
        ensure!(
            self.db.execute("DELETE FROM playlists WHERE id=?1", [id])? == 1,
            "Playlist no longer exists."
        );
        Ok(())
    }
    pub fn membership(&mut self, list: i64, tracks: &[i64], present: bool) -> Result<()> {
        let tx = self.db.transaction_with_behavior(Immediate)?;
        update_members(&tx, list, tracks, present)?;
        tx.commit()?;
        Ok(())
    }

    // Shift only the interval affected by a drag. A keyboard move skips
    // temporarily hidden tracks and keeps positions unique on restore.
    pub fn move_track(&mut self, list: i64, track: i64, destination: Destination) -> Result<()> {
        let tx = self.db.transaction_with_behavior(Immediate)?;
        crate::rules::manual(&tx, list)?;
        let pos = |id: i64| -> Result<i64> {
            tx.query_row(
                "SELECT position FROM members WHERE playlist=? AND track=?",
                params![list, id],
                |r| r.get(0),
            )
            .context("Track no longer belongs to this playlist.")
        };
        let from = pos(track)?;
        let to = match destination {
            Destination::Track(id) => pos(id)?,
            Destination::Adjacent(up) => {
                let relative = if up {
                    "m.position < ?2 ORDER BY m.position DESC"
                } else {
                    "m.position > ?2 ORDER BY m.position"
                };
                let query = format!(
                    "SELECT m.position FROM members m JOIN tracks t ON t.id=m.track
                    LEFT JOIN reviews r ON r.track=t.id
                    WHERE m.playlist=?1 AND coalesce(r.decision,'')<>'archive'
                    AND NOT json_extract(t.document,'$.meta.trashed') AND {relative} LIMIT 1"
                );
                tx.query_row(&query, params![list, from], |r| r.get(0))
                    .optional()?
                    .unwrap_or(from)
            }
        };
        if to != from {
            tx.execute(
                "UPDATE members SET position=CASE WHEN track=?1 THEN ?2 ELSE position+?3 END
                WHERE playlist=?4 AND position BETWEEN ?5 AND ?6",
                params![
                    track,
                    to,
                    (from - to).signum(),
                    list,
                    from.min(to),
                    from.max(to)
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }
    pub fn save_preset(&self, name: &str, recipe: &Recipe) -> Result<i64> {
        let name = checked_name(name)?;
        recipe.validate()?;
        self.db
            .execute(
                "INSERT INTO presets(name,recipe) VALUES(?1,?2)",
                params![name, serde_json::to_string(recipe)?],
            )
            .context("Choose a unique prompt name.")?;
        Ok(self.db.last_insert_rowid())
    }
    pub fn remove_preset(&self, id: i64) -> Result<()> {
        ensure!(
            self.db.execute("DELETE FROM presets WHERE id=?1", [id])? == 1,
            "Prompt no longer exists."
        );
        Ok(())
    }
    pub fn presets(&self) -> Result<Vec<Preset>> {
        let mut stmt = self
            .db
            .prepare("SELECT id,name,recipe FROM presets ORDER BY id DESC")?;
        let mut rows = stmt.query([])?;
        let mut result = vec![];
        while let Some(r) = rows.next()? {
            result.push(Preset {
                id: r.get(0)?,
                name: r.get(1)?,
                recipe: serde_json::from_str(&r.get::<_, String>(2)?)?,
            });
        }
        Ok(result)
    }
}

pub enum Destination {
    Track(i64),
    Adjacent(bool),
}

pub(crate) fn update_members(
    db: &Connection,
    list: i64,
    tracks: &[i64],
    present: bool,
) -> Result<()> {
    if tracks.is_empty() {
        return Ok(());
    }
    crate::rules::manual(db, list)?;
    if present {
        let mut pos: i64 = db.query_row(
            "SELECT coalesce(max(position),0) FROM members WHERE playlist=?1",
            [list],
            |r| r.get(0),
        )?;
        let mut insert =
            db.prepare("INSERT OR IGNORE INTO members(playlist,track,position) VALUES(?,?,?)")?;
        for id in tracks {
            if insert
                .execute(params![list, id, pos + 1])
                .context("Playlist or track no longer available.")?
                == 1
            {
                pos += 1
            }
        }
    } else {
        let mut remove = db.prepare("DELETE FROM members WHERE playlist=? AND track=?")?;
        for id in tracks {
            remove.execute(params![list, id])?;
        }
    }
    Ok(())
}

pub(crate) fn checked_name(name: &str) -> Result<&str> {
    let name = name.trim();
    ensure!(
        !name.is_empty() && name.chars().count() <= 90,
        "Use a name from 1 to 90 characters."
    );
    Ok(name)
}
const TRACKS: &str = "SELECT t.id,t.document,coalesce(r.rating,0),coalesce(r.decision,''),
    coalesce(k.batch,0),coalesce(k.number,0),coalesce(k.total,0),l.cues,coalesce(m.kind,'')
    FROM tracks t LEFT JOIN reviews r ON r.track=t.id LEFT JOIN takes k ON k.track=t.id LEFT JOIN timed_lyrics l ON l.track=t.id
    LEFT JOIN media_kinds m ON m.track=t.id";

fn parse_track(row: &rusqlite::Row<'_>) -> Result<Track> {
    let mut t: Track = serde_json::from_str(&row.get::<_, String>(1)?)?;
    t.id = row.get(0)?;
    t.meta.rating = row.get(2)?;
    t.meta.review = row.get(3)?;
    t.meta.kind = row.get(8)?;
    t.batch = row.get(4)?;
    t.take = row.get(5)?;
    t.total = row.get(6)?;
    if let Some(raw) = row.get::<_, Option<String>>(7)? {
        t.meta.cues = serde_json::from_str(&raw)?;
    }
    Ok(t)
}

fn get_track(db: &Connection, id: i64) -> Result<Track> {
    let mut stmt = db.prepare_cached(&format!("{TRACKS} WHERE t.id=?1"))?;
    let mut rows = stmt.query([id])?;
    let row = rows
        .next()?
        .with_context(|| format!("Track {id} is unavailable."))?;
    parse_track(row)
}

fn track_document(t: &Track) -> Result<String> {
    let mut doc = serde_json::to_value(t)?;
    for key in ["batch", "total", "take"] {
        doc.as_object_mut()
            .context("Expected track details.")?
            .remove(key);
    }
    let meta = doc["meta"].as_object_mut().context("Missing metadata.")?;
    meta.remove("rating");
    meta.remove("review");
    meta.remove("cues");
    meta.remove("kind");
    Ok(serde_json::to_string(&doc)?)
}

fn store_extra(db: &Connection, id: i64, m: &Metadata) -> Result<()> {
    if m.kind.is_empty() {
        db.execute("DELETE FROM media_kinds WHERE track=?", [id])?;
    } else {
        db.execute("INSERT INTO media_kinds(track,kind) VALUES(?,?) ON CONFLICT(track) DO UPDATE SET kind=excluded.kind", params![id,m.kind])?;
    }
    if m.cues.is_empty() {
        db.execute("DELETE FROM timed_lyrics WHERE track=?", [id])?;
    } else {
        db.execute("INSERT INTO timed_lyrics(track,cues) VALUES(?,?) ON CONFLICT(track) DO UPDATE SET cues=excluded.cues",
            params![id,serde_json::to_string(&m.cues)?])?;
    }
    if m.rating == 0 && m.review.is_empty() {
        db.execute("DELETE FROM reviews WHERE track=?", [id])?;
    } else {
        db.execute(
            "INSERT INTO reviews(track,rating,decision) VALUES(?,?,?)
            ON CONFLICT(track) DO UPDATE SET rating=excluded.rating,decision=excluded.decision",
            params![id, m.rating, m.review],
        )?;
    }
    Ok(())
}
pub fn store_new(db: &Connection, t: &Track) -> Result<Option<i64>> {
    let n = db.execute(
        "INSERT INTO tracks(path,added,document) VALUES(?1,?2,?3) ON CONFLICT(path) DO NOTHING",
        params![
            t.path.to_str().context("Use a UTF-8 filename.")?,
            t.added,
            track_document(t)?
        ],
    )?;
    if n == 0 {
        return Ok(None);
    }
    let id = db.last_insert_rowid();
    if !t.meta.kind.is_empty()
        || t.meta.rating > 0
        || !t.meta.review.is_empty()
        || !t.meta.cues.is_empty()
    {
        store_extra(db, id, &t.meta)?;
    }
    Ok(Some(id))
}
fn store_edit(db: &Connection, t: &Track) -> Result<()> {
    db.execute(
        "UPDATE tracks SET document=?1 WHERE id=?2",
        params![track_document(t)?, t.id],
    )?;
    store_extra(db, t.id, &t.meta)
}

#[derive(Clone, Debug)]
pub struct Change {
    pub id: i64,
    pub before: Metadata,
    pub after: Metadata,
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn edits_and_playlists_survive_relaunch() -> Result<()> {
        let temp = tempfile::tempdir()?;
        let mut lib = Library::open(temp.path())?;
        let track = Track {
            path: "song.flac".into(),
            meta: Metadata {
                title: "First".into(),
                ..Default::default()
            },
            ..Default::default()
        };
        let a = lib.add_track(&track)?.unwrap();
        assert_eq!(lib.add_track(&track)?, None);
        let b = lib
            .add_track(&Track {
                path: "second.wav".into(),
                ..track
            })?
            .unwrap();
        let l = lib.playlist(None, "Mix", &[])?;
        assert!(lib.playlist(None, "mix", &[]).is_err());
        for id in [a, b, b] {
            lib.membership(l, &[id], true)?;
        }
        lib.move_track(l, b, Destination::Adjacent(true))?;
        let edit = lib.edit(
            a,
            &json!({"title":"Sunrise","genre":"Afrobeat","favorite":true}),
        )?;
        lib.record_play(a)?;
        lib.apply(std::slice::from_ref(&edit), true)?;
        assert_eq!(lib.track(a)?.plays, 1);
        assert_eq!(lib.track(a)?.meta.title, "First");
        lib.apply(std::slice::from_ref(&edit), false)?;
        drop(lib);
        let mut lib = Library::open(temp.path())?;
        assert_eq!(lib.playlists()?[0].members, [b, a]);
        assert!(lib.track(a)?.meta.favorite);
        assert!(lib.forget(&[a]).is_err());
        lib.edit(a, &json!({"trashed":true}))?;
        lib.forget(&[a])?;
        assert_eq!(lib.playlists()?[0].members, [b]);
        assert_eq!(lib.tracks()?.len(), 1);
        Ok(())
    }

    #[test]
    fn group_actions_are_atomic_and_restore_playlist_order() -> Result<()> {
        let temp = tempfile::tempdir()?;
        let mut lib = Library::open(temp.path())?;
        for i in 1..=5 {
            lib.add_track(&Track {
                path: format!("{i}.flac").into(),
                meta: Metadata {
                    title: i.to_string(),
                    ..Default::default()
                },
                ..Default::default()
            })?;
        }
        assert!(lib.playlist(None, "Draft", &[1, 999]).is_err());
        assert!(lib.playlists()?.is_empty());
        let list = lib.playlist(None, "Draft", &[1, 2, 3, 2, 4, 5])?;
        lib.move_track(list, 4, Destination::Track(1))?;
        assert_eq!(lib.playlists()?[0].members, [4, 1, 2, 3, 5]);
        lib.move_track(list, 1, Destination::Track(5))?;
        assert_eq!(lib.playlists()?[0].members, [4, 2, 3, 5, 1]);
        assert!(lib.edit_many(&[1, 999], &json!({"favorite":true})).is_err());
        assert!(!lib.track(1)?.meta.favorite);
        let group = lib.edit_many(&[2, 3, 3], &json!({"trashed":true}))?;
        assert_eq!(group.len(), 2);
        lib.move_track(list, 5, Destination::Adjacent(true))?;
        assert_eq!(lib.playlists()?[0].members, [5, 4, 2, 3, 1]);
        lib.apply(&group, true)?;
        assert!(!lib.track(2)?.meta.trashed && !lib.track(3)?.meta.trashed);
        lib.apply(&group, false)?;
        lib.edit(3, &json!({"title":"changed elsewhere"}))?;
        assert!(lib.apply(&group, true).is_err());
        assert!(lib.track(2)?.meta.trashed);
        lib.membership(list, &[4, 1], false)?;
        assert_eq!(lib.playlists()?[0].members, [5, 2, 3]);
        Ok(())
    }
}
