pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: bar
    objectName:"mixBar"
    required property var mix
    required property int listId
    readonly property var master:{
        if(!listId)return null
        const batches=new Set(win.jobs.filter(j=>j.dj_set&&j.playlist===listId).map(j=>j.batch))
        const jobs=win.jobs.filter(j=>batches.has(j.batch)&&j.recipe.model==="dj-mix")
        const latest=jobs.reduce((last,j)=>!last||j.id>last.id?j:last,null)
        return jobs.find(j=>["running","queued","canceling"].includes(j.state))||
            (!mix&&latest?.state!=="complete"?latest:null)
    }
    readonly property var sources:master?win.jobs.filter(j=>j.batch===master.batch&&j.recipe.model!=="dj-mix"):[]
    readonly property bool changed:{
        if(!mix?.dj||!listId)return false
        const ids=win.mixTracks(win.playlist)
        return ids.length!==mix.dj.cues.length||mix.dj.cues.some((c,i)=>ids[i]!==c.track)
    }
    readonly property var running:master?.state==="running"?master:sources.find(j=>j.state==="running")
    readonly property bool live:!!running&&running.id===backend.progress.id
    readonly property int ready:sources.filter(j=>j.state==="complete").length
    readonly property real progress:master?(ready+(live?backend.progress.progress:running?.progress||0))/master.total:0
    readonly property bool blocked:master?.state==="failed"||master?.state==="canceled"
    readonly property bool current:!!mix && player.idNow===mix.id
    readonly property bool active:current && player.playing
    readonly property bool compact:width<ui.px(655)
    implicitHeight:win.compactHeight?ui.barHeight(master?46:54):ui.px(78)
    color:ui.mix(ui.raised,ui.active,0.055)
    border.color:ui.alpha(ui.active,0.22)
    radius:ui.panel
    visible:!!master||(!!mix&&!mix.meta.trashed)
    RowLayout {
        visible:!!bar.master
        anchors.fill:parent;anchors.margins:win.compactHeight?5:ui.px(14)
        spacing:ui.px(bar.compact?7:14)
        Glyph {name:"disc-3";tint:bar.blocked?ui.orange:ui.active;edge:ui.px(win.compactHeight?18:24)}
        ColumnLayout {
            Layout.fillWidth:true;spacing:win.compactHeight?4:ui.px(9)
            RowLayout {
                Layout.fillWidth:true;spacing:ui.px(8)
                Txt {
                    objectName:"mixStatus"
                    font.weight:Font.DemiBold
                    Layout.fillWidth:bar.compact
                    text:bar.sources.length?qsTr("%1 of %2 tracks ready").arg(bar.ready).arg(bar.sources.length):qsTr("Continuous mix")
                }
                Txt {
                    visible:!bar.compact
                    Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm
                    text:bar.running?"  ·  "+bar.running.recipe.title:""
                }
                Txt {
                    font.pixelSize:ui.sm;color:bar.blocked?ui.orange:ui.muted
                    text:bar.running?ui.stage(bar.live?backend.progress.stage:bar.running.stage):
                        bar.blocked?ui.stage(bar.master.stage==="needsTracks"||bar.master.stage==="shortSet"?bar.master.stage:bar.master.state):
                        win.paused?qsTr("Paused"):ui.stage("queued")
                }
                Txt {visible:bar.width>=ui.px(460);font.weight:Font.DemiBold;color:ui.active;text:ui.time(bar.master?.recipe.seconds)}
            }
            Rectangle {
                Layout.fillWidth:true;implicitHeight:ui.px(5);radius:height/2;color:ui.border
                Rectangle {width:parent.width*bar.progress;height:parent.height;radius:parent.radius;color:ui.active}
            }
        }
        LiveButton {objectName:"mixPreview";jobId:bar.running?.id||0;compact:bar.compact}
        Btn {
            objectName:"mixQueue";symbol:"layers";kind:"outline"
            implicitHeight:ui.barHeight(36)
            text:bar.compact?"":hint;hint:qsTr("View queue")
            onClicked:win.go("queue")
        }
    }
    RowLayout {
        visible:!!bar.mix&&!bar.master
        anchors.fill:parent;anchors.margins:win.compactHeight?4:ui.px(12)
        spacing:ui.px(bar.compact?6:12)
        Btn {
            objectName:"playMix"
            kind:"primary";solid:true
            symbol:bar.active?"pause":"play"
            text:bar.compact?"":hint
            hint:bar.active?qsTr("Pause mix"):qsTr("Play mix")
            onClicked:player.toggle(bar.mix,[bar.mix])
        }
        ColumnLayout {
            Layout.fillWidth:true;spacing:ui.px(4)
            RowLayout {
                Layout.fillWidth:true
                Txt {Layout.fillWidth:true;text:bar.changed?qsTr("Playlist changed since mix"):qsTr("Continuous mix");font.weight:Font.DemiBold}
                PlaybackTime {
                    readonly property string total:ui.time(bar.mix?.duration)
                    text:bar.current?ui.time(player.position)+"  /  "+total:total
                    widthSample:bar.current?total+"  /  "+total:total
                    font.pixelSize:ui.sm;color:ui.active;font.weight:Font.DemiBold
                }
            }
            Wave {
                Layout.fillWidth:true;implicitHeight:win.compactHeight?ui.barHeight(16):ui.px(29)
                samples:bar.mix?.wave||"";progress:bar.current?player.fraction:0
                onSeek:at=>player.seekTrack(bar.mix,at,[bar.mix])
            }
        }
        Btn {
            objectName:"remixPlaylist"
            visible:bar.changed&&win.mixTracks(win.playlist).length>=2
            symbol:"refresh-cw";text:bar.compact?"":hint;hint:qsTr("Mix again");ink:ui.active
            onClicked:playlistMix.show(win.playlist)
        }
        Btn {
            objectName:"mixCues"
            symbol:"list-music";text:bar.compact?"":hint;hint:qsTr("Cue points")
            onClicked:cueDialog.show(bar.mix)
        }
        Btn {
            objectName:"exportDjSet"
            symbol:"download";hint:qsTr("Export DJ set")
            onClicked:exportSet.showMix(bar.mix)
        }
    }
}
