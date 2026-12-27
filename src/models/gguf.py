"""Bridge mm-synth progress and locally encoded audio to the Rust queue."""
import array
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import wave


def emit(**data):
    print("GT:" + json.dumps(data), flush=True)


def cache_type(seq, free_mib):
    # With two CFG branches, 36 layers and eight 128-wide heads, a half
    # precision cache uses 288 KiB/token. Reserve room for weights and CUDA.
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


def check_audio(path, seconds, fill):
    peak = 0
    with wave.open(str(path)) as stream:
        if (stream.getsampwidth(), stream.getnchannels(), stream.getframerate()) != (2, 2, 44100):
            raise RuntimeError("Expected 44.1 kHz stereo PCM16 from the GGUF runner.")
        wanted = seconds * stream.getframerate()
        count = 0
        while count < wanted and (chunk := stream.readframes(min(65536, wanted-count))):
            samples = array.array("h", chunk)
            peak = max(peak, max(samples), -min(samples))
            count += len(samples) // 2
        if fill and count < wanted:
            raise RuntimeError("The model stopped before reaching the requested duration.")
    if not peak:
        raise RuntimeError("MiniMax returned silence. Try a different seed.")
    return peak


def render(job):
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
    free = subprocess.check_output(["nvidia-smi", "--id=0", "--query-gpu=memory.free",
                                    "--format=csv,noheader,nounits"], timeout=15, text=True)
    os.environ["GEN_TRACKS_KV"] = cache_type(seq, int(free.strip()))
    os.environ["GGML_CUDA_ENABLE_UNIFIED_MEMORY"] = "1"
    os.environ.pop("GEN_TRACKS_FILL", None)
    if job["fill"]:
        os.environ["GEN_TRACKS_FILL"] = "1"
    split = job["planningEnd"]
    emit(stage="language", progress=0.04)
    cmd = ["./build-mm/mm-synth", "--models", "weights", "--request", str(source),
           "--device", "CUDA0", "--max-seq", str(seq), "--out", str(wav)]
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
            match = re.search(r"\[DiT\] Window (\d+)/(\d+)", line)
            if match:
                fraction = int(match[1]) / max(1, int(match[2]))
                emit(stage="diffusion", progress=split + (0.91 - split) * fraction)
        if proc.wait() or not wav.exists():
            raise RuntimeError(reason or "Synthesis failed. Check free VRAM and the NVIDIA driver.")
    emit(stage="decode", progress=0.94)
    peak = check_audio(wav, params["duration"], job["fill"])
    filters = []
    if job["fill"]:
        filters.append(f"afade=t=out:st={params['duration']-0.5}:d=0.5")
    if job["normalize"]:
        filters.append(f"volume={32112/peak}")
    audio_filter = ["-af", ",".join(filters)] if filters else []
    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-i", str(wav), "-t", str(params["duration"]),
                    *audio_filter, "-sample_fmt", "s16", "-c:a", "flac", str(dest)], check=True)
    emit(done=True, value={})


if __name__ == "__main__":
    # Rust gives this worker a dedicated process group and sends SIGTERM
    # when the parent dies. Also interrupt the native synthesizer.
    if os.getpgrp() == os.getpid():
        signal.signal(signal.SIGTERM, lambda *_: os.killpg(os.getpid(), signal.SIGINT))
    try:
        job = json.loads(sys.stdin.readline())
        if job.get("prepare"):
            # mm-synth has no persistent inference API. Prime the file cache,
            # verify the GPU and hold the worker until the next request.
            if not os.access("./build-mm/mm-synth", os.X_OK):
                raise RuntimeError("Missing mm-synth. Repair the GGUF installation.")
            subprocess.check_output(["nvidia-smi","--id=0","--query-gpu=memory.free",
                                     "--format=csv,noheader,nounits"], timeout=15)
            for weight in Path("weights").rglob("*.gguf"):
                with weight.open("rb") as f:
                    if f.read(4) != b"GGUF":
                        raise RuntimeError("Invalid GGUF checkpoint.")
                    if hasattr(os, "posix_fadvise"):
                        os.posix_fadvise(f.fileno(), 0, min(weight.stat().st_size, 64 << 20),
                                         os.POSIX_FADV_WILLNEED)
            emit(ready=True)
            job = json.loads(sys.stdin.readline())
        render(job)
    except Exception as error:
        emit(error="MiniMax Music 3 GGUF · " + str(error)[:640])
        raise
