pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: card
    required property var picker
    readonly property var entry: picker.managed ? picker.selected : null
    readonly property int size: picker.contextSize
    readonly property bool neutrino: entry?.id === "neutrino-2"
    spacing: ui.px(12)

    Rectangle {
        Layout.fillWidth: true
        implicitHeight: details.implicitHeight + ui.px(28)
        color: ui.input
        border.color: ui.line
        radius: ui.radius
        ColumnLayout {
            id: details
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: ui.px(14)
            spacing: ui.px(10)
            RowLayout {
                Layout.fillWidth: true
                spacing: ui.px(9)
                Glyph {
                    name: card.entry?.ready ? "circle-check" : "download"
                    tint: stateText.color
                    edge: ui.px(16)
                }
                Txt {
                    id: stateText
                    font.weight: Font.DemiBold
                    color: card.entry?.ready ? ui.green : ui.active
                    text: card.entry?.ready ? qsTr("Ready on this device") : qsTr("Setup required")
                }
                Txt {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    color: ui.muted
                    font.pixelSize: ui.sm
                    text: card.entry ? card.entry.provider + "   ·   " + ui.modelSize(card.entry.bytes) : ""
                }
            }
            Txt {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                color: ui.soft
                text: card.entry?.ready ?
                    qsTr("Loads for one draft and releases memory before music or speech starts. Stop a draft to unload it early.") :
                    qsTr("Setup checks existing files first. Allow up to %1 for the download.").arg(ui.modelSize(card.entry?.downloadBytes || 0))
            }
            Txt {
                Layout.fillWidth: true
                visible: card.neutrino || card.entry?.id === "llama-3.2-3b" || !card.entry?.ready
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                color: ui.muted
                font.pixelSize: ui.sm
                text: card.neutrino ? qsTr("NVIDIA CUDA required") + "   ·   Powered by Neutrino, Fermion Research" :
                    card.entry?.id === "llama-3.2-3b" ? "Built with Llama   ·   " + card.entry.license : card.entry?.license || ""
            }
        }
    }
    Tagline { text: qsTr("Context window") }
    RowLayout {
        Layout.fillWidth: true
        spacing: ui.px(5)
        Repeater {
            model: [0].concat(card.entry?.contexts || [])
            delegate: Btn {
                required property int modelData
                objectName: "writerContext" + modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                text: modelData ? (modelData / 1024) + "K" : qsTr("Auto")
                enabled: !card.picker.desk.busy
                active: card.size === modelData
                kind: active ? "plain" : "outline"
                pad: ui.px(5)
                onClicked: card.picker.contextSize = modelData
            }
        }
    }
    Txt {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        elide: Text.ElideNone
        font.pixelSize: ui.sm
        color: ui.muted
        text: card.size === 0 ? qsTr("Auto picks 16K or 32K. The brief, sources and dialogue share this space.") :
            card.size === 65536 ? qsTr("For long research notes. Uses more memory and can take longer to start writing.") :
            qsTr("About %1 words of English dialogue with host labels. Leave room for the brief and sources.")
                .arg(Number(Math.round(card.size * 0.585 / 100) * 100).toLocaleString(Qt.locale(), "f", 0))
    }
}
