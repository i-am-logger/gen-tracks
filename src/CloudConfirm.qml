pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"cloudConfirm"
    targetWidth:ui.px(508)
    property var recipe:null
    property var submit:null
    property int takes:1
    property int totalSeconds:0
    property bool retry:false
    property bool recovery:false
    property bool allowReference:false
    readonly property var model:accounts.lookup(recipe?.model)||{}
    readonly property var service:accounts.service(model.provider)
    readonly property var connection:accounts.state(model.provider)
    readonly property bool ready:accounts.ready(model.provider)
    readonly property bool reference:!recovery && !!recipe?.reference
    readonly property bool hermes:model.provider==="hermes"
    function show(r,n,again,callback,recover=false,seconds=0) {
        totalSeconds=seconds
        recovery=recover
        recipe=ui.clone(r)
        takes=n
        retry=again
        submit=callback
        allowReference=false
        accounts.check(model.provider)
        open()
    }
    heading:ready?(recovery?qsTr("Retrieve the existing result?"):retry?qsTr("Retry cloud render?"):qsTr("Generate in the cloud?")):qsTr("Connect a provider")
    confirmText:!ready?qsTr("Open settings"):recovery?qsTr("Retrieve result"):retry?qsTr("Retry"):qsTr("Generate")
    confirmIcon:!ready?"key-round":"cloud"
    canAccept:!connection.busy && (!ready||!reference||allowReference)
    onAccepted:{
        if(!canAccept)return
        if(!ready){settingsDialog.show(3);return}
        const action=submit
        submit=null
        close()
        if(action)action()
    }
    onClosed:{submit=null;recipe=null}
    Rectangle {
        Layout.fillWidth:true
        radius:ui.radius
        color:ui.alpha(dialog.service.tint||ui.active,0.09)
        implicitHeight:ui.px(77)
        RowLayout {
            anchors.fill:parent;anchors.margins:ui.px(15);spacing:ui.px(14)
            Glyph{name:dialog.service.symbol||"cloud";tint:dialog.service.tint||ui.active;edge:ui.px(26)}
            ColumnLayout {
                Layout.fillWidth:true;spacing:ui.px(4)
                Txt {Layout.fillWidth:true;text:dialog.model.name||"";font.weight:Font.DemiBold;font.pixelSize:ui.px(16)}
                Txt {
                    Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.soft
                    text:qsTr("%Ln tracks","",dialog.takes)+"  ·  "+(dialog.totalSeconds?
                        qsTr("%1 before mixing").arg(ui.time(dialog.totalSeconds)):qsTr("%1 each").arg(ui.time(dialog.recipe?.seconds||0)))
                }
            }
            ColumnLayout {
                visible:!dialog.recovery && dialog.model.priceCents!=null
                spacing:ui.px(3)
                Txt {
                    objectName:"batchEstimate"
                    Layout.alignment:Qt.AlignRight
                    color:dialog.service.tint||ui.active;font.pixelSize:ui.px(19);font.weight:Font.Bold
                    text:accounts.price((dialog.model.priceCents||0)*dialog.takes)
                }
                Txt {Layout.alignment:Qt.AlignRight;font.pixelSize:ui.sm;color:ui.muted;text:qsTr("Est. USD")}
            }
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.soft
        text:dialog.connection.busy?qsTr("Checking…"):!dialog.ready?
            qsTr("Save your %1 API key in Settings → Cloud to continue.").arg(dialog.service.name||""):
            dialog.recovery?qsTr("Gen Tracks will check the saved request with %1 and download the result. It won’t submit a new song or upload audio.").arg(dialog.service.name||""):
            dialog.hermes?qsTr("Agent DJ on Hermes sends the title, prompt, track details and any lyrics to ACE Music using your subscription."):
            qsTr("%1 receives your prompt, track details and any lyrics.").arg(dialog.service.name||"")
    }
    ColumnLayout {
        visible:dialog.ready&&dialog.reference
        Layout.fillWidth:true;spacing:ui.px(6)
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.orange
            text:qsTr("Google will receive up to 30 seconds of “%1” starting at %2.").arg(dialog.recipe?.reference?.title||"").arg(ui.time(dialog.recipe?.reference?.offset||0))
        }
        Flip {
            objectName:"allowUpload";Layout.fillWidth:true
            text:qsTr("I can share this instrumental clip")
            on:dialog.allowReference
            onToggledTo:v=>dialog.allowReference=v
        }
    }
    Txt {
        visible:dialog.ready&&!dialog.recovery
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.muted
        text:dialog.retry?qsTr("There is no saved result ID. A new request may be billed again. Check your provider history first."):
            qsTr("Tracks run one at a time. Provider charges may apply even if you cancel. Check your provider for final billing.")
    }
    extraText:qsTr("API usage")
    extraIcon:"chart-column"
    onExtra:usageDialog.show()
}
