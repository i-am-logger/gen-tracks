"""Line-oriented adapter for the local ACE-Step Python inference API.

Rust owns queuing, validation, process lifetime and files. This process owns
exactly one loaded checkpoint and handles one request at a time.
"""
import gc
import json
import os
import shutil
import sys
import tempfile
import traceback
from pathlib import Path

# Keep incidental prints from ML packages out of the event stream.
_events = sys.stdout
sys.stdout = sys.stderr
sys.path.insert(0, os.getcwd())


def event(**values):
    """Write one complete reply for the parent process."""
    print("GT:" + json.dumps(values, ensure_ascii=False), file=_events, flush=True)


def progress(value, desc="", **_kwargs):
    """Relay the pipeline's own progress estimates, including VAE decoding."""
    if not isinstance(value, (int, float)):
        return
    if value >= 0.8:
        stage = "decode"
    elif value >= 0.51:
        stage = "diffusion"
    else:
        stage = "planning"
    event(stage=stage, fraction=max(0.10, min(0.94, 0.10 + 0.84 * value)))


def local_checkpoints(model):
    # Upstream checks the entire default bundle, including the 1.7B LM and
    # Turbo even when the requested model needs neither. Restrict that check
    # to the selected DiT and its shared audio/text encoders in this process.
    os.environ.pop("ACESTEP_CHECKPOINTS_DIR", None)
    os.environ.pop("ACESTEP_VAE_CHECKPOINT", None)
    from acestep import model_downloader
    required = ["vae", "Qwen3-Embedding-0.6B", "acestep-v15-" + model]
    root = Path.cwd() / "checkpoints"
    model_downloader.MAIN_MODEL_COMPONENTS = required
    for name in required:
        if not model_downloader.check_model_exists(name, root):
            raise RuntimeError(f"Missing {name}. Check the installation in Local models.")
    return root


def initialize(model, lm_path, thinking, lm_root=None):
    """Use the memory profile of the local 8 GB NVIDIA installation."""
    event(stage="loading", fraction=0.02)
    checkpoints = local_checkpoints(model)
    import torch
    from acestep.gpu_config import get_gpu_config, set_global_gpu_config
    from acestep.handler import AceStepHandler
    from acestep.llm_inference import LLMHandler

    if not torch.cuda.is_available():
        raise RuntimeError("ACE-Step requires a CUDA GPU in this installation.")
    set_global_gpu_config(get_gpu_config())
    dit = AceStepHandler()
    event(stage="checkpoint", fraction=0.04)
    status, ready = dit.initialize_service(
        project_root=os.getcwd(), config_path="acestep-v15-" + model,
        device="cuda", use_flash_attention=False, compile_model=False,
        offload_to_cpu=True, offload_dit_to_cpu=True,
        quantization="int8_weight_only",
    )
    if not ready:
        raise RuntimeError(str(status))
    lm = LLMHandler()
    if thinking:
        event(stage="language", fraction=0.08)
        status, ready = lm.initialize(
            checkpoint_dir=str(lm_root or checkpoints), lm_model_path=lm_path,
            backend="pt", device="cuda", offload_to_cpu=True, dtype=None,
        )
        if not ready:
            raise RuntimeError(str(status))
    return dit, lm


