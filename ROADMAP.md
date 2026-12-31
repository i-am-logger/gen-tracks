# Gen Tracks roadmap

**Version 0.16.0** adds a [broadcast queue and mixer](docs/broadcast.md), [playlist voice-overs](docs/auto-dj.md#place-voice-overs-in-a-playlist), [writing tools](docs/manual.md#track-titles), [Beta updates](docs/install.md#update-channels) and [Nix packaging](docs/install.md#nixos-and-nix). See the [changelog](CHANGELOG.md) for release details. Keep new suggestions in the relevant section as unchecked items until they work and have passed their tests.

## 1 · Sort through a batch

- [x] Rate tracks from one to five stars, clear ratings and sort by rating.
- [x] Mark a winner, shortlist a take or archive a reject. Support multiple tracks, keyboard review and undo.
- [x] Create a named collection from filters so new matches appear automatically.
- [x] Save a group as an album with credits and shared cover art.
- [x] Reorder tracks by dragging in playlists.
- [x] Choose custom cover art and embed it in exported MP3 and FLAC files.
- [x] Preview a local image by dropping it on the library. Apply one picture to selected tracks.
- [x] Generate artwork with FLUX.2 klein by default or Qwen-Image. Compare takes and reuse a saved image prompt, model and seed.
- [x] Optionally render covers after the audio queue. Support cancellation and keep manual cover changes.
- [ ] Let users position title and artist lettering over a cover independently of the image prompt.
- [x] Save named generation presets with the prompt, model, settings, lyrics, seed and reference.

## 2 · Listen, compare and iterate

- [x] Switch between takes A and B at the same playback time, with optional loudness matching.
- [x] Compare a take with its reference recording, including a selected excerpt.
- [x] Generate variations from an existing take with fresh seeds.
- [x] Plan distinct songs in one genre with adjustable diversity, an editable track list and a playlist or album destination.
- [x] Trace parent takes, references, siblings and versions.
- [x] Compare multiple models with the same prompt in a sequential batch.
- [x] Search actions from a command palette.

## 3 · Run longer sessions

- [x] Unload model processes when the queue is empty or the next checkpoint changes.
- [x] Show active models, process IDs and per-group RAM and VRAM. Clean up helpers that outlive their parent process.
- [x] Run unattended batches while signed in, with resumable waiting jobs and recovery after interruption.
- [x] Notify the desktop when a batch ends.
- [x] Show elapsed times, per-model speed and estimated completion times.
- [x] Let users pick a physical Vulkan device, prefer suitable dedicated graphics automatically and show the active worker’s device.
- [x] Choose Classic, Compact or Adaptive independently of zoom and library spacing.
- [x] Show live GPU memory, utilization, temperature and available output disk space.
- [x] Back up library data automatically, with a documented recovery path.
- [x] Export several tracks at once with customizable filenames.

## 4 · Discover and edit music

- [x] Measure loudness and estimate tempo and key from audio.
- [x] Detect duplicates and flag near matches for review.
- [x] Find tracks with a similar sound.
- [x] Trim, split and join tracks without overwriting originals.
- [x] Add fades, create loops and normalize loudness.
- [x] Provide equalizer controls and mastering presets.
- [x] Extend a track and regenerate a selected section with compatible ACE checkpoints.
- [x] Separate vocals and instruments with an available local separation model.

## 5 · Creative tools and player

- [x] Enhance a prompt for the selected music model with a local writer or OpenRouter. Compare and edit the suggestion before applying.
- [x] Suggest track titles from prompts, lyrics and DJ set notes. Review and rename a batch of songs with one undo.
- [x] Draft and organize lyrics by section.
- [x] Suggest genre and mood tags with a local model.
- [x] Provide a compact floating player.
- [x] Switch between six mini player themes during playback and remember the selection.
- [x] Preview the actual controls for each design, resize the player to match it and support seeking on the Orbit ring.
- [x] Adjust ten EQ bands and a preamp live, with presets, a saved custom curve and bypass.
- [x] Loop a playlist or the playing queue in party mode with four audio-reactive effects, optional rotation and a reduced motion setting.
- [x] Keep the four original effects and add Eclipse, Opal, Warp and Aurora with a preview gallery and support for software rendering.
- [x] Show full-screen artwork, an audio visualizer and timed lyrics.
- [x] Offer color and density choices with smooth transitions.
- [x] Follow the Omarchy theme, text size and language. Allow rounded controls independently.

## 6 · Cloud generation and text assistance

- [x] Store four separate keys in the desktop keyring, with connection checks, replacement and removal.
- [x] Queue one track at a time with ACE Cloud, Lyria or ElevenLabs and optionally use ACE via Agent DJ on Hermes.
- [x] Confirm billable batches, require separate approval to share instrumental clips with Lyria 4 and recover saved results after interruption.
- [x] Browse OpenRouter text models, compare prices, filter for free models and review generated prompts and lyric drafts.
- [x] Track usage per provider and model, showing reported costs, estimates, credit consumption and token counts separately.

## 7 · Local model setup

- [x] Offer MiniMax Music 3 with W4A8 and INT8 weights or the native GGUF runner, including five-minute instrumentals and optional lyrics.
- [x] Bundle CPU and Vulkan engines for ACE-Step GGUF, MiniMax GGUF, Stable Audio 3 and local artwork. Verify downloaded weights before use.
- [x] Search the offline catalog by model, device and backend, including music, speech, artwork and stem separation.
- [x] Choose, enable and disable local models individually. Preserve files, saved settings, library tracks and queued takes.
- [x] Discover existing ACE installations and cached model files. Check prerequisites and show download size and disk space before setup.
- [x] Configure a separate runtime, verify model checksums, resume transfers and repair damaged installations.

## 8 · DJ sets

- [x] Plan a set from a description, a target runtime and optional intro, middle and ending notes.
- [x] Preview the energy curve, running order and individual prompts. Edit titles and arrangements or request suggestions from OpenRouter.
- [x] Render one track at a time, preserve playlist order through retries and ask before generating extra cloud tracks.
- [x] Measure the recordings, balance levels and crossfade into a separate stereo FLAC with a verified duration.
- [x] Play the mix, jump to transitions, audition the originals and export audio with a portable playlist, cue sheet and track list.

- [x] Turn an existing playlist into a continuous mix with cue points and optional target duration.
- [x] Keep older mixes available after an edit, another mix, a queue cleanup or a playlist deletion.

## 9 · Organize the library

- [x] Compose above a playlist and retain its destination when switching prompts or returning to Studio.
- [x] Create a playlist from the destination picker and keep a separate destination for every queued batch.
- [x] Find unfiled music and filter by playlist, source, genre, format and file status.
- [x] Manage single tracks and groups, preview title numbering, merge tags and undo an entire metadata edit.
- [x] Check for missing or changed files in the background and relink matching files in a chosen folder.
- [x] Restore or remove several Trash entries without deleting their audio files.

## 10 · Broadcast

- [x] Stream the [broadcast queue](docs/broadcast.md#build-your-broadcast-queue) to Icecast, YouTube or X. Simulcast to any combination of destinations with independent status, retries and stop controls.
- [x] Append songs, playlists and speech without interrupting playback. Reorder or clear upcoming entries, undo edits and listen privately in the bottom player.
- [x] Preview party effects, radio designs and custom cover art. Choose a screen or draw a region before going live.
- [x] Keep credentials in memory or the desktop keyring. Review the destinations and source before connecting.
- [x] Control [monitor and audience volume](docs/broadcast.md#set-your-levels) independently, preview stereo levels, protect peaks and keep the broadcast running through device changes.
- [x] [Talk over music](docs/broadcast.md#talk-over-music) with opt-in mic and desktop channels, independent levels and automatic or manual music ducking.
- [x] Set the cut with a slider, presets or an exact dB value. Tap or hold Talk over and adjust the fade times.
- [x] Perform [voice drops](docs/broadcast.md#play-a-voice-drop) on named soundboards, audition privately and queue a clip between songs.
- [x] Stream [MP4 video](docs/broadcast.md#stream-an-mp4) with looping, seeking, frame controls and optional soundtrack audio.

## 11 · Auto DJ

- [x] Mix existing playlists live and let listeners bring the next track in early.
- [x] Include Balanced, EDM, Festival, Lounge, House, Pop, Hip-hop and Ambient with remembered adjustments for each profile.
- [x] Align measured beats, match nearby tempos while preserving pitch, balance levels and skip quiet edges.
- [x] Keep playlist order or choose the next song using tempo, key and energy. Respond to changes in the queue.
- [x] Reuse linked vocals and bass from saved separations. Support regular tracks without a model.
- [x] Run separate Auto DJ mixes in the private player and the broadcast queue. Keep local EQ and Party mode independent of the stream.
- [x] Keep [playlist voice-overs](docs/auto-dj.md#place-voice-overs-in-a-playlist) with their songs during ordinary playback and Auto DJ.

## 12 · Podcasts and radio

- [x] Start with a brief, a supplied script or recorded audio. Support one, two or three named hosts.
- [x] Write with Omarchy, Ollama, a local endpoint, OpenRouter or the user’s Claude Code, Codex or Gemini tools.
- [x] Offer Neutrino-2, Google Gemma 4 E4B, Qwen3 4B, Qwen2.5 VL 7B and Llama 3.2 3B alongside installed Omarchy text services. Check local files, install missing writers on request and remember context choices.
- [x] Release the writer and its GPU allocation when a draft completes, fails or stops. Verify the handoff to ACE Flash.
- [x] Read public articles, feeds, NewsAPI or Tavily results with a source review and citations.
- [x] Install Kokoro, Qwen3-TTS and Chatterbox Turbo locally. Preview voices and choose CPU rendering.
- [x] Place station IDs, dialogue and voice recordings after a track or over its intro or outro with automatic music reduction.
- [x] Keep the continuous master, playlist, individual speech clips, script and timing for every episode.
- [x] Filter music, speech and shows separately. Correct the media type of one file or a selection.
- [x] [Save a voice preview](docs/podcasts.md#save-a-voice-over) as a standalone FLAC and send it to a playlist or pad.

## 13 · Generation controls and housekeeping

- [x] Choose random, fixed or consecutive seeds for local takes and DJ sets. Preserve zero and the seed mode in saved prompts.
- [x] Choose random or fixed seeds for cover art and for speech engines with sampling.
- [x] Search saved prompts and filter by genre and model at the same time.
- [x] Start, stop and restart local music models. Pause waiting work after a memory failure.
- [x] Show a readable cause and recovery steps, with technical details available to copy.
- [x] Clear waiting jobs, covers, playback, error logs, queue history, listening dates and local API usage selectively.

## Setup, help and distribution

- [x] Walk a new user through setup, Studio, Podcast, library tools, playback, DJ features, broadcasting and preferences. Link directly to writer and speech setup. Support skipping and replay. Resume a paused tour on the same chapter after updates.
- [x] Search feature guides and shortcuts offline. Keep the GitHub keyboard reference in sync with the app.
- [x] Show the developer, website, X link, version and update state in About.
- [x] Show an update notice in the sidebar. Offer a restart when playback, broadcasts and running tasks permit.
- [x] Publish signed Linux builds after successful tests on main. Let users opt into Beta and return to Stable without an automatic downgrade.
- [x] Document installation, removal, troubleshooting and the scope of contributions.
- [x] Offer a [Nix package](docs/install.md#nixos-and-nix) and development environment for x86_64 Linux.

## Verification

Run `bin/test` before installing a new build. Test fixtures and generated listening samples stay outside Git.

| Workflow | How to verify |
|---|---|
| Library, review, editing and recovery | `bin/test` runs isolated desktop, interaction, Rust, command-line and file-picker suites. |
| [Cover art](docs/artwork.md) | `python3 -B tests/render_artwork.py ./build/gen-tracks --both` checks both installed models, worker cleanup, PNG receipts and embedded FLAC artwork in a temporary library. |
| [Cloud providers](docs/cloud.md) and recovery | `bin/test` uses simulated API replies and [Agent DJ fixtures](tests/test_hermes.py). Live generation requires a configured account and can consume credits. |
| [Local models](docs/local-models.md) | `bin/test` covers setup, interrupted and invalid files, toggle state and the five-minute limit. [Local render check](tests/render_minimax.py) verifies stereo output and worker cleanup on CPU and GPU. |
| [DJ sets](docs/dj-sets.md) | `bin/test` checks the planner, mixer, queue and export. The [desktop render check](tests/render_dj_set.py) can run an entire set on a local GPU with `--render`. |
| [Players and party mode](docs/player.md) | The interaction suite checks seeking, EQ, remembered settings, all eight scene shortcuts, live frame changes, queue looping and reduced motion. |
| [Auto DJ](docs/auto-dj.md) | `bin/test` checks the controls and [measures live transitions](tests/test_autodj.py) using synthetic signals, including saved stems, tempo, pitch, loudness and missing files. With the Hybrid Demucs weights and a compatible TorchAudio runtime (available through managed setup), `python3 tests/test_autodj.py ./build/gen-tracks --separate` also separates two test signals on the CPU and mixes the saved parts. |
| [Broadcast](docs/broadcast.md) | `bin/test` runs the queue and private player together and checks [local recordings](tests/test_broadcast.py) for preview audio leaking into the show. Set `GEN_TRACKS_TEST_FULLHD=1` for 1080p. Screen selection requires an isolated Wayland display and portal. |
| Onboarding and Help | `bin/test` checks tour progress, existing libraries, feature search, shortcuts and synchronization with [the guide](docs/help.md). |
| Updates | `bin/test` checks signing, staging, replacement, rollback files, uninstall boundaries and damaged downloads. See [release operations](docs/releases.md). |
| [Podcast and radio](docs/podcasts.md) | `bin/test` exercises the show editor, source and writer adapters, script parsing, media filters, cancellation, timing and measured music levels. The [sample project](docs/podcasts.md#command-line) tests local speech on CPU. |
| [Queue and seeds](docs/manual.md#queue) | `bin/test` checks different seed policies, prompt filters, cleanup boundaries and recovery using an isolated worker that simulates a startup failure. |
| Upgrade from 0.1 through 0.15 | `python3 tests/upgrade.py /path/to/old-binary ./build/gen-tracks` creates a temporary library, checks migration and restores it to a new directory. |
| Sequential generation with a reference | [Desktop render check](tests/render_studio.py) submits two XL SFT takes, verifies their order, settings and playlist, then inspects the FLACs. |
| Model comparison and variation | [Comparison check](tests/render_compare.py) renders one prompt with three models and creates a linked variation using the first take as reference. |
| Extension and replacement | [Region check](tests/render_changes.py) compares the original samples outside the edited region. |

The [development guide](docs/manual.md#development) lists the commands for GPU checks. Use original source audio you have permission to process.
