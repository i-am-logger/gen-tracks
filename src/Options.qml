pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: menu
    objectName: "options"
    property var choices: []
    property var choose: null
    property var pending: null
    property var parentItems: []
    property int parentIndex: -1
    property int parentHeight: 0
    readonly property bool inGroup: parentIndex>=0
    property int rowHeight: ui.px(37)
    parent: Overlay.overlay
    padding: 6
    modal: true
    dim: false
    focus: true
    closePolicy: inGroup ? Popup.CloseOnPressOutside : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    // Qt's Material exit animation restores focus to the anchor after 220 ms.
    // Always finish that handoff before another dialog can take input.
    enter: Transition {
        NumberAnimation {property:"opacity";from:0;to:1;duration:ui.ms(90)}
    }
    exit: Transition {}
    onClosed: {
        const run=pending
        pending=null
        if(run)run()
    }
    function show(anchor, entries, callback, desired, alignEnd) {
        pending=null
        const pt = anchor.mapToItem(Overlay.overlay,0,0)
        parentIndex=-1
        parentItems=[]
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
        const beside=entries.some(e=>e.items) && h>Math.max(below,above)
        height=Math.min(h,beside?win.height-24:Math.max(below,above),ui.px(510))
        const right=pt.x<win.width/2
        const edge=beside?(right?anchor.width+6:-width-6):((!!alignEnd !== win.rtl)?anchor.width-width:0)
        x=Math.max(12,Math.min(win.width-width-12,pt.x+edge))
        y=beside?Math.max(12,Math.min(win.height-height-12,pt.y+anchor.height/2-height/2)):(openUp ? pt.y-height-6 : pt.y+anchor.height+6)
        open()
        list.currentIndex=choice
        list.forceActiveFocus()
        list.positionViewAtIndex(choice,ListView.Contain)
    }
    function openGroup(index) {
        const entry=choices[index]
        if(!entry?.items||entry.disabled)return
        parentItems=choices
        parentIndex=index
        parentHeight=height
        choices=[{back:true,label:entry.label,icon:win.rtl?"arrow-right":"arrow-left"},{line:true}].concat(entry.items)
        height=Math.min(parentHeight,2*padding+11+rowHeight+entry.items.reduce((h,it)=>h+(it.line?11:it.sub?ui.px(56):rowHeight),0))
        list.currentIndex=2
        list.positionViewAtBeginning()
        list.forceActiveFocus()
    }
    function back() {
        if(!inGroup){close();return}
        choices=parentItems
        height=parentHeight
        list.currentIndex=parentIndex
        list.positionViewAtIndex(parentIndex,ListView.Contain)
        parentItems=[]
        parentIndex=-1
        list.forceActiveFocus()
    }
    function step(offset){
        if(!choices.length)return
        let next=list.currentIndex
        for(let n=0;n<choices.length;++n) {
            next=(next+offset+choices.length)%choices.length
            if(!choices[next].disabled&&!choices[next].line){
                list.currentIndex=next
                list.positionViewAtIndex(next,ListView.Contain)
                return
            }
        }
    }
    function pick(index) {
        let item=choices[index]
        if(!item||item.line||item.disabled) return
        if(item.back){back();return}
        if(item.items){openGroup(index);return}
        const fn=choose
        if(fn)pending=()=>fn(item.key,index)
        close()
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
        Keys.onUpPressed: menu.step(-1)
        Keys.onDownPressed: menu.step(1)
        Keys.onLeftPressed: win.rtl?menu.openGroup(currentIndex):menu.back()
        Keys.onRightPressed: win.rtl?menu.back():menu.openGroup(currentIndex)
        Keys.onEscapePressed: menu.back()
        boundsBehavior: Flickable.StopAtBounds
        Keys.onReturnPressed: menu.pick(currentIndex)
        Keys.onEnterPressed: menu.pick(currentIndex)
        Keys.onSpacePressed: menu.pick(currentIndex)
        ScrollBar.vertical: ScrollBar {}
        delegate: AbstractButton {
            id: row
            required property var modelData
            required property int index
            objectName: modelData.back ? "menuBack" : "choice"+index
            width: list.width
            height: modelData.line ? 11 : modelData.sub ? ui.px(56) : menu.rowHeight
            padding: 0
            hoverEnabled: true
            opacity: modelData.disabled ? 0.4 : 1
            Accessible.name: modelData.label || ""
            onClicked: menu.pick(index)
            onHoveredChanged: if (hovered && !modelData.disabled && !modelData.line) list.currentIndex=index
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
                        color: row.modelData.danger ? ui.danger : row.modelData.selected || row.modelData.back ? ui.active : ui.ink
                        font.weight: row.modelData.selected || row.modelData.back ? Font.DemiBold : Font.Medium
                    }
                    Txt {
                        Layout.fillWidth: true
                        text: row.modelData.sub||""
                        visible: !!text
                        font.pixelSize: ui.sm; color: ui.muted
                    }
                }
                Glyph { visible: !!row.modelData.items; name: win.rtl?"chevron-left":"chevron-right"; tint: ui.muted; edge: ui.px(16) }
                Glyph { visible: !!row.modelData.selected; name: "check"; tint: ui.active; edge: 16 }
                Item { implicitWidth: 1 }
            }
        }
    }
}
