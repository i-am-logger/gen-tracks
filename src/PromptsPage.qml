pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ListView {
    id: promptView
    clip:true
    model:visible?win.presets:[]
    spacing:12
    boundsBehavior:Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar {}
    delegate: Rectangle {
        id:presetCard
        required property var modelData
        readonly property var recipe:modelData.recipe
        width:promptView.width
        height:layout.implicitHeight+36
        color:ui.raised
        border.color:ui.line
        radius:ui.panel
        ColumnLayout {
            id:layout
            anchors.left:parent.left;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
            anchors.margins:20
            spacing:9
            RowLayout{
                Glyph {name:"bookmark-check"; tint:ui.active}
                Txt { Layout.fillWidth:true; text:presetCard.modelData.name; font.pixelSize:ui.px(17);font.weight:Font.DemiBold}
                Btn {text:qsTr("Use prompt");kind:"outline";onClicked:win.reuse(presetCard.recipe)}
                Btn {symbol:"copy";hint:qsTr("Copy prompt");onClicked:{backend.copy(presetCard.recipe.prompt);win.notice(qsTr("Copied prompt"))}}
                Btn {
                    symbol:"trash-2";hint:qsTr("Remove prompt")
                    onClicked:{
                        let id=presetCard.modelData.id
                        win.ask(qsTr("Remove prompt?"),qsTr("This removes the saved prompt. Your tracks will stay in the library."),
                            qsTr("Remove"),()=>backend.request({op:"deletePreset",id:id}))
                    }
                }
            }
            Txt {
                Layout.fillWidth:true;text:presetCard.recipe.prompt
                color:ui.soft;wrapMode:Text.Wrap;maximumLineCount:4
            }
            Txt {
                Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted
                text:[ui.model(presetCard.recipe.model),presetCard.recipe.genre,ui.time(presetCard.recipe.seconds),presetCard.recipe.instrumental?qsTr("Instrumental"):qsTr("Lyrics")].filter(Boolean).join("  ·  ")
            }
        }
    }
    Empty {
        anchors.fill:parent;visible:!win.presets.length
        heading:qsTr("No saved prompts yet");symbol:"bookmark"
        explanation:qsTr("Use the bookmark in Studio to save a prompt with its lyrics and model settings.")
        action:qsTr("Go to Studio");onClicked:win.go("studio")
    }
}
