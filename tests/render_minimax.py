"""Optional GPU integration check. Uses installed models and an isolated library.

python3 tests/render_minimax.py ./build/gen-tracks --model minimax-gguf --count 2
Add --seconds 300 for a full-length render. No downloads or cloud requests.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
from worker_memory import WorkerProbe


def check(args, root):
    env = dict(os.environ, GEN_TRACKS_HOME=str(root / "library"), GEN_TRACKS_AUDIO=str(root / "audio"))

    def command(*words):
        result = subprocess.check_output([args.binary.resolve(), "--json", *map(str, words)], env=env)
        return json.loads(result)

    model = next(m for m in command("models", "list") if m["id"] == args.model)
    if not model["ready"]:
        raise SystemExit(model["reason"])
    playlist = command("playlist", "create", "MiniMax sessions")
    prompt = ("An original instrumental with warm vibraphone, electric piano, brushed kick "
              "drums and soft bass. Build a patient jazz groove with a restrained ending.")
    probe = WorkerProbe(command, args.model)
    jobs = probe.run(args.binary.resolve(), env, "generate", prompt,
                     "--model", args.model, "--seconds", args.seconds,
                     "--seed", 1120, "--title", "Glass Harbor", "--genre", "Jazz",
                     "--playlist", playlist["id"], "--count", args.count,
                     "--settings", json.dumps({"steps": args.steps}))
    assert len(probe.leaders) == args.count
    assert len(jobs) == args.count
    assert command("playlists")[0]["members"] == [j["track"] for j in jobs]
    last = 0
    paths = set()
    for i, job in enumerate(jobs):
        assert job["state"] == "complete" and job["started"] >= last
        last = job["finished"]
        track = command("show", job["track"])
        assert (track["take"], track["total"]) == (i + 1, args.count)
        recipe = track["recipe"]
        assert (recipe["model"], recipe["seed"]) == (args.model, 1120 + i)
        assert recipe["settings"]["fill_duration"] and recipe["settings"]["steps"] == args.steps
        assert track["format"] == "FLAC" and track["channels"] == 2 and track["sample_rate"] == 44100
        assert len(set(track["wave"])) > 5 and track["path"] not in paths
        paths.add(track["path"])
        # Decode the whole file. Count PCM frames instead of rounding timestamps.
        pcm = subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i",
                                       track["path"], "-map", "0:a:0", "-f", "s16le", "-"])
        assert len(pcm) == args.seconds * 44100 * 4, len(pcm)
        assert any(pcm[-44100*4:]), "Final second is silent"
        elapsed = (last - job["started"]) / 1000
        print(f'PASS · {args.model} · {track["meta"]["title"]} · {args.seconds}s in {elapsed:.1f}s',
              flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--model", choices=("minimax", "minimax-gguf"), default="minimax")
    parser.add_argument("--seconds", type=int, default=10)
    parser.add_argument("--count", type=int, default=1)
    parser.add_argument("--steps", type=int, default=30)
    parser.add_argument("--output", type=Path, help="Keep the library and audio in a new directory")
    args = parser.parse_args()
    if args.output:
        args.output.mkdir(mode=0o700, exist_ok=False)
        check(args, args.output.resolve())
    else:
        with tempfile.TemporaryDirectory(prefix="gen-tracks-minimax-") as temp:
            check(args, Path(temp))
