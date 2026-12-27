"""One offline TTS engine per short-lived process. Only synthetic voices are used."""
import json
import os
import random
from pathlib import Path
import re
import sys

os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", OMP_NUM_THREADS="4",
                  TOKENIZERS_PARALLELISM="false", HF_HUB_DISABLE_TELEMETRY="1")
import numpy as np
import soundfile as sf


def event(**value):
    print("GT:" + json.dumps(value), flush=True)


def split(text, limit):
    # Stop at punctuation when possible. Never silently truncate a long turn.
    text = " ".join(text.split())
    while len(text) > limit:
        chunk = text[:limit]
        ends = [m.end() for m in re.finditer(r'[.?!。！？](?:\s|$)|[,;:，、]\s', chunk)]
        at = ends[-1] if ends and ends[-1] >= limit // 3 else chunk.rfind(" ")
        if at < limit // 4:
            at = limit
        yield text[:at].strip()
        text = text[at:].lstrip()
    if text:
        yield text


def engine(name, root, voices, force_cpu):
    if name == "kokoro":
        import onnxruntime as rt
        from kokoro_onnx import Kokoro
        session = rt.SessionOptions()
        session.intra_op_num_threads = min(os.cpu_count() or 2, 4)
        session.inter_op_num_threads = 1
        ctx = rt.InferenceSession(str(root / "kokoro-v1.0.onnx"), sess_options=session,
                                  providers=["CPUExecutionProvider"])
        model = Kokoro.from_session(ctx, str(root / "voices-v1.0.bin"))

        def speak(line, voice):
            lang = {"a": "en-us", "b": "en-gb", "f": "fr-fr", "e": "es", "i": "it", "p": "pt-br"}[voice[0]]
            return model.create(line, voice=voice, lang=lang)
        return speak

    import torch
    torch.set_num_threads(min(os.cpu_count() or 2, 6))
    gpu = not force_cpu and torch.cuda.is_available()
    if gpu:
        # Leave room for the desktop and any other running applications.
        free, _ = torch.cuda.mem_get_info()
        gpu = free >= (4000 if name == "chatterbox" else 3300) * 1024 ** 2
    device = "cuda" if gpu else "cpu"
    event(stage="gpuVoice" if gpu else "cpuVoice", progress=0.01)
    if name == "qwen":
        from qwen_tts import Qwen3TTSModel
        model = Qwen3TTSModel.from_pretrained(
            str(root), device_map=device,
            dtype=torch.bfloat16 if gpu and torch.cuda.is_bf16_supported() else
                  torch.float16 if gpu else torch.float32,
            attn_implementation="sdpa", local_files_only=True)

        @torch.inference_mode()
        def speak(line, voice):
            waves, sr = model.generate_custom_voice(text=line, language="Auto", speaker=voice,
                                                   max_new_tokens=1100)
            return waves[0], sr
        return speak
    if name != "chatterbox":
        raise ValueError("Unknown speech engine")
    from chatterbox.tts_turbo import ChatterboxTurboTTS
    model = ChatterboxTurboTTS.from_local(root, device=device)
    conditions = {"default": model.conds}
    for name, wav in voices.items():
        model.prepare_conditionals(wav)
        conditions[name] = model.conds

    @torch.inference_mode()
    def speak(line, voice):
        model.conds = conditions[voice]
        audio = model.generate(line)
        return audio.detach().cpu().numpy().flatten(), model.sr
    return speak


def run(job):
    name = job["engine"]
    event(stage="loadingVoice", progress=0)
    synth = engine(name, Path("weights"), job.get("condition", {}), job.get("cpu", False))
    total = len(job["lines"])
    for index, turn in enumerate(job["lines"]):
        # Re-seed once per line so editing an earlier turn does not change
        # the sampling stream for a later line with a fixed seed.
        seed = turn.get("seed")
        if name in ("qwen", "chatterbox") and seed is not None:
            import torch
            random.seed(seed)
            np.random.seed(seed)
            torch.manual_seed(seed)
        chunks = list(split(turn["text"], 340 if name == "kokoro" else 165))
        if not chunks:
            raise ValueError("An empty line was sent to the voice engine.")
        with sf.SoundFile(turn["out"], mode="w", samplerate=24000, channels=1, subtype="PCM_16") as f:
            for i, line in enumerate(chunks):
                event(stage="speaking", progress=(index+(i+0.05)/len(chunks))/total)
                wave, rate = synth(line, turn["voice"])
                wave = np.asarray(wave).reshape(-1)
                if rate != 24000 or wave.size < 1200 or not np.isfinite(wave).all() or np.max(np.abs(wave)) < 0.001:
                    raise ValueError("Speech was silent or incomplete. Check this voice and script.")
                if i:
                    f.write(np.zeros(3840, dtype="float32"))
                f.write(np.clip(wave, -1, 1).astype("float32"))
        event(stage="speaking", progress=(index+1)/total)
    event(done=True, value={"clips": total})


if __name__ == "__main__":
    try:
        run(json.load(sys.stdin))
    except Exception as exc:
        import traceback
        traceback.print_exc()
        event(error=("Speech generation failed. " + str(exc))[:420])
        sys.exit(1)
