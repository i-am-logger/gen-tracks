# Cover art

Select a track and press **Ctrl + Alt + G**, or choose **Generate cover** from its menu. A preview opens beside the artwork models. You can compare your own pictures with generated takes. **Use cover** applies the selected image. **Cancel** keeps the track as it was.

![Gen Tracks preview of an album cover generated locally with FLUX](artwork.png)

## Use an image you already have

- **One track** — Press **F2**, use **Choose image** under **Cover art**, then **Save changes**. Choose a built-in tile to switch back.
- **Several tracks** — Select tracks, press **F2**, then **Choose image**. The editor shows which fields will change. You can uncheck the cover before saving.
- **Album** — Select tracks, press **Ctrl + Shift + A**, enter the album name and choose an image. **Keep individual covers** removes the pending change.
- **Preview a crop** — Drop one local image on a track in the list, grid or media manager. If multiple tracks are selected, the change applies to that selection. Check the title or count in the preview. You can also drop a file on the preview itself or click **Choose image**. Use the arrows to compare choices and confirm when the crop looks right.

Local PNG, JPEG and WebP files up to 32 MiB are supported. Gen Tracks scales and center-crops a 600 × 600 JPEG for the library. A square original keeps the entire composition. The original file stays in place. No model, API key or upload is needed to use a custom image. The picture is used as the cover, while the image generators use the written prompt.

## Generate artwork locally

1. Start with the prompt suggested from the title, genre and saved music prompt, or replace it with a visual description. **Use track details** restores the suggestion. A previously generated cover brings back its saved prompt.
2. Select **FLUX.2 klein** or **Qwen-Image**. An unavailable model shows a setup button. Review the download, destination and terms before confirming. Choosing a model in the preview affects this session. The gear opens **Settings → Local models → Artwork models**, where **Make default** changes future sessions.
3. Choose **Random** for a fresh take or **Fixed** to keep the same seed. You can reuse the last seed or enter your own, including zero. Press **Ctrl + Enter** or **Generate cover**. The preview shows loading, drawing and saving progress. Stop cancels the active render. Use **Reuse settings** to load the displayed take's model, prompt and seed.
4. Use the arrows to compare results, including the original cover. The folder button reveals the file. **Use cover** applies the selected result. In an open editor, save that editor to commit the change. A direct selection can be undone with **Ctrl + Z**.

| Model | CLI ID | Download for weights | Steps | 1024 × 1024 test time |
|---|---|---:|---:|---:|
| FLUX.2 klein 4B Q4_0, default | `flux` | 5.29 GB | 4 | 11.2 seconds |
| Qwen-Image Q4_K_M | `qwen-image` | 18.00 GB | 20 | 206.5 seconds |

The table records individual renders on an RTX 3070 Laptop with 8 GiB VRAM and about 62 GiB of usable system RAM using the earlier standalone renderer. Results depend on the prompt, hardware and driver.

Gen Tracks includes [stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp/tree/96eeca11791fd14f30ef355706e9f9221aa99b4d) for both models. **Automatic** tries a Vulkan GPU with at least 3 GiB free, then the CPU. A CPU render needs an estimated 10 GiB of available RAM for FLUX or 24 GiB for Qwen-Image. GPU rendering can also use system RAM. Choose **Vulkan** or **CPU** under **Built-in engines** to require that backend for artwork and GGUF music. Run `gen-tracks models list --kind artwork --compatible` to check this computer offline.

The default model uses a Qwen3-4B text encoder. The optional Qwen-Image model uses Qwen2.5-VL-7B. The encoder helps interpret the image prompt. Neither option changes the music model or calls a paid service.

