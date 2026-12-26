import QtQuick

Text {
    font.family: ui.family
    font.pixelSize: ui.body
    color: ui.ink
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    elide: Text.ElideRight
    renderType: Text.NativeRendering
}
