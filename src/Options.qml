pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: menu
    objectName: "options"
    property var choices: []
    property var choose: null
    property int rowHeight: ui.px(37)
    parent: Overlay.overlay
    padding: 6
    modal: true
    dim: false
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    function show(anchor, entries, callback, desired, alignEnd) {
        const pt = anchor.mapToItem(Overlay.overlay,0,0)
        choices=entries
        choose=callback
        width=Math.min(win.width-24, Math.max(desired || ui.px(210), anchor.width))
        let h=2*padding
        let choice=0
        for (let i=0;i<entries.length;i++) {
            h += entries[i].line ? 11 : entries[i].sub ? ui.px(56) : rowHeight
            if (entries[i].selected) choice=i
        }
        let below=win.height-pt.y-anchor.height-14
        let above=pt.y-14
        let openUp=below<h && above>below
        height=Math.min(h,Math.max(below,above),ui.px(500))
        x=Math.max(12,Math.min(win.width-width-12,pt.x+((!!alignEnd !== win.rtl) ? anchor.width-width : 0)))
        y=openUp ? pt.y-height-6 : pt.y+anchor.height+6
        open()
        list.currentIndex=choice
        list.forceActiveFocus()
        list.positionViewAtIndex(choice,ListView.Contain)
    }
    function pick(index) {
        let item=choices[index]
        if(!item||item.line||item.disabled) return
        const fn=choose
        close()
        if(fn) fn(item.key,index)
    }
    background: Rectangle {
        radius: ui.panel
        color: ui.modal
        border.color: ui.border
    }
    contentItem: ListView {
        id: list
        clip: true
        LayoutMirroring.enabled: win.rtl
        LayoutMirroring.childrenInherit: true
        model: menu.choices
        keyNavigationWraps: true
        boundsBehavior: Flickable.StopAtBounds
        Keys.onReturnPressed: menu.pick(currentIndex)
        Keys.onEnterPressed: menu.pick(currentIndex)
        Keys.onSpacePressed: menu.pick(currentIndex)
        ScrollBar.vertical: ScrollBar {}
        delegate: AbstractButton {
            id: row
            required property var modelData
            required property int index
            objectName: "choice"+index
            width: list.width
            height: modelData.line ? 11 : modelData.sub ? ui.px(56) : menu.rowHeight
            padding: 0
            hoverEnabled: true
            opacity: modelData.disabled ? 0.4 : 1
            Accessible.name: modelData.label || ""
            onClicked: menu.pick(index)
            onHoveredChanged: if (hovered) list.currentIndex=index
            HoverHandler { cursorShape: row.modelData.disabled || row.modelData.line ? Qt.ArrowCursor : Qt.PointingHandCursor }
            background: Rectangle {
                radius: Math.min(4,ui.radius)
                color: !row.modelData.line && row.index===list.currentIndex ? ui.hover : "transparent"
                Divider { anchors.centerIn: parent; width: parent.width-14; visible: !!row.modelData.line }
            }
            contentItem: RowLayout {
                spacing: 10
                Item { implicitWidth: 1 }
                Glyph {
                    visible: !!row.modelData.icon
                    name: row.modelData.icon||""
                    tint: row.modelData.danger ? ui.danger : row.modelData.color||ui.soft
                    edge: ui.px(17)
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Txt {
                        Layout.fillWidth: true
                        text: row.modelData.label||""
                        color: row.modelData.danger ? ui.danger : row.modelData.selected ? ui.active : ui.ink
                        font.weight: row.modelData.selected ? Font.DemiBold : Font.Medium
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: row.modelData.sub||""
                        visible: !!text
                        font.pixelSize: ui.sm; color: ui.muted
                    }
                }
                Glyph { visible: !!row.modelData.selected; name: "check"; tint: ui.active; edge: 16 }
                Item { implicitWidth: 1 }
            }
        }
    }
}
