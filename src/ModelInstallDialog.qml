pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"modelInstallDialog"
    property var entry:({})
    readonly property bool miniMax:ui.miniMax(entry.id)
    readonly property bool gguf:entry.id==="minimax-gguf"
    readonly property bool missing:!!entry.requires?.length
    readonly property bool shortOnSpace:entry.spaceFree!==null&&entry.spaceFree!==undefined&&entry.spaceFree<entry.spaceNeeded
    function show(model) { entry=model;open() }
    heading:qsTr("Set up %1").arg(entry.name||"")
    targetWidth:ui.px(520)
    canAccept:!missing&&!shortOnSpace&&!win.installingId
    confirmText:entry.repair?qsTr("Repair and enable"):entry.downloadBytes?qsTr("Download and enable"):qsTr("Set up and enable")
    confirmIcon:"download"
    extraText:qsTr("Model terms")
    extraIcon:"external-link"
    onExtra:Qt.openUrlExternally(entry.source)
    onAccepted:{
        if(!canAccept)return
        backend.request({op:"installModel",model:entry.id})
        close()
    }
    Rectangle {
        Layout.fillWidth:true;implicitHeight:ui.px(74);radius:ui.radius;color:ui.base
        RowLayout {
            anchors.fill:parent;anchors.margins:ui.px(13);spacing:ui.px(14)
            Glyph {edge:ui.px(28);name:ui.modelIcon(dialog.entry.id);tint:ui.modelColor(dialog.entry.id)}
            ColumnLayout {
                Layout.fillWidth:true;spacing:ui.px(4)
                Txt {
                    Layout.fillWidth:true;font.weight:Font.DemiBold
                    text:dialog.entry.downloadBytes?qsTr("%1 of model weights").arg(ui.modelSize(dialog.entry.downloadBytes))
                         :qsTr("Check existing model files")
                }
                Txt {
                    Layout.fillWidth:true;elide:Text.ElideMiddle;text:dialog.entry.path||""
                    font.pixelSize:ui.sm;color:ui.muted
                }
            }
        }
    }
    Txt {
        visible:!!dialog.entry.spaceNeeded
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
        color:dialog.shortOnSpace?ui.orange:ui.soft;font.weight:Font.Medium
        text:qsTr("Allow %1 for setup").arg(ui.modelSize(dialog.entry.spaceNeeded||0))
            +(dialog.entry.spaceFree?("  ·  "+qsTr("%1 free").arg(ui.modelSize(dialog.entry.spaceFree))):"")
    }
    Txt {
        visible:!!dialog.entry.repair
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.soft
        text:qsTr("Setup will check the installation and replace missing or damaged files. Your music stays in place.")
    }
    Txt {
        visible:!!dialog.entry.cachedBytes
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.soft
        text:qsTr("Found %1 on disk. Setup reuses verified files and downloads replacements if needed.").arg(ui.modelSize(dialog.entry.cachedBytes||0))
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.soft
        text:dialog.entry.artwork?(dialog.entry.runtimeBytes?
             qsTr("Setup adds a shared Vulkan engine (%1). Artwork runs locally on Linux x86-64.").arg(ui.modelSize(dialog.entry.runtimeBytes)):
             qsTr("Gen Tracks will reuse the local Vulkan engine. Artwork stays on this computer.")):
            dialog.gguf?qsTr("Gen Tracks will build the CUDA runner for your GPU. The first build can take several minutes. Long tracks can use system memory."):
            qsTr("Gen Tracks will set up a private Python environment for your NVIDIA GPU. New runtimes need additional disk space.")
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.soft
        text:qsTr("Setup downloads code and dependencies, then checks each model file. Your prompts and audio stay on this computer.")
    }
    Txt {
        visible:dialog.miniMax;Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;font.pixelSize:ui.sm;color:ui.muted
        text:"MiniMax-Music3 · MiniMax Music 3 Community License\n"+(dialog.gguf?
             "Serveurperso · Q5_K_M / Q8_0 / Q4_K_M":"neuregex + Comfy-Org · W4A8 / INT8")
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
        visible:dialog.missing;color:ui.orange
        text:qsTr("Install these tools first, then rescan. %1").arg((dialog.entry.requires||[]).join(", "))
    }
}
