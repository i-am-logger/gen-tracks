#!/usr/bin/env python3
"""Prepare tested assets on Arch and publish them from a trusted main job."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess as sp
import sys
import tomllib

from setup import ASSET, REPO, ROOT, verify


def prepare(binary, folder, number, commit):
    version = tomllib.loads((ROOT / 'Cargo.toml').read_text())['package']['version']
    status = json.loads(sp.check_output([binary, '--json', 'update', 'status']))
    if (number < 1 or status['build'] != number or status['version'] != version
            or not re.fullmatch('[a-f0-9]{40}', commit)):
        raise ValueError('Build identity does not match the tested executable.')
    folder.mkdir(exist_ok=True)
    shutil.copyfile(binary, folder / ASSET)
    data = (folder / ASSET).read_bytes()
    release = {
        'schema': 1, 'repository': REPO, 'version': version, 'build': number,
        'tag': f'v{version}-build.{number}', 'commit': commit,
        'binary': {'name': ASSET, 'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
    }
    (folder / 'release.json').write_text(json.dumps(release, indent=2) + '\n')
    print(release['tag'], commit)


def gh(*args):
    return sp.check_output(['gh', *args], text=True).strip()


def publish(folder, number, commit):
    if os.environ.get('GITHUB_REPOSITORY') != REPO or os.environ.get('GITHUB_REF') != 'refs/heads/main':
        raise ValueError('Only the upstream main workflow may publish.')
    meta, _ = verify(folder)
    if meta['commit'] != commit or meta['build'] != number:
        raise ValueError('Artifact belongs to a different run.')
    tag = meta['tag']
    base = f'https://github.com/{REPO}'
    title = f"Gen Tracks {meta['version']} · build {number}"
    notes = (f"Tested on Arch Linux. Built from [{commit[:8]}]({base}/commit/{commit}).\n\n"
             f"[Install or update on Omarchy]({base}/blob/{commit}/docs/install.md) · "
             f"[Changelog]({base}/blob/{commit}/CHANGELOG.md) · "
             f"[User guide]({base}/blob/{commit}/docs/help.md)\n\n"
             "The app verifies the signed release before applying it on the next launch.")
    query = ['release', 'list', '--repo', REPO, '--limit', '100',
             '--json', 'tagName,isDraft,isLatest,isPrerelease']
    existing = next((r for r in json.loads(gh(*query)) if r['tagName'] == tag), None)
    if not existing:
        gh('release', 'create', tag, '--repo', REPO, '--target', commit, '--draft',
           '--title', title, '--notes', notes)
    if not existing or existing['isDraft']:
        # A partial upload remains a draft and can be retried. Never replace
        # assets on an already published version.
        gh('release', 'upload', tag, '--repo', REPO, '--clobber',
           folder / ASSET, folder / 'release.json', folder / 'release.sig')
        gh('release', 'edit', tag, '--repo', REPO, '--draft=false', '--latest=false')
    # Builds can finish out of order. Always select the highest tested build.
    candidates = {}
    for release in json.loads(gh(*query)):
        match = re.fullmatch(r'v(\d+)\.(\d+)\.(\d+)-build\.(\d+)', release['tagName'])
        if match and not release['isDraft'] and not release['isPrerelease']:
            candidates[tuple(map(int, match.groups()))] = release
    if not candidates:
        raise ValueError('Release did not appear in the repository.')
    newest = candidates[max(candidates)]
    if not newest['isLatest']:
        gh('release', 'edit', newest['tagName'], '--repo', REPO, '--latest')
    print(f'{base}/releases/tag/{tag}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['prepare', 'publish'])
    parser.add_argument('--binary', type=Path, default=ROOT / 'build/gen-tracks')
    parser.add_argument('--folder', type=Path, default=ROOT / 'dist')
    args = parser.parse_args()
    identity = int(os.environ['GITHUB_RUN_NUMBER']), os.environ['GITHUB_SHA']
    try:
        if args.command == 'prepare':
            prepare(args.binary, args.folder, *identity)
        else:
            publish(args.folder, *identity)
    except (OSError, ValueError, sp.SubprocessError) as exc:
        sys.exit(f'Release failed. {exc}')
