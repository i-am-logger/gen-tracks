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
        self.key = sp.check_output(['openssl', 'genpkey', '-algorithm', 'ED25519'])
        self.pub = self.root / 'test.pub'
        sp.run(['openssl', 'pkey', '-pubout', '-out', self.pub], input=self.key, check=True)
        self.prepare('stable')

    def prepare(self, channel):
        self.tag = (f'v{self.version}-beta.51+gaaaaaaa' if channel == 'beta'
                    else f'v{self.version}-build.51')
        display = self.tag[1:] if channel == 'beta' else self.version
        status = {'version': self.version, 'build': 51, 'commit': self.commit,
                  'installedChannel': channel, 'installedTag': self.tag}
        self.app.write_text('#!/bin/sh\nif test "$1" = --version; then\n'
                            f'  echo "gen-tracks {display}"\nelse\n'
                            f"  echo '{json.dumps(status)}'\nfi\n")
        self.app.chmod(0o755)
        release.prepare(self.app, self.dist, 51, self.commit, channel)
        self.sign()

    def sign(self):
        sp.run(['openssl', 'pkeyutl', '-sign', '-rawin', '-inkey', '/dev/stdin',
                '-in', self.dist / 'release.json', '-out', self.dist / 'release.sig'], input=self.key, check=True)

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
            self.assertEqual(result['channel'], 'stable')
            self.assertTrue((self.prefix / setup.EXE).exists())
            self.prepare('beta')
            self.assertFalse(invoke('--from-dir', str(self.dist))['ok'])
            result = invoke('--channel', 'beta', '--from-dir', str(self.dist))
            self.assertEqual(result['channel'], 'beta')
            self.assertEqual(result['installedChannel'], 'beta')
            self.assertEqual(result['tag'], self.tag)
            self.assertTrue(invoke('--uninstall')['data_kept'])
            self.assertFalse((self.prefix / setup.EXE).exists())
            self.assertTrue(invoke('--uninstall')['ok'])

    def test_beta_installer_requires_opt_in_and_keeps_manual_mode(self):
        self.prepare('beta')
        prefs = self.prefix / 'state/gen-tracks/updates'
        with setup.idle(self.prefix):
            (prefs / 'disabled').touch()
            with self.assertRaisesRegex(ValueError, 'opt in'):
                setup.install(self.prefix, self.dist, self.pub)
            with self.assertRaisesRegex(ValueError, 'requested tag'):
                setup.install(self.prefix, self.dist, self.pub, channel='beta', expected='other')
            self.assertFalse((self.prefix / setup.EXE).exists())
            setup.install(self.prefix, self.dist, self.pub, channel='beta')
        self.assertEqual((prefs / 'channel').read_text(), 'beta\n')
        self.assertTrue((prefs / 'disabled').exists())
        version = sp.check_output([self.prefix / setup.EXE, '--version'], text=True).strip()
        self.assertEqual(version, f'gen-tracks {self.tag[1:]}')
        self.prepare('stable')
        # Older releases did not have the channel field.
        path = self.dist / 'release.json'
        meta = json.loads(path.read_text())
        del meta['channel']
        path.write_text(json.dumps(meta))
        self.sign()
        with setup.idle(self.prefix):
            (prefs / 'pending').mkdir()
            setup.install(self.prefix, self.dist, self.pub)
        self.assertFalse((prefs / 'pending').exists())
        self.assertEqual((prefs / 'channel').read_text(), 'stable\n')
        self.assertTrue((prefs / 'disabled').exists())

    def test_beta_download_filters_drafts_and_pins_the_encoded_tag(self):
        self.prepare('beta')
        dst = self.root / 'beta'
        dst.mkdir()
        entries = [
            {'tag_name': f'v{self.version}-beta.99+gffffff0', 'prerelease': True, 'draft': True},
            {'tag_name': f'v{self.version}-beta.69+gabcdef0', 'prerelease': False, 'draft': False},
            {'tag_name': f'v{self.version}-alpha.98+g1234567', 'prerelease': True, 'draft': False},
            {'tag_name': f'v{self.version}-build.9', 'prerelease': False, 'draft': False},
            {'tag_name': self.tag, 'prerelease': True, 'draft': False},
            {'tag_name': f'v{self.version}-beta.9+gfffffff', 'prerelease': True, 'draft': False},
        ]
        urls = []

        def fetch(argv, **options):
            target = argv[argv.index('--output') + 1]
            urls.append(argv[-1])
            if target.name == 'releases.json':
                target.write_text(json.dumps(entries))
            else:
                target.write_bytes((self.dist / target.name).read_bytes())
            return sp.CompletedProcess(argv, 0, '200')

        with patch.object(setup.sp, 'run', fetch):
            self.assertEqual(setup.download(dst, 'beta'), self.tag)
            self.assertIn('releases?per_page=50', urls[0])
            self.assertEqual(len(urls), 4)
            for url in urls[1:]:
                self.assertIn(f'/download/v{self.version}-beta.51%2Bgaaaaaaa/', url)
            entries.append({'tag_name': f'v{self.version}-build.52', 'prerelease': False, 'draft': False})
            self.assertEqual(setup.beta_candidate(dst)[0], f'v{self.version}-build.52')
        self.assertEqual(setup.verify(dst, self.pub)[0]['tag'], self.tag)

    def test_private_beta_download_uses_the_exact_tag(self):
        self.prepare('beta')
        dst = self.root / 'private'
        dst.mkdir()
        entries = [{'tag_name': self.tag, 'draft': False, 'prerelease': True}]
        with patch.object(setup, 'public_fetch', return_value=False), \
                patch.object(setup.shutil, 'which', return_value='/usr/bin/gh'), \
                patch.object(setup.sp, 'check_output', return_value=json.dumps(entries)) as listing, \
                patch.object(setup.sp, 'run', return_value=sp.CompletedProcess([], 0)) as fetch:
            self.assertEqual(setup.download(dst, 'beta'), self.tag)
            self.assertEqual(listing.call_args.args[0][:4], ['gh', 'api', '--hostname', 'github.com'])
            self.assertEqual(fetch.call_args.args[0][:4], ['gh', 'release', 'download', self.tag])

    def test_signed_beta_tag_must_match_build_channel_and_hash(self):
        self.prepare('beta')
        path = self.dist / 'release.json'
        meta = json.loads(path.read_text())
        for change in [{'build': 52}, {'commit': '0' * 40}, {'channel': 'stable'}, {'channel': 'nightly'}]:
            path.write_text(json.dumps({**meta, **change}))
            self.sign()
            with self.assertRaises(ValueError):
                setup.verify(self.dist, self.pub)

    def test_beta_only_publishes_a_prerelease_and_cannot_move_latest(self):
        with self.assertRaises(ValueError):
            release.prepare(self.app, self.dist, 51, self.commit, 'beta')
        self.prepare('beta')
        with patch.object(release, 'gh', return_value='[]') as gh, \
                patch.object(release, 'verify', lambda d: setup.verify(d, self.pub)), \
                patch.dict(os.environ, GITHUB_REPOSITORY=setup.REPO, GITHUB_REF='refs/heads/main'):
            with self.assertRaises(ValueError):
                release.publish(self.dist, 51, self.commit)
            gh.assert_not_called()
            os.environ['GITHUB_REF'] = 'refs/heads/beta'
            release.publish(self.dist, 51, self.commit)
            calls = [c.args for c in gh.call_args_list]
            self.assertEqual([a[1] for a in calls], ['list', 'create', 'upload', 'edit'])
            for call in [calls[1], calls[3]]:
                self.assertIn('--prerelease', call)
                self.assertIn(self.tag, call)
            self.assertIn('--draft', calls[1])
            self.assertIn('--latest=false', calls[3])
            self.assertTrue(all('--latest' not in a for a in calls))
            gh.reset_mock()
            gh.return_value = json.dumps([{'tagName': self.tag, 'isDraft': False, 'isPrerelease': True}])
            release.publish(self.dist, 51, self.commit)
            self.assertEqual(gh.call_count, 1)
            os.environ['GITHUB_REPOSITORY'] = 'fork/gen-tracks'
            with self.assertRaises(ValueError):
                release.publish(self.dist, 51, self.commit)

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
