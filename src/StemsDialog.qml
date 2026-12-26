pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"stemsDialog"
    heading:qsTr("Separate stems")
    targetWidth:ui.px(596)
    property int token:0
    property int trackId:0
    property int count:4
    property bool busy:false
    property bool saving:false
    property var parts:[]
    property int selected:0
    property string stage:""
    property real progress:0
    property string issue:""
    readonly property var source:win.findTrack(trackId)
    readonly property var tracks:source?[source].concat(parts):[]
    readonly property var sound:engine.item
    readonly property bool playing:!!sound&&sound.playing
    readonly property real position:sound&&source?sound.position/source.duration:0
    readonly property bool ready:!!backend.status.stems?.ready
    readonly property bool processed:parts.length>0
    function show(track){
        win.stopMonitor()
        if(player.playing)player.sound.pause()
        trackId=track.id
        token=0;count=4;selected=0;parts=[];busy=false;saving=false
        issue="";progress=0;stage=""
        open()
    }
    function listen(i,at=-1) {
        if(!sound||!tracks[i])return
        if(i===selected&&at<0&&playing){sound.pause();return}
        const time=at>=0?at:(position>.995?0:position)
        selected=i
        sound.begin(tracks[i],time)
    }
    function reset(){
        if(sound)sound.stop()
        if(busy)backend.request({op:"stopLocal",token:token})
        if(busy||processed)backend.request({op:"closeEdit",token:token})
        parts=[];selected=0;busy=false
    }
    protect:saving
    canAccept:ready&&!!source&&!saving&&!busy
    confirmText:saving?qsTr("Saving"):processed?qsTr("Save stems"):busy?qsTr("Separating…"):qsTr("Separate")
    confirmIcon:processed?"file-plus-2":"blend"
    cancelText:busy?qsTr("Stop"):qsTr("Cancel")
    onAccepted:{
        if(sound)sound.stop()
        selected=0
        if(processed){
            saving=true
            backend.request({op:"saveEdit",token:token})
        }else{
            busy=true;progress=0;issue="";stage="loading"
            token=++win.operation
            backend.request({op:"local",token:token,task:{kind:"stems",id:trackId,count:count}})
        }
    }
    onAboutToHide:reset()
    onClosed:trackId=0
    Loader{id:engine;visible:false;active:dialog.visible;source:"AudioEngine.qml"}
    Binding{target:dialog.sound;property:"level";when:!!dialog.sound;value:player.volume}
    Connections{
        target:dialog.sound;ignoreUnknownSignals:true
        function onErrorMessage(message){win.error(message)}
        function onFinished(){dialog.sound.stop()}
    }
    Connections{
        target:backend
        function onFailed(message){dialog.saving=false}
        function onEventReceived(e){
            if(!dialog.visible||e.token!==dialog.token)return
            if(e.event==="localProgress"){
                dialog.progress=e.progress
                dialog.stage=e.stage
            }else if(e.event==="localResult"){
                dialog.busy=false
                if(e.error)dialog.issue=e.error
                else dialog.parts=e.value.tracks
            }else if(e.event==="audioSaved"&&dialog.saving){
                dialog.parts=[]
                dialog.saving=false
                dialog.close()
            }
        }
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(12)
        Cover{edge:ui.px(56);meta:dialog.source?dialog.source.meta:null}
        ColumnLayout {
            Layout.fillWidth:true
            Txt{Layout.fillWidth:true;text:dialog.source?dialog.source.meta.title:"";font.pixelSize:ui.px(17);font.weight:Font.DemiBold}
            Txt{Layout.fillWidth:true;color:ui.muted;text:dialog.source?ui.time(dialog.source.duration)+"   ·   Hybrid Demucs":""}
        }
        VolumeControl{implicitWidth:ui.px(94);value:player.volume;onMoved:player.volume=value}
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(8)
        enabled:!dialog.busy&&!dialog.saving
        Repeater{
            model:[[2,qsTr("Vocals + backing")],[4,qsTr("Four stems")]]
            delegate:Btn{
                required property var modelData
                Layout.fillWidth:true;Layout.preferredWidth:1
                objectName:"stemMode"+modelData[0]
                text:modelData[1]
                active:dialog.count===modelData[0];outlined:active
                onClicked:if(!active){dialog.reset();dialog.count=modelData[0]}
            }
        }
    }
    Repeater {
        model:dialog.tracks
        delegate:Rectangle {
            id:stem
            required property int index
            required property var modelData
            readonly property bool current:dialog.selected===index
            implicitHeight:ui.px(54)
            Layout.fillWidth:true;color:current?ui.selected:ui.input;radius:ui.radius
            border.color:current?ui.alpha(ui.active,0.4):ui.line
            RowLayout {
                anchors.fill:parent;anchors.margins:ui.px(7);spacing:ui.px(9)
                Btn{
                    objectName:"stemPlay"+stem.index;symbol:dialog.playing&&stem.current?"pause":"play"
                    solid:true;hint:dialog.playing&&stem.current?qsTr("Pause"):qsTr("Play")
                    onClicked:dialog.listen(stem.index)
                }
                Txt {
                    Layout.preferredWidth:ui.px(119)
                    text:stem.index===0?qsTr("Original"):ui.stem(stem.modelData.stem)
                    color:stem.current?ui.active:ui.soft;font.weight:Font.Medium
                }
                Wave{
                    Layout.fillWidth:true;samples:stem.modelData.wave;progress:dialog.position
                    played:stem.current?ui.active:ui.soft
                    onSeek:at=>dialog.listen(stem.index,at)
                }
            }
        }
    }
    ColumnLayout{
        visible:dialog.busy;Layout.fillWidth:true
        Rectangle {
            Layout.fillWidth:true;implicitHeight:ui.px(4);radius:2;color:ui.line
            Rectangle{height:parent.height;width:parent.width*dialog.progress;color:ui.active;radius:2}
        }
        Txt {
            Layout.fillWidth:true;color:ui.active
            text:(dialog.stage==="cpu"||dialog.stage==="cuda"?qsTr("Separating…")+"  "+dialog.stage.toUpperCase():ui.stage(dialog.stage))+"   "+Math.round(dialog.progress*100)+"%"
        }
    }
    Txt {
        Layout.fillWidth:true;font.pixelSize:ui.sm;wrapMode:Text.Wrap
        color:dialog.issue||!dialog.ready?ui.orange:ui.muted
        text:dialog.issue||(!dialog.ready?qsTr("Install the ACE-Step runtime and add the TorchAudio weights at %1.").arg(backend.status.stems?.path||""):
            dialog.processed?qsTr("Switch stems at the same position. Saving adds each part as a linked track."):
            dialog.count===4?qsTr("Separate vocals, drums, bass and other instruments. Preview each part before saving."):
            qsTr("Separate vocals from the accompaniment. Preview both parts before saving."))
    }
}
