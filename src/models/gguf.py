"""Bridge the built-in music synthesizers to the Rust queue."""
import contextlib
import hashlib
import json
import math
import os
from pathlib import Path
import re
import signal
import stat
import subprocess
import sys
import tempfile


def emit(**data):
    print("GT:" + json.dumps(data), flush=True)


def cache_type(seq, free_mib):
    # With two CFG branches, 36 layers and eight 128-wide heads, a half
    # precision cache uses 288 KiB/token. Reserve room for weights and working buffers.
    available = free_mib - 7000
    fp16 = seq * 288 / 1024
    if fp16 <= available:
        return "16"
    if fp16 * 34 / 64 <= available:
        return "8"
    return "4"


def frame_budget(seconds, fill):
    # The pinned decoder crops 344 samples of latent overlap between
    # 200-frame windows. Only 10 and 11 s fall short by a fraction of a
    # 512-sample hop. Generate an extra 25 Hz frame for those lengths.
    return seconds * 25 + int(fill and seconds < 12)


def check_audio(path, seconds, fill, rate=44100):
    # Both pinned runners bypass their percentile clipper in float WAV mode.
    # Keep that precision until the final conversion to 24-bit integer FLAC.
    info = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "a:0",
                                    "-show_entries", "stream=codec_name,channels,sample_rate,time_base,duration_ts",
                                    "-of", "json", str(path)])
    stream, = json.loads(info)["streams"]
    if (stream["codec_name"], stream["channels"], int(stream["sample_rate"]), stream["time_base"]) != (
            "pcm_f32le", 2, rate, f"1/{rate}"):
        raise RuntimeError(f"Expected {rate} Hz stereo float audio from the GGUF runner.")
    if fill and int(stream.get("duration_ts", 0)) < round(seconds * rate):
        raise RuntimeError("The model stopped before reaching the requested duration.")
    # Account for peaks between samples. A full-scale sample peak can still
    # overload the DAC or the desktop resampler during playback.
    meter = subprocess.run(["ffmpeg", "-nostdin", "-v", "info", "-nostats", "-xerror",
                            "-i", str(path), "-t", str(seconds), "-af", "ebur128=peak=true:framelog=verbose",
                            "-f", "null", "-"], stderr=subprocess.PIPE, check=True, text=True)
    level = re.search(r"Peak:\s+([-+0-9.]+|[-+]?inf) dBFS", meter.stderr)
    if not level:
        raise RuntimeError("Could not measure the true peak of the generated audio.")
    peak = float(level[1])
    if not math.isfinite(peak) or peak < -120:
        raise RuntimeError("The model returned silence. Try a different seed.")
    return peak


def encode(wav, dest, job, rate):
    duration = job["params"]["duration"]
    fill = job.get("fill", True)
    peak = check_audio(wav, duration, fill, rate)
    gain_db = -1.5 - peak
    if not job["normalize"]:
        gain_db = min(0.0, gain_db)
    filters = [f"volume={gain_db:.2f}dB"]
    if job.get("fill"):
        filters.append(f"afade=t=out:st={duration-0.5}:d=0.5")
    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i", str(wav),
                    "-t", str(duration), "-af", ",".join(filters), "-c:a", "flac",
                    "-sample_fmt", "s32", "-bits_per_raw_sample", "24", str(dest)], check=True)


def weight_state(files, shared=False):
    # The native registry scans every GGUF in its input directory. Only pass
    # the exact set covered by our embedded catalog, including on warm starts.
    root = Path("weights")
    if root.is_symlink() or (not shared and {p.name for p in root.glob("*.gguf")} != set(files)):
        raise RuntimeError("Unexpected GGUF files. Check the model cache.")
    state = {}
    for name, (size, _) in files.items():
        path = root / name
        info = path.lstat()
        if not stat.S_ISREG(info.st_mode) or info.st_size != size:
            raise RuntimeError(f"Missing or incomplete {name}. Repair the model.")
        state[name] = (info.st_dev, info.st_ino, info.st_ctime_ns, info.st_mtime_ns)
    return state


def verify_weights(files, stamp, previous=None, shared=False):
    ready = stamp.stat()
    try:
        state = weight_state(files, shared)
        if state == previous:
            return state
        for name, (_, sha256) in files.items():
            with (Path("weights") / name).open("rb") as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest() != sha256:
                    raise RuntimeError(f"SHA-256 mismatch for {name}. Repair the model.")
        if state != weight_state(files, shared):
            raise RuntimeError("The model files changed during verification. Check the cache.")
        return state
    except RuntimeError:
        # Keep Repair available even if a bad file has the expected size and
        # timestamp. Leave any newer setup's completion marker alone.
        with contextlib.suppress(OSError), tempfile.TemporaryDirectory(dir=".") as tmp:
            invalid = Path(tmp) / "invalid"
            invalid.touch()
            if os.path.samestat(ready, stamp.stat()):
                invalid.replace(stamp)
        raise


