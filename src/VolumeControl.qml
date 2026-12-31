import QtQuick
import QtQuick.Controls

Slider {
    id: level
    property color rail:ui.border
    property color tone:ui.soft
    property color grip:ui.ink
    property color highlight:ui.active
    implicitWidth: 104
    implicitHeight: 30
    from: 0
    to: 1
    stepSize: 0.01
    leftPadding: 5; rightPadding: 5
    Accessible.name: backend.broadcast.active||win.page==="broadcast"?qsTr("Preview volume"):qsTr("Volume")
    Keys.onShortcutOverride:event=>{
        if(!event.modifiers&&(event.key===Qt.Key_Left||event.key===Qt.Key_Right))event.accepted=true
    }
    background: Rectangle {
        x: level.leftPadding
        y: (level.height-height)/2
        width: level.availableWidth
        height: 4
        radius: 2
        color: level.rail
        Rectangle {
            width: level.position*parent.width
            height: parent.height; radius: 2
            color: level.hovered || level.activeFocus ? level.highlight : level.tone
        }
    }
    handle: Rectangle {
        x: level.leftPadding+level.visualPosition*(level.availableWidth-width)
        y: (level.height-height)/2
        implicitWidth: 10; implicitHeight: 10; radius: width/2
        color: level.hovered || level.activeFocus ? level.highlight : level.grip
    }
}
