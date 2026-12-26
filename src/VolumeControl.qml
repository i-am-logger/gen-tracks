import QtQuick
import QtQuick.Controls

Slider {
    id: level
    implicitWidth: 104
    implicitHeight: 30
    from: 0
    to: 1
    stepSize: 0.01
    leftPadding: 5; rightPadding: 5
    Accessible.name: qsTr("Volume")
    background: Rectangle {
        x: level.leftPadding
        y: (level.height-height)/2
        width: level.availableWidth
        height: 4
        radius: 2
        color: ui.border
        Rectangle {
            width: level.position*parent.width
            height: parent.height; radius: 2
            color: level.hovered || level.activeFocus ? ui.active : ui.soft
        }
    }
    handle: Rectangle {
        x: level.leftPadding+level.visualPosition*(level.availableWidth-width)
        y: (level.height-height)/2
        implicitWidth: 10; implicitHeight: 10; radius: width/2
        color: level.hovered || level.activeFocus ? ui.active : ui.ink
    }
}