def render_ace(job, runtime):
    dest = Path(job["output"])
    params = job["params"]
    device = runtime["device"]
    if device["id"] == "CPU":
        os.environ["GGML_DISABLE_VULKAN"] = "1"
    # Several planners and DiTs can live in the shared cache. Only expose
    # the verified files for this request to the native registry.
    models = dest.parent / "models"
    models.mkdir(mode=0o700)
    for name in runtime["files"]:
        (models / name).symlink_to(Path("weights").absolute() / name)
    request = dest.parent / "take.json"
    request.write_text(json.dumps(params, ensure_ascii=False))

    def run(stage, *args):
        cmd = [*runtime["runner"], stage, "--models", "models", "--device", device["id"],
               "--request", request.name, *args]
        reason = ""
        with subprocess.Popen(cmd, cwd=dest.parent, stdout=subprocess.DEVNULL,
                              stderr=subprocess.PIPE, text=True, errors="replace") as proc:
            for line in proc.stderr:
                if "FATAL" in line or "error" in line.lower():
                    reason = line.strip()[:350]
                step = re.search(r"\[DiT\] Step (\d+)/(\d+)", line)
                if step:
                    fraction = int(step[1]) / max(1, int(step[2]))
                    emit(stage="diffusion", progress=split + (0.91 - split) * fraction)
            if proc.wait():
                raise RuntimeError(reason or f"ACE-Step failed on {device['id']}. Check available memory.")

    split = 0.32 if job.get("thinking") else 0.08
    if job.get("assistant"):
        emit(stage="language", progress=0.12)
        if job.get("source"):
            run("--ace-understand", "--src-audio", job["source"], "-o", dest.name)
            result = json.loads(dest.read_text())
        else:
            run("--ace-lm")
            result = json.loads(request.with_name("take0.json").read_text())
        emit(done=True, value=dict(caption=result.get("caption", ""),
                                   lyrics=result.get("lyrics", "") if job.get("draft") else "",
                                   bpm=result.get("bpm", 0), key=result.get("keyscale", ""),
                                   language=result.get("vocal_language", "")))
        return
    if job["thinking"]:
        emit(stage="planning", progress=0.05)
        run("--ace-lm")
        request = request.with_name("take0.json")
        planned = json.loads(request.read_text())
        if not planned.get("audio_codes"):
            raise RuntimeError("ACE-Step planning returned no audio codes.")
    else:
        planned = params
    emit(stage="diffusion", progress=split)
    args = []
    if job.get("source"):
        args.extend(["--src-audio", job["source"]])
    if job.get("reference"):
        args.extend(["--ref-audio", job["reference"]])
    run("--ace-synth", *args)
    wav = request.with_name(request.stem + "0.wav")
    emit(stage="decode", progress=0.94)
    encode(wav, dest, job, 48000)
    emit(done=True, value={k: planned.get(k) for k in ("bpm", "keyscale")})


def render_stable(job, runtime):
    dest = Path(job["output"])
    work = dest.parent
    params = job["params"]
    device = runtime["device"]["id"]
    if device == "CPU":
        os.environ["GGML_DISABLE_VULKAN"] = "1"
    # Explicit paths avoid discovery of unrelated files in the shared cache.
    def model(part):
        name, = [f for f in runtime["files"] if part in f]
        return (Path("weights") / name).absolute()

    (work / "prompt.txt").write_text(params["caption"], encoding="utf-8")
    cmd = [*runtime["runner"], "--sa3", device, str(params["duration"]), str(params["seed"]),
           str(params["steps"]), model("-vocab."), model("-encoder-"), model("-conditioner-"),
           model("-dit-"), model("-same-")]
    if region := job.get("region"):
        cmd.extend([region["source"], str(region["start"]), str(region["end"])])
    emit(stage="language", progress=0.06)
    with subprocess.Popen(cmd, cwd=work, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                          text=True, errors="replace") as proc:
        reason = ""
        for line in proc.stderr:
            if line.startswith("[sa3] backend:") and line.split()[2] != device:
                proc.terminate()
                raise RuntimeError(f"Could not open the selected device {device}.")
            if "error" in line.lower() or "failed" in line.lower():
                reason = line.strip()[:350]
            if line.startswith("[sa3] progress "):
                _, _, stage, fraction = line.split()
                emit(stage="diffusion" if stage == "sampling" else "decode",
                     progress=0.08 + 0.85 * int(fraction) / 1000)
        if proc.wait():
            raise RuntimeError(reason or f"Synthesis failed on {device}. Check available memory.")
    wav = work / "take.wav"
    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-f", "f32le",
                    "-ar", "44100", "-ac", "2", "-i", work / "take.f32",
                    "-c:a", "copy", wav], check=True)
    encode(wav, dest, job, 44100)
    emit(done=True, value={})


