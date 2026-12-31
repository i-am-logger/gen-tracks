pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: panel
    required property bool pathChanged
    property string ggufBackend:"auto"
    property string gpuKey:""
    readonly property bool deviceChanged:ggufBackend!==(backend.status.config?.gguf_backend||"auto")
        ||gpuKey!==(backend.status.config?.gguf_gpu||"")
    property string reviewId:""
    property string reviewReason:""
    readonly property var gpuChoices:(backend.status.gpuDevices||[]).map(d=>({
        key:"gpu:"+(d.pci||d.id),label:d.id+" · "+d.name+" · "+(d.shared?qsTr("Shared memory"):qsTr("Dedicated memory")),
        sub:panel.budget(d)
    }))
    readonly property var builtIn:modelFilter.entries.filter(m=>m.bundled||m.id==="minimax-gguf")
    readonly property string focusId:reviewId||(images?win.artPrefs.model:musicTarget.modelId)||""
    readonly property var focusModel:modelFilter.entries.find(m=>m.id===focusId)
    readonly property var device:builtIn.find(m=>m.id===focusId)?.device
    readonly property string warning:focusModel?.deviceError||focusModel?.device?.fallback||(reviewId?reviewReason:"")
    property bool artwork:false
    readonly property bool images:artwork&&win.artModels.length>0
    readonly property var musicTarget:referenceDialog.visible?referenceDialog:changeDialog.visible?changeDialog:djDialog.visible?djDialog:compose
    readonly property bool needsReference:referenceDialog.visible||(musicTarget===compose&&!!compose.reference)
    readonly property var info:win.installProgress
    readonly property var progress:info.total?Math.min(1,info.received/info.total):0
    // Keep compatible options together even when browsing the full list.
    readonly property var ordered:win.localCatalog.slice().sort((a,b)=>
        Number(a.compatible===false)-Number(b.compatible===false)
        ||Number(!ui.miniMax(a.id))-Number(!ui.miniMax(b.id))
        ||Number(!!a.requires?.length)-Number(!!b.requires?.length))
    spacing:ui.px(3)

    function resetFilter(search) {reviewId="";modelFilter.reset("compatible",search)}
    function reviewDevice(id,reason) {
        reviewId=id
        reviewReason=reason
        modelFilter.reset("all")
    }
    function budget(d) {
        const required=focusModel?.minimumVram
        const free=d.free===undefined?"":ui.gpuFreeText({free:Math.floor(d.free/1048576)})
        if(!required||!free)return free
        return free+" · "+qsTr("%1 MiB required for %2").arg(required/1048576).arg(focusModel.name)
    }
    onArtworkChanged:reviewId=""
    function currentStage() {
        if(win.cancelingInstall)return qsTr("Stopping…")
        switch(info.stage) {
        case "runtime":return qsTr("Downloading runtime")
        case "dependencies":return qsTr("Installing dependencies")
        case "build":return qsTr("Building the local runner")
        case "copy":return qsTr("Copying verified files")
        case "weights":return qsTr("Downloading weights")
        case "verify":return qsTr("Verifying files")
        default:return qsTr("Checking installation")
        }
    }

    component ModelTab:Btn {
        Layout.fillWidth:true
        Layout.maximumWidth:implicitWidth
        pad:Math.min(13,ui.px(panel.width<ui.px(540)?6:13))
        textSize:ui.sm
        hint:text
    }
    RowLayout {
        Layout.fillWidth:true;Layout.topMargin:ui.px(4)
        spacing:ui.px(6)
        ModelTab {
            objectName:"musicModels";symbol:"audio-lines";text:qsTr("Music models")
            active:!panel.images;onClicked:panel.artwork=false
        }
        ModelTab {
            objectName:"speechModels";symbol:"mic";text:qsTr("Speech engines")
            enabled:!panel.pathChanged;onClicked:podcast.engines()
        }
        ModelTab {
            objectName:"artworkModels";symbol:"image";text:qsTr("Artwork models")
            active:panel.images;visible:win.artModels.length>0
            onClicked:panel.artwork=true
        }
        Item {Layout.fillWidth:true}
        Txt {
            font.pixelSize:ui.sm;color:ui.muted
            text:qsTr("%1 active").arg(panel.images?win.artModels.filter(m=>m.enabled).length:win.modelCount)
        }
    }
    ModelFilter {
        id:modelFilter
        prefix:"model"
        Layout.fillWidth:true;Layout.topMargin:ui.px(4);Layout.bottomMargin:ui.px(3)
        entries:panel.images?win.artModels:changeDialog.visible?panel.ordered.filter(m=>ui.supportsSection(m)):panel.ordered
        installing:win.installingId
    }
    RowLayout {
        visible:panel.builtIn.length>0
        Layout.fillWidth:true;Layout.leftMargin:ui.px(3)
        Txt {
            font.pixelSize:ui.sm;color:ui.soft
            text:qsTr("Built-in engines")
        }
        Txt {
            Layout.fillWidth:true;elide:Text.ElideRight
            font.pixelSize:ui.sm;color:panel.deviceChanged?ui.orange:ui.muted
            objectName:"selectedModelGpu"
            text:panel.deviceChanged?qsTr("Save to check this device."):panel.device?.name||""
        }
        Pick {
            objectName:"ggufBackend"
            enabled:!win.installingId&&!panel.builtIn.some(m=>m.id===win.running?.recipe.model)
            Accessible.name:qsTr("Device for built-in engines")
            Layout.maximumWidth:Math.min(panel.width*0.48,ui.px(345))
            menuWidth:ui.px(530)
            items:[{key:"auto",label:qsTr("Automatic"),sub:qsTr("Dedicated GPU, then integrated GPU, then CPU")}]
                .concat(panel.gpuChoices,[{key:"vulkan",label:"Vulkan",disabled:!panel.gpuChoices.length,
                    sub:panel.gpuChoices.length?qsTr("Choose an available GPU automatically"):qsTr("Not detected")},
                    {key:"cpu",label:"CPU",sub:panel.focusModel?.minimumRam?
                        qsTr("%1 GiB of available RAM required").arg(panel.focusModel.minimumRam/1073741824):""}])
            value:panel.ggufBackend==="vulkan"&&panel.gpuKey?"gpu:"+panel.gpuKey:panel.ggufBackend
            placeholder:qsTr("GPU unavailable")
            hint:text
            onSelected:key=>{
                panel.reviewReason=""
                panel.gpuKey=key.startsWith("gpu:")?key.slice(4):""
                panel.ggufBackend=panel.gpuKey?"vulkan":key
            }
            textSize:ui.sm;pad:8
        }
    }
    Txt {
        visible:!!backend.status.deviceOverrides?.length&&panel.builtIn.length>0
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
        font.pixelSize:ui.sm;color:ui.orange
        text:qsTr("Environment settings take priority over saved choices (%1).").arg((backend.status.deviceOverrides||[]).join(", "))
    }
    Rectangle {
        objectName:"deviceNotice"
        Layout.fillWidth:true
        visible:!!panel.focusModel&&!panel.deviceChanged&&(!!panel.warning||!!panel.reviewId)
        color:ui.alpha(panel.warning?ui.orange:ui.active,0.09)
        implicitHeight:noticeBody.implicitHeight+ui.px(20)
        radius:ui.radius
        RowLayout {
            id:noticeBody
            anchors.fill:parent;anchors.margins:ui.px(10)
            ColumnLayout {
                Layout.fillWidth:true;spacing:ui.px(4)
                Txt {
                    objectName:"deviceNoticeTitle"
                    Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
                    color:panel.warning?ui.orange:ui.active;font.weight:Font.DemiBold
                    text:panel.focusModel?.deviceError?qsTr("%1 cannot start on this device").arg(panel.focusModel.name):
                        panel.focusModel?.device?qsTr("%1 on %2").arg(panel.focusModel.name).arg(ui.deviceName(panel.focusModel.device)):""
                }
                Txt {
                    objectName:"deviceNoticeReason"
                    visible:!!text;Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
                    font.pixelSize:ui.sm;color:ui.soft;text:panel.warning
                }
            }
            Btn {
                symbol:"refresh-cw";hint:qsTr("Rescan devices");kind:"plain"
                onClicked:{panel.reviewReason="";backend.request({op:"scanModels"})}
            }
        }
    }
    Repeater {
        model:panel.reviewId?modelFilter.results.slice().sort((a,b)=>Number(b.id===panel.reviewId)-Number(a.id===panel.reviewId)):modelFilter.results
        delegate: ModelRow {}
    }
    Divider {Layout.fillWidth:true; Layout.topMargin:ui.px(7);visible:panel.images}
    Flip {
        objectName:"automaticArtwork"
        Layout.fillWidth:true;Layout.topMargin:ui.px(5)
        visible:panel.images
        on:!!win.artPrefs.automatic
        enabled:!panel.pathChanged && (on||ui.usableLocal(win.defaultArt))
        text:qsTr("Generate covers for new tracks")
        onToggledTo:b=>win.configureArt(win.artPrefs.model,b)
    }
    Txt {
        visible:panel.images;Layout.fillWidth:true;wrapMode:Text.Wrap
        font.pixelSize:ui.sm;color:ui.muted;elide:Text.ElideNone
        text:qsTr("After music finishes, %1 draws one cover per new track. You can also generate covers manually.").arg(ui.model(win.artPrefs.model))
    }
    component ModelRow:Rectangle {
            id:row
            required property var modelData
            readonly property string key:modelData.id
            readonly property bool gguf:!!modelData.bundled||key==="minimax-gguf"
            readonly property bool pending:panel.pathChanged||(gguf&&panel.deviceChanged)
            readonly property bool art:!!modelData.artwork
            readonly property bool active:ui.usableLocal(modelData)
            readonly property bool working:win.installingId===key
            readonly property bool current:art?win.artPrefs.model===key:active&&panel.musicTarget.modelId===key
            readonly property color tone:ui.modelColor(key)
            Layout.fillWidth:true
            implicitHeight:ui.px(55)
            radius:ui.radius
            color:current||working?ui.alpha(tone,ui.light?0.065:0.09):hover.hovered?ui.hover:"transparent"
            HoverHandler {id:hover}
            RowLayout {
                anchors.fill:parent;anchors.leftMargin:ui.px(9);anchors.rightMargin:ui.px(9)
                spacing:ui.px(10)
                Rectangle {
                    implicitWidth:ui.px(35);implicitHeight:implicitWidth;radius:Math.min(ui.radius,ui.px(10))
                    color:ui.alpha(row.tone,0.13)
                    Glyph {anchors.centerIn:parent;name:ui.modelIcon(row.key);tint:row.tone;edge:ui.px(19)}
                }
                ColumnLayout {
                    Layout.fillWidth:true;spacing:ui.px(3)
                    Txt {Layout.fillWidth:true;text:row.modelData.name;font.weight:Font.DemiBold}
                    Txt {
                        Layout.fillWidth:true; font.pixelSize:ui.sm;color:row.working?ui.active:row.modelData.compatible===false?ui.orange:ui.muted
                        text:row.working?panel.currentStage():row.gguf&&panel.deviceChanged?qsTr("Save to check this device."):win.warm.model===row.key?
                            (win.warm.state==="ready"?qsTr("Ready for the next take"):qsTr("Starting…")):
                            win.running?.recipe.model===row.key?ui.stage(win.running.stage):ui.modelDescription(row.modelData,!row.gguf&&modelFilter.target!=="compatible")
                    }
                }
                Txt {visible:row.art&&row.current; text:qsTr("Default");font.pixelSize:ui.sm;color:ui.active}
                Glyph {visible:row.current&&!row.art;name:"circle-check";edge:ui.px(17);tint:row.tone;Layout.rightMargin:ui.px(9)}
                Btn {
                    objectName:"use"+row.key
                    visible:row.active&&!row.current&&(row.art||!panel.needsReference||ui.supportsReference(row.modelData))
                    readonly property bool needsInstrumental:panel.musicTarget===compose&&!compose.instrumental&&ui.stableAudio(row.key)
                    text:row.art?qsTr("Make default"):qsTr("Use");textSize:ui.sm;pad:8
                    hint:needsInstrumental?qsTr("Switch to Instrumental to use this model"):row.art?qsTr("Default artwork model"):qsTr("Use model")
                    enabled:!row.pending&&!needsInstrumental
                    onClicked:if(row.art)win.configureArt(row.key,!!win.artPrefs.automatic);else win.useLocal(row.key)
                }
                Btn {
                    visible:row.modelData.ready&&!row.art;objectName:"tune"+row.key
                    symbol:"sliders-horizontal";hint:qsTr("Model settings")
                    onClicked:tuningDialog.show(row.key)
                }
                Btn {
                    objectName:"controls"+row.key
                    visible:!row.art&&row.active
                    enabled:!row.pending
                    symbol:"activity";active:win.warm.model===row.key||win.running?.recipe.model===row.key
                    hint:qsTr("Start, stop or restart %1").arg(row.modelData.name)
                    onClicked:modelControls.show(row.key)
                }
                Flip {
                    objectName:"enable"+row.key
                    visible:row.modelData.ready;enabled:!row.pending&&(row.active||!row.modelData.deviceError)
                    Accessible.name:row.modelData.name
                    on:row.active
                    onToggledTo:b=>backend.request({op:"setModelEnabled",model:row.key,enabled:b})
                }
                Btn {
                    objectName:"install"+row.key
                    visible:!row.modelData.ready&&!row.working
                    symbol:"download";kind:"outline";textSize:ui.sm;iconSize:ui.px(15)
                    text:row.modelData.repair?qsTr("Repair"):row.modelData.partial?qsTr("Resume"):row.modelData.downloadBytes?ui.modelSize(row.modelData.downloadBytes):qsTr("Set up")
                    hint:row.gguf&&row.modelData.downloadBytes?qsTr("Download %1").arg(row.modelData.name):qsTr("Set up %1").arg(row.modelData.name)
                    Accessible.name:hint
                    enabled:!win.installingId&&!row.pending
                    onClicked:modelInstallDialog.show(row.modelData)
                }
                Txt {
                    visible:row.working&&!!panel.info.total; font.pixelSize:ui.sm
                    text:Math.floor(100*panel.progress)+"%";color:ui.active
                }
                Btn {
                    objectName:"stop"+row.key;visible:row.working
                    symbol:"square";hint:qsTr("Cancel setup");kind:"outline"
                    enabled:!win.cancelingInstall
                    onClicked:{win.cancelingInstall=true;backend.request({op:"cancelInstall"})}
                }
            }
            Rectangle {
                anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right
                anchors.leftMargin:ui.px(7);anchors.rightMargin:ui.px(7)
                height:ui.px(3);color:ui.line;radius:height;clip:true
                visible:row.working
                Rectangle {
                    height:parent.height;radius:height;color:row.tone
                    width:parent.width*(panel.info.total?panel.progress:0.32)
                    x:panel.info.total?0:(parent.width-width)*sweep
                    property real sweep:0.5
                    SequentialAnimation on sweep {
                        running:row.working&&!panel.info.total&&win.motion;loops:Animation.Infinite
                        NumberAnimation {from:0;to:1;duration:900;easing.type:Easing.InOutQuad}
                        NumberAnimation {from:1;to:0;duration:900;easing.type:Easing.InOutQuad}
                    }
                }
            }
    }
    Txt {
        visible:!!win.installingId;Layout.fillWidth:true;wrapMode:Text.Wrap
        font.pixelSize:ui.sm;color:ui.soft
        text:panel.info.total?ui.modelSize(panel.info.received)+" / "+ui.modelSize(panel.info.total)+"  ·  "+panel.info.detail:
            panel.info.detail||qsTr("Checking installation")
    }
    RowLayout {
        Layout.fillWidth:true;visible:!!win.installIssue.id
        Glyph {name:"circle-alert";edge:ui.px(17);tint:ui.orange}
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
            font.pixelSize:ui.sm;color:ui.orange
            text:win.installIssue.message||""
        }
        Btn {symbol:"x";hint:qsTr("Close");onClicked:win.installIssue={}}
    }
    Txt {
        visible:!win.installingId&&!win.installIssue.id;Layout.fillWidth:true
        wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.muted;Layout.topMargin:ui.px(5)
        text:panel.images?qsTr("Turning off an artwork model cancels its pending covers. Your files and music stay in place."):
            qsTr("Turning a model off keeps its files, tracks and queued jobs.")
    }
}
