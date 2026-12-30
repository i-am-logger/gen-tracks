import QtQuick
import QtQuick.Layouts

Rectangle {
    id: box
    property int value: 1
    property int low: 1
    property int high: 100
    property int decimals: 0
    property int step: 1
    property string label: ""
    signal edited(int number)
    implicitHeight: ui.px(36)
    implicitWidth: ui.px(116)
    color: ui.alpha(ui.ink,0.024)
    border.color: numberField.activeFocus ? ui.active : ui.border
    radius: ui.radius
    function format(n) { return (n / Math.pow(10,decimals)).toFixed(decimals) }
    function commit() { if(numberField.activeFocus)set(parseFloat(numberField.text)*Math.pow(10,decimals)) }
    function set(n) {
        const clamped=Math.min(high, Math.max(low, isNaN(n) ? value : Math.round(n)))
        if (clamped !== value) edited(clamped)
        numberField.text = format(value)
    }
    onValueChanged: numberField.text = format(value)
    onDecimalsChanged: numberField.text = format(value)
    RowLayout {
        anchors.fill: parent
        anchors.margins: 2
        spacing: 0
        Btn {
            objectName: box.objectName + "Minus"
            symbol: "minus"; iconSize: ui.px(14)
            Layout.preferredWidth: Math.min(28,ui.px(28)); Layout.fillHeight: true
            enabled: box.value > box.low
            hint: qsTr("Decrease %1").arg(box.label)
            onClicked: box.set(box.value - box.step)
        }
        TextInput {
            id: numberField
            objectName: box.objectName + "Number"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 35
            text: box.format(box.value)
            font.family: ui.family; font.pixelSize: ui.body
            font.weight: Font.DemiBold
            color: ui.ink
            clip: true
            selectByMouse: true
            horizontalAlignment: TextInput.AlignHCenter
            verticalAlignment: TextInput.AlignVCenter
            selectionColor: ui.accent
            selectedTextColor: ui.accentText
            Accessible.name: box.label
            validator: DoubleValidator { bottom: Math.min(0, box.low / Math.pow(10, box.decimals)); decimals: box.decimals; notation: DoubleValidator.StandardNotation; locale: "en_US" }
            onEditingFinished: box.set(parseFloat(text)*Math.pow(10,box.decimals))
            onActiveFocusChanged: if (activeFocus) selectAll()
            Keys.onUpPressed: box.set(box.value + box.step)
            Keys.onDownPressed: box.set(box.value - box.step)
        }
        Btn {
            objectName: box.objectName + "Plus"
            symbol: "plus"; iconSize: ui.px(14)
            Layout.preferredWidth: Math.min(28,ui.px(28)); Layout.fillHeight: true
            enabled: box.value < box.high
            hint: qsTr("Increase %1").arg(box.label)
            onClicked: box.set(box.value + box.step)
        }
    }
}
