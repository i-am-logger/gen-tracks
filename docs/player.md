# Players, EQ and party mode

Start a track from the library. The main window, mini player, full-screen player and party mode share one queue, position, volume and EQ. Switch views while the track plays. You can use imported recordings, generated takes and finished DJ mixes.

## Choose a mini player

Press **Ctrl + Shift + Space**. Click the palette beside the theme name to see all six designs. With the mini player focused, press **T** to cycle or use a number key.

![The same recording playing in Studio, Amp 98, Cassette, Orbit, Horizon and Vinyl](mini-players.png)

| Key | Theme | What moves during playback |
| --- | --- | --- |
| 1 | Studio | A compact spectrum next to the title, with the current cover and desktop accent |
| 2 | Amp 98 | A segmented clock and green LED meters in a Winamp-inspired deck |
| 3 | Cassette | Two tape reels on a cream and orange cassette |
| 4 | Orbit | A cyan radial spectrum around the artwork |
| 5 | Horizon | A live meter above a neon sunset and perspective grid |
| 6 | Vinyl | A spinning cover label and a tonearm that tracks song position |

Drag the header to move the window. Click the timeline to seek. Press **Esc** to return from a panel, then **Esc** again to hide the player. Playback continues. The desktop compositor controls always-on-top placement.

You can also pick a theme before starting playback in **Settings → General → Appearance** (**Ctrl + .**). Click **Save** to apply it. Changes made directly in the mini player are saved automatically.

## Shape the sound

![The Club preset playing with a preamp, ten faders and live signal meters](equalizer.png)

Open **EQ** in the player or press **Ctrl + Alt + E**. The EQ starts off. Turning it off again bypasses the curve and keeps your settings for comparison. In the mini player the same controls fit inside the window.

1. Choose **Bass boost**, **Club**, **Vocals**, **Rock**, **Acoustic** or **Late night**. The arrows step through the presets.
2. Drag one of the ten bands. The lowest frequencies are on the left and the highest on the right. Each fader moves in 1 dB increments from −12 to +12 dB. The meters behind the faders show the signal in each band.
3. Adjust **Preamp** to change the overall gain. If several bands are boosted, reduce the preamp to leave room for peaks.
4. Double-click a fader or press **0** or **Delete** while it has focus to return it to 0 dB. **Reset** selects **Flat**. Choose **Custom** to recover your last hand-adjusted curve, including the preamp.

Moving a fader or choosing a preset enables the EQ. Edits apply during library playback. Your source files, exports, DJ renders, editing previews, A/B comparisons and reference clips keep their original sound.

## Play a party set

Choose **Party mode** in a playlist’s **•••** menu to play that list. **F10** or the sparkles button opens party mode for the current playback queue. If nothing is playing yet, it starts playback. A paused track resumes. The queue loops temporarily, preserving the regular repeat setting. The next track appears beside the current title.

![Party mode showing Halo with the current track, upcoming track and playback controls](party-mode.png)

**Halo** wraps a spectrum around the cover. **Silk** draws flowing ribbons. **Prism** reflects a multicolor bar display. **Terrain** moves a wireframe landscape beneath a sunset. All four respond to the playback signal.

| Control | Action |
| --- | --- |
| **V** | Switch to the next effect |
| **A** or **Auto** | Cycle effects every 30 seconds while playing. Off by default |
| **H** or a click on the background | Hide or reveal the controls and track information |
| **Space** | Pause or resume |
| **← / →** | Seek back or forward 10 seconds |
| **Ctrl + ← / →** | Previous or next track |
| **↑ / ↓** | Raise or lower volume |
| **Ctrl + Alt + E** | Open or close the equalizer |
| **Esc** or **F10** | Return to the previous view and keep listening |

Controls fade after a few seconds. Move the pointer to bring them back. **Reduce motion** in Appearance freezes party visuals, removes automatic rotation and stops decorative mini player motion. The last manually chosen effect and the Auto setting are saved with the library.

For the cover, spectrum and timed lyrics view, press **F11** from the main window. To create a continuous audio file with transitions and keep the individual tracks, use [DJ sets](dj-sets.md). Party mode only controls playback.

## Audio requirements

On supported outputs Gen Tracks uses FFmpeg to decode the playing file into 48 kHz stereo floating-point samples for the Qt audio sink. EQ and bypass share this stream. Gain changes ramp over a short interval and a soft limiter rounds off boosted peaks. One spectrum analyzer reads the filtered samples before playback volume, so muting the speakers keeps the visuals running. There is no microphone input or online service.

If the audio output lacks the required format, switch EQ off to use ordinary Qt Multimedia playback. If the audio device changes during a song, pause and resume to reopen the output.

[Back to Gen Tracks](../README.md)
