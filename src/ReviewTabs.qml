pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: tabs
    readonly property var optionsList: [
        {key:"",label:qsTr("Unreviewed"),icon:"headphones",color:ui.soft},
        ui.decision("shortlist"), {key:"winner",label:qsTr("Winners"),icon:"trophy",color:ui.orange},
        ui.decision("archive")
    ]
    spacing:ui.px(6)
    Repeater {
        model:tabs.optionsList
        delegate: Btn {
            required property var modelData
            objectName:"reviewTab"+modelData.key
            readonly property int total: win.availableTracks.filter(t=>(t.meta.review||"")===modelData.key).length
            Layout.fillWidth:true
            Layout.preferredWidth:1
            pad:5;implicitHeight:ui.px(42)
            active:collection.reviewTab===modelData.key
            outlined:active
            iconColor:modelData.color
            text:tabs.width<ui.px(720)?modelData.label:modelData.label+"  "+total
            textSize:ui.px(13)
            symbol:tabs.width<ui.px(625)?"":modelData.icon
            hint:modelData.label
            onClicked:{
                collection.reset()
                collection.reviewTab=modelData.key
                win.selectedId=0
                search.clear()
            }
        }
    }
}
