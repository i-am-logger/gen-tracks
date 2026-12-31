# Podcasts and radio shows

[Gen Tracks](../README.md) · [Studio manual](manual.md) · [Media manager](media-manager.md) · [Broadcast](broadcast.md)

Press **Ctrl+0** or choose **Podcast**. You can make an episode from an idea, an exact script or recordings already in the library. A show stays in draft until you choose **Build episode**. The finished recording opens in the regular player.

![A three-host radio brief in the Gen Tracks podcast editor](podcast.png)

## Make a first episode

For a guided setup press **Ctrl+Shift+F1** and select **Podcast**. **Choose a script writer** opens the writer picker. **Set up voices** opens the speech engine list. Close either dialog to return to the tour. You can skip both if you already have recordings. Opening this chapter leaves your draft untouched and starts no downloads.

1. Click **Untitled episode** to name it. Select **1**, **2** or **3** hosts.
2. Choose **Describe a show** for an AI draft or **Use my script** to keep the words you supply. **Start with music or a recording** bypasses writing entirely.
3. Open **Voices**. Name each host, choose a speech engine and voice, then preview a short line. Install missing engines with **Speech engines**.
4. In **Script**, choose a playlist if you want songs spaced between turns. Choose **Draft script** or **Use script**. Review the results in **Show order**.
5. Play individual parts, change speakers, edit the text and move or duplicate parts. Check facts and pronunciations before rendering. Choose **Build episode**. During a build you can browse the rest of the app. **Stop** cancels the build before the final save.
6. Choose **Play episode** to listen, the folder button to find the files, or **Open playlist** for the individual clips and songs. The **Episodes** button at the top also opens older shows. **Edit copy** lets you revise a show without overwriting the first recording.

The current draft saves locally. Choose **New episode** to start over. It keeps your voice and writer choices. Making a new script replaces the current show order after confirmation, including music you inserted by hand. A second build creates a new recording and playlist.

## Start with a script

Paste one turn per line. Use the host names shown under **Voices**, or use the numbers illustrated below. Unlabeled lines rotate through the hosts. Use `ID:` for a station ID by the first host, or put `[ID]` after a speaker label. The labels and ID marker are silent.

```text
Host 1: Welcome to the night shift. What sound tells you the city is waking up?
Host 2: The roller door at the bakery across the street.
Host 3: [ID] This is Night Window Radio.
```

**Use script** skips the writer and online research. You can also insert a single station ID in **Show order** and build it on its own for use in later programs.

## Start with an idea

Try a brief such as *Make a two-host radio show about the sounds a city makes before sunrise. Open with a station ID. Have Alex introduce three stories and Sam ask a short question after each one.* Add optional notes in the second field. Talk time is a **target for the writer** between 1 and 30 minutes. Music, the actual words and speaking speeds determine the final duration.

Click the writer name below the brief to switch providers.

