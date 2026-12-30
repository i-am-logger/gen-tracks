pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
    id:tray
    required property var desk
    readonly property var air:desk.air
    readonly property bool compact:desk.width<ui.px(490)
    spacing:ui.px(compact?6:14)
    Btn {
        objectName:"broadcastJump"
        visible:tray.desk.stacked
        symbol:tray.desk.atTargets?"monitor":"sliders-horizontal"
        text:tray.air.active||win.width<ui.px(680)?"":hint
        hint:tray.desk.atTargets?qsTr("Preview"):qsTr("Audio & setup")
        kind:"outline";implicitHeight:ui.px(38)
        onClicked:tray.desk.jumpPanels()
    }
    Btn {
        objectName:"broadcastAudioWarning"
        visible:tray.desk.audioWarning
        symbol:"volume-x"
        text:tray.desk.stacked?"":tray.desk.warningText
        hint:tray.desk.warningText
        fill:ui.alpha(ui.orange,.12)
        ink:ui.orange
        textSize:ui.px(13)
        implicitHeight:ui.px(34)
        onClicked:tray.desk.showMixer()
    }
    RowLayout {
        spacing:ui.px(7)
        visible:(!tray.desk.stacked&&win.width>ui.px(920))||tray.air.active
        Rectangle {
            implicitWidth:ui.px(8);implicitHeight:width;radius:width/2
            color:tray.air.liveCount?ui.danger:tray.air.active?ui.orange:ui.muted
        }
        Txt {
            font.weight:Font.DemiBold
            font.pixelSize:ui.px(13)
            color:tray.air.liveCount?ui.danger:tray.air.active?ui.orange:ui.muted
            text:tray.air.liveCount?qsTr("Live"):tray.air.active?qsTr("Connecting"):qsTr("Off air")
        }
        Txt {
            visible:tray.air.active
            font.family:"Adwaita Mono";font.pixelSize:ui.px(13)
            text:ui.time(tray.air.elapsed)
        }
    }
    Pick {
        objectName:"broadcastQuality"
        visible:!tray.air.active||(tray.air.video&&!tray.desk.stacked)
        enabled:!tray.air.active
        items:tray.desk.qualities
        value:tray.desk.quality
        onSelected:key=>tray.desk.quality=key
        text:tray.compact?tray.desk.preset.height+"p":chosen?.label||""
        hint:qsTr("Video quality")+(tray.compact?" · "+tray.desk.preset.label:"")
        pad:tray.compact?7:13
        implicitHeight:ui.px(38)
    }
    Btn {
        objectName:"broadcastAction"
        symbol:tray.air.active?"square":"radio"
        solid:tray.air.active
        kind:"primary";pad:ui.px(tray.compact?9:18)
        ink:tray.air.active?"#ffffff":ui.accentText
        fill:tray.air.active?"#c5314f":ui.accent
        text:tray.air.active?qsTr("End broadcast"):qsTr("Go live")
        enabled:tray.air.active||tray.desk.canStart
        implicitHeight:ui.px(39)
        onClicked:if(tray.air.active)tray.air.stop();else tray.desk.review()
    }
}
