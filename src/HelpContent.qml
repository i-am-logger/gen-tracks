pragma ComponentBehavior: Bound
import QtQuick

// The English copy also builds docs/help.md using tools/help.py.
QtObject {
    readonly property var guides: [
        ["layers",qsTr("Get started with local models"),qsTr("In Settings → Local models, choose a trusted folder and rescan it. Enable an existing model or review the size and terms before downloading. Flash, ACE-Step and MiniMax Music 3 have different hardware needs. You can import and play music without installing any model."),"Ctrl+Alt+M"],
        ["cloud",qsTr("Connect a cloud service"),qsTr("Open Settings → Cloud. Save your ACE Cloud, Google Lyria, ElevenLabs or OpenRouter key to the desktop keyring and test the connection. OpenRouter helps write text. Choose a music provider in Studio for audio. Check API usage for recorded requests and estimates."),"Ctrl+Alt+K"],
        ["audio-lines",qsTr("Make a track"),qsTr("In Studio, describe the sound and how it changes. Pick a model, genre and length. Set Tracks to generate up to 100 takes, one at a time. Use Track details for the tempo, key and destination. Review any cloud charges before confirming."),"Ctrl+Enter"],
        ["wand-sparkles",qsTr("Write prompts and lyrics"),qsTr("Use Inspire me for an idea or Enhance to refine your prompt with a local 5Hz model or OpenRouter. Switch to vocals to write or draft lyrics. Bookmark a prompt to reuse it. Track info keeps the recipe for each take."),"Ctrl+J"],
        ["file-audio",qsTr("Reference audio and variations"),qsTr("Choose a recording you have permission to use. Pick a compatible model, select a passage and add a prompt. To explore a saved track, select it and press V. Versions links related takes. Review the provider and upload details when using cloud references."),"Ctrl+R"],
        ["layers",qsTr("Manage the queue"),qsTr("See which take is rendering, pause the queue, retry a failed job or cancel a request. Flash can preview part of a render when streaming is enabled. The resource panel shows memory use and active model workers."),"Ctrl+3"],
        ["list-music",qsTr("Playlists and albums"),qsTr("Create or select a playlist to send new tracks there. The menu beside the title changes the destination. Smart playlists update by rule. Select tracks and create an album to share credits and artwork."),"Ctrl+Shift+N"],
        ["files",qsTr("Manage files and metadata"),qsTr("Import files or a folder. Media manager lets you edit titles, genres and tags in bulk, find missing audio and relink it. Trash keeps files on disk. Export a selection to make separate copies."),"Ctrl+8"],
        ["star",qsTr("Review and compare"),qsTr("Rate a take, shortlist it, mark a winner or archive it. Select two takes and compare them with A and B. Use audio analysis to check loudness, tempo, key and similar recordings."),"Ctrl+B"],
        ["image",qsTr("Cover art"),qsTr("Press F2 to choose a custom cover or drop an image on the library and review the crop. For generated artwork, enable FLUX or Qwen-Image under Local models, describe the cover and choose Use cover."),"Ctrl+Alt+G"],
        ["scissors",qsTr("Edit audio and stems"),qsTr("Trim, split, loop or master a track. Select two tracks to join them. Preview before saving a linked edit. For supported local setups, use Demucs to separate stems or ACE-Step to extend a track or replace a section."),"Ctrl+T"],
        ["timer",qsTr("Time lyrics"),qsTr("Load an LRC file or enter one line at a time. Play the track, then press Ctrl+Enter at each line. Save and open the full-screen player to follow the words."),"Ctrl+Shift+L"],
        ["headphones",qsTr("Playback and the mini player"),qsTr("Click a cover to play, click the waveform to seek, or open the equalizer for listening presets. Float the mini player and use T to cycle skins or 1–6 to select one. Ctrl+Enter returns to Studio."),"Ctrl+Shift+Space"],
        ["sparkles",qsTr("Party mode"),qsTr("Start a track and open Party mode. Press G for the gallery, 1–8 to choose a scene or A to rotate automatically. Use H to hide the controls and Esc to return."),"F10"],
        ["auto-dj",qsTr("Auto DJ"),qsTr("Choose a playlist or the current queue, then select a profile such as Festival, House or Lounge. Preview the transition and enable Auto DJ for live mixing. Existing stems can help with transitions. Original files stay intact."),"Ctrl+Shift+D"],
        ["disc-3",qsTr("Create DJ set"),qsTr("Describe the opening, middle and ending, choose a target duration and review the plan. You get individual tracks and a continuous mix. To mix existing music, select a playlist with at least two tracks first."),"Ctrl+Alt+D"],
        ["radio",qsTr("Broadcast"),qsTr("Connect Icecast, YouTube or X. Choose one or several destinations. For video, pick a Party mode effect, radio theme, image, screen or region. Review the preview and streaming rights before going live. Stop all connections when finished."),"Ctrl+9"],
        ["database-backup",qsTr("Backups and recovery"),qsTr("Settings → Backups creates library and artwork snapshots. Keep a separate backup of your audio. To restore, close Gen Tracks and run gen-tracks restore-backup with a snapshot and a new destination folder."),"Ctrl+,"],
        ["info",qsTr("Appearance and updates"),qsTr("Change the accent, spacing and motion under Settings → General. About shows the version and update controls. A verified update takes effect after you close all Gen Tracks windows and launch again."),"Ctrl+,"]
    ]
    readonly property var groups: [
        [qsTr("Navigation"),[
            [qsTr("Quick actions"),"Ctrl+Shift+P"],
            [qsTr("Search tracks"),"Ctrl+K / Ctrl+F"],
            [qsTr("Studio"),"Ctrl+1"],
            [qsTr("All tracks"),"Ctrl+2"],
            [qsTr("Queue"),"Ctrl+3"],
            [qsTr("Favorites"),"Ctrl+4"],
            [qsTr("Saved prompts"),"Ctrl+5"],
            [qsTr("Review"),"Ctrl+6"],
            [qsTr("Albums"),"Ctrl+7"],
            [qsTr("Media manager"),"Ctrl+8"],
            [qsTr("Broadcast"),"Ctrl+9"],
            [qsTr("List or grid view"),"Ctrl+G"],
            [qsTr("Reload library"),"F5"]
        ]],
        [qsTr("Studio"),[
            [qsTr("Focus music prompt"),"Ctrl+N"],
            [qsTr("Enhance prompt"),"Ctrl+J"],
            [qsTr("Model settings"),"Ctrl+M"],
            [qsTr("Track details"),"Ctrl+D"],
            [qsTr("Reference audio"),"Ctrl+R"],
            [qsTr("Vocals & lyrics"),"Ctrl+L"],
            [qsTr("Generate"),"Ctrl+Enter"],
            [qsTr("Compare models"),"Ctrl+Shift+G"],
            [qsTr("Create DJ set"),"Ctrl+Alt+D"],
            [qsTr("Advance a DJ plan or generate a cover in its dialog"),"Ctrl+Enter"]
        ]],
        [qsTr("Library"),[
            [qsTr("Import audio files"),"Ctrl+O"],
            [qsTr("Import folder"),"Ctrl+Shift+O"],
            [qsTr("New playlist"),"Ctrl+Shift+N"],
            [qsTr("New smart playlist"),"Ctrl+Shift+M"],
            [qsTr("Add to playlist"),"Ctrl+P"],
            [qsTr("Create album"),"Ctrl+Shift+A"],
            [qsTr("Select all tracks"),"Ctrl+A"],
            [qsTr("Exit selection"),"Esc"],
            [qsTr("Track info"),"Ctrl+I"],
            [qsTr("Edit track"),"F2"],
            [qsTr("Generate cover"),"Ctrl+Alt+G"],
            [qsTr("Suggest tags"),"Ctrl+Shift+J"],
            [qsTr("Export"),"Ctrl+E"],
            [qsTr("Export tracks"),"Ctrl+Shift+E"],
            [qsTr("Undo or redo"),"Ctrl+Z / Ctrl+Shift+Z"],
            [qsTr("Trash or remove selected entries in Media manager"),"Delete"]
        ]],
        [qsTr("Review"),[
            [qsTr("Rate & review"),"R"],
            [qsTr("Rate or clear"),"1–5 / 0"],
            [qsTr("Shortlist, winner, archive, unreviewed"),"S / W / A / U"],
            [qsTr("Create variation"),"V"],
            [qsTr("Versions"),"Ctrl+H"],
            [qsTr("Compare takes"),"Ctrl+B"],
            [qsTr("Choose a take in Compare"),"A / B"],
            [qsTr("Play or pause in Compare"),"Space"],
            [qsTr("Seek 5 seconds in Compare"),"← / →"]
        ]],
        [qsTr("Edit audio"),[
            [qsTr("Edit audio"),"Ctrl+T"],
            [qsTr("Separate stems"),"Ctrl+Shift+S"],
            [qsTr("Extend or replace"),"Ctrl+Shift+T"],
            [qsTr("Audio analysis"),"Ctrl+Shift+I"],
            [qsTr("Time lyrics"),"Ctrl+Shift+L"],
            [qsTr("Play or pause while timing lyrics"),"Ctrl+Space"],
            [qsTr("Stamp the current line"),"Ctrl+Enter"]
        ]],
        [qsTr("Playback"),[
            [qsTr("Play or pause"),"Space"],
            [qsTr("Seek 10 seconds"),"← / →"],
            [qsTr("Previous or next"),"Ctrl+← / Ctrl+→"],
            [qsTr("Auto DJ"),"Ctrl+Shift+D"],
            [qsTr("Equalizer"),"Ctrl+Alt+E"],
            [qsTr("Reset the focused EQ band"),"0 / Delete"],
            [qsTr("Full-screen player"),"F11"],
            [qsTr("Mini player"),"Ctrl+Shift+Space"],
            [qsTr("Party mode"),"F10"],
            [qsTr("Leave full screen"),"Esc / F11"]
        ]],
        [qsTr("Full-screen player"),[
            [qsTr("Play or pause"),"Space"],
            [qsTr("Seek 10 seconds"),"← / →"],
            [qsTr("Previous or next"),"Ctrl+← / Ctrl+→"],
            [qsTr("Time lyrics"),"Ctrl+Shift+L"],
            [qsTr("Equalizer"),"Ctrl+Alt+E"],
            [qsTr("Party mode"),"F10"],
            [qsTr("Leave full screen"),"Esc / F11"]
        ]],
        [qsTr("Mini player"),[
            [qsTr("Cycle themes or choose one"),"T / 1–6"],
            [qsTr("Show controls"),"M"],
            [qsTr("Play or pause"),"Space"],
            [qsTr("Seek 10 seconds"),"← / →"],
            [qsTr("Previous or next"),"Ctrl+← / Ctrl+→"],
            [qsTr("Adjust volume"),"↑ / ↓"],
            [qsTr("Equalizer"),"Ctrl+Alt+E"],
            [qsTr("Party mode"),"F10"],
            [qsTr("Return to Studio"),"Ctrl+Enter"],
            [qsTr("Back to player or hide window"),"Esc"],
            [qsTr("Hide mini player"),"Ctrl+W / Ctrl+Shift+Space"]
        ]],
        [qsTr("Party mode"),[
            [qsTr("Open gallery or choose a visual"),"G / 1–8"],
            [qsTr("Move in the gallery"),"← / → / ↑ / ↓"],
            [qsTr("Choose the highlighted visual"),"Enter"],
            [qsTr("Next visual effect"),"V"],
            [qsTr("Change visual effect every 30 seconds"),"A"],
            [qsTr("Show or hide controls"),"H"],
            [qsTr("Play or pause"),"Space"],
            [qsTr("Seek 10 seconds"),"← / →"],
            [qsTr("Previous or next"),"Ctrl+← / Ctrl+→"],
            [qsTr("Adjust volume"),"↑ / ↓"],
            [qsTr("Equalizer"),"Ctrl+Alt+E"],
            [qsTr("Close gallery or exit Party mode"),"Esc / F10"]
        ]],
        [qsTr("Settings and help"),[
            [qsTr("Settings"),"Ctrl+,"],
            [qsTr("Appearance"),"Ctrl+."],
            [qsTr("Local models"),"Ctrl+Alt+M"],
            [qsTr("Cloud API keys"),"Ctrl+Alt+K"],
            [qsTr("API usage"),"Ctrl+Alt+U"],
            [qsTr("Setup and tour"),"Ctrl+Shift+F1"],
            [qsTr("Move between tour steps"),"← / →"],
            [qsTr("Help"),"F1"],
            [qsTr("Keyboard shortcuts"),"? / Ctrl+?"],
            [qsTr("Move focus"),"Tab / Shift+Tab"],
            [qsTr("Move through a menu or search results"),"↑ / ↓"],
            [qsTr("Open or leave a submenu"),"← / →"],
            [qsTr("Choose a menu item"),"Enter / Space"],
            [qsTr("Adjust a number field"),"↑ / ↓"],
            [qsTr("Dismiss dialog or clear search"),"Esc"],
            [qsTr("Quit"),"Ctrl+Q / Ctrl+W"]
        ]]
    ]
}
