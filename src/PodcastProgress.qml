pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Rectangle {
    id:bar
    required property var desk
    implicitHeight:ui.px(54)
    radius:ui.radius;color:ui.selected
    RowLayout{
        anchors.fill:parent;anchors.margins:ui.px(9);spacing:ui.px(12)
        Glyph {name:"audio-lines";tint:ui.active;edge:ui.px(19)}
        Txt {Layout.maximumWidth:bar.width*.49;color:ui.active;text:bar.desk.label();font.weight:Font.DemiBold}
        Rectangle {
            Layout.fillWidth:true;implicitHeight:ui.px(5);radius:height/2
            color:ui.border
            Rectangle {
                height:parent.height;width:parent.width*bar.desk.progress
                radius:height/2;color:ui.accent
                Behavior on width{NumberAnimation{duration:ui.ms(220)}}
            }
        }
        Txt {visible:bar.desk.progress>0;text:Math.floor(bar.desk.progress*100)+"%";font.pixelSize:ui.sm}
        Btn {
            objectName:"stopPodcast";symbol:"square";text:qsTr("Stop");textSize:ui.sm;kind:"outline"
            enabled:bar.desk.stage!=="saving"
            onClicked:bar.desk.cancel()
        }
    }
}
