"""Opt-in CPU or Vulkan test using installed models and an isolated library of silence.

python3 -B tests/render_artwork.py ./build/gen-tracks --both
"""
import argparse
import json
import os
from pathlib import Path
import sqlite3
import subprocess
from tempfile import TemporaryDirectory

from worker_memory import WorkerProbe


def test_render(binary, both, output=None):
    binary = Path(binary).resolve(strict=True)
    with TemporaryDirectory(prefix="gen-tracks-cover-") as directory:
        root = Path(directory)
        data = root / "library"
        env = dict(os.environ, GEN_TRACKS_HOME=str(data), GEN_TRACKS_AUDIO=str(root / "music"))

        def command(*args):
            return json.loads(subprocess.check_output([binary, "--json", *map(str, args)], env=env))

        status = command("check")["status"]
        assert status["artwork"] == {"model": "flux", "automatic": False}
        ready = {m["id"]: m for m in status["artworkModels"] if m["ready"] and m["enabled"]}
        models = ["flux", "qwen-image"] if both else ["flux"]
        for ident in models:
            assert ident in ready, f"Set up {ident} before running this test"
            device = ready[ident]["device"]
            print(device["backend"], device["name"], flush=True)
            if env.get("GEN_TRACKS_BACKEND") in ("cpu", "vulkan"):
                assert device["backend"].lower() == env["GEN_TRACKS_BACKEND"]
        blank = root / "Afterglow.flac"
        subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i",
                        "anullsrc=channel_layout=stereo:sample_rate=48000", "-t", "2", blank], check=True)
        before = blank.read_bytes()
        track = command("import", blank)["ids"][0]
        prompt = ("Square album cover, a single glass sailboat beneath a huge vermilion sun "
                  "on a dark blue sea at dusk, analog grain, full bleed, no lettering.")
        ids = []
        for ident in models:
            # Omitting the model on the first run exercises the real default.
            options = [] if ident == "flux" else ["--model", ident]
            probe = WorkerProbe(command, ident)
            result = probe.run(binary, env, "cover", "--track", track, "--apply",
                               "--prompt", prompt, "--seed", 1720945898, *options)
            path = Path(result["path"])
            assert path.parent == root / "music/Artwork" and path.suffix == ".png"
            assert result["model"] == ident and result["seed"] == 1720945898
            assert result["prompt"] == prompt and result["steps"] == (4 if ident == "flux" else 20)
            assert prompt.encode() not in path.read_bytes()
            pixels = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-vf",
                "scale=32:32", "-pix_fmt", "gray", "-f", "rawvideo", "-"])
            assert len(pixels) == 1024 and max(pixels) - min(pixels) > 10, "Blank cover"
            if output:
                output.mkdir(parents=True, exist_ok=True)
                (output / (ident + ".png")).write_bytes(path.read_bytes())
            assert command("models", "artwork") == status["artwork"]
            assert command("show", track)["meta"]["artwork"] == result["id"]
            assert (data / "artwork" / (result["id"] + ".jpg")).is_file()
            with sqlite3.connect(data / "library.sqlite3") as db:
                value, = db.execute("SELECT value FROM settings WHERE key=?",
                                    ("cover.image." + result["id"],)).fetchone()
                assert json.loads(value) == result
            tagged = root / (ident + ".flac")
            command("export", track, tagged)
            for image, side in ((path, 1024), (tagged, 600)):
                details = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
                    "-show_entries", "stream=width,height:stream_disposition=attached_pic", "-of", "json", image])
                stream = json.loads(details)["streams"][0]
                assert stream["width"] == stream["height"] == side
                assert stream["disposition"]["attached_pic"] == int(image == tagged)
            assert blank.read_bytes() == before and not list(data.glob(".helper-*"))
            print(ident, round(result["seconds"], 2), "seconds, saved and exported", flush=True)
            ids.append(result["id"])
        assert len(set(ids)) == len(models)
        assert command("cloud", "usage")["models"] == []


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary")
    parser.add_argument("--both", action="store_true", help="Also run the slower Qwen-Image test")
    parser.add_argument("--output", type=Path, help="Keep a copy of each test PNG in this folder")
    opts = parser.parse_args()
    test_render(opts.binary, opts.both, opts.output)
