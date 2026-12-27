import QtQuick
import QtQuick.Layouts

// Reserve the longest timestamp for this recording, even before playback
// reaches 10:00 or 1:00:00. Only the glyphs should change on a clock tick.
Txt {
    id: clock
    property string widthSample: text
    font.features: ({"tnum": 1})
    font.kerning: false
    horizontalAlignment: Text.AlignRight
    Layout.preferredWidth: Math.ceil(sample.advanceWidth)
    Layout.minimumWidth: Layout.preferredWidth
    TextMetrics {
        id: sample
        font: clock.font
        renderType: clock.renderType
        text: clock.widthSample
    }
}
