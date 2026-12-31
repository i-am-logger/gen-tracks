pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal{
    id:dialog
    required property var desk
    objectName:"podcastEpisodes"
    heading:qsTr("Episodes")
    targetWidth:ui.px(680)
    confirmText:qsTr("Done");cancelText:""
    onAccepted:close()
    Field {
        id:filterField;objectName:"episodeSearch";visible:dialog.desk.episodes.length>4
        symbol:"search";placeholderText:qsTr("Search episodes");Layout.fillWidth:true
    }
    onAboutToShow:filterField.clear()
    ListView{
        id:shows
        clip:true;spacing:ui.px(5)
        Layout.fillWidth:true;implicitHeight:Math.max(ui.px(201),Math.min(ui.px(420),win.height-ui.px(280)))
        boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ScrollBar{}
        model:dialog.desk.episodes.filter(s=>s.title.toLowerCase().includes(filterField.text.toLowerCase().trim()))
        delegate:Rectangle{
            id:show
            required property var modelData
            required property int index
            readonly property var track:win.findTrack(modelData.id)
            width:shows.width-11;height:ui.px(70);radius:ui.radius;color:ui.input
            RowLayout{
                anchors.fill:parent;anchors.margins:ui.px(12);spacing:ui.px(9)
                Cover{edge:ui.px(45);meta:show.track?.meta||null}
                ColumnLayout{
                    Layout.fillWidth:true
                    Txt{Layout.fillWidth:true;font.weight:Font.DemiBold;text:show.modelData.title}
                    Txt{Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted;text:[ui.time(show.track?.duration||0),show.track?.meta.artist,show.track?.meta.genre].filter(Boolean).join("  ·  ")}
                }
                Btn {
                    objectName:"playEpisode"+show.index
                    symbol:player.playing&&player.idNow===show.modelData.id?"pause":"play"
                    enabled:!!show.track;solid:true;hint:backend.broadcast.active?qsTr("Private preview"):qsTr("Play episode")
                    onClicked:player.toggle(show.track,[show.track])
                }
                Btn{
                    symbol:"folder-open";hint:qsTr("Show file");enabled:!!show.track
                    onClicked:backend.showFile(show.track.path)
                }
                Btn{
                    symbol:"list-music";hint:qsTr("Open playlist");enabled:!!show.modelData.playlist
                    onClicked:{dialog.close();win.go("playlist",show.modelData.playlist)}
                }
                Btn{
                    objectName:"openEpisode"+show.index
                    text:qsTr("Edit copy");symbol:"pencil";kind:"outline";enabled:!dialog.desk.busy
                    onClicked:{dialog.close();dialog.desk.openEpisode(show.modelData.id)}
                }
            }
        }
        Empty{
            anchors.fill:parent;symbol:"mic";visible:!shows.count
            heading:dialog.desk.episodes.length?qsTr("No matches"):qsTr("No episodes yet")
            explanation:qsTr("Finished shows appear here with their playlists and editable scripts.")
            action:qsTr("Back to draft")
            onClicked:dialog.close()
        }
    }
}
