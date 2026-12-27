pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: keys
    objectName:"help"
    heading:qsTr("Keyboard shortcuts")
    gap:9
    targetWidth:ui.px(530)
    Repeater {
        model:[
            [qsTr("Studio, tracks, queue, favorites, prompts"),"Ctrl  1–5"],
            [qsTr("Compare takes"),"Ctrl  B"],[qsTr("Versions"),"Ctrl  H"],
            [qsTr("Create variation"),"V"],[qsTr("Compare models"),"Ctrl Shift G"],
            [qsTr("Albums"),"Ctrl  7"],[qsTr("Create album"),"Ctrl  Shift  A"],
            [qsTr("Media manager"),"Ctrl  8"],
            [qsTr("Broadcast"),"Ctrl  9"],
            [qsTr("New smart playlist"),"Ctrl  Shift  M"],
            [qsTr("Create DJ set"),"Ctrl  Alt  D"],
            [qsTr("Auto DJ"),"Ctrl  Shift  D"],
            [qsTr("Review"),"Ctrl  6"],[qsTr("Rate & review"),"R"],
            [qsTr("Rate or clear"),"1–5 / 0"],[qsTr("Shortlist, winner, archive, unreviewed"),"S / W / A / U"],
            [qsTr("Focus music prompt"),"Ctrl  N"],[qsTr("Generate"),"Ctrl  Enter"],
            [qsTr("Reference audio"),"Ctrl  R"],[qsTr("Model settings"),"Ctrl  M"],
            [qsTr("Track details"),"Ctrl  D"],[qsTr("Vocals & lyrics"),"Ctrl  L"],
            [qsTr("Time lyrics"),"Ctrl  Shift  L"],
            [qsTr("Full-screen player"),"F11"],
            [qsTr("Mini player"),"Ctrl  Shift  Space"],
            [qsTr("Mini player themes"),"T  /  1–6"],
            [qsTr("Equalizer"),"Ctrl  Alt  E"],
            [qsTr("Party mode"),"F10"],
            [qsTr("Visual effects"),"G  /  1–8"],
            [qsTr("Next visual effect"),"V"],
            [qsTr("Change visual effect every 30 seconds"),"A"],
            [qsTr("Hide controls"),"H"],
            [qsTr("Enhance prompt"),"Ctrl  J"],[qsTr("Suggest tags"),"Ctrl  Shift  J"],
            [qsTr("Separate stems"),"Ctrl  Shift  S"],
            [qsTr("Extend or replace"),"Ctrl  Shift  T"],
            [qsTr("Edit audio"),"Ctrl  T"],[qsTr("Audio analysis"),"Ctrl  Shift  I"],
            [qsTr("Export tracks"),"Ctrl  Shift  E"],
            [qsTr("Quick actions"),"Ctrl  Shift  P"],[qsTr("Search tracks"),"Ctrl  K / F"],
            [qsTr("Import audio files"),"Ctrl  O"],[qsTr("Import folder"),"Ctrl  Shift  O"],
            [qsTr("List or grid view"),"Ctrl  G"],[qsTr("New playlist"),"Ctrl  Shift  N"],
            [qsTr("Select all tracks"),"Ctrl  A"],[qsTr("Exit selection"),"Esc"],
            [qsTr("Add to playlist"),"Ctrl  P"],[qsTr("Track info"),"Ctrl  I"],
            [qsTr("Edit track"),"F2"],[qsTr("Export"),"Ctrl  E"],
            [qsTr("Generate cover"),"Ctrl  Alt  G"],
            [qsTr("Play or pause"),"Space"],[qsTr("Seek 10 seconds"),"←   →"],
            [qsTr("Previous or next"),"Ctrl  ←   →"],[qsTr("Undo or redo"),"Ctrl  Z / Shift  Z"],
            [qsTr("Appearance"),"Ctrl  ."],
            [qsTr("Local models"),"Ctrl  Alt  M"],
            [qsTr("Cloud API keys"),"Ctrl  Alt  K"],[qsTr("API usage"),"Ctrl  Alt  U"],
            [qsTr("Reload library"),"F5"],[qsTr("Settings"),"Ctrl  ,"],
            [qsTr("Keyboard shortcuts"),"F1 / Ctrl  ?"],[qsTr("Quit"),"Ctrl  Q / W"]
        ]
        delegate:RowLayout {
            required property var modelData
            Layout.fillWidth:true
            Txt{Layout.fillWidth:true;text:modelData[0];color:ui.soft;wrapMode:Text.Wrap}
            Txt{text:modelData[1];color:ui.active;font.pixelSize:ui.px(13);font.weight:Font.DemiBold}
        }
    }
}
