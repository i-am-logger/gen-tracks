# Auto DJ

Play a playlist as a continuous live set. Auto DJ prepares a second track while the first plays. You can change the next transition as you listen. The original recordings, playlist order and any previously rendered mixes stay intact.

![Festival selected with two tracks ready to mix and eight profile choices](auto-dj.png)

## Start a mix

1. Open a regular or smart playlist with at least two songs. Click **Auto DJ** in the header or press **Ctrl + Shift + D**. On the Broadcast page the shortcut controls the [broadcast queue](#play-to-an-audience).
2. Confirm the playlist at the top. **Current queue** uses the player’s running order. With an empty queue it starts from your active library. The preview shows the first pair in list order. Smart order can choose a different second track once it analyzes the music.
3. Pick a profile and click **Start Auto DJ**. If the current song belongs to the same queue, playback continues from its position. **Done** closes the controls and leaves the mix playing.
4. Reopen **Auto DJ** to see what’s next. **Mix now** starts the transition early once the next track is ready. **Next** in the player skips directly. Pause during an overlap to hold both decks in place.
5. **Turn off Auto DJ** returns to ordinary playback at the current position. Enabling or disabling live mixing reopens the audio stream and can produce a brief interruption. Set up the mix before going on air.

Choose **DJ set** for a [continuous FLAC with cue points and an exportable playlist](dj-sets.md). Auto DJ runs during playback and creates no recording.

## Place voice-overs in a playlist

![An intro announcement with separate voice and music levels, plus a second placement after another song](playlist-voices.png)

For simple breaks, add [speech recordings](media-manager.md#separate-speech-from-music) to a regular playlist. Ordinary playback follows the list. Auto DJ plays opening speech before the first song and treats other speech as a break after the preceding song. It never picks unrelated speech from **All tracks** or a smart playlist. Speech-only playlists work with **Play all**.

1. Open a manual playlist and select **Voice-overs**, or choose **Place voice-over** from a track menu. Choose an existing recording or create a [new voice](podcasts.md#save-a-voice-over).
2. Choose a song. **Before track** and **After track** leave space for speech on its own. **Over intro** and **Over outro** play it over the start or end of that song. Set **Voice level** and, for overlays, **Music level**. Drag right for louder music, up to the original level at 0 dB.
3. Click **Add placement**. Gen Tracks adds the recording to the playlist if necessary. You can place one clip several times without duplicating its file. Use the pencil to edit a placement or the remove button to delete it.
4. Press **Play all** to hear the changes from the beginning. **Auto DJ** protects the affected side of each transition and can still blend at the other end of the song. The clips stay with their songs in Smart order.

After you add a placement the recording plays only where you placed it. Removing the last placement returns it to normal playlist order. Playing the speech row directly stays private. To send it to listeners, add the playlist to the broadcast queue or trigger a voice drop.

Placements belong to the playlist in Gen Tracks. An exported M3U or a music-only DJ render does not carry the overlay instructions. Use [Podcast → Show order](podcasts.md#add-music-and-voice-overs) for a rendered show or [Voice drops](broadcast.md#play-a-voice-drop) for a one-off announcement.

## Choose a profile

| Profile | Preferred fade | Tempo limit | How it mixes |
|---|---:|---:|---|
| Balanced | 8 s | ±3% | Gentle bass exchange for a varied queue |
| EDM | 16 s | ±6% | Longer rhythmic overlaps with a quick bass exchange |
| Festival | 8 s | ±7% | High-energy selections, quick bass swaps and an early vocal change |
| Lounge | 18 s | ±2% | Gradual changes with little tempo adjustment |
| House | 24 s | ±5% | Long overlaps grouped around eight beats |
| Pop | 5 s | ±3% | Short transitions that leave the outgoing vocal room to finish |
| Hip-hop | 4 s | ±5% | Quick vocal changes with half-time matching |
| Ambient | 30 s | 0% | Slow transitions at the original tempo |

Each profile remembers its crossfade, tempo limit and switches. **Reset profile** restores the selected profile. Looping is shared across profiles. On the next launch the app remembers your choices and waits for you to start playback.

- **Smart order** is on by default for Festival. It ranks unplayed tracks by tempo, compatible keys and energy, then checks a small group of candidates against the audio. Turn it off to follow the queue. Shuffle takes precedence until you enable Smart order again.
- **Loop queue** starts another pass when the available songs have played. Playlist edits update the next choice. Once a blend begins it finishes with its original settings. Archived tracks, Trash, individual stems and continuous DJ masters are excluded from the live song pool.
- **Crossfade** accepts 2–32 seconds. Auto DJ shortens the overlap to at most a third of either track. It can adjust the timing to follow the measured beat. The monitor shows the upcoming overlap and counts down to its start.
- **Tempo limit** accepts 0–8%. At 0% both songs keep their own tempo. With a stable pulse and a close match, Auto DJ aligns beats and changes the incoming track’s speed while preserving pitch. That speed holds for the song. Uncertain or distant tempos use a regular crossfade. Beat detection is an estimate, especially with live drums, long intros and changing tempos.
- **Balance loudness** estimates each song’s level and adjusts its playback gain. **Skip quiet edges** trims quiet starts and ends and skips fully measured digital silence. Turn it off to preserve intentional pauses. Gain and trim changes take effect as tracks are loaded.
- An unavailable file is skipped when a playable alternative exists in the queue. Use [Media manager](media-manager.md) to repair missing file links.

## Use saved vocals and bass

![A live Hip-hop transition with vocals and bass on the playing deck and vocals on the incoming deck](auto-dj-live.png)

Mixing runs locally with FFmpeg and the Rust player. It requires a 48 kHz stereo output. It needs no API key, model or GPU.

1. For more control over vocals, pause normal playback before starting Auto DJ. Choose **Prepare track → Separate stems** for the first song, or open **Audio tools → Separate stems** on any track.
2. Choose **Vocals + backing** or **Four stems**. On first use, follow the setup prompt to verify the 335 MB [Hybrid Demucs weights](manual.md#separate-vocals-and-instruments) and install a private CPU runtime if needed. Click **Separate**, preview the parts, then click **Save stems**.
3. Leave the original songs in the playlist and turn on **Use saved stems**. The monitor shows what each deck actually loaded. **Vocals** lets Auto DJ fade the first lead out before the next comes in. **Vocals + bass** also gives it an isolated low end. **Original** uses the complete recording with a filtered bass exchange. Missing or unreadable parts fall back to the remaining usable audio.

For an extended intro or outro, choose **Prepare track → Extend or replace** before the show. This starts a separate generation job. The built-in ACE-Step GGUF and Stable Audio 3 models can run it on CPU or Vulkan. Choose ACE-Step for lyrics. If none is enabled, choose **Local models** in the edit dialog. Listen to the new take, put it in the playlist and separate that take if needed. Each group of stems belongs to its source recording. Auto DJ never starts a separation or generation job on its own.

## Play to an audience

Open [Party mode](player.md) with **F10** for local visuals. For an audience, open [Broadcast](broadcast.md#build-your-broadcast-queue) with **Ctrl + 9**. Add your playlist to **Broadcast queue**, choose whether to loop it, then use **Auto DJ** there. The profile, transitions and loop setting are separate from those in your private player. Prepare stems in the library before the show.

**Mix now** inside Broadcast affects listeners. Speech rows play in order between groups of songs. A voice placement stays attached to its song even with Smart order. Pause the queue to leave [microphone and desktop inputs](broadcast.md#talk-over-music) audible. Ending the broadcast pauses the queue and leaves your private listening alone.
