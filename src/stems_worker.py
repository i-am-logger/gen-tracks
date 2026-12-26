"""Bounded-memory Hybrid Demucs inference using the installed TorchAudio runtime."""
import hashlib
import json
import sys
from contextlib import ExitStack
from pathlib import Path

EXPECTED = "a004b2790d73ffeaa535db458a1a79b539dfdbafbccc31f275d07e632ebd7816"
RATE = 44100
STEP = RATE * 7
OVERLAP = RATE
SIZE = STEP + OVERLAP


def event(**values):
    print("GT:" + json.dumps(values), flush=True)


def separate(request):
    path = Path(request["weights"])
    with path.open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != EXPECTED:
            raise ValueError("Expected the official TorchAudio hdemucs_high_trained.pt weights.")
    event(stage="loading", progress=.04)
    import numpy as np
    import torch
    from torchaudio.models import hdemucs_high

    device = "cuda" if request["gpu"] and torch.cuda.is_available() else "cpu"
    torch.set_num_threads(min(4, torch.get_num_threads()))
    names = ["drums", "bass", "other", "vocals"]
    model = hdemucs_high(sources=names)
    model.load_state_dict(torch.load(path, map_location="cpu", weights_only=True))
    model.eval().to(device)
    root = Path(request["dir"])
    mix = np.memmap(root/"mix.pcm", dtype="<f4", mode="r").reshape(-1, 2)
    n = len(mix)
    # Use a common gain for all chunks and channels, without allocating a
    # second copy of a long recording in RAM.
    total = energy = 0.
    for pos in range(0, n, SIZE):
        mono = mix[pos:pos+SIZE].mean(axis=1, dtype=np.float64)
        total += mono.sum()
        energy += (mono * mono).sum()
    center = total / n
    scale = float(np.sqrt(max(0., energy/n-center**2)))
    if scale < 1e-7:
        raise ValueError("The source track is silent.")
    two = request["count"] == 2
    stems = ["vocals", "accompaniment"] if two else names
    blend = np.linspace(0, 1, OVERLAP, dtype=np.float32)[None, :, None]
    peak = 0.
    tail = None
    with torch.inference_mode(), ExitStack() as stack:
        outputs = [stack.enter_context((root/(s+".pcm")).open("xb")) for s in stems]
        for pos in range(0, n, STEP):
            event(stage=device, progress=.10+.75*pos/n)
            length = min(SIZE, n-pos)
            batch = torch.zeros((1, 2, SIZE))
            batch[0, :, :length] = torch.from_numpy(mix[pos:pos+length].T.copy())
            x = (batch.to(device)-float(center))/scale
            pred = model(x)[0, :, :, :length].transpose(1, 2).cpu().numpy()
            pred = pred * scale + float(center)
            if not np.isfinite(pred).all():
                raise ValueError("The separator returned invalid audio.")
            original = mix[pos:pos+length]
            if two:
                pred = np.stack((pred[3], original-pred[3]))
            else:
                # Keep the sum of stems aligned with the input recording.
                pred[2] = original-pred[0]-pred[1]-pred[3]
            if tail is not None:
                pred[:, :OVERLAP] = tail*(1.-blend)+pred[:, :OVERLAP]*blend
            end = pos+length == n
            used = length if end else STEP
            head = pred[:, :used]
            peak = max(peak, float(np.max(np.abs(head))))
            for output, samples in zip(outputs, head):
                samples.astype("<f4", copy=False).tofile(output)
            if end:
                break
            tail = pred[:, STEP:].copy()
    return dict(gain=min(1., .999/max(peak, .001)), device=device)


if __name__ == "__main__":
    try:
        event(done=True, value=separate(json.load(sys.stdin)))
    except Exception as error:
        event(error=str(error) or type(error).__name__)
        raise SystemExit(1)
