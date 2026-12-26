"""Optional live desktop test. Uses the local GPU, two takes and a supplied reference.

Run manually with python tests/render_studio.py ./build/gen-tracks /path/to/my-audio.flac
"""
from pathlib import Path
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time


def main(binary, audio):
    source = Path(audio).resolve(strict=True)
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        exe = shutil.copy2(Path(binary).resolve(), root / "studio")
        env = dict(os.environ, GEN_TRACKS_HOME=str(root / "library"),
                   GEN_TRACKS_AUDIO=str(root / "output"), QT_QPA_PLATFORM="offscreen",
                   QT_QUICK_BACKEND="software", QT_FORCE_STDERR_LOGGING="1")

        def command(*args):
            return json.loads(subprocess.check_output([exe, *args, "--json"], env=env))

        check = command("check")
        model = "xl-sft"
        assert next(m for m in check["status"]["models"] if m["id"] == model)["ready"]
        options = check["options"]["tuning"][model]
        options["temperature"] = 0.78
        playlist = command("playlist", "create", "Auditions")
        draft = {"recipe": {"title": "Shoreline",
            "prompt": "An original atmospheric instrumental with soft mallet percussion, airy electric piano, a slow swinging groove and a gentle closing cadence.",
            "model": model, "genre": "Ambient", "bpm": 92, "key": "C major",
            "seed": 42871, "instrumental": True, "seconds": 30, "settings": options,
            "reference": {"path": str(source), "title": "My reference", "offset": 1}},
            "count": 2, "destination": playlist["id"], "overridden": True, "volume": 0}
        with sqlite3.connect(root / "library/library.sqlite3") as data:
            data.executemany("INSERT INTO settings(key,value) VALUES(?,?)",
                             [("indexed", "true"), ("draft",json.dumps(draft))])

        # Press the real shortcut while a draft is open. After the screenshot,
        # the Rust controller must finish its queue and shut down cleanly.
        env.update(OMARCHY_LOOK_SCREENSHOT=str(root / "queue.png"),
                   OMARCHY_LOOK_SIZE="1380x900", OMARCHY_LOOK_KEYS="Ctrl+Return Ctrl+3",
                   OMARCHY_LOOK_DELAY_MS="400")
        started = time.monotonic()
        proc = subprocess.Popen([exe, "open"], env=env)
        current = None
        while proc.poll() is None:
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                jobs = command("queue")["jobs"]
                states = [(j["id"],j["state"],j["stage"],round(j["progress"],1)) for j in jobs]
                assert len([j for j in jobs if j["state"] == "running"]) <= 1
                if states != current:
                    current = states
                    print(round(time.monotonic()-started, 1), states, flush=True)
        assert proc.returncode == 0
        assert (root / "queue.png").stat().st_size > 0
        jobs = sorted(command("queue")["jobs"],key=lambda j:j["id"])
        assert len(jobs) == 2 and all(j["state"] == "complete" for j in jobs), jobs
        assert jobs[1]["started"] >= jobs[0]["finished"] > jobs[0]["started"]
        assert command("playlists")[0]["members"] == [j["track"] for j in jobs]
        for index, job in enumerate(jobs):
            track = command("show", str(job["track"]))
            recipe = track["recipe"]
            assert recipe["reference"]["offset"] == 1
            assert recipe["seed"] == 42871 + index and recipe["model"] == model
            assert abs(recipe["settings"]["temperature"] - 0.78) < 0.001
            assert 27 < track["duration"] < 33 and track["format"]=="FLAC"
            assert track["channels"] == 2 and track["sample_rate"] == 48000
            assert len(set(track["wave"])) > 5
            probe = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
                    "-show_entries", "stream_disposition=attached_pic", "-of", "json", track["path"]])
            assert json.loads(probe)["streams"][0]["disposition"]["attached_pic"] == 1
            print(track["meta"]["title"], track["duration"], recipe["seed"], "PASS")


if __name__ == "__main__":
    main(*sys.argv[1:])
