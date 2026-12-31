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
-- Classification is independent of genre and survives renaming or relinking.
-- Keep the original track JSON readable by pre-podcast builds.
CREATE TABLE IF NOT EXISTS media_kinds (
    track INTEGER PRIMARY KEY REFERENCES tracks ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK(kind IN ('speech','show'))
);
CREATE TABLE IF NOT EXISTS episodes (
    master INTEGER PRIMARY KEY REFERENCES tracks ON DELETE CASCADE,
    playlist INTEGER REFERENCES playlists ON DELETE SET NULL,
    project TEXT NOT NULL CHECK(json_valid(project)),
    timeline TEXT NOT NULL CHECK(json_valid(timeline))
);
-- Optional artwork runs after audio. A completed song is never retried or
-- charged again because its picture was interrupted.
CREATE TABLE IF NOT EXISTS cover_queue (
    track INTEGER PRIMARY KEY REFERENCES tracks ON DELETE CASCADE,
    model TEXT NOT NULL, cover INTEGER NOT NULL,
    stage TEXT NOT NULL DEFAULT 'queued', progress REAL NOT NULL DEFAULT 0
);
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
-- A playlist owns its cue positions. The voice remains one library file
-- even when the presenter uses it over several different tracks.
CREATE TABLE IF NOT EXISTS voice_cues (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    playlist INTEGER NOT NULL, voice INTEGER NOT NULL, anchor INTEGER NOT NULL,
    placement TEXT NOT NULL CHECK(placement IN ('before','intro','outro','after')),
    gain REAL NOT NULL CHECK(gain BETWEEN -36 AND 6),
    duck REAL NOT NULL CHECK(duck BETWEEN 0 AND 30),
    CHECK (anchor != voice),
    FOREIGN KEY(playlist, voice) REFERENCES members(playlist, track) ON DELETE CASCADE,
    FOREIGN KEY(playlist, anchor) REFERENCES members(playlist, track) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS voice_cues_by_list ON voice_cues(playlist, anchor);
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
CREATE INDEX IF NOT EXISTS jobs_by_batch ON jobs(batch,number);
-- Recovery identifiers only. Keep API keys and signed download URLs out of snapshots.
CREATE TABLE IF NOT EXISTS cloud_requests (
    job INTEGER PRIMARY KEY REFERENCES jobs ON DELETE CASCADE,
    nonce TEXT NOT NULL DEFAULT (lower(hex(randomblob(16)))),
    remote TEXT NOT NULL DEFAULT '[]' CHECK(json_valid(remote)),
    reference_stamp TEXT NOT NULL DEFAULT ''
);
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

-- Durable counters intentionally survive clearing queue history. No prompt,
-- filename, API key, account identity or external URL is recorded here.
CREATE TABLE IF NOT EXISTS cloud_usage (
    id INTEGER PRIMARY KEY, job INTEGER NOT NULL, provider TEXT NOT NULL, model TEXT NOT NULL,
    started INTEGER NOT NULL, requested INTEGER NOT NULL, reference INTEGER NOT NULL,
    state TEXT NOT NULL DEFAULT 'running', duration REAL NOT NULL DEFAULT 0,
    received INTEGER NOT NULL DEFAULT 0, rate INTEGER, price REAL, credits REAL, tokens INTEGER,
    prompt_tokens INTEGER, completion_tokens INTEGER
);
CREATE INDEX IF NOT EXISTS usage_by_job ON cloud_usage(job,id);
CREATE INDEX IF NOT EXISTS usage_by_start ON cloud_usage(started);
CREATE TRIGGER IF NOT EXISTS finish_cloud_usage AFTER UPDATE OF state ON jobs
WHEN new.state IN ('failed','canceled','complete') AND old.state IN ('running','canceling') BEGIN
    UPDATE cloud_usage SET state=new.state,
        duration=coalesce((SELECT json_extract(document,'$.duration') FROM tracks WHERE id=new.track),0)
    WHERE id=(SELECT max(id) FROM cloud_usage WHERE job=new.id) AND state='running';
END;
