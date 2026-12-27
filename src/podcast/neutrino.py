"""One local Neutrino-2 draft. Never discover, launch or reuse an HTTP server."""
import json
import math
import os
from pathlib import Path
import sys
import time


def emit(**event):
    print("GT:" + json.dumps(event), flush=True)


class Problem(Exception):
    pass


def draft(job):
    # The working directory is private to this request. Keep the runtime away
    # from server state, browser sessions, other clients and cloud credentials.
    here = str(Path.cwd())
    gpu = os.environ.get("CUDA_VISIBLE_DEVICES", "0")
    os.environ.clear()
    os.environ.update(HOME=here, XDG_CACHE_HOME=here, PATH="/usr/bin:/bin",
                      LANG="C.UTF-8", CUDA_VISIBLE_DEVICES=gpu,
                      FERMION_HOME=here, FERMION_CACHE_DIR=here,
                      FERMION_BACKEND="cuda", HF_HUB_OFFLINE="1",
                      HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")
    from fermion._neutrino2.platform_check import cuda_driver_problem, real_gpu_mem_info
    from fermion._neutrino2.runtime import ColliderRuntime
    from fermion._neutrino2.server import StreamParser

    ctx = job["context"]
    if cuda_driver_problem():
        raise Problem("The NVIDIA driver is too old for Neutrino. Update it or choose another local writer.")
    try:
        free = real_gpu_mem_info()[0] / 2**20
    except (OSError, RuntimeError) as error:
        raise Problem("Neutrino cannot access an NVIDIA GPU. Check the CUDA driver or choose Gemma, Qwen or Llama.") from error
    # Profiled with the pinned CUDA engine. Each group of experts moved to
    # host memory saves roughly 140 MiB. Keep space for the desktop at prefill.
    target = {8192: 8320, 16384: 8500, 32768: 8800, 65536: 9350}[ctx]
    layers = max(0, math.ceil((target - free) / 140))
    if layers > 24:
        raise Problem(f"Only {free / 1024:.1f} GiB of GPU memory is free. Stop other models or choose a smaller context.")
    os.environ["N2_MOE_HOST_LAYERS"] = str(layers)
    model = ColliderRuntime(model_path=Path(job["path"]), max_seq=ctx, backend="cuda",
                            kv_mode="compact", enable_spec=False, quiet=True)
    try:
        ids, prefix = model.tok.encode_messages_with_prefix(job["messages"], reasoning_effort="none", tools=None)
        budget = min(job["tokens"], model.max_seq - len(ids))
        if budget <= 0:
            raise Problem("The notes fill this context. Shorten them or choose a larger context.")
        emit(stage="writingShow", progress=0.44)
        parser = StreamParser([])
        count = 0
        start = last = time.monotonic()
        for _, delta, stats in model.generate_stream(ids, budget, 0.42, 0.95, 0, sys_prefix_len=prefix):
            parser.feed(delta)
            count = stats["completion_tokens"]
            now = time.monotonic()
            if now - start > 900:
                raise Problem("Neutrino took too long. Shorten the notes or draft a shorter segment.")
            if now - last > 0.4:
                emit(stage="writingShow", progress=0.44 + 0.46 * count / budget)
                last = now
        parser.finish()
        if count >= budget:
            raise Problem("The writer ran out of space. Choose fewer minutes or a larger context.")
        text = parser.message().get("content")
        if not text:
            raise Problem("Neutrino returned no dialogue. Try a shorter brief.")
        return {"text": text.strip()}
    finally:
        model.close()


if __name__ == "__main__":
    try:
        emit(done=True, value=draft(json.load(sys.stdin)))
    except Problem as error:
        emit(error=str(error))
        sys.exit(1)
    except (Exception, SystemExit) as error:
        detail = str(error).lower()
        if any(s in detail for s in ("out of memory", "free gpu memory", "free vram", "allocation failed")):
            emit(error="Neutrino needs more GPU memory. Close other models or choose a smaller context.")
        else:
            print(type(error).__name__, str(error)[:400], file=sys.stderr)
            emit(error="Neutrino could not finish. Check the NVIDIA driver and writer setup, then try a shorter draft.")
        sys.exit(1)
