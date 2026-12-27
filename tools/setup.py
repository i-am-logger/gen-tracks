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
    'share/licenses/gen-tracks/LICENSE-lucide': 'share/icons/LICENSE',
    **{f'share/licenses/gen-tracks/{f.name}': f.relative_to(ROOT)
       for f in (ROOT / 'share/fonts').glob('*-OFL.txt')},
}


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
    if not (meta['schema'] == 1 and meta['repository'] == REPO
            and re.fullmatch(r'\d+\.\d+\.\d+', meta['version'])
            and isinstance(meta['build'], int) and meta['build'] > 0
            and meta['tag'] == f"v{meta['version']}-build.{meta['build']}"):
        raise ValueError('Release origin or version does not match Gen Tracks.')
    details = meta['binary']
    if (details['name'] != ASSET or not 0 < details['size'] <= 96 * 1024**2
            or binary.stat().st_size != details['size']):
        raise ValueError('Incomplete release binary.')
    data = binary.read_bytes()
    if hashlib.sha256(data).hexdigest() != details['sha256']:
        raise ValueError('The binary does not match the signed release.')
    return meta, data


def download(folder):
    sp.run(['gh', 'release', 'download', '--repo', f'github.com/{REPO}', '--dir', folder,
            '-p', 'release.json', '-p', 'release.sig', '-p', ASSET], check=True)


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


def install(prefix, folder, key=KEY):
    meta, binary = verify(folder, key)
    # Resolve the fixed set of launcher resources before touching the executable.
    resources = {dst: (ROOT / src).read_bytes() for dst, src in FILES.items()}
    replace(prefix / EXE, binary, 0o755, meta['version'])
    for path, data in resources.items():
        replace(prefix / path, data)
    print(f"Installed Gen Tracks {meta['tag']} in {prefix / EXE}")
    print('Press Super + Space and search for Gen Tracks.')


def remove(prefix):
    for path in [EXE, Path('bin/.gen-tracks.previous'), *FILES]:
        (prefix / path).unlink(missing_ok=True)
    with contextlib.suppress(OSError):
        (prefix / 'share/licenses/gen-tracks').rmdir()
    print('Removed Gen Tracks. Music, artwork, library, backups, models and keyring entries were kept.')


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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    choice = parser.add_mutually_exclusive_group()
    choice.add_argument('--uninstall', action='store_true', help='Remove the app and launcher only')
    choice.add_argument('--from-dir', type=Path, metavar='DIR', help='Use three previously downloaded release files')
    choice.add_argument('--verify', type=Path, metavar='DIR', help='Check a release without installing it')
    args = parser.parse_args()
    if args.verify:
        print('Verified', verify(args.verify)[0]['tag'])
        return
    if os.geteuid() == 0:
        raise RuntimeError('Run as your normal desktop user without sudo.')
    prefix = Path.home().resolve() / '.local'
    if args.uninstall:
        with idle(prefix):
            remove(prefix)
        return
    if os.uname().machine != 'x86_64':
        raise RuntimeError('Prebuilt releases currently require x86_64.')
    with tempfile.TemporaryDirectory() as tmp:
        folder = args.from_dir or Path(tmp)
        if not args.from_dir:
            download(folder)
        with idle(prefix):
            install(prefix, folder)


if __name__ == '__main__':
    try:
        main()
    except (OSError, KeyError, TypeError, ValueError, sp.SubprocessError, RuntimeError) as error:
        sys.exit(f'Gen Tracks setup failed. {error}')
