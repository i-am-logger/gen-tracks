import QtQuick
import QtQuick.Layouts

Rectangle {
    id: strip
    implicitHeight: ui.px(50)
    color: ui.selected
    radius: ui.radius
    readonly property var active: win.running
    readonly property var art: !active&&(win.coverJob?.stage!=="queued"||!win.pending.length)?win.coverJob:null
    readonly property var first: art?null:active || win.pending[0] || null
    readonly property bool live: !!active && backend.progress.id===active.id
    readonly property real fraction: active ? (live ? backend.progress.progress : active.progress) : art?.progress||0
    readonly property bool working:!!active||!!art&&art.stage!=="queued"
    MouseArea {anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:win.go("queue")}
    RowLayout {
        anchors.fill:parent;anchors.leftMargin:16;anchors.rightMargin:10;spacing:12
        Glyph {name:win.paused?"pause":strip.art?"image":"audio-lines";tint:ui.active}
        Txt {
            Layout.fillWidth:true;font.weight:Font.DemiBold
            text:strip.art?qsTr("Cover art")+"  ·  "+(win.trackMap[strip.art.track]?.meta.title||ui.model(strip.art.model)):
                strip.first?(strip.first.recipe.title || strip.first.recipe.prompt):""
        }
        Txt {
            visible:!!strip.first && strip.first.total>1
            text:!strip.first?"":strip.first.recipe.model==="dj-mix"?qsTr("Continuous mix"):
                strip.first.number+" / "+(strip.first.total-(strip.first.dj_set?1:0));font.pixelSize:ui.sm;color:ui.muted
        }
        Txt {
            text:strip.active?ui.stage(strip.live?backend.progress.stage:strip.active.stage):
                strip.art&&strip.working?ui.stage(strip.art.stage):win.paused?qsTr("Queue paused"):qsTr("Waiting")
            color:ui.active;font.pixelSize:ui.px(13)
        }
        Rectangle{
            visible:strip.working
            Layout.preferredWidth:Math.min(210,strip.width*0.17);implicitHeight:5;radius:3;color:ui.border
            Rectangle{height:parent.height;width:strip.fraction*parent.width;radius:3;color:ui.accent}
        }
        Txt {visible:strip.working;text:Math.floor(strip.fraction*100)+"%";color:ui.active;font.pixelSize:ui.sm}
        LiveButton {objectName:"previewStrip";jobId:strip.active?strip.active.id:0;compact:strip.width<ui.px(880)}
        Btn {text:qsTr("Queue");symbol:"chevron-right";hint:qsTr("View queue");onClicked:win.go("queue")}
    }
}
