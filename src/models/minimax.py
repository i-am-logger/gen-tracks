"""Headless W4A8/INT8 MiniMax Music 3 worker. No server, UI or custom nodes."""
import gc
import json
import os
from pathlib import Path
import sys

wire = sys.stdout
sys.stdout = sys.stderr


def emit(**data):
    print("GT:" + json.dumps(data), file=wire, flush=True)


def render(job):
    for key in ("OMP_NUM_THREADS", "MKL_NUM_THREADS", "OPENBLAS_NUM_THREADS"):
        os.environ[key] = str(min(6, os.cpu_count() or 1))
    os.environ["PYTORCH_ALLOC_CONF"] = "expandable_segments:True"
    sys.path.insert(0, os.path.abspath("ui"))
    sys.argv = ["gen-tracks", "--disable-dynamic-vram", "--disable-cuda-graphs",
                "--reserve-vram", "0.45"]
    import torch
    import soundfile as sf
    if not torch.cuda.is_available():
        raise RuntimeError("MiniMax Music 3 requires an NVIDIA CUDA GPU.")
    import comfy.options
    comfy.options.enable_args_parsing()
    import comfy.sd
    import comfy.utils
    import comfy.model_management as mm
    import comfy.sample
    import comfy.samplers
    import nodes
    from comfy_extras.nodes_minimax_music import MiniMaxMusic3TextEncode, EmptyMiniMaxMusic3LatentAudio
    from comfy_extras.nodes_audio import vae_decode_audio
    if job is None:
        return

    def unload():
        mm.unload_all_models()
        gc.collect()
        mm.soft_empty_cache()
        torch.cuda.empty_cache()

    def path(relative):
        return str(Path("weights", relative).resolve())

    prepared = job.get("prepare")
    if prepared:
        # Keep only the encoder until the user submits a take. The other
        # checkpoints share GPU memory with it and load in turn.
        with torch.inference_mode():
            clip = comfy.sd.load_clip(
                [path("text_encoders/minimax_music3_text_encoder_pruned_w4a8.safetensors")],
                clip_type=comfy.sd.CLIPType.MINIMAX, disable_dynamic=True)
        emit(ready=True)
        job = json.loads(sys.stdin.readline())
    split = job["planningEnd"]
    stage, base, span = "planning", 0.06, split - 0.06
    previous = 0

    def progress(value, total, *args, **kwargs):
        nonlocal previous
        if total > 0:
            fraction = base + span * min(value / total, 1)
            if fraction > previous + 0.002:
                emit(stage=stage, progress=fraction)
                previous = fraction

    p = job["params"]
    comfy.utils.set_progress_bar_enabled(False)
    comfy.utils.set_progress_bar_global_hook(progress)
    with torch.inference_mode():
        emit(stage="language", progress=0.03)
        if not prepared:
            clip = comfy.sd.load_clip(
                [path("text_encoders/minimax_music3_text_encoder_pruned_w4a8.safetensors")],
                clip_type=comfy.sd.CLIPType.MINIMAX, disable_dynamic=True)
        emit(stage="planning", progress=base)
        limit = p["duration"]
        if job["fill"]:
            # In the pinned pruned LM, vocabulary entry zero ends the song.
            # Mask it for *both* CFG branches before top-k selection. Decode
            # one extra 25 Hz frame to cover the codec's fractional final hop.
            def keep_playing(module, inputs, logits):
                logits[..., 0] = -30000
                return logits

            clip.cond_stage_model.model.lm_head_pruned.register_forward_hook(keep_playing)
            limit += 1 / 25
        encoded = MiniMaxMusic3TextEncode.execute(
            clip, p["caption"], p["lyrics"], p["lm_seed"], limit, p["lm_cfg"], p["lm_top_k"])
        positive, seconds = encoded[0], encoded[1]
        del clip, encoded
        unload()

        stage, base, span = "diffusion", split, 0.91 - split
        emit(stage=stage, progress=base)
        negative = nodes.ConditioningZeroOut().zero_out(positive)[0]
        latent = EmptyMiniMaxMusic3LatentAudio.execute(seconds, 1)[0]
        model = comfy.sd.load_diffusion_model(
            path("diffusion_models/minimax_music3_dit_int8_convrot.safetensors"), disable_dynamic=True)
        predicted = nodes.common_ksampler(model, p["seed"], p["steps"], p["dit_cfg"],
                                          "euler", "simple", positive, negative, latent, denoise=1.0)[0]
        del model, latent, positive, negative
        unload()

        stage, base, span = "decode", 0.91, 0.04
        emit(stage=stage, progress=base)
        dav = comfy.sd.VAE(sd=comfy.utils.load_torch_file(
            path("vae/minimax_music3_dav.safetensors"), safe_load=True))
        dav.throw_exception_if_invalid()
        audio = vae_decode_audio(dav, predicted, tile=1536, overlap=64)
        rate = int(audio["sample_rate"])
        array = audio["waveform"][0, :, :rate*p["duration"]].float().cpu()
        if array.shape[0] != 2 or not array.numel() or not array.isfinite().all().item():
            raise RuntimeError("MiniMax returned invalid stereo audio.")
        if job["fill"]:
            if array.shape[1] < rate*p["duration"]:
                raise RuntimeError("The model stopped before reaching the requested duration.")
            # Gentle release instead of a hard cut through a note.
            fade = rate // 2
            array[:, -fade:] *= torch.linspace(1, 0, fade)
        peak = float(array.abs().max())
        if peak < 1e-6:
            raise RuntimeError("MiniMax returned silence. Try a different seed.")
        if job["normalize"] or peak > 0.84:
            array.mul_(0.84 / peak)
        sf.write(job["output"], array.T.numpy(), rate, format="FLAC", subtype="PCM_24")
        emit(done=True, value={"seconds": array.shape[1]/rate})


if __name__ == "__main__":
    if "--probe" in sys.argv:
        render(None)
    else:
        try:
            render(json.loads(sys.stdin.readline()))
        except Exception as error:
            message = str(error)
            if "out of memory" in message.lower():
                message = "Not enough free VRAM. Close GPU-heavy apps or use a shorter duration."
            emit(error="MiniMax Music 3 · " + message[:640])
            raise
