# Local models

Open **Settings → Local models** with **Ctrl + Alt + M**, or click the model count in the sidebar. You can use the library, local playback and cloud features with no local music models installed.

1. Pick the parent folder for models. The default is `~/Models`. Save folder changes first. Use **Rescan models** after adding files outside the app.
2. Find the model you want. **Use** puts an enabled model in the current draft. A download button shows the estimated missing weights. Open it to check disk space, prerequisites and **Model terms** before confirming.
3. Choose **Download and enable** or **Set up and enable**. Gen Tracks prepares the runtime, checks each model file and makes the model available when setup completes. Close Settings to follow progress in the sidebar. If you close the app, **Finish and quit** lets setup continue in the background while you stay signed in.
4. In Studio, select the model, set the duration and choose the number of tracks. **Ctrl + M** opens model settings. **Ctrl + Enter** queues takes one at a time. **Ctrl + 3** shows progress and resource usage.

Turning a music model off hides it from new generations in this library. Installed files, recipes, completed music and queued songs stay in place. Switch it on again to use it immediately. Local models run on demand. The switches do not preload weights into GPU memory.

Choose **Artwork models** to set up **FLUX.2 klein 4B** (the default, 5.29 GB) or **Qwen-Image** (18.00 GB). Each has its own switch. Both share a Vulkan runtime and run locally. Disabling an artwork model cancels its pending covers. The [cover art guide](artwork.md) explains custom images, automatic generation, the hardware test and where to find full-resolution PNGs.

## Model controls

Open **Queue → Model controls** with **Ctrl+3**, or use a model’s controls in **Settings → Local models**. Choose an installed, enabled music model. The switch controls availability for future work. Use the buttons to manage the worker that uses memory.

![Model controls showing worker status and GPU memory](model-controls.png)

- **Start** prepares the model without generating a track. ACE workers can stay warm for up to two idle minutes. Starting another model releases the first one after confirmation. A normal batch releases its worker when the queue finishes.
- **Stop** releases the worker. During generation, confirm to cancel the current take and pause the queue. The recipe remains available for retry.
- **Restart** reloads an idle model. During a take it discards that take’s progress and starts it again with the same settings and seed. Other waiting tracks retain their order.

MiniMax Music 3 prepares its encoder. The GGUF version checks CUDA and prepares the runner. Both load the remaining stages with the take. These controls only manage this library’s music workers. They leave other applications alone. [Podcast](podcasts.md) speech and artwork workers exit after each task.

