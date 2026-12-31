# Broadcast

Open **Broadcast** in the sidebar or press **Ctrl + 9**. Your main player is the audio source. Icecast takes an audio stream. YouTube and X share a single video composition, so the picture in the preview goes to both.

![Gen Tracks sending audio to Icecast and the Eclipse scene to two video receivers in a local test](broadcast.png)

## Start a show

1. Play a track, queue a [playlist](manual.md#generate-into-a-playlist) or play a [continuous DJ mix](dj-sets.md). Choosing a playlist under **Program audio** starts it immediately. If you have a mix playing already, keep the current queue.
2. Use **Set up** next to a destination. Save the connection, then use the switches to select one service or any combination. On a narrow window, use **Destinations** in the header to jump to these controls.
3. For video, choose your picture, check the preview and select the quality. Set the station name before starting.
4. Click **Go live** to review your selections. Confirm **Go live** to connect and start or resume playback. Check the receiving service's preview, visibility and event controls. A live connection in Gen Tracks means the encoder is sending data. Only the receiving service knows whether viewers can watch.
5. **End broadcast** stops every connection. The square beside one service stops only that destination. Local playback continues. You may also need to end the public event on the receiving service.

To mix existing songs live, choose **Program audio → Auto DJ**. Pick your playlist and profile, start the mix and check the next song before going live. **Mix now** starts the next transition early. Opening [Auto DJ](auto-dj.md) or playing a playlist by itself leaves all destinations disconnected until you confirm **Go live**.

## Connect a destination

| Destination | What to enter | What it receives |
|---|---|---|
| [Icecast](https://icecast.org/docs/icecast-trunk/basic_setup/) | Full mount URL such as `https://radio.example.org:8443/live.mp3`, source username (often `source`) and source password | 192 kbps stereo MP3 with the station name, using a source PUT request |
| [YouTube Live](https://support.google.com/youtube/answer/2907883) | In YouTube Studio, open the live control room and select your stream. Copy the server URL and stream key into separate fields. Gen Tracks supplies the primary [RTMPS server](https://developers.google.com/youtube/data/live/guides/rtmps-ingestion) by default. | H.264 video and stereo AAC |
| [X](https://help.x.com/en/using-x/how-to-use-live-producer) | Create an RTMP source in Media Studio Producer. Copy its regional RTMPS URL and stream key. Create a broadcast using that source and choose when to make it live. | H.264 video and stereo AAC |

Gen Tracks is an encoder. It needs an existing Icecast host or an account with live ingest access. It doesn't create platform events or change account visibility. For a first test, use an isolated mount or a private event and check the platform's auto-start setting. The Icecast source asks the host to omit it from public directories. Anyone who can access the mount may still be able to listen.

Prefer HTTPS and RTMPS. With plain HTTP or RTMP the stream and credentials travel without encryption. Keep the password or key out of the server URL. By default, credentials last only until you close the app. **Save in desktop keyring** uses Secret Service through `secret-tool` and associates the credentials with this library, service and address. Re-enter the key to replace a connection. The settings button beside a service also lets you remove its saved entry. A saved service starts switched off on the next launch.

If the desktop keyring is unavailable, **Save** still works for this session. To save across launches, start or unlock a Secret Service provider in your desktop session, then click **Retry** and enable **Save in desktop keyring**. A GPG PIN prompt alone does not provide Secret Service. Saving the connection does not start a broadcast.

## Choose the picture

![Broadcast with the Sleeve radio theme selected, the Pulse and Dusk previews and each destination's Set up button](broadcast-radio.png)

The preview fits the space above the player as you resize the window. For **Party mode**, **Radio** and **Cover**, use **−** to make room for more controls or **+** to inspect a detail. At more than 100%, drag the picture to pan. Click **Fit** to see the full frame again. The 50–200% range affects only your monitor. Viewers always receive the full composition at the selected resolution.

**Screen** and **Area** always show the entire shared picture. To change what viewers see, change the source or redraw the area.

- **Party mode** uses the eight effects in the [party gallery](player.md#play-a-party-set). Its broadcast selection is independent of the local full-screen player. Turn **Show titles** off for uninterrupted visuals.
- **Radio** includes Sleeve, Pulse and Dusk plus the six mini player designs. They follow the track and its artwork. **Add image** sets a station image for the session.
- **Cover** shows the current artwork or a photograph or illustration you choose. Drop a local JPEG, PNG or WebP (up to 64 megapixels) onto the page, or choose **Add image**. **Fill frame** crops it to 16:9. Turn off **Show titles** for an unadorned still. **Remove image** returns to the track's cover. This leaves the library unchanged.
- **Screen** opens the desktop's screen-sharing picker on [Wayland](https://doc.qt.io/qt-6/qscreencapture.html). Select the display or window offered by your portal. Keep this app outside the shared region to avoid a repeating image.
- **Area** opens the same picker and freezes a frame for selection. Drag in either direction and choose **Use area**. Check the live preview, then **Redraw** if necessary. Gen Tracks crops before rescaling and adds black bars to preserve the selected aspect ratio.

While live, switch between Party mode, Radio and Cover without interrupting playback. Choose any screen or region **before** you start. Treat everything visible in that area, including notifications, as public. The editor never substitutes a different display or falls back to the full screen if a crop becomes invalid. **Stop sharing**, a lost capture or a change to the cropped display's dimensions ends the video connections. Icecast can continue independently. Leaving the page releases any screen preview that is still off air. No share, selection rectangle or custom image path is restored at startup.

## Monitor the stream

- The main [player and equalizer](player.md) determine the audio. Speaker volume and mute affect your local output only. The microphone, other desktop applications and separate reference or editing previews are excluded. Pausing the main player sends silence. Seeking or changing tracks is audible to listeners.
- **Loop queue on air** wraps the queue when it ends. Turn it off for a single pass. While live, the player’s repeat controls apply to the broadcast. Ending the broadcast restores your previous local repeat mode. End the broadcast when you finish. You can keep working in the library while broadcasting. The sidebar shows the live connection and **Ctrl + 9** returns to the controls.
- Each service shows its connection state and media bytes sent during the session. Bytes exclude transport overhead and say nothing about viewer counts or platform billing. A stalled connection can retry independently after 2, 5 and 12 seconds. If every service fails, the stream ends.
- The video presets use 30 fps, H.264 and 128 kbps AAC at 48 kHz. Choose 720p at 2.5, 4 or 6 Mbps, or 1080p at 9 Mbps. Keyframes are two seconds apart for YouTube alone and three seconds apart when X is selected. Both video destinations reuse one encode, but each needs its own upload bandwidth. Two 4 Mbps feeds plus Icecast use about **8.45 Mbps** before transport overhead. Leave extra bandwidth for fluctuations. See [YouTube encoder settings](https://support.google.com/youtube/answer/2853702) and [X Producer specifications](https://help.x.com/en/using-x/how-to-use-live-producer).
- If connections drop or frames skip, try a lower bitrate or 720p and check upload speed and CPU load. For screen sharing, check the desktop portal and PipeWire. For Icecast, make sure the mount accepts an MP3 source, the credentials belong to a source user and another encoder is not using the same mount.
