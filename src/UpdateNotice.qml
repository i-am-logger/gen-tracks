pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AbstractButton {
    id:notice
    objectName:"navUpdate"
    readonly property bool compact:win.rail
    readonly property bool slim:compact||win.shortWindow
    readonly property color tone:win.updateReady?ui.green:ui.active
    implicitHeight:ui.barHeight(slim?32:54)
    padding:0
    hoverEnabled:true
    focusPolicy:Qt.StrongFocus
    text:win.updateTitle
    Accessible.name:text+" · "+win.updateVersion+(win.downloadingUpdate?" · "+win.updateProgressLabel:"")
    Accessible.description:qsTr("View update")
    ToolTip.visible:hovered&&!options.visible
    ToolTip.delay:280
    ToolTip.text:slim||win.downloadingUpdate?Accessible.name:qsTr("View update")
    HoverHandler {cursorShape:Qt.PointingHandCursor}
    Keys.onReturnPressed:click()
    Keys.onEnterPressed:click()
    onClicked:win.showUpdates()

    background:Rectangle {
        radius:ui.radius
        color:ui.alpha(notice.tone,notice.down ? .23 : notice.hovered ? .18 : .11)
        border.width:notice.visualFocus?2:1
        border.color:ui.alpha(notice.tone,notice.visualFocus?1:.26)
        Behavior on color {ColorAnimation {duration:ui.ms(100)}}
    }
    contentItem:RowLayout {
        spacing:0
        Item {Layout.fillWidth:notice.compact;implicitWidth:notice.compact?0:ui.px(10)}
        Item {
            implicitWidth:ui.px(20);implicitHeight:implicitWidth
            Glyph {
                anchors.centerIn:parent
                name:win.updateReady?"rotate-cw":"download"
                edge:ui.px(18);tint:notice.tone
            }
            Rectangle {
                visible:notice.compact
                anchors.right:parent.right;anchors.top:parent.top
                anchors.margins:-ui.px(3)
                width:ui.px(8);height:width;radius:width/2
                color:notice.tone;border.color:ui.side
            }
        }
        ColumnLayout {
            visible:!notice.compact
            Layout.fillWidth:true
            Layout.leftMargin:ui.px(8)
            spacing:ui.px(1)
            Txt {
                Layout.fillWidth:true
                text:notice.text
                color:notice.tone;font.pixelSize:ui.px(13);font.weight:Font.Bold
            }
            Txt {
                Layout.fillWidth:true
                visible:!notice.slim
                // Keep the revision in About and the accessible label. The
                // sidebar only needs the version and beta number.
                text:win.downloadingUpdate?win.updateProgressLabel:win.updateVersion.split("+g")[0]
                horizontalAlignment:Text.AlignLeft
                color:ui.soft;font.pixelSize:ui.sm
            }
        }
        Glyph {
            visible:!notice.compact
            name:win.rtl?"chevron-left":"chevron-right"
            edge:ui.px(15);tint:notice.tone
        }
        Item {Layout.fillWidth:notice.compact;implicitWidth:notice.compact?0:ui.px(7)}
    }
}
