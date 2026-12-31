# Gen Tracks

**A music, podcast and radio studio for Omarchy**

Built by [Martin M](https://x.com/devsec_ai) at [DevsecAI](https://devsecai.sh) · [Follow @devsec_ai on X](https://x.com/devsec_ai)

Write a prompt, generate a few takes, keep the best ones in a playlist and mix them live. You can start with recordings you already own. The library, player, audio tools and Auto DJ work without a model or cloud account.

[Website](https://aimusic.devsecai.sh/) · [Install on Omarchy](#install-on-omarchy) · [NixOS and Nix](#nixos-and-nix) · [Uninstall](#uninstall) · [For agents](docs/install-agent.txt) · [User guide](docs/help.md) · [Shortcuts](docs/help.md#keyboard-shortcuts) · [Changelog](CHANGELOG.md) · [Troubleshooting](docs/troubleshooting.md)

![Studio set to generate three four-minute takes into the Copper Harbor playlist](docs/studio.png)

**[What’s new in 0.16.0](CHANGELOG.md#0160--2026-12-31)** · Queue a whole playlist for a [live show](docs/broadcast.md#build-your-broadcast-queue), preview the next song privately and talk over the music. Studio can also [refine prompts](docs/manual.md#write-a-prompt-or-draft-lyrics) and [suggest titles](docs/manual.md#track-titles) for each take.

## Install on Omarchy

Use **Omarchy on x86_64**. Gen Tracks is [open source under MIT](LICENSE). The signed release installs without a GitHub account. You can play, organize and mix your own audio without downloading any models.

**1. Install the runtime packages.** Open a terminal and paste this block. Only Omarchy may ask for your password.

```sh
omarchy pkg add git python openssl curl sqlite dbus libsecret desktop-file-utils \
  qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-multimedia \
  qt6-multimedia-ffmpeg qt6-wayland ffmpeg libpipewire adwaita-fonts vulkan-icd-loader
```

**2. Install the signed app.** Run this once as your normal desktop user. Keep the checkout for uninstall. Already cloned the project? Run `python tools/setup.py` from that trusted folder instead.

```sh
git clone --depth 1 https://github.com/marcho78/gen-tracks.git "$HOME/.local/src/gen-tracks" &&
  python "$HOME/.local/src/gen-tracks/tools/setup.py" &&
  "$HOME/.local/bin/gen-tracks" --version
```

**3. Open Gen Tracks.** Press **Super + Space** and search for **Gen Tracks**. The tour lets you import music, choose local models or connect a service. No model downloads start during installation. Click [**Update ready**](docs/install.md#updates) in the sidebar to restart when convenient, or let Gen Tracks install a verified build on your next launch.

**Already installed?** Open **Settings → About → Check now** to [update](docs/install.md#updates). Stable is the default. To try early builds, [back up your library](docs/manual.md#library-backups) and choose **Settings → About → Update channel → Beta**. See [how to switch back](docs/install.md#update-channels).

## NixOS and Nix

On x86_64 Linux with flakes enabled, run `nix run .` from a checkout containing the flake. You can also open Studio directly from GitHub.

```sh
nix run github:marcho78/gen-tracks
```

The first run builds Gen Tracks with CPU and Vulkan support. Model weights download separately when you choose a model. See [Nix installation and updates](docs/install.md#nixos-and-nix) for profiles, branches and declarative installation.

## Uninstall

Finish any work and close the app, including its mini player. For a [Nix installation](docs/install.md#nixos-and-nix), remove the package through Nix. For the signed Omarchy build, run this from any folder if you used the path above.

```sh
python "$HOME/.local/src/gen-tracks/tools/setup.py" --uninstall
```

The app and launcher are removed. Your music, library, settings, backups, downloaded models, keyring entries and checkout stay in place. For a custom checkout, run `python tools/setup.py --uninstall` there.

[Detailed setup and recovery](docs/install.md) · [Agent instructions and JSON output](docs/install-agent.txt) · [Signed releases](https://github.com/marcho78/gen-tracks/releases)

## Choose how to work

**Local generation.** Press **Ctrl+Alt+M** to see what runs on this computer. Try Stable Audio 3 for an instrumental or ACE-Step GGUF for vocals and reference audio. The [model guide](docs/local-models.md#built-in-engines) lists memory needs. Choose a CPU, a specific Vulkan GPU or Automatic. Gen Tracks checks the selected device and verifies downloads before use.

**Studio layout.** Press **Ctrl+.** to keep Classic, switch to Compact for more track rows, or choose Adaptive for windows you resize often. [See the layouts and shortcuts](docs/manual.md#appearance).

## Start making music

The first time you open an empty library, choose a starting point or take the full tour. Select **Podcast** to set up a writer and voices for a show. Press **Ctrl+Shift+F1** to replay the tour. The images here use a demo library.

![First-run setup offering local generation, a cloud connection or a music import](docs/welcome.png)

1. **Start locally or connect a service.** Open [Local models](docs/local-models.md) with **Ctrl+Alt+M**, [Cloud](docs/cloud.md) with **Ctrl+Alt+K**, or import audio with **Ctrl+O**. The built-in list filters music, speech and artwork by device. Searches work offline. Download sizes and provider charges depend on your choices.
2. **Make a batch.** Describe the sound and pick a genre, model, length and count. Open [Batch](docs/manual.md#plan-a-collection-or-album) to choose **Variations**, **Collection** or **Album**. **Ctrl+Enter** queues variations or opens the planner for distinct songs. Each track keeps its prompt and settings.
3. **Listen and choose.** Click a cover to play. Press **F2** to edit, **Ctrl+B** to compare takes or **Ctrl+8** to manage files in bulk.
4. **Mix or share.** Play a playlist with **Ctrl+Shift+D** for Auto DJ, plan a continuous mix with **Ctrl+Alt+D**, or open Broadcast with **Ctrl+9**.

![Grid of demo tracks with covers and favorites](docs/library.png)

## Make a podcast or radio show

Press **Ctrl+0** to start with a topic, your own script or a recording. Pick up to three hosts, preview their voices and review each line. Add songs from a playlist and place a station ID over an intro or outro. **Build episode** saves a continuous recording, the individual voice clips, a playlist and a transcript.

Choose [**Local models**](docs/podcasts.md#local-script-writers) under the brief for Neutrino-2, Google Gemma 4 E4B, Qwen3 4B, Qwen2.5 VL 7B, Llama 3.2 3B or an installed Omarchy text service. Gen Tracks unloads its own writer after each draft to free memory for music and speech.

![The podcast editor with three hosts and a radio show brief](docs/podcast.png)

The [podcast guide](docs/podcasts.md) includes a sample script, local voice setup, writer choices, research sources and a worked radio example. You can also build a show entirely from existing recordings.

## Find a feature

| I want to… | Guide |
| --- | --- |
| Generate on my GPU or CPU | [Stable Audio 3, ACE-Step, MiniMax Music 3 and ACE Music Flash](docs/local-models.md) |
| Connect my accounts and check spending | [ACE Cloud, Google Lyria, ElevenLabs and OpenRouter](docs/cloud.md) |
| Improve a prompt for the selected music model | [Enhance, writer selection and lyrics](docs/manual.md#write-a-prompt-or-draft-lyrics) |
| Name songs or rename a whole batch | [Title writer, local models and OpenRouter](docs/manual.md#track-titles) |
| Use a recording, reuse a prompt or compare models | [Studio and reference audio](docs/manual.md#guide-a-new-track-with-a-recording) |
| Organize playlists, albums, artwork and tags | [Media manager](docs/media-manager.md) · [Custom covers, FLUX and Qwen-Image](docs/artwork.md) |
| Cut audio, extend sections or separate instruments | [Editing and stems](docs/manual.md#edit-audio) |
| Listen with EQ, a mini player or full-screen visuals | [Playback and Party mode](docs/player.md) |
| Run a music-reactive fireworks and laser show locally or on stream | [Night Lights](docs/player.md#night-lights) |
| Mix existing music live or generate a timed set | [Auto DJ](docs/auto-dj.md) · [DJ sets](docs/dj-sets.md) |
| Stream to Icecast, YouTube or X | [Broadcast and simulcast](docs/broadcast.md) · [Queue and private preview](docs/broadcast.md#build-your-broadcast-queue) · [Set levels](docs/broadcast.md#set-your-levels) · [Talk over music](docs/broadcast.md#talk-over-music) |
| Host a live radio or video show | [Create a voice-over](docs/podcasts.md#save-a-voice-over) · [Soundboard](docs/broadcast.md#play-a-voice-drop) · [Playlist timing](docs/auto-dj.md#place-voice-overs-in-a-playlist) · [Play an MP4](docs/broadcast.md#stream-an-mp4) |
| Protect the library or use a terminal | [Backups](docs/manual.md#library-backups) · [CLI](docs/manual.md#command-line) · [Agent commands](docs/agent.md) |

| Auto DJ with the Festival profile | Broadcast with the cassette radio theme |
| --- | --- |
| ![Previewing an eight-second crossfade](docs/auto-dj.png) | ![Choosing a visual before going live](docs/broadcast-radio.png) |

Use **Ctrl+D** to [choose a random or fixed seed](docs/manual.md#seeds-and-saved-prompts) and **Ctrl+5** to search saved prompts by genre and model. In **Queue** (**Ctrl+3**) you can [start and stop models](docs/local-models.md#model-controls), [troubleshoot a failed take](docs/troubleshooting.md#flash-ran-out-of-gpu-memory) or [clear selected records](docs/manual.md#queue).

## Help inside Gen Tracks

Choose **Help** in the sidebar or press **F1** to search the feature guide offline. Press **?** for shortcuts, **Ctrl+Shift+P** to find an action, or **Settings → About** to check your version and updates. The interface supports English, Danish and Arabic.

![Searchable in-app feature guide and keyboard shortcuts](docs/help.png)

## Project

Gen Tracks uses Rust for the library, jobs, model integration and command line, with Qt Quick, C++ and FFmpeg for the desktop and playback. See [Build from source](docs/install.md#build-from-source) and the [development and test guide](docs/manual.md#development).

We welcome reproducible functional bugs, security reports through a private channel and proposals for new capabilities. The maintainer handles interface design. Please read [Contributing](CONTRIBUTING.md) and [Security](SECURITY.md) before opening anything.

[Roadmap](ROADMAP.md) · [Release process](docs/releases.md) · [MIT license](LICENSE) · [Artwork, fonts and credits](docs/player-art.md)

The [studio manual](docs/manual.md#development) lists the desktop and icon credits. Model weights and provider services have their own terms.

## Contributors

Thanks to [Logger (@i-am-logger)](https://github.com/i-am-logger) for [pull request #1](https://github.com/marcho78/gen-tracks/pull/1). Their work brought CPU and Vulkan engines, verified downloads, model search, editing and DJ improvements, and better support for small screens.

Logger also contributed [Nix packaging and installation instructions](https://github.com/marcho78/gen-tracks/pull/2), including support for NixOS and a shared development environment.

Find contributor credits in **Settings → About** or press **Ctrl+Shift+P** and search for **Contributors**.
