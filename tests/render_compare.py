"""Opt-in end-to-end check with real Flash, Turbo, XL SFT and a local GPU.

Takes about two minutes. The second batch uses only the first render as input.
Run with python3 tests/render_compare.py ./build/gen-tracks [NEW_SCRATCH_DIR].
"""
from pathlib import Path
import json
import os
import shutil
import subprocess
import sys
import tempfile


def check(binary, root):
    exe = shutil.copy2(Path(binary).resolve(), root / "gen-tracks")
    env = dict(os.environ, GEN_TRACKS_HOME=str(root / "library"), GEN_TRACKS_AUDIO=str(root / "music"))

    def command(*args):
        return json.loads(subprocess.check_output([exe, *map(str, args), "--json"], env=env))

    playlist = command("playlist", "create", "Early takes")
    models = ["flash", "turbo", "xl-sft"]
    prompt = ("An original instrumental with soft felt piano, a tight brushed kit, "
              "muted guitar accents and a gentle rising electric bass. Warm, spacious, "
              "patient, with a brief closing cadence.")
    jobs = command("generate", prompt, "--seconds", 20, "--model", models[0],
                   "--compare", ",".join(models[1:]), "--title", "Tidal Steps",
                   "--genre", "Jazz", "--seed", 75311, "--playlist", playlist["id"])
    assert len(jobs) == 3
    assert command("playlists")[0]["members"] == [j["track"] for j in jobs]
    last = 0
    for i, job in enumerate(jobs):
        assert job["state"] == "complete" and job["started"] >= last
        last = job["finished"]
        track = command("show", job["track"])
        assert (track["batch"], track["take"], track["total"]) == (jobs[0]["id"], i + 1, 3)
        assert track["recipe"]["model"] == models[i]
        assert track["recipe"]["prompt"] == prompt and track["recipe"]["seed"] == 75311
        assert 17 <= track["duration"] <= 23 and track["sample_rate"] == 48000
        assert track["channels"] == 2 and track["format"] == "FLAC" and len(set(track["wave"])) > 5
        print(track["meta"]["title"], track["duration"], "PASS", flush=True)
    first = command("show", jobs[0]["track"])
    variant, = command("generate", prompt, "--seconds", 20, "--model", "turbo",
                       "--title", "Tidal Steps · Variation", "--parent", first["id"],
                       "--reference", first["path"])
    child = command("show", variant["track"])
    assert child["recipe"]["parent"] == first["id"] and child["recipe"]["seed"] != 75311
    assert child["recipe"]["reference"]["path"] == first["path"]
    print(child["meta"]["title"], child["duration"], "PASS", flush=True)


if __name__ == "__main__":
    if len(sys.argv) > 2:
        out = Path(sys.argv[2]).resolve()
        out.mkdir(mode=0o700, exist_ok=False)
        check(sys.argv[1], out)
    else:
        with tempfile.TemporaryDirectory() as temporary:
            check(sys.argv[1], Path(temporary))
