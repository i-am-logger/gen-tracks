PRAGMA foreign_keys=ON;
PRAGMA journal_mode=WAL;
PRAGMA synchronous=NORMAL;
CREATE TABLE IF NOT EXISTS settings (
    key TEXT PRIMARY KEY, value TEXT NOT NULL CHECK(json_valid(value))
);
CREATE TABLE IF NOT EXISTS tracks (
    id INTEGER PRIMARY KEY AUTOINCREMENT, path TEXT NOT NULL UNIQUE,
    added INTEGER NOT NULL, document TEXT NOT NULL CHECK(json_valid(document))
);
CREATE INDEX IF NOT EXISTS tracks_by_date ON tracks(added DESC);
-- Separate review fields keep existing track documents readable by v0.1.
CREATE TABLE IF NOT EXISTS reviews (
    track INTEGER PRIMARY KEY REFERENCES tracks ON DELETE CASCADE,
    rating INTEGER NOT NULL DEFAULT 0 CHECK(rating BETWEEN 0 AND 5),
    decision TEXT NOT NULL DEFAULT '' CHECK(decision IN ('', 'shortlist', 'winner', 'archive'))
);
CREATE TABLE IF NOT EXISTS playlists (
    id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE COLLATE NOCASE
);
CREATE TABLE IF NOT EXISTS timed_lyrics (
    track INTEGER PRIMARY KEY REFERENCES tracks ON DELETE CASCADE,
    cues TEXT NOT NULL CHECK(json_valid(cues))
);
CREATE TABLE IF NOT EXISTS sound_profiles (
    track INTEGER PRIMARY KEY REFERENCES tracks ON DELETE CASCADE,
    stamp TEXT NOT NULL, profile TEXT NOT NULL CHECK(json_valid(profile))
);
CREATE TABLE IF NOT EXISTS smart_rules (
    playlist INTEGER PRIMARY KEY REFERENCES playlists ON DELETE CASCADE,
    rule TEXT NOT NULL CHECK(json_valid(rule))
);
CREATE TABLE IF NOT EXISTS members (
    playlist INTEGER NOT NULL REFERENCES playlists ON DELETE CASCADE,
    track INTEGER NOT NULL REFERENCES tracks ON DELETE CASCADE,
    position INTEGER NOT NULL, PRIMARY KEY(playlist,track)
);
CREATE TABLE IF NOT EXISTS presets (
    id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE COLLATE NOCASE,
    recipe TEXT NOT NULL CHECK(json_valid(recipe))
);
CREATE TABLE IF NOT EXISTS jobs (
    id INTEGER PRIMARY KEY AUTOINCREMENT, recipe TEXT NOT NULL CHECK(json_valid(recipe)),
    state TEXT NOT NULL DEFAULT 'queued' CHECK(state IN ('queued','running','failed','canceled','complete','canceling')),
    created INTEGER NOT NULL, started INTEGER DEFAULT 0, finished INTEGER DEFAULT 0,
    number INTEGER NOT NULL, total INTEGER NOT NULL, batch INTEGER NOT NULL, position INTEGER NOT NULL,
    playlist INTEGER REFERENCES playlists ON DELETE SET NULL,
    error TEXT DEFAULT '', track INTEGER REFERENCES tracks ON DELETE SET NULL,
    stage TEXT DEFAULT '', progress REAL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS jobs_by_state ON jobs(state,id);
-- Preserve batch membership after clearing the queue history.
CREATE TABLE IF NOT EXISTS takes (
    track INTEGER PRIMARY KEY REFERENCES tracks ON DELETE CASCADE,
    batch INTEGER NOT NULL, number INTEGER NOT NULL, total INTEGER NOT NULL
);
CREATE TRIGGER IF NOT EXISTS save_take AFTER UPDATE OF track ON jobs
WHEN new.track IS NOT NULL BEGIN
    INSERT OR IGNORE INTO takes(track,batch,number,total)
        VALUES(new.track,new.batch,new.number,new.total);
END;
