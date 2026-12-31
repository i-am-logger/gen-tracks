# Player graphics

The players use Qt Quick controls and the same playback engine as the main window. Each preview in Appearance instantiates the actual player at a smaller scale. Studio displays the current recording's cover. Amp 98 draws its display, meters and keys in Qt Quick.

## Scene rendering

[PartyCanvas.qml](../src/PartyCanvas.qml) passes two clocks, the view size, bass, midrange, treble and bass transients to the selected effect. One clock measures playing time and the other integrates motion driven by the track. Only the active scene draws. A larger display uses an intermediate render target capped at 1920 × 1080 for the effects. The text, transport and waveform stay at the window's resolution.

Eclipse, Opal, Warp and Aurora use original [GLSL fragment shaders](../src/shaders). The shared shader preamble defines the Qt Quick uniform block. The [baked scene packs](../share/scenes) are embedded by CMake so users can build and run Gen Tracks without a shader compiler. To change an effect, install the optional `qt6-shadertools` package on Arch and run the following from the project root.

```sh
bin/bake-scenes
bin/test
```

Set `QSB` to the full path to [Qt Shader Baker](https://doc.qt.io/qt-6/qtshadertools-qsb.html) if it lives outside `/usr/lib/qt6/bin`. Keep the compatible pack format and the uniform layout described in [Qt Quick ShaderEffect](https://doc.qt.io/qt-6/qml-qtquick-shadereffect.html). Include the updated source and packs in the same change.

The JPEG previews in [share/scenes](../share/scenes) come from the renderers. On a software scene graph, [PartyArt](../src/partyart.cpp) composites moving accents over a frame from each shader scene. Halo, Silk, Prism and Terrain retain their original painted renderers. To refresh a thumbnail, set up a 16∶9 display, start playback, press **F10**, choose the scene and hide the controls with **H**. Use a 1920 × 1080 frame for the shader backdrops and a 640 × 360 preview for each original. Use an included cover when capturing Halo.

## Night Lights

The three original landscapes are split into sky, foreground and audience layers. These ship as JPEG and transparent PNG resources under [share/scenes](../share/scenes). The gallery uses a separate 1280 × 720 still from each renderer and a triptych for the automatic show.

[NightShow](../src/nightshow.cpp) reads the ten EQ bands from the player or the post-limiter broadcast mix. It measures bass attacks, treble and sustained energy, with a minimum scene duration of 12 seconds of active audio. The automatic show dissolves over 1.75 seconds and keeps rotating when the music stays steady. Each instance owns its own clock, launch sequence and particles.

[NightLights](../src/nightlights.cpp) draws rockets, sparks, lasers, aurora curtains and a stage on a raster surface up to 1920 × 1080. Reflections sample the moving sky and shore. The same renderer works with Qt’s software, OpenGL and Vulkan scene graphs. The automatic show prepares its other backgrounds during playback. Only a dissolve renders two scenes at once.

## Typefaces

The package includes the fonts and their SIL Open Font License files in [share/fonts](../share/fonts). The license files install alongside the application license.

| Player | Typeface | Included terms |
| --- | --- | --- |
| Cassette | [Kalam Bold](https://github.com/google/fonts/tree/main/ofl/kalam) | [Kalam OFL](../share/fonts/kalam-OFL.txt) |
| Horizon | [Chakra Petch Bold Italic](https://github.com/google/fonts/tree/main/ofl/chakrapetch) | [Chakra Petch OFL](../share/fonts/chakrapetch-OFL.txt) |
| Vinyl | [Instrument Serif Regular](https://github.com/google/fonts/tree/main/ofl/instrumentserif) | [Instrument Serif OFL](../share/fonts/instrumentserif-OFL.txt) |

## Materials and original prompts

The four images below were created with the built-in ImageGen tool and stored as JPEGs in [share/decks](../share/decks). The player adds the live controls, text, moving parts, album cover and meters. [The image provider](../src/artwork.cpp) handles cropping, scaling and transparent corners at load time. These assets ship with the app. Opening the players takes no API calls.

### Horizon

[horizon.jpg](../share/decks/horizon.jpg)

> Create a single spectacular hand-illustrated professional widescreen 16:9 key art backdrop for the face of a premium retrowave music player. Art only. A cinematic high-end painted graphic-novel print. Deep midnight indigo sky transitioning into fuchsia, vermilion and apricot electric sunset. Only on the right, the clear silhouette of a glossy black and garnet 1980s wedge-shaped sports coupe with RADIANT two bar tail lights, seen from the back at a low three-quarter view on a wet empty freeway. Place the ENTIRE low wide car on the RIGHT half, centered at 74% x and 62% y in the composition with generous room around it. Perspective streaks of reflected red neon on wet asphalt, ultra-detailed inked magenta rim lighting. Tiny glowing towers of a retro futurist skyline stretching across the frame on the far horizon, an enormous bright yellow to scarlet horizontally sliced synthwave sun in the RIGHT half at x 71%, y 36%. Black palm silhouettes along right edge, dramatic lavender-lit thin clouds. Night traffic lights are tiny and distant. Left third mostly clear dark negative space for overlaid text in the app. Intense contrast with black and deep blue shadows and brilliant expressive original lighting. Carefully finished retro airbrush poster painting, rich tactile screenprint grain and precise contour detail. Right focal composition, fill every edge. No lettering of any kind, no logos, no labels, no UI, no text, no brand names, no watermarks, no borders, no people. Landscape 16:9.

### Cassette

[tape.jpg](../share/decks/tape.jpg)

> Make a photoreal one-object product photograph of a SINGLE beautiful unbranded 1985 studio analog compact audio cassette, front side, exact flat orthographic straight-on view, no perspective distortion. Entire tape is visible on a solid black background. The cassette is centered, squared up, with the longest edge fully horizontal, filling 96% of the image width. Landscape image, cassette has an approximately 1.6:1 aspect ratio. Craft and material authenticity are critical. Dark smoked translucent graphite mechanical shell with visible warm brown internal spools, beautifully detailed machined edges, precision ribs, stamped corners, five specular silver countersunk screws, genuine chrome studio reflections and tiny scuffs. A pristine large cream ivory paper label covering most of the top 65% of the face: its upper region is completely unprinted and BLANK with broad empty cream writing space, no logos or markings. Across the MIDDLE is a nostalgic 1970s wraparound orange red and yellow racing stripe, passing through the center of the two reel hubs. At the center, a wide smoked clear plastic window with real tape and two visible symmetrical white toothed tape reel hubs horizontally aligned. The bottom third is richly textured ridged translucent black plastic with the usual trapezoid tape-loading edge. Premium vintage object. Cleanly art directed professional editorial film photography, extreme macro detail, dramatic raking cool light from the upper left with soft warm highlights. No perspective, no rotation, strictly face on. Absolutely NO PRINTING OR WRITING, NO TEXT, NO letters or numbers anywhere, no graphic overlays, no UI. We will write track names on the blank ivory paper label digitally at runtime.

### Vinyl

[vinyl.jpg](../share/decks/vinyl.jpg)

> Generate a single high-end product photograph of a vintage 1970s audiophile vinyl turntable, directly from above at 90 degrees orthographic, full bleed to all edges, zero perspective. The frame itself is the rectangular honey-colored medium dark walnut plinth, from edge to edge. Wide landscape 1.9:1. The LEFT HALF is dominated by a large glossy jet black vinyl LP disc with crisp very finely resolved concentric grooves, a small completely black blank circular label and center spindle, mounted on a polished silver metal platter with a finely knurled stroboscopic rim. The record is perfectly circular, centered at x 26% y 50%, and almost touches the top and bottom with a small margin: width 48% of image or 90% of image height. Warm glowing white studio lights reflected across the real grooves. At x=55% near the top, a beautifully engineered brushed silver curved metal tonearm with a smoked black stylus and counterweight drops onto the right side of the record. Crucial: The rightmost 38 percent of the picture is completely BLANK continuous warm teak woodgrain surface, subtly varnished with horizontal grain and gentle darkening at the right edge, no objects on this surface. The wood grain fills the whole background. The wood along the far left and far right boundaries is uninterrupted unprinted wood. No knobs or controls anywhere, just that record on its platter and tonearm. No outer border, no remote, no table, no other components. Premium, timeless, warm golden light, tactile editorial macro details, beautifully lit reflections and soft shadows, genuine material depth. No visible logos, words, stickers, markings, text, labels or writing. Full bleed; this will become a dynamic music player material.

### Orbit

[orbit.jpg](../share/decks/orbit.jpg)

> Product photograph of a SINGLE PERFECTLY CIRCULAR unbranded science fiction audio device bezel, a physical titanium gunmetal and polished dark zirconium precision MACHINED RING, shot head-on perfectly square centered in the square composition, macro orthographic view. The outer circular diameter spans 96% of the image. The center cavity is a perfectly clean pure near-black smooth glass disk spanning about 74% of the entire image diameter. Important: the center is absolutely flat, large empty BLACK SPACE. Only the outer rim is detailed. High end premium sci-fi industrial design, realistic Japanese camera lens engineering mixed with a precision Swiss watch, machined dark gray and iridescent steel with engraved fine white tick marks and sculpted industrial beveled edges, 3 or 4 small vivid signal orange anodized lugs with a hint of knurling and glowing ice-blue arc illumination. Meticulous concentric brushed circular metal, black chrome, high-end tactile details and contrast, tiny precision bolts, epic cinematic highlights. Outer ring is visually thin and restrained, about 12% width of the image on either side. No protrusions beyond the circle, perfectly round silhouette. No letters, no text, no numbers, no logos, no watch hands, no buttons, no screen information. Pure black background outside the ring, no shadow. This is an empty physical bezel component to frame a programmed round interface, do not design any interface in the center. Square image.

[Back to the player guide](player.md)
