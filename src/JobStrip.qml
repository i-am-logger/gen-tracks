import QtQuick
import QtQuick.Layouts

Rectangle {
    id: strip
    readonly property bool compact: win.compactHeight || width<ui.px(640)
    implicitHeight: ui.barHeight(compact?36:50)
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
        anchors.fill:parent;anchors.leftMargin:strip.compact?10:16;anchors.rightMargin:strip.compact?4:10;spacing:strip.compact?8:12
        Glyph {name:win.paused?"pause":strip.art?"image":"audio-lines";tint:ui.active;edge:ui.px(strip.compact?15:18)}
        Txt {
            Layout.fillWidth:true;font.weight:Font.DemiBold;font.pixelSize:strip.compact?ui.px(13):ui.body
            text:strip.art?qsTr("Cover art")+"  ·  "+(win.trackMap[strip.art.track]?.meta.title||ui.model(strip.art.model)):
                strip.first?(strip.first.recipe.title || strip.first.recipe.prompt):""
        }
        Txt {
            visible:!!strip.first && strip.first.total>1
            text:!strip.first?"":strip.first.recipe.model==="dj-mix"?qsTr("Continuous mix"):
                strip.first.number+" / "+(strip.first.total-(strip.first.dj_set?1:0));font.pixelSize:ui.sm;color:ui.muted
        }
        Txt {
            Layout.maximumWidth:strip.width*0.27
            text:strip.active?ui.stage(strip.live?backend.progress.stage:strip.active.stage):
                strip.art&&strip.working?ui.stage(strip.art.stage):win.paused?qsTr("Queue paused"):qsTr("Waiting")
            color:ui.active;font.pixelSize:ui.px(13)
        }
        Rectangle{
            visible:strip.working
            Layout.preferredWidth:Math.min(210,strip.width*(strip.compact?0.13:0.17));implicitHeight:5;radius:3;color:ui.border
            Rectangle{height:parent.height;width:strip.fraction*parent.width;radius:3;color:ui.accent}
        }
        Txt {visible:strip.working;text:Math.floor(strip.fraction*100)+"%";color:ui.active;font.pixelSize:ui.sm}
        LiveButton {objectName:"previewStrip";jobId:strip.active?strip.active.id:0;compact:strip.width<ui.px(880)}
        Btn {text:strip.compact?"":qsTr("Queue");symbol:"chevron-right";implicitHeight:ui.barHeight(strip.compact?30:36);hint:qsTr("View queue");onClicked:win.go("queue")}
    }
}
