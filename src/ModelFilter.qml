pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id:filter
    required property var entries
    required property string prefix
    property string target:"compatible"
    property string installing:""
    readonly property var terms:query.text.trim().toLowerCase().split(/\s+/).filter(Boolean)
    readonly property var results:entries.filter(entry=>{
        if(entry.id===installing)return true
        if(target==="compatible"&&entry.compatible===false&&!entry.busy)return false
        if(target!=="all"&&target!=="compatible"&&!entry.hardware?.includes(target))return false
        const haystack=entry.search||(entry.name+" "+entry.id).toLowerCase()
        return terms.every(word=>haystack.includes(word))
    })
    function reset(device="compatible",search="") {
        target=device
        query.text=search
    }
    spacing:ui.px(6)
    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(8)
        Field {
            id:query
            objectName:filter.prefix+"Search"
            Layout.fillWidth:true
            Layout.preferredHeight:ui.px(36)
            placeholderText:qsTr("Search models")
            symbol:"search"
            font.pixelSize:ui.sm
            trailing:clearButton.visible?ui.px(36):12
            Btn {
                id:clearButton
                anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                visible:!!query.text;symbol:"x";kind:"plain";pad:7
                hint:qsTr("Clear search")
                onClicked:{query.clear();query.forceActiveFocus()}
            }
        }
        Pick {
            objectName:filter.prefix+"Hardware"
            Accessible.name:qsTr("Filter by hardware")
            items:[{key:"compatible",label:qsTr("Works on this device")},
                {key:"all",label:qsTr("All models")},
                {key:"cpu",label:"CPU"},{key:"amd",label:"AMD"},
                {key:"nvidia",label:"NVIDIA"},{key:"vulkan",label:"Vulkan"},{key:"cuda",label:"CUDA"}]
            value:filter.target
            onSelected:key=>filter.target=key
            textSize:ui.sm
            pad:9
        }
    }
    RowLayout {
        visible:filter.results.length===0
        Layout.fillWidth:true
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
            font.pixelSize:ui.sm;color:ui.muted
            text:filter.target==="compatible"&&!filter.terms.length?
                qsTr("No models passed the device checks."):qsTr("No matching models.")
        }
        Btn {
            objectName:filter.prefix+"ShowAll"
            kind:"outline";textSize:ui.sm
            text:qsTr("Show all models")
            onClicked:filter.reset("all")
        }
    }
}