def render(dit, lm, request):
    """Run a single seeded take. Return its measured metadata to Rust."""
    from acestep.inference import GenerationConfig, GenerationParams, generate_music

    recipe = request["recipe"]
    settings = recipe["settings"]
    params = GenerationParams(
        caption=request["caption"], reference_audio=request.get("reference_audio"),
        lyrics="[Instrumental]" if recipe["instrumental"] else recipe["lyrics"],
        instrumental=recipe["instrumental"],
        vocal_language="unknown" if recipe["instrumental"] else recipe["language"],
        duration=recipe["seconds"], seed=recipe["seed"],
        bpm=recipe["bpm"] or None, keyscale=recipe["key"], timesignature=settings["meter"],
        thinking=settings["thinking"], use_cot_metas=False, use_cot_caption=False,
        use_cot_language=False, use_constrained_decoding=True,
        lm_temperature=settings["temperature"], lm_top_k=settings["top_k"],
        lm_top_p=settings["top_p"], inference_steps=settings["steps"],
        guidance_scale=settings["guidance"], infer_method=settings["sampler"],
        shift=settings["shift"], enable_normalization=settings["normalize"],
        task_type="text2music",
    )
    region = request.get("region")
    if region is not None:
        from acestep.constants import TASK_INSTRUCTIONS
        params.task_type = "repaint"
        params.instruction = TASK_INSTRUCTIONS["repaint"]
        params.src_audio = region["source"]
        params.repainting_start = region["start"]
        params.repainting_end = region["end"]
        params.chunk_mask_mode = "explicit"
        params.repaint_mode = "balanced"
        params.repaint_strength = 0.7
        params.duration = region["duration"]
    config = GenerationConfig(
        batch_size=1, seeds=[recipe["seed"]], use_random_seed=False, audio_format="flac",
    )
    event(stage="planning" if settings["thinking"] else "diffusion", fraction=0.10)
    output = Path(request["output"])
    with tempfile.TemporaryDirectory(dir=output.parent) as scratch:
        result = generate_music(dit, lm, params, config, save_dir=scratch, progress=progress)
        if not result.success or not result.audios:
            raise RuntimeError(result.error or "ACE-Step generated no audio.")
        path = Path(result.audios[0]["path"])
        if not path.is_file():
            raise RuntimeError("ACE-Step did not return its rendered audio.")
        shutil.move(str(path), str(output))
    return {"bpm": params.cot_bpm or recipe["bpm"], "keyscale": params.cot_keyscale or recipe["key"]}


def assistant(request):
    """Only suggest text. The caller decides what to apply to the draft."""
    event(stage="language", progress=.03)
    import torch
    from acestep.inference import format_sample, create_sample, understand_music
    from acestep.gpu_config import get_gpu_config, set_global_gpu_config
    from acestep.llm_inference import LLMHandler

    task = request["kind"]
    model = request["model"]
    set_global_gpu_config(get_gpu_config())
    if task == "tags":
        dit, lm = initialize("turbo", model, True, request["lm_root"])
        event(stage="reference", progress=.46)
        codes = dit.convert_src_audio_to_codes(request["clip"])
        if not codes.startswith("<|audio_code_"):
            raise ValueError(codes.splitlines()[0] if codes else "The audio could not be encoded.")
        event(stage="language", progress=.67)
        result = understand_music(lm, audio_codes=codes, temperature=.45)
    else:
        lm = LLMHandler()
        status, ready = lm.initialize(
            checkpoint_dir=str(Path.cwd() / "checkpoints"), lm_model_path=model,
            backend="pt", device="cuda" if torch.cuda.is_available() else "cpu",
            # Cast on the CPU before transferring to small GPUs.
            offload_to_cpu=torch.cuda.is_available(), dtype=None,
        )
        if not ready:
            raise RuntimeError(str(status))
        event(stage="language", progress=.48)
        if task == "lyrics":
            result = create_sample(lm, query=request["prompt"], instrumental=False,
                                   vocal_language=request["language"], temperature=.88)
        else:
            result = format_sample(lm, caption=request["prompt"], lyrics=request.get("lyrics") or "[Instrumental]",
                                   temperature=.68)
    if not result.success:
        raise RuntimeError(result.error or "ACE-Step could not produce a suggestion.")
    event(done=True, value=dict(caption=result.caption, lyrics=result.lyrics if task == "lyrics" else "",
                                bpm=result.bpm, key=result.keyscale, language=result.language))


def main():
    """Load the checkpoint once, then accept sequential JSON requests."""
    if len(sys.argv) == 1:
        return assistant(json.load(sys.stdin))
    model, lm_path, thinking = sys.argv[1:]
    dit, lm = initialize(model, lm_path, thinking == "yes")
    import torch
    event(ready=True)
    for line in sys.stdin:
        metadata = render(dit, lm, json.loads(line))
        gc.collect()
        torch.cuda.empty_cache()
        event(done=True, metadata=metadata)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        traceback.print_exc()
        event(error=str(error) or type(error).__name__)
        raise SystemExit(1)
