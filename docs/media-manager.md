# Manage tracks and audio files

Open **Media manager** in the sidebar or press **Ctrl + 8**. For one playlist, open its **•••** menu and choose **Manage tracks**. The filter at the top of the table controls what you see. The checkmark in the sidebar shows the destination for new generations. Filtering the table leaves that destination alone.

![Media manager showing file sizes, durations, genres and playlist membership](media-manager.png)

## Find and select

- Use **Import** or **Import folder** to index local audio in place. Dropping files or folders into the window also works.
- Switch between **Active**, **Archived** and **Trash**. Narrow the list by playlist, media type, source, genre or format. **No playlist** shows tracks without regular playlist membership. A continuous mix is a separate recording linked to its source playlist.
- Search with **Ctrl + K**. Try a filename, folder name, playlist, tag, title, artist, lyric or phrase from a prompt.
- Click a column heading to sort and click again to reverse the order. The sort menu includes columns that are hidden in a narrow window.
- Click a row for one recording. Use checkboxes or Ctrl-click for several. Shift-click extends a range. **Ctrl + A** selects all matching rows. **Escape** clears the selection. Narrowing a filter drops hidden rows from the selection.
- Hover over a cover to play the track. The table shows the total duration and recorded size of the results. A selection changes the count and the available actions.

## Separate speech from music

Choose **Music** for songs, **Speech** for dialogue, voice recordings and station IDs, or **Shows** for complete episodes. These filters work alongside genre, playlist and search. Existing library tracks start as music. [Podcast](podcasts.md) marks its generated clips and finished shows automatically.

Select one or more recordings and choose **More options → Set media type** to correct the classification. **Undo** reverses the change. The genre and source recording stay intact.

In the active **Speech** view, drag a recording by its grip to a pad or select one row and click a pad. The pad menu also offers **Add to playlist**. You can create a [new voice](podcasts.md#save-a-voice-over) here, assign a clip with **Add to soundboard** or choose **Play over music** from a recording’s menu. When broadcasting, that last action reads **Play on air** and goes straight to your audience. Use [private preview](broadcast.md#play-a-voice-drop) to check the clip first.

To queue one or several recordings for a live show, select them and choose **More options → Add to broadcast queue**. Each selection goes to the end of [Up next](broadcast.md#build-your-broadcast-queue). The current audio keeps playing.

Mixed playlists play in the ordinary player. [Auto DJ](auto-dj.md#place-voice-overs-in-a-playlist) honors speech in manually arranged playlists. It skips unrelated speech when mixing the library or a smart playlist. Music-only DJ renders exclude speech and complete shows. Use [Podcast](podcasts.md#add-music-and-voice-overs) for a continuous show with recorded announcements.

## Edit one or many

Press **F2** or choose **Edit details**. For one track, edit its metadata and cover. For a group, only checked fields change. Typing in a field checks it. Leave an unchecked field alone to preserve each track’s values. Check a blank artist or album field to clear it across the selection.

Click **Choose image** to give the selection one custom picture. **Generate cover** opens the [cover preview](artwork.md), where you can compare local images and generated takes before saving. Uncheck the cover field to keep the current artwork for each track.

To [suggest names from the original prompts](manual.md#track-titles), select up to 100 generated songs and choose **••• → Suggest titles**. Review the old and new names, edit any suggestion or uncheck a row to keep its name. **Save titles** affects all playlists containing those songs. Imported recordings, speech and continuous DJ mixes are skipped.

To number recordings, sort the table in the desired order and enter a pattern such as `Sunrise {number} – {title}`. With a start number of 1, a track titled **First light** becomes **Sunrise 01 – First light**. Check the sample titles before saving. **Add tags** keeps existing tags and skips duplicates. **Replace tags** replaces the entire tag list.

**Ctrl + Z** undoes a metadata change for the whole selection. **Ctrl + Shift + Z** reapplies it. Library edits leave the source filename and embedded tags intact. To create new files with the revised titles and metadata, select **Export** and choose a destination. Multi-track exports support a filename pattern and track numbering.

## Organize and recover

- **Playlists** opens the membership list. A checkmark means all selected tracks are present. A dash means only some are present. Click once to add missing tracks, or click a checked playlist to remove the selection from it. The changes apply immediately. **New playlist** starts a playlist with the selection.
- **Archive** hides tracks from active browsing and playback lists. Switch to **Archived** and use **Unarchive** to return them. Review status changes when you archive or unarchive a track.
- **Move to Trash** keeps the audio files. Switch to **Trash** and select **Restore** to bring tracks back. **Remove from library** permanently forgets the selected entries, edits and playlist memberships after confirmation. It leaves the files on disk. Export any DJ bundles you need before permanently removing their source tracks. A finished mix can still play on its own.

## Check files and relink a moved folder

1. Choose **Check files** to compare indexed paths and byte sizes with the files on disk. The check runs in the background. A matching size alone cannot verify file contents.
2. Choose **Issues only**. Use the scope menu to check archived or trashed tracks as well. A disconnected drive can make recordings appear missing. Reconnect it and check again before relinking.
3. Select missing recordings from one folder. Choose **Relink missing files**, pick the folder where they now live and confirm. Gen Tracks looks directly inside that folder for the original filenames. It checks file size, audio format, duration, sample rate, channels and the stored waveform when available.
4. If any selected file fails the check, all selected paths stay unchanged. A successful relink keeps each track’s ID, metadata, playlist positions and mix cues. Gen Tracks never moves or overwrites the audio during relinking.

Run **Check files** again after changing files outside Gen Tracks. To use different recordings, import them as new tracks.
