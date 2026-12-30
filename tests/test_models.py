"""Offline checks for managed downloads. No system model paths or GPU are used."""
import contextlib
import hashlib
import io
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src/models"))
import setup as installer
from gguf import cache_type, check_audio, frame_budget, render_ace, render_stable, verify_weights


class Downloads(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.enterContext(contextlib.chdir(directory.name))
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))
        self.system_path = os.environ["PATH"]
        self.enterContext(patch.dict(os.environ, PATH=directory.name))
        self.content = b"fixture weights for a local test"
        self.digest = hashlib.sha256(self.content).hexdigest()
        self.path = Path("weights/audio.safetensors")
        self.path.parent.mkdir()
        self.part = self.path.with_suffix(".safetensors.part")
        Path("origin").write_bytes(self.content)
        curl = Path("curl")
        # Simulate a range-capable origin. Fail if the request permits HTTP.
        curl.write_text(f"""#!{sys.executable}
from pathlib import Path
import sys
args = sys.argv
assert args[1] == '-q'
assert args[args.index('--proto')+1] == '=https'
assert args[args.index('--proto-redir')+1] == '=https'
target=Path(args[args.index('-o')+1])
start=target.stat().st_size if target.exists() else 0
assert args[args.index('-C')+1] == '-'
with Path('attempts').open('a') as log:
    print(start,file=log)
with target.open('ab') as out:
    out.write(Path('origin').read_bytes()[start:])
""")
        curl.chmod(0o700)

    def fetch(self, cached=None):
        installer.download("https://example.invalid/fixture", self.path, len(self.content),
                           self.digest, 0, len(self.content), cached)

    def test_writer_setup_reuses_verified_files_and_repairs_corruption(self):
        request = dict(id="gemma-4-e4b", name="writer.gguf", size=len(self.content), engine=False,
                       reuse=False, base="https://example.invalid/", sha256=self.digest)
        output = Path(request["name"])
        output.write_bytes(b"x" * len(self.content))
        for _ in range(2):
            installer.writer_runtime(request)
            self.assertEqual(output.read_bytes(), self.content)
        self.assertEqual(Path("attempts").read_text().splitlines(), ["0"])
        installer.writer_runtime(dict(request, id="qwen3-4b", name="cover.gguf", reuse=True))
        self.assertFalse(Path("cover.gguf").exists())

    def test_writer_runtime_extracts_only_the_pinned_engine(self):
        with tarfile.open("origin", "w:gz") as tar:
            for name, content in {
                "llama-test/llama-server": b'#!/bin/sh\n[ "$1" = "--version" ]\n',
                "llama-test/libllama.so.1.2.3": b"library",
                "llama-test/libggml-vulkan.so": b"vulkan",
                "llama-test/llama-quantize": b"unexpected",
                "llama-test/../../llama-server": b"outside",
            }.items():
                info = tarfile.TarInfo(name)
                info.size = len(content)
                tar.addfile(info, io.BytesIO(content))
            link = tarfile.TarInfo("llama-test/libggml-cpu-x64.so")
            link.type = tarfile.SYMTYPE
            link.linkname = "../origin"
            tar.addfile(link)
        data = Path("origin").read_bytes()
        spec = dict(llamaVersion="test", llamaBytes=len(data), llamaSha=hashlib.sha256(data).hexdigest())
        installer.writer_gguf_engine(spec)
        root = Path("test")
        self.assertEqual({p.name for p in root.iterdir()}, {"llama-server", "libllama.so.1", "libggml-vulkan.so"})
        self.assertTrue(os.access(root / "llama-server", os.X_OK))
        self.assertFalse(Path("llama-server").exists())
        self.assertFalse(Path("llama-test.tar.gz").exists())

    def test_neutrino_uses_private_hashed_dependencies_and_read_only_cache(self):
        request = dict(id="neutrino-2", name="server.weights", size=len(self.content), engine=True,
                       reuse=False, base="https://example.invalid/", sha256=self.digest,
                       cached=str(Path("origin").absolute()), fermionVersion="version", requirements="pins")
        download = installer.download

        def local_fixture(url, path, *args):
            if path.name != "Fermion-LICENSE.md":
                return download(url, path, *args)
            self.assertTrue(url.endswith("LICENSE.md"))

        with patch.object(installer, "download", side_effect=local_fixture), \
             patch.object(installer, "find_uv", return_value="/usr/bin/uv"), \
             patch.object(installer, "run") as run:
            installer.writer_runtime(request)
            deps = run.call_args_list[1]
            self.assertIn("--require-hashes", deps.args[0])
            self.assertIn(".venv/bin/python", deps.args[0])
            self.assertEqual(deps.kwargs["data"], b"pins")
        self.assertEqual(Path(".fermion").read_text(), "version")
        self.assertFalse(Path("attempts").exists())
        self.assertEqual(Path("server.weights").read_bytes(), self.content)
        self.assertFalse(Path("server.weights").samefile("origin"))

    def test_bundled_engines_only_fetch_verified_weights(self):
        for family, prefix in [("artwork", "sd.cpp"), ("ace-gguf", "weights"), ("stable-audio", "weights")]:
            name = family + ".gguf"
            files = {name: [len(self.content), self.digest]}
            group = dict(repo="local/test", rev="test", prefix=prefix, files=files)
            req = dict(family=family, id=family, groups=[group], cached={}, extraBins=[], runtimeBytes=0)
            with patch.object(installer, "run", side_effect=AssertionError("unexpected installer")):
                installer.setup(req)
                installer.setup(req)
            self.assertEqual((Path(prefix) / name).read_bytes(), self.content)
            self.assertFalse(Path("engine").exists())
            self.assertFalse(Path(".runtime-v1").exists())
            files[name][1] = "0" * 64
            with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
                installer.setup(req)
            self.assertEqual((Path(prefix) / name).read_bytes(), self.content)

    def test_stem_setup_resumes_verifies_and_reuses_only_the_checkpoint(self):
        name = "hdemucs_high_trained.pt"
        req = dict(family="htdemucs", file=name, size=len(self.content),
                   sha256=self.digest, extraBins=[])
        Path(name + ".part").write_bytes(self.content[:7])
        modules = {"torch": SimpleNamespace(), "numpy": SimpleNamespace(),
                   "torchaudio.models": SimpleNamespace(hdemucs_high=object())}
        with patch.dict(sys.modules, dict(modules, torch=None)):
            with self.assertRaises(ImportError):
                installer.setup(req)
        self.assertFalse(Path("attempts").exists())
        with patch.dict(sys.modules, modules), patch.object(installer, "download", wraps=installer.download) as fetch:
            installer.setup(req)
            self.assertEqual(fetch.call_args.args[0], "https://download.pytorch.org/torchaudio/models/" + name)
            installer.setup(req)
            self.assertEqual(Path("attempts").read_text().splitlines(), ["7"])
            self.assertFalse(Path(name + ".part").exists())
            self.assertEqual(Path(name).read_bytes(), self.content)
            with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
                installer.setup(dict(req, sha256="0" * 64))
            self.assertEqual(Path(name).read_bytes(), self.content)

    def test_private_stem_runtime_requires_hashes_and_a_successful_import(self):
        req = dict(family="htdemucs-runtime", extraBins=[], runtimeBytes=0,
                   requirements="torch==2.6.0+cpu --hash=sha256:" + "0"*64 + "\n")
        marker = Path(".demucs-cpu-v1")
        with patch.object(installer, "find_uv", return_value="uv"), patch.object(installer, "run") as run:
            installer.setup(req)
            self.assertEqual(marker.read_text(), "htdemucs")
            pip = run.call_args_list[1]
            self.assertIn("--require-hashes", pip.args[0])
            self.assertIn("https://download.pytorch.org/whl/cpu", pip.args[0])
            self.assertEqual(pip.kwargs["data"], req["requirements"].encode())
            self.assertIn("hdemucs_high", run.call_args.args[0][-1])
            run.side_effect = [None, None, RuntimeError("import failed")]
            with self.assertRaisesRegex(RuntimeError, "import failed"):
                installer.setup(req)
            self.assertFalse(marker.exists())

    def test_speech_cpu_keeps_pinned_versions_and_reuses_only_valid_content(self):
        req = dict(family="speech", id="qwen", extraBins=[], cpu=True, runtimeBytes=0,
                   requirements="nvidia-cudnn-cu12==9.1.0.70\ntorch==2.6.0+cu124\n"
                                "torchaudio==2.6.0+cu124\ntriton==3.2.0\nqwen-tts==0.1.1\n",
                   files={"voice": ["https://example.invalid/file", len(self.content), self.digest]},
                   cached={"voice": str(Path("origin").resolve())})
        with patch.object(installer, "find_uv", return_value="uv"), patch.object(installer, "run") as run:
            installer.setup(req)
            pip = run.call_args_list[1]
            self.assertIn("https://download.pytorch.org/whl/cpu", pip.args[0])
            self.assertEqual(pip.kwargs["data"], b"torch==2.6.0+cpu\ntorchaudio==2.6.0+cpu\nqwen-tts==0.1.1\n")
            self.assertTrue(Path(".cpu-only").exists())
            self.assertFalse(Path("attempts").exists())
            self.assertEqual(Path(".voice-v1").read_text(), "qwen")
            self.assertEqual(Path("weights/voice").read_bytes(), self.content)
            self.assertFalse(Path("weights/voice").samefile("origin"))
            run.reset_mock()
            installer.setup(dict(req, cpu=False))
            pip = run.call_args_list[1]
            self.assertIn("https://download.pytorch.org/whl/cu124", pip.args[0])
            self.assertEqual(pip.kwargs["data"], req["requirements"].encode())
            self.assertFalse(Path(".cpu-only").exists())
            req["files"]["voice"][2] = "0" * 64
            with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
                installer.setup(req)
            self.assertFalse(Path(".voice-v1").exists())

    def test_native_ace_runs_only_the_selected_verified_files(self):
        names = ["encoder.gguf", "turbo.gguf", "decoder.gguf", "vae.gguf"]
        files = {name: [len(self.content), self.digest] for name in names}
        for name in [*names, "other.gguf"]:
            (Path("weights") / name).write_bytes(self.content)
        stamp = Path(".ready")
        stamp.touch()
        verify_weights(files, stamp, shared=True)
        runner = Path("worker.py").resolve()
        runner.write_text("""import json, os, sys, subprocess
from pathlib import Path
assert {p.name for p in Path("models").iterdir()} == {"encoder.gguf","turbo.gguf","decoder.gguf","vae.gguf"}
assert sys.argv[sys.argv.index("--device")+1] == "CPU" and os.environ["GGML_DISABLE_VULKAN"] == "1"
request=Path(sys.argv[sys.argv.index("--request")+1])
data=json.loads(request.read_text())
assert data["output_format"] == "wav32"
if sys.argv[1]=="--ace-lm":
    assert request.name=="take.json"
    Path("take0.json").write_text(json.dumps(dict(data, audio_codes="1", bpm=90)))
else:
    assert sys.argv[1]=="--ace-synth"
    assert ("audio_codes" in data)==(request.name=="take0.json")
    path=request.with_name(request.stem+"0.wav")
    subprocess.run(["ffmpeg","-nostdin","-loglevel","error","-f","lavfi","-i",
                    "sine=frequency=317:sample_rate=48000:duration=1","-ac","2","-c:a","pcm_f32le",path],check=True)
""")
        os.environ["PATH"] = self.system_path
        runtime = dict(files=files, device={"id":"CPU"},runner=[sys.executable, str(runner)])
        for thinking in (False,True):
            parent = Path(str(thinking)).absolute()
            parent.mkdir()
            dest = parent / "result.flac"
            job = dict(params={"duration":1, "output_format":"wav32"}, thinking=thinking, normalize=True, output=str(dest))
            with patch("gguf.emit") as emit:
                render_ace(job, runtime)
            self.assertTrue(dest.is_file())
            probe = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "a:0",
                                             "-show_entries", "stream=bits_per_raw_sample", "-of", "csv=p=0", dest])
            self.assertEqual(probe.strip(), b"24")
            samples = subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-i", dest, "-f", "s24le", "-"])
            self.assertEqual(len(samples), 48000*2*3)
            self.assertGreater(len(set(samples[::3])), 32)
            self.assertEqual(emit.call_args.kwargs["value"]["bpm"], 90 if thinking else None)

    def test_stable_audio_passes_only_verified_files_and_requires_the_selected_backend(self):
        names = ["text-vocab.gguf", "text-encoder-f32.gguf", "music-conditioner-f32.gguf",
                 "music-dit-f16.gguf", "music-same-f16.gguf"]
        files = {name: [len(self.content), self.digest] for name in reversed(names)}
        for name in [*names, "other-dit-f16.gguf"]:
            (Path("weights") / name).write_bytes(self.content)
        stamp = Path(".ready")
        stamp.touch()
        verify_weights(files, stamp, shared=True)
        runner = Path("worker.py").resolve()
        runner.write_text("""import os, sys, subprocess
from pathlib import Path
assert sys.argv[1] == "--sa3" and sys.argv[3:6] == ["1", "0", "8"]
assert Path("prompt.txt").read_text(encoding="utf-8") == "124 BPM, instrumental"
assert sys.argv[6:] == [str(Path.cwd().parent / "weights" / f) for f in %r]
print("[sa3] backend: CPU (test)", file=sys.stderr, flush=True)
assert os.environ["GGML_DISABLE_VULKAN"] == "1"
subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-f", "lavfi", "-i",
                "sine=frequency=317:sample_rate=44100:duration=1", "-ac", "2", "-f", "f32le", "take.f32"],
               check=True)
""" % names)
        os.environ["PATH"] = self.system_path
        runtime = dict(files=files, device={"id": "CPU"}, runner=[sys.executable, str(runner)])
        for device in ("CPU", "Vulkan0"):
            parent = Path(device).absolute()
            parent.mkdir()
            dest = parent / "result.flac"
            job = dict(params=dict(caption="124 BPM, instrumental", duration=1, seed=0, steps=8),
                       normalize=True, output=str(dest))
            runtime["device"]["id"] = device
            if device != "CPU":
                with self.assertRaisesRegex(RuntimeError, "Vulkan0"):
                    render_stable(job, runtime)
                self.assertFalse(dest.exists())
                continue
            render_stable(job, runtime)
            pcm = subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-i", dest, "-f", "s24le", "-"])
            self.assertEqual(len(pcm), 44100 * 6)
            self.assertGreater(len(set(pcm[::3])), 32)

    def test_resume_and_reuse(self):
        self.part.write_bytes(self.content[:7])
        self.fetch()
        self.fetch()
        self.assertEqual(Path("attempts").read_text().splitlines(), ["7"])
        self.assertEqual(self.path.read_bytes(), self.content)
        self.assertFalse(self.part.exists())

    def test_corrupt_partial_is_discarded_and_retried(self):
        self.part.write_bytes(b"bad")
        self.fetch()
        self.assertEqual(Path("attempts").read_text().splitlines(), ["3", "0"])
        self.assertEqual(self.path.read_bytes(), self.content)

    def test_bad_response_cannot_replace_the_destination(self):
        Path("origin").write_bytes(b"!" * len(self.content))
        self.path.write_bytes(b"keep the original")
        with self.assertRaisesRegex(RuntimeError, "SHA-256"):
            self.fetch()
        self.assertFalse(self.part.exists())
        self.assertEqual(self.path.read_bytes(), b"keep the original")

    def test_reuse_is_a_verified_independent_copy(self):
        self.fetch("origin")
        self.assertFalse(Path("attempts").exists())
        self.assertEqual(self.path.read_bytes(), self.content)
        self.path.write_bytes(b"short")
        self.assertEqual(Path("origin").read_bytes(), self.content)
        cached = Path("bad-cache")
        cached.write_bytes(b"?" * len(self.content))
        self.fetch(cached)
        self.assertTrue(Path("attempts").exists())
        self.assertEqual(self.path.read_bytes(), self.content)
        self.assertEqual(cached.read_bytes(), b"?" * len(self.content))

    def test_links_and_out_of_tree_paths_are_rejected(self):
        self.part.symlink_to(Path("origin").resolve())
        with self.assertRaises(RuntimeError):
            self.fetch()
        self.assertEqual(Path("origin").read_bytes(), self.content)
        for path in (Path("/tmp/unsafe"), Path("../other/asset")):
            with self.assertRaises(RuntimeError):
                installer.safe(path)

    def test_hard_link_or_named_pipe_cannot_receive_a_download(self):
        self.part.hardlink_to("origin")
        with self.assertRaisesRegex(RuntimeError, "regular download"):
            self.fetch("origin")
        self.assertEqual(Path("origin").read_bytes(), self.content)
        self.part.unlink()
        os.mkfifo(self.part)
        with self.assertRaisesRegex(RuntimeError, "regular download"):
            self.fetch()
        self.assertFalse(Path("attempts").exists())

    def test_caller_environment_does_not_redirect_setup(self):
        with patch.dict(os.environ, UV_PROJECT_ENVIRONMENT="/other/project", GIT_WORK_TREE="/other/repo",
                        VIRTUAL_ENV="/my/venv", GIT_INDEX_FILE="/my/index"):
            installer.setup_environment(["/extra/toolchain"])
            for key in ("GIT_INDEX_FILE", "GIT_WORK_TREE", "UV_PROJECT_ENVIRONMENT", "VIRTUAL_ENV"):
                self.assertNotIn(key, os.environ)
            self.assertTrue(os.environ["PATH"].endswith(":/extra/toolchain"))

    def test_runtime_checkout_excludes_media(self):
        for family in installer.SOURCES:
            for path in ("example.mp3", "assets/sample.wav", "tests/audio.flac",
                         "src/web/example.ogg", "acemusic/intro.MID", "acestep/test.opus"):
                self.assertFalse(installer.selected(family, path))
        self.assertTrue(installer.selected("ace-flash", "src/web/logo.jpg"))
        self.assertNotIn("minimax-gguf", installer.SOURCES)

    def test_gguf_setup_only_downloads_verified_weights(self):
        files = {"music.gguf": [len(self.content), self.digest]}
        group = dict(repo="local/test", rev="fake", prefix="weights", files=files)
        request = dict(family="minimax-gguf", id="minimax-gguf", groups=[group],
                       cached={}, extraBins=[], runtimeBytes=0)
        stamp = Path(".ready-minimax-gguf-v1")
        stamp.write_text("minimax-gguf\n")
        with patch.object(installer, "run", side_effect=AssertionError("unexpected build")), \
             patch.object(installer, "checkout", side_effect=AssertionError("unexpected checkout")):
            installer.setup(request)
            prepared = verify_weights(files, stamp)
            verify_weights(files, stamp, prepared)
            installer.setup(request)
            self.assertEqual(Path("attempts").read_text().splitlines(), ["0"])
            model = Path("weights/music.gguf")
            old = model.stat()
            model.write_bytes(b"x" * len(self.content))
            os.utime(model, ns=(old.st_atime_ns, old.st_mtime_ns))
            with self.assertRaisesRegex(RuntimeError, "SHA-256 mismatch"):
                verify_weights(files, stamp, prepared)
            self.assertEqual(stamp.read_bytes(), b"")
            installer.setup(request)
            verify_weights(files, stamp)
            self.assertEqual(Path("attempts").read_text().splitlines(), ["0", "0"])
        Path("weights/other.gguf").write_bytes(self.content)
        with self.assertRaisesRegex(RuntimeError, "Unexpected GGUF"):
            verify_weights(files, stamp)
        Path("weights/other.gguf").unlink()
        model.unlink()
        model.symlink_to("../origin")
        with self.assertRaisesRegex(RuntimeError, "incomplete"):
            verify_weights(files, stamp)

    def test_fill_covers_every_duration_without_padding(self):
        for seconds in range(10, 301):
            self.assertEqual(frame_budget(seconds, False), seconds * 25)
            frames = frame_budget(seconds, True)
            windows = [min(200, frames - offset) for offset in range(0, frames-100, 100)]
            # Pinned native decoder truncates each latent track to whole hops.
            hops = sum(length * 1764 // 512 for length in windows) - (len(windows)-1) * 344
            self.assertGreaterEqual(hops * 512, seconds * 44100)
            self.assertLessEqual(frames, 7500)

    def test_invalid_or_short_audio_cannot_pass_silently(self):
        os.environ["PATH"] = self.system_path
        path = Path("out.wav")
        for signal in ("sine=frequency=440:sample_rate=44100", "anullsrc=r=44100"):
            subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-y", "-f", "lavfi", "-i", signal,
                            "-t", "1", "-ac", "2", "-c:a", "pcm_f32le", path], check=True)
            if signal.startswith("sine"):
                self.assertLess(check_audio(path, 1, True), 0)
                self.assertEqual(check_audio(path, 2, False), check_audio(path, 1, True))
                with self.assertRaisesRegex(RuntimeError, "duration"):
                    check_audio(path, 2, True)
                with self.assertRaisesRegex(RuntimeError, "48000"):
                    check_audio(path, 1, True, 48000)
            else:
                with self.assertRaisesRegex(RuntimeError, "silence"):
                    check_audio(path, 1, False)

    def test_gguf_cache_tracks_context_and_available_vram(self):
        self.assertEqual(cache_type(512, 7700), "16")
        self.assertEqual(cache_type(3750, 7700), "8")
        self.assertEqual(cache_type(8000, 7700), "4")
        self.assertEqual(cache_type(8000, 16000), "16")


if __name__ == "__main__":
    unittest.main()
