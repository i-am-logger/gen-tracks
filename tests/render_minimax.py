"""Optional local integration check. Uses installed models and an isolated library.

GEN_TRACKS_BACKEND=vulkan python3 tests/render_minimax.py ./build/gen-tracks --model minimax-gguf
GEN_TRACKS_BACKEND=cpu python3 tests/render_minimax.py ./build/gen-tracks --model minimax-gguf
GEN_TRACKS_BACKEND=vulkan python3 tests/render_minimax.py ./build/gen-tracks --model gguf-turbo
GEN_TRACKS_BACKEND=cpu python3 tests/render_minimax.py ./build/gen-tracks --model sa3-small
GEN_TRACKS_BACKEND=vulkan python3 tests/render_minimax.py ./build/gen-tracks --model sa3-medium --sections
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

    def decode(track):
        return subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i",
                                        track["path"], "-map", "0:a:0", "-f", "s24le", "-"])

    model = next(m for m in command("models", "list") if m["id"] == args.model)
    if not model["ready"] or model.get("deviceError"):
        raise SystemExit(model["reason"])
    ace = args.model.startswith("gguf-")
    rate = 48000 if ace else 44100
    if model.get("bundled"):
        device = model["device"]
        requested = env.get("GEN_TRACKS_BACKEND", "auto")
        if requested != "auto":
            assert requested == device["backend"].lower(), device
        print(f'{device["backend"]} · {device["name"]}', flush=True)
    playlist = command("playlist", "create", "Local sessions")
    prompt = ("An original instrumental with warm vibraphone, electric piano, brushed kick "
              "drums and soft bass. Build a patient jazz groove with a restrained ending.")
    probe = WorkerProbe(command, args.model)
    settings = {"steps": args.steps}
    if ace:
        settings["thinking"] = not args.no_planning
    jobs = probe.run(args.binary.resolve(), env, "generate", prompt,
                     "--model", args.model, "--seconds", args.seconds,
                     "--seed", 1120, "--title", "Glass Harbor", "--genre", "Jazz",
                     "--playlist", playlist["id"], "--count", args.count,
                     "--settings", json.dumps(settings))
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
        assert all(recipe["settings"][key] == value for key, value in settings.items())
        if args.model.startswith("minimax"):
            assert recipe["settings"]["fill_duration"]
        if args.model.startswith("sa3-"):
            assert recipe["instrumental"] and not recipe["settings"]["thinking"]
            assert recipe["settings"]["sampler"] == "pingpong"
        assert track["format"] == "FLAC" and track["channels"] == 2 and track["sample_rate"] == rate
        assert len(set(track["wave"])) > 5 and track["path"] not in paths
        paths.add(track["path"])
        # Decode the whole file. Count PCM frames instead of rounding timestamps.
        pcm = decode(track)
        wanted = args.seconds * rate * 6
        assert len(pcm) == wanted, len(pcm)
        bits = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "a:0",
                                        "-show_entries", "stream=bits_per_raw_sample", "-of", "csv=p=0", track["path"]])
        assert bits.strip() == b"24", bits
        assert len(set(pcm[::3])) > 32, "Missing low-order PCM bits"
        assert any(pcm[-rate*6:]), "Final second is silent"
        elapsed = (last - job["started"]) / 1000
        print(f'PASS · {args.model} · {track["meta"]["title"]} · {args.seconds}s in {elapsed:.1f}s',
              flush=True)

    if args.sections:
        frame = rate * 6
        edits = [("--extend", 5), ("--replace", 2.1, 6.3)]
        if args.model.startswith("sa3-"):
            edits.append(("--extend", 6, "--insert-at", 4))
        for edit in edits:
            job, = command("generate", prompt, "--model", args.model, "--parent", track["id"],
                           "--seed", 1121, "--settings", json.dumps(settings), *edit)
            assert job["state"] == "complete", job
            edited = command("show", job["track"])
            assert edited["sample_rate"] == rate and edited["path"] != track["path"]
            assert not edited["recipe"]["settings"]["thinking"]
            after = decode(edited)
            if "--insert-at" in edit:
                assert edited["recipe"]["change"] == {"mode": "insert", "at": edit[3], "seconds": edit[1]}
                assert edited["recipe"]["parent"] == track["id"]
                cut = edit[3] * frame
                end = cut + edit[1] * frame
                assert len(after) == len(pcm) + edit[1] * frame
                assert after[:cut] == pcm[:cut] and after[end:] == pcm[cut:]
                assert any(after[cut:end])
            elif edit[0] == "--extend":
                assert len(after) == len(pcm) + edit[1] * frame
                prefix = len(pcm) - frame // 25  # The crossfade covers the last 40 ms.
                assert after[:prefix] == pcm[:prefix] and any(after[len(pcm):])
            else:
                start, end = (round(t * rate) * 6 for t in edit[1:])
                assert len(after) == len(pcm)
                assert after[:start] == pcm[:start] and after[end:] == pcm[end:]
                assert after[start:end] != pcm[start:end]
            assert decode(track) == pcm
            assert command("resources")["workers"] == []
            print(f"PASS · {args.model} · {edited['recipe']['change']['mode']} · preserved source samples", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("--model", choices=("minimax", "minimax-gguf", "gguf-turbo", "gguf-sft", "gguf-xl-sft",
                                            "sa3-small", "sa3-medium"), default="minimax")
    parser.add_argument("--seconds", type=int, default=10)
    parser.add_argument("--count", type=int, default=1)
    parser.add_argument("--steps", type=int)
    parser.add_argument("--no-planning", action="store_true", help="Skip the ACE-Step language model")
    parser.add_argument("--sections", action="store_true", help="Check extension, replacement and supported insertions")
    parser.add_argument("--output", type=Path, help="Keep the library and audio in a new directory")
    args = parser.parse_args()
    if args.sections and not args.model.startswith(("sa3-", "gguf-")):
        parser.error("--sections needs Stable Audio 3 or ACE-Step GGUF")
    if args.steps is None:
        args.steps = {"gguf-turbo": 8, "gguf-sft": 50, "gguf-xl-sft": 50,
                      "sa3-small": 8, "sa3-medium": 8}.get(args.model, 30)
    if args.output:
        args.output.mkdir(mode=0o700, exist_ok=False)
        check(args, args.output.resolve())
    else:
        with tempfile.TemporaryDirectory(prefix="gen-tracks-minimax-") as temp:
            check(args, Path(temp))
