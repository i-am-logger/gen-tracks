---
name: gen-tracks
description: Generate and manage original tracks in the local Gen Tracks library through its installed Rust CLI.
---

Inspect the library with `gen-tracks check --json`, `gen-tracks list --json` and `gen-tracks show ID --json`.
Use the requested installed model. Model IDs are `flash`, `turbo`, `xl-sft`, `xl-turbo` and `sft`.
Run `gen-tracks generate "original instrumental prompt" --model turbo --seconds 60 --count 2 --json` for two sequential takes.
Use `--lyrics FILE` for provided lyrics, `--settings '{"steps":8}'` for overrides and `--playlist ID` for a destination.
For a provided reference, select an ACE-Step model and add `--reference FILE`. Optionally add `--reference-start 12` for a 30-second excerpt.
For ACE-Step section editing, use `--parent ID --extend 10` or `--parent ID --replace 7 13` without a separate reference. Each edit creates a new track.
Leave source audio in place until all jobs have finished. Generation waits by default. The app prints progress on stderr.
Use `gen-tracks queue --json` to review jobs. The pause and resume commands affect the entire library queue.
Run `gen-tracks edit ID --title "New title" --genre "Ambient" --artwork IMAGE --json` to change library metadata.
Use `gen-tracks playlists --json` and `gen-tracks playlist create "Favorites" ID ID --json` to organize tracks.
Use `gen-tracks assist "idea" --json` for an editable prompt or add `--lyrics` for an original lyric draft.
Run `gen-tracks suggest-tags ID --json` for suggestions based on audio. No metadata changes until an edit.
Use `gen-tracks analyze ID --similar --json` for key, tempo, loudness and similar tracks.
Use `gen-tracks edit-audio ID --plan '{"mode":"split","cut":15.5}' --json` for a split into two new tracks.
Use `gen-tracks edit ID --lrc FILE` to load provided timed lyrics and `export ID /new/path.lrc` to save a timed copy.
Use `gen-tracks stems ID --count 2 --json` for vocal and backing copies or `--count 4` for vocals, drums, bass and other instruments. Check `status.stems.ready` first.
Use `gen-tracks backup --json` to take a snapshot of the library database and cover art.
Run `gen-tracks export ID /new/path.flac --json` to write a tagged copy to a fresh path.
A JSON recipe can include prompts, lyrics and local reference paths. Keep those private.
Call `gen-tracks --help` and `gen-tracks generate --help` for more options.
