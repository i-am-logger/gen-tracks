"""Offline checks for managed downloads. No system model paths or GPU are used."""
import contextlib
import hashlib
import io
import os
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest
import wave
import zipfile
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src/models"))
import setup as installer
from gguf import cache_type, check_audio, frame_budget


class Downloads(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.enterContext(contextlib.chdir(directory.name))
        self.enterContext(contextlib.redirect_stdout(io.StringIO()))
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

    def image_engine(self, device=True):
        executable = b'#!/bin/sh\n[ "$1" = "--list-devices" ] || exit 3\n'
        executable += b'printf "Vulkan0\\tTest device\\n"\n' if device else b'echo CPU\n'
        files = {"sd-cli": executable, "libengine.so": b"example"}
        with zipfile.ZipFile("origin", "w") as archive:
            for name, content in files.items():
                archive.writestr(name, content)
            archive.writestr("../outside", b"unexpected")
            archive.writestr("sd-server", b"unused")
        content = Path("origin").read_bytes()
        return dict(version="pinned", url="https://example.invalid/engine.zip",
                    size=len(content), sha256=hashlib.sha256(content).hexdigest(),
                    files={k: (len(v), hashlib.sha256(v).hexdigest()) for k, v in files.items()})

    def test_artwork_engine_verified_extraction_and_reuse(self):
        spec = self.image_engine()
        for _ in range(2):
            installer.artwork_runtime(spec, 4096, 0)
        self.assertEqual(Path(".runtime-v1").read_text(), spec["sha256"])
        self.assertEqual(Path("attempts").read_text().splitlines(), ["0"])
        root = Path("engine/pinned")
        self.assertEqual({p.name for p in root.iterdir()}, set(spec["files"]))
        self.assertTrue(os.access(root / "sd-cli", os.X_OK))
        self.assertFalse(Path("engine/outside").exists())
        self.assertFalse(Path("outside").exists())
        (root / "libengine.so").write_bytes(b"changed")
        installer.artwork_runtime(spec, 4096, 0)
        self.assertEqual((root / "libengine.so").read_bytes(), b"example")

    def test_reject_unverified_engine_and_unavailable_device(self):
        spec = self.image_engine(device=False)
        valid = spec["files"]["sd-cli"]
        spec["files"]["sd-cli"] = (valid[0], "0" * 64)
        with self.assertRaisesRegex(RuntimeError, "Invalid artwork"):
            installer.artwork_runtime(spec, 4096, 0)
        self.assertFalse(Path("engine/pinned/sd-cli").exists())
        spec["files"]["sd-cli"] = valid
        with self.assertRaisesRegex(RuntimeError, "No Vulkan device"):
            installer.artwork_runtime(spec, 4096, 0)
        self.assertFalse(Path(".runtime-v1").exists())
        runner = Path("engine/pinned/sd-cli")
        runner.unlink()
        runner.symlink_to(Path("origin").resolve())
        with self.assertRaisesRegex(RuntimeError, "link"):
            installer.artwork_runtime(spec, 4096, 0)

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
        self.assertTrue(installer.selected("minimax-gguf", "tests/CMakeLists.txt"))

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
        path = Path("out.wav")
        for value in (1, 0):
            with wave.open(str(path), "wb") as stream:
                stream.setparams((2, 2, 44100, 0, "NONE", ""))
                stream.writeframes(bytes([value, 0, value, 0])*44100)
            if value:
                self.assertEqual(check_audio(path, 1, True), 1)
                self.assertEqual(check_audio(path, 2, False), 1)
                with self.assertRaisesRegex(RuntimeError, "duration"):
                    check_audio(path, 2, True)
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
