# Changelog

[Gen Tracks](README.md) · [Signed builds](https://github.com/marcho78/gen-tracks/releases) · [Installation and updates](docs/install.md)

Each tested push to `main` gets a unique build number. Multiple builds can share a version. The entries before 0.12.0 describe local development milestones.

## 0.12.0 · 2026-12-27

### Getting started

- A six-step setup tour offers local models, cloud accounts and music imports. It covers Studio, the library, players, mixing, broadcasting and preferences. New users can skip it, resume later or replay with **Ctrl+Shift+F1**.
- **Help** opens a searchable offline feature guide with **F1**. **?** opens the [keyboard reference](docs/help.md#keyboard-shortcuts), including shortcuts specific to each player, dialog and mode.
- The sidebar identifies Gen Tracks by DevsecAI. **Settings → About** credits Martin M and links to DevsecAI, X and GitHub.
- The new tour, guides and settings are available in English, Danish and Arabic.

### Installation and maintenance

- Added signed x86_64 releases for Omarchy. The release job receives the exact tested application, signs its manifest and publishes it on GitHub.
- **Settings → About** shows the installed build, automatic update switch, check status and controls for pending updates. Updates take effect at a later startup after Gen Tracks closes.
- Added a per-user installer and uninstaller, recovery instructions, a screenshot tour and separate [contribution](CONTRIBUTING.md) and [security](SECURITY.md) guidance.
- Added tests for onboarding state, help search, shortcut coverage, release verification, replacement and removal. The upgrade check now covers libraries through 0.11.0.

## 0.11.0 · 2026-12-27

- [Auto DJ](docs/auto-dj.md) mixes existing playlists live using eight profiles, optional smart ordering, tempo and loudness matching and saved stems.
- Fixed playback controls and waveforms shifting when the clock changes.

## 0.10.0 · 2026-12-27

- [Broadcast](docs/broadcast.md) sends one program to Icecast, YouTube and X, separately or together. Choose radio layouts, Party mode, cover art or a selected screen or area.

## 0.9.0 · 2026-12-26

- Rebuilt six mini-player skins and added four cinematic Party mode scenes. Follow-up fixes on December 27 scoped title bar and frame removal to the mini window.

## 0.8.0 · 2026-12-26

- Added [mini-player themes, a live equalizer and Party mode](docs/player.md).

## 0.7.0 · 2026-12-26

- Added [local cover generation](docs/artwork.md) with FLUX and Qwen-Image, custom artwork and cover selection.

## 0.6.0 · 2026-12-26

- Added playlist destinations for generation, offline mixing of playlists, [bulk media management](docs/media-manager.md) and model memory readings.

## 0.5.0 · 2026-12-26

- Added [DJ sets](docs/dj-sets.md) with a prompt, section planning, a target duration, individual recordings and a continuous mix.

## 0.4.0 · 2026-12-26

- Added MiniMax Music 3, GGUF support and [managed local model setup](docs/local-models.md).

## 0.3.0 · 2026-12-26

- Added [cloud providers](docs/cloud.md), OpenRouter writing tools, desktop keyring integration and API usage history.

## 0.2.0 · 2026-12-26

- Added take review, albums, smart playlists, A/B listening, shortcuts, exports, backups and recovery.
- Added audio analysis, editing, ACE region changes, stem separation, lyric timing, full-screen playback and the mini player.

## 0.1.0 · 2026-12-25

- Introduced the local ACE studio, sequential generation, library, player, playlists and command line for Omarchy.
