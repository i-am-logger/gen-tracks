# Broadcast

Open **Broadcast** in the sidebar or press **Ctrl + 9**. Start with your player, mix in a microphone or a desktop app, or host a voice-only show. Icecast takes audio. YouTube and X share one video composition. All three receive the same audio mix.

[Levels](#set-your-levels) · [Talk over music](#talk-over-music) · [Voice drops](#play-a-voice-drop) · [Destinations](#connect-a-destination) · [MP4 video](#stream-an-mp4) · [Visuals and screen sharing](#choose-the-picture)

![Local simulcast test with Eclipse on two video feeds and the mix on three destinations](broadcast.png)

## Start a show

1. Play a track, queue a [playlist](manual.md#generate-into-a-playlist) or play a [continuous DJ mix](dj-sets.md). Choosing a playlist starts it immediately. For a talk show, [set up your microphone](#talk-over-music).
2. Use **Set up** next to a destination. Save the connection, then use the switches to select one service or any combination. On a narrow window, use **Audio & setup** (the sliders in the header) to jump to these controls.
3. Check [Program audio](#set-your-levels) while playing a track or speaking. For video, choose your picture, check the preview and select the quality. Set the station name before starting.
4. Click **Go live** to review the sources and destinations. Confirm **Go live** to connect. The player starts or resumes if you included music. Check the receiving service's preview, visibility and event controls. A live connection in Gen Tracks means the encoder is sending data. Only the receiving service knows whether viewers can watch.
5. **End broadcast** stops every connection. The square beside one service stops only that destination. Local playback continues. You may also need to end the public event on the receiving service.

To mix existing songs live, choose **Auto DJ** below the playlist picker. Pick your playlist and profile, start the mix and check the next song before going live. **Mix now** starts the next transition early. Opening [Auto DJ](auto-dj.md) or playing a playlist by itself leaves all destinations disconnected until you confirm **Go live**.

## Set your levels

In **Broadcast → Program audio**, start with **On air** at **0 dB**. Adjust **Monitor** until you're comfortable. Play a few loud and quiet passages and watch the L and R bars. Previewing levels sends nothing to a server.

| Control | What you hear | What listeners hear |
| --- | --- | --- |
| **Monitor**, the player or mini player volume, system volume or mute | Louder, quieter or muted | No change |
| **On air** volume or mute | No change | Adjusted volume or silence on every destination |
| **Inputs** channel levels, mute and mic or manual music reduction | No change | The adjusted mix |
| **Voice drops** with Preview on | The private recording | No change |
| A live pad or a scheduled voice-over | The recording over or between tracks | The recording and any music dip |
| **Video audio** | The soundtrack at your monitor level | The soundtrack in the mix when enabled |
| Pause, seek, skip, equalizer or Auto DJ | Your changes | The same changes to music |

**Monitor** and **On air** get louder to the right. **On air** adjusts gain from −36 to +6 dB. The L and R meters below it show the outgoing level in dBFS, where 0 is the digital ceiling. For example, adding 6 dB to a peak of −12 dBFS gives −6 dBFS with leveling off.

**Go live** locks **On air**. Use the padlock to unlock before adjusting the fader, muting the stream or changing automatic leveling. Click it again to protect the new settings. The speaker icon in each row mutes just that path. Muting the stream keeps the track, clock and connections running. If you start with it muted, the confirmation says **Go live muted**. Pausing a track leaves open microphone and desktop channels audible.

Open **Audio settings** with the sliders button beside **Program audio**.

- **Monitor output** follows your system default or routes the main player to a particular stereo output. With a specific device selected, disconnecting it leaves monitoring silent until it reconnects or you choose another output. You can keep broadcasting even with no compatible local output. Monitor devices need 48 kHz stereo float support.
- **Automatic leveling** is optional and off by default. It follows short-term loudness, aiming for −16 LUFS with up to 12 dB of adjustment before the On air fader. Use it for tracks with different recording levels. Leave it off to keep a mastered mix's loudness changes.
- **Peak limiter** stays on. The meters show the outgoing stereo sample peaks after processing, before AAC or MP3 encoding. The limiter leaves 1 dB of headroom. **Peak caught** means the input to the limiter reached full scale. Lower **On air** if it appears often. **Reset to 0 dB** restores the fader without changing leveling.

Gen Tracks saves your monitor output, volumes and leveling choice. Each broadcast starts locked. The stream mute lasts for the current app session. A **No signal** alert appears after six seconds of silence unless you muted the stream on purpose. Check your input meters, playback and queue.

## Talk over music

Open **Broadcast → Program audio → Inputs**. Wear headphones so the microphone does not pick up your speakers. The monitor plays the main player. Gen Tracks does not send your microphone back to your headphones.

![Music, microphone and desktop audio with individual meters and controls for speaking over music](broadcast-inputs.png)

1. Choose a **Microphone** and switch it on. Speak at your usual volume and adjust its level. The meter should respond to your voice without regularly hitting red.
2. For a remote guest or another player, start audio in that app. Under **Desktop audio**, select its playback stream and switch it on. **All other apps** includes notifications, calls and apps you open later. Gen Tracks excludes its own playback. Sharing a screen or area alone never adds desktop sound.
3. Set **Music level** beside **Talk over** or in **Inputs**. Start at **25%** and drag right for louder music under your voice. **0%** silences the music, **50%** halves its signal level (−6.02 dB) and **100%** leaves it unchanged (0 dB).
4. Leave **Lower music when I speak** on for automatic control. The default threshold is −36 dB. Move it toward −54 dB for a quiet voice or toward −18 dB if background noise triggers it. A 350 ms hold bridges pauses. **Fade timing** sets how fast music drops (10–500 ms, initially 40) and returns (100–3000 ms, initially 600). Enable **Lower desktop audio too** for a backing track. Leave it off for a guest.
5. For a voice-only intro, mute **Music** in Inputs before going live. Start the player and unmute Music when you want to bring it in. Click a channel's dB readout to return its level to zero.

**Hold Talk over** while speaking. Release after at least 350 ms to restore the prior level. A quick tap keeps the music low until you tap **Restore**. **Ctrl + Shift + H** toggles the same control. The microphone stays as you set it.

**Click the percentage** to see or edit the dB value. Press **Enter** to save or **Esc** to cancel. The percentage rounds for display. A saved −12 dB setting still applies exactly and reads **25%**. In **Inputs**, hover over any of the four dB presets to see the corresponding percentage.

Automatic lowering, voice drops and Talk over share one reduction. A deeper cut from a scheduled voice-over takes precedence. Video audio also dips.

**Done** keeps your inputs active. **Mic** and **Apps** stay on the mixer while enabled. **Ctrl + Shift + B** toggles the enabled mic in Gen Tracks, including from another page while live. You can also use the microphone button in the player. On air can stay locked. Adding a new input during a broadcast requires confirmation.

**Privacy.** The mic and desktop start off. Choosing a source alone does not capture audio. Muting one closes its capture stream. Switching it off lets you choose a different source. If a selected mic or app disappears, select it again to resume. Leaving Broadcast or minimizing while off air releases the sources. Going to another page during a live show keeps them running. **End broadcast** releases both. Gen Tracks remembers gain and ducking preferences without storing microphone audio or restoring active inputs on launch.

## Play a voice drop

![Six assigned voice pads and music playing on the broadcast desk](voice-drops.png)

1. Expand **Voice drops** and choose an empty pad. Search **Speech**, switch to **All types** for a jingle, or choose **Import audio**. **New voice** [creates a recording](podcasts.md#save-a-voice-over). In [Media manager → Speech](media-manager.md#separate-speech-from-music), drag a recording to a pad.
2. Choose a board name to make, rename or delete sets of six pads. Clearing or replacing a pad leaves its file in the library.
3. Turn on **Preview** to hear pads in headphones. Check that **Monitor** is up. The switch stays on when you go live. Private previews leave music and the stream untouched. Wear headphones when a microphone is open.
4. Turn Preview off to perform. Click a pad or press **Alt + 1** through **Alt + 6** to play its clip over the current song. Click again to stop. Starting another pad replaces the first. The slider below the pads sets the voice level. Playing a drop lowers the music for both you and listeners.
5. For one announcement between songs, open a pad’s **… → After current track** before the crossfade starts. Playback waits for the clip, then continues. A new request replaces the queued one. **Stop** or **Ctrl + Shift + X** stops a pad and clears its pending request. For a repeating show, [place voice-overs in a playlist](auto-dj.md#place-voice-overs-in-a-playlist).

Pad shortcuts work in the main window on Broadcast, in the Speech view, or during a live show. They pause while typing or using a dialog. **Preview in headphones** and **Play on air** in the pad menu explicitly choose a route. To start with only stored recordings, assign a pad, pause the player and mute **Music** in Inputs. Listeners hear silence until you trigger a pad or open a source.

## Connect a destination

| Destination | What to enter | What it receives |
|---|---|---|
| [Icecast](https://icecast.org/docs/icecast-trunk/basic_setup/) | Full mount URL such as `https://radio.example.org:8443/live.mp3`, source username (often `source`) and source password | 192 kbps stereo MP3 with the station name, using a source PUT request |
| [YouTube Live](https://support.google.com/youtube/answer/2907883) | In YouTube Studio, open the live control room and select your stream. Copy the server URL and stream key into separate fields. Gen Tracks supplies the primary [RTMPS server](https://developers.google.com/youtube/data/live/guides/rtmps-ingestion) by default. | H.264 video and stereo AAC |
| [X](https://help.x.com/en/using-x/how-to-use-live-producer) | Create an RTMP source in Media Studio Producer. Copy its regional RTMPS URL and stream key. Create a broadcast using that source and choose when to make it live. | H.264 video and stereo AAC |

Gen Tracks is an encoder. It needs an existing Icecast host or an account with live ingest access. It doesn't create platform events or change account visibility. For a first test, use an isolated mount or a private event and check the platform's auto-start setting. The Icecast source asks the host to omit it from public directories. Anyone who can access the mount may still be able to listen.

Prefer HTTPS and RTMPS. With plain HTTP or RTMP the stream and credentials travel without encryption. Keep the password or key out of the server URL. By default, credentials last only until you close the app. **Save in desktop keyring** uses Secret Service through `secret-tool` and associates the credentials with this library, service and address. Re-enter the key to replace a connection. The settings button beside a service also lets you remove its saved entry. A saved service starts switched off on the next launch.

If the desktop keyring is unavailable, **Save** still works for this session. To save across launches, start or unlock a Secret Service provider in your desktop session, then click **Retry** and enable **Save in desktop keyring**. A GPG PIN prompt alone does not provide Secret Service. Saving the connection does not start a broadcast.

## Stream an MP4

Choose **Broadcast → Video → Choose video** or drop a local MP4 onto Broadcast. Use a file you have permission to stream. Check the preview before going live. A file with H.264 video and AAC sound is a good starting point. The player accepts up to 4K, including portrait videos and clips without sound.

![The MP4 preview, transport, frame controls and video audio switch in Broadcast](broadcast-video.png)

| To do this | Use these controls |
| --- | --- |
| Loop visuals over a DJ set | Leave **Loop** on and **Video audio** off. Your existing mix continues. |
| Play a short segment | Turn off **Loop**. The last frame stays on screen until you restart, replace the clip or switch to another visual. The broadcast stays connected. |
| Include the soundtrack | Turn on **Video audio** and adjust its dB slider. Choose **Mute music** to remove the song from the outgoing mix. Your other enabled sources remain audible. **Unmute music** brings the player back. |
| Fit a vertical or square video | Leave **Fill frame** off to keep the entire image. Turn it on to fill the 16:9 frame with a centered crop. |
| Cue or replay | Use the controls under the preview to pause, seek or restart the MP4 independently of the music player. |

When you go live, the MP4 starts from the beginning. During a show, **Replace** asks before putting a new video on air. The old picture stays until a frame can be decoded. Each new file starts with its audio muted. Enabling video sound live requires a separate confirmation. Pausing the film pauses its soundtrack. The MP4 file name and controls stay off the video feed. The file path and audio switch are never restored on launch.

YouTube and X share the picture. If Icecast is also connected it gets the same audio mix, including any enabled video sound. For an Icecast-only show the video source stays off.

## Choose the picture

![Broadcast with the Cassette radio theme selected and destination controls](broadcast-radio.png)

Broadcast visualizers follow the combined audio after the limiter. During a voice break with music paused or muted, title overlays use generic input labels so the microphone and app names stay private. A screen share still shows everything in your selected image.

- **Party mode** uses the eight effects in the [party gallery](player.md#play-a-party-set). Its broadcast selection is independent of the local full-screen player. Turn **Show titles** off for uninterrupted visuals.
- **Radio** includes Sleeve, Pulse and Dusk plus the six mini player designs. They follow the track and its artwork. **Add image** sets a station image for the session.
- **Cover** shows the current artwork or a photograph or illustration you choose. Drop a local JPEG, PNG or WebP (up to 64 megapixels) onto the page, or choose **Add image**. **Fill frame** crops it to 16:9. Turn off **Show titles** for an unadorned still. **Remove image** returns to the track's cover. This leaves the library unchanged.
- **Video** plays a [local MP4](#stream-an-mp4). Use **Loop** to keep the picture moving.
- **Screen** opens the desktop's screen-sharing picker on [Wayland](https://doc.qt.io/qt-6/qscreencapture.html). Select the display or window offered by your portal. Keep this app outside the shared region to avoid a repeating image.
- **Area** opens the same picker and freezes a frame for selection. Drag in either direction and choose **Use area**. Check the live preview, then **Redraw** if necessary. Gen Tracks crops before rescaling and adds black bars to preserve the selected aspect ratio.

While live, switch between Party mode, Radio, Cover and Video without interrupting the music player. Choose any screen or region **before** you start. Treat everything visible in that area, including notifications, as public. The editor never substitutes a different display or falls back to the full screen if a crop becomes invalid. **Stop sharing**, a lost capture or a change to the cropped display's dimensions ends the video connections. Icecast can continue independently. Leaving the page releases any screen preview that is still off air. No share, selection rectangle or custom image path is restored at startup.

## Monitor the stream

- Music follows the main [player and equalizer](player.md). Separate reference and editing previews stay local. **Inputs** mixes any enabled microphone and desktop audio with music before the final volume adjustment and peak limiter. Adjusting an app’s own playback or a microphone’s hardware level can change that input.
- **Loop queue on air** wraps the queue when it ends. Turn it off for a single pass. While live, the player’s repeat controls apply to the broadcast. Ending the broadcast restores your previous local repeat mode. End the broadcast when you finish. You can keep working in the library while broadcasting. The sidebar shows the live connection and **Ctrl + 9** returns to the controls.
- Each service shows its connection state and media bytes sent during the session. Bytes exclude transport overhead and say nothing about viewer counts or platform billing. A stalled connection can retry independently after 2, 5 and 12 seconds. If every service fails, the stream ends.
- The video presets use 30 fps, H.264 and 128 kbps AAC at 48 kHz. Choose 720p at 2.5, 4 or 6 Mbps, or 1080p at 9 Mbps. Keyframes are two seconds apart for YouTube alone and three seconds apart when X is selected. Both video destinations reuse one encode, but each needs its own upload bandwidth. Two 4 Mbps feeds plus Icecast use about **8.45 Mbps** before transport overhead. Leave extra bandwidth for fluctuations. See [YouTube encoder settings](https://support.google.com/youtube/answer/2853702) and [X Producer specifications](https://help.x.com/en/using-x/how-to-use-live-producer).
- If connections drop or frames skip, try a lower bitrate or 720p and check upload speed and CPU load. For screen sharing, check the desktop portal and PipeWire. For Icecast, make sure the mount accepts an MP3 source, the credentials belong to a source user and another encoder is not using the same mount.
