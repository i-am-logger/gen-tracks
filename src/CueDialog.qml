pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"cueDialog"
    targetWidth:ui.px(668)
    heading:qsTr("Cue points")
    cancelText:qsTr("Close")
    property int mixId:0
    readonly property var mix:win.findTrack(mixId)
    readonly property var points:mix?.dj?.cues||[]
    readonly property bool current:!!mix && mixId===player.idNow
    readonly property bool hasPlaylist:!!mix?.dj?.playlist && win.playlists.some(p=>p.id===mix.dj.playlist)
    function show(track){mixId=track.id;open();list.positionViewAtBeginning()}
    function playCue(at){if(mix)player.play(mix,at/mix.duration,[mix])}
    extraText:hasPlaylist?qsTr("Playlist"):""
    extraIcon:"list-music"
    onExtra:{const p=mix.dj.playlist;close();win.go("playlist",p)}
    confirmText:qsTr("Export DJ set")
    confirmIcon:"download"
    canAccept:!!mix&&!mix.meta.trashed
    onAccepted:exportSet.showMix(mix)
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(14)
        Cover {edge:ui.px(52);meta:dialog.mix?.meta||null}
        ColumnLayout {
            Layout.fillWidth:true;spacing:ui.px(5)
            Txt {Layout.fillWidth:true;text:dialog.mix?.meta.title||"";font.pixelSize:ui.px(17);font.weight:Font.DemiBold}
            Txt {
                Layout.fillWidth:true;color:ui.muted
                text:[ui.time(dialog.mix?.duration),qsTr("%Ln tracks","",dialog.points.length),ui.model(dialog.mix?.dj?.brief.model)].join("   ·   ")
            }
        }
        Btn {
            objectName:"cueMixPlay"
            symbol:dialog.current&&player.playing?"pause":"play";solid:true;kind:"outline"
            text:dialog.current&&player.playing?qsTr("Pause mix"):qsTr("Play mix")
            onClicked:player.toggle(dialog.mix,[dialog.mix])
        }
    }
    Wave {
        Layout.fillWidth:true;implicitHeight:ui.px(50)
        samples:dialog.mix?.wave||"";progress:dialog.current?player.fraction:0
        onSeek:at=>player.seekTrack(dialog.mix,at,[dialog.mix])
        Repeater {
            model:dialog.points
            delegate:Rectangle {
                required property var modelData
                x:parent.width*modelData.start/dialog.mix.duration
                width:1;height:parent.height
                color:ui.alpha(ui.active,0.7)
            }
        }
    }
    RowLayout {
        Layout.fillWidth:true
        Tagline {Layout.fillWidth:true;text:qsTr("Jump to a transition")}
        Tagline {text:qsTr("Original")}
    }
    ListView {
        id:list
        Layout.fillWidth:true;Layout.preferredHeight:Math.min(ui.px(365),win.height*0.4,dialog.points.length*ui.px(48))
        model:dialog.points
        boundsBehavior:Flickable.StopAtBounds;clip:true
        ScrollBar.vertical:ScrollBar{}
        delegate:Rectangle {
            id:line
            required property int index
            required property var modelData
            readonly property var track:win.findTrack(modelData.track)
            readonly property bool playing:dialog.current&&player.position>=modelData.start&&
                (index+1===dialog.points.length||player.position<dialog.points[index+1].start)
            width:list.width-ui.px(9);height:ui.px(48)
            color:playing?ui.selected:hover.hovered?ui.hover:"transparent"
            radius:ui.radius
            RowLayout {
                anchors.fill:parent;anchors.margins:ui.px(4);spacing:ui.px(10)
                Btn {
                    objectName:"cue"+line.index;symbol:line.playing?"audio-lines":"play";iconSize:ui.px(14)
                    text:ui.time(line.modelData.start);ink:ui.active
                    Layout.preferredWidth:ui.px(109)
                    hint:qsTr("Jump to a transition")
                    onClicked:dialog.playCue(line.modelData.start)
                }
                Txt {Layout.fillWidth:true;text:line.track?.meta.title||line.modelData.title;font.weight:Font.Medium}
                Txt {
                    text:line.index?qsTr("%1 s crossfade").arg(line.modelData.overlap.toFixed(1)):""
                    color:ui.muted;font.pixelSize:ui.sm
                }
                Btn {
                    objectName:"cueOriginal"+line.index
                    enabled:!!line.track&&!line.track.meta.trashed
                    hint:qsTr("Play original");symbol:player.playing&&player.idNow===line.modelData.track?"pause":"headphones"
                    onClicked:player.toggle(line.track,[line.track])
                }
            }
            HoverHandler{id:hover}
        }
    }
}
