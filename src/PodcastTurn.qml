pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal{
    id:turnBox
    objectName:"podcastTurn"
    required property var desk
    property int at:0
    property bool editing:false
    property string kind:"talk"
    property int host:1
    property string placement:"after"
    property int offset:0
    property var citations:[]
    readonly property bool recorded:kind==="recording"
    readonly property var song:desk.parts[at-1]?.kind==="music"?win.findTrack(desk.parts[at-1].track):null
    readonly property var track:recorded?win.findTrack(desk.parts[at]?.track):null
    function show(index,what,existing=false,words=""){
        at=index;kind=what;editing=existing
        const part=existing?desk.parts[at]:null
        line.text=part?.text||words
        host=part?.host||1
        placement=part?.placement||"after"
        offset=part?.offsetMs||0
        citations=(part?.citations||[]).slice()
        open()
        if(!recorded)line.editor.forceActiveFocus()
    }
    targetWidth:ui.px(586)
    heading:recorded?qsTr("Voice recording"):kind==="station"?qsTr("Station ID"):qsTr("Dialogue")
    confirmText:editing?qsTr("Save changes"):qsTr("Add to show")
    confirmIcon:editing?"check":"plus"
    canAccept:(recorded?!!track:!!line.text.trim()&&line.text.length<=3000)&&(!!song||placement==="after")
    extraText:!recorded&&desk.engine(desk.speakers[host-1]?.engine)?.ready&&!backend.broadcast.active&&!!line.text.trim()?
        (desk.previewing==="editor"?qsTr("Stop"):qsTr("Preview")):""
    extraIcon:desk.previewing==="editor"?"square":"play"
    onExtra:{
        if(desk.busy){desk.cancel();return}
        desk.sample(desk.speakers[host-1],line.text,"editor")
    }
    onAboutToHide:{
        if(desk.previewing==="editor"&&desk.action==="sample")desk.cancel()
        desk.stopSample()
    }
    onAccepted:{
        const part={kind:kind,placement:placement,offsetMs:placement==="after"?0:offset}
        if(recorded)part.track=track.id
        else Object.assign(part,{host:host,text:line.text.trim(),citations:citations})
        desk.insert(at,[part],editing)
        close()
    }
    RowLayout{
        Layout.fillWidth:true;visible:!turnBox.recorded
        Tagline{text:qsTr("Speaker")}
        Pick{
            objectName:"podcastSpeaker";items:turnBox.desk.hostChoices
            value:turnBox.host;Layout.fillWidth:true;onSelected:k=>turnBox.host=k
        }
        Pick{
            items:[{key:"talk",label:qsTr("Dialogue"),icon:"mic"},{key:"station",label:qsTr("Station ID"),icon:"radio"}]
            value:turnBox.kind;onSelected:k=>turnBox.kind=k
        }
    }
    Txt{
        visible:turnBox.recorded;Layout.fillWidth:true;color:ui.active
        text:(turnBox.track?.meta.title||qsTr("Recording unavailable"))+"  ·  "+ui.time(turnBox.track?.duration||0)
    }
    Memo{
        id:line;objectName:"turnWords";visible:!turnBox.recorded
        Layout.fillWidth:true;implicitHeight:ui.px(135)
        placeholder:turnBox.kind==="station"?qsTr("You’re tuned to Night Radio. Stay with us."):qsTr("Type the exact words to speak.")
    }
    Txt{
        Layout.fillWidth:true;visible:!turnBox.recorded&&line.text.length>3000
        text:qsTr("Split this line into shorter parts.");color:ui.orange
    }
    RowLayout{
        visible:!turnBox.recorded&&!!turnBox.desk.previewId&&!turnBox.desk.busy
        Layout.fillWidth:true
        Txt {
            Layout.fillWidth:true;color:ui.soft;font.pixelSize:ui.sm
            text:turnBox.desk.previewTrack?.meta.title||""
        }
        Btn {
            objectName:"saveTurnVoice";symbol:"bookmark";text:qsTr("Save voice-over")
            kind:"outline";ink:ui.active
            onClicked:voiceStudio.useTake()
        }
    }
    Tagline{visible:!!turnBox.song;Layout.fillWidth:true;text:qsTr("Placement on %1").arg(turnBox.song?.meta.title||"")}
    Pick{
        objectName:"turnPlacement";Layout.fillWidth:true;visible:!!turnBox.song||turnBox.placement!=="after"
        items:[{key:"after",label:qsTr("After track"),icon:"list-end"},
            {key:"intro",label:qsTr("Over intro"),icon:"audio-lines",disabled:!turnBox.song},
            {key:"outro",label:qsTr("Over outro"),icon:"audio-waveform",disabled:!turnBox.song}]
        value:turnBox.placement;onSelected:k=>turnBox.placement=k
    }
    RowLayout{
        Layout.fillWidth:true;visible:turnBox.placement!=="after"
        Txt {Layout.fillWidth:true;text:turnBox.placement==="intro"?qsTr("Start after"):qsTr("End before the song ends")}
        StepBox{
            objectName:"turnOffset"
            label:qsTr("Offset");low:0;high:36000;decimals:1;value:Math.round(turnBox.offset/100)
            onEdited:n=>turnBox.offset=n*100
        }
        Txt{text:qsTr("sec");color:ui.muted}
    }
    Txt{
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.muted;font.pixelSize:ui.sm
        text:!turnBox.song?qsTr("To speak over music, place this part directly after a song."):
            turnBox.placement==="after"?qsTr("Speech starts when the song ends."):
            qsTr("The song stays full length. Its volume drops by %1 dB under this voice.").arg(turnBox.desk.project.duckDb)
    }
    Tagline{visible:!!turnBox.desk.project.sources.length&&!turnBox.recorded;text:qsTr("Sources for this line")}
    Repeater{
        model:turnBox.recorded?[]:turnBox.desk.project.sources
        delegate:RowLayout {
            required property int index
            required property var modelData
            Layout.fillWidth:true
            Flip{
                on:turnBox.citations.includes(parent.index+1)
                onToggledTo:b=>{
                    const n=parent.index+1
                    turnBox.citations=b?turnBox.citations.concat(n):turnBox.citations.filter(i=>i!==n)
                }
                text:"["+(parent.index+1)+"]"
            }
            Txt{Layout.fillWidth:true;color:ui.soft;font.pixelSize:ui.sm;text:parent.modelData.title}
        }
    }
}