Review the terms for [FLUX.2 klein 4B](https://huggingface.co/black-forest-labs/FLUX.2-klein-4B) and [Qwen-Image](https://huggingface.co/Qwen/Qwen-Image) before use. The pinned model repositories, file sizes and checksums are in [the catalog](../src/models/catalog.json). The [build configuration](../native/CMakeLists.txt) pins the engine source. Setup downloads missing weights into the [model cache](local-models.md#setup-and-storage) and verifies their SHA-256 hashes. The app checks the hashes again before rendering.

## Automatic artwork

**Generate covers for new tracks** is off initially. Enable the default model in **Settings → Local models → Artwork models**, then turn on this switch. Completed new songs can be played immediately. Once the audio queue finishes, Gen Tracks unloads the audio worker and draws one cover at a time. New music takes priority between covers. Individual generated DJ tracks qualify. Imported audio, edited versions, existing pictures and mix masters keep their artwork.

Follow progress in **Queue**. You can skip one cover, cancel pending covers or pause after the active image. Switching off automatic covers clears pending work. Disabling an artwork model stops its outstanding covers. A manual image change takes priority. A failed image leaves the finished music available and never retries a paid music job.

## Files and backups

Every successful render saves a full-resolution PNG in **Artwork** under the selected music output folder, normally `~/Music/Gen Tracks/Artwork/`. This includes previews you decided against. Choose the folder button to find them. Prompts, seeds, model names and paths are saved in the library. Backups preserve the library and the square covers attached to tracks. Back up the original PNGs and music files separately. MP3 and FLAC exports embed the selected library cover. Applying a cover leaves the original audio untouched.

If the renderer crashes during shutdown after confirming a successful save, Gen Tracks checks the PNG boundaries and size and asks FFmpeg to decode the full frame with strict error checking. A verified image gets a notice in the preview and `"recovered": true` in the JSON result. Canceled renders, failed writes and incomplete files do not qualify. If an image fails, keep the prompt, check the selected device and available memory, then retry just the cover.

## Command line

```sh
gen-tracks models install flux
gen-tracks models artwork
gen-tracks cover --prompt "A lone sailboat beneath a huge vermilion sun" --seed 42 --json
gen-tracks cover --track 12 --apply
gen-tracks edit 12 --artwork "/path/to/my cover.webp"
gen-tracks models install qwen-image
gen-tracks cover --model qwen-image --track 12 --json
gen-tracks models artwork --model flux --automatic true
gen-tracks models artwork --automatic false
```

Use `--apply` with a track ID to change the library. Without it, `cover` saves the PNG and returns the result. The CLI includes the prompt, seed, resolution, render time and file path in its JSON. The desktop uses a private temporary prompt file for the local renderer. Avoid putting private text in your shell history.

## Built-in covers

The built-in imagegen tool created the original album art atlas at `share/covers.png`. The application selects a single tile for each track. A track's artwork can be changed from its editor.

### Original atlas prompt

Use case: stylized-concept
Asset type: a single SQUARE album artwork sprite atlas for a premium music desktop app, full bleed to every edge.
A perfectly regular 4 by 4 grid with exactly sixteen DIFFERENT, perfectly square, edge-to-edge record artwork tiles, absolutely NO gaps, strokes, spacing, separators, outlines or outer margins. Each tile takes exactly 1/4 of the image width and height. No lettering, text, typography, numbers, logos or watermarks anywhere. This is a FLAT high-res texture, not a mockup. Each square is its own striking minimal album sleeve design from an eclectic indie record store, iconic bold subjects large and legible as tiny thumbnails, cinematic colors, carefully art-directed and sophisticated. Mix analog 35mm film grain, screenprint, surreal collage and editorial photography.
Row 1, left to right: an intimate blue black jazz club photograph of a saxophone player's silhouette with saxophone under a single strong buttery amber light; undulating rippling lilac chrome form in a black void, abstract electronic; rose pink twilight sky with a single palm reflected in a Miami swimming pool, vintage film; a dewy moss green sunlit pine forest with one beam of light and distant mountains.
Row 2: dreamy neon magenta and cyan rainy night city street traffic long exposure, synthwave; silkscreen image of a shaggy rock guitarist in black on a blood orange backdrop; pastel orange sun over deep blue ocean waves, graphic vintage woodblock print; surreal pearl translucent jellyfish floating on deep ultramarine blue.
Row 3: close-up silhouette of a woman in profile with a big afro lit in burgundy against saturated red-pink; black and white foggy snow mountain with a small red sun; amber light on a vintage electric piano with mid-century shadows; cobalt blue lone car on a road through the lavender purple desert.
Row 4: a tiny boat and a huge white moon above teal water, fine grain dreamscape; a luminous dancing silhouette in warm gold photography light trails; two bright lemon yellow poppies against saturated green leaves in soft sunlight; iridescent oil-on-water fluid rainbow vinyl ripples on black.
Match row and column boundaries at exactly 25%, 50%, and 75%. Each square image is borderless, independent, no picture spanning tiles.
