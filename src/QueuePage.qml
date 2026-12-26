pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: queueScreen
    spacing:win.shortWindow?9:14
    QueueStats {id:summary;Layout.fillWidth:true}
    RowLayout {
        Layout.fillWidth:true
        Txt {
            Layout.fillWidth:true;color:ui.muted
            text:!win.jobs.length&&!win.paused?"":win.paused?(win.running?qsTr("Pausing after this track"):qsTr("Queue paused")):
                win.pending.length?qsTr("%Ln tracks in queue","",win.pending.length):qsTr("No pending tracks")
        }
        Btn {
            objectName:"queueUsage"
            symbol:"chart-column";hint:qsTr("API usage")
            text:queueScreen.width>ui.px(645)?qsTr("API usage"):""
            onClicked:usageDialog.show()
        }
        Btn {
            objectName:"queuePause"
            text:!win.jobs.length&&!win.paused?"":win.paused?qsTr("Resume queue"):qsTr("Pause queue")
            symbol:win.paused?"play":"pause"
            visible:win.pending.length>0 || win.paused
            kind:win.paused?"primary":"outline"
            onClicked:backend.request({op:"pause",paused:!win.paused})
        }
        Btn {
            visible:win.jobs.length>0
            symbol:"ellipsis";hint:qsTr("Queue options")
            onClicked:options.show(this,[
                {key:"cancel",label:qsTr("Cancel waiting tracks"),icon:"x",disabled:!win.jobs.some(j=>j.state==="queued")},
                {key:"clear",label:qsTr("Clear history"),icon:"trash-2",disabled:win.jobs.length===win.pending.length}
            ],k=>{
                if(k==="clear")win.ask(qsTr("Clear queue history?"),qsTr("Completed, canceled and failed jobs will be removed. Saved tracks will stay in the library."),
                    qsTr("Clear history"),()=>backend.request({op:"clearHistory"}))
                if(k==="cancel")win.ask(qsTr("Cancel all waiting tracks?"),qsTr("The current render will keep running."),
                    qsTr("Cancel tracks"),()=>backend.request({op:"cancelWaiting"}))
            },ui.px(254),true)
        }
    }
    ListView {
        id: queueList
        objectName:"queueList"
        Layout.fillWidth:true;Layout.fillHeight:true
        spacing:3;clip:true
        boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ScrollBar{}
        model:queueScreen.visible?win.jobs:[]
        delegate:JobRow {
            required property var modelData
            required property int index
            objectName:"job"+index
            job:modelData
            clock:summary.clock
            width:queueList.width
        }
        Empty {
            anchors.fill:parent;visible:!win.jobs.length
            symbol:"layers";heading:qsTr("Your queue is empty")
            explanation:qsTr("Choose a track count in Studio. Each take renders in turn and appears in your library as soon as it finishes.")
            action:qsTr("Go to Studio")
            onClicked:win.go("studio")
        }
    }
}
