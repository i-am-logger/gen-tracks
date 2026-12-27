"""Check a v0.1 through v0.8 library in an isolated directory.

python3 tests/upgrade.py /path/to/gen-tracks-v0.1 ./build/gen-tracks
"""
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile


def check(root, previous, candidate):
    home = root / "old-library"
    env = dict(os.environ, GEN_TRACKS_HOME=str(home), GEN_TRACKS_AUDIO=str(root / "music"),
               GEN_TRACKS_MODELS=str(root / "models"))

    def run(binary, *args):
        result = subprocess.check_output([binary, *map(str, args), "--json"], env=env)
        return json.loads(result)

    build = subprocess.check_output([previous, "--version"], env=env).decode().strip()
    assert build.startswith(tuple(f"gen-tracks 0.{i}." for i in range(1, 9)))
    legacy = build.startswith("gen-tracks 0.1.")
    has_dj = build.startswith(tuple(f"gen-tracks 0.{i}." for i in range(5, 9)))
    audio = root / "old take.flac"
    subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi",
                    "-i", "anullsrc=r=48000:cl=stereo", "-t", "4", audio], check=True)
    original = audio.read_bytes()
    track = run(previous, "import", audio)["ids"][0]
    run(previous, "edit", track, "--title", "Sketch", "--genre", "Jazz",
        "--fields", '{"artist":"Mira","bpm":96,"favorite":true,"notes":"Saved in version one"}')
    if build.startswith(tuple(f"gen-tracks 0.{i}." for i in range(6, 9))):
        cover = root / "existing cover.png"
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i",
                        "color=c=cyan:s=256x180", "-frames:v", "1", "-update", "1", cover], check=True)
        run(previous, "edit", track, "--artwork", cover)
    extra = root / "second take.flac"
    extra.write_bytes(original)
    second = run(previous, "import", extra)["ids"][0]
    playlist = run(previous, "playlist", "create", "Experiments", second)["id"]
    run(previous, "playlist", "add", playlist, track)
    assert run(previous, "playlists")[0]["members"] == [second, track]
    old = run(previous, "show", track)
    # A completed job and a paused, waiting take, without requiring a GPU.
    with sqlite3.connect(home / "library.sqlite3") as db:
        assert bool(db.execute("SELECT name FROM sqlite_master WHERE name='takes'").fetchall()) != legacy
        cloud = db.execute("SELECT name FROM sqlite_master WHERE name LIKE 'cloud_%'").fetchall()
        assert bool(cloud) == (has_dj or build.startswith(("gen-tracks 0.3.", "gen-tracks 0.4.")))
        if has_dj:
            db.execute("INSERT INTO dj_sets(batch,playlist,brief,planned,mix) VALUES(20,?,'{}',2,?)",
                       (playlist, second))
        db.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('paused','true')")
        for i in (1, 2):
            db.execute("""INSERT INTO jobs(recipe,state,created,number,total,batch,position,playlist,track)
                        VALUES(?,?,100,?,2,1,?,?,?)""",
                       (json.dumps(old["recipe"]), "complete" if i == 1 else "queued",
                        i, i, playlist, track if i == 1 else None))

        if not legacy:
            db.execute("UPDATE jobs SET track=? WHERE id=1", (track,))

    upgraded = run(candidate, "show", track)
    assert run(candidate, "cloud", "usage")["models"] == []
    status = run(candidate, "check")["status"]
    assert status["artwork"] == {"model": "flux", "automatic": False}
    assert [m["id"] for m in status["artworkModels"]] == ["flux", "qwen-image"]
    models = status["models"]
    assert {m["id"] for m in models} == {"flash", "turbo", "sft", "xl-sft", "xl-turbo",
                                        "minimax", "minimax-gguf"}
    assert not any(m["enabled"] for m in models)
    for key, value in old["meta"].items():
        assert upgraded["meta"][key] == value, key
    for key in ("id", "path", "added", "wave", "sample_rate", "channels", "duration"):
        assert upgraded[key] == old[key], key
    assert (upgraded["batch"], upgraded["take"], upgraded["total"]) == (1, 1, 2)
    assert run(candidate, "playlists")[0]["members"] == [second, track]
    if has_dj:
        assert run(candidate, "playlists")[0]["mix"] == second
    with sqlite3.connect(home / "library.sqlite3") as db:
        assert db.execute("PRAGMA user_version").fetchone()[0] == 2
        assert not db.execute("PRAGMA foreign_key_check").fetchall()
        db.execute("INSERT INTO dj_sets(batch,playlist,brief,planned) VALUES(30,?,'{}',2)",(playlist,))
        db.rollback()
    queue = run(candidate, "queue")
    assert queue["paused"]
    assert queue["cover"] is None
    assert sorted(j["state"] for j in queue["jobs"]) == ["complete", "queued"]
    assert all(j["playlist"] == playlist for j in queue["jobs"])
    timing = root / "timing.lrc"
    timing.write_text("[00:00.35]First\n[00:02.10]Last\n", encoding="utf-8")
    meta = run(candidate, "edit", track, "--rating", 5, "--review", "winner", "--lrc", timing)
    assert meta["rating"] == 5 and meta["review"] == "winner" and len(meta["cues"]) == 2
    assert run(previous, "show", track)["meta"] == (old["meta"] if legacy else meta)
    run(previous, "edit", track, "--title", "Retitled")
    meta["title"] = "Retitled"
    assert run(candidate, "show", track)["meta"] == meta
    backup = run(candidate, "backup")["file"]
    restored = root / "restored"
    run(candidate, "restore-backup", backup, restored)
    env["GEN_TRACKS_HOME"] = str(restored)
    assert run(candidate, "show", track)["meta"] == meta
    assert run(candidate, "playlists")[0]["members"] == [second, track]
    assert run(candidate, "queue")["paused"]
    if meta.get("artwork"):
        name = meta["artwork"] + ".jpg"
        assert (home / "artwork" / name).read_bytes() == (restored / "artwork" / name).read_bytes()
    assert audio.read_bytes() == original
    print(f"PASS · {build} metadata, playlists, queue, take history, ratings, timed lyrics and recovery")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="gen-tracks-upgrade-") as temp:
        check(Path(temp), *map(Path, sys.argv[1:]))
