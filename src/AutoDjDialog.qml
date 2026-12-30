pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:desk
    objectName:"autoDjDialog"
    heading:qsTr("Auto DJ")
    targetWidth:ui.px(784)
    gap:ui.barHeight(win.compactHeight?7:11)
    property int sourceId:0
    property var pending:null
    readonly property var sources:[{key:0,label:qsTr("Current queue"),icon:"list-music"}].concat(
        win.playlists.map(p=>({key:p.id,label:p.name,icon:p.rule?"list-filter":"list-music"})))
    readonly property var songs:visible?autoDj.pool(sourceId):[]
    readonly property bool same:!sourceId||sourceId===player.sourcePlaylist
    readonly property bool current:same&&!!player.idNow&&songs.some(t=>t.id===player.idNow)
    readonly property bool controlling:autoDj.active&&same
    readonly property var first:controlling&&autoDj.live?player.current:current?player.current:songs[0]||null
    readonly property var second:controlling&&autoDj.live?autoDj.next:songs.length>1?
        songs[(songs.findIndex(t=>t.id===first?.id)+1)%songs.length]:null
    readonly property int linked:{
        if(!visible||!autoDj.values.stems)return 0
        const parts=autoDj.stemLinks()
        return songs.filter(t=>!!parts[t.id]?.vocal).length
    }
    readonly property bool canPrepare:!!first&&!player.broadcasting&&!player.playing&&!autoDj.active
    confirmText:controlling?qsTr("Done"):autoDj.active?qsTr("Play playlist"):qsTr("Start Auto DJ")
    confirmIcon:controlling?"check":"auto-dj"
    canAccept:controlling||songs.length>=2
    extraText:autoDj.active?qsTr("Turn off Auto DJ"):""
    extraIcon:"square"
    cancelText:controlling?"":qsTr("Close")
    onExtra:autoDj.disable()
    onClosed:{
        const run=pending
        pending=null
        if(run)run()
    }
    onAccepted:{
        if(controlling){close();return}
        if(autoDj.start(sourceId))sourceId=player.sourcePlaylist
    }
    function show(id=0){
        sourceId=id||player.sourcePlaylist||0
        open()
    }
    function prepareTrack(anchor){
        const t=first
        if(!canPrepare)return
        options.show(anchor,[
            {key:"stems",icon:"blend",label:qsTr("Separate stems")},
            {key:"change",icon:"audio-waveform",label:qsTr("Extend or replace")}
        ],key=>{
            desk.pending=()=>{if(key==="stems")stemsDialog.show(t);else if(key==="change")changeDialog.show(t)}
            desk.close()
        },ui.px(242))
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(10)
        Pick {
            objectName:"autoDjSource"
            Layout.fillWidth:true
            menuWidth:ui.px(330)
            items:desk.sources
            value:desk.sourceId
            placeholder:qsTr("Choose a playlist")
            hint:qsTr("Choose a playlist")
            onSelected:key=>desk.sourceId=key
        }
        Txt {
            color:ui.muted
            text:qsTr("Songs · %1").arg(desk.songs.length)
        }
        Btn {
            visible:desk.canPrepare
            symbol:"wand-sparkles";arrow:true
            objectName:"autoDjPrep"
            text:desk.width<ui.px(520)?"":qsTr("Prepare track")
            hint:text?desk.first?.meta.title||"":qsTr("Prepare track")
            onClicked:desk.prepareTrack(this)
        }
        Btn {
            visible:desk.controlling
            objectName:"autoDjPause"
            symbol:player.playing?"pause":"play";solid:true
            hint:player.playing?qsTr("Pause"):qsTr("Play")
            onClicked:player.toggleCurrent()
        }
        Btn {
            visible:desk.controlling
            objectName:"autoDjMixNow"
            enabled:autoDj.canMix
            symbol:"blend";kind:"outline"
            text:qsTr("Mix now")
            onClicked:autoDj.mixNow()
        }
    }
    Txt {
        objectName:"autoDjNeedsSongs"
        visible:!desk.controlling&&desk.songs.length<2
        Layout.fillWidth:true;wrapMode:Text.Wrap
        color:ui.orange;font.pixelSize:ui.sm
        text:qsTr("Choose at least two playable songs.")
    }
    AutoDjMonitor {
        Layout.fillWidth:true
        leftTrack:desk.first
        rightTrack:desk.second
        onDeck:desk.same&&desk.first?.id===player.idNow
    }

    RowLayout {
        Layout.fillWidth:true
        Txt {
            Layout.fillWidth:true
            font.weight:Font.Bold;font.pixelSize:ui.px(16)
            text:qsTr("Mixing profile")
        }
        Btn {
            objectName:"autoDjReset"
            text:qsTr("Reset profile")
            symbol:"refresh-cw";iconSize:ui.px(14)
            enabled:!!autoDj.edits[autoDj.mode]
            implicitHeight:ui.px(26);textSize:ui.sm;pad:0
            onClicked:autoDj.resetProfile()
        }
    }
    GridLayout {
        Layout.fillWidth:true
        columns:desk.width<ui.px(500)?2:4
        rowSpacing:ui.px(win.compactHeight?6:8);columnSpacing:ui.px(8)
        Repeater {
            model:autoDj.profiles
            delegate:AutoDjTile {
                required property var modelData
                profile:modelData
                Layout.fillWidth:true
                Layout.preferredWidth:1
            }
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap
        text:autoDj.preset.note;color:ui.soft
    }
    Divider{Layout.fillWidth:true}
    GridLayout {
        Layout.fillWidth:true
        columns:desk.width<ui.px(570)?1:2;columnSpacing:ui.px(24);rowSpacing:ui.px(7)
        RowLayout {
            Layout.fillWidth:true;Layout.preferredWidth:1
            Txt {Layout.fillWidth:true;text:qsTr("Crossfade (seconds)");color:ui.soft}
            StepBox {
                objectName:"autoDjFade";label:qsTr("Crossfade (seconds)")
                low:2; high:32;value:autoDj.values.fade
                onEdited:n=>autoDj.setOption("fade",n)
            }
        }
        RowLayout {
            Layout.fillWidth:true;Layout.preferredWidth:1
            Txt {Layout.fillWidth:true;text:qsTr("Tempo limit (±%)");color:ui.soft}
            StepBox {
                objectName:"autoDjTempo";label:qsTr("Tempo limit (±%)")
                low:0;high:8;value:autoDj.values.sync
                onEdited:n=>autoDj.setOption("sync",n)
            }
        }
        Flip {
            objectName:"autoDjSmart"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:qsTr("Smart order")
            on:autoDj.values.smart&&!player.shuffle
            onToggledTo:value=>{
                if(value&&player.shuffle)player.shuffle=false
                autoDj.setOption("smart",value)
            }
        }
        Flip {
            objectName:"autoDjRepeat"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:player.broadcasting?qsTr("Loop queue on air"):qsTr("Loop queue")
            on:autoDj.active||player.broadcasting?player.repeatMode===1:autoDj.loop
            onToggledTo:value=>autoDj.setLoop(value)
        }
        Flip {
            objectName:"autoDjTrim"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:qsTr("Skip quiet edges")
            on:autoDj.values.trim
            onToggledTo:value=>autoDj.setOption("trim",value)
        }
        Flip {
            objectName:"autoDjLevel"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:qsTr("Balance loudness")
            on:autoDj.values.level
            onToggledTo:value=>autoDj.setOption("level",value)
        }
        Flip {
            objectName:"autoDjStems"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:qsTr("Use saved stems")
            on:autoDj.values.stems
            onToggledTo:value=>autoDj.setOption("stems",value)
        }
        Txt {
            Layout.fillWidth:true;Layout.preferredWidth:1
            color:desk.linked?ui.green:ui.muted
            text:!autoDj.values.stems?qsTr("Original audio only"):
                 desk.linked?qsTr("Songs with stems · %1 / %2").arg(desk.linked).arg(desk.songs.length):
                 qsTr("No linked stems · using full tracks")
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap
        color:ui.muted;font.pixelSize:ui.sm
        visible:desk.controlling||desk.songs.length>=2
        text:player.broadcasting?qsTr("You are broadcasting. Listeners will hear your changes."):
            autoDj.status.fading?qsTr("This blend is in progress. Changes apply to the next transition."):
            autoDj.values.smart&&!player.shuffle?qsTr("Smart order matches tempo, key and energy without changing your playlist."):
            player.shuffle?qsTr("Shuffle sets the order. Turn on Smart order to match tempo, key and energy."):
            qsTr("Follows queue order. Auto DJ uses saved stems to keep lead vocals apart.")
    }
}
