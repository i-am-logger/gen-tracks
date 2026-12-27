import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"equalizerDialog"
    heading:qsTr("Equalizer")
    targetWidth:ui.px(714)
    gap:ui.px(14)
    EqualizerPanel{Layout.fillWidth:true}
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap
        color:ui.muted;font.pixelSize:ui.sm
        text:qsTr("Playback only. Double-click a fader to reset it. Levels are in dB, frequencies in Hz.")
    }
    Divider {Layout.fillWidth:true}
    RowLayout {
        visible:player.hasSong
        Layout.fillWidth:true;spacing:ui.px(9)
        Cover {edge:ui.px(44);meta:player.current?.meta||null}
        ColumnLayout {
            Layout.fillWidth:true;spacing:2
            Txt {Layout.fillWidth:true;text:player.current?.meta.title||"";font.weight:Font.DemiBold}
            Txt {Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm;text:player.current?.meta.artist||player.current?.meta.genre||""}
        }
        RowLayout{
            LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
            Btn{symbol:"skip-back";solid:true;hint:qsTr("Previous track");onClicked:player.skip(-1,false)}
            Btn{
                objectName:"eqPlay";symbol:player.playing?"pause":"play";solid:true;kind:"primary";corners:width/2
                hint:player.playing?qsTr("Pause"):qsTr("Play");onClicked:player.toggleCurrent()
            }
            Btn{symbol:"skip-forward";solid:true;hint:qsTr("Next track");onClicked:player.skip(1,false)}
            Btn{symbol:player.volume?"volume-2":"volume-x";hint:player.volume?qsTr("Mute"):qsTr("Unmute");onClicked:player.mute()}
            VolumeControl{implicitWidth:ui.px(90);value:player.volume;onMoved:player.volume=value}
        }
    }
    Shortcut{sequence:"Ctrl+Alt+E";enabled:dialog.opened&&!options.visible;onActivated:dialog.close()}
}
