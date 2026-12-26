import QtQuick
import QtQuick.Controls
import QtQuick.Templates as T

ScrollView {
    id: area
    property alias text: field.text
    property alias placeholder: field.placeholderText
    property alias editor: field
    property bool framed: true
    property int textSize: ui.body
    property int inset: framed ? 12 : 0
    property color emptyColor: ui.muted
    property color writingColor: ui.ink
    implicitHeight: 94
    implicitWidth: 200
    clip: true
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    contentWidth: availableWidth
    background: Rectangle {
        visible: area.framed
        color: ui.input
        radius: ui.radius
        border.color: field.activeFocus ? ui.active : ui.border
    }
    T.TextArea {
        id: field
        objectName: area.objectName + "Input"
        color: area.writingColor
        font.family: ui.family
        font.pixelSize: area.textSize
        font.weight: area.framed ? Font.Normal : Font.Medium
        selectionColor: ui.accent
        selectedTextColor: ui.accentText
        wrapMode: TextEdit.Wrap
        textFormat: TextEdit.PlainText
        padding: area.inset
        rightPadding: area.inset + 9
        renderType: Text.NativeRendering
        selectByMouse: true
        Accessible.name: placeholderText
        background: Item {
            Txt {
                anchors.fill: parent
                anchors.margins: area.inset
                verticalAlignment: Text.AlignTop
                font: field.font
                wrapMode: Text.Wrap
                text: field.placeholderText
                color: area.emptyColor
                visible: !field.text && !field.preeditText
            }
        }
    }
}
