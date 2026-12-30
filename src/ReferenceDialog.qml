pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"referenceDialog"
    heading:qsTr("Reference audio")
    targetWidth:ui.px(554)
    property var selectedTrack:null
    property int offset:0
    property bool excerpt:false
    property string modelId:"turbo"
    property bool analyzing:false
    property string pendingPath:""
    property bool restoring:false
    property bool returnToPrompt:false
    readonly property var compatible:win.referenceModels.concat(win.cloudModels.filter(m=>m.reference))
    onCompatibleChanged:if(visible&&!compatible.some(m=>m.id===modelId))modelId=win.referenceModels[0]?.id||""
    readonly property var choices:win.activeTracks.filter(t=>!find.text||[t.meta.title,t.meta.genre,t.meta.artist].join(" ").toLowerCase().includes(find.text.toLowerCase()))
    readonly property real length:selectedTrack?selectedTrack.duration:0
    readonly property var sound:preview.item
    function show(t, replacing=false){
        selectedTrack=t
        find.text=""
        modelId=compatible.some(m=>m.id===compose.modelId)?compose.modelId:compatible.length?compatible[0].id:""
        offset=0
        excerpt=false
        analyzing=false
        pendingPath=""
        restoring=false
        if(!t && !replacing && compose.reference) {
            selectedTrack=win.activeTracks.find(item=>item.path===compose.reference.path)||null
            if(!selectedTrack) {
                restoring=true
                analyzing=true
                backend.request({op:"analyze",path:compose.reference.path})
            }
            offset=compose.reference.offset||0
            excerpt=compose.reference.offset!==null
        }
        open()
    }
    function loaded(t,path){
        if (!visible || !analyzing || path!==pendingPath) return
        if (sound) sound.stop()
        selectedTrack=t
        if (!restoring || t.duration<=30) {
            offset=0
            excerpt=false
        } else offset=Math.min(offset,Math.floor(t.duration-30))
        restoring=false
        analyzing=false
    }
    function dropFile(url) {
        show(null, true)
        backend.referenceUrl(url)
    }
    function previewAt(fraction) {
        win.stopMonitor()
        if(player.playing)player.sound.pause()
        preview.active=true
        if(sound)sound.begin(selectedTrack,fraction)
    }
    onClosed:{
        if(sound)sound.stop()
        preview.active=false
        if(returnToPrompt){returnToPrompt=false;win.createTrack()}
    }
    confirmText:qsTr("Use reference")
    canAccept:!!selectedTrack&&!!modelId&&!analyzing&&(modelId!=="lyria-4"||length>=3)
    extraText:compose.reference?qsTr("Remove"):""
    onExtra:{compose.reference=null;close()}
    onAccepted:{
        if(!canAccept)return
        compose.reference={path:selectedTrack.path,title:selectedTrack.meta.title,offset:excerpt?offset:null}
        compose.selectModel(modelId)
        returnToPrompt=true
        close()
    }
    Loader {id:preview;active:false;source:"AudioEngine.qml";visible:false}
    Binding {target:dialog.sound;property:"level";value:player.volume;when:!!dialog.sound}
    Connections {
        target:dialog.sound;ignoreUnknownSignals:true
        function onErrorMessage(message){win.error(message)}
        function onPositionChanged(){
            if (dialog.excerpt && dialog.sound.playing && dialog.sound.position>=dialog.offset+30)
                dialog.sound.pause()
        }
    }
    Connections {
        target:backend
        function onSent(action){
            if(action.op==="analyze"){
                dialog.pendingPath=action.path
                dialog.analyzing=true
            }
        }
        function onFailed(message){dialog.analyzing=false;dialog.restoring=false}
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.soft
        text:qsTr("Use the texture, instrumentation and mix of a recording to guide a new track. Describe what you want in your prompt.")
    }
    RowLayout {
        Layout.fillWidth:true
        Txt {Layout.fillWidth:true;text:qsTr("Reference model");font.weight:Font.DemiBold}
        Pick {
            value:dialog.modelId
            items:dialog.compatible.map(m=>({key:m.id,label:m.name,icon:ui.modelIcon(m.id),color:ui.modelColor(m.id)}))
            placeholder:qsTr("No compatible models")
            enabled:!!dialog.compatible.length
            onSelected:k=>dialog.modelId=k
        }
    }
    RowLayout {
        visible:!win.referenceModels.length
        Layout.fillWidth:true
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.soft
            text:qsTr("Enable an ACE-Step model to use reference audio locally.")
        }
        Btn {
            objectName:"referenceModels";symbol:"layers";text:qsTr("Local models")
            onClicked:settingsDialog.showAce()
        }
    }
    Txt {
        visible:!!dialog.modelId&&(!ui.supportsReference(compose.modelInfo)||dialog.modelId==="lyria-4"||compose.cloud)
        Layout.fillWidth:true;color:ui.orange;wrapMode:Text.Wrap;font.pixelSize:ui.sm
        text:dialog.modelId==="lyria-4"&&dialog.selectedTrack&&dialog.length<3?qsTr("Lyria 4 needs at least three seconds of instrumental audio."):
            dialog.modelId==="lyria-4"?qsTr("Choose instrumental audio only. Lyria 4 uses up to 30 seconds from the selected start. You will confirm before uploading."):
            qsTr("Applying this reference switches to the selected local ACE-Step model.")
    }
    Rectangle {
        Layout.fillWidth:true
        implicitHeight:ui.px(64)
        color:target.containsDrag?ui.selected:ui.input
        border.color:target.containsDrag?ui.active:ui.border
        radius:ui.radius
        RowLayout {
            anchors.fill:parent;anchors.margins:10;spacing:10
            Btn {objectName:"pickReference";enabled:!dialog.analyzing;text:qsTr("Choose audio");symbol:"folder-open";kind:"outline";onClicked:backend.pickReference()}
            Txt {Layout.fillWidth:true;font.pixelSize:ui.sm;text:dialog.analyzing?qsTr("Reading audio…"):qsTr("or drop a file here");color:ui.muted}
        }
        DropArea {id:target;anchors.fill:parent;enabled:!dialog.analyzing;onDropped:e=>{if(e.hasUrls){backend.referenceUrl(e.urls[0]);e.acceptProposedAction()}}}
    }
    ColumnLayout {
        Layout.fillWidth:true;visible:!!dialog.selectedTrack;spacing:12
        RowLayout {
            Layout.fillWidth:true
            Btn {
                objectName:"previewReference"
                kind:"primary";symbol:dialog.sound&&dialog.sound.playing?"pause":"play";solid:true
                corners:width/2;hint:qsTr("Preview")
                onClicked:{
                    if(dialog.sound&&dialog.sound.playing)dialog.sound.pause()
                    else dialog.previewAt(dialog.excerpt?dialog.offset/dialog.length:0)
                }
            }
            Txt {Layout.fillWidth:true; text:dialog.selectedTrack?dialog.selectedTrack.meta.title:"";font.weight:Font.DemiBold}
            Txt {text:ui.time(Math.round(dialog.length));color:ui.muted}
            Btn {symbol:"x";hint:qsTr("Choose another track");onClicked:{if(dialog.sound)dialog.sound.stop();dialog.selectedTrack=null;dialog.excerpt=false;dialog.offset=0}}
        }
        Wave {
            id:refWave;objectName:"refWave"
            Layout.fillWidth:true;implicitHeight:46
            samples:dialog.selectedTrack?dialog.selectedTrack.wave:""
            progress:dialog.sound&&dialog.length?dialog.sound.position/dialog.length:0
            onSeek:at=>{
                if(dialog.excerpt)dialog.offset=Math.min(Math.round(at*dialog.length),Math.floor(dialog.length-30))
                dialog.previewAt(dialog.excerpt?dialog.offset/dialog.length:at)
            }
            Rectangle {
                visible:dialog.excerpt && dialog.length>30
                height:parent.height
                width:parent.width*30/Math.max(30,dialog.length)
                x:parent.width*dialog.offset/Math.max(1,dialog.length)
                color:ui.selected;border.color:ui.active;radius:5
            }
        }
        Flip {
            Layout.fillWidth:true
            visible:dialog.length>30
            objectName:"excerpt"
            text:qsTr("Use a specific 30-second excerpt")
            on:dialog.excerpt
            onToggledTo:b=>{if(dialog.sound)dialog.sound.stop();dialog.excerpt=b}
        }
        RowLayout {
            visible:dialog.excerpt&&dialog.length>30
            Layout.fillWidth:true
            Txt { Layout.fillWidth:true;text:qsTr("Start at %1").arg(ui.time(dialog.offset)) }
            StepBox {objectName:"referenceStart";label:qsTr("Start time");low:0;high:Math.floor(dialog.length-30);value:dialog.offset;onEdited:n=>{if(dialog.sound)dialog.sound.stop();dialog.offset=n}}
            Txt {text:qsTr("sec");color:ui.muted}
        }
        Txt {
            visible:dialog.excerpt||win.referenceModels.some(m=>m.id===dialog.modelId)
            Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.muted
            text:dialog.excerpt?qsTr("Click the waveform to choose the start of your excerpt."):qsTr("ACE-Step samples three parts of the track to guide its sound.")
        }
    }
    ColumnLayout{
        visible:!dialog.selectedTrack && win.activeTracks.length>0
        enabled:!dialog.analyzing
        Layout.fillWidth:true;spacing:8
        Field{id:find;placeholderText:qsTr("Search your library");symbol:"search";Layout.fillWidth:true}
        ListView{
            id:refList
            Layout.fillWidth:true
            Layout.preferredHeight:Math.min(232,ui.px(46)*Math.max(1,dialog.choices.length))
            model:dialog.choices
            clip:true
            ScrollBar.vertical: ScrollBar{}
            delegate:NavRow{
                required property var modelData
                required property int index
                objectName:"refTrack"+index
                width:refList.width
                compact:false
                symbol:"music-2";text:modelData.meta.title;badge:ui.time(Math.round(modelData.duration))
                onClicked:{dialog.selectedTrack=modelData;dialog.offset=0;dialog.excerpt=false}
            }
            Txt {visible:!dialog.choices.length;anchors.centerIn:parent;text:qsTr("No matches");color:ui.muted}
        }
    }
}
