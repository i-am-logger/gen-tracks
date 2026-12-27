pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"error"
    targetWidth:ui.px(578)
    property string message:""
    property string modelId:""
    property int jobId:0
    property bool expanded:false
    readonly property var problem:ui.failure(message,modelId)
    readonly property var job:win.jobs.find(j=>j.id===jobId)
    readonly property bool local:win.localCatalog.some(m=>m.id===modelId)
    readonly property bool retry:local&&job?.state==="failed"&&!job.extra&&job.stage!=="needsTracks"
    property var gpu:null
    function show(text,model="",id=0){
        message=text||""
        modelId=model
        jobId=id
        expanded=false
        gpu=null
        open()
        if(problem.code==="GPU_MEMORY")backend.request({op:"resources"})
    }
    heading:problem.heading
    confirmText:retry?qsTr("Retry track"):qsTr("Close")
    cancelText:retry?qsTr("Close"):""
    extraText:local||problem.code==="GPU_MEMORY"?qsTr("Model controls"):""
    extraIcon:"activity"
    onExtra:modelControls.show(modelId)
    onAccepted:{
        if(retry)backend.request({op:"retry",id:jobId})
        close()
    }
    Connections {
        target:backend
        function onEventReceived(e){if(dialog.opened&&e.event==="resources")dialog.gpu=e.value?.gpu||null}
    }
    Timer {
        running:dialog.opened&&win.active&&dialog.problem.code==="GPU_MEMORY"&&win.page!=="queue"&&!modelControls.opened
        interval:2000;repeat:true;onTriggered:backend.request({op:"resources"})
    }
    Txt {
        objectName:"failureAdvice"
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
        text:dialog.problem.help;color:ui.soft;lineHeight:1.18
    }
    Rectangle {
        visible:dialog.problem.code==="GPU_MEMORY"&&!!dialog.gpu
        Layout.fillWidth:true;implicitHeight:ui.px(76)
        color:ui.input;radius:ui.radius;border.color:ui.line
        ColumnLayout{
            anchors.fill:parent;anchors.margins:ui.px(14);spacing:ui.px(9)
            RowLayout{
                Layout.fillWidth:true
                Txt{Layout.fillWidth:true;text:dialog.gpu?.name||qsTr("GPU memory");font.pixelSize:ui.sm}
                Txt{text:qsTr("%1 GiB free now").arg((Math.max(0,(dialog.gpu?.total||0)-(dialog.gpu?.used||0))/1024).toFixed(2));color:ui.active;font.weight:Font.DemiBold}
            }
            Rectangle {
                Layout.fillWidth:true;implicitHeight:ui.px(6);radius:3;color:ui.border
                Rectangle{height:parent.height;width:parent.width*Math.min(1,(dialog.gpu?.used||0)/Math.max(1,dialog.gpu?.total||1));color:ui.orange;radius:3}
            }
        }
    }
    Txt {
        visible:dialog.retry&&win.paused
        Layout.fillWidth:true;color:ui.orange;wrapMode:Text.Wrap
        text:qsTr("The queue is paused. After retrying, choose Resume queue when you are ready.")
    }
    Divider{Layout.fillWidth:true}
    RowLayout{
        Layout.fillWidth:true
        Btn {
            objectName:"failureDetails"
            text:qsTr("Technical details")
            symbol:dialog.expanded?"chevron-down":"chevron-right"
            active:dialog.expanded;textSize:ui.sm;pad:6
            onClicked:dialog.expanded=!dialog.expanded
        }
        Item{Layout.fillWidth:true}
        Txt {text:dialog.problem.code;font.family:"monospace";font.pixelSize:ui.sm;color:ui.faint}
        Btn {symbol:"copy";hint:qsTr("Copy details");onClicked:{backend.copy(dialog.message);win.notice(qsTr("Details copied"))}}
    }
    Txt {
        objectName:"failureRaw"
        visible:dialog.expanded
        Layout.fillWidth:true
        wrapMode:Text.WrapAnywhere;elide:Text.ElideNone;color:ui.soft
        font.family:"monospace";font.pixelSize:ui.sm;text:dialog.expanded?dialog.message:""
    }
}
