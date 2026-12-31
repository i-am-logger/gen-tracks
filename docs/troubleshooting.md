# Troubleshooting Gen Tracks

[User guide](help.md) · [Install and uninstall](install.md) · [Backups](manual.md#library-backups) · [Report a functional bug](../CONTRIBUTING.md)

## I cannot find the app or the tour

Run `command -v gen-tracks`. If the command finds a different copy, use `~/.local/bin/gen-tracks open`. Confirm that `~/.local/bin` is on the desktop PATH and `~/.local/share/applications/gen-tracks.desktop` exists. After installation, reopen the launcher with **Super + Space**. If needed, run `update-desktop-database "$HOME/.local/share/applications"`.

Existing libraries open normally. Press **Ctrl+Shift+F1** or choose **Settings → General → Setup and tour**. Press **F1** for the searchable guide. If a player or dialog owns the keyboard, return to the main window first. Press **Esc** to leave a text field before using single-letter shortcuts.

## A model is missing or a job is stuck

1. Open **Settings → Local models**. Check the chosen directory and rescan it. A valid installation still has to be enabled. The [model guide](local-models.md) explains space, drivers, downloads and repair.
2. In **Queue**, check for a paused queue, a job awaiting approval or an earlier job still running. A batch always runs one take at a time.
3. Run `gen-tracks models list --json` to check files and requirements without loading the model. Run `gen-tracks resources --json` to see which workers belong to this library. Closing the mini player does not cancel a render.
4. Check available disk space, RAM and GPU memory. A successful file scan cannot predict peak VRAM use. Try a shorter take with a supported smaller model. Use the queue’s cancel control before changing runtimes.

## Flash ran out of GPU memory

A startup error can mean that the graphics card has too little **free** memory to load the model. The last allocation mentioned by the driver is only the request that failed. Other applications can occupy most of the card before a take starts.

![A failed take with a short explanation and expandable diagnostics](gpu-error.png)

1. Open **Queue** (**Ctrl+3**) and select the failed take. Gen Tracks pauses waiting takes on the first memory failure. The free-memory reading updates while the error is open, including when the queue is paused. Below 1 GiB it shows MiB. You can also check the same reading in [Model controls](local-models.md#model-controls).
2. Stop any idle Gen Tracks model you no longer need. Save your work in other GPU applications before closing them yourself. Gen Tracks only manages its own music workers.
3. Retry the take once memory is available. Resume the queue if it is paused. If the same model still fails at startup, try a smaller model. A shorter duration can help when a take runs out of memory later during generation.
4. Expand **Technical details** to copy the original error for debugging. Review it for private paths before sharing it. **Queue → Clear queues and logs → Review errors** opens the recent errors again.

## My podcast will not render

Open **Podcast → Speech engines** and check the selected hosts. Try a short preview and enable CPU mode when GPU space is limited. In **Show order**, a voice-over needs a song immediately above it and enough room for the entire line plus its offset. Shorten the text, choose a longer song or move the voice to **After track**. The [podcast guide](podcasts.md) explains writer access, source review and output files.

## A cloud request failed or usage looks wrong

Open **Settings → Cloud** and check the selected provider, model, keyring and connection. Open **API usage** with **Ctrl+Alt+U**. Some costs are estimates and some providers omit prices. The provider dashboard is the authoritative bill. If the request reached the provider, check its status and any existing download before retrying to avoid another charge. See [recovering an interrupted job](cloud.md#recover-an-interrupted-job).

## A track is silent or missing

- Check the player’s local mute, volume, selected output and the Omarchy audio mixer. Exit solo or stem preview and try another recording. Broadcast audio can continue while local speakers are muted.
- Select **Media manager → Check files**. Reconnect removable drives or [relink a moved folder](media-manager.md#check-files-and-relink-a-moved-folder). Imported files remain at their original paths.
- Check that `ffmpeg`, `ffprobe` and the Qt Multimedia FFmpeg backend are installed. Try playing a local recording you own. For a library issue, open a [restored backup in another folder](manual.md#library-backups) before changing the original.

## Broadcast or screen sharing fails

If you hear music and the **On air** meters stay flat, check which player is running. The blue bottom player is private. Click **Add to queue**, press **Play** in the [broadcast queue](broadcast.md#build-your-broadcast-queue) and check that **Inputs → Music** and **On air** are unmuted. If the meters move but your headphones are silent, raise **Monitor** and check **Audio settings → Monitor output**.

Check the host, destination authorization and stream key privately. Verify the program preview before going live. For screen capture, confirm PipeWire and your Wayland ScreenCast portal are running and approve the intended screen. Use the area preview to exclude other windows. Stop the broadcast before changing anything private on a shared screen. Read the [broadcast guide](broadcast.md) for destination-specific requirements and reconnection behavior.

## An update cannot be applied

| What you see | What to do |
| --- | --- |
| Release unavailable | Open the [latest signed release](https://github.com/marcho78/gen-tracks/releases/latest) and retry after any network or GitHub rate limit error. Public installs need no GitHub account. |
| Managed separately | Check `command -v gen-tracks` and `gen-tracks update status`. The automatic updater works with the standard per-user installation. See [Updates](install.md#updates). |
| Another check is running | Let it finish and close extra Gen Tracks windows. An active session can defer installation. |
| Verification failed | Keep the current version. Discard the pending files with `gen-tracks update discard` and retry a fresh download. If the error repeats, [contact the maintainer privately](../SECURITY.md). |
| Missing libraries or incompatible build | Update Omarchy through its update menu, then retry. A [source build](install.md#build-from-source) can use your installed Qt and FFmpeg versions. |
| The new build starts incorrectly | Try [restoring the previous version](install.md#recover-a-previous-version). Back up your recordings and library first. |

## What to include in a report

Include your app version and build from **Settings → About**, Omarchy version, the affected workflow and a short reproduction using a disposable library. Remove keys, tokens, server addresses, paths, prompts and personal recordings from logs and screenshots. Never attach the database, backups or the full output of a diagnostic command without reviewing it.
