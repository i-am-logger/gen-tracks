pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: stars
    property int value: 0
    property int edge: ui.px(29)
    property int preview: 0
    signal rated(int rating)
    spacing: 0
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true
    Repeater {
        model: 5
        delegate: Btn {
            required property int index
            objectName: stars.objectName + (index+1)
            symbol: "star"
            solid: index < (stars.preview || stars.value)
            ink: solid ? ui.orange : ui.faint
            implicitHeight: stars.edge
            iconSize: Math.round(stars.edge * 0.67)
            hint: qsTr("Rate %1 out of 5").arg(index+1)
            onHoveredChanged: if(hovered)stars.preview=index+1;else if(stars.preview===index+1)stars.preview=0
            onClicked: stars.rated(index+1)
        }
    }
}