| Writer | What to set up |
| --- | --- |
| Local models | Choose a [managed script writer](#local-script-writers) or an installed Omarchy text service such as Inkling. The picker shows which models are installed and which need setup. |
| Ollama | Use an installed local text model and a running server. The default is `http://127.0.0.1:11434`. The request releases a model loaded just for the draft. Cloud-backed Ollama models are rejected. |
| Local endpoint | Run an OpenAI-compatible HTTP server on this computer, for example `http://127.0.0.1:8080/v1`. Enter a model ID or let the server list its first model. Gen Tracks does not manage the server process. |
| Claude Code, Codex, Gemini CLI or Antigravity | Install and sign in to the corresponding desktop CLI. Gen Tracks submits a text request through that client. Availability, account limits and usage depend on its sign-in and plan. Choose the client default or enter its model ID. |
| OpenRouter | Save a key under **Settings → Cloud**, then choose a text model. Reported tokens and costs appear in [API usage](cloud.md). |

Review the confirmation before sending a brief to an external writer. The request includes your topic, notes, names and selected source excerpts. Audio remains local. A signed-in client may keep its own history. Check that it is configured for the account you intend to use.

## Local script writers

Under the brief in **Script**, click **Local models** or the current writer’s name. Choose **Local models → Text model**. These models write dialogue. Choose the voices that read it under **Voices**. For example, Gemma can write a show that Kokoro and Qwen3-TTS perform.

![The local writer picker with Neutrino-2 and a 32K context selected](local-writer.png)

| Writer and model card | CLI ID | Weights | Context choices |
| --- | --- | ---: | --- |
| [Neutrino-2](https://huggingface.co/FermionResearch/Neutrino-2) | `neutrino-2` | 4.80 GB | Auto, 8K, 16K, 32K, 64K |
| [Google Gemma 4 E4B](https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf) | `gemma-4-e4b` | 5.15 GB | Auto, 8K, 16K, 32K |
| [Qwen3 4B](https://huggingface.co/Qwen/Qwen3-4B-GGUF) | `qwen3-4b` | 2.50 GB | Auto, 8K, 16K, 32K |
| [Qwen2.5 VL 7B](https://huggingface.co/mradermacher/Qwen2.5-VL-7B-Instruct-GGUF) | `qwen2.5-vl-7b` | 4.68 GB | Auto, 8K, 16K, 32K |
| [Llama 3.2 3B](https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF) | `llama-3.2-3b` | 2.02 GB | Auto, 8K, 16K, 32K |

**First use.** A check mark means the files and runtime are present. A download icon means setup is available. Open **Model terms**, review the size and choose **Set up**. Confirm to install in the models folder, then choose **Use writer**. Opening the picker and refreshing the list never download a model. After setup, choose **No sources** or use reviewed excerpts for a fully local draft.

**Storage.** The table gives decimal file sizes. Allow extra space for the runtime. Gen Tracks stores its downloads in `~/Models/Gen-Tracks/writers/` by default. It checks the SHA-256 of weights before loading them. The Qwen models can reuse verified text weights from the artwork folder. The writer uses text only. It leaves artwork and speech engines stopped.

**Hardware.** Neutrino needs NVIDIA CUDA. Its private Python 3.12 environment needs about 1.6 GB of additional disk space. Gen Tracks moves some of the model to system memory when GPU space is limited. The four GGUF models use a private llama.cpp process. Gen Tracks can reuse the verified Qwen3 4B weights from FLUX.2 klein. Gen Tracks can use the packaged llama-server from Ollama or llama.cpp. Where neither is present, setup installs a verified Linux x86-64 Vulkan build. No Ollama server login or shared network port is required.

**Context.** Start with **Auto**. It picks 16K for shorter briefs and 32K above 12 minutes of dialogue or 16,000 bytes of combined brief and evidence. The instructions, sources, notes and reply all share the selected window. A 32K window holds roughly 19,000 English dialogue words with frequent speaker labels before allowing for the other inputs. The estimate varies by language and model. The editor accepts up to 28,000 characters of notes for drafting and targets 1–30 minutes of speech. Check the actual length, speaker turns, station IDs and citations in **Show order**. Choose a smaller window to save memory or a larger one if the notes leave too little room to finish.

**Switching to music.** A managed writer starts when you choose **Draft script**. It exits before the next local render can use the GPU. **Stop** cancels a draft and releases the writer. A failed draft also releases it. You can [check memory usage](local-models.md#checking-model-memory) in the queue. If a music model is already warm, stop it in **Model controls** before drafting.

**Troubleshooting.** Use the refresh button after moving files. If a managed weight file fails verification, select the writer, click **Repair** beside the model name and confirm. For Omarchy services, the same picker offers **Start**, **Stop** and **Restart**. Gen Tracks requests release of a service it started for the draft. A service you had running stays available. Independently hosted endpoints stay under your control.

If a writer runs out of GPU memory, check the live reading in the error dialog. Open **Model controls** to stop an idle music model. You can also close the error, choose a smaller context or a smaller writer under the brief, then select **Draft script** again. Shorten long notes if they no longer fit the smaller context.

Powered by Neutrino, Fermion Research. Built with Llama. Each model is available separately under its own terms.

## Research a topic

Open **Sources** before drafting.

- **Links and feeds** accepts up to eight public HTTPS article, RSS or Atom addresses, one per line. Try a feed from the [NASA RSS directory](https://www.nasa.gov/rss-feeds/). Choose public links without credentials or private access tokens.
- **NewsAPI** and **Tavily** use the topic or separate search terms with optional publication domains such as `nasa.gov`. Save the provider key here or open **Settings → Cloud → Sources**. Keys go into the desktop keyring. Lookups may consume provider credits. Check the provider dashboard for those charges.
- **Find articles** fetches up to eight results for review. Expand a summary, open the original or exclude irrelevant stories. Choose **Use selected** to keep those excerpts for the draft. Alternatively, apply the search settings and let **Draft script** fetch the results during drafting.
- The writer supplies numbered references. Edit a line to check or change its source numbers. They appear in the transcript and stay silent in speech. A citation shows which excerpt the writer chose. Read the original before relying on a claim. Replacing sources clears existing citation assignments after confirmation.

The reader uses short excerpts. Private network addresses, nonstandard ports and login pages are unsuitable. For inaccessible articles, add your own notes.

## Choose the voices

![Three speakers, each using a different local speech engine](podcast-voices.png)

Open **Settings → Local models → Speech engines**. Search by engine, voice or hardware. **Works on this device** checks your current machine. **CPU** shows every engine with CPU support. Qwen and Chatterbox can also use NVIDIA CUDA. On AMD systems the speech engines run on CPU. Searching the built-in list works offline, including `gen-tracks models list --kind speech --device cpu --query Serena`.

Setup fetches missing weights and creates a private Python environment in `$XDG_CACHE_HOME/gen-tracks/models/speech/<engine>` (normally `~/.cache/gen-tracks/models/speech/<engine>`). A custom models directory or an existing setup uses `Gen-Tracks/speech/<engine>` there. The download checks SHA-256 hashes and speech workers verify the weights before use. The dialog includes a separate space allowance for dependencies. Systems without CUDA use CPU packages. Setup checks NVIDIA capacity even when another job is using the GPU. A busy GPU can send an individual take to CPU. The next take checks again. If you installed Qwen or Chatterbox with CPU-only packages, **Enable CUDA** installs the GPU runtime on suitable hardware and reuses verified voice files. Use a trusted location and check each model's terms before publishing output.

| Engine | Voice choices | Model files | Notes |
| --- | ---: | ---: | --- |
| [Kokoro](https://github.com/thewh1teagle/kokoro-onnx) | 29 | 354 MB | Runs on CPU. Choose an appropriate language or accent. |
| [Qwen3-TTS CustomVoice 0.6B](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice) | 9 | 2.50 GB | Multilingual voices. Preview names and specialist terms. |
| [Chatterbox Turbo](https://huggingface.co/ResembleAI/chatterbox-turbo) | 3 | 2.99 GB | English. Ember and Harbor also need Kokoro for synthetic voice samples. |

Each host can use a different engine and a speed from **0.75× to 1.35×**. Choose **CPU only** to avoid GPU use for speech. Engines run in sequence and exit after their lines. For Qwen and Chatterbox, **Show order → Mix settings → Voice seed** offers Random per line or one Fixed value. Changing the model, version or hardware can change the result. Kokoro has no sampling seed in this editor.

## Save a voice-over

For a station ID, intro or announcement, choose **New voice** in Podcast, Broadcast or **Media manager → Speech**. You can do this without writing an episode or loading a script writer.

1. Give the clip a title and type up to 320 characters. Choose a speech engine, a voice and a speed. Select **CPU only** to leave the GPU free.
2. Choose **Generate voice**. **Preview in headphones** uses the monitor. If it is muted, choose **Unmute monitor** first. **Edit & retry** discards the temporary take and lets you change the line.
3. Pick a regular playlist or keep the clip in the library. You can also choose a soundboard pad and request an exported copy. **Save voice-over** stores the exact preview in `Voice-overs/` inside your configured music folder. Gen Tracks keeps the FLAC, text and voice details together in the library. Repeated titles get numbered filenames.

Already listening to a speaker in **Podcast → Voices**? Choose **Save voice-over** to keep that preview without running the engine again. Saving never triggers an on-air performance.

Find the result under **Media manager → Speech**. Use **Add to playlist** for a normal spoken track, [Voice-overs](auto-dj.md#place-voice-overs-in-a-playlist) to attach it to a song or [Voice drops](broadcast.md#play-a-voice-drop) to trigger it live. To use a recording made elsewhere, import the audio and [mark it as speech](media-manager.md#separate-speech-from-music).

## Add music and voice-overs

![A station ID set to play over the end of a library track](podcast-order.png)

Use **Music** for a library track or playlist, **Dialogue** or **Station ID** for generated speech, and **Recording** for an existing voice-over. You can import a file directly from the picker. The track menu in the library also has **Add to show**. Use only material you have permission to include and broadcast.

Place a voice part immediately below a song and edit it to choose the timing.

| Placement | Result |
| --- | --- |
| After track | Play the whole song, then the voice. |
| Over intro | Start the voice a chosen number of seconds into the song. |
| Over outro | End the voice a chosen number of seconds before the song ends. |

An overlay uses one voice part per song. **Mix settings** controls how far the music drops during speech, from 4 to 32 dB, and the gap between consecutive speech parts, from 0 to 3 seconds. The song keeps its full duration. A voice that cannot fit stops the build with its part number. Shorten the line, reduce the offset or choose **After track**. An episode can contain up to 400 parts and three hours of final audio.

## Find the finished show

The default location is `~/Music/Gen Tracks/Podcasts/<episode title> · <timestamp>/`. Changing the music folder changes this location. The folder contains the following files.

| File | Contents |
| --- | --- |
| `<episode title>.flac` | Continuous 48 kHz stereo master, including the fades and voice-overs. |
| `Speech/*.flac` | Individual generated dialogue and IDs at 24 kHz mono. Existing recordings remain in their original locations. |
| `transcript.txt` | Start times, dialogue, recording titles and sources. |
| `episode.json` | Brief, script, voice settings, source excerpts and references to local track IDs. |
| `timeline.json` | Exact positions, lengths, tracks and available seed values. |

The ordinary playlist contains each distinct source once. Repeated clips and overlapping cues are preserved in the master and timeline. For a broadcast, add the **master** to the [broadcast queue](broadcast.md#build-your-broadcast-queue). Keep a separate backup of your audio, including the original music and imported recordings. Review transcripts, briefs and source URLs before sharing project files.

In **Media manager** press **Ctrl+8** and choose **Music**, **Speech** or **Shows**. Select one or several items and use **More options → Set media type** to correct a classification independently of genre.

## Command line

Save the following example as `show.json`.

```json
{
  "title": "Night Window",
  "hosts": [
    {"name": "Alex", "engine": "kokoro", "voice": "af_heart"},
    {"name": "Sam", "engine": "kokoro", "voice": "am_michael"}
  ],
  "content": "Alex: Welcome to the show.\nSam: [ID] This is Night Window Radio.",
  "cpu": true
}
```

```sh
gen-tracks podcast voices --json
gen-tracks podcast install kokoro
gen-tracks podcast script show.json --json > reviewed.json
gen-tracks podcast render reviewed.json --json
gen-tracks podcast list --json
```

Review `reviewed.json` before rendering. To draft with a managed writer, save a brief as `brief.json`. The default host is Alex. You can also include a `hosts` list as above. Set `writerContext` to zero for Auto or use a supported token count from `podcast writers`.

```json
{
  "title": "Night Window",
  "topic": "Open with a station ID for Night Window Radio. Introduce the sounds of a city waking up.",
  "minutes": 2,
  "writer": "managed",
  "model": "gemma-4-e4b",
  "writerContext": 32768
}
```

```sh
gen-tracks podcast writers --json
gen-tracks podcast install-writer gemma-4-e4b
gen-tracks podcast write brief.json --json > draft.json
gen-tracks resources --json
```

The install command authorizes the download. Review the model card and available space first. To use an Omarchy service, run `gen-tracks podcast models --json` and set `writer` to `omarchy` with the desired service ID. Other writer values include `ollama`, `local`, `codex`, `claude`, `gemini`, `agy` and `openrouter`.

Online lookups and external writers require `--allow-network`. For a source review, set `lookup` to `links`, `newsapi` or `tavily`, supply the `links` or `search` field, then run `gen-tracks podcast sources show.json --allow-network --json`. Its returned project uses the reviewed sources. Save it under a new filename.

For existing recordings, replace `content` with a `segments` array. Substitute library IDs from `gen-tracks list --json` for the sample numbers below.

```json
[
  {"kind": "music", "track": 21},
  {"kind": "station", "host": 1, "text": "This is Night Window Radio.", "placement": "outro", "offsetMs": 500},
  {"kind": "recording", "track": 14, "placement": "after"}
]
```

This arrangement also works with only existing music and speech recordings. No voice setup is needed if the project has no synthesized lines.
