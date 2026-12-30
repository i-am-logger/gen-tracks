pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"modelBatchDialog"
    heading:qsTr("Compare models")
    targetWidth:ui.px(575)
    property var extraModels:[]
    property int takes:1
    readonly property int total:takes*(extraModels.length+1)
    readonly property var ordered: [compose.modelId].concat(win.models.map(m=>m.id).filter(id=>id!==compose.modelId))
    function supported(id) {
        const m=win.models.find(model=>model.id===id)
        return !!m&&m.ready&&(compose.instrumental||!ui.stableAudio(id))&&(!compose.reference||ui.supportsReference(m))&&compose.seconds<=(m.max||600)
    }
    function show() {
        const other=ordered.find(id=>id!==compose.modelId&&supported(id))
        extraModels=other?[other]:[]
        takes=compose.count
        open()
    }
    canAccept:!!compose.prompt.trim()&&supported(compose.modelId)&&extraModels.length>0
              &&extraModels.every(id=>supported(id))&&total<=100&&!compose.submitting
    confirmText:qsTr("Generate %Ln tracks","",total)
    confirmIcon:"sparkles"
    onAccepted:{
        if(!canAccept)return
        compose.submit(takes,extraModels)
    }
    Connections {
        target:backend
        function onEventReceived(e){if(e.event==="enqueued")dialog.close()}
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.soft
        text:qsTr("Each model gets the same prompt and seeds. Tracks render one at a time, grouped by model.")
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;maximumLineCount:2;color:ui.muted
        text:compose.prompt.trim()
    }
    Repeater {
        model:dialog.ordered
        delegate:RowLayout {
            id:row
            required property string modelData
            required property int index
            readonly property bool usable:dialog.supported(modelData)
            readonly property var tuning:index===0?compose.modelSettings:backend.status.options?backend.status.options.tuning[modelData]:null
            Layout.fillWidth:true;spacing:ui.px(12)
            Glyph{name:ui.modelIcon(row.modelData);tint:ui.modelColor(row.modelData);edge:ui.px(22)}
            ColumnLayout {
                Layout.fillWidth:true;spacing:3
                Txt{Layout.fillWidth:true;text:ui.model(row.modelData);font.weight:Font.DemiBold}
                Txt{
                    Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted
                    text:!row.usable&&compose.reference?qsTr("Remove the reference to use this model")
                        :!compose.instrumental&&ui.stableAudio(row.modelData)?qsTr("Switch to Instrumental to use this model")
                        :!row.usable&&(ui.miniMax(row.modelData)||ui.stableAudio(row.modelData))?qsTr("Choose 5 minutes or less")
                        :!row.usable?qsTr("Files missing · Check settings"):row.tuning?
                        qsTr("%1 steps").arg(row.tuning.steps)+"  ·  "+row.tuning.sampler:""
                }
            }
            Txt{visible:row.index===0;text:qsTr("Studio model");color:ui.active;font.pixelSize:ui.sm}
            Flip{
                objectName:"addModel"+row.modelData
                enabled:row.usable&&row.index!==0
                on:row.index===0||dialog.extraModels.includes(row.modelData)
                Accessible.name:ui.model(row.modelData)
                onToggledTo:b=>dialog.extraModels=b?dialog.extraModels.concat([row.modelData]):dialog.extraModels.filter(id=>id!==row.modelData)
            }
        }
    }
    Divider{Layout.fillWidth:true}
    RowLayout {
        Layout.fillWidth:true
        Txt{Layout.fillWidth:true;text:qsTr("Takes per model");font.weight:Font.DemiBold}
        StepBox {
            objectName:"modelCount"
            label:qsTr("Takes per model")
            value:dialog.takes
            onEdited:n=>dialog.takes=n
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm
        color:dialog.canAccept?ui.muted:ui.orange
        text:dialog.total>100?qsTr("Reduce the batch to 100 tracks or fewer."):
            !dialog.extraModels.length?qsTr("Select at least one other compatible model."):
            qsTr("Additional models use their saved settings. You can compare the results in Versions.")
    }
}
