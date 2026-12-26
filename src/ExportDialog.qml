pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"exportDialog"
    heading:qsTr("Export a copy")
    property var track:null
    property string format:"flac"
    function show(t){track=t;format="flac";open()}
    confirmIcon:"download";confirmText:qsTr("Choose location")
    onAccepted:{close();backend.exportFile(track.id,track.meta.title,format)}
    Txt {Layout.fillWidth:true; text:dialog.track?dialog.track.meta.title:"";color:ui.muted}
    Repeater {
        model:[{id:"flac",label:qsTr("FLAC · Lossless")},{id:"wav",label:qsTr("WAV · 24-bit PCM")},
            {id:"mp3",label:qsTr("MP3 · 320 kbps")},{id:"json",label:qsTr("JSON · Metadata and recipe")}].concat(dialog.track?.meta?.cues?.length?[{id:"lrc",label:qsTr("LRC · Timed lyrics")}]:[])
        delegate: NavRow {
            required property var modelData
            objectName:"format"+modelData.id
            Layout.fillWidth:true
            text:modelData.label
            current:dialog.format===modelData.id
            symbol:current?"circle-check":"disc-3";compact:false
            onClicked:dialog.format=modelData.id
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.muted
        text:dialog.format==="lrc"?qsTr("Save a timed lyric file alongside your recording."):dialog.format==="json"?qsTr("Includes the prompt, lyrics, model settings and reference path, if used."):qsTr("Writes a new file with the library tags supported by this format.")
    }
}
