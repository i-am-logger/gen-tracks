pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"analysisDialog"
    heading:qsTr("Audio analysis")
    targetWidth:ui.px(605)
    property int trackId:0
    property int token:0
    property bool busy:false
    property bool searched:false
    property bool replaceTags:false
    property string statusText:""
    property var metrics:null
    readonly property var track:win.findTrack(trackId)
    readonly property var found:metrics?metrics.matches.filter(m=>!!win.findTrack(m.id)):[]
    readonly property var fields:{
        let next={}
        if(metrics&&track){
            if(metrics.bpm&&metrics.bpm!==track.meta.bpm&&(replaceTags||!track.meta.bpm))next.bpm=metrics.bpm
            if(metrics.key&&metrics.key!==track.meta.key&&(replaceTags||!track.meta.key))next.key=metrics.key
        }
        return next
    }
    function show(t,similar=false) {
        trackId=t.id
        replaceTags=false
        metrics=null
        searched=false
        open()
        measure(similar)
    }
    function measure(similar) {
        busy=true
        searched=similar
        statusText=qsTr("Analyzing audio…")
        backend.request({op:"measure",id:trackId,similar:similar,token:++token})
    }
    function cancel(){
        if(!busy)return
        backend.request({op:"stopMeasurement",token:token})
        token++
        busy=false
        searched=false
        statusText=""
    }
    onAboutToHide:cancel()
    onClosed:{metrics=null;trackId=0}
    confirmText:replaceTags?qsTr("Apply estimates"):qsTr("Fill missing tags")
    canAccept:!busy&&Object.keys(fields).length>0
    cancelText:qsTr("Close")
    onAccepted:{
        if(!canAccept)return
        backend.request({op:"edit",id:trackId,fields:fields})
        close()
    }
    Connections {
        target:backend
        function onEventReceived(e){
            if(!dialog.visible||e.token!==dialog.token)return
            if(e.event==="scanProgress")dialog.statusText=qsTr("Scanning %1 of %2").arg(e.number).arg(e.total)
            if(e.event==="measurement"){
                dialog.busy=false
                dialog.statusText=e.error||""
                if(!e.error)dialog.metrics=e.value
            }
        }
    }
    RowLayout{
        Layout.fillWidth:true;spacing:ui.px(13)
        Cover{edge:ui.px(62);meta:dialog.track?dialog.track.meta:null}
        ColumnLayout{
            Layout.fillWidth:true
            Txt {Layout.fillWidth:true;text:dialog.track?dialog.track.meta.title:"";font.pixelSize:ui.px(17);font.weight:Font.DemiBold}
            Txt {
                Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm
                text:dialog.track?[dialog.track.meta.bpm?dialog.track.meta.bpm+" BPM":"",dialog.track.meta.key,
                    ui.time(dialog.track.duration),dialog.track.format].filter(Boolean).join("  ·  "):""
            }
        }
    }
    RowLayout{
        Layout.fillWidth:true;spacing:7
        Repeater{
            model:[
                [qsTr("Tempo"),dialog.metrics?.bpm?dialog.metrics.bpm+" BPM":"—"],
                [qsTr("Musical key"),dialog.metrics?.key||"—"],
                [qsTr("Loudness"),dialog.metrics?.lufs!=null?dialog.metrics.lufs.toFixed(1)+" LUFS":"—"]]
            delegate:Rectangle{
                id:metric
                required property var modelData
                Layout.fillWidth:true;Layout.preferredWidth:1
                implicitHeight:ui.px(72)
                color:ui.input;radius:ui.radius
                ColumnLayout{
                    anchors.fill:parent;anchors.margins:ui.px(12)
                    Tagline{Layout.fillWidth:true;text:metric.modelData[0]}
                    Txt{Layout.fillWidth:true;font.weight:Font.Bold;font.pixelSize:ui.px(18);text:metric.modelData[1];color:ui.active}
                }
            }
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
        text:qsTr("Tempo and key are estimates. Applying them edits library tags only.")
    }
    Flip{
        visible:!!dialog.track&&!!dialog.metrics&&!!((dialog.metrics.bpm&&dialog.track.meta.bpm&&dialog.metrics.bpm!==dialog.track.meta.bpm)||(dialog.metrics.key&&dialog.track.meta.key&&dialog.metrics.key!==dialog.track.meta.key))
        objectName:"replaceAnalysis"
        Layout.fillWidth:true;text:qsTr("Replace existing tempo and key")
        on:dialog.replaceTags;onToggledTo:b=>dialog.replaceTags=b
    }
    Divider{Layout.fillWidth:true}
    RowLayout{
        Layout.fillWidth:true
        Btn{
            objectName:"analyzeOthers";kind:"outline"
            enabled:!dialog.busy||dialog.searched
            symbol:dialog.busy&&dialog.searched?"square":"search-check"
            text:dialog.busy&&dialog.searched?qsTr("Stop scan"):qsTr("Find similar tracks")
            onClicked:if(dialog.busy)dialog.cancel();else dialog.measure(true)
        }
        Txt{
            Layout.fillWidth:true;wrapMode:Text.Wrap
            text:dialog.statusText||(!dialog.searched?qsTr("Scan your library for duplicates and similar sounds."):
                 dialog.metrics?.skipped?qsTr("Skipped %1 unavailable files").arg(dialog.metrics.skipped):!dialog.found.length?qsTr("No matches"):"")
            color:dialog.statusText&&!dialog.busy?ui.orange:ui.muted;font.pixelSize:ui.sm
        }
    }
    ListView{
        id:list
        Layout.fillWidth:true;Layout.preferredHeight:Math.min(ui.px(265),ui.px(61)*count)
        visible:count>0;clip:true
        model:dialog.found
        ScrollBar.vertical:ScrollBar{}
        delegate:RowLayout{
            id:match
            required property int index
            required property var modelData
            readonly property var t:win.findTrack(modelData.id)
            width:list.width-10;height:ui.px(61)
            spacing:ui.px(11)
            Cover{edge:ui.px(42);meta:match.t?match.t.meta:null}
            ColumnLayout{
                Layout.fillWidth:true;spacing:4
                Txt {Layout.fillWidth:true;font.weight:Font.DemiBold;text:match.t?match.t.meta.title:""}
                Txt {
                    Layout.fillWidth:true;color:match.modelData.kind==="similar"?ui.muted:ui.orange;font.pixelSize:ui.sm
                    text:(match.modelData.kind==="same"?qsTr("Matching audio"):match.modelData.kind==="near"?qsTr("Possible duplicate"):qsTr("Similar sound"))
                        +(match.t?"  ·  "+ui.time(match.t.duration):"")
                }
            }
            Btn{
                objectName:"checkMatch"+match.index
                text:qsTr("Compare");symbol:"columns-2"
                onClicked:{const pair=[dialog.trackId,match.t.id];dialog.close();compareDialog.show(pair)}
            }
        }
    }
}
