import QtQuick

Btn {
    id: pick
    property var items: []
    property var value: ""
    property string placeholder: ""
    property int menuWidth: 0
    readonly property var chosen: items.find(o=>o.key === value)
    signal selected(var key)
    arrow: true
    kind: "outline"
    text: chosen ? chosen.label : placeholder
    iconColor: chosen && chosen.color ? chosen.color : ui.soft
    symbol: chosen && chosen.icon ? chosen.icon : ""
    onClicked: {
        let rows=items.map(o=>Object.assign({},o,{selected:o.key===value}))
        options.show(pick,rows,key=>pick.selected(key),menuWidth)
    }
}
