pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
    id:monitor
    required property var stats
    required property bool reading
    readonly property var workers:stats.workers||[]
    readonly property bool opened:details.opened
    signal refresh()
    spacing:ui.px(9)
    function memory(bytes){
        if(bytes==null)return "—"
        return bytes>=1073741824?(bytes/1073741824).toFixed(1)+" GiB":Math.ceil(bytes/1048576)+" MiB"
    }
    function modelName(id){
        if(id==="htdemucs")return "Hybrid Demucs"
        if(id==="lm-int4")return "LM INT4"
        if(id==="acestep-5Hz-lm-1.7B")return "5Hz 1.7B"
        if(id==="acestep-5Hz-lm-0.6B")return "5Hz 0.6B"
        return ui.model(id)
    }
    function label(worker){
        const name=modelName(worker.model)+(worker.language_model?"  +  "+modelName(worker.language_model):"")
        return name+(worker.device?.backend?"  ·  "+(worker.device.backend==="Vulkan"?worker.device.id:worker.device.backend):"")
    }
    function architecture(worker){
        const kind=worker.architecture
        return ({"qwen3":"Qwen3","qwen3_5":"Qwen3.5"})[kind]||kind||""
    }
    Glyph{
        name:monitor.workers.length?"layers":monitor.stats.workers?"circle-check":"activity"
        tint:monitor.workers.length?ui.active:monitor.stats.workers?ui.green:ui.muted
        edge:ui.px(16)
    }
    ColumnLayout {
        Layout.fillWidth:true;spacing:ui.px(6)
        RowLayout {
            Layout.fillWidth:true;visible:!monitor.workers.length
            Txt {
                id:stateLabel
                objectName:"modelStatus"
                Layout.fillWidth:true;font.pixelSize:ui.sm
                text:monitor.stats.workers?qsTr("Local models idle"):monitor.reading?"…":qsTr("Model status unavailable")
                color:monitor.stats.workers?ui.soft:ui.muted
            }
            Txt {
                objectName:"ramAvailable"
                font.pixelSize:ui.sm;color:ui.muted
                visible:monitor.stats.available!=null
                text:qsTr("%1 RAM available").arg(monitor.memory(monitor.stats.available))
            }
        }
        Repeater {
            model:monitor.workers
            delegate:RowLayout {
                id:worker
                required property var modelData
                required property int index
                Layout.fillWidth:true;spacing:ui.px(12)
                Txt {
                    objectName:"workerName"+worker.index
                    Layout.fillWidth:true;font.pixelSize:ui.sm
                    color:ui.active;font.weight:Font.DemiBold
                    text:monitor.label(worker.modelData)
                }
                Txt {
                    objectName:"workerPid"+worker.index
                    font.pixelSize:ui.sm;color:ui.muted
                    text:"PID "+worker.modelData.pid+(worker.modelData.processes?.length>1?"  +"+(worker.modelData.processes.length-1):"")
                }
                Txt {
                    objectName:"workerUsage"+worker.index
                    font.pixelSize:ui.sm;color:ui.soft
                    text:"RAM  "+monitor.memory(worker.modelData.ram)+(worker.modelData.device?.backend==="CPU"?"":"     VRAM  "+monitor.memory(worker.modelData.vram))
                }
            }
        }
    }
    Btn {
        objectName:"modelMemoryInfo"
        symbol:"info";implicitHeight:ui.px(22);iconSize:ui.px(15)
        hint:qsTr("About model memory")
        onClicked:details.open()
    }
    Modal {
        id:details
        objectName:"modelMemory"
        heading:qsTr("Model memory")
        targetWidth:ui.px(560)
        cancelText:"";confirmText:qsTr("Close")
        extraIcon:"refresh-cw";extraText:qsTr("Refresh")
        onExtra:monitor.refresh()
        onOpened:monitor.refresh()
        onAccepted:close()
        Btn {
            objectName:"memoryControls";symbol:"activity";text:qsTr("Model controls");kind:"outline"
            onClicked:{details.close();modelControls.show()}
        }
        RowLayout {
            Layout.fillWidth:true
            Glyph{
                name:monitor.workers.length?"layers":monitor.stats.workers?"circle-check":"activity"
                tint:monitor.workers.length?ui.active:monitor.stats.workers?ui.green:ui.muted
                edge:ui.px(17)
            }
            Txt {
                objectName:"memorySummary"
                Layout.fillWidth:true;font.weight:Font.DemiBold
                text:monitor.workers.length?qsTr("Active models"):stateLabel.text
            }
            Txt {
                font.pixelSize:ui.sm;color:ui.muted
                visible:monitor.stats.available!=null
                text:qsTr("%1 RAM available").arg(monitor.memory(monitor.stats.available))
            }
        }
        Repeater {
            model:details.visible?monitor.workers:[]
            delegate:Rectangle {
                id:group
                required property var modelData
                required property int index
                Layout.fillWidth:true
                implicitHeight:table.implicitHeight+ui.px(26)
                radius:ui.panel;color:ui.raised;border.color:ui.line
                ColumnLayout {
                    id:table
                    anchors.left:parent.left;anchors.right:parent.right
                    anchors.verticalCenter:parent.verticalCenter
                    anchors.margins:ui.px(14)
                    spacing:ui.px(10)
                    RowLayout {
                        Layout.fillWidth:true
                        Txt {
                            Layout.fillWidth:true;text:monitor.label(group.modelData)
                            color:ui.active;font.weight:Font.DemiBold
                        }
                        Txt {
                            objectName:"workerArchitecture"+group.index
                            visible:!!text
                            font.pixelSize:ui.sm;color:ui.soft
                            text:monitor.architecture(group.modelData)
                        }
                    }
                    Txt {
                        Layout.fillWidth:true;visible:!!text;font.pixelSize:ui.sm;color:ui.soft
                        text:group.modelData.device?.name||""
                    }
                    RowLayout {
                        Layout.fillWidth:true;spacing:ui.px(10)
                        Tagline{Layout.fillWidth:true;text:qsTr("Process")}
                        Tagline{Layout.preferredWidth:ui.px(78);text:"PID"}
                        Tagline{Layout.preferredWidth:ui.px(83);text:"RAM"}
                        Tagline{Layout.preferredWidth:ui.px(83);text:"VRAM"}
                    }
                    Divider{Layout.fillWidth:true}
                    Repeater {
                        model:group.modelData.processes||[]
                        delegate:RowLayout {
                            id:proc
                            required property var modelData
                            Layout.fillWidth:true;spacing:ui.px(10)
                            Txt {
                                Layout.fillWidth:true;text:proc.modelData.name||"—"
                                font.pixelSize:ui.sm
                            }
                            Txt {
                                Layout.preferredWidth:ui.px(78);text:proc.modelData.pid
                                font.pixelSize:ui.sm;color:ui.soft
                            }
                            Txt {
                                Layout.preferredWidth:ui.px(83);text:monitor.memory(proc.modelData.ram)
                                font.pixelSize:ui.sm;color:ui.soft
                            }
                            Txt {
                                objectName:"processVram"+proc.modelData.pid
                                Layout.preferredWidth:ui.px(83);text:monitor.memory(proc.modelData.vram)
                                font.pixelSize:ui.sm;color:ui.soft
                            }
                        }
                    }
                }
            }
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.soft
            text:qsTr("ACE stays loaded for consecutive matching takes. Pause the queue to release it after this take. MiniMax and writing models exit after each request. Idle means no local model process is running for this library.")
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
            text:qsTr("RAM accounts for shared pages. VRAM shows memory reported by the GPU driver for each process. A dash means the reading is unavailable.")
        }
    }
}
