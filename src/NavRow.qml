import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AbstractButton {
    id: navItem
    property string symbol: ""
    property string badge: ""
    property bool current: false
    property bool destination: false
    property bool small: false
    property color tint: current ? ui.active : ui.soft
    property color iconColor: current ? ui.active : ui.muted
    property bool compact: win.rail
    implicitHeight: ui.px(win.shortWindow ? (small ? 30 : 31) : small ? 35 : win.height<ui.px(815)?36:41)
    hoverEnabled: true
    padding: 0
    Accessible.name: destination?qsTr("New tracks go to %1").arg(text):text
    Accessible.role: Accessible.Button
    ToolTip.visible: hovered && !options.visible && (compact || label.truncated || destination)
    ToolTip.text: Accessible.name
    ToolTip.delay: 360
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    Keys.onReturnPressed: click()
    background: Rectangle {
        color: navItem.current ? ui.selected : navItem.hovered ? ui.hover : navItem.destination?ui.alpha(ui.active,0.055):"transparent"
        radius: ui.radius
        border.width: navItem.visualFocus ? 1 : 0
        border.color: ui.active
        Behavior on color { ColorAnimation { duration: ui.ms(100) } }
        Rectangle {
            visible:navItem.destination&&navItem.compact
            anchors.verticalCenter:parent.verticalCenter
            anchors.right:parent.right;anchors.rightMargin:4
            width:ui.px(5);height:width;radius:width/2;color:ui.active
        }
    }
    contentItem: RowLayout {
        spacing: 0
        Item { Layout.fillWidth: navItem.compact; implicitWidth: navItem.compact ? 0 : ui.px(13) }
        Glyph {
            name: navItem.symbol
            edge: ui.px(navItem.small?17:19)
            tint: navItem.hovered ? ui.ink : navItem.iconColor
        }
        Txt {
            id: label
            Layout.leftMargin: ui.px(13)
            Layout.rightMargin: 6
            Layout.fillWidth: true
            visible: !navItem.compact
            text: navItem.text
            color: navItem.hovered ? ui.ink : navItem.destination?ui.active:navItem.tint
            font.weight: navItem.current ? Font.DemiBold : Font.Medium
        }
        Txt {
            text: navItem.badge
            visible: !!text && !navItem.compact
            font.pixelSize: ui.sm
            color: navItem.current ? ui.active : ui.muted
            font.weight: Font.Medium
        }
        Glyph {
            visible:navItem.destination&&!navItem.compact
            name:"check";edge:ui.px(15);tint:ui.active
        }
        Item { Layout.fillWidth: navItem.compact; implicitWidth: navItem.compact ? 0 : 13 }
    }
}
