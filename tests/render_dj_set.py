"""Exercise the real desktop and Rust queue in a temporary library.

python3 tests/render_dj_set.py ./build/gen-tracks --minutes 90
Add --render to use a local ACE-Step Turbo installation and check actual audio.
"""
import argparse
import json
import os
from pathlib import Path
import sqlite3
import subprocess
from tempfile import TemporaryDirectory


def check(app, minutes, render, root, image):
    base = root / "db"
    env = dict(os.environ, GEN_TRACKS_HOME=str(base), GEN_TRACKS_AUDIO=str(root / "music"),
               QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software")

    def command(*args):
        return json.loads(subprocess.check_output([app, "--json", *map(str, args)], env=env))

    status = command("check")
    assert any(m["id"] == "turbo" and m["ready"] and m["enabled"] for m in status["status"]["models"])
    settings = dict(status["options"]["tuning"]["turbo"], steps=8, thinking=False)
    brief = dict(title="Harbor Lights", model="turbo", genre="Deep House",
                 prompt=f"{minutes} minutes of warm deep house, syncopated hand drums, electric keys and soft analog bass.",
                 intro="Distant waves and a quiet pulse", middle="Build to a bright, percussion-heavy peak",
                 ending="Let a solo piano close the set", seed=241105, settings=settings)
    with sqlite3.connect(base / "library.sqlite3") as db:
        db.executemany("INSERT OR REPLACE INTO settings(key,value) VALUES(?,?)", [
            ("indexed", "true"), ("paused", json.dumps(not render)),
            ("draft", json.dumps({"volume": 0, "djBrief": brief, "rounded": True, "motion": False}))
        ])
    env.update(OMARCHY_LOOK_SCREENSHOT=str(image), OMARCHY_LOOK_SIZE="1380x900",
               OMARCHY_LOOK_KEYS="Ctrl+Alt+D Ctrl+Return Ctrl+Return", OMARCHY_LOOK_DELAY_MS="600")
    subprocess.run([app, "open"], env=env, check=True)
    jobs = sorted(command("queue")["jobs"], key=lambda j: j["number"])
    assert len(jobs) >= 4 and jobs[-1]["recipe"]["model"] == "dj-mix", jobs
    assert jobs[-1]["recipe"]["seconds"] == minutes * 60
    assert all(j["recipe"]["model"] == "turbo" and j["recipe"]["settings"] == settings for j in jobs[:-1])
    assert len({j["recipe"]["seed"] for j in jobs[:-1]}) == len(jobs)-1
    playlist, = command("playlists")
    assert all(j["playlist"] == playlist["id"] for j in jobs[:-1])
    assert jobs[-1]["playlist"] is None
    if not render:
        assert all(j["state"] == "queued" for j in jobs)
        assert not playlist["members"]
        assert sum(j["recipe"]["seconds"] for j in jobs[:-1]) == minutes*60 + min(16,minutes*60//9)*(len(jobs)-2)
        print(f"PASS · {len(jobs)-1} tracks and {minutes}-minute mix queued")
        return
    assert all(j["state"] == "complete" for j in jobs), [j["error"] for j in jobs if j["error"]]
    assert playlist["members"] == [j["track"] for j in jobs[:-1]]
    assert playlist["mix"] == jobs[-1]["track"]
    mix = command("show", playlist["mix"])
    assert [cue["track"] for cue in mix["dj"]["cues"]] == playlist["members"]
    info = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "a:0",
        "-show_entries", "stream=duration_ts,sample_rate,channels", "-of", "json", mix["path"]])
    stream = json.loads(info)["streams"][0]
    assert stream["duration_ts"] == 48000 * minutes * 60 and stream["channels"] == 2
    assert stream["sample_rate"] == "48000"
    folder = root / "export"
    command("export-dj-set", playlist["mix"], folder)
    assert (folder / "Mix.flac").is_file()
    assert all((folder / path).is_file() for path in (folder / "Tracks.m3u8").read_text().splitlines()
               if not path.startswith("#"))
    print(f"PASS · {len(jobs)-1} tracks, {minutes}-minute stereo mix, cue points and export")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--minutes", type=int, default=2)
    parser.add_argument("--render", action="store_true")
    args = parser.parse_args()
    with TemporaryDirectory() as folder:
        root = Path(folder)
        check(args.binary.resolve(), args.minutes, args.render, root, root / "queue.png")
