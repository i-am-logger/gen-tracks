import QtQuick
import QtQuick.Layouts

Window {
    id:mini
    objectName:"miniPlayer"
    title:qsTr("Mini player")
    flags:Qt.Window|Qt.FramelessWindowHint|Qt.WindowStaysOnTopHint
    transientParent:null
    width:ui.px(404);height:ui.px(178)
    minimumWidth:ui.px(404);maximumWidth:minimumWidth
    minimumHeight:ui.px(178);maximumHeight:minimumHeight
    color:ui.side
    visible:false
    readonly property var track:player.current
    function toggle(){if(visible)hide();else if(track){show();requestActivate()}}
    function returnToStudio(){
        hide()
        if(win.visibility===Window.Minimized)win.showNormal()
        win.requestActivate()
    }
    Rectangle{
        id: miniBody
        focus:true
        anchors.fill:parent
        color:ui.light?"#ffffff":ui.mix(ui.side,ui.accent,0.045)
        border.color:ui.line
        LayoutMirroring.enabled:win.rtl
        LayoutMirroring.childrenInherit:true
        DragHandler {
            target:null
            onActiveChanged:if(active)mini.startSystemMove()
        }
        ColumnLayout{
            anchors.fill:parent;anchors.margins:ui.px(14);spacing:ui.px(8)
            RowLayout{
                Layout.fillWidth:true;spacing:ui.px(6)
                Cover{edge:ui.px(56);meta:mini.track?mini.track.meta:null;Layout.rightMargin:ui.px(5)}
                ColumnLayout{
                    Layout.fillWidth:true;spacing:ui.px(3)
                    Txt{
                        objectName:"miniTitle"
                        Layout.fillWidth:true;font.pixelSize:ui.px(16);font.weight:Font.Bold
                        text:mini.track?mini.track.meta.title:qsTr("Nothing playing")
                    }
                    Txt{
                        Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm
                        text:mini.track?[mini.track.meta.artist,mini.track.meta.genre||ui.model(mini.track.recipe.model)].filter(Boolean).join("  ·  "):""
                    }
                }
                Btn{
                    implicitHeight:ui.px(30);symbol:"heart";solid:!!mini.track?.meta.favorite
                    hint:qsTr("Toggle favorite");ink:solid?ui.pink:ui.muted
                    enabled:!!mini.track;onClicked:win.favorite(mini.track)
                }
                Btn{
                    objectName:"studioReturn";implicitHeight:ui.px(30)
                    symbol:"panels-top-left";hint:qsTr("Return to Studio");onClicked:mini.returnToStudio()
                }
                Btn{
                    objectName:"hideMini";implicitHeight:ui.px(30)
                    symbol:"x";hint:qsTr("Close");onClicked:mini.hide()
                }
            }
            RowLayout{
                Layout.fillWidth:true;spacing:ui.px(11)
                LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
                Txt{text:ui.time(player.position);font.pixelSize:ui.sm;color:ui.muted}
                Wave{
                    objectName:"miniWave";Layout.fillWidth:true
                    implicitHeight:ui.px(30);progress:player.fraction
                    samples:mini.track?mini.track.wave:"";seekable:!!mini.track&&!win.modalOpen
                    onSeek:at=>player.seekTrack(mini.track,at)
                }
                Txt{text:ui.time(mini.track?Math.round(mini.track.duration):0);font.pixelSize:ui.sm;color:ui.muted}
            }
            RowLayout {
                Layout.fillWidth:true;spacing:ui.px(4)
                enabled:!!mini.track&&!win.modalOpen
                LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
                Btn{
                    symbol:"shuffle";iconSize:ui.px(16);hint:qsTr("Shuffle");active:player.shuffle
                    onClicked:player.shuffle=!player.shuffle
                }
                Btn{symbol:"skip-back";solid:true;hint:qsTr("Previous track");onClicked:player.skip(-1,false)}
                Btn{
                    objectName:"miniPlay";symbol:player.playing?"pause":"play";solid:true
                    implicitHeight:ui.px(43);corners:width/2;iconSize:ui.px(20);kind:"primary"
                    hint:player.playing?qsTr("Pause"):qsTr("Play");onClicked:player.toggleCurrent()
                }
                Btn{objectName:"miniNext";symbol:"skip-forward";solid:true;hint:qsTr("Next track");onClicked:player.skip(1,false)}
                Btn{
                    symbol:player.repeatMode===2?"repeat-1":"repeat";active:!!player.repeatMode
                    hint:[qsTr("Repeat off"),qsTr("Repeat all"),qsTr("Repeat one")][player.repeatMode]
                    onClicked:player.repeatMode=(player.repeatMode+1)%3
                }
                Item{Layout.fillWidth:true}
                Btn{
                    symbol:player.volume?"volume-2":"volume-x";hint:player.volume?qsTr("Mute"):qsTr("Unmute")
                    onClicked:player.mute()
                }
                VolumeControl{value:player.volume;implicitWidth:ui.px(94);onMoved:player.volume=value}
            }
        }
        Shortcut{sequence:"Space";enabled:!win.modalOpen;onActivated:player.toggleCurrent()}
        Shortcut{sequence:"Left";enabled:!win.modalOpen;onActivated:player.jump(-10)}
        Shortcut{sequence:"Right";enabled:!win.modalOpen;onActivated:player.jump(10)}
        Shortcut{sequence:"Ctrl+Left";enabled:!win.modalOpen;onActivated:player.skip(-1,false)}
        Shortcut{sequence:"Ctrl+Right";enabled:!win.modalOpen;onActivated:player.skip(1,false)}
        Shortcut{sequence:"Ctrl+Shift+Space";onActivated:mini.hide()}
        Shortcut{sequence:"Ctrl+W";onActivated:mini.hide()}
        Shortcut{sequence:"Escape";onActivated:mini.hide()}
    }
}