Open **Podcast → Script → Local models** to [set up a script writer](podcasts.md#local-script-writers) or manage an Omarchy text service. Gen Tracks starts its own writer for a single draft. It holds the same render lock as local music and speech until the writer exits, including after **Stop** or a failed draft. If a music model is already warm, release it with **Stop** in Model controls before drafting.

## Checking model memory

Open **Queue** with **Ctrl + 3**. Each active model has a row showing the process ID (PID) and memory for its entire group, including helper processes. When ACE-Step runs with language model planning, the checkpoint and its 5Hz model share a process. The row shows both names and their combined memory. **Model memory** displays the language model architecture, such as Qwen3, when the installed checkpoint declares it. Turning off planning still leaves the text encoder in the ACE-Step worker until that session ends.

- **Local models idle** means Gen Tracks found no active model workers for this library. **Refresh resources** takes another reading. The GPU meter above the row also includes other applications.
- **Pause queue** lets the current take finish, then unloads its model. To stop sooner, cancel the current take after pausing. Canceling alone allows the next waiting job to start.
- ACE keeps the model in memory for consecutive takes with the same checkpoint and planning setting. An empty or paused queue, cancellation, failure, a model change or a local DJ mix ends that session. MiniMax runs once per take. Local prompt writing, tagging and stem separation run once per request.
- A window that you close with **Finish and quit** continues its work in the background. Open Gen Tracks again to follow the same queue.

Click the information button beside the model to see each process and its memory use. For a terminal check, run `gen-tracks resources --json`. An empty `workers` array means idle. Each entry includes `model`, optional `language_model`, the leader `pid`, a breakdown by `processes`, and `ram` and `vram` in bytes. Linux proportional set size (PSS) divides shared memory among the processes using it. VRAM comes from NVIDIA compute allocations on GPU 0.

**Model controls** shows how much GPU memory the driver currently reports as free. The same device readings appear in `gpu.free`, `gpu.used` and `gpu.total` in MiB. Free and used memory can add up to less than the total because the driver reserves some space. A missing free-memory reading appears as **Unavailable** in the app and `null` in the command output. The top-level `free` field measures disk space in bytes.

After a render, Linux may keep model files in its disk cache. Use `available` in bytes or the **available** column of `free -h` to see usable RAM. The kernel reclaims file cache when programs need the space. Gen Tracks leaves independent services such as Ollama and shared ACE servers alone.

## Which model to choose

| CLI ID | Weights for a fresh install | Duration | Use |
|---|---:|---|---|
| `minimax` | 8.63 GB | 10–300 s | MiniMax Music 3 with a W4A8 text encoder and INT8 diffusion |
| `minimax-gguf` | 8.76 GB | 10–300 s | MiniMax Music 3 with a compiled CUDA runner and quantized weights |
| `flash` | 8.60 GB | 10–600 s | ACE Music Flash with optional preview during synthesis |
| `turbo` | 7.71 GB | 10–600 s | ACE-Step with a fast default of eight steps |
| `sft` | 7.71 GB | 10–600 s | ACE-Step with adjustable guidance |
| `xl-turbo` | 25.25 GB | 10–600 s | Larger ACE-Step checkpoint with eight steps by default |
| `xl-sft` | 25.25 GB | 10–600 s | Larger ACE-Step checkpoint with adjustable guidance |

The four ACE-Step choices share a runtime, audio decoder and text encoder. Turbo and SFT use the 0.6B planning model. Both XL variants use the 1.7B planner. The size in the app reflects what is already installed. For **reference audio**, **Extend** or **Replace section**, use one of the four ACE-Step variants.

### MiniMax Music 3

Choose **Instrumental** or supply lyrics and a vocal language. The model uses your prompt, genre, tempo and key as guidance. An instrumental gets section markers based on the target length. The two MiniMax implementations use the same controls and separate saved defaults.

- **Fill requested duration** keeps the model generating an instrumental through the target, trims the codec output and fades the last half-second. It is on by default. Turn it off to allow the model to finish early. Vocal takes always permit a natural ending.
- **Inference steps** controls diffusion work. Start with 30. **Prompt guidance** and **Language model guidance** start at 1.7. **Top K** starts at 50.
- Use a fixed seed for related comparisons. Different implementations can produce different results with the same seed. Each take starts a separate process and releases GPU memory when it finishes.

Both engines output 44.1 kHz stereo FLAC. Try a 10-second test before queuing a long batch. Start with `minimax` on an 8 GB NVIDIA card. The GGUF build can use nearly the entire card on a long track and may spill into system memory. Close other GPU workloads if a render runs out of memory. Duration, prompt length, settings and other applications all affect performance.

### Five-minute test on an RTX 3070 Laptop GPU

Both variants completed a 300-second instrumental on an 8 GB RTX 3070 Laptop GPU with 64 GB of system RAM. Each used the same prompt, 90 BPM, D minor, 30 steps, guidance of 1.7, Top K of 50 and **Fill requested duration**. The seeds differed. These were separate runs with the desktop active.

| Engine | Time from queue start through saving | Peak device memory sampled | Decoded frames per channel |
|---|---:|---:|---:|
| MiniMax Music 3 | 14 min 56 s | 7,271 MiB | 13,230,000 |
| MiniMax Music 3 GGUF | 16 min 51 s | 7,819 MiB | 13,230,000 |

Each row represents one run. Both files decoded fully at 44,100 Hz with audio in the last 30 seconds. The timings include loading the model and exclude first-time setup. Memory readings came from `nvidia-smi` every two seconds and include other applications. Leave extra room for longer prompts and other GPU work.

## Setup and storage

Managed music setup targets x86-64 Linux with a CUDA-capable NVIDIA GPU and a working NVIDIA driver. It checks for `nvidia-smi`, `python3`, `git`, `curl`, `ffmpeg` and `ffprobe`. It needs internet access to fetch missing runtimes, packages or weights. There are no cloud API keys or credits involved.

Artwork setup checks for `python3`, `curl` and `ffmpeg` and runs a local Vulkan device check. The managed folder is `Gen-Tracks/artwork/`. Setup checks for matching weights in `sd.cpp/` under the models folder, in the ACE Flash `models/sd.cpp/` folder and in the Hugging Face cache. Verified files can be reused. A file of the expected size still needs to pass its checksum.

- **Python runtimes** use `uv`. Gen Tracks uses an installed copy when possible. Otherwise it verifies a pinned Linux x86-64 wheel and unpacks a temporary executable. Each family has a private virtual environment.
- **Flash** also needs Cargo and a C compiler to build its CLI. The installer checks the Rust toolchain under `$CARGO_HOME/bin` or `~/.cargo/bin` if the desktop launcher cannot find it.
- **GGUF** needs CMake, Make, C++ and the CUDA toolkit with `nvcc`. Setup compiles for the first NVIDIA GPU. Allow several minutes for the first build. On Arch the CUDA compiler is also detected at `/opt/cuda/bin/nvcc`.
- **Disk space** is shown in decimal GB. Setup reserves an estimate of 12 GB per new Python runtime or 3 GB for a new GGUF runtime in addition to the weights. Package caches, temporary build files, output audio and repairs can need more space. Check both the model drive and the drive containing your home directory.

The installer creates a private directory for each family under `Gen-Tracks/` in the selected folder. Choose a trusted local directory. Setup runs downloaded inference code with your user permissions and never installs a system driver. Each managed directory has an ownership marker. Setup refuses an unrelated nonempty directory.

### Existing files and recovery

- Gen Tracks uses compatible existing `ACE-Step-1.5/` and `ACE-Music-V1-Flash/` installations directly. See the [folder layout](manual.md#local-models-and-storage). It leaves these installations alone when creating a managed runtime.
- Setup looks for candidate files in the Hugging Face hub cache, existing ACE checkpoint folders, `MiniMax-Music3/`, `MiniMax-Music3-GGUF/` and `ComfyUI/models/` under the model folder. It also recognizes the catalog's GGUF files and ComfyUI's `text_encoders/`, `diffusion_models/` and `vae/` directories directly under the model folder. File names and sizes must match the catalog. A verified cache hit saves bandwidth and gets an independent copy. A different quantization needs its own compatible weights.
- Stop a transfer with the square button. Reopen the same model to continue. Partial downloads use `.part` files. Setup checks size and SHA-256 before moving a download into place. A failed hash check discards that partial download.
- **Repair** appears when a managed installation loses a required file or a model file changes after setup. It rechecks the selected weights and replaces damaged files. Ordinary scans check the expected layout, file sizes, timestamps and executables. They skip the expensive full hash pass. A successful scan alone cannot guarantee sufficient VRAM or a working driver.
- If a build or download fails, review the message in **Local models**, resolve the listed issue, rescan and select the model again. Keep other installers out of the same folder while setup runs. Gen Tracks does not fall back to a paid service.

## Command line

```sh
gen-tracks models list --json
gen-tracks models install minimax
gen-tracks models disable minimax
gen-tracks models enable minimax
gen-tracks generate "Warm keys, brushed drums and a rising instrumental refrain" \
  --model minimax --seconds 300 --count 2 --seed 422 \
  --settings '{"steps":30,"lm_guidance":1.7,"guidance":1.7,"top_k":50,"fill_duration":true}'
```

`models list` returns an entry for every supported local model. `ready` reports an available installation and `enabled` reports whether the library allows new jobs. `requires` lists missing tools. `weightBytes`, `downloadBytes`, `cachedBytes`, `spaceNeeded` and `spaceFree` describe the installation estimate. An explicit `models install ID` also enables an existing installation. `models enable ID` never initiates a download.

## Sources and terms

The [Gen Tracks license](../LICENSE) covers the app. Each separately downloaded runtime and model has its own terms. Check the upstream model card and license before using or redistributing a model. The repository contains setup code and file manifests. The weights stay outside Git.

- [MiniMax-Music3](https://huggingface.co/MiniMaxAI/MiniMax-Music3) uses the [MiniMax Music 3 Community License](https://huggingface.co/MiniMaxAI/MiniMax-Music3/blob/main/LICENSE). The Python option uses the [neuregex W4A8 encoder](https://huggingface.co/neuregex/MiniMax-Music-3-w4a8-comfy) with [Comfy-Org diffusion and decoder files](https://huggingface.co/Comfy-Org/MiniMax-Music-3) and a headless [ComfyUI](https://github.com/Comfy-Org/ComfyUI) runtime.
- The native option uses [Serveurperso GGUF weights](https://huggingface.co/Serveurperso/MiniMax-Music3-GGUF), [minimaxmusic.cpp](https://github.com/ServeurpersoCom/minimaxmusic.cpp) and [ggml](https://github.com/ggml-org/ggml). The language model uses Q5_K_M, the depth decoder Q8_0 and the diffusion transformer Q4_K_M.
- [ACE-Step 1.5 weights](https://huggingface.co/ACE-Music/Ace-Step1.5) work with the [ACE-Step runtime](https://github.com/ACE-Music/ACE-Step-1.5). [ACE Music V1 Flash weights](https://huggingface.co/ACE-Music/ACE-Music-V1-Flash) use the [ACE Music runtime](https://github.com/ACE-Music/ACE-Music-V1-Flash).

## Maintaining the catalog

1. Add the model ID, display name and validation to [the domain](../src/domain.rs). Define its settings in [tuning](../src/tuning.rs), its runtime family, file groups and prerequisites in [models](../src/models/mod.rs), and its capabilities in Studio.
2. Pin each model repository, full revision, relative path, size and SHA-256 in [catalog.json](../src/models/catalog.json). Keep shared assets in a common group. The desktop and CLI accept catalog IDs. Download URLs and commands come from the embedded app.
3. Pin runtime source revisions in [setup.py](../src/models/setup.py). Review the source selection, build commands and local patches. The MiniMax Python patch frees prompt embeddings and moves completed conditioning frames to system memory. The native patch allows quantized attention caches and control over instrumental endings. Both check pre- and post-patch hashes.
4. Rebuild the [Python dependency lock](../src/models/minimax-requirements.txt) with `uv pip compile --generate-hashes --no-annotate --no-header --python-platform x86_64-unknown-linux-gnu --python-version 3.13 --only-binary :all:` on a reviewed list of pinned dependencies. Test the result in a clean environment. ACE uses its upstream frozen lockfiles. Change the runtime or readiness marker version if existing installations need a migration.
5. Update the translations, tests and this table. Run `bin/test` for the offline suites. Use `python3 tests/render_minimax.py ./build/gen-tracks --model minimax-gguf --seconds 10 --count 2` for a real GPU test against an installed model. Add `--output /path/to/a/new/folder` to keep the isolated test library. Test 300 seconds before releasing changes to the duration or memory handling.
