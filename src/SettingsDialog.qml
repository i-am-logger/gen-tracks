pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"settingsDialog"
    targetWidth:ui.px(610)
    heading:qsTr("Settings")
    property bool rounded:false
    function show() {
        rounded=win.rounded
        const cfg=backend.status.config
        if(!cfg)return
        modelsRoot.text=cfg.models
        musicRoot.text=cfg.music
        open()
    }
    confirmText:qsTr("Save")
    canAccept:!!modelsRoot.text.trim() && !!musicRoot.text.trim()
    onAccepted:backend.request({op:"settings",config:{models:modelsRoot.text.trim(),music:musicRoot.text.trim()}})
    extraText:qsTr("Rescan audio")
    extraIcon:"refresh-cw"
    onExtra:{backend.request({op:"discover"});close()}
    Connections {
        target:backend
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
    Flip {
        Layout.fillWidth:true;objectName:"roundControls"
        text:qsTr("Use rounded studio controls")
        on:dialog.rounded;onToggledTo:b=>dialog.rounded=b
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
        Btn {text:qsTr("Import folder");symbol:"folder-input";kind:"outline";onClicked:{dialog.close();backend.pickFolder("import","")}}
        Btn {text:qsTr("Library data");symbol:"database";kind:"outline";onClicked:backend.openFolder(backend.status.storage)}
        Item {Layout.fillWidth:true}
        Btn {symbol:"keyboard";hint:qsTr("Keyboard shortcuts");onClicked:help.open()}
    }
}
