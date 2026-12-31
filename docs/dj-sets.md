# Create a DJ set

A DJ set gives you **a playlist of individual recordings** and **one continuous stereo mix**. You can start with tracks you already have or describe the music you want. Both paths leave the recordings available for listening, editing, reuse and export. The mix has its own library entry with cue points.

For live transitions, press **Ctrl + Shift + D** to open [Auto DJ](auto-dj.md). It can change the running order, match nearby tempos and mix saved vocals and bass as you listen. Use the following workflow to save a finished mix as a file.

## Mix a playlist you already have

1. Create a regular playlist with **Ctrl + Shift + N** or select one in the sidebar. Choose **Create** to generate into it, or add existing tracks with **Ctrl + P**. For a selection from a smart playlist, use **Ctrl + P → New playlist** to save a fixed running order.
2. Switch to **Playlist order**, clear any filters, then drag the handles to arrange the tracks. The mixer uses this stored order even if you later sort or search the view. It skips archived tracks, Trash and other continuous mixes.
3. With at least two active recordings, choose **DJ set** or press **Ctrl + Alt + D**. The playlist menu also has **Mix playlist**. Review the recordings and the length. Choose a preferred crossfade between 2 and 32 seconds. Short recordings can use shorter transitions.
4. Leave **Target length** off to use the available music with overlaps. Turn it on for an exact length between 1 and 240 minutes. The mixer can shorten recordings to fit. If there is too little audio, add tracks or reduce the target. Mixing existing recordings runs locally without a music model or API key.
5. Choose **Create mix**. The queue saves the track IDs in order. Reordering or adding songs after that point leaves the queued mix unchanged. Keep the recordings available until rendering finishes.

Each mix supports 2–100 recordings, each between 2 seconds and 15 minutes. **Play mix** plays the latest available master. **Mix again** appears if the active track order or membership changes. Older mixes remain under **Media manager → All sources → DJ sets**. Trashing the latest mix reveals the previous one. Removing a playlist leaves its recordings and completed mixes in the library.

## Plan the music

Open **DJ set** at the top of Studio, or press **Ctrl + Alt + D**. If you already have a Studio prompt, Gen Tracks can start from it. A saved DJ draft takes priority. Use **Clear** to start again, or **Try an example** to fill in a blank form.

From an existing playlist, use **Generate DJ set** in the playlist menu or in **Mix playlist**. The destination menu starts with the active playlist when one is selected. Choose **New playlist** for a separate list. When appending to an existing playlist, the generated mix includes only that new batch so the requested duration stays exact. To combine the new and old tracks, use **Mix playlist** afterward.

Try a single prompt like this one.

> 90 minutes of melodic techno at 126 BPM with warm, round bass and shifting synth echoes. Intro: a distant pulse with soft pads. Middle: bring the bass forward and build to a driving peak. Ending: break down to the opening chords and finish with a long decay.

The **Intro**, **Middle** and **Ending** fields can also guide each part separately. They override matching labels in the prompt. To hear a short local trial, set **Length** to 2 minutes and give the trial a different name.

- **Length** controls the finished mix. Write *one hour*, *1h30* or *90 mins* in the overall direction or choose 1–240 whole minutes. A manual choice overrides the text. Click the reset arrow to use the prompt again. The default is 60 minutes.
- **Model** selects one music generator for the set. For a local model, open the sliders beside it to adjust the sampling settings. [Set up a model](local-models.md) or [connect a provider](cloud.md) first.
- **Mix settings** controls genre, tempo, musical key, maximum track length, preferred crossfade and the starting seed for local models. Leave tempo open to use the BPM in the description or a genre estimate. An explicit key keeps the request in one key. Otherwise the plan moves through related keys.
- The colored bars show **planned energy**. Hover to see a track's planned start time and name. The music model decides how closely the recording follows the prompt. The set workflow makes instrumentals from text. Studio lyrics and audio references stay in Studio.

## Review and generate

![Reviewing a one-hour set with track names, musical keys and planned cue times](dj-review.png)

