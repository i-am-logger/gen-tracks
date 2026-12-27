"""Private installer subprocess. All sources and destinations come from the embedded catalog."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
import tempfile
import time
import zipfile

# Only source files needed by the inference runners. Never fetch example music,
# training corpora, desktop applications, pretrained weights or extra git modules.
SOURCES = {
    "minimax": ("Comfy-Org/ComfyUI", "908b255d84823bcd8449ce149bdd1ef3706a6490"),
    "minimax-gguf": ("ServeurpersoCom/minimaxmusic.cpp", "9054773550ab25dd37fd80c1016b195abe966546"),
    "ggml": ("ggml-org/ggml", "9b044a1dabb929ba14444fab3fdff5ddebe067ee"),
    "ace-step": ("ACE-Music/ACE-Step-1.5", "2e59c9d00d62c86ddb3d3b779203a20663f001f7"),
    "ace-flash": ("ACE-Music/ACE-Music-V1-Flash", "9ceb015365da1b90dbeaab9e64f8e75ca6db1e83"),
}


def progress(stage, detail="", **values):
    print("GT:" + json.dumps(dict(stage=stage, detail=detail, **values)), flush=True)


def safe(path):
    # Nothing inside a managed source or download tree may redirect a write.
    if path.is_absolute() or ".." in path.parts:
        raise RuntimeError("Invalid installation path.")
    for entry in [path, *path.parents]:
        if entry.is_symlink():
            raise RuntimeError(f"Choose a clean model directory. Found a link at {entry}.")
    return path


def partial_file(path):
    part = safe(path.with_name(path.name + ".part"))
    # Both a resumed curl transfer and a copy from cache write to the existing
    # inode. Reject FIFOs, devices and hard links to somebody else's file.
    if part.exists():
        props = part.stat()
        if not stat.S_ISREG(props.st_mode) or props.st_nlink != 1:
            raise RuntimeError(f"Expected a private, regular download file at {part}.")
    return part


def run(args, *, cwd=None, data=None, timeout=2700):
    with tempfile.TemporaryFile() as errors:
        result = subprocess.run(args, cwd=cwd, input=data, stdin=subprocess.DEVNULL if data is None else None,
                                stdout=subprocess.PIPE, stderr=errors, timeout=timeout)
        if result.returncode:
            errors.seek(max(0, errors.tell() - 4096))
            error = errors.read() or result.stdout[-4096:]
            detail = re.sub(r"https?://\S+", "[source]", error.decode(errors="replace"))
            detail = " ".join(detail.split())[-520:]
            raise RuntimeError(f"{Path(args[0]).name} failed ({result.returncode}). {detail}")
        return result.stdout


def selected(family, name):
    if name.lower().endswith((".wav", ".mp3", ".flac", ".mp4", ".ogg", ".m4a", ".aac", ".opus", ".aiff", ".mid", ".midi")):
        return False
    if name.startswith(("LICENSE", "NOTICE", "COPYING")):
        return True
    if family == "minimax":
        return re.fullmatch(
            r"[^/]+\.(py|txt)|(comfy|comfy_extras|comfy_api|comfy_api_nodes|comfy_config|"
            r"comfy_execution|app|utils|middleware|api_server|protocol|comfyui_manager)/"
            r".*\.(py|json|txt|yaml|gz|model|tiktoken|jinja|ini)", name)
    if family.startswith("ace-"):
        if family == "ace-flash" and (
            name.startswith("src/web/") or name in (
                "docs/INSTALL.md", "skills/acemusic/references/cli.md", "src/desktop/launcher/ace-step.png",
                "src/desktop/launcher/yue-mark.svg", "src/desktop/launcher/licenses.js",
                "src/desktop/launcher/locale.js", "src/desktop/launcher/model-picker.css")
        ):
            return True
        if "/" not in name:
            return name in ("pyproject.toml", "uv.lock", "README.md", "Cargo.toml", "Cargo.lock")
        return name.startswith(("acemusic/", "src/crates/acemusic/") if family == "ace-flash"
                               else ("acestep/", "openrouter/"))
    if family == "minimax-gguf" and name.startswith("tests/"):
        return name.endswith((".txt", ".cpp", ".h"))
    return not name.startswith((".github/", "examples/", "tests/", "docs/", "assets/", "samples/"))


def checkout(family, dest):
    repo, rev = SOURCES[family]
    progress("runtime", repo)
    safe(dest).mkdir(parents=True, exist_ok=True)
    # Fetch immutable commit + tree first, then the approved blob IDs in a
    # single batch. Avoid trusting remotes, hooks or pathspecs on this machine.
    def git(*args, data=None):
        return run(["git", "-c", "core.hooksPath=/dev/null", "-c", "maintenance.auto=false",
                    "-c", "protocol.version=2", *args], cwd=dest, data=data, timeout=360)
    safe(dest / ".git")
    git("init", "-q")
    url = "https://github.com/" + repo + ".git"
    git("config", "remote.origin.url", url)
    git("fetch", "-q", "--depth=1", "--no-tags", "--filter=blob:none", "origin", rev)
    if git("rev-parse", "FETCH_HEAD").strip().decode() != rev:
        raise RuntimeError(f"Unexpected revision from {repo}.")
    blobs = {}
    for line in git("ls-tree", "-rz", rev).split(b"\0"):
        if not line:
            continue
        header, raw = line.split(b"\t", 1)
        mode, kind, oid = header.split()
        name = raw.decode()
        if mode not in (b"100644", b"100755") or kind != b"blob" or not selected(family, name):
            continue
        safe(dest / name)
        blobs[raw] = oid
    if not blobs:
        raise RuntimeError(f"No runtime files in {repo}.")
    git("-c", "fetch.negotiationAlgorithm=noop", "fetch", "-q", "--no-tags",
        "--no-write-fetch-head", "--no-auto-maintenance", "--recurse-submodules=no",
        "--no-filter", "--refetch", "--no-progress", "origin", "--stdin",
        data=b"\n".join(sorted(set(blobs.values()))) + b"\n")
    git("--literal-pathspecs", "checkout", "-q", rev, "--pathspec-from-file=-",
        "--pathspec-file-nul", data=b"\0".join(blobs) + b"\0")


def digest(path):
    value = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(4 << 20), b""):
            value.update(block)
    return value.hexdigest()


def download(url, path, size, sha256, completed, total, cached=None):
    safe(path).parent.mkdir(parents=True, exist_ok=True)
    part = partial_file(path)
    def show(stage, count):
        progress(stage, path.name, received=completed + min(count, size), total=total)
    if path.is_file() and path.stat().st_size == size:
        show("verify", size)
        if digest(path) == sha256:
            return
    if cached:
        show("verify", 0)
        candidate = Path(cached)
        # Cache locations are read-only. Invalid or stale candidates fall back
        # to the pinned source. A user-owned file is never hard-linked.
        try:
            usable = (candidate.is_file() and candidate.stat().st_size == size
                      and digest(candidate) == sha256)
        except OSError:
            usable = False
        if usable:
            show("copy", 0)
            with candidate.open("rb") as src, part.open("wb") as dst:
                shutil.copyfileobj(src, dst, 4 << 20)
            if part.stat().st_size == size and digest(part) == sha256:
                part.replace(path)
                show("copy", size)
                return
            part.unlink(missing_ok=True)
    for attempt in range(4):
        count = part.stat().st_size if part.exists() else 0
        if count > size:
            part.unlink()
            count = 0
        if count < size:
            show("weights", count)
            cmd = ["curl", "-q", "-fsSL", "--proto", "=https", "--proto-redir", "=https",
                   "--connect-timeout", "25", "--speed-time", "60", "--speed-limit", "2048",
                   "--max-filesize", str(size), "-C", "-", "-o", str(part), url]
            with subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL) as proc:
                while proc.poll() is None:
                    time.sleep(0.35)
                    if part.exists():
                        show("weights", part.stat().st_size)
            if proc.returncode:
                if proc.returncode in (33, 63):
                    part.unlink(missing_ok=True)
                if attempt < 3:
                    time.sleep(1 + attempt)
                    continue
                raise RuntimeError(f"Download failed for {path.name} (curl {proc.returncode}). "
                                   "Check the connection and retry to resume.")
        show("verify", size)
        if part.is_file() and part.stat().st_size == size and digest(part) == sha256:
            part.replace(path)
            return
        part.unlink(missing_ok=True)
        if attempt >= 1:
            raise RuntimeError(f"Size or SHA-256 mismatch for {path.name}. The download was discarded.")


def tweak(path, original, patched, edits):
    path = safe(Path(path))
    checksum = digest(path)
    if checksum == patched:
        return
    if checksum != original:
        raise RuntimeError(f"Unexpected runtime file {path}. Check the pinned source version.")
    data = path.read_text()
    for old, new in edits:
        data = data.replace(old, new)
    if hashlib.sha256(data.encode()).hexdigest() != patched:
        raise RuntimeError(f"Unable to configure {path}.")
    # Leave the upstream checkout intact until the patched copy verifies.
    with tempfile.NamedTemporaryFile(dir=path.parent, mode="w", delete=False) as tmp:
        tmp.write(data)
    os.replace(tmp.name, path)


def prepare_long_tracks():
    # Drop the prompt-only 1.16 GiB table before KV allocation. Offload completed
    # conditioning frames so the final stack is in system memory.
    prefill = "text_embeds = self.model.embed_tokens_prefill(text_ids, out_dtype=execution_dtype)"
    tweak("ui/comfy/ldm/minimax_music/ar.py",
          "fe0b74593ca0c742e28a57cced1887829a2f62b8322cbfdcd606e260016b0edc",
          "5f43bd40bba2219ec9d08c990dcf3943d3c3c84fdb31e397306f168a09c74845", [
              (prefill, prefill + '\n            self.model.embed_tokens_prefill.to("cpu")'
                                  + '\n            torch.cuda.empty_cache()'),
              ("pending_hidden.clone()", 'pending_hidden.to(device="cpu", copy=True)'),
          ])


def prepare_gguf():
    # Keep F16 for small contexts. For long tracks, use ggml's native cache
    # types and their actual tensor strides, including both guidance branches.
    tweak("mm/src/qwen3-lm.h",
          "9184ec614162efd5d710deaa35705a3f5f5268366a399e0a5c0ffa20ff16923c",
          "987652a919b23e6b03476fc1655ad945ccf964f419c3f6449251c928be913fb4", [
              ("m->n_kv_sets = n_sets;", """m->n_kv_sets = n_sets;
    const char *gt_cache = std::getenv("GEN_TRACKS_KV");
    auto cache_type = gt_cache && gt_cache[0] == '4' ? GGML_TYPE_Q4_0 :
                      gt_cache && gt_cache[0] == '8' ? GGML_TYPE_Q8_0 : GGML_TYPE_F16;"""),
              ("m->kv_ctx, GGML_TYPE_F16, D, S, Nkv, n_sets", "m->kv_ctx, cache_type, D, S, Nkv, n_sets"),
              ("s * D * S * Nkv * ggml_type_size(GGML_TYPE_F16)", "s * m->kv_k4[l]->nb[3]"),
              ("n_sets * L * 2 * D * S * Nkv * ggml_type_size(GGML_TYPE_F16)",
               "n_sets * L * 2 * m->kv_k4[0]->nb[3]"),
              ("size_t nb1 = (size_t) D * ggml_type_size(GGML_TYPE_F16);", "size_t nb1 = cache_k->nb[1];"),
              ("size_t nb2 = (size_t) D * c.max_seq_len * ggml_type_size(GGML_TYPE_F16);",
               "size_t nb2 = cache_k->nb[2];"),
          ])
    tweak("mm/src/pipeline.cpp",
          "70c85845edc776c8fc8a8cf28857ea530c5c5121e8065163841f6763eab16582",
          "1cefed302740d0fda93ba9dfc4f51c074a9fbb929a2b03045f2aabec589d0f1b", [
              ("#include <cstdio>", "#include <cstdio>\n#include <cstdlib>"),
              ("allowed.push_back(MM3_AUDIO_END);",
               'if (!std::getenv("GEN_TRACKS_FILL")) allowed.push_back(MM3_AUDIO_END);'),
          ])


def find_uv():
    candidate = shutil.which("uv")
    if candidate:
        return candidate
    if sys.platform != "linux" or os.uname().machine != "x86_64":
        raise RuntimeError("Install uv to manage Python on this architecture.")
    # Official PyPI wheel. Copy the one verified executable to the private
    # worker directory, never to a system location or a folder on PATH.
    size = 17871043
    wheel = safe(Path(".uv-0.13.12.whl"))
    url = ("https://files.pythonhosted.org/packages/a7/96/"
           "b45e5b4fe983d24d331b0466184ac7047d2498e666731606322408f5cf09/"
           "uv-0.13.12-py3-none-manylinux2014_x86_64.manylinux_2_17_x86_64.whl")
    download(url, wheel, size, "b474962e22ab0a1ee00921698763df427e944c166e27b0699c7f87db4dc80f7a", 0, size)
    exe = Path(__file__).resolve().with_name("uv")
    with zipfile.ZipFile(wheel) as archive:
        with archive.open("uv-0.13.12.data/scripts/uv") as src, exe.open("xb") as out:
            shutil.copyfileobj(src, out)
    exe.chmod(0o700)
    wheel.unlink()
    return str(exe)


def prepare_python(family, requirements):
    uv = find_uv()
    progress("dependencies", "Python · PyTorch")
    python = ".venv/bin/python"
    safe(Path(".venv"))
    if family == "minimax":
        if not os.path.isfile(python):
            run([uv, "--no-config", "venv", "--python", "3.13", ".venv"])
        run([uv, "--no-config", "pip", "install", "--python", python, "--only-binary",
             ":all:", "--require-hashes", "-r", "-"], data=requirements.encode())
    else:
        flash = family == "ace-flash"
        run([uv, "--no-config", "sync", "--frozen", "--no-dev", "--python",
             "3.13" if flash else "3.12", *(["--extra", "pytorch", "--extra", "vllm"] if flash else [])])
        if flash:
            progress("build", "ACE Music Flash")
            run(["cargo", "build", "--release", "--locked", "--jobs", "4", "--target-dir", "target"])
    return python


def compile_gguf():
    progress("build", "GGUF · CUDA")
    nvcc = Path(shutil.which("nvcc")).resolve()
    cap = run(["nvidia-smi", "--query-gpu=compute_cap", "--format=csv,noheader"]).decode().splitlines()[0]
    if not re.fullmatch(r"\d+\.\d+", cap.strip()):
        raise RuntimeError("Cannot determine CUDA compute capability.")
    run(["cmake", "-S", "mm", "-B", "build-mm", "-DCMAKE_BUILD_TYPE=Release",
         "-DGGML_CUDA=ON", f"-DCMAKE_CUDA_COMPILER={nvcc}",
         "-DCMAKE_CUDA_ARCHITECTURES=" + cap.strip().replace(".", "") + "-real",
         f"-DCUDAToolkit_ROOT={nvcc.parent.parent}", "-DGGML_CUDA_FA_ALL_QUANTS=OFF",
         "-DGGML_BUILD_EXAMPLES=OFF", "-DGGML_BUILD_TESTS=OFF", "-DGGML_CCACHE=OFF"])
    run(["cmake", "--build", "build-mm", "--target", "mm-synth", "-j", "5"], timeout=5400)


def setup_environment(extra_bins):
    # A caller may launch us inside an unrelated Git checkout or Python
    # project. Never redirect writes to the caller's index or environment.
    for key in ("GIT_DIR", "GIT_COMMON_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE",
                "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES",
                "GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS", "GIT_TEMPLATE_DIR",
                "VIRTUAL_ENV", "CONDA_PREFIX", "UV_PROJECT_ENVIRONMENT",
                "UV_PROJECT", "UV_WORKING_DIRECTORY", "UV_PYTHON", "UV_TARGET",
                "UV_PREFIX", "UV_SYSTEM_PYTHON", "UV_NO_SYNC"):
        os.environ.pop(key, None)
    if extra_bins:
        os.environ["PATH"] = os.pathsep.join([os.environ.get("PATH", os.defpath), *extra_bins])
    os.environ.update(GIT_TERMINAL_PROMPT="0", GIT_CONFIG_GLOBAL=os.devnull,
                      GIT_CONFIG_NOSYSTEM="1", UV_NO_PROGRESS="1", GIT_LFS_SKIP_SMUDGE="1")


def artwork_runtime(spec, allowance, weights_needed):
    """Verify the exact distribution, including the libraries loaded by sd-cli."""
    if sys.platform != "linux" or os.uname().machine != "x86_64":
        raise RuntimeError("The bundled artwork engine requires Linux x86-64.")
    folder = safe(Path("engine") / spec["version"])
    marker = safe(Path(".runtime-v1"))
    progress("checking", "stable-diffusion.cpp")

    def matches(path, expected):
        size, checksum = expected
        return path.is_file() and path.stat().st_size == size and digest(path) == checksum

    ready = all(matches(safe(folder / name), expected) for name, expected in spec["files"].items())
    if shutil.disk_usage(".").free < weights_needed + (0 if ready else allowance):
        raise RuntimeError("Free more space in the models directory before installing artwork.")
    if not ready:
        archive = safe(Path("engine") / (spec["version"] + ".zip"))
        download(spec["url"], archive, spec["size"], spec["sha256"], 0, spec["size"])
        # Never unpack arbitrary ZIP members or execute anything unverified.
        # Keep the old engine available until all replacement files pass.
        with tempfile.TemporaryDirectory(dir=archive.parent) as stage, zipfile.ZipFile(archive) as bundle:
            for name, expected in spec["files"].items():
                if Path(name).name != name or bundle.getinfo(name).file_size != expected[0]:
                    raise RuntimeError("Unexpected file in the artwork engine package.")
                dst = Path(stage) / name
                with bundle.open(name) as src, dst.open("xb") as out:
                    shutil.copyfileobj(src, out, 4 << 20)
                if not matches(dst, expected):
                    raise RuntimeError(f"Invalid artwork engine file: {name}.")
            folder.mkdir(exist_ok=True)
            for name in spec["files"]:
                (Path(stage) / name).replace(safe(folder / name))
        archive.unlink()
    binary = safe(folder / "sd-cli")
    if not os.access(binary, os.X_OK):
        if binary.stat().st_nlink != 1:
            raise RuntimeError("Expected a private artwork engine executable.")
        binary.chmod(0o700)
    os.environ["LD_LIBRARY_PATH"] = str(folder.absolute())
    nvidia = "/usr/share/vulkan/icd.d/nvidia_icd.json"
    if "VK_DRIVER_FILES" not in os.environ and Path(nvidia).is_file() and shutil.which("nvidia-smi"):
        os.environ["VK_DRIVER_FILES"] = nvidia
    devices = run([str(binary.absolute()), "--list-devices"], timeout=40)
    if not any(line.lower().startswith(b"vulkan0\t") for line in devices.splitlines()):
        raise RuntimeError("No Vulkan device found. Check the graphics driver and Vulkan loader.")
    with tempfile.NamedTemporaryFile(dir=".", mode="w", delete=False) as temp:
        temp.write(spec["sha256"])
    os.replace(temp.name, marker)


def speech_runtime(request):
    """Use separate environments because the engines require different Transformers."""
    model = request["id"]
    probes = {
        "kokoro": "from kokoro_onnx import Kokoro",
        "qwen": "from qwen_tts import Qwen3TTSModel",
        "chatterbox": "from chatterbox.tts_turbo import ChatterboxTurboTTS; import perth; assert callable(perth.PerthImplicitWatermarker)",
    }
    files = request["files"]
    total = sum(item[1] for item in files.values())
    need = sum(size for name, (_, size, _) in files.items()
               if not (Path("weights") / name).is_file())
    if shutil.disk_usage(".").free < need + request["runtimeBytes"]:
        raise RuntimeError("Make more space in the models folder and try again.")
    uv = find_uv()
    marker = safe(Path(".voice-v1"))
    marker.unlink(missing_ok=True)
    python = ".venv/bin/python"
    progress("dependencies", model)
    if not safe(Path(".venv")).is_dir() or not os.access(python, os.X_OK):
        run([uv, "--no-config", "venv", "--python", "3.12", ".venv"])
    args = [uv, "--no-config", "pip", "install", "--python", python, "--no-progress"]
    os.environ["UV_HTTP_TIMEOUT"] = "400"
    if model != "kokoro":
        args += ["--index", "https://download.pytorch.org/whl/cu124",
                 "--index-strategy", "unsafe-best-match"]
    run([*args, "-r", "-"], data=request["requirements"].encode())
    progress("checking", model)
    run([python, "-I", "-B", "-c", "import soundfile; " + probes[model]], timeout=180)
    received = 0
    for name, (url, size, sha) in files.items():
        download(url, safe(Path("weights") / name), size, sha, received, total)
        received += size
    with marker.open("x") as f:
        f.write(model)
    progress("checking", model, received=total, total=total)


def writer_gguf_engine(request):
    # Only needed on systems without a compatible local llama.cpp server.
    # The shared runtime ships as a single, hash-pinned Linux x86_64 archive.
    version = request["llamaVersion"]
    folder = safe(Path(version))
    archive = safe(Path(f"llama-{version}.tar.gz"))
    size = request["llamaBytes"]
    url = f"https://github.com/ggml-org/llama.cpp/releases/download/{version}/llama-{version}-bin-ubuntu-vulkan-x64.tar.gz"
    download(url, archive, size, request["llamaSha"], 0, size)
    with tempfile.TemporaryDirectory(dir=".") as tmp, tarfile.open(archive, "r:gz") as bundle:
        stage = Path(tmp)
        for member in bundle:
            path = Path(member.name)
            if not member.isfile() or path.parent != Path(f"llama-{version}"):
                continue
            name = path.name
            if name not in ("llama-server", "LICENSE", "libllama-server-impl.so", "libggml-vulkan.so") and not re.fullmatch(
                    r"lib(ggml(-base)?|llama(-common)?|mtmd)\.so\.1\.\d+\.\d+|libggml-cpu-[\w-]+\.so", name):
                continue
            # Account for the ELF soname without extracting archive symlinks.
            dest = stage / re.sub(r"\.so\.1\.\d+\.\d+$", ".so.1", name)
            with bundle.extractfile(member) as src, dest.open("xb") as dst:
                shutil.copyfileobj(src, dst, 4 << 20)
        binary = stage / "llama-server"
        binary.chmod(0o700)
        os.environ["LD_LIBRARY_PATH"] = str(stage.absolute())
        run([str(binary.absolute()), "--version"], timeout=40)
        if folder.exists():
            raise RuntimeError("The writer runtime folder is incomplete. Move it aside and try again.")
        stage.rename(folder)
    archive.unlink()


def writer_runtime(request):
    model = request["id"]
    size = request["size"]
    name = request["name"]
    path = safe(Path(name))
    need = 0 if request["reuse"] or (path.is_file() and path.stat().st_size == size) else size
    if request["engine"]:
        need += 1_600_000_000 if model == "neutrino-2" else 130_000_000
    if shutil.disk_usage(".").free < need:
        raise RuntimeError("Make more space in the models folder and try again.")
    if model == "neutrino-2":
        download(request["base"] + "LICENSE.md", Path("Fermion-LICENSE.md"), 6559,
                 "4262eb40b8a9ffd4d1fd6eb8eb60d029e65e7e130e3f2b60986e942373932537", 0, 6559)
        if request["engine"]:
            progress("dependencies", model)
            uv = find_uv()
            marker = safe(Path(".fermion"))
            marker.unlink(missing_ok=True)
            python = ".venv/bin/python"
            if not safe(Path(".venv")).is_dir() or not os.access(python, os.X_OK):
                run([uv, "--no-config", "venv", "--python", "3.12", ".venv"])
            run([uv, "--no-config", "pip", "install", "--python", python, "--only-binary", ":all:", "--require-hashes",
                 "--no-progress", "-r", "-"], data=request["requirements"].encode())
            run([python, "-I", "-B", "-c",
                 "from fermion._neutrino2.runtime import ColliderRuntime; from fermion._neutrino2.server import StreamParser"])
            with marker.open("x") as f:
                f.write(request["fermionVersion"])
    elif request["engine"]:
        writer_gguf_engine(request)
    if not request["reuse"]:
        download(request["base"] + name + "?download=true", path, size, request["sha256"], 0, size,
                 request.get("cached"))
    progress("checking", model, received=size, total=size)


def setup(request):
    os.umask(0o077)
    setup_environment(request["extraBins"])
    family = request["family"]
    if family == "writer":
        writer_runtime(request)
        return
    if family == "speech":
        speech_runtime(request)
        return
    if family != "artwork" and not run(["nvidia-smi", "--query-gpu=name", "--format=csv,noheader"], timeout=15).strip():
        raise RuntimeError("No NVIDIA GPU detected. Check the driver before installing.")
    model = request["id"]
    files = []
    for group in request["groups"]:
        base = "https://huggingface.co/{repo}/resolve/{rev}/".format(**group) + group.get("remote", "")
        for name, (size, sha256) in group["files"].items():
            path = safe(Path(group["prefix"]) / name)
            files.append((base + name + "?download=true", path, size, sha256))
    total = sum(f[2] for f in files)
    need = 0
    for _, path, size, _ in files:
        if not path.is_file() or path.stat().st_size != size:
            partial = partial_file(path)
            need += size - min(size, partial.stat().st_size if partial.is_file() else 0)
    if family == "artwork":
        artwork_runtime(request["imageEngine"], request["runtimeBytes"], need)
        completed = 0
        for url, path, size, sha256 in files:
            download(url, path, size, sha256, completed, total, request["cached"].get(str(path)))
            completed += size
        progress("checking", model, received=total, total=total)
        return
    marker = safe(Path(".runtime-v1"))
    runtime_ready = (marker.is_file() and marker.read_text() == SOURCES[family][1]
                     and os.access("build-mm/mm-synth" if family == "minimax-gguf"
                                   else ".venv/bin/python", os.X_OK))
    if family == "ace-flash":
        runtime_ready &= os.access("target/release/acemusic", os.X_OK)
    elif family == "ace-step":
        runtime_ready &= Path("acestep/inference.py").is_file()
    elif family == "minimax":
        runtime_ready &= (Path("ui/comfy_extras/nodes_minimax_music.py").is_file()
                          and Path("ui/comfy/ldm/minimax_music/ar.py").is_file())
    if family == "minimax-gguf":
        runtime_ready &= safe(Path(".cache-types-v1")).is_file()
    extra = 0 if runtime_ready else request["runtimeBytes"]
    if shutil.disk_usage(".").free < need + extra:
        raise RuntimeError(f"Free at least {(need+extra)/1e9:.1f} GB in the models directory.")
    if not runtime_ready:
        if family == "minimax-gguf":
            checkout(family, Path("mm"))
            checkout("ggml", Path("mm/ggml"))
            prepare_gguf()
            compile_gguf()
        else:
            checkout(family, Path("ui" if family == "minimax" else "."))
            prepare_python(family, request.get("requirements", ""))
        progress("checking", "Runtime")
        if family == "minimax":
            run([".venv/bin/python", "-I", "-B", "-c", request["probe"], "--probe"], timeout=160)
        elif family == "minimax-gguf":
            # This CLI prints usage on stderr and returns 1 without a request.
            probe = subprocess.run(["./build-mm/mm-synth"], stdin=subprocess.DEVNULL,
                                   capture_output=True, timeout=20)
            if probe.returncode != 1 or b"minimaxmusic.cpp" not in probe.stderr:
                raise RuntimeError("Could not start the GGUF runner. Check CUDA and its libraries.")
        elif family.startswith("ace-"):
            run([".venv/bin/python", "-I", "-B", "-c",
                 "import torch, " + ("acemusic" if family == "ace-flash" else "acestep.inference")
                 + "; assert torch.cuda.is_available(), 'Check the NVIDIA driver'"], timeout=160)
        if family == "minimax-gguf":
            safe(Path(".cache-types-v1")).write_text("1")
        marker.write_text(SOURCES[family][1])
    if family == "minimax":
        prepare_long_tracks()
    completed = 0
    for url, path, size, sha256 in files:
        download(url, path, size, sha256, completed, total, request["cached"].get(str(path)))
        completed += size
    if family == "ace-step":
        progress("checking", "ACE-Step")
        run([".venv/bin/python", "-I", "-B", "-c",
             "from acestep.model_downloader import _sync_model_code_files as sync\n"
             "import sys\nassert sync(sys.argv[1], 'checkpoints')", "acestep-v15-" + model])
    progress("checking", model, received=total, total=total)


def parent_stopped(signum, frame):
    # The Rust worker is a process group leader. This also stops nested build
    # tools when the CLI or desktop program goes away unexpectedly.
    signal.signal(signum, signal.SIG_IGN)
    if os.getpgrp() == os.getpid():
        os.killpg(os.getpid(), signum)
    raise SystemExit(1)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, parent_stopped)
    try:
        setup(json.load(sys.stdin))
        print('GT:{"done":true}', flush=True)
    except Exception as error:
        print("GT:" + json.dumps({"error": str(error)[:680]}), flush=True)
        sys.exit(1)
