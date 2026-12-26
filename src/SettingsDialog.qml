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
    function show() {
        const cfg=backend.status.config
        if(!cfg)return
        automaticBackups=cfg.automatic_backups!==false
        notifications=!!cfg.notifications
        modelsRoot.text=cfg.models
        musicRoot.text=cfg.music
        open()
    }
    confirmText:qsTr("Save")
    canAccept:!!modelsRoot.text.trim() && !!musicRoot.text.trim()
    onAccepted:backend.request({op:"settings",config:{models:modelsRoot.text.trim(),music:musicRoot.text.trim(),automatic_backups:automaticBackups,notifications:notifications}})
    extraText:qsTr("Rescan audio")
    extraIcon:"refresh-cw"
    onExtra:{backend.request({op:"discover"});close()}
    Connections {
        target:backend
        function onEventReceived(e){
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
    Divider{Layout.fillWidth:true}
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
    RowLayout {
        Layout.fillWidth:true
        Btn {text:qsTr("Import folder");symbol:"folder-input";kind:"outline";onClicked:{dialog.close();backend.pickFolder("import","")}}
        Btn {text:qsTr("Library data");symbol:"database";kind:"outline";onClicked:backend.openFolder(backend.status.storage)}
        Item {Layout.fillWidth:true}
        Btn {symbol:"keyboard";hint:qsTr("Keyboard shortcuts");onClicked:help.open()}
    }
}
