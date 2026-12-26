import QtQuick
import QtQuick.Templates as T

T.TextField {
    id: field
    property string symbol: ""
    property int trailing: 12
    property color fill: ui.input
    implicitHeight: ui.px(42)
    implicitWidth: 168
    color: ui.ink
    font.family: ui.family
    font.pixelSize: ui.body
    selectByMouse: true
    selectionColor: ui.accent
    selectedTextColor: ui.accentText
    leftPadding: symbol.length ? ui.px(38) : 12
    rightPadding: trailing
    verticalAlignment: TextInput.AlignVCenter
    clip: true
    renderType: Text.NativeRendering
    opacity: enabled ? 1 : 0.5
    Accessible.name: placeholderText
    background: Rectangle {
        color: field.fill
        border.color: field.activeFocus ? ui.active : ui.border
        radius: ui.radius
        Glyph {
            visible: !!field.symbol
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            name: field.symbol
            tint: field.activeFocus ? ui.active : ui.muted
            edge: ui.px(17)
        }
        Txt {
            anchors.fill: parent
            anchors.leftMargin: field.leftPadding
            anchors.rightMargin: field.rightPadding
            text: field.placeholderText
            font: field.font
            color: ui.muted
            visible: !field.text && !field.preeditText
        }
    }
}
