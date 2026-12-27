pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    required property var desk
    objectName:"speechEngines"
    heading:qsTr("Speech engines")
    targetWidth:ui.px(630)
    cancelText:""
    confirmText:qsTr("Done")
    extraText:qsTr("Refresh");extraIcon:"refresh-cw"
    onAccepted:close()
    onExtra:backend.request({op:"scanModels"})
    onOpened:if(!desk.busy)backend.request({op:"scanModels"})
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.soft
        text:qsTr("Choose the engines for your hosts. Each one runs locally in its own environment. Setup checks for existing files first.")
    }
    Repeater{
        model:dialog.desk.enginesList
        delegate:Rectangle {
            id:card
            required property var modelData
            required property int index
            Layout.fillWidth:true;implicitHeight:info.implicitHeight+ui.px(28)
            color:ui.input;radius:ui.radius;border.color:ui.line
            RowLayout{
                id:info;anchors.verticalCenter:parent.verticalCenter;anchors.left:parent.left;anchors.right:parent.right
                anchors.margins:ui.px(14);spacing:ui.px(14)
                Glyph{name:"audio-lines";edge:ui.px(26);tint:dialog.desk.colorFor(card.index)}
                ColumnLayout{
                    Layout.fillWidth:true;spacing:ui.px(5)
                    Txt{Layout.fillWidth:true;text:card.modelData.name;font.weight:Font.DemiBold}
                    Txt{
                        Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted;wrapMode:Text.Wrap;elide:Text.ElideNone
                        text:card.modelData.id==="kokoro"?qsTr("Lightweight voices for fast drafts and narration"):
                            card.modelData.id==="qwen"?qsTr("Nine multilingual voices for conversation"):
                            qsTr("Expressive English speech. Extra voices use Kokoro.")
                    }
                    Txt{
                        Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.faint
                        text:qsTr("%Ln voices","",card.modelData.voices.length)+"   ·   "+ui.modelSize(card.modelData.bytes)
                    }
                }
                Btn{
                    objectName:"setupVoice"+card.index
                    enabled:!card.modelData.ready&&!dialog.desk.busy
                    text:card.modelData.ready?qsTr("Installed"):qsTr("Set up")
                    symbol:card.modelData.ready?"circle-check":"download"
                    ink:card.modelData.ready?ui.green:ui.active
                    kind:card.modelData.ready?"plain":"outline"
                    opacity:card.modelData.ready||!dialog.desk.busy?1:.5
                    onClicked:dialog.desk.install(card.modelData)
                }
            }
        }
    }
    PodcastProgress{desk:dialog.desk;Layout.fillWidth:true;visible:dialog.desk.action==="install"}
    Txt{
        Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted
        text:(backend.status.config?.models||"")+"/Gen-Tracks/speech";elide:Text.ElideMiddle
    }
}
