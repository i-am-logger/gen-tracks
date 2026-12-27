pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: brand
    property bool compact: false
    property bool onPhoto: false
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true
    spacing: ui.px(11)
    Row {
        rotation: 12
        spacing: ui.px(2)
        Repeater {
            model: [11,23,33,23,11]
            delegate: Rectangle {
                required property int modelData
                required property int index
                width: ui.px(5)
                height: ui.px(modelData)
                y: (ui.px(33)-height)/2
                radius: width/2
                color: [ui.orange, "#fa9ab3", "#ee98dd", "#bf9cf9", brand.onPhoto?"#81edd1":ui.active][index]
            }
        }
    }
    ColumnLayout {
        visible: !brand.compact
        spacing: -ui.px(2)
        Txt {
            text: "Gen Tracks"
            font.pixelSize: ui.px(21); font.letterSpacing: -0.6; font.weight: Font.Bold
            color: brand.onPhoto?"white":ui.ink
        }
        Txt {
            text: "by DevsecAI"
            font.pixelSize: ui.px(10); font.letterSpacing: 0.6; font.weight: Font.Medium
            color: brand.onPhoto?"#c4c6da":ui.muted
        }
    }
}
