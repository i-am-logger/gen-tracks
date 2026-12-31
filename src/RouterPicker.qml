pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"routerPicker"
    targetWidth:ui.px(612)
    heading:qsTr("OpenRouter text model")
    property var catalog:[]
    property bool busy:false
    property bool freeOnly:false
    property string issue:""
    readonly property string term:query.text.trim().toLowerCase()
    readonly property var results:catalog.filter(m=>(!dialog.freeOnly||m.free)&&
        (!dialog.term||m.id.toLowerCase().includes(dialog.term)||m.name.toLowerCase().includes(dialog.term)))
    readonly property bool manual:!freeOnly && /^[a-zA-Z0-9._:+-]+\/[a-zA-Z0-9._:+-]+$/.test(query.text.trim())&&!query.text.includes("..")&&!query.text.includes("sk-or-")
    property var choose:null
    property string current:""
    function show(selected=assistDialog.writer,callback=null) {
        choose=callback
        current=selected
        query.clear()
        freeOnly=false
        open()
        if(!catalog.length)refresh()
    }
    function refresh() {
        busy=true;issue=""
        backend.request({op:"routerModels"})
    }
    function use(id) {
        if(choose)choose(id)
        else{assistDialog.writer=id;assistDialog.issue=""}
        close()
    }
    function cost(m) {
        if(m.free)return qsTr("Free")
        if(m.input==null||m.output==null)return qsTr("See pricing")
        const usd=x=>x>0&&x<0.00001?"<$0.00001":"$"+Number(x.toFixed(5))
        return usd(m.input)+"  /  "+usd(m.output)
    }
    onOpened:query.forceActiveFocus()
    confirmText:manual?qsTr("Use model ID"):""
    extraText:qsTr("Free router")
    extraIcon:"wand-sparkles"
    onExtra:use("openrouter/free")
    onAccepted:if(manual)use(query.text.trim())
    Connections {
        target:backend
        function onEventReceived(e) {
            if(e.event!=="routerModels")return
            dialog.busy=false
            if(e.error)dialog.issue=e.error
            else dialog.catalog=e.models
        }
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(8)
        Field {
            id:query;objectName:"routerQuery"
            Layout.fillWidth:true;symbol:"search";maximumLength:150
            placeholderText:qsTr("Search models or enter provider/model")
            onAccepted:{
                if(dialog.manual)dialog.use(text.trim())
                else if(dialog.results.length)dialog.use(dialog.results[0].id)
            }
            Keys.onDownPressed:{if(list.count){list.forceActiveFocus();list.currentIndex=0}}
        }
        Btn {objectName:"routerFree";kind:"outline";active:dialog.freeOnly;text:qsTr("Free only");onClicked:dialog.freeOnly=!dialog.freeOnly}
        Btn {symbol:"refresh-cw";hint:qsTr("Refresh");enabled:!dialog.busy;onClicked:dialog.refresh()}
    }
    RowLayout {
        Layout.fillWidth:true
        Tagline {Layout.fillWidth:true;text:dialog.busy?qsTr("Checking…"):qsTr("%1 models").arg(dialog.results.length)}
        Txt {font.pixelSize:ui.sm;color:ui.muted;text:qsTr("Input / output per million tokens")}
    }
    ListView {
        id:list
        objectName:"routerList"
        Layout.fillWidth:true
        Layout.preferredHeight:Math.min(ui.px(335),win.height*0.4)
        Layout.minimumHeight:Layout.preferredHeight
        clip:true
        model:dialog.results
        spacing:2
        boundsBehavior:Flickable.StopAtBounds
        currentIndex:-1
        onModelChanged:{positionViewAtBeginning();currentIndex=-1}
        ScrollBar.vertical:ScrollBar{}
        Keys.onReturnPressed:if(currentIndex>=0)dialog.use(dialog.results[currentIndex].id)
        Keys.onEnterPressed:if(currentIndex>=0)dialog.use(dialog.results[currentIndex].id)
        delegate:AbstractButton {
            id:entry
            required property var modelData
            required property int index
            readonly property bool selected:dialog.current===modelData.id
            objectName:"routerModel"+index
            width:list.width-ui.px(10);height:ui.px(56);padding:ui.px(9)
            hoverEnabled:true
            Accessible.name:modelData.name
            background:Rectangle {radius:ui.radius;color:entry.selected?ui.selected:entry.hovered||entry.ListView.isCurrentItem?ui.hover:"transparent"}
            contentItem:RowLayout {
                spacing:ui.px(9)
                ColumnLayout {
                    Layout.fillWidth:true;spacing:ui.px(3)
                    Txt {Layout.fillWidth:true;text:entry.modelData.name;color:entry.selected?ui.active:ui.ink;font.weight:Font.Medium}
                    Txt {Layout.fillWidth:true;text:entry.modelData.id;font.pixelSize:ui.sm;color:ui.muted}
                }
                Txt {font.pixelSize:ui.sm;color:entry.modelData.free?ui.green:ui.soft;text:dialog.cost(entry.modelData)}
                Glyph {name:"check";visible:entry.selected;tint:ui.active;edge:ui.px(16)}
            }
            onClicked:dialog.use(modelData.id)
        }
        Txt {
            visible:!list.count
            anchors.centerIn:parent;width:parent.width-ui.px(35)
            horizontalAlignment:Text.AlignHCenter;wrapMode:Text.Wrap;color:ui.muted
            text:dialog.issue||(dialog.busy?qsTr("Loading OpenRouter models…"):qsTr("No matching models"))
        }
    }
}
