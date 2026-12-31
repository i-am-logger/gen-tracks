pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Rectangle {
    id:panel
    objectName:"appUpdates"
    readonly property var info:win.updates
    readonly property bool busy:win.checkingUpdates
    readonly property bool ready:win.updateReady
    readonly property bool available:win.hasUpdate&&!ready
    readonly property bool compact:win.shortWindow||width<ui.px(520)
    readonly property int inset:ui.px(compact?10:14)
    readonly property color tone:ready?ui.green:info.phase==="error"?ui.orange:ui.active
    property bool retryRestart:false
    onReadyChanged:retryRestart=false
    onVisibleChanged:if(!visible)retryRestart=false

    // Re-evaluate after confirmation too. Playback and jobs can start from
    // media keys or a worker while the settings dialog is open.
    readonly property string restartBlock:{
        if(!ready)return ""
        if(backend.broadcast.active)return qsTr("End the broadcast before restarting.")
        if(player.playing||showQueue.busy||backend.broadcast.voiceId||podcast.previewing||
            (station.videoFile&&station.movie.playing))return qsTr("Pause playback before restarting.")
        if(settingsDialog.unsaved)return qsTr("Save your settings before restarting.")
        if(win.installingId||backend.mediaJobs||win.running||win.coverRendering||podcast.busy||
           settingsDialog.backingUp||win.loadMessage||((win.pending.length||win.coverJob)&&!win.paused))
            return qsTr("Wait for active tasks to finish before restarting.")
        return ""
    }
    readonly property string status:{
        if(busy&&!win.downloadingUpdate)return available?qsTr("Downloading and verifying…"):qsTr("Checking signed releases…")
        if(win.hasUpdate&&info.phase!=="error")return win.updateVersion
        if(info.phase==="current")return qsTr("Gen Tracks is up to date.")
        if(info.phase==="unsupported")return qsTr("This copy is managed separately. Update it using the original installation method.")
        if(info.phase==="error"){
            switch(info.reason){
            case "login": return qsTr("GitHub declined the release request. Try again later. Public updates need no login.")
            case "network": return qsTr("Could not reach GitHub. Check your connection and try again.")
            case "busy": return qsTr("Another window is checking for updates.")
            case "incompatible": return qsTr("The new build needs different system libraries. Update Omarchy, then check again.")
            case "invalid": return qsTr("Verification failed. The installed version was kept.")
            default: return qsTr("Could not save the update. Check free space and folder permissions.")
            }
        }
        return info.automatic?qsTr("New builds are verified and installed on the next launch."):qsTr("Automatic updates are off. You can still check manually.")
    }
    function restart(){
        if(!ready||busy||restartBlock)return
        const release=info.latest
        win.ask(qsTr("Restart to update?"),
            qsTr("Gen Tracks will save your draft and reopen to install %1. Playback positions and temporary broadcast inputs will reset.").arg(release),
            qsTr("Restart to update"),()=>{
                if(!ready||busy||restartBlock||info.latest!==release)return
                if(!backend.prepareUpdateRestart()){
                    retryRestart=true
                    win.updateApp("status")
                    return
                }
                win.allowExit=true
                win.close()
            },false)
    }
    Layout.fillWidth:true
    implicitHeight:contents.implicitHeight+2*inset
    radius:ui.panel
    color:win.hasUpdate?ui.alpha(tone,.075):ui.input
    border.color:win.hasUpdate?ui.alpha(tone,.23):ui.line
    ColumnLayout {
        id:contents
        anchors.fill:parent;anchors.margins:panel.inset
        spacing:ui.px(8)
        RowLayout {
            Layout.fillWidth:true;spacing:ui.px(11)
            Rectangle {
                visible:!panel.compact
                implicitWidth:ui.px(37);implicitHeight:implicitWidth;radius:implicitHeight/2
                color:ui.alpha(panel.tone,.13)
                Glyph {
                    anchors.centerIn:parent
                    edge:ui.px(19);tint:panel.tone
                    name:panel.ready||panel.info.phase==="current"?"circle-check":panel.info.phase==="error"?"circle-alert":"download"
                }
            }
            ColumnLayout {
                Layout.fillWidth:true;spacing:ui.px(3)
                Txt {
                    objectName:"updateHeading"
                    Layout.fillWidth:true
                    text:win.hasUpdate?win.updateTitle:qsTr("Software updates")
                    font.weight:Font.Bold;color:win.hasUpdate?panel.tone:ui.ink
                    font.pixelSize:ui.px(15)
                }
                Txt {
                    objectName:"updateStatus"
                    Layout.fillWidth:true;wrapMode:Text.Wrap
                    text:panel.status
                    horizontalAlignment:Text.AlignLeft
                    color:panel.info.phase==="error"?ui.orange:ui.soft
                    font.pixelSize:ui.px(13)
                }
                Txt {
                    Layout.fillWidth:true;wrapMode:Text.Wrap
                    visible:!!panel.info.checked&&!win.hasUpdate
                    text:panel.info.checked?qsTr("Last checked %1").arg(new Date(panel.info.checked).toLocaleString(Qt.locale(),Locale.ShortFormat)):""
                    font.pixelSize:ui.sm;color:ui.muted
                }
            }
            Btn {
                objectName:"checkUpdates"
                visible:!!panel.info.managed&&!panel.ready&&!win.downloadingUpdate
                enabled:!panel.busy
                symbol:panel.available?"download":"refresh-cw"
                kind:panel.available?"primary":"outline"
                text:panel.available?qsTr("Download update"):qsTr("Check now")
                pad:ui.px(10)
                onClicked:win.updateApp(panel.available||panel.info.automatic?"download":"check")
            }
            Txt {
                objectName:"updateProgress"
                visible:win.downloadingUpdate
                text:win.updateProgressLabel
                color:ui.active;font.pixelSize:ui.px(13);font.weight:Font.DemiBold
            }
            Btn {
                objectName:"restartUpdate"
                visible:panel.ready
                enabled:!panel.busy&&!panel.restartBlock
                text:qsTr("Restart to update")
                symbol:"rotate-cw";kind:"primary";pad:ui.px(10)
                onClicked:panel.restart()
            }
            Btn {
                objectName:"viewReleases"
                visible:panel.info.phase==="unsupported"
                text:qsTr("View releases")
                symbol:"external-link";kind:"outline"
                onClicked:Qt.openUrlExternally("https://github.com/marcho78/gen-tracks/releases")
            }
        }
        Rectangle {
            Layout.fillWidth:true
            visible:win.updatePercent>0
            implicitHeight:ui.px(4);radius:height/2;color:ui.alpha(panel.tone,.15)
            Rectangle {
                width:parent.width*Math.max(0,win.updatePercent)/100;height:parent.height
                radius:parent.radius;color:panel.tone
            }
        }
        RowLayout {
            visible:panel.ready
            Layout.fillWidth:true;spacing:ui.px(8)
            Txt {
                objectName:"updateRestartHint"
                Layout.fillWidth:true;wrapMode:Text.Wrap
                text:panel.restartBlock||(panel.retryRestart?qsTr("Close other Gen Tracks windows and try again."):
                    qsTr("Verified. You can also install it the next time you open Gen Tracks."))
                font.pixelSize:ui.sm;color:panel.retryRestart?ui.orange:ui.soft
            }
            Btn {
                objectName:"discardUpdate"
                text:qsTr("Discard update");textSize:ui.sm;ink:ui.muted
                enabled:!panel.busy;implicitHeight:ui.px(26);pad:ui.px(4)
                onClicked:win.updateApp("discard")
            }
        }
    }
}
