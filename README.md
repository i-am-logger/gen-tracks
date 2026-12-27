![Studio with Copper Harbor selected as the destination for three new tracks](docs/studio.png)

# Gen Tracks

[Media manager](docs/media-manager.md) · [Cover art](docs/artwork.md) · [Players, EQ and party mode](docs/player.md) · [Auto DJ](docs/auto-dj.md) · [DJ sets](docs/dj-sets.md) · [Broadcast](docs/broadcast.md) · [Local model setup](docs/local-models.md) · [Cloud setup and API usage](docs/cloud.md) · [Development roadmap](ROADMAP.md)

Gen Tracks is a Rust music studio for Omarchy. Write a prompt, generate a batch on your GPU or with a cloud provider, listen to each result and keep the takes you like in playlists. The Qt Quick interface follows the desktop theme and text size. The screenshots use a demonstration library. You can change the accent, density and corners in **Settings → General → Appearance**.

## Make a track

**First run** — Press **Ctrl + Alt + M** to open **Local models**. Choose a model, review its download size and terms, then select **Download and enable**. Gen Tracks checks your existing files first. You can also [connect a cloud provider](#connect-a-cloud-provider).

1. Launch **Gen Tracks** from **Super + Space**. Press **Ctrl + N** and describe the music. For example, try *Soft electric piano, a loose halftime beat and brushed cymbals. Let the bass enter after a sparse intro.* Choose a title and genre, or leave them open.
2. Select a model and duration. **Ctrl + M** opens its settings. For local models, uncheck **Remember for this model** to tune only this draft. The sliders icon beside the duration opens the same controls.
3. Use **Ctrl + D** for tempo, key, target duration, a destination playlist and a starting seed for local models. For vocals, use **Ctrl + L** to enter lyrics and select a language.
4. Set **Tracks** to 1–100 and press **Ctrl + Enter**. A batch renders **one take at a time**. Each finished track is ready to play immediately. Local batches can use consecutive seeds or different random seeds. Cloud batches ask for confirmation before the first take.
5. Click a cover to play, click a waveform to seek, or choose **Track info** from the track menu. **F2** opens its editor. Choose **Reuse prompt** to load a previous take's settings or click the bookmark to keep a named prompt.

## Choose or generate cover art

For your own image, select one or more tracks, press **F2** and click **Choose image**. You can also drop a local PNG, JPEG or WebP onto the collection to preview a square crop. Use **Ctrl + Shift + A** to give an album a shared cover.

Press **Ctrl + Alt + G** to [preview and generate covers](docs/artwork.md). **FLUX.2 klein 4B** is the default. **Qwen-Image** is available for a longer render. Try your own prompt, compare takes and click **Use cover**. Each render saves a 1024 × 1024 PNG in your music output folder under **Artwork**. Go to **Settings → Local models → Artwork models** to manage downloads, change the default or enable automatic covers after music generation.

## Generate into a playlist

Select a playlist in the sidebar or create one with **Ctrl + Shift + N**. Empty playlists open Studio automatically. On a playlist with tracks, use **Create** or **Ctrl + N** to write a prompt above the recordings. **Hide Studio** gives the full page back to your playlist.

The checkmark in the sidebar and the menu beside the track title show where new tracks will go. Pick a different playlist, **New playlist** or **Library only** there. The destination stays with your draft across navigation, prompt changes and restarts. Each batch keeps the destination you chose when you submitted it. Smart playlists update from their rules and are excluded from the destination menu.

## Manage media

Open **Media manager** with **Ctrl + 8**, or choose **Manage tracks** from a playlist menu. Filter by playlist, source, genre and format. Select **No playlist** to organize loose tracks. Check individual rows, Shift-click a range, or press **Ctrl + A** to select the filtered results.

**F2** opens the single-track editor or the bulk editor. Preview numbered titles, add tags, change credits and undo a group edit in one step. You can also manage playlists, export, archive, restore, check for missing files or reconnect moved recordings. See the [Media manager guide](docs/media-manager.md).

## Mix a playlist live

Open a playlist with two or more songs, press **Ctrl + Shift + D** and choose **Start Auto DJ**. Select Balanced, EDM, Festival, Lounge, House, Pop, Hip-hop or Ambient. Festival starts with Smart order enabled to favor energetic tracks with compatible keys and tempos. Each profile remembers your adjustments.

![Auto DJ with the Festival profile and live mixing controls](docs/auto-dj.png)

The second deck cues the next track while you listen. Use **Mix now** to bring it in early. Auto DJ can use saved vocals and bass from **Separate stems**. It also works with full recordings and uses no generation credits. The same mix plays through Party mode and Broadcast. The [Auto DJ guide](docs/auto-dj.md) explains the controls, preparation and tempo limits.

## Create a DJ set

To mix existing recordings, open a playlist with at least two active tracks and choose **DJ set**. Check the order, adjust the crossfade, then choose **Create mix**. It runs locally with no generation or API charges. For new music choose **Generate DJ set** there or open **DJ set** in Studio.

Try *90 minutes of rolling deep house at 122 BPM. Start with sparse piano and a quiet pulse. Build to a peak with hand drums and warm bass. Bring back the piano and let the drums fade.* You can also enter the three sections separately.

![DJ set planner showing a one-hour set, three section notes and a 13-track energy curve](docs/dj-set.png)

1. Choose a model, set a name and check **Length**. The duration you select takes priority over the prompt. **Mix settings** adjusts the tempo, key, track length and transition length.
2. Choose **Review set**. Expand a row to read the prompt or click its pencil to change the title and arrangement. **Create set** generates instrumental tracks one by one. Each goes into the playlist as soon as it finishes.
3. Open the playlist. **Play mix** plays the continuous FLAC. **Cue points** jumps to each transition and lets you audition the individual recordings. Use **Export DJ set** for a portable copy of everything.

With five-minute tracks and 16-second crossfades, the planner requests 13 tracks for an hour or 19 for 90 minutes. The mixer checks the final duration to the sample. Read the [DJ set guide](docs/dj-sets.md) for timing, optional OpenRouter ideas, recovery and command-line examples.

## Connect a cloud provider

1. Open **Settings → Cloud** with **Ctrl + Alt + K**. Save a key for ACE Cloud, Google Lyria, ElevenLabs or OpenRouter. **Test** checks the connection without creating a track or text. The optional ACE subscription connection uses Agent DJ on Hermes over SSH.
2. In **Studio**, open the model selector and choose **Cloud models**. Set the number of tracks, review the provider and any batch estimate, then confirm. Lyria 4 can use up to 30 seconds of instrumental reference audio if you approve the upload.
3. Open **API usage** with **Ctrl + Alt + U** to see requests, generated audio, tokens, credits and costs by model. Provider-reported amounts and list-price estimates are shown separately.

The [cloud guide](docs/cloud.md) covers setup, model limits, what gets sent, retrying a download and checking costs. Local generation remains the default.

### Write a prompt or draft lyrics

**Enhance** (**Ctrl + J**) turns a short idea into an editable description. Pick either installed ACE-Step 5Hz language model. You can choose to use the suggested tempo or key, shorten an overlong description with **Fit prompt**, or keep your draft. The first request loads the tokenizer and weights, which can take a minute.

For vocals, choose **Ctrl + L → With vocals → Draft lyrics**. Describe the story and mood. Apply a draft, then use **Section** to insert headings and the arrows to move the current section. Existing words are kept by default when adding another draft. The lyric editor only updates Studio when you press **Apply**.

**Ctrl + Shift + J** opens **Suggest tags** for the selected recording. ACE-Step Turbo encodes the central minute of audio or the whole file if shorter. The 5Hz model describes the recording. Gen Tracks looks for genre, mood and instrument names in that description. Suggestions can vary. Choose a genre, edit the suggested tags, then save in **Edit track**. Existing tags are merged and an existing genre stays selected by default. The local tools share the queue’s render lock. Audio tag suggestions always run locally.

For text help from **OpenRouter**, open **Enhance** or **Draft lyrics**, select **OpenRouter** and choose a text model. Search the catalog, filter for free models or type a model ID. **Send to OpenRouter** shares your idea and the writing instructions. Review and edit its response before pressing **Apply**. Generating the music is a separate step.

### Guide a new track with a recording

Press **Ctrl + R** or drop one local file on the upper part of Studio. Choose a file or a track from your library, preview it, then select **Use reference**. You can also open a track's ••• menu and choose **Use as reference**.

Leave the excerpt switch off to let ACE-Step sample the recording. Turn it on to pick a specific 30 seconds by clicking the waveform or setting the start time. Use the prompt to describe the new arrangement, sound and mood. A reference guides the sound of a new composition. It does not guarantee the same notes, timing or voice.

Use recordings you own or have permission to use. Keep the source file available until the batch finishes. A reference selected from disk stays separate from the library unless you also import it.

![Selecting and auditioning a 30-second excerpt in the reference dialog](docs/reference.png)

### Local models

Open **Settings → Local models → Music models** to see what is available on this computer. Choose **Use** to switch the Studio draft. Each switch controls whether a music model is available for new jobs. Turning it off keeps the model files, your music and queued songs. Local setup runs in the background. You can stop it and resume incomplete downloads.

![Local models showing the MiniMax Music 3 selection, GGUF download and five ACE switches](docs/local-models.png)

| Selection | CLI ID | Default steps | Style reference | Best starting point |
|---|---|---:|---|---|
| MiniMax Music 3 | `minimax` | 30 | No | W4A8 text encoder and INT8 diffusion, up to 5 minutes |
| MiniMax Music 3 GGUF | `minimax-gguf` | 30 | No | Native CUDA runner with adaptive cache precision, up to 5 minutes |
| ACE Music Flash | `flash` | 16 | No | Sketching from text and previewing during a render |
| ACE-Step Turbo | `turbo` | 8 | Yes | Quick iterations with or without a recording |
| ACE-Step XL SFT | `xl-sft` | 50 | Yes | Higher-quality passes with adjustable guidance |
| ACE-Step XL Turbo | `xl-turbo` | 8 | Yes | Larger checkpoint at a low step count |
| ACE-Step SFT | `sft` | 50 | Yes | Fine control with the smaller SFT model |

MiniMax accepts prompts, instrumentals and lyrics for tracks from 10 to 300 seconds. **Fill requested duration** is on by default for instrumentals. Turn it off to let the model end a take early. A vocal take can finish before its target. See the [local setup guide](docs/local-models.md) for requirements, file sizes and model sources.

For a local audio reference, select one of the enabled ACE-Step models in the reference dialog. Remove the reference to return to Flash or MiniMax. With streaming enabled and a requested length of at least 30 seconds, Flash offers a short preview if it produces enough audio before completion.

The available controls depend on the model. They include steps, sampler, guidance, timestep shift, temperature, top P, top K, meter, language model planning, normalization and Flash streaming. Turbo's guidance is fixed. ACE accepts requested durations of 10 to 600 seconds. Rendered durations can vary slightly. Long tracks need more GPU memory and time.

### Variations and model comparisons

Press **V** on a take to create a linked variation. This brings the original settings into the studio, clears the seed and keeps the source available under **Versions**. When an imported track has no prompt, Gen Tracks sets it as the reference for an installed ACE-Step model and waits for your description. Click the source label in the draft to unlink it. **Reuse prompt** keeps the original seed and starts an independent draft.

To compare local checkpoints, enter a prompt and open the model menu, then choose **Compare models** (**Ctrl + Shift + G**). The count is per model. A batch can have up to 100 tracks in total. The queue groups takes by model to limit checkpoint changes. Each model receives the same seed for a given take number. Models interpret seeds differently, so listen for changes in the arrangement as well as the sound.

Press **Ctrl + H** to browse a track’s source, variations, batch mates and references. Use **Compare** beside another version to audition the pair. These links survive clearing queue history.

### Queue

Press **Ctrl + 3** for progress, take numbers, seeds and error details. Move a waiting take to the front, pause after the current take, cancel individual takes, or retry with the same recipe. Queued takes keep the model settings they had when submitted. Two consecutive failures pause remaining work for review.

The queue shows elapsed times and approximate time remaining. A speed of 2× means two seconds of audio for each second spent rendering. Estimates use the ten most recent successful jobs for each model, including model loading. They appear once each pending model has history. Changes in tuning, clip length and other GPU workloads affect these estimates. Clearing queue history also clears speed estimates.

Look for **Local models idle** in **Queue** to confirm this library has released its model processes. During a render the same row shows the model, its process ID and the RAM and VRAM used by the model and all its helpers. Select the information button for a breakdown by process. **Pause queue** lets the current take finish and releases the worker. You can also run `gen-tracks resources --json` in a terminal. See [Checking model memory](docs/local-models.md#checking-model-memory).

The panel also shows available RAM when idle and free space on the output drive. With NVIDIA’s `nvidia-smi` available it shows overall GPU memory, load and temperature on the first device. It refreshes while the queue is in focus and a job is active. Turn on **Notify me when a batch finishes** in Settings for on-device desktop notifications via `notify-send`. Notices include only counts.

When you close the window during a render, **Finish and quit** lets the background process finish active work and any unpaused queue. Keep the computer signed in. Opening Gen Tracks again follows the current render. A killed render is marked interrupted on recovery and can be retried. Waiting jobs persist in SQLite.

## Review takes

Open **Review** with **Ctrl + 6**. Click the star next to any track or press **R** to rate it and choose a decision. The same controls work with a multi-selection. A rating and a review decision are independent. You can shortlist an unrated track. Use **Highest rated** in the sort menu to bring your best takes to the top.

Archived tracks are hidden from the main library, normal playlists and their exports. Choose **Review → Archive** to play them, then press **U** to return one to the unreviewed list. Their files and playlist positions stay intact. Keyboard actions apply to the selected tracks or the current visible track. Without a selection they use the first visible track.

### Compare takes

![Matched model takes in the synchronized A/B player](docs/compare.png)

Select two tracks and press **Ctrl + B**, or choose **Compare** from the review page. The two menus let you change takes without leaving the comparison. Press **A** or **B** to hear the same point in either take, **Space** to pause and the arrow keys to move five seconds. Click a waveform to jump directly to that take. The stars and trophy save ratings and winners to your library.

Choose **Compare with reference** from a generated track’s menu to audition its source. A selected 30-second excerpt starts at the offset saved with the prompt. Playback and loudness measurements cover the common length of the two recordings. **Match loudness** uses FFmpeg’s integrated EBU R128 levels and attenuates the louder side during the audition. Neither the files nor play counts change.

### Audio analysis and duplicate review

Press **Ctrl + Shift + I** to measure integrated loudness and estimate tempo and musical key. These results are suggestions. **Fill missing tags** leaves existing tempo and key values in place. Opt in to replace them, then undo with **Ctrl + Z** if needed. Tempo estimates can follow a half-time or double-time pulse. A track with weak tonal or rhythmic cues may have no estimate.

**Find similar tracks** scans the active library locally. It compares the whole decoded stream for matching audio, then suggests possible duplicates and other tracks with similar timbre, rhythm or pitch content. Click **Compare** to check by ear. Nothing is removed automatically. The similarity features and estimates use up to three minutes of audio per track. Measurements are cached until the source file changes.

The analyzer uses [RustFFT](https://docs.rs/rustfft/latest/rustfft/) for spectral analysis, [tonal profile correlation](https://www.humdrum.org/tool/key/) for key estimates and the [FFmpeg hash muxer](https://ffmpeg.org/ffmpeg-formats.html#hash-1) on decoded audio for matching.

### Edit audio

Select a track and press **Ctrl + T**. Click the waveform to move the closest edge, or enter times in tenths of a second. Trim to the selection, split at one point, repeat a selection up to 16 times, or join it to another track. Selecting two tracks and choosing **Join** starts with both tracks in selection order.

Use fades independently, or turn on **Mastering & EQ** to adjust three frequency bands and loudness from −24 to −9 LUFS. The presets set starting values you can change. Normalization uses two passes. **Preview edit** plays the actual rendered audio. With a split you can audition each part. Changes discard that preview and saving an unchanged preview uses the same render.

The editor creates 48 kHz stereo FLAC files under **Edits** in the output folder. Each result has its own library entry and a link to its source in **Versions**. Original recordings stay in place. Credits and cover art carry over, ratings and review decisions start fresh.

### Extend or regenerate a section

Select an original recording you can use and press **Ctrl + Shift + T**. Choose **Extend ending** or **Replace section**. Enter a prompt for the new part, audition the source, pick an installed ACE-Step model and set the number of takes. The settings button overrides the model for this batch. Studio drafts and saved defaults stay intact.

Based on the [ACE-Step repaint workflow](https://github.com/ACE-Music/ACE-Step-1.5/blob/main/docs/en/Tutorial.md), edits span 3–90 seconds. Leave a second or more of musical context when replacing a section. The app passes up to 20 seconds of audio on either side to the model, with language planning disabled. Keep the completed track within ten minutes. On a 48 kHz stereo source, the 40 ms crossfades are inside the selection, or overlap the last 40 ms for an extension. The source file stays untouched. **Versions** links the new results.

### Separate vocals and instruments

Press **Ctrl + Shift + S** to preview either vocals with a backing track or vocals, drums, bass and other instruments. Switch between stems at the same playback position. **Save stems** writes the selected set to the **Stems** directory as linked 44.1 kHz stereo FLACs. The process can use the CPU while the generation queue owns the GPU. Results are estimates and can contain sound from other instruments.

The separator uses the Python environment in ACE-Step and the [TorchAudio Hybrid Demucs model](https://docs.pytorch.org/audio/stable/tutorials/hybrid_demucs_tutorial.html). Gen Tracks does not download weights. Put the [official 335 MB checkpoint](https://download.pytorch.org/torchaudio/models/hdemucs_high_trained.pt) at `~/.cache/torch/hub/torchaudio/models/hdemucs_high_trained.pt`, or point `GEN_TRACKS_DEMUCS` to it. The app checks its SHA-256 before loading. The cache also respects `TORCH_HOME` and `XDG_CACHE_HOME`.

## Broadcast a set

Open **Broadcast** in the sidebar or press **Ctrl + 9**. Play your queue, a playlist or a finished DJ mix. Set up Icecast, YouTube, X or any combination, check the preview and confirm **Go live**. Icecast receives audio. YouTube and X share the same video feed. Choose from eight party effects, nine radio themes, an image, a screen or a rectangle you draw on the shared display.

The [broadcast guide](docs/broadcast.md) covers server addresses, stream keys, visibility, screen sharing and upload bandwidth. Speaker mute is local. The broadcast follows the main player and its EQ.

## Listen and organize

![Album grid with the track inspector, original prompt and playback controls](docs/library.png)

- Open a track’s **•••** menu or right-click its row. **Versions & prompts** includes variations and saved generation details. **Audio tools** includes editing, extension, separation, analysis, tags and lyric timing. Arrow keys navigate the groups and Escape goes back.
- Import audio files or a folder, or drag them into the lower part of Studio. Imports are indexed in place. Keep the source paths available.
- Search across titles, artists, albums, tags, notes, tempo, keys, prompts, lyrics and timed lines. Use words from different fields together. Filter by genre or model, including **Imported** for audio without a generation model. Switch between a waveform list and an album grid with **Ctrl + G**.
- Edit title, artist, album, genre, tempo, key, tags, notes and cover art. Embedded pictures are read on import. Pick a built-in cover or a local PNG, JPEG or WebP. The library keeps a square JPEG copy of custom art.
- Choose **Save as smart playlist** inside the search field or press **Ctrl + Shift + M**. It starts from the current search and filters. Combine genre, generation model, album, rating, review status, favorites, keywords and tempo limits. All criteria must match. Changes to a track update the list immediately. New tracks qualify automatically. Edit rules from the playlist menu.
- To create an album, select tracks and press **Ctrl + Shift + A**. Enter a name and optionally apply an artist or cover. Leave those blank to preserve individual credits and artwork. The **Albums** view (**Ctrl + 7**) groups tracks by the exact album name. Changes affect library metadata and future exports.
- Create playlists with **Ctrl + Shift + N**. Use **Ctrl + P** on a selection to add tracks. Drag the handle in an unfiltered playlist in **Playlist order**, or use **Playlist actions → Move up** and **Move down**. The playlist menu can rename, export or delete it. Deleting a playlist keeps the tracks.
- Click the heart to save favorites. Shuffle, repeat, skip and seek in the bottom player while browsing or generating. Desktop media keys work through [MPRIS](https://specifications.freedesktop.org/mpris/latest/Player_Interface.html) after library playback starts. Temporary previews stay out of play history.
- Metadata changes and Trash are library operations. Renaming a track leaves the source filename and its embedded tags intact. Restore a track from Trash or remove its entry permanently while keeping its audio on disk.
- Press **Ctrl + Shift + E** to export selected tracks, or all visible tracks when nothing is selected. Choose a new folder name and use fields such as `{number} - {artist} - {title}` for filenames. The playlist menu also exports copies in playlist order. Duplicate names get a number. A folder appears only after all tracks export successfully.
- **Ctrl + E** writes a new FLAC, 320 kbps MP3, 24-bit WAV or JSON recipe. MP3 and FLAC include cover art. WAV supports fewer tags. Files are published atomically to a fresh name. M3U8 playlists refer to local audio paths. JSON recipes may contain your lyrics, prompt, settings and reference path.

### Mini player and equalizer

![Six mini players showing the same track](docs/mini-players.png)

Press **Ctrl + Shift + Space** to open the mini player. Click the palette to preview all six designs or use **1–6** to choose Studio, Amp 98, Cassette, Orbit, Horizon or Vinyl. Press **T** to cycle. Drag Orbit’s illuminated ring to seek, watch the reels turn on Cassette or read the low and high frequencies on Vinyl’s twin meters. Right-click the player or press **M** for more controls. Both windows share playback and the same queue.

Open **EQ** or press **Ctrl + Alt + E** to adjust the preamp and ten frequency bands as you listen. Try a preset or make a custom curve. The EQ starts off and only affects library playback. Your recordings and exports stay unchanged.

### Party mode

![Party mode showing a preview of each of the eight visual effects](docs/visuals.png)

Choose **Party mode** from a playlist menu, or press **F10** to loop the current queue. Click the scene name or press **G** to open the gallery. Keys **1–4** select Eclipse, Opal, Warp and Aurora. Keys **5–8** select Halo, Silk, Prism and Terrain. A saved choice carries over from previous versions.

Press **V** for the next effect, **A** to rotate effects every 30 seconds or **H** to hide the controls. **Esc** closes the gallery first, then leaves party mode while playback continues. See the [player guide](docs/player.md) for controls, audio requirements and graphics support.

### Full-screen playback

![Full-screen player showing cover art, live spectrum and transport controls](docs/now-playing.png)

Press **F11** to enter the full-screen player and **Esc** to return. Click the waveform to seek. Toggle the live frequency display with **Visualizer**. The mini player, EQ and full-screen views share a single spectrum analyzer that reads the playback stream. The lyrics view follows the current line when timings are available. Click a timed line to jump to it. You can also read untimed lyrics from a generation recipe.

### Time lyrics

Select a track and press **Ctrl + Shift + L**. Open a UTF-8 LRC or text file or paste your own words. With plain text, place the cursor on the first lyric and press **Ctrl + Space** to play. Tap **Ctrl + Enter** at the beginning of each line. You can edit timestamps directly. Save to the library or remove timings by clearing the text. **Ctrl + Z** undoes the change.

Gen Tracks accepts timestamps like `[00:14.2]`, `[00:14.25]` or `[00:14.250]`. It treats positive LRC offsets as earlier playback of the text. Select **LRC** in **Export a copy** to save a file. Timing changes keep both the recording and the original generation lyrics intact.

### Appearance

Press **Ctrl + .** or choose **Settings → General → Appearance**. Try a custom accent color or keep Omarchy’s live accent. **Compact**, **Balanced** and **Spacious** adjust list height, covers and grid spacing. The preview follows the selected track. You can also round the corners or reduce interface motion. **Save** applies these choices to this library. **Cancel** restores the previous look. **Reset** previews the desktop defaults.

## Shortcuts

| Keys | Action |
|---|---|
| Ctrl + 1 / 2 / 3 / 4 / 5 | Studio, all tracks, queue, favorites, saved prompts |
| Ctrl + 6 / R | Review collection / Rate current track or selection |
| Ctrl + 8 | Media manager |
| Ctrl + 9 | Broadcast |
| 1–5 / 0 | Give stars / Clear rating |
| S / W / A / U | Shortlist, mark winner, archive or return to unreviewed |
| Ctrl + N / Ctrl + Enter | Focus prompt / Generate |
| Ctrl + R / M / D / L | Reference, model settings, track details, vocals and lyrics |
| Ctrl + K or Ctrl + F | Search |
| Ctrl + Shift + P | Quick actions, playlists, albums and track playback |
| Ctrl + Shift + L | Time lyrics |
| Ctrl + J / Ctrl + Shift + J | Enhance prompt / Suggest tags from audio |
| Ctrl + Alt + M | Local models and downloads |
| Ctrl + Alt + G | Choose or generate cover art for the current track or selection |
| Ctrl + Shift + D | Mix a playlist live with Auto DJ |
| Ctrl + Alt + D | Mix the open playlist or plan a new DJ set in Studio |
| Ctrl + Alt + K / Ctrl + Alt + U | Cloud API keys / API usage |
| Ctrl + Shift + S | Separate vocals and instruments |
| Ctrl + Shift + T | Extend or replace a section |
| Ctrl + T / Ctrl + Shift + I | Edit audio / Audio analysis |
| Ctrl + Shift + E | Export selection or visible tracks |
| Ctrl + Shift + M / Ctrl + Shift + A / Ctrl + 7 | Smart playlist / Create album / Albums |
| Ctrl + Shift + G | Compare models |
| Ctrl + B / Ctrl + H / V | Compare takes / Versions / Create variation |
| Ctrl + O / Ctrl + Shift + O | Import files / Import folder |
| Ctrl + G | List or grid |
| Ctrl + Click / Shift + Click | Toggle a track / Extend selection |
| Ctrl + A / Esc | Select all visible tracks / Exit selection |
| Ctrl + Shift + N / Ctrl + P | New playlist / Playlist membership |
| Ctrl + I / F2 / Ctrl + E | Track info / Edit metadata / Export |
| F11 / Esc | Full-screen player / Return |
| Ctrl + Shift + Space | Toggle mini player |
| T or 1–6 in the mini player | Cycle themes or pick one directly |
| M or right-click in the mini player | Show player controls |
| Ctrl + Alt + E | Playback equalizer |
| F10 | Toggle party mode |
| G or 1–8 in party mode | Open the visual effects gallery or choose a scene |
| V / A / H in party mode | Next visual effect / Auto / Hide controls |
| Space / ← / → | Play or pause / Seek back or forward 10 seconds |
| Ctrl + ← / Ctrl + → | Previous / Next |
| Ctrl + Z / Ctrl + Shift + Z | Undo / Redo library metadata edits |
| Ctrl + . | Appearance |
| F5 / Ctrl + , | Reload library and queue / Settings |
| F1 or Ctrl + ? | Keyboard shortcuts |
| Ctrl + Q or Ctrl + W | Close the window |

Playback shortcuts leave text fields alone while you type.

## Build and install on Omarchy

Use a current Rust toolchain (1.89 or newer), CMake 3.21+, a C++17 compiler, SQLite, Python, D-Bus, Qt 6.8+ with its Multimedia FFmpeg backend and FFmpeg with ffprobe. On Arch the packages are available through pacman. The build needs Qt's private GUI headers for offscreen rendering and the FFmpeg development libraries for encoding and publishing. Rebuild after a Qt update so the renderer matches the installed Qt version. Use an FFmpeg build with x264, AAC and LAME. The desktop file picker uses xdg-desktop-portal. On Wayland, screen sharing uses PipeWire and a ScreenCast portal such as xdg-desktop-portal-hyprland.

```sh
omarchy pkg add base-devel cmake rust sqlite dbus python curl git libsecret openssh \
    qt6-base qt6-declarative \
    qt6-svg qt6-imageformats qt6-multimedia qt6-multimedia-ffmpeg qt6-wayland ffmpeg adwaita-fonts
bin/build
bin/test
cmake --install build --prefix "$HOME/.local"
update-desktop-database "$HOME/.local/share/applications"
gen-tracks check --json
```

Run these commands in the project directory. If Rust is already installed via rustup, leave `rust` out of the package command. `bin/build` also searches `~/.cargo/bin`. Keep `~/.local/bin` on the launcher's PATH. The executable embeds the QML, translations, icons, preset artwork and the model bridges. Cloud requests use libcurl. Saving API keys requires `secret-tool` and an unlocked Secret Service keyring. The optional Hermes connection requires OpenSSH.

### Local models and storage

Choose a folder in **Settings → Local models**. The default is `~/Models`. Gen Tracks can set up one model at a time in `Gen-Tracks/` or use a compatible existing ACE installation. It only creates the chosen model families. Use trusted folders because Gen Tracks runs local programs from them.

The default layout supports the following folders.

```text
~/Models/
  Gen-Tracks/                      managed installations
    minimax/
    minimax-gguf/
    ace-step/                      shared by the four ACE-Step variants
    ace-flash/
    artwork/                       FLUX and Qwen-Image share a Vulkan runtime
  ACE-Music-V1-Flash/              optional existing installation
    bin/acemusic
    .venv/bin/python
    models/{lm-int4,dit,decoder}/
  ACE-Step-1.5/                    optional existing installation
    .venv/bin/python
    acestep/inference.py
    checkpoints/
      Qwen3-Embedding-0.6B/
      vae/
      acestep-5Hz-lm-{0.6B,1.7B}/
      acestep-v15-{turbo,xl-sft,xl-turbo,sft}/
  test_outputs/                    optional existing renders

~/Music/Gen Tracks/                new FLAC files
  Artwork/                         original generated PNGs
~/.local/share/gen-tracks/         SQLite library, artwork and private working files
```

The [local model guide](docs/local-models.md) covers NVIDIA drivers, build tools, space estimates, reuse and repair. `check` checks the files and tools without loading checkpoints. It cannot validate available VRAM or all Python packages. Local generation uses a CUDA-capable NVIDIA GPU on this setup. Cloud models work without local checkpoints. The [ACE-Step 1.5](https://github.com/ACE-Music/ACE-Step-1.5) adapter uses int8 weights and CPU offload. The Flash adapter starts a temporary local service on loopback. Rendering sets the Hugging Face and Transformers offline flags. Model installations and weights are separate from this project.

The first launch indexes audio in `test_outputs` when present, using the adjacent ACE reports for available prompts, genres, settings and seeds. Use **Settings → General → Rescan audio** after adding more files. Duplicate paths are skipped. The default data directory respects `XDG_DATA_HOME`. Override it with `GEN_TRACKS_HOME` for an independent library. `GEN_TRACKS_MODELS` and `GEN_TRACKS_AUDIO` set defaults until folders are saved in Settings.

For a backup, close Gen Tracks, allow background rendering to finish and copy the whole library directory along with your music and reference recordings. The database stores file paths. The player and file picker use desktop services. MPRIS shares normal playing-track tags, and the app keeps prompts, reference paths and preview audio out of the media session.

### Library backups

On the first desktop launch each UTC day with a populated library, Gen Tracks makes a private SQLite snapshot in the library’s `backups` folder. **Settings → Backups** lets you disable this and create **Back up now** snapshots. The seven most recent automatic copies are retained. Manual copies are never pruned. Backups include metadata, ratings, playlists, queue history, API usage, settings, prompts, lyrics, references by path and custom cover art. API keys stay in the desktop keyring. Keep a separate copy of generated and imported audio. Protect the snapshots like the original library.

To recover, choose a trusted snapshot and a **new** directory. The original library stays in place. The recovered queue starts paused. Cloud jobs waiting at backup time need fresh confirmation. A restored library has its own keyring entries. Open the recovered copy and verify the tracks and paths before using it as your library.

```sh
gen-tracks restore-backup "/path/to/manual-123456789.sqlite3" "$HOME/recovered-gen-tracks"
GEN_TRACKS_HOME="$HOME/recovered-gen-tracks" gen-tracks
```

## Command line

These commands run without a display. Adjust IDs and paths to match the library. The [cloud CLI guide](docs/cloud.md#command-line) includes provider IDs and consent flags.

```sh
gen-tracks check --json
gen-tracks import "$HOME/Music/Recordings" --json
gen-tracks list "ambient" --json
gen-tracks generate "Warm piano and brushed drums" --seconds 30 --model flash --compare turbo,xl-sft --count 2
gen-tracks generate "Soft brass finale" --model turbo --parent 1 --extend 15
gen-tracks generate "Muted percussive interlude" --model turbo --parent 1 --replace 7 13
gen-tracks playlist create "Auditions" --json
gen-tracks assist "Warm plucked strings and rain" --large --json
gen-tracks assist "Two friends building a canoe" --lyrics --language en --json
gen-tracks suggest-tags 1 --json
gen-tracks analyze 1 --similar --json
gen-tracks stems 1 --count 2 --json
gen-tracks edit 1 --lrc ./timings.lrc
gen-tracks export 1 ./saved-lyrics.lrc
gen-tracks edit-audio 1 --plan '{"mode":"trim","start":1.2,"end":15,"fade_out":0.5,"target":-16}'
gen-tracks backup --json
gen-tracks playlist smart "Finalists" --rules '{"min_rating":4,"review":"shortlist"}'

gen-tracks generate "Pulsing synth pads and soft live drums" \
    --title "Night Signals" --model xl-sft --count 3 --seconds 90 \
    --reference "$HOME/Music/my-recording.flac" --reference-start 12 \
    --settings '{"steps":50,"temperature":0.8}' --playlist 1 --json

gen-tracks queue --json
gen-tracks show 1 --json
gen-tracks edit 1 --title "Night Signals" --genre Synthwave --artwork ./cover.jpg
gen-tracks export 1 ./night-signals.flac
gen-tracks export-playlist 1 ./auditions.m3u8
gen-tracks mix-playlist 1 --crossfade 8 --plan --json
gen-tracks export-many ./finalists 1 2 --format mp3 --pattern "{number} - {title}"
```

Use `generate --enqueue` to submit without waiting. Use `pause` before staging a batch, then `resume` to run it. A single render lock covers every window and CLI process sharing a library. `retry ID` requeues a failed or canceled job. `generate` and `resume` write progress to stderr. Use `--help` on any command. `gen-tracks skill install` optionally installs the [agent command reference](docs/agent.md) under `~/.agents/skills/gen-tracks`.

## Development

Rust owns the library, queue, model workers, media processing and CLI. A C++ bridge connects Qt Quick, Qt Multimedia, D-Bus and the desktop file chooser. Embedded workers call the selected ACE, MiniMax or stable-diffusion.cpp runtime. The [contributor notes](docs/local-models.md#maintaining-the-catalog) explain the catalog and runtime pins. The English, Danish and Arabic interface catalogs live in `src/i18n`. Model errors may include English diagnostics from the local runtime.

```sh
bin/test
cargo fmt --all -- --check
cargo clippy --locked --all-targets -- -D warnings
/usr/lib/qt6/bin/qmllint --unqualified disable src/*.qml
```

The normal tests use temporary libraries, an offscreen window and real local audio decoders. They test local setup and switches, simulate cloud generation and interrupted downloads, and exercise usage receipts, reference uploads and the Hermes adapter. The [Auto DJ test](tests/test_autodj.py) checks audio levels, pitch, transitions, saved parts and recovery with synthetic signals. The [broadcast test](tests/test_broadcast.py) connects real encoders to three local receivers, decodes each signal and checks reconnection after a disconnect. These tests require no account or provider credits. To verify migration and recovery with a v0.1 through v0.10 binary, use `python3 tests/upgrade.py /path/to/gen-tracks-v0.10 ./build/gen-tracks`. The optional render checks run the actual local GPU models. The Studio check needs a recording at least 31 seconds long and checks two sequential XL SFT reference takes, their destination playlist and the local mix. The DJ check needs ACE-Step Turbo. Omit `--render` to verify queueing without running the model.

```sh
cargo test --locked engine::tests::local_render -- --ignored --nocapture
python tests/render_studio.py ./build/gen-tracks /path/to/my-own-recording.flac
python tests/render_artwork.py ./build/gen-tracks --both
python tests/worker_memory.py ./build/gen-tracks
python tests/render_dj_set.py ./build/gen-tracks --minutes 2 --render
python tests/render_compare.py ./build/gen-tracks
python tests/render_minimax.py ./build/gen-tracks --model minimax-gguf --seconds 10
python tests/render_changes.py ./build/gen-tracks /path/to/my-own-48khz-stereo.flac
```

[MIT license](LICENSE). The desktop shell uses the Omarchy app scaffold and an adapted [Omacut](https://github.com/omacom/omacut) file picker. Icons come from [Lucide](https://lucide.dev/license) under the [included terms](share/icons/LICENSE). See the notes on [preset cover art](docs/artwork.md) and [player materials, fonts and shaders](docs/player-art.md).
