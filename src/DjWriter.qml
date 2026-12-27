pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"djWriter"
    targetWidth:ui.px(590)
    heading:qsTr("Suggest track ideas")
    property bool busy:false
    property int token:0
    property var proposed:null
    property string issue:""
    readonly property var account:accounts.state("openrouter")
    readonly property bool connected:!!account.configured
    function show(){
        proposed=null
        issue=""
        accounts.check("openrouter")
        open()
    }
    onAboutToHide:{
        if(busy)backend.request({op:"stopLocal",token:token})
        busy=false
        token=0
    }
    confirmIcon:proposed?"check":connected?"wand-sparkles":"key-round"
    confirmText:busy?qsTr("Working…"):proposed?qsTr("Use ideas"):connected?qsTr("Send to OpenRouter"):qsTr("Add API key")
    cancelText:busy?qsTr("Stop"):qsTr("Cancel")
    canAccept:!busy&&!account.busy
    onAccepted:{
        if(proposed){
            djDialog.ideas=ui.clone(proposed.plan.brief.ideas)
            close()
            return
        }
        if(!connected){settingsDialog.show(3);return}
        busy=true;issue=""
        token=++win.operation
        backend.request({op:"local",token:token,task:{kind:"setWriter",model:assistDialog.writer,
            allow_cloud:true,brief:djDialog.brief}})
    }
    Connections {
        target:backend
        function onFailed(message){dialog.busy=false}
        function onEventReceived(e){
            if(dialog.visible&&dialog.busy&&e.event==="localResult"&&e.token===dialog.token){
                dialog.busy=false
                if(e.error)dialog.issue=e.error
                else dialog.proposed=e.value
            }
        }
    }
    RowLayout {
        Layout.fillWidth:true
        Glyph {name:"wand-sparkles";tint:ui.pink;edge:ui.px(19)}
        Txt {text:"OpenRouter";font.weight:Font.DemiBold;Layout.fillWidth:true}
        Btn {
            objectName:"setWriterModel"
            enabled:!dialog.busy&&!dialog.proposed
            kind:"outline";arrow:true;Layout.maximumWidth:dialog.width*0.58
            text:assistDialog.writer;onClicked:routerPicker.show()
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.soft
        text:dialog.proposed?qsTr("Review the new names and arrangements. Applying them keeps your timing and replaces any track edits."):
            qsTr("OpenRouter will receive your musical direction, section notes, genre, tempo, length and track counts. One text request may incur charges. No audio is shared.")
    }
    ListView {
        visible:!!dialog.proposed
        Layout.fillWidth:true;Layout.preferredHeight:Math.min(win.height*0.42,ui.px(344))
        model:dialog.proposed?.plan.brief.ideas||[]
        clip:true
        boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ScrollBar{}
        spacing:ui.px(13)
        delegate:ColumnLayout {
            required property var modelData
            required property int index
            width:ListView.view.width-ui.px(12);spacing:ui.px(3)
            Txt {Layout.fillWidth:true;font.weight:Font.DemiBold;text:(index+1)+"   "+modelData.title}
            Txt {Layout.fillWidth:true;font.pixelSize:ui.sm;wrapMode:Text.Wrap;color:ui.soft;text:modelData.arrangement}
        }
    }
    Txt {
        visible:!!text;color:ui.danger;Layout.fillWidth:true;wrapMode:Text.Wrap
        text:dialog.issue
    }
    Btn {
        visible:!dialog.busy
        symbol:"chart-column";text:qsTr("API usage")
        onClicked:usageDialog.show()
    }
}
