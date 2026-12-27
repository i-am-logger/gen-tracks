pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"playlistMixDialog"
    heading:qsTr("Mix playlist")
    targetWidth:ui.px(628)
    property int listId:0
    property int crossfade:8
    property bool exact:false
    property int minutes:1
    property int token:0
    property var plan:null
    property string issue:""
    property bool submitting:false
    readonly property var list:win.manualPlaylists.find(p=>p.id===listId)
    readonly property var mix:({playlist:listId,crossfade:crossfade,minutes:exact?minutes:null})
    readonly property var order:visible?win.mixTracks(list):[]
    readonly property bool unchanged:!!plan&&plan.tracks.length===order.length&&plan.tracks.every((id,i)=>id===order[i])
    function show(p,prior) {
        listId=p.id
        crossfade=prior?.crossfade||8
        exact=!!prior?.minutes
        const raw=win.mixTracks(p).reduce((sum,id)=>sum+win.findTrack(id).duration,0)
        minutes=prior?.minutes||Math.max(1,Math.min(240,Math.floor((raw-1)/60)))
        submitting=false
        open()
        schedule()
    }
    function schedule(){
        if(!visible||submitting)return
        issue=""
        plan=null
        token++
        refresh.restart()
    }
    function receive(e){
        if(!visible||token!==e.token)return
        plan=e.plan||null
        issue=e.error||""
    }
    onMixChanged:schedule()
    onOrderChanged:if(!unchanged)schedule()
    Timer{id:refresh;interval:100;onTriggered:backend.request({op:"planPlaylistMix",mix:dialog.mix,token:dialog.token})}
    onClosed:{refresh.stop();token++;submitting=false;plan=null}
    protect:submitting
    confirmText:submitting?qsTr("Queueing…"):qsTr("Create mix")
    confirmIcon:"disc-3"
    extraText:qsTr("Generate DJ set")
    extraIcon:"sparkles"
    onExtra:if(!submitting){close();djDialog.show(null,listId)}
    canAccept:!!list&&unchanged&&!submitting
    onAccepted:{
        fade.commit()
        runtime.commit()
        if(!canAccept)return
        submitting=true
        backend.request({op:"mixPlaylist",mix:mix,expected:plan.tracks})
    }
    Rectangle {
        Layout.fillWidth:true;implicitHeight:ui.px(82)
        color:ui.mix(ui.raised,ui.active,0.06);radius:ui.panel
        RowLayout {
            anchors.fill:parent;anchors.margins:ui.px(15);spacing:ui.px(14)
            Glyph{name:"disc-3";tint:ui.active;edge:ui.px(31)}
            ColumnLayout {
                Layout.fillWidth:true;spacing:ui.px(4)
                Txt{Layout.fillWidth:true;text:dialog.list?.name||"";font.weight:Font.DemiBold;font.pixelSize:ui.px(17)}
                Txt{
                    Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted
                    text:qsTr("%Ln tracks","",dialog.order.length)+"   ·   "+qsTr("Playlist order")
                }
            }
            Txt {
                objectName:"mixLength"
                text:dialog.plan?ui.time(dialog.plan.seconds):"—"
                color:ui.active;font.pixelSize:ui.px(24);font.weight:Font.DemiBold
            }
        }
    }
    ListView {
        id:lines
        Layout.fillWidth:true
        Layout.preferredHeight:Math.min(contentHeight,ui.px(win.shortWindow?108:222))
        clip:true;boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ScrollBar{width:6}
        model:dialog.order
        delegate:RowLayout {
            id:line
            required property int index
            required property int modelData
            readonly property var track:win.findTrack(modelData)
            width:lines.width-10;height:ui.px(44);spacing:ui.px(12)
            Txt{text:String(line.index+1).padStart(2,"0");color:ui.muted;font.pixelSize:ui.sm;Layout.preferredWidth:ui.px(26)}
            Cover{edge:ui.px(33);cover:line.track?.meta.cover||0;custom:line.track?.meta.artwork||""}
            Txt{Layout.fillWidth:true;text:line.track?.meta.title||"";font.weight:Font.Medium}
            Txt{text:ui.time(line.track?.duration);font.pixelSize:ui.sm;color:ui.muted}
        }
    }
    Divider{Layout.fillWidth:true}
    RowLayout {
        Layout.fillWidth:true
        Txt{Layout.fillWidth:true;text:qsTr("Crossfade (seconds)")}
        StepBox {
            id:fade;objectName:"mixFade";label:qsTr("Crossfade (seconds)")
            low:2;high:32;value:dialog.crossfade;onEdited:n=>dialog.crossfade=n
        }
    }
    RowLayout {
        Layout.fillWidth:true
        Flip{
            objectName:"mixExact";text:qsTr("Target length (minutes)");on:dialog.exact
            onToggledTo:v=>dialog.exact=v
        }
        Item{Layout.fillWidth:true}
        StepBox {
            id:runtime;objectName:"mixMinutes";label:qsTr("Target length (minutes)")
            enabled:dialog.exact;opacity:enabled?1:0.36
            low:1;high:240;value:dialog.minutes;onEdited:n=>dialog.minutes=n
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm
        color:dialog.issue?ui.orange:ui.muted
        text:dialog.issue||qsTr("Mix locally in playlist order. Archived tracks and previous mixes are skipped. Originals and earlier mixes stay in your library.")
    }
}
