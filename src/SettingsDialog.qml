pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"settingsDialog"
    targetWidth:ui.px(610)
    heading:qsTr("Settings")
    property bool automaticBackups:true
    property bool notifications:false
    property bool backingUp:false
    property string backupPath:""
    property int pane:0
    property string importResult:""
    readonly property bool modelPathChanged: modelsRoot.text.trim()!==backend.status.config?.models
    function show(page=0) {
        pane=page
        importResult=""
        const cfg=backend.status.config
        if(!cfg)return
        automaticBackups=cfg.automatic_backups!==false
        notifications=!!cfg.notifications
        modelsRoot.text=cfg.models
        musicRoot.text=cfg.music
        open()
    }
    readonly property bool changed:modelPathChanged || musicRoot.text.trim()!==backend.status.config?.music ||
        automaticBackups!==(backend.status.config?.automatic_backups!==false) || notifications!==!!backend.status.config?.notifications
    function saveOptions(){
        if(!changed && pane===3){close();return}
        backend.request({op:"settings",config:{models:modelsRoot.text.trim(),music:musicRoot.text.trim(),automatic_backups:automaticBackups,notifications:notifications}})
    }
    onClosed:cloudPane.clearInputs()
    confirmText:cloudPane.hasInput?qsTr("Save keys"):pane===3&&!changed?qsTr("Done"):qsTr("Save")
    cancelText:pane===3&&!changed&&!cloudPane.hasInput?"":qsTr("Cancel")
    canAccept:!cloudPane.saving && (!cloudPane.hasInput||!cloudPane.busy) && !!modelsRoot.text.trim() && !!musicRoot.text.trim()
    onAccepted:{if(cloudPane.hasInput)cloudPane.apply();else saveOptions()}
    extraText:pane===3?qsTr("API usage"):qsTr("Library data")
    extraIcon:pane===3?"chart-column":"database"
    onExtra:{if(pane===3)usageDialog.show();else backend.openFolder(backend.status.storage)}
    Connections {
        target:backend
        function onEventReceived(e){
            if(e.event==="imported"&&dialog.visible){
                dialog.importResult=e.value.added?qsTr("Added %Ln tracks","",e.value.added):qsTr("No new audio files found.")
            }
            if(e.event==="backupComplete"){
                dialog.backupPath=e.path
                dialog.backingUp=false
            }
        }
        function onFailed(message){dialog.backingUp=false}
        function onFolderSelected(kind,path) {
            if(kind==="models")modelsRoot.text=path
            if(kind==="music")musicRoot.text=path
        }
    }
    Rectangle {
        Layout.fillWidth:true
        implicitHeight:ui.px(44);radius:ui.radius;color:ui.base
        RowLayout {
            anchors.fill:parent;anchors.margins:ui.px(4);spacing:ui.px(3)
            Repeater {
                model:[qsTr("General"),qsTr("Models"),qsTr("Backups"),qsTr("Cloud")]
                delegate:Btn {
                    required property int index
                    required property string modelData
                    objectName:"settingsPane"+index
                    Layout.fillWidth:true;Layout.preferredWidth:Math.max(ui.px(104),implicitWidth);Layout.fillHeight:true
                    active:dialog.pane===index
                    Accessible.role:Accessible.PageTab
                    Accessible.checked:active
                    text:modelData
                    pad:5
                    symbol:["settings","layers","database-backup","cloud"][index]
                    onClicked:dialog.pane=index
                }
            }
        }
    }
    CloudSettings {
        id:cloudPane
        Layout.fillWidth:true
        visible:dialog.pane===3
        onVisibleChanged:if(visible)accounts.refresh()
        onSavedAll:dialog.saveOptions()
    }
    ColumnLayout {
        Layout.fillWidth:true;Layout.minimumHeight:ui.px(300)
        visible:dialog.pane===0;spacing:ui.px(13)
        RowLayout {
            Layout.fillWidth:true
            Btn {
                objectName:"appearanceSettings";text:qsTr("Appearance")
                kind:"outline";symbol:"palette";hint:"Ctrl + ."
                onClicked:appearanceDialog.show()
            }
            Txt {
                Layout.fillWidth:true;Layout.leftMargin:6;font.pixelSize:ui.sm;color:ui.muted
                text:qsTr("Accent color, spacing, corners and motion")
            }
        }
        Flip {
            Layout.fillWidth:true;objectName:"notifications"
            enabled:backend.status.canNotify!==false
            text:enabled?qsTr("Notify me when a batch finishes"):qsTr("Install notify-send for desktop notifications")
            on:dialog.notifications;onToggledTo:b=>dialog.notifications=b
        }
        Tagline{text:qsTr("Generated audio")}
        RowLayout {
            Layout.fillWidth:true
            Field {id:musicRoot;objectName:"musicRoot";Layout.fillWidth:true;placeholderText:qsTr("Output folder")}
            Btn {symbol:"folder-open";kind:"outline";hint:qsTr("Choose folder");onClicked:backend.pickFolder("music",musicRoot.text)}
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
            text:qsTr("New tracks are saved as FLAC. Imported files stay in place. Rescan audio checks test_outputs in your saved models folder.")
        }
        RowLayout {
            Layout.fillWidth:true
            Btn {
                text:qsTr("Import folder");symbol:"folder-input";kind:"outline"
                onClicked:backend.pickFolder("import","")
            }
            Btn {
                objectName:"rescan";text:qsTr("Rescan audio");symbol:"refresh-cw";kind:"outline"
                enabled:!dialog.modelPathChanged&&!backend.mediaJobs
                onClicked:{dialog.importResult="";backend.request({op:"discover"})}
            }
            Item{Layout.fillWidth:true}
            Btn {symbol:"keyboard";hint:qsTr("Keyboard shortcuts");onClicked:help.open()}
        }
        Txt {
            Layout.fillWidth:true;visible:!!text;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.active
            text:dialog.modelPathChanged?qsTr("Save the models folder before rescanning."):win.loadMessage||dialog.importResult
        }
        Item{Layout.fillHeight:true}
    }
    ColumnLayout {
        Layout.fillWidth:true;Layout.minimumHeight:ui.px(300)
        visible:dialog.pane===1;spacing:ui.px(8)
        Tagline{text:qsTr("Models folder")}
        RowLayout {
            Layout.fillWidth:true
            Field {id:modelsRoot;objectName:"modelsRoot";Layout.fillWidth:true;placeholderText:qsTr("Models folder")}
            Btn {symbol:"folder-open";kind:"outline";hint:qsTr("Choose folder");onClicked:backend.pickFolder("models",modelsRoot.text)}
        }
        ColumnLayout {
            Layout.fillWidth:true;spacing:2
            Repeater {
                model:win.models
                delegate:ColumnLayout {
                    id:modelRow
                    required property var modelData
                    Layout.fillWidth:true
                    spacing:0
                    RowLayout {
                        Layout.fillWidth:true
                        Glyph {name:ui.modelIcon(modelRow.modelData.id);tint:ui.modelColor(modelRow.modelData.id);edge:17}
                        Txt {Layout.fillWidth:true;Layout.leftMargin:6;text:modelRow.modelData.name;font.weight:Font.Medium}
                        Txt {
                            text:modelRow.modelData.ready?qsTr("Installed"):qsTr("Missing files")
                            color:modelRow.modelData.ready?ui.green:ui.orange;font.pixelSize:ui.sm
                        }
                        Btn {
                            objectName:"tune"+modelRow.modelData.id
                            symbol:"sliders-horizontal";hint:qsTr("Model settings")
                            onClicked:tuningDialog.show(modelRow.modelData.id)
                        }
                    }
                    Txt {
                        visible:!modelRow.modelData.ready;Layout.fillWidth:true;text:modelRow.modelData.reason
                        wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
                    }
                }
            }
        }
        Divider {Layout.fillWidth:true}
        Txt {
            visible:dialog.modelPathChanged
            Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.orange
            text:qsTr("Save to check the new folder. The list shows the current installation.")
        }
        RowLayout {
            Layout.fillWidth:true
            Tagline {text:qsTr("Local tools")}
            Item {Layout.fillWidth:true}
            Repeater {
                model:[{name:"5Hz 0.6B",ready:backend.status.assistant?.small},
                       {name:"5Hz 1.7B",ready:backend.status.assistant?.large},
                       {name:"Demucs",ready:backend.status.stems?.ready}]
                delegate:RowLayout {
                    id:toolRow
                    required property var modelData
                    spacing:5;Layout.leftMargin:6
                    Glyph {name:toolRow.modelData.ready?"check":"x";edge:ui.px(14);tint:toolRow.modelData.ready?ui.green:ui.orange}
                    Txt {text:toolRow.modelData.name;color:ui.soft;font.pixelSize:ui.sm}
                }
            }
        }
        Item{Layout.fillHeight:true}
    }
    ColumnLayout {
        Layout.fillWidth:true;Layout.minimumHeight:ui.px(300)
        visible:dialog.pane===2;spacing:ui.px(13)
        Flip {
            Layout.fillWidth:true;objectName:"automaticBackups"
            text:qsTr("Back up the library daily on launch")
            on:dialog.automaticBackups;onToggledTo:b=>dialog.automaticBackups=b
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
            text:qsTr("Keep seven daily backups of the library and cover art. Audio stays in its original folders. Manual backups are kept until you remove them.")
        }
        RowLayout {
            Layout.fillWidth:true
            Btn {
                objectName:"backup";kind:"outline";symbol:"database-backup"
                enabled:!dialog.backingUp;text:dialog.backingUp?qsTr("Backing up…"):qsTr("Back up now")
                onClicked:{dialog.backingUp=true;backend.request({op:"backup"})}
            }
            Btn {
                visible:!!dialog.backupPath
                text:qsTr("Show in folder");symbol:"folder-open"
                onClicked:backend.showFile(dialog.backupPath)
            }
        }
        Divider {Layout.fillWidth:true}
        Tagline {text:qsTr("Backup folder")}
        RowLayout {
            Layout.fillWidth:true
            Txt {
                text:backend.status.storage?backend.status.storage+"/backups":""
                elide:Text.ElideMiddle;Layout.fillWidth:true;color:ui.soft
            }
            Btn {
                symbol:"folder-open";hint:qsTr("Show in folder")
                enabled:!!dialog.backupPath||!!backend.status.backupFolder
                onClicked:backend.openFolder(backend.status.storage+"/backups")
            }
        }
        Item{Layout.fillHeight:true}
    }
}
