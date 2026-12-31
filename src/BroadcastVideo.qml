pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// These controls live in the desk. Only decoded pictures and explicitly
// enabled audio reach the program feed.
ColumnLayout {
    id:panel
    required property var desk
    readonly property var movie:desk.movie
    readonly property bool compact:width<ui.px(514)
    readonly property bool narrow:width<ui.px(410)
    Layout.fillWidth:true
    spacing:ui.px(7)

    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(10)
        Glyph {name:"video";edge:ui.px(17);tint:ui.active;visible:!panel.compact}
        Txt {
            Layout.fillWidth:true
            text:panel.movie.loading?qsTr("Loading video…"):panel.movie.name
            font.weight:Font.DemiBold
            elide:Text.ElideMiddle
        }
        Flip {
            objectName:"videoLoop"
            text:qsTr("Loop")
            on:panel.movie.loop
            onToggledTo:v=>panel.movie.loop=v
        }
        Flip {
            objectName:"videoFill"
            text:qsTr("Fill frame")
            on:panel.movie.fill
            onToggledTo:v=>panel.movie.fill=v
        }
        Btn {
            objectName:"videoReplace"
            text:panel.compact?"":qsTr("Replace")
            symbol:"replace";hint:qsTr("Replace video")
            implicitHeight:ui.px(30);textSize:ui.sm
            kind:"outline"
            onClicked:backend.pickStationVideo()
        }
        Btn {
            visible:!panel.desk.air.active
            objectName:"videoRemove"
            symbol:"x";hint:qsTr("Remove video")
            implicitHeight:ui.px(30)
            onClicked:panel.desk.feed.chooseVideo("")
        }
    }
    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(8)
        Btn {
            objectName:"videoPlay"
            symbol:panel.movie.playing?"pause":"play"
            solid:true;implicitHeight:ui.px(32)
            hint:panel.movie.playing?qsTr("Pause video"):qsTr("Play video")
            ink:ui.active;fill:ui.alpha(ink,.13)
            onClicked:panel.movie.toggle()
        }
        Btn {
            objectName:"videoRestart"
            symbol:"rotate-ccw";hint:qsTr("Restart video")
            implicitHeight:ui.px(30)
            onClicked:panel.movie.restart()
        }
        BroadcastFader {
            id:timeline
            objectName:"videoTimeline"
            from:0;to:Math.max(1,panel.movie.duration);stepSize:.01
            enabled:panel.movie.seekable
            Accessible.name:qsTr("Video position")
            property real pending:-1
            value:pending<0?panel.movie.position:pending
            onMoved:if(pressed)pending=position*to;else panel.movie.seek(value)
            onPressedChanged:if(!pressed&&pending>=0){
                panel.movie.seek(pending)
                pending=-1
            }
        }
        Txt {
            font.family:"Adwaita Mono";font.pixelSize:ui.sm
            color:ui.soft
            horizontalAlignment:Text.AlignRight
            Layout.preferredWidth:ui.px(panel.movie.duration>=3600?153:110)
            text:ui.time(timeline.pressed?timeline.position*timeline.to:panel.movie.position)+" / "+ui.time(panel.movie.duration)
        }
    }
    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(10)
        Flip {
            objectName:"videoSound"
            text:qsTr("Video audio")
            enabled:panel.movie.hasAudio
            on:panel.movie.sound
            onToggledTo:value=>{
                if(!value||!panel.desk.air.active){panel.movie.sound=value;return}
                win.ask(qsTr("Add video audio to the broadcast?"),
                    qsTr("Everyone will hear the soundtrack alongside your current mix, including Icecast listeners."),
                    qsTr("Add audio"),()=>{if(panel.visible&&panel.desk.air.active)panel.movie.sound=true},false)
            }
        }
        Txt {
            Layout.fillWidth:true
            color:ui.muted;font.pixelSize:ui.sm
            visible:!panel.movie.sound
            text:!panel.movie.hasAudio?qsTr("No audio track"):qsTr("Your current mix plays with the video.")
        }
        BroadcastFader {
            objectName:"videoGain"
            visible:panel.movie.sound
            value:panel.movie.gain
            tone:ui.blue
            Accessible.name:qsTr("Video audio level")
            onMoved:panel.movie.gain=value
        }
        Btn {
            visible:panel.movie.sound
            text:panel.desk.db(panel.movie.gain);ink:ui.blue
            Layout.preferredWidth:ui.px(73)
            implicitHeight:ui.px(28);pad:0;textSize:ui.sm
            hint:qsTr("Reset to 0 dB")
            onClicked:panel.movie.gain=0
        }
        Btn {
            objectName:"videoMusic"
            visible:panel.movie.sound&&showQueue.hasSong
            active:panel.desk.air.musicMuted
            symbol:active?"volume-x":"music-2"
            text:panel.narrow?"":hint
            hint:active?qsTr("Unmute music"):qsTr("Mute music")
            kind:"outline";implicitHeight:ui.px(30);textSize:ui.sm
            onClicked:panel.desk.air.musicMuted=!panel.desk.air.musicMuted
        }
    }
}
