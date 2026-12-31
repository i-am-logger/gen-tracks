# Players, EQ and party mode

Start a track from the library. The main window, mini player, full-screen player and party mode share one queue, position, volume and EQ. Switch views while the track plays. You can use imported recordings, generated takes and finished DJ mixes.

Press **Ctrl + Shift + D** to mix a playlist with [Auto DJ](auto-dj.md). Choose a profile, listen to the next transition or use **Mix now**. The two decks share the same EQ and the party display shows the next song selected by the mixer.

## Choose a mini player

Press **Ctrl + Shift + Space**. Click the palette to preview the six players with the current track. With the mini player focused, press **T** to cycle or use a number key. The window resizes to fit each design.

![The same recording playing in Studio, Amp 98, Cassette, Orbit, Horizon and Vinyl](mini-players.png)

| Key | Theme | What moves during playback |
| --- | --- | --- |
| 1 | Studio | The cover fills the upper panel. A spectrum follows the music beside the artist and genre. |
| 2 | Amp 98 | A segmented clock and green LED meters with peak indicators sit above a set of chrome keys. |
| 3 | Cassette | The hubs turn underneath a handwritten title. The tape position changes their speed. |
| 4 | Orbit | A circular spectrum surrounds the artwork. Drag the illuminated rim clockwise from the top to seek. |
| 5 | Horizon | A neon sunset frames the title. The car’s taillights pulse with the bass. |
| 6 | Vinyl | The cover label turns at 33⅓ rpm. Separate needles respond to low and high frequencies. |

Drag an empty part of the player to move it. Click the timeline to seek. Right-click, press **M** or use **•••** for common controls including shuffle, repeat, EQ and party mode. Press **Esc** to return from a panel, then **Esc** again to hide the player. **Ctrl + Enter** brings the main window back. Playback continues. The desktop compositor controls always-on-top placement.

On Omarchy, all six mini player themes hide the desktop title bar and border. Transparent corners show the desktop underneath, including the space around Orbit’s dial. Gen Tracks applies a temporary Hyprland rule only to the mini player. The main window, other apps and your desktop configuration files stay unchanged.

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

![Eclipse with the current title, next track, playback controls and waveform](party-mode.png)

Click the scene name at the top or press **G** to see the effects. Click a preview or use the arrow keys and **Enter**. Scene shortcuts work even while the controls are hidden. **Esc** closes the gallery. Playback continues as you browse.

![The twelve choices in the Party mode gallery](visuals.png)

| Key | Scene | What you see |
| --- | --- | --- |
| 1 | Eclipse | Bands of hot gas orbit a dark center. Bass changes the glow and treble brings out the stars. |
| 2 | Opal | A twisting liquid-metal knot reflects colored light. Its thickness and glints follow the track. |
| 3 | Warp | Light gates race past a wet road. Bass drives the travel speed and treble brightens passing sparks. |
| 4 | Aurora | Curtains of green and violet light drift above moonlit peaks and reflect in moving water. |
| 5 | Halo | A circular spectrum wraps around the current cover. |
| 6 | Silk | Ribbons flow across the screen. |
| 7 | Prism | The spectrum rises above its reflection. |
| 8 | Terrain | A wireframe landscape rolls beneath a sunset. |
| 9 | Night Lights | A continuous show blends the three fireworks scenes with the music. |
| 0 | Harbor Gold | Gold and blue fireworks reflect in the water beyond a suspension bridge. |
| `-` | Aurora Lake | Silver fireworks rise above the lake under moving curtains of northern lights. |
| `=` | Laser Festival | Laser fans sweep over the crowd as the stage lights pulse with the track. |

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

Controls fade after a few seconds. Move the pointer to bring them back. **Reduce motion** in Appearance freezes party visuals, disables automatic rotation and stops decorative mini player motion. Gen Tracks remembers the last manually chosen effect and the Auto setting. New libraries start on Eclipse. Existing libraries keep their choice.

OpenGL and Vulkan draw Eclipse, Opal, Warp and Aurora in real time. On Qt’s software renderer, each uses a still from the same scene with animated lights, reflections or particles responding to the track. All scenes work offline. Local animation stops while paused, minimized or browsing the gallery. [Player artwork and shader notes](player-art.md) cover the renderers and assets.

### Night Lights

For a local show, press **F10** and then **9**. For YouTube or X, choose **Broadcast → Party mode → Night Lights** and play the broadcast queue. Turn off **Show titles** for an unobstructed view. You can rehearse before going live.

Bass hits launch fireworks, high frequencies brighten the sparks and the lasers spread as the music builds. Quiet passages can bring in Aurora Lake. A strong bass return can bring the crowd and stage into view. Gen Tracks spaces out the changes and also blends scenes during steady tracks. Choose **Harbor Gold**, **Aurora Lake** or **Laser Festival** to keep a single setting.

Manually choosing any of the four fireworks options stops the separate 30-second gallery rotation. Press **A** to resume rotating through the entire gallery. The broadcast picture always follows its [own audio mix and scene selection](broadcast.md#choose-the-picture). No MP4, screen capture, microphone or model download is needed.

For the cover, spectrum and timed lyrics view, press **F11** from the main window. To create a continuous audio file with transitions and keep the individual tracks, use [DJ sets](dj-sets.md). To stream the music and choose a party effect or a radio theme for viewers, open [Broadcast](broadcast.md) with **Ctrl + 9**. Use **Add to broadcast queue** on a track or playlist to put it in the show. The bottom player, mini player and EQ stay private while the show runs. Your full-screen player can use a different effect.

## Audio requirements

On supported outputs Gen Tracks uses FFmpeg to decode the playing file into 48 kHz stereo floating-point samples for the Qt audio sink. EQ and bypass share this stream. Gain changes ramp over a short interval and a soft limiter rounds off boosted peaks. One spectrum analyzer reads the filtered samples before playback volume, so muting the speakers keeps the visuals running. The local player processes only the track. [Broadcast](broadcast.md#talk-over-music) has separate controls for optional microphone and desktop inputs.

If the audio output lacks the required format, switch EQ off to use ordinary Qt Multimedia playback. If the audio device changes during a song, pause and resume to reopen the output.

[Back to Gen Tracks](../README.md)