def render(job, runtime):
    params = job["params"]
    dest = Path(job["output"])
    source = dest.with_name("request.json")
    frames = frame_budget(params["duration"], job["fill"])
    # mm-synth multiplies a float by 25 and truncates it to an integer.
    request = dict(params, duration=(frames + 0.25) / 25 if frames % 25 else frames // 25)
    source.write_text(json.dumps(request, ensure_ascii=False))
    wav = dest.with_suffix(".wav")
    # Reserve prompt space as well as 25 acoustic frames per second. ggml can
    # spill to host memory on Linux when the requested cache exceeds VRAM.
    budget = len((params["caption"] + params["lyrics"]).encode()) + 128
    seq = (frames + budget + 127) // 128 * 128
    device = runtime["device"]
    os.environ["GEN_TRACKS_KV"] = cache_type(seq, device["free"] >> 20)
    if device["id"] == "CPU":
        os.environ["GGML_DISABLE_VULKAN"] = "1"
    if device["id"] == "CUDA0":
        os.environ["GGML_CUDA_ENABLE_UNIFIED_MEMORY"] = "1"
    os.environ.pop("GEN_TRACKS_FILL", None)
    if job["fill"]:
        os.environ["GEN_TRACKS_FILL"] = "1"
    split = job["planningEnd"]
    emit(stage="language", progress=0.04)
    cmd = [*runtime["runner"], "--models", "weights", "--request", str(source),
           "--device", device["id"], "--max-seq", str(seq), "--out", str(wav)]
    with subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                          text=True, errors="replace") as proc:
        reason = ""
        for line in proc.stderr:
            if "FATAL" in line or "error" in line.lower():
                reason = line.strip()[:350]
            if "Frame budget clamped" in line:
                proc.terminate()
                raise RuntimeError("The prompt exceeds the context window. Shorten the prompt or lyrics.")
            match = re.search(r"\[AR\] Frame (\d+)/(\d+)", line)
            if match:
                fraction = int(match[1]) / max(1, int(match[2]))
                emit(stage="planning", progress=0.06 + (split - 0.06) * fraction)
            # Bundled workers report every step. Previously installed CUDA
            # runners report completed windows and use the same overall scale.
            match = re.search(r"\[DiT\] (?:Progress|Window) (\d+)/(\d+)", line)
            if match:
                fraction = int(match[1]) / max(1, int(match[2]))
                emit(stage="diffusion", progress=split + (0.91 - split) * fraction)
        if proc.wait() or not wav.exists():
            raise RuntimeError(reason or f"Synthesis failed on {device['id']}. Check available memory.")
    emit(stage="decode", progress=0.94)
    encode(wav, dest, job, 44100)
    emit(done=True, value={})


if __name__ == "__main__":
    # Rust gives this worker a dedicated process group and sends SIGTERM
    # when the parent dies. Also interrupt the native synthesizer.
    if os.getpgrp() == os.getpid():
        signal.signal(signal.SIGTERM, lambda *_: os.killpg(os.getpid(), signal.SIGINT))
    ace = stable = False
    try:
        runtime = json.loads(sys.argv[1])
        ace = runtime.get("ace", False)
        stable = runtime.get("stable", False)
        job = json.loads(sys.stdin.readline())
        emit(stage="loading", progress=0.02)
        stamp = Path(runtime["stamp"])
        verified = verify_weights(runtime["files"], stamp, shared=ace or stable)
        if job.get("prepare"):
            emit(ready=True)
            job = json.loads(sys.stdin.readline())
            verify_weights(runtime["files"], stamp, verified, shared=ace or stable)
        if ace:
            render_ace(job, runtime)
        elif stable:
            render_stable(job, runtime)
        else:
            render(job, runtime)
    except Exception as error:
        family = "ACE-Step GGUF" if ace else "Stable Audio 3" if stable else "MiniMax Music 3 GGUF"
        emit(error=family + " · " + str(error)[:640])
        raise
