pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"cleanup"
    heading:qsTr("Clear queues and logs")
    confirmText:qsTr("Clear selected")
    confirmIcon:"trash-2"
    targetWidth:ui.px(576)
    danger:true
    gap:ui.px(9)
    property var chosen:[]
    readonly property var failures:visible?win.errors.concat(win.jobs.filter(j=>!!j.error).map(j=>({
        message:j.error,model:j.recipe.model,time:j.finished,id:j.id
    }))).sort((a,b)=>(b.time||0)-(a.time||0)):[]
    readonly property bool canTrim:player.order.length>1 && !autoDj.active && !player.broadcasting && !win.party
    readonly property var choices:[
        {key:"waiting",title:qsTr("Waiting tracks"),note:qsTr("Cancel pending takes. The current track keeps rendering."),on:win.jobs.some(j=>j.state==="queued")},
        {key:"covers",title:qsTr("Waiting covers"),note:qsTr("Remove pending artwork and keep any cover in progress."),on:!!win.coverJob&&(win.coverJob.stage==="queued"||win.coverJob.count>1)},
        {key:"playback",title:qsTr("Playback queue"),note:autoDj.active||player.broadcasting||win.party?qsTr("End Auto DJ, Party mode or the broadcast first."):qsTr("Keep the current track and stop at the end."),on:canTrim},
        {key:"errors",title:qsTr("Error logs"),note:qsTr("Erase saved error details. Failed jobs can still be retried."),on:win.jobs.some(j=>!!j.error)||win.errors.length>0},
        {key:"jobs",title:qsTr("Queue history"),note:qsTr("Remove completed, canceled and failed jobs, including their retry links. Active DJ sets are protected."),on:win.jobs.length>win.pending.length||chosen.includes("waiting")},
        {key:"listening",title:qsTr("Recently played"),note:qsTr("Clear listening dates and keep play counts."),on:win.availableTracks.some(t=>(win.recentPlays[t.id]||t).played>0)},
        {key:"usage",title:qsTr("API usage logs"),note:qsTr("Permanently reset finished requests and cost totals on this device. Provider billing stays the same."),on:true}
    ]
    readonly property var selected:chosen.filter(k=>choices.some(item=>item.key===k&&item.on))
    canAccept:selected.length>0
    function show(preselect=""){chosen=preselect?[preselect]:[];open()}
    onAccepted:{
        const keys=selected.slice()
        const submit=()=>{
            close()
            const targets=keys.filter(k=>k!=="playback")
            if(keys.includes("playback")&&dialog.canTrim)player.clearUpcoming()
            if(targets.length)backend.request({op:"cleanup",targets:targets})
            else win.notice(qsTr("Playback queue cleared"))
        }
        if(keys.includes("usage")||keys.includes("jobs"))
            win.ask(qsTr("Permanently clear these records?"),keys.includes("usage")?
                qsTr("This removes local API usage totals and any other selected records. It cannot be undone."):
                qsTr("Cleared jobs can no longer be retried or recovered from the queue. Your saved audio stays in the library."),qsTr("Clear selected"),submit)
        else submit()
    }
    Txt {
        Layout.fillWidth:true;color:ui.muted;wrapMode:Text.Wrap;elide:Text.ElideNone
        text:qsTr("Your recordings, playlists, prompts and API keys are safe. Select only the items you want to clear.")
    }
    Btn {
        objectName:"showErrors";visible:dialog.failures.length>0
        symbol:"circle-alert";text:qsTr("Review errors");kind:"outline"
        onClicked:{
            const entries=dialog.failures.slice()
            const choices=entries.map((e,i)=>{
                const issue=ui.failure(e.message,e.model)
                const when=e.time?Qt.formatDateTime(new Date(e.time),"MMM d  hh:mm")+"   ·   ":""
                return {key:i,label:when+(issue.code?issue.heading:issue.help).slice(0,110),icon:"circle-alert"}
            })
            options.show(this,choices,i=>{
                const e=entries[i]
                errorPopup.show(e.message,e.model,e.id||0)
            },ui.px(498))
        }
    }
    Repeater {
        model:dialog.choices
        delegate:ColumnLayout {
            id:row
            required property var modelData
            Layout.fillWidth:true
            spacing:ui.px(2)
            Divider {Layout.fillWidth:true}
            Flip {
                objectName:"clear-"+row.modelData.key
                Layout.fillWidth:true
                text:row.modelData.title
                enabled:row.modelData.on
                on:enabled&&dialog.chosen.includes(row.modelData.key)
                onToggledTo:b=>dialog.chosen=b?dialog.chosen.concat(row.modelData.key):dialog.chosen.filter(k=>k!==row.modelData.key)
            }
            Txt {
                Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted
                wrapMode:Text.Wrap;elide:Text.ElideNone;text:row.modelData.note
            }
        }
    }
}
