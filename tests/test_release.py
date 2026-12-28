"""Release and removal checks use a temporary key, a dummy app and no network."""
import contextlib
import io
import json
import os
from pathlib import Path
from types import SimpleNamespace
import subprocess as sp
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import release
import setup


class ReleaseTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.prefix = self.root / 'profile/.local'
        self.dist = self.root / 'release'
        self.app = self.root / 'studio'
        self.version = release.tomllib.loads((setup.ROOT / 'Cargo.toml').read_text())['package']['version']
        self.commit = 'a' * 40
        self.tag = f'v{self.version}-build.51'
        self.app.write_text('#!/bin/sh\nif test "$1" = --version; then\n'
                            f'  echo "gen-tracks {self.version}"\nelse\n'
                            f"  echo '{{\"version\":\"{self.version}\",\"build\":51}}'\nfi\n")
        self.app.chmod(0o755)
        release.prepare(self.app, self.dist, 51, self.commit)
        key = sp.check_output(['openssl', 'genpkey', '-algorithm', 'ED25519'])
        self.pub = self.root / 'test.pub'
        sp.run(['openssl', 'pkey', '-pubout', '-out', self.pub], input=key, check=True)
        sp.run(['openssl', 'pkeyutl', '-sign', '-rawin', '-inkey', '/dev/stdin',
                '-in', self.dist / 'release.json', '-out', self.dist / 'release.sig'], input=key, check=True)

    def test_verified_install_and_uninstall_preserve_personal_files(self):
        library = self.prefix / 'share/gen-tracks/library.sqlite3'
        keep = [library, self.prefix / 'bin/other', self.root / 'profile/Music/Gen Tracks/song.flac',
                self.root / 'profile/Models/keep', self.prefix / 'share/applications/other.desktop']
        for path in keep:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('untouched')
        with setup.idle(self.prefix):
            setup.install(self.prefix, self.dist, self.pub)
        binary = self.prefix / setup.EXE
        self.assertEqual(binary.read_bytes(), self.app.read_bytes())
        self.assertTrue(os.access(binary, os.X_OK))
        for path in setup.FILES:
            self.assertTrue((self.prefix / path).is_file())
        with setup.idle(self.prefix):
            with self.assertRaises(RuntimeError), setup.idle(self.prefix):
                self.fail('installer accepted concurrent activity')
            setup.remove(self.prefix)
        self.assertFalse(binary.exists())
        self.assertTrue(all(not (self.prefix / f).exists() for f in setup.FILES))
        self.assertTrue(all(p.read_text() == 'untouched' for p in keep))

    def test_corruption_and_wrong_key_keep_existing_program(self):
        installed = self.prefix / setup.EXE
        installed.parent.mkdir(parents=True)
        installed.write_text('current')
        with self.assertRaises(ValueError):
            setup.verify(self.dist)
        for name in ['release.json', 'release.sig', setup.ASSET]:
            path = self.dist / name
            old = path.read_bytes()
            path.write_bytes(bytes([old[0] ^ 1]) + old[1:])
            with self.assertRaises(ValueError):
                setup.install(self.prefix, self.dist, self.pub)
            path.write_bytes(old)
            self.assertEqual(installed.read_text(), 'current')

    def test_public_install_pins_one_build_without_github_cli(self):
        dst = self.root / 'download'
        dst.mkdir()
        urls = []

        def fetch(argv, **options):
            self.assertEqual(argv[:4], ['curl', '-q', '--proto', '=https'])
            target = argv[argv.index('--output') + 1]
            data = (self.dist / target.name).read_bytes()
            self.assertLessEqual(len(data), int(argv[argv.index('--max-filesize') + 1]))
            target.write_bytes(data)
            urls.append(argv[-1])
            return sp.CompletedProcess(argv, 0, '200')

        with patch.object(setup.sp, 'run', fetch), patch.object(setup.shutil, 'which', return_value=None):
            setup.download(dst)
        base = 'https://github.com/marcho78/gen-tracks/releases'
        self.assertEqual(urls, [f'{base}/latest/download/release.json',
                                f'{base}/download/{self.tag}/release.sig',
                                f'{base}/download/{self.tag}/{setup.ASSET}'])
        self.assertEqual(setup.verify(dst, self.pub)[0]['tag'], self.tag)

    def test_redirect_body_can_exceed_signature_size_but_the_signature_cannot(self):
        dst = self.root / 'download'
        dst.mkdir()
        sig = (self.dist / 'release.sig').read_bytes()
        route = f'download/{self.tag}'

        def redirect(argv, **options):
            # curl checks the Content-Length of the 302 before following it.
            limit = int(argv[argv.index('--max-filesize') + 1])
            if limit < 512:
                return sp.CompletedProcess(argv, 63, '302')
            argv[argv.index('--output') + 1].write_bytes(body)
            return sp.CompletedProcess(argv, 0, '200')

        with patch.object(setup.sp, 'run', redirect):
            body = sig
            self.assertTrue(setup.public_asset(dst, route, 'release.sig', 64))
            body = sig + b'x'
            with self.assertRaisesRegex(ValueError, 'size limit'):
                setup.public_asset(dst, route, 'release.sig', 64)

    def test_private_access_and_network_errors_are_distinct(self):
        dst = self.root / 'download'
        dst.mkdir()
        unavailable = sp.CompletedProcess([], 22, '404')
        with patch.object(setup.sp, 'run', return_value=unavailable), \
                patch.object(setup.shutil, 'which', return_value=None):
            with self.assertRaisesRegex(RuntimeError, 'No public release'):
                setup.download(dst)
        with patch.object(setup.sp, 'run', side_effect=[unavailable, sp.CompletedProcess([], 0)]) as fetch, \
                patch.object(setup.shutil, 'which', return_value='/usr/bin/gh'):
            setup.download(dst)
            self.assertEqual(fetch.call_args.args[0][:3], ['gh', 'release', 'download'])
            self.assertEqual(fetch.call_args.kwargs['env']['GH_PROMPT_DISABLED'], '1')
        with patch.object(setup.sp, 'run', return_value=sp.CompletedProcess([], 28, '000')) as fetch:
            with self.assertRaisesRegex(RuntimeError, 'Could not download'):
                setup.download(dst)
            self.assertEqual(fetch.call_count, 1)
        (dst / 'release.json').write_text('{"tag":"../elsewhere"}')
        with patch.object(setup, 'public_asset', return_value=True) as fetch:
            with self.assertRaisesRegex(ValueError, 'Invalid release tag'):
                setup.download(dst)
            self.assertEqual(fetch.call_count, 1)

    def test_agent_install_verify_uninstall_and_failure(self):
        def invoke(*args):
            stream = io.StringIO()
            with patch.object(sys, 'argv', ['setup.py', '--json', *args]), \
                    patch.object(setup.os, 'geteuid', return_value=1000), \
                    patch.object(setup.os, 'uname', return_value=SimpleNamespace(machine='x86_64')), \
                    patch.object(setup.Path, 'home', return_value=self.prefix.parent), \
                    contextlib.redirect_stdout(stream):
                status = setup.main()
            result = json.loads(stream.getvalue())
            self.assertEqual(result['ok'], status == 0)
            return result

        verify = setup.verify
        with patch.object(setup, 'verify', lambda path, *args: verify(path, self.pub)):
            self.assertFalse(invoke('--verify', str(self.root))['ok'])
            self.assertEqual(invoke('--verify', str(self.dist))['tag'], self.tag)
            self.assertFalse((self.prefix / setup.EXE).exists())
            result = invoke('--from-dir', str(self.dist))
            self.assertEqual(result['path'], str(self.prefix / setup.EXE))
            self.assertEqual(result['tag'], self.tag)
            self.assertTrue((self.prefix / setup.EXE).exists())
            self.assertTrue(invoke('--uninstall')['data_kept'])
            self.assertFalse((self.prefix / setup.EXE).exists())
            self.assertTrue(invoke('--uninstall')['ok'])

    def test_publication_is_gated_and_does_not_rollback_a_faster_build(self):
        with patch.dict(os.environ, GITHUB_REPOSITORY=setup.REPO, GITHUB_REF='refs/pull/3/merge'):
            with self.assertRaises(ValueError):
                release.publish(self.dist, 51, self.commit)
        with self.assertRaises(ValueError):
            release.prepare(self.app, self.dist, 53, self.commit)
        newer = {'tagName': f'v{self.version}-build.52', 'isDraft': False,
                 'isLatest': True, 'isPrerelease': False}
        calls = []

        def mock_gh(*args):
            calls.append(args)
            if args[1] == 'list':
                return json.dumps([newer])
            return ''

        with patch.dict(os.environ, GITHUB_REPOSITORY=setup.REPO, GITHUB_REF='refs/heads/main'), \
                patch.object(release, 'gh', mock_gh), \
                patch.object(release, 'verify', lambda d: setup.verify(d, self.pub)):
            release.publish(self.dist, 51, self.commit)
        self.assertEqual([args[1] for args in calls], ['list', 'create', 'upload', 'edit', 'list'])
        self.assertIn('--draft', calls[1])
        self.assertIn('--latest=false', calls[3])


if __name__ == '__main__':
    with contextlib.redirect_stdout(io.StringIO()):
        unittest.main()
