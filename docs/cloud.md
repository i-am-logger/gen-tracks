# Cloud providers and usage

[Back to Gen Tracks](../README.md)

Local generation is the default. You can use any one provider independently. A cloud-only setup needs no local model files or GPU.

## Add a key

Open **Settings → Cloud** with **Ctrl + Alt + K** or click the cloud beside the local model count. The arrow beside each provider opens its key page. Paste a key into its masked field and press **Enter** or **Save key**. Use **Save keys** to save several together.

| Service | What to set up | What **Test** checks |
|---|---|---|
| [ACE Cloud](https://acemusic.ai/developer/keys/) | An ACE developer API key | Access to the recent task list |
| [Google Lyria](https://aistudio.google.com/apikey) | A Gemini API key for a project with music access | Access to Lyria 4 model metadata |
| [ElevenLabs](https://elevenlabs.io/app/developers/api-keys) | A key with Music access | Subscription usage, which also needs User read permission |
| [OpenRouter](https://openrouter.ai/settings/keys) | An API key for text generation | Key usage and any available limits |

**Test** sends a read request. It never creates music or text. **Key saved** means the keyring accepted the value. **Connected** means the last check succeeded. A model can still require a different plan, account permission or available credit. A restricted ElevenLabs Music key may work even if the subscription check fails.

Use the same field to replace a key or click the trash icon to remove it from this library. Pending jobs use the saved key at render time. Removing a key locally leaves the provider account and the issued key active.

![Cloud settings with four empty key fields and a separate Agent DJ connection](cloud.png)

Gen Tracks scopes keys to the provider and the library’s canonical folder using the desktop Secret Service. Install `libsecret` and unlock the desktop keyring if saving fails. Keys stay out of the SQLite database, presets, exports and backups. A different `GEN_TRACKS_HOME` or a restored library in a new folder needs its own entries.

### ACE through Agent DJ

The **ACE subscription on Hermes** row uses the existing Agent DJ login. [ACE developer billing](https://acemusic.ai/api-docs/billing/) is separate from website subscription credits. Pick **ACE · Agent DJ (Hermes)** to use the subscription.

This option expects a known SSH host named `hermes` with non-interactive login, a signed-in desktop session, and Agent DJ at `~/projects/agent-dj` with its Python environment and `backend.music_mcp` connector. **Test** checks the remote account. On a confirmed render, Hermes receives the song title, style, duration and lyrics or instrumental instructions. The ACE login stays on Hermes. When the service offers multiple candidates, the app saves one ready take closest to the target duration.

## Generate a batch

In **Studio**, open the model menu and select **Cloud models**. Describe the song, choose the track count and set the target duration. Use **Ctrl + D** for tempo, key and a destination playlist. Use **Ctrl + L** for lyrics. **Ctrl + Enter** opens a confirmation with the provider, number of tracks, target length and a USD estimate where available.

| Studio model | CLI ID | Target duration | Reference |
|---|---|---:|---|
| [ACE Music 1.0](https://acemusic.ai/api-docs/song-generation/) | `ace-cloud` | 30–360 s | — |
| ACE Music 1.1 Preview | `ace-cloud-1.1` | 30–360 s | — |
| ACE via Agent DJ | `ace-hermes` | 30–480 s | — |
| [Google Lyria 4](https://ai.google.dev/gemini-api/docs/music-generation) | `lyria-4` | 45–300 s | Instrumental clip |
| Google Lyria 3.5 | `lyria-3.5` | 30–180 s | — |
| Google Lyria 3 Clip | `lyria-clip` | 30 s | — |
| [Eleven Music 2.5](https://elevenlabs.io/docs/api-reference/music/compose/) | `elevenlabs` | 3–600 s | — |
| Eleven Music 2 | `elevenlabs-v2` | 3–600 s | — |

Each take runs separately, one at a time, in the same queue as local jobs. Actual length, tempo and key may vary. The selected provider receives the description, musical instructions, duration and any enabled lyric text. After decoding, a tagged FLAC goes into the configured music folder and library. Converting a compressed result to FLAC preserves its decoded audio. Local seeds, sampler settings, section edits and matched model comparisons apply only to compatible local models.

### Generate a DJ set

In **DJ set**, choose a cloud music model and review the number of tracks and their total duration before crossfading. **Create set** opens a separate confirmation for the batch. The mix is built locally. If the tracks fall short, **Finish set** in the queue shows the additional requests for approval. Costs and usage include individual cloud requests, including any approved extras. The [DJ set guide](dj-sets.md) explains how to audition the mix and export all files.

### Use a reference

Choose **Lyria 4**, then **Ctrl + R**. Select a recording you have permission to share and audition it. The app takes up to 30 seconds from the start unless you choose another 30-second excerpt. [Google requires a purely instrumental clip](https://ai.google.dev/gemini-api/docs/music-generation#audio-reference) of at least three seconds, free of speech, singing and humming.

Check the title and start time in the confirmation and enable **I can share this instrumental clip**. Gen Tracks prepares a 48 kHz stereo WAV without original tags, artwork or file paths. Each new take in that batch sends the clip to Google. A changed source stops the upload. Use a local ACE-Step model to keep the reference on your computer.

## Use OpenRouter for text

In Studio, use the **arrow beside Enhance → OpenRouter** to set your prompt writer. Choose **Use writer**, then press **Enhance** or **Ctrl + J** to review the request. For a lyric draft, choose **Ctrl + L → With vocals → Draft lyrics** and select **OpenRouter** from that menu. The default route is `openrouter/free`. Click the model name to search the [public catalog](https://openrouter.ai/docs/api/api-reference/models/list-all-models-and-their-properties), filter for free models, or type a provider/model ID. The picker and the selected catalog entry show input and output prices per million tokens. Turn off **Free only** to use an unlisted ID.

Only **Send to OpenRouter** or **Send again** submits the idea and writing instructions. **Enhance** includes the music model, duration, genre, tempo, key, vocal mode and language where set. **Draft lyrics** includes the selected vocal language. Both leave out your saved lyrics, audio, filenames and library history. Review the answer and edit it before **Apply**. A text request can consume credits even if you discard the result. **Suggest tags** uses the local audio tools.

For [track titles](manual.md#track-titles), choose **Settings → General → Title writer → OpenRouter**. Select a model from the catalog or enter a model ID and choose **Use writer**. Enhance follows the title writer by default. To use a different one, choose **Settings → General → Prompt writer**. The model picker can load the public catalog without sending any song details.

**Send to OpenRouter** sends one text request for the selected songs. This may include excerpts from their prompts, genres, lyrics and arrangement notes. Gen Tracks leaves out the audio, filenames, seeds and existing library titles. **Use instant titles** before sending skips the API request. Once sent, a request can consume credits even if you stop it. Use **API usage** to check the reported tokens and cost.

![Example title request with model and sample rates from a simulated catalog](title-consent.png)

For a DJ set, **Review set → Suggest ideas** lets you choose a text model. **Send to OpenRouter** shares the overall direction, three section notes, genre, tempo, duration and section counts. The app keeps your audio, library, seed and model settings local. Review the proposed names and arrangements, then choose **Use ideas** to apply them. The text request is separate from any music generation.

![Enhance prompt with OpenRouter selected and example rates from the simulated catalog](openrouter.png)

## Research a podcast

**Settings → Cloud → Sources** opens the same source settings as **Podcast → Sources**. Add NewsAPI or Tavily credentials there, or supply public article and feed links. Gen Tracks asks before a network lookup or a draft through an outside writer. OpenRouter podcast drafts use its existing key and usage meter. Check the relevant account for news requests and CLI subscription limits. See [research and writer options](podcasts.md) for what each service receives.

**Queue → Clear queues and logs → API usage logs** clears local finished requests and cost totals. Provider balances and charges stay the same.

## Understand the meter

Open **API usage** with **Ctrl + Alt + U**, from **Queue**, or from **Settings → Cloud**. Filter by provider and choose today, the last 7 days, the last 30 days or all time. The desktop uses local calendar days. The example below uses simulated requests and prices.

![Sample API usage by model with audio, token and cost totals](usage.png)

- **Requests** counts creation attempts in this library, including unsuccessful attempts. Connection checks, catalog searches, status polling, downloads and local generations add no requests. Clearing queue history preserves these totals.
- **Tracks** and **Audio time** measure completed library results. The model rows also show attempts with a reference, failures, cancellations and active requests.
- **Reported** uses returned costs when available. **Est.** uses the saved per-song list rate for returned audio with no reported price. Rates come from [ACE](https://acemusic.ai/api-docs/pricing/) and [Google](https://ai.google.dev/gemini-api/docs/pricing#lyria-4). A dash means cost data is unavailable.
- **Tokens** counts usage supplied by providers. OpenRouter can include separate input and output counts and fractional USD charges in its [response usage](https://openrouter.ai/docs/cookbook/administration/usage-accounting). The row uses the returned model name when available.
- **Check usage** reads [ElevenLabs subscription totals](https://elevenlabs.io/docs/api-reference/user/subscription/get/) or OpenRouter key usage. These totals can include other applications. ElevenLabs credits can also appear per generation when the server returns them. The Hermes subscription has no assumed dollar conversion.

A canceled request may still finish remotely. Missing receipts, discounts and account plans can affect the final charge. Use **Dashboard** for the provider’s billing information.

### Recover an interrupted job

Open **Queue** with **Ctrl + 3**. **Retrieve result** uses a saved ACE task, Agent DJ song or Lyria interaction ID. It only checks and downloads the existing result, even if the original reference has moved. The result may expire at the provider. Keep the queue entry until the download succeeds.

When a job has no saved result ID, **Retry** may submit a new billable request. Check the provider history first, particularly after a timeout or a canceled ElevenLabs request. Restoring a backup pauses the queue and requires fresh confirmation before queued cloud jobs can run again.

## Command line

Inspect configuration and usage without submitting a generation. The CLI uses rolling 24-hour intervals for `--days`. Zero includes all history.

```sh
gen-tracks cloud status lyria --json
gen-tracks cloud test openrouter --json
gen-tracks cloud models --json
gen-tracks cloud usage --days 30 --json
gen-tracks queue --json
```

The `cloud models` command returns text models with `input` and `output` prices in USD per million tokens.

Use Settings for key entry. For an existing secret manager, pipe its output to `gen-tracks cloud set-key PROVIDER` on standard input. The CLI rejects interactive terminal input and accepts no key argument. Use `cloud remove PROVIDER` to forget the local entry. The key slots are `ace`, `lyria`, `elevenlabs` and `openrouter`. Use `cloud test hermes` for the SSH connection.

**The following commands can send data to a provider and consume credits.** Run only the example you intend to submit. A reference upload needs a second explicit permission.

```sh
gen-tracks generate "Soft piano, a sparse rhythm and a calm ending" \
    --model ace-cloud --seconds 90 --count 2 --allow-cloud

gen-tracks generate "A new arrangement for brushed drums and warm strings" \
    --model lyria-4 --seconds 90 --reference ./my-instrumental.wav \
    --allow-cloud --allow-reference-upload

gen-tracks assist "Minimal jazz trio at dawn" \
    --openrouter openrouter/free --allow-cloud --json
```

Use `retry ID --allow-cloud --recover-only` to requeue an existing result without permitting a new submission. This fails if there is no saved result. A regular `retry ID --allow-cloud` can submit a fresh take. Add `--allow-reference-upload` for a new reference request. The CLI `retry` command queues the job. `resume` runs the unpaused queue.
