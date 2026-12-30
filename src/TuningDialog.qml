import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"tuningDialog"
    targetWidth:ui.px(540)
    heading:qsTr("Model settings")
    property string modelId:"flash"
    property var tuning:({})
    readonly property bool flash:modelId==="flash"
    readonly property bool miniMax:ui.miniMax(modelId)
    readonly property bool stableAudio:ui.stableAudio(modelId)
    readonly property bool turbo:modelId.endsWith("turbo")
    property bool saveDefault:true
    property bool section:false
    property bool setMode:false
    function forSet(id,settings) {
        section=false
        setMode=true
        modelId=id
        tuning=ui.clone(settings||backend.status.options.tuning[id])
        saveDefault=false
        open()
    }
    function forSection(id,settings) {
        setMode=false
        section=true
        modelId=id
        tuning=Object.assign({},settings,{thinking:false})
        saveDefault=false
        open()
    }
    function show(id) {
        setMode=false
        if(!id&&!compose.usable){settingsDialog.show(1);return}
        if(!id&&compose.cloud){detailsDialog.show();return}
        section=false
        modelId=id||compose.modelId
        let stored=backend.status.options
        if(!stored)return
        const custom=compose.modelId===modelId && compose.overrideOptions
        tuning=ui.clone(custom||stored.tuning[modelId])
        saveDefault=!custom
        open()
    }
    function setOption(key,v) {const copy=Object.assign({},tuning);copy[key]=v;tuning=copy}
    extraText:qsTr("Reset")
    extraIcon:"rotate-ccw"
    confirmText:saveDefault?qsTr("Save settings"):qsTr("Apply")
    onExtra:tuning=ui.clone(backend.status.options.defaults[modelId])
    onAccepted:{
        if(setMode){djDialog.tuning=ui.clone(tuning);close()}
        else if(section){changeDialog.optionsOverride=ui.clone(tuning);close()}
        else if(saveDefault)backend.request({op:"tuning",model:modelId,settings:tuning})
        else {compose.overrideOptions=ui.clone(tuning);close()}
    }
    RowLayout {
        Layout.fillWidth:true;spacing:12
        Rectangle {
            implicitWidth:43;implicitHeight:43;radius:ui.radius;color:ui.alpha(ui.modelColor(dialog.modelId),0.12)
            Glyph {anchors.centerIn:parent;name:ui.modelIcon(dialog.modelId);tint:ui.modelColor(dialog.modelId);edge:22}
        }
        ColumnLayout {
            Layout.fillWidth:true;spacing:4
            Txt {Layout.fillWidth:true;text:(win.localCatalog.find(m=>m.id===dialog.modelId)||{}).name||"";font.pixelSize:ui.px(16);font.weight:Font.DemiBold}
            Txt {
                Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm;wrapMode:Text.Wrap
                text:qsTr("Changes apply to future renders. Queued tracks keep their settings.")
            }
        }
    }
    Divider {Layout.fillWidth:true}
    RowLayout {
        Layout.fillWidth:true
        Txt {Layout.fillWidth:true;text:qsTr("Inference steps")}
        StepBox {
            objectName:"steps"
            label:qsTr("Inference steps");value:dialog.tuning.steps||1
            low:dialog.modelId==="minimax-gguf"?2:1;high:dialog.flash||dialog.miniMax||dialog.stableAudio?100:dialog.turbo?20:200
            onEdited:n=>dialog.setOption("steps",n)
        }
    }
    RowLayout {
        Layout.fillWidth:true;visible:!dialog.turbo&&!dialog.stableAudio
        Txt {Layout.fillWidth:true;text:qsTr("Prompt guidance")}
        StepBox {
            objectName:"guidance";label:qsTr("Prompt guidance")
            decimals:1;step:dialog.miniMax?1:5;low:10;high:dialog.miniMax?50:dialog.flash?200:150;value:Math.round((dialog.tuning.guidance||1)*10)
            onEdited:n=>dialog.setOption("guidance",n/10)
        }
    }
    RowLayout {
        Layout.fillWidth:true;visible:dialog.miniMax
        Txt {Layout.fillWidth:true;text:qsTr("Language model guidance")}
        StepBox {
            objectName:"lmGuidance";label:qsTr("Language model guidance")
            decimals:1;step:1;low:10;high:50;value:Math.round((dialog.tuning.lm_guidance||1.7)*10)
            onEdited:n=>dialog.setOption("lm_guidance",n/10)
        }
    }
    RowLayout {
        Layout.fillWidth:true;visible:dialog.miniMax
        Txt {Layout.fillWidth:true;text:"Top K"}
        StepBox {
            objectName:"minimaxTopK";label:"Top K";low:1;high:100;value:dialog.tuning.top_k||50
            onEdited:n=>dialog.setOption("top_k",n)
        }
    }
    RowLayout {
        Layout.fillWidth:true;visible:!dialog.flash&&!dialog.miniMax&&!dialog.stableAudio
        Txt {Layout.fillWidth:true;text:qsTr("Timestep shift")}
        StepBox {
            objectName:"shift";label:qsTr("Timestep shift")
            decimals:1;step:1;low:10;high:50;value:Math.round((dialog.tuning.shift||1)*10)
            onEdited:n=>dialog.setOption("shift",n/10)
        }
    }
    RowLayout {
        Layout.fillWidth:true
        visible:!dialog.miniMax&&!dialog.stableAudio
        Txt {Layout.fillWidth:true;text:dialog.flash?qsTr("Sampler"):qsTr("Diffusion method")}
        Pick {
            objectName:"sampler"
            value:dialog.tuning.sampler
            items:dialog.flash?[{key:"midpoint",label:"Midpoint"},{key:"euler",label:"Euler"},{key:"ab3",label:"AB3"}]:[{key:"ode",label:"ODE"},{key:"sde",label:"SDE"}]
            onSelected:k=>dialog.setOption("sampler",k)
        }
    }
    RowLayout {
        Layout.fillWidth:true
        visible:!dialog.miniMax&&!dialog.stableAudio
        Txt {Layout.fillWidth:true;text:qsTr("Time signature")}
        Pick {
            value:dialog.tuning.meter||""
            items:[{key:"",label:qsTr("Auto")},{key:"2",label:"2/4"},{key:"3",label:"3/4"},{key:"4",label:"4/4"},{key:"6",label:"6/8"}]
            onSelected:k=>dialog.setOption("meter",k)
        }
    }
    Flip {
        objectName:"thinking"
        visible:!dialog.flash&&!dialog.miniMax&&!dialog.stableAudio&&!dialog.section;Layout.fillWidth:true
        text:qsTr("Plan with the language model")
        on:!!dialog.tuning.thinking
        onToggledTo:b=>dialog.setOption("thinking",b)
    }
    GridLayout {
        columns:3;columnSpacing:14;rowSpacing:8
        Layout.fillWidth:true
        visible:!dialog.miniMax&&!dialog.stableAudio&&(dialog.flash||!!dialog.tuning.thinking)
        Tagline{text:qsTr("Temperature")}
        Tagline{text:"Top P"}
        Tagline{text:"Top K"}
        StepBox {
            Layout.fillWidth:true
            objectName:"temperature";label:qsTr("Temperature")
            decimals:2;step:5;low:5;high:200;value:Math.round((dialog.tuning.temperature||1)*100)
            onEdited:n=>dialog.setOption("temperature",n/100)
        }
        StepBox {
            Layout.fillWidth:true
            objectName:"topP";label:"Top P"
            decimals:2;step:1;low:1;high:100;value:Math.round((dialog.tuning.top_p||1)*100)
            onEdited:n=>dialog.setOption("top_p",n/100)
        }
        StepBox {
            Layout.fillWidth:true
            objectName:"topK";label:"Top K"
            step:1;low:dialog.flash?1:0;high:1000;value:dialog.tuning.top_k||0
            onEdited:n=>dialog.setOption("top_k",n)
        }
    }
    Flip {
        objectName:"fillDuration"
        visible:dialog.miniMax
        Layout.fillWidth:true;text:qsTr("Fill requested duration")
        on:!!dialog.tuning.fill_duration
        onToggledTo:b=>dialog.setOption("fill_duration",b)
    }
    Txt {
        Layout.fillWidth:true;visible:dialog.miniMax
        text:qsTr("Applies to instrumentals. Turn off to let the model choose an earlier ending.")
        wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
    }
    Flip {
        visible:dialog.flash
        Layout.fillWidth:true;text:qsTr("Render audio while composing")
        on:!!dialog.tuning.streaming
        onToggledTo:b=>dialog.setOption("streaming",b)
    }
    Flip {
        visible:!dialog.flash
        Layout.fillWidth:true;text:qsTr("Normalize audio level")
        on:!!dialog.tuning.normalize
        onToggledTo:b=>dialog.setOption("normalize",b)
    }
    Divider {Layout.fillWidth:true}
    Flip {
        objectName:"saveTuning"
        visible:!dialog.section&&!dialog.setMode&&dialog.modelId===compose.modelId
        Layout.fillWidth:true;text:qsTr("Remember for this model")
        on:dialog.saveDefault
        onToggledTo:b=>dialog.saveDefault=b
    }
}
