import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AbstractButton {
    id: toggle
    property bool on: false
    signal toggledTo(bool enabled)
    implicitHeight: ui.px(30)
    implicitWidth: inner.implicitWidth
    padding: 0
    hoverEnabled: true
    opacity: enabled ? 1 : 0.42
    onClicked: toggledTo(!on)
    Accessible.name: text
    Accessible.role: Accessible.CheckBox
    Accessible.checked: on
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    contentItem: RowLayout {
        id: inner
        spacing: 10
        Txt {
            visible: !!toggle.text
            text: toggle.text
            font.weight: Font.Medium
            color: ui.soft
            Layout.fillWidth: true
        }
        Rectangle {
            implicitWidth: ui.px(36)
            implicitHeight: ui.px(21)
            radius: height/2
            color: toggle.on ? ui.accent : ui.border
            border.width: toggle.visualFocus ? 2 : 0
            border.color: ui.active
            Behavior on color { ColorAnimation { duration: ui.ms(120) } }
            Rectangle {
                height: parent.height-6
                width: height
                radius: width/2
                anchors.verticalCenter: parent.verticalCenter
                x: toggle.on !== win.rtl ? parent.width - width - 3 : 3
                color: toggle.on ? ui.accentText : ui.ink
                Behavior on x { NumberAnimation { duration: ui.ms(130); easing.type: Easing.OutCubic } }
            }
        }
    }
}
