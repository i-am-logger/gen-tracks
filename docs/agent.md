---
name: gen-tracks
description: Generate and manage original tracks in the local Gen Tracks library through its installed Rust CLI.
---

Inspect the library with `gen-tracks check --json`, `gen-tracks list --json` and `gen-tracks show ID --json`.
Use `gen-tracks models list --kind music --compatible --json` for this device. Check `ready`, `enabled`, `requires`, `downloadBytes` and `spaceNeeded`. Search the offline catalog with `--query` or `--device cpu,amd`. Omit `--compatible` to see why other models are unavailable.
Inspect `status.gpuDevices` in check output. The `shared` flag means system memory. For a requested GPU, set `GEN_TRACKS_GPU` to its PCI address or Vulkan ID for that command. A model can be installed (`ready`) while unavailable (`busy`). Check `deviceError` before retrying. Retry after GPU memory becomes available.
Built-in CPU and Vulkan music IDs are `gguf-turbo`, `gguf-sft`, `gguf-xl-sft`, `minimax-gguf`, `sa3-small` and `sa3-medium`. Stable Audio 3 makes 10–300 second instrumentals. The three ACE-Step GGUF models support audio references and section edits. The Python music IDs are `flash`, `turbo`, `xl-sft`, `xl-turbo`, `sft` and `minimax`. Artwork IDs are `flux` (default) and `qwen-image`.
For requested local setup, use `gen-tracks models install ID`. Built-in engines download and verify weights in the model cache. Python models can also need runtime code and dependencies. Use `models enable ID` or `models disable ID` for an installed model. Switching off preserves queued songs and files but cancels pending artwork for that model.
Use `gen-tracks cover --track ID --json` for a local cover from the saved track details. An optional `--prompt` overrides the suggestion. Use `--apply` when assigning the image to the track. The PNG stays under `Artwork` in the music folder. Inspect preferences with `gen-tracks models artwork --json`.
MiniMax Music 3 supports 10–300 seconds. Use `--settings '{"fill_duration":false}'` to allow an early instrumental ending. Vocal takes follow the model's ending. Both variants accept text and lyrics. Select ACE-Step for local style references or sections with lyrics.
Run `gen-tracks generate "original instrumental prompt" --model gguf-sft --seconds 60 --count 2 --json` for two sequential takes.
For local music or a DJ set, omit seed options for random seeds, use `--seed 42 --same-seed` for a fixed seed or `--seed 42` for consecutive seeds. Zero is valid.
Inspect `gen-tracks podcast voices --json` and `gen-tracks podcast models --json` for speech and writing options. For a supplied script, use `gen-tracks podcast script show.json --json`, then `gen-tracks podcast render reviewed.json --json` with the reviewed project. The result includes a master and a playlist. `gen-tracks podcast list --json` lists episodes. The podcast guide covers project fields, song placement and named hosts.
For an AI draft, use `gen-tracks podcast write show.json --json`. Use `--allow-network` for an authorized external writer or a requested online source search. Check the topic, notes and source excerpts before sending them to an outside service.
For a DJ set, preview `gen-tracks dj-set "90 minutes of deep house" --model turbo --title "Night Ferry" --intro "Quiet piano" --middle "Peak percussion" --ending "Return to piano" --plan --json`. Report the runtime, model and planned track count. Remove `--plan` to generate the requested instrumental playlist and continuous mix. Use `--minutes` for an explicit duration. Keep the chosen model and seed for reproducibility.
Use `gen-tracks export-dj-set MIX_TRACK_ID /new/folder --format flac` for the mix, cue sheet, playlist and individual files. For a short set, inspect `gen-tracks finish-dj-set MIX_JOB_ID --json`. Use `--tracks N` to queue the reviewed extras. Additional paid requests require fresh authorization.
Use `--lyrics FILE` for provided lyrics, `--settings '{"steps":8}'` for overrides and `--playlist ID` for a destination.
Use `dj-set --playlist ID` to append newly generated recordings to an existing regular playlist. The resulting master covers the new batch. For existing recordings, inspect `gen-tracks mix-playlist ID --crossfade 8 --plan --json` and remove `--plan` to mix locally. Optional `--minutes N` sets a target. This command never generates more music. The result includes the master file, track IDs in cue order and actual duration.
For a provided reference, select an ACE-Step model and add `--reference FILE`. Optionally add `--reference-start 12` for a 30-second excerpt.
For ACE-Step or instrumental Stable Audio 3 section editing, use `--parent ID --extend 10` or `--parent ID --replace 7 13` without a separate reference. Each edit creates a new track.
Leave source audio in place until all jobs have finished. Generation waits by default. The app prints progress on stderr.
Use `gen-tracks queue --json` to review jobs. The pause and resume commands affect the entire library queue. For explicitly requested cleanup, `gen-tracks clear --help` lists individual targets. Clearing job history removes retry links.
Use `gen-tracks resources --json` to inspect local workers by model and PID. Worker RAM and VRAM are in bytes. An empty `workers` list means this library is idle. Device totals can include other applications.
Run `gen-tracks edit ID --title "New title" --genre "Ambient" --artwork IMAGE --json` to change library metadata.
Use `gen-tracks playlists --json` and `gen-tracks playlist create "Favorites" ID ID --json` to organize tracks.
Use `gen-tracks assist "idea" --json` for an editable prompt or add `--lyrics` for an original lyric draft.
Run `gen-tracks suggest-tags ID --json` for suggestions based on audio. No metadata changes until an edit.
Use `gen-tracks analyze ID --similar --json` for key, tempo, loudness and similar tracks.
Use `gen-tracks edit-audio ID --plan '{"mode":"split","cut":15.5}' --json` for a split into two new tracks.
Use `gen-tracks edit ID --lrc FILE` to load provided timed lyrics and `export ID /new/path.lrc` to save a timed copy.
Use `gen-tracks stems ID --count 2 --json` for vocal and backing copies or `--count 4` for vocals, drums, bass and other instruments. Check `gen-tracks models list --kind stems --json` first. Use `gen-tracks models install htdemucs` for the verified 335 MB checkpoint if needed.
Use `gen-tracks backup --json` to take a snapshot of the library database and cover art.
Run `gen-tracks export ID /new/path.flac --json` to write a tagged copy to a fresh path.
A JSON recipe can include prompts, lyrics and local reference paths. Keep those private.
For an explicitly requested cloud provider, inspect `gen-tracks check --json` and `gen-tracks cloud status PROVIDER --json`. The available key slots are `ace`, `lyria`, `elevenlabs` and `openrouter`. Direct users to Settings → Cloud for keys. Never include secrets in commands or output.
Cloud music model IDs are `ace-cloud`, `ace-cloud-1.1`, `ace-hermes` (Agent DJ SSH subscription), `lyria-4`, `lyria-3.5`, `lyria-clip`, `elevenlabs` and `elevenlabs-v2`. The catalog gives the target duration range for each.
Use `--allow-cloud` only for an authorized cloud request. Explain potential charges, especially for a batch. Omit local settings, seeds and matched comparisons. Only Lyria 4 supports cloud references. Add `--allow-reference-upload` only with permission to share the instrumental excerpt with Google.
For an authorized text-only request use `gen-tracks assist "idea" --openrouter openrouter/free --allow-cloud --json`. Add `--lyrics` for a lyric draft. Keep music generation separate.
Use `gen-tracks cloud usage --days 30 --json` for usage in this library. Keep reported totals and estimates separate. To requeue an interrupted cloud download with a saved ID, use `gen-tracks retry ID --allow-cloud --recover-only`. A fresh attempt may incur another charge.
Call `gen-tracks --help` and `gen-tracks generate --help` for more options.
