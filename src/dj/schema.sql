-- A playlist can have multiple masters. Manual mixes freeze the original
-- track IDs in playback order. Generated sets use their ordered job IDs.
CREATE TABLE dj_sets (
    batch INTEGER PRIMARY KEY,
    playlist INTEGER REFERENCES playlists ON DELETE SET NULL,
    brief TEXT NOT NULL CHECK(json_valid(brief)),
    planned INTEGER NOT NULL,
    mix_job INTEGER UNIQUE REFERENCES jobs ON DELETE SET NULL,
    mix INTEGER REFERENCES tracks ON DELETE SET NULL,
    sources TEXT CHECK(sources IS NULL OR json_valid(sources))
);
CREATE INDEX dj_by_playlist ON dj_sets(playlist,mix DESC);