Choose **Review set** or press **Ctrl + Enter**. Open a row to inspect its full prompt. Use its pencil to edit the title or arrangement. The local planner keeps a common musical direction across distinct prompts, with [random, fixed or consecutive seeds](manual.md#seeds-and-saved-prompts) for local tracks. Fixed mode reuses the number for every track, including extra music that fills a short set. You can review and edit everything offline.

**Review set** uses the [title writer](manual.md#track-titles) for songs without a hand-edited name or arrangement. The writer gets one request for the set. Moving back to the same plan keeps its suggestions. Choose **Titles** (the pencil beside **Suggest ideas**) to review individual names in running order. Uncheck a row to keep its current name. **Use titles** preserves the music, cue times and transitions.

**Suggest ideas** optionally asks an OpenRouter text model for new track titles and arrangements. **Send to OpenRouter** sends one request that may consume credits. **Use ideas** applies the proposed text while keeping the running time and number of tracks. See [what gets sent](cloud.md#use-openrouter-for-text).

Choose **Create set** to start. The queue generates one track at a time and adds each finished recording to the playlist. Open the playlist to follow progress and listen while the remaining tracks render. **Until mixing** estimates the time to finish the tracks when the app has measured the generator speed but has no previous mix to use for an estimate.

Cloud music requires a separate confirmation showing the batch size. **Ctrl + Alt + U** opens API usage. The final mix runs locally.

### How timing works

A transition plays two recordings at once. Gen Tracks plans enough music to cover all those overlaps. With a five-minute ceiling and 16-second transitions, these are the planned totals.

| Finished set | Tracks | Time before mixing |
|---|---:|---:|
| 30 min | 7 | 31:36 |
| 60 min | 13 | 1:03:12 |
| 90 min | 19 | 1:34:48 |
| 120 min | 26 | 2:06:40 |

The summary above the energy bars shows the planned track lengths before you start. In the two-hour example, the planner splits 2:06:40 of music into 26 tracks of 4:52 or 4:53. **Mix settings → Maximum track length** sets the upper limit. Studio’s duration control applies to individual generations.

Each plan includes at least three tracks, with a maximum of 100. Short sets use shorter transitions. Model limits can change the count or require a longer set. For example, a 180-second ceiling needs 22 tracks for a one-hour set.

The mixer measures the actual audio, trims quiet edges where possible, balances loudness and looks for matching rhythmic accents near each transition. It crossfades the tracks and hands the bass from one track to the next near the middle of the blend. The overlap can change with the recordings. There is no tempo warping or guarantee of beat-perfect transitions. Audition the cue points before sharing a mix.

The final check verifies **48 kHz stereo FLAC and the exact requested sample count**. A 90-minute master has 259,200,000 stereo frames. The original recordings retain their full length. Allow room for both the sources and the mix, temporary encoding files and any exports.

### If a track fails or runs short

- Retry the failed or canceled source in **Queue**. The mix waits for all its recordings. A retry keeps the track's place in the set. Keep the queue history until the mix succeeds.
- Small differences in recording length can be absorbed by the transitions. If more audio is needed locally, the queue can generate additional tracks before the closing track, with a bounded number of automatic attempts.
- The app asks before requesting additional cloud recordings. If **Finish set** appears, review the extra count and confirm to continue. Declining leaves the finished tracks in the playlist. The mixer never fills the clock with repeated tracks or added silence.
- A missing or trashed recording can prevent mixing or export. Restore the original and retry. Keep the computer awake while the queue runs.

## Listen and export

Open the playlist from the sidebar. **Play all** plays the individual tracks in order. **Play mix** plays the continuous file. Use **Cue points** to jump to a transition or audition the full original with the headphones button. The cue sheet follows the actual mix. You can find finished mixes in **All tracks → Filter by model → DJ set**.

Choose **Export DJ set**, select FLAC, WAV or MP3 and pick a new folder. The folder contains the following files.

| File | Purpose |
|---|---|
| `Mix.flac` | Continuous mix, with the extension matching your chosen format |
| `Tracks/` | Numbered copies of all the recordings used in the mix |
| `Tracks.m3u8` | Playlist of those individual files with relative paths |
| `Mix.cue` | Track boundaries for players that support cue sheets |
| `Tracklist.txt` | Readable timestamps and titles |

Move the whole folder together. You can edit the playlist later. The existing mix and its export continue to use the recordings that were mixed.

## Command line

Use `gen-tracks playlists --json` to find the playlist ID. Preview the order and duration, then run without `--plan` to make the local mix. The result includes the absolute file path, track IDs and cues.

```sh
gen-tracks mix-playlist 7 --crossfade 8 --plan --json
gen-tracks mix-playlist 7 --crossfade 8 --json
```

Use `--minutes 60` for a fixed hour if the recordings are long enough. Add `--enqueue` to return immediately. For prompt generation, `dj-set` accepts `--playlist 7` to append new recordings to an existing list.

Preview the plan without queuing any music. The default planner runs locally.

```sh
gen-tracks dj-set "90 minutes of melodic techno at 126 BPM" \
    --model turbo --title "Night Transit" --seed 9001 \
    --intro "A distant pulse" --middle "Build to a driving peak" \
    --ending "Resolve to the opening chords" --plan --json > plan.json
```

Review the result and repeat the command without `--plan` or the output redirect to generate. Set `--minutes 60` to override the text. Use `--track-seconds 240` and `--crossfade 12` to change the plan. Local settings accept JSON overrides such as `--settings '{"thinking":false}'` on ACE-Step Turbo.

For edits, change `parts[].recipe.title` or `parts[].arrangement` in the saved plan and pass `--ideas plan.json` with the same prompt and options. Only titles and arrangements come from that file. A JSON array of `{"title":"First Light","arrangement":"Open with soft keys"}` entries also works. Use `null` for an unchanged slot.

- `--plan --openrouter openrouter/free --allow-cloud` requests a text-only preview. Review and save the JSON before using `--ideas`. Generating music with a cloud model also requires `--allow-cloud`.
- The default command waits and returns `playlist`, `tracks`, `mix`, `file`, `duration` and `cues`. Use `--enqueue` to return queue IDs immediately. Run `gen-tracks resume` to drain the library queue.
- Inspect a shortfall with `gen-tracks finish-dj-set MIX_JOB_ID --json`. Supply the reviewed count with `--tracks N` to queue extra tracks. Cloud jobs need another `--allow-cloud`. Resume the queue to continue.
- Use the **mix track ID** from the completed result or `gen-tracks playlists --json` to export. For example, `gen-tracks export-dj-set 20 "./Night Transit" --format flac` creates a new folder.
