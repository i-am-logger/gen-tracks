import QtQuick
import QtQuick.Layouts

Item {
    id: blank
    property string symbol: "music-2"
    property string heading: ""
    property string explanation: ""
    property string action: ""
    signal clicked()
    ColumnLayout {
        anchors.centerIn: parent
        spacing: ui.px(9)
        width: Math.min(blank.width-20,450)
        Rectangle {
            visible: blank.height>172
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: ui.px(56); implicitHeight: width; radius: width/2
            color: ui.selected
            Glyph { anchors.centerIn: parent; name: blank.symbol; edge: ui.px(24); tint: ui.active }
        }
        Txt {
            Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter
            font.pixelSize:ui.px(18);font.weight:Font.DemiBold
            text:blank.heading
        }
        Txt {
            visible:!!text && blank.height>117
            Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter
            wrapMode: Text.Wrap
            color:ui.muted; text:blank.explanation
        }
        Btn {
            Layout.alignment:Qt.AlignHCenter;visible:!!text && blank.height>80
            text:blank.action; kind:"outline";onClicked:blank.clicked()
        }
    }
}
