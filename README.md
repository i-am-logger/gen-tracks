# Gen Tracks

**A music, podcast and radio studio for Omarchy**

Built by [Martin M](https://x.com/devsec_ai) at [DevsecAI](https://devsecai.sh) · [Follow @devsec_ai on X](https://x.com/devsec_ai)

Write a prompt, generate a few takes, keep the best ones in a playlist and mix them live. You can start with recordings you already own. The library, player, audio tools and Auto DJ work without a model or cloud account.

[Install](docs/install.md) · [User guide](docs/help.md) · [Shortcuts](docs/help.md#keyboard-shortcuts) · [Changelog](CHANGELOG.md) · [Troubleshooting](docs/troubleshooting.md)

![Studio set to generate three four-minute takes into the Copper Harbor playlist](docs/studio.png)

## Install on Omarchy

For an up-to-date x86_64 system, install the runtime packages and sign in to GitHub with an account that has access to this private repository. Skip the login step if `gh auth status` already shows the right account.

```sh
omarchy pkg add github-cli git python openssl curl sqlite dbus libsecret desktop-file-utils \
  qt6-base qt6-declarative qt6-svg qt6-imageformats qt6-multimedia \
  qt6-multimedia-ffmpeg qt6-wayland ffmpeg adwaita-fonts
gh auth login --hostname github.com
gh repo clone marcho78/gen-tracks
cd gen-tracks
python tools/setup.py
```

Press **Super + Space**, search for **Gen Tracks** and open it. The installer verifies the signed build and installs it for your user. Run it without sudo. Each successful build of `main` publishes a [release](https://github.com/marcho78/gen-tracks/releases). The app downloads verified updates in the background and applies them on a later launch, keeping playback and broadcasts uninterrupted.

To remove the app, close Gen Tracks and run `python tools/setup.py --uninstall` in the checkout. This keeps your recordings, library, backups, models and keyring entries. See [installation, source builds and recovery](docs/install.md) for details.

## Start making music

The first time you open an empty library, choose a starting point or take the full tour. Select **Podcast** to set up a writer and voices for a show. Press **Ctrl+Shift+F1** to replay the tour. The images here use a demo library.

![First-run setup offering local generation, a cloud connection or a music import](docs/welcome.png)

1. **Start locally or connect a service.** Open [Local models](docs/local-models.md) with **Ctrl+Alt+M**, [Cloud](docs/cloud.md) with **Ctrl+Alt+K**, or import audio with **Ctrl+O**. Download sizes and provider charges depend on your choices.
2. **Make a batch.** Select a playlist, return to Studio and describe the sound. Pick a model, length and track count. **Ctrl+Enter** queues the takes one by one. Each track keeps its prompt and settings.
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
| Generate on my GPU | [ACE Music Flash, ACE-Step and MiniMax Music 3](docs/local-models.md) |
| Connect my accounts and check spending | [ACE Cloud, Google Lyria, ElevenLabs and OpenRouter](docs/cloud.md) |
| Use a recording, reuse a prompt or compare models | [Studio and reference audio](docs/manual.md#guide-a-new-track-with-a-recording) |
| Organize playlists, albums, artwork and tags | [Media manager](docs/media-manager.md) · [Custom covers, FLUX and Qwen-Image](docs/artwork.md) |
| Cut audio, extend sections or separate instruments | [Editing and stems](docs/manual.md#edit-audio) |
| Listen with EQ, a mini player or full-screen visuals | [Playback and Party mode](docs/player.md) |
| Mix existing music live or generate a timed set | [Auto DJ](docs/auto-dj.md) · [DJ sets](docs/dj-sets.md) |
| Stream to Icecast, YouTube or X | [Broadcast and simulcast](docs/broadcast.md) |
| Protect the library or use a terminal | [Backups](docs/manual.md#library-backups) · [CLI](docs/manual.md#command-line) · [Agent commands](docs/agent.md) |

| Auto DJ with the Festival profile | Broadcast with the cassette radio theme |
| --- | --- |
| ![Previewing an eight-second crossfade](docs/auto-dj.png) | ![Choosing a visual before going live](docs/broadcast-radio.png) |

Use **Ctrl+D** to [choose a random or fixed seed](docs/manual.md#seeds-and-saved-prompts) and **Ctrl+5** to search saved prompts by genre and model. In **Queue** (**Ctrl+3**) you can [start and stop models](docs/local-models.md#model-controls), [troubleshoot a failed take](docs/troubleshooting.md#flash-ran-out-of-gpu-memory) or [clear selected records](docs/manual.md#queue).

## Help inside Gen Tracks

Choose **Help** in the sidebar or press **F1** to search the feature guide offline. Press **?** for shortcuts, **Ctrl+Shift+P** to find an action, or **Settings → About** to check your version and updates. The interface supports English, Danish and Arabic.

![Searchable in-app feature guide and keyboard shortcuts](docs/help.png)

## Project

Gen Tracks uses Rust for the library, jobs, model integration and command line, with Qt Quick, C++ and FFmpeg for the desktop and playback. The [studio manual](docs/manual.md) includes the technical setup and test commands.

We welcome reproducible functional bugs, security reports through a private channel and proposals for new capabilities. The maintainer handles interface design. Please read [Contributing](CONTRIBUTING.md) and [Security](SECURITY.md) before opening anything.

[Roadmap](ROADMAP.md) · [Release process](docs/releases.md) · [MIT license](LICENSE) · [Artwork, fonts and credits](docs/player-art.md)

The [studio manual](docs/manual.md#development) lists the desktop and icon credits. Model weights and provider services have their own terms.
