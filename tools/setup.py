#!/usr/bin/env python3
"""Install a signed Gen Tracks release for this Omarchy user, or remove the app."""
import argparse
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess as sp
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REPO = 'marcho78/gen-tracks'
ASSET = 'gen-tracks-linux-x86_64'
KEY = ROOT / 'share/update-signing.pub'
EXE = Path('bin/gen-tracks')
FILES = {
    'share/applications/gen-tracks.desktop': 'share/gen-tracks.desktop',
    'share/icons/hicolor/scalable/apps/gen-tracks.svg': 'share/gen-tracks.svg',
    'share/licenses/gen-tracks/LICENSE': 'LICENSE',
    'share/licenses/gen-tracks/LICENSE-gguf': 'share/LICENSE-gguf',
    'share/licenses/gen-tracks/LICENSE-lucide': 'share/icons/LICENSE',
    **{f'share/licenses/gen-tracks/{f.name}': f.relative_to(ROOT)
       for f in (ROOT / 'share/fonts').glob('*-OFL.txt')},
}


VERSION = r'(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)'


def release_tag(version, number, channel, commit):
    if not re.fullmatch(VERSION, version) or type(number) is not int or number < 1:
        raise ValueError('Invalid release version or build number.')
    if channel == 'stable':
        return f'v{version}-build.{number}'
    if channel == 'beta' and re.fullmatch('[0-9a-f]{40}', commit):
        return f'v{version}-beta.{number}+g{commit[:7]}'
    raise ValueError('Invalid release channel or commit.')


def release_order(tag, prerelease):
    suffix = r'beta\.([1-9][0-9]*)\+g[0-9a-f]{7}' if prerelease else r'build\.([1-9][0-9]*)'
    match = re.fullmatch(rf'v({VERSION})-{suffix}', tag)
    if match:
        return (*map(int, match[1].split('.')), int(match[2]))
    return None


def verify(folder, key=KEY):
    """Check the fixed filenames and the signed bytes before setting mode +x."""
    manifest, sig, binary = [folder / f for f in ('release.json', 'release.sig', ASSET)]
    if any(p.is_symlink() or not p.is_file() for p in (manifest, sig, binary)):
        raise ValueError('Expected a regular binary, manifest and signature.')
    if manifest.stat().st_size > 8192 or sig.stat().st_size != 64:
        raise ValueError('Invalid release metadata.')
    signed = sp.run(['openssl', 'pkeyutl', '-verify', '-rawin', '-pubin', '-inkey', key,
                     '-in', manifest, '-sigfile', sig], capture_output=True)
    if signed.returncode:
        raise ValueError('Signature verification failed. No files have been installed.')
    meta = json.loads(manifest.read_bytes())
    tag = release_tag(meta['version'], meta['build'], meta.get('channel', 'stable'), meta.get('commit', ''))
    if not (meta['schema'] == 1 and meta['repository'] == REPO and meta['tag'] == tag):
        raise ValueError('Release origin or version does not match Gen Tracks.')
    details = meta['binary']
    if (details['name'] != ASSET or not 0 < details['size'] <= 96 * 1024**2
            or binary.stat().st_size != details['size']):
        raise ValueError('Incomplete release binary.')
    data = binary.read_bytes()
    if hashlib.sha256(data).hexdigest() != details['sha256']:
        raise ValueError('The binary does not match the signed release.')
    return meta, data


