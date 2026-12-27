#!/usr/bin/env python3
"""Keep the searchable in-app guide and the GitHub reference in sync."""
import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONTENT = (ROOT / 'src/HelpContent.qml').read_text()
DOC = ROOT / 'docs/help.md'


def section(name):
    value = CONTENT.split(f'readonly property var {name}: ', 1)[1].split('\n    ]', 1)[0] + '\n]'
    return json.loads(re.sub(r'qsTr\(("(?:[^"\\]|\\.)*")\)', r'\1', value))


def check_keys(groups):
    keys = {key for _, items in groups for _, binding in items for key in binding.split(' / ')}
    names = {'Return': 'Enter', 'Left': '←', 'Right': '→', 'Up': '↑', 'Down': '↓', 'Escape': 'Esc'}
    missing = set()
    for path in (ROOT / 'src').glob('*.qml'):
        for seq in re.findall(r'\bsequence\s*:\s*"([^"]+)"', path.read_text()):
            key = '+'.join(names.get(s, s) for s in seq.split('+'))
            if key not in keys:
                missing.add(f'{path.name} {seq}')
    if missing:
        raise SystemExit('Missing from HelpContent.qml\n' + '\n'.join(sorted(missing)))


def check_links():
    """Validate the local guides, images, source references and heading links."""
    missing = []
    guides = [*ROOT.glob('*.md'), *(ROOT / 'docs').glob('*.md')]
    for guide in guides:
        for link in re.findall(r'\]\(([^)\n]+)\)', guide.read_text()):
            if re.match(r'[a-z]+:', link):
                continue
            path, _, anchor = link.partition('#')
            target = (guide.parent / path).resolve() if path else guide
            valid = target.is_relative_to(ROOT) and target.exists()
            if valid and anchor and target.suffix == '.md':
                headings = re.findall(r'^#+ (.+)$', target.read_text(), re.M)
                valid = anchor in {re.sub(r'[^\w -]', '', h.lower()).replace(' ', '-')
                                   for h in headings}
            if not valid:
                missing.append(f'{guide.relative_to(ROOT)} → {link}')
    if missing:
        raise SystemExit('Broken documentation links\n' + '\n'.join(missing))


def render():
    guides, groups = section('guides'), section('groups')
    check_keys(groups)
    lines = [
        '# Gen Tracks user guide', '',
        'Press **F1** or choose **Help** in the sidebar to search these guides offline. '
        'Press **?** for the keyboard reference. Use **Ctrl+Shift+F1** to reopen first-run setup.', '',
        '[Install and uninstall](install.md) · [Studio manual](manual.md) · '
        '[Keyboard shortcuts](#keyboard-shortcuts) · [Troubleshooting](troubleshooting.md)', ''
    ]
    for _, name, body, key in guides:
        lines.extend([f'## {name}', '', f'**{key}** · {body}', ''])
    lines.extend([
        '## Keyboard shortcuts', '',
        'Start in the main window unless a row names a player or dialog. Select a track '
        'to activate its tools. Single-letter shortcuts stay out of the way while you type. '
        'The order of the keys in a row matches the actions in that row.', ''
    ])
    for group, actions in groups:
        lines.extend([f'### {group}', '', '| Action | Shortcut |', '| --- | --- |'])
        for name, binding in actions:
            keys = ' / '.join(f'\x60{key}\x60' for key in binding.split(' / '))
            lines.append(f'| {name} | {keys} |')
        lines.append('')
    return '\n'.join(lines)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    if parser.parse_args().check:
        if DOC.read_text() != render():
            raise SystemExit('Update the guide with python tools/help.py')
        check_links()
    else:
        DOC.write_text(render())
