"""Opt-in Kokoro check using the installed model and a temporary library.

python3 -B tests/render_speech.py ./build/gen-tracks
"""
import argparse
import array
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def check(binary, root):
    env = dict(os.environ, GEN_TRACKS_HOME=str(root / "library"),
               GEN_TRACKS_AUDIO=str(root / "music"), GEN_TRACKS_NO_UPDATES="1")

    def command(*args):
        return json.loads(subprocess.check_output([binary, "--json", *map(str, args)], env=env))

    models = command("models", "list", "--kind", "speech", "--device", "cpu", "-q", "af_heart")
    assert [m["id"] for m in models] == ["kokoro"]
    assert models[0]["ready"] and models[0]["enabled"], "Set up Kokoro before running this test"
    assert models[0]["compatible"] and models[0]["runtimeBytes"] == 0
    assert models[0]["device"]["backend"] == "CPU" and models[0]["downloadBytes"] == 0
    plan = root / "show.json"
    plan.write_text(json.dumps({
        "title": "Local voices",
        "hosts": [{"name": "Alex", "engine": "kokoro", "voice": "af_heart"},
                  {"name": "Sam", "engine": "kokoro", "voice": "am_michael"}],
        "content": "Alex: You can search for a voice without going online.\n"
                   "Sam: This is a quick check of both voices, running on the processor.",
        "cpu": True,
    }))
    reviewed = root / "reviewed.json"
    reviewed.write_text(json.dumps(command("podcast", "script", plan)))
    episode = command("podcast", "render", reviewed)
    assert [part["speaker"] for part in episode["timeline"]] == ["Alex", "Sam"]
    track = command("show", episode["master"])
    assert (track["format"], track["sample_rate"], track["channels"]) == ("FLAC", 48000, 2)
    pcm = array.array("h", subprocess.check_output([
        "ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i", episode["path"],
        "-map", "0:a:0", "-f", "s16le", "-"]))
    for part in episode["timeline"]:
        start = part["startFrame"] * 2
        samples = pcm[start:start + part["frames"] * 2]
        assert len(samples) == part["frames"] * 2 and max(samples) > 500, part["speaker"]
    assert command("resources")["workers"] == []
    assert command("cloud", "usage")["models"] == []
    print(f'PASS · Kokoro CPU · two voices · {episode["duration"]:.2f}s')


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix="gen-tracks-speech-") as temp:
        check(args.binary.resolve(strict=True), Path(temp))