def public_fetch(url, target, limit, allow_private=False):
    """Anonymous HTTPS only. Do not pass local credentials to a redirected host."""
    name = target.name
    # curl checks a redirect's Content-Length too. Its HTML can be larger
    # than the 64-byte signature. Limit the actual file separately below.
    transfer_limit = max(limit, 8192)
    result = sp.run(['curl', '-q', '--proto', '=https', '--proto-redir', '=https',
                     '--location', '--max-redirs', '5', '--connect-timeout', '10',
                     '--max-time', '180', '--max-filesize', str(transfer_limit), '--fail', '--silent',
                     '--output', target, '--write-out', '%{http_code}',
                     url],
                    capture_output=True, text=True)
    if result.returncode == 22 and result.stdout in ('401', '403', '404', '429') and allow_private:
        target.unlink(missing_ok=True)
        return False
    if result.returncode or result.stdout != '200':
        raise RuntimeError(f'Could not download {name} from GitHub. Check your connection and the latest release.')
    if target.stat().st_size > limit:
        raise ValueError(f'{name} exceeds its release size limit.')
    return True


def public_asset(folder, route, name, limit):
    return public_fetch(f'https://github.com/{REPO}/releases/{route}/{name}', folder / name,
                        limit, allow_private=route == 'latest/download')


def private_download(folder, tag=None):
    if not shutil.which('gh'):
        raise RuntimeError('No public release could be fetched. Check https://github.com/marcho78/gen-tracks/releases/latest and try again later.')
    result = sp.run(['gh', 'release', 'download', *([tag] if tag else []),
                     '--repo', f'github.com/{REPO}', '--dir', folder,
                     '-p', 'release.json', '-p', 'release.sig', '-p', ASSET],
                    env={**os.environ, 'GH_PROMPT_DISABLED': '1'}, capture_output=True, timeout=240)
    if result.returncode:
        raise RuntimeError('Cannot read the signed release. Check https://github.com/marcho78/gen-tracks/releases/latest and try again later.')


def beta_candidate(folder):
    # Use the same bounded list and numeric order as the desktop updater.
    route = f'repos/{REPO}/releases?per_page=50'
    index = folder / 'releases.json'
    public = public_fetch(f'https://api.github.com/{route}', index, 4 * 1024**2, allow_private=True)
    if public:
        entries = json.loads(index.read_bytes())
    else:
        if not shutil.which('gh'):
            raise RuntimeError('Cannot read GitHub releases. Try again later.')
        entries = json.loads(sp.check_output(
            ['gh', 'api', '--hostname', 'github.com', route], timeout=30,
            env={**os.environ, 'GH_PROMPT_DISABLED': '1'}))
    candidates = {}
    for item in entries:
        order = release_order(item['tag_name'], item['prerelease'])
        if not item['draft'] and order:
            candidates[order] = item['tag_name']
    if not candidates:
        raise ValueError('No eligible Stable or Beta release found.')
    return candidates[max(candidates)], public


def download(folder, channel='stable'):
    if channel == 'beta':
        tag, public = beta_candidate(folder)
        if not public:
            private_download(folder, tag)
            return tag
        public_asset(folder, 'download/' + tag.replace('+', '%2B'), 'release.json', 8192)
    else:
        if not public_asset(folder, 'latest/download', 'release.json', 8192):
            private_download(folder)
            return None
        tag = json.loads((folder / 'release.json').read_bytes())['tag']
        if not release_order(tag, False):
            raise ValueError('Invalid release tag.')
    # Pin all downloads to the same tag, even if a release ships mid-install.
    route = 'download/' + tag.replace('+', '%2B')
    public_asset(folder, route, 'release.sig', 64)
    public_asset(folder, route, ASSET, 96 * 1024**2)
    return tag


def replace(target, data, mode=0o644, version=None):
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
        staged = Path(tmp) / target.name
        staged.write_bytes(data)
        staged.chmod(mode)
        if version:
            installed = sp.check_output([staged, '--version'], text=True, timeout=10).strip()
            if installed != f'gen-tracks {version}':
                raise ValueError('The downloaded program did not report the expected version.')
        os.replace(staged, target)


