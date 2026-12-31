pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"playlistVoices"
    property int listId:0
    property int editing:0
    property int voiceId:0
    property int anchorId:0
    property string placement:"after"
    property real voiceLevel:0
    property real depth:12
    property bool saving:false
    property bool listening:false
    readonly property var list:win.manualPlaylists.find(p=>p.id===listId)
    readonly property var songs:(list?.members||[]).map(id=>win.findTrack(id)).filter(autoDj.song)
    readonly property var cues:list?.cues||[]
    readonly property var recording:voiceBoard.recording(voiceId)
    readonly property var song:songs.find(t=>t.id===anchorId)
    readonly property bool onTop:placement==="intro"||placement==="outro"
    readonly property bool previewing:listening&&backend.broadcast.privateVoice&&backend.broadcast.voiceId===voiceId
    readonly property var choices:[
        {key:"before",label:qsTr("Before track"),icon:"arrow-up-to-line"},
        {key:"intro",label:qsTr("Over intro"),icon:"audio-lines"},
        {key:"outro",label:qsTr("Over outro"),icon:"audio-waveform"},
        {key:"after",label:qsTr("After track"),icon:"list-end"}]
    heading:qsTr("Voice-overs")+"  ·  "+(list?.name||"")
    targetWidth:ui.px(648)
    gap:ui.px(11)
    confirmText:editing?qsTr("Save changes"):qsTr("Add placement")
    confirmIcon:editing?"check":"plus"
    cancelText:qsTr("Done")
    canAccept:!saving&&recording?.meta.kind==="speech"&&!!song
    protect:saving
    function show(playlist,track){
        if(!playlist||playlist.rule)return
        listId=playlist.id
        editing=0;saving=false
        voiceId=track?.meta.kind==="speech"?track.id:
            (list.members.find(id=>voiceBoard.recording(id)?.meta.kind==="speech")||voiceBoard.speech[0]?.id||0)
        anchorId=autoDj.song(track)?track.id:songs[0]?.id||0
        voiceLevel=0;depth=Math.min(30,backend.broadcast.duckAmount);placement="after"
        open()
    }
    function stopPreview(){
        if(previewing)backend.broadcast.stopVoice()
        listening=false
    }
    function choose(id){
        stopPreview()
        voiceId=id
    }
    function edit(cue){
        choose(cue.voice)
        anchorId=cue.anchor;placement=cue.placement;voiceLevel=cue.gain;depth=cue.duck
        editing=cue.id
    }
    function describe(cue){
        return choices.find(c=>c.key===cue.placement).label+"  ·  "+(win.findTrack(cue.anchor)?.meta.title||"")
    }
    function remove(cue){
        if(editing===cue.id)editing=0
        backend.request({op:"removeVoiceCue",id:cue.id,list:listId})
    }
    onAccepted:{
        if(!canAccept)return
        saving=true
        stopPreview()
        backend.request({op:"voiceCue",list:listId,cue:{id:editing,voice:voiceId,anchor:anchorId,
            placement:placement,gain:voiceLevel,duck:depth}})
    }
    onAboutToHide:stopPreview()
    Connections {
        target:backend
        function onFailed(message){dialog.saving=false}
        function onEventReceived(e){
            if(!dialog.visible||!dialog.saving||e.event!=="voiceCueSaved"||e.list!==dialog.listId)return
            dialog.saving=false
            dialog.editing=0
            Qt.callLater(()=>placements.positionViewAtEnd())
        }
    }
    Connections {
        target:voiceStudio
        function onSavedRecording(id){if(dialog.visible)dialog.choose(id)}
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.soft
        text:dialog.songs.length?
            qsTr("Speech normally plays once in playlist order. Add placements to play a recording only where you choose, as often as you like."):
            qsTr("Add a song to place a voice-over. A speech-only playlist plays each recording in order.")
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(9)
        Btn {
            objectName:"choosePlaylistVoice";symbol:"mic"
            text:dialog.recording?dialog.recording.meta.title+"  ·  "+ui.time(dialog.recording.duration):qsTr("Choose a voice recording")
            hint:text;arrow:true;kind:"outline"
            Layout.fillWidth:true;Layout.preferredWidth:1
            onClicked:voicePicker.choose(-1,id=>dialog.choose(id))
        }
        Btn {
            objectName:"previewPlaylistVoice"
            enabled:!!dialog.recording;active:dialog.previewing
            symbol:active?"square":"headphones"
            hint:active?qsTr("Stop"):qsTr("Preview in headphones")
            onClicked:{dialog.listening=true;voiceBoard.play(dialog.recording,true)}
        }
        Btn {
            objectName:"newPlaylistVoice";symbol:"plus";text:qsTr("New voice")
            ink:ui.active;fill:ui.alpha(ink,.1)
            onClicked:{dialog.stopPreview();voiceStudio.show(dialog.listId)}
        }
    }
    RowLayout {
        Layout.fillWidth:true
        visible:!!dialog.recording&&!dialog.list?.members.includes(dialog.voiceId)
        Txt {
            text:qsTr("Adding a placement also adds this recording to the playlist.")
            Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.muted
        }
        Btn {
            objectName:"speechToPlaylist";symbol:"list-plus";text:qsTr("Add to playlist")
            textSize:ui.sm;ink:ui.active;implicitHeight:ui.px(29)
            onClicked:backend.request({op:"membership",id:dialog.voiceId,list:dialog.listId,present:true})
        }
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(9)
        visible:dialog.songs.length>0
        Pick {
            objectName:"voicePlacement"
            items:dialog.choices;value:dialog.placement;menuWidth:ui.px(216)
            onSelected:key=>dialog.placement=key
        }
        Pick {
            objectName:"voiceSong"
            Layout.fillWidth:true;Layout.preferredWidth:1
            items:dialog.songs.map(t=>({key:t.id,label:t.meta.title,sub:[t.meta.artist,ui.time(t.duration)].filter(Boolean).join("  ·  ")}))
            value:dialog.anchorId;menuWidth:width
            placeholder:qsTr("Choose a track")
            onSelected:key=>dialog.anchorId=key
        }
    }
    GridLayout {
        visible:dialog.songs.length>0
        Layout.fillWidth:true;columns:2
        rowSpacing:ui.px(5);columnSpacing:ui.px(14)
        Txt {text:qsTr("Voice level");font.pixelSize:ui.sm;color:ui.soft}
        RowLayout {
            Layout.fillWidth:true;spacing:ui.px(8)
            BroadcastFader {
                objectName:"cueGain";value:dialog.voiceLevel;tone:ui.pink
                Accessible.name:qsTr("Voice level")
                onMoved:dialog.voiceLevel=value
            }
            Btn {
                text:station.db(dialog.voiceLevel);hint:qsTr("Reset to 0 dB");textSize:ui.sm
                ink:ui.pink;pad:0;Layout.preferredWidth:ui.px(80);implicitHeight:ui.px(28)
                onClicked:dialog.voiceLevel=0
            }
        }
        Txt {visible:dialog.onTop;text:qsTr("Music level");color:ui.soft;font.pixelSize:ui.sm}
        DuckFader {
            objectName:"cueCut";visible:dialog.onTop;depth:dialog.depth;percentage:false
            onEdited:amount=>dialog.depth=amount
        }
    }
    Divider {Layout.fillWidth:true}
    RowLayout {
        Layout.fillWidth:true
        Txt {
            Layout.fillWidth:true;text:qsTr("Placements")+"  ·  "+dialog.cues.length
            font.weight:Font.DemiBold
        }
        Btn {
            objectName:"newPlacement";visible:!!dialog.editing
            symbol:"plus";text:qsTr("Add another");textSize:ui.sm
            implicitHeight:ui.px(28);ink:ui.active
            onClicked:dialog.editing=0
        }
    }
    ListView {
        id:placements
        Layout.fillWidth:true
        visible:count>0;clip:true;spacing:ui.px(4)
        implicitHeight:ui.px(Math.min(3,count)*59)
        boundsBehavior:Flickable.StopAtBounds
        model:dialog.cues
        ScrollBar.vertical:ScrollBar {}
        delegate:Rectangle {
            id:row
            required property int index
            required property var modelData
            readonly property var track:voiceBoard.recording(modelData.voice)
            width:placements.width-ui.px(8);height:ui.px(55)
            color:dialog.editing===modelData.id?ui.selected:ui.raised
            radius:ui.radius
            RowLayout {
                anchors.fill:parent;anchors.leftMargin:ui.px(12);anchors.rightMargin:ui.px(6)
                spacing:ui.px(8)
                Glyph {name:"mic";tint:ui.active;edge:ui.px(16)}
                ColumnLayout {
                    Layout.fillWidth:true;spacing:ui.px(2)
                    Txt {Layout.fillWidth:true;text:row.track?.meta.title||qsTr("Recording unavailable");font.weight:Font.DemiBold}
                    Txt {Layout.fillWidth:true;text:dialog.describe(row.modelData);font.pixelSize:ui.sm;color:ui.muted}
                }
                Btn {
                    objectName:"editPlacement"+row.index;symbol:"pencil";hint:qsTr("Edit placement")
                    onClicked:dialog.edit(row.modelData)
                }
                Btn {
                    objectName:"removePlacement"+row.index;symbol:"x";hint:qsTr("Remove placement")
                    onClicked:dialog.remove(row.modelData)
                }
            }
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
        text:qsTr("Press Play all to hear your changes. Removing the last placement puts the recording back in playlist order.")
    }
}
