//! Local, single-file library snapshots. VACUUM INTO observes one SQLite
//! snapshot, including committed WAL data. Audio stays at its original path.
use crate::{artwork, domain::now, library::Library};
use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, OpenFlags, params};
use std::{
    fs,
    os::unix::fs::DirBuilderExt,
    path::{Path, PathBuf},
};
use tempfile::NamedTempFile;

const DAY: i64 = 86_400_000;
const KEEP: usize = 7;

fn directory(lib: &Library) -> Result<PathBuf> {
    let dir = lib.dir.join("backups");
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&dir)?;
    Ok(dir)
}
fn verify(db: &Connection) -> Result<()> {
    let check: String = db.query_row("PRAGMA quick_check", [], |r| r.get(0))?;
    ensure!(
        check == "ok",
        "The snapshot did not pass the library integrity check."
    );
    let version: i64 = db
        .query_row("SELECT version FROM gen_tracks_snapshot", [], |r| r.get(0))
        .context("Choose a Gen Tracks library backup.")?;
    ensure!(version == 1, "This snapshot is from another version.");
    Ok(())
}
fn write(lib: &Library, dest: &Path, automatic: bool, stamp: i64) -> Result<PathBuf> {
    let file = NamedTempFile::new_in(dest.parent().context("Choose a backup folder.")?)?;
    lib.db.execute(
        "VACUUM INTO ?",
        [file.path().to_str().context("Choose a UTF-8 path.")?],
    )?;
    {
        let mut copy = Connection::open(file.path())?;
        let tx = copy.transaction()?;
        tx.execute_batch(
            "CREATE TABLE gen_tracks_snapshot(version INTEGER,automatic INTEGER,created INTEGER);
             CREATE TABLE gen_tracks_covers(id TEXT PRIMARY KEY,image BLOB NOT NULL);",
        )?;
        tx.execute(
            "INSERT INTO gen_tracks_snapshot VALUES(1,?,?)",
            params![automatic, stamp],
        )?;
        {
            let mut art = tx.prepare(
                "SELECT DISTINCT json_extract(document,'$.meta.artwork') AS cover
                FROM tracks WHERE coalesce(cover,'')<>''",
            )?;
            for key in art.query_map([], |row| row.get::<_, String>(0))? {
                let id = key?;
                let path = artwork::file(&lib.dir, &id)?;
                let data = fs::read(&path)
                    .with_context(|| format!("Cannot back up cover {}", path.display()))?;
                tx.execute(
                    "INSERT INTO gen_tracks_covers VALUES(?,?)",
                    params![id, data],
                )?;
            }
        }
        tx.commit()?;
        verify(&copy)?;
    }
    file.as_file().sync_all()?;
    file.persist_noclobber(dest)
        .context("Backup file already exists or cannot be written.")?;
    Ok(dest.to_owned())
}
pub fn manual(lib: &Library) -> Result<PathBuf> {
    let stamp = now();
    let path = directory(lib)?.join(format!("manual-{stamp}.sqlite3"));
    write(lib, &path, false, stamp)
}
pub fn automatic(lib: &Library, stamp: i64) -> Result<()> {
    if !lib.config()?.automatic_backups {
        return Ok(());
    }
    let populated:bool=lib.db.query_row("SELECT EXISTS(SELECT 1 FROM tracks)
        OR EXISTS(SELECT 1 FROM presets) OR EXISTS(SELECT 1 FROM playlists) OR EXISTS(SELECT 1 FROM jobs)",[],|r|r.get(0))?;
    if !populated {
        return Ok(());
    }
    let dir = directory(lib)?;
    let day = stamp / DAY;
    let dest = dir.join(format!("daily-{day}.sqlite3"));
    if dest.try_exists()? {
        return Ok(());
    }
    if let Err(e) = write(lib, &dest, true, stamp) {
        // A second app opening at the same time may win publication.
        if !dest.try_exists()? {
            return Err(e);
        }
    }
    let mut snapshots = vec![];
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        if !entry.file_type()?.is_file() {
            continue;
        }
        let name = entry.file_name();
        let Some(n) = name
            .to_str()
            .and_then(|s| s.strip_prefix("daily-"))
            .and_then(|s| s.strip_suffix(".sqlite3"))
            .and_then(|s| s.parse::<i64>().ok())
            .filter(|n| *n >= 0 && *n <= day)
        else {
            continue;
        };
        if name.to_string_lossy() != format!("daily-{n}.sqlite3") {
            continue;
        }
        let is_auto = Connection::open_with_flags(entry.path(), OpenFlags::SQLITE_OPEN_READ_ONLY)
            .and_then(|db| {
                db.query_row(
                    "SELECT automatic=1 AND version=1 AND created/?1=?2 FROM gen_tracks_snapshot",
                    params![DAY, n],
                    |r| r.get::<_, bool>(0),
                )
            })
            .unwrap_or(false);
        if is_auto {
            snapshots.push((n, entry.path()));
        }
    }
    snapshots.sort_unstable_by(|a, b| b.0.cmp(&a.0));
    for (_, old) in snapshots.into_iter().skip(KEEP) {
        fs::remove_file(old)?;
    }
    Ok(())
}
/// Restore only to a new private directory. Pause the recovered queue so
/// reviewing the snapshot cannot start unwanted renders.
pub fn restore(source: &Path, dest: &Path) -> Result<PathBuf> {
    ensure!(
        !dest.try_exists()?,
        "Choose a new recovery folder. Your existing library is unchanged."
    );
    let source = source.canonicalize()?;
    let snapshot = Connection::open_with_flags(&source, OpenFlags::SQLITE_OPEN_READ_ONLY)?;
    snapshot.pragma_update(None, "trusted_schema", false)?;
    verify(&snapshot)?;
    let parent = dest
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    let staging = tempfile::tempdir_in(parent)?;
    let file = staging.path().join("library.sqlite3");
    snapshot.execute(
        "VACUUM INTO ?",
        [file.to_str().context("Choose a UTF-8 path.")?],
    )?;
    {
        let db = Connection::open(&file)?;
        db.pragma_update(None, "trusted_schema", false)?;
        verify(&db)?;
        fs::create_dir(staging.path().join("artwork"))?;
        {
            let mut art = db.prepare("SELECT id,image FROM gen_tracks_covers")?;
            let mut rows = art.query([])?;
            while let Some(row) = rows.next()? {
                let id: String = row.get(0)?;
                let data: Vec<u8> = row.get(1)?;
                fs::write(artwork::file(staging.path(), &id)?, data)?;
            }
        }
        db.execute_batch("DROP TABLE gen_tracks_covers; DROP TABLE gen_tracks_snapshot; VACUUM;")?;
    }
    {
        let restored = Library::open(staging.path())?;
        restored.summary()?;
        restored.recover_jobs()?;
        restored.set("paused", &true)?;
        restored.snapshot()?;
    }
    // Reserve the name with mkdir so even a concurrently created folder
    // cannot be replaced. Move only files created in the staging directory.
    fs::DirBuilder::new().mode(0o700).create(dest)?;
    fs::rename(staging.path().join("artwork"), dest.join("artwork"))?;
    fs::rename(&file, dest.join("library.sqlite3"))?;
    Ok(dest.canonicalize()?)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::Track;
    #[test]
    fn retention_keeps_manual_copies_and_unrelated_files() -> Result<()> {
        let d = tempfile::tempdir()?;
        let lib = Library::open(d.path())?;
        automatic(&lib, DAY)?;
        assert!(!lib.dir.join("backups").exists());
        lib.add_track(&Track {
            path: "example.wav".into(),
            ..Default::default()
        })?;
        let manual = manual(&lib)?;
        let dir = directory(&lib)?;
        let other = dir.join("daily-0.sqlite3");
        fs::write(&other, b"unrelated")?;
        for i in 1..=10 {
            automatic(&lib, i * DAY)?;
            automatic(&lib, i * DAY + 7)?;
        }
        assert_eq!(fs::read_dir(&dir)?.count(), KEEP + 2);
        assert!(manual.is_file());
        assert_eq!(fs::read(&other)?, b"unrelated");
        assert!(!dir.join("daily-3.sqlite3").exists());
        assert!(dir.join("daily-4.sqlite3").is_file());
        let mut cfg = lib.config()?;
        cfg.automatic_backups = false;
        lib.set("config", &cfg)?;
        automatic(&lib, 11 * DAY)?;
        assert!(!dir.join("daily-11.sqlite3").exists());
        Ok(())
    }
}