def install(prefix, folder, key=KEY, *, channel='stable', expected=None):
    meta, binary = verify(folder, key)
    if expected and meta['tag'] != expected:
        raise ValueError('The downloaded release does not match the requested tag.')
    if meta.get('channel', 'stable') == 'beta' and channel != 'beta':
        raise ValueError('This is a beta build. Pass --channel beta to opt in.')
    display = meta['tag'][1:] if meta.get('channel') == 'beta' else meta['version']
    # Resolve the fixed set of launcher resources before touching the executable.
    resources = {dst: (ROOT / src).read_bytes() for dst, src in FILES.items()}
    replace(prefix / EXE, binary, 0o755, display)
    for path, data in resources.items():
        replace(prefix / path, data)
    replace(prefix / 'state/gen-tracks/updates/channel', (channel + '\n').encode(), 0o600)
    return meta


def remove(prefix):
    for path in [EXE, Path('bin/.gen-tracks.previous'), *FILES]:
        (prefix / path).unlink(missing_ok=True)
    with contextlib.suppress(OSError):
        (prefix / 'share/licenses/gen-tracks').rmdir()


@contextlib.contextmanager
def idle(prefix):
    root = prefix / 'state/gen-tracks/updates'
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (root / 'session.lock').open('a') as app, (root / 'check.lock').open('a') as updates:
        for lock in (app, updates):
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as exc:
                raise RuntimeError('Quit Gen Tracks and let active work finish first.') from exc
        yield
        # A previously staged release must never replace an explicit reinstall.
        pending = root / 'pending'
        if pending.exists():
            shutil.rmtree(pending)
        for name in ('failed', 'checked'):
            (root / name).unlink(missing_ok=True)


def run(args):
    if args.verify:
        return {'action': 'verify', 'tag': verify(args.verify)[0]['tag']}
    if os.geteuid() == 0:
        raise RuntimeError('Run as your normal desktop user without sudo.')
    prefix = Path.home().resolve() / '.local'
    if args.uninstall:
        with idle(prefix):
            remove(prefix)
        return {'action': 'uninstall', 'path': str(prefix / EXE), 'data_kept': True}
    if os.uname().machine != 'x86_64':
        raise RuntimeError('Prebuilt releases currently require x86_64.')
    with tempfile.TemporaryDirectory() as tmp:
        folder = args.from_dir or Path(tmp)
        expected = None if args.from_dir else download(folder, args.channel)
        with idle(prefix):
            meta = install(prefix, folder, channel=args.channel, expected=expected)
    return {'action': 'install', 'tag': meta['tag'], 'path': str(prefix / EXE),
            'channel': args.channel, 'installedChannel': meta.get('channel', 'stable')}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    choice = parser.add_mutually_exclusive_group()
    choice.add_argument('--uninstall', action='store_true', help='Remove the app and launcher only')
    choice.add_argument('--from-dir', type=Path, metavar='DIR', help='Use three previously downloaded release files')
    choice.add_argument('--verify', type=Path, metavar='DIR', help='Check a release without installing it')
    parser.add_argument('--channel', choices=['stable', 'beta'], default='stable',
                        help='Install Stable (default) or opt into tested Beta builds too')
    parser.add_argument('--json', action='store_true', help='Report a single JSON result for scripts and agents')
    args = parser.parse_args()
    try:
        result = run(args)
    except (OSError, KeyError, TypeError, ValueError, sp.SubprocessError, RuntimeError) as error:
        if args.json:
            print(json.dumps({'ok': False, 'error': str(error)}))
            return 1
        raise SystemExit(f'Gen Tracks setup failed. {error}') from error
    if args.json:
        print(json.dumps({'ok': True, **result}))
    elif args.verify:
        print('Verified', result['tag'])
    elif args.uninstall:
        print('Removed Gen Tracks. Music, artwork, library, backups, models and keyring entries were kept.')
    else:
        print(f"Installed Gen Tracks {result['tag']} in {result['path']}")
        if result['channel'] == 'beta' and result['installedChannel'] == 'stable':
            print('Beta is selected. The newest eligible release is currently Stable.')
        print('Press Super + Space and search for Gen Tracks.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
