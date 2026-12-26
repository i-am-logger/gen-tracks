import QtQuick

Item {
    id: icon
    property string name: ""
    property color tint: ui.soft
    property bool solid: false
    property int edge: 18
    implicitWidth: edge
    implicitHeight: edge
    Image {
        anchors.fill: parent
        sourceSize.width: icon.edge * 3
        sourceSize.height: icon.edge * 3
        fillMode: Image.PreserveAspectFit
        source: icon.name.length ? "image://mark/" + icon.name + "/" + String(icon.tint).slice(-6) + (icon.solid ? "/fill" : "") : ""
        smooth: true
        mipmap: true
    }
}
