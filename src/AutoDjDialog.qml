pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:desk
    objectName:"autoDjDialog"
    property bool program:false
    readonly property var dj:program?showQueue.dj:autoDj
    readonly property var deck:program?showQueue:player
    readonly property bool shuffled:!program&&player.shuffle
    heading:program?qsTr("Broadcast queue")+"  ·  "+qsTr("Auto DJ"):qsTr("Auto DJ")
    targetWidth:ui.px(784)
    gap:ui.barHeight(win.compactHeight?7:11)
    property int sourceId:0
    property var pending:null
    readonly property var sources:[{key:0,label:qsTr("Current queue"),icon:"list-music"}].concat(
        win.playlists.map(p=>({key:p.id,label:p.name,icon:p.rule?"list-filter":"list-music"})))
    readonly property var songs:visible?desk.dj.pool(sourceId):[]
    readonly property bool same:program||!sourceId||sourceId===desk.deck.sourcePlaylist
    readonly property bool current:same&&!!desk.deck.idNow&&songs.some(t=>t.id===desk.deck.idNow)
    readonly property bool controlling:desk.dj.active&&same
    readonly property var first:program?showQueue.first:current?desk.deck.current:songs[0]||null
    readonly property var second:program?(desk.dj.next||showQueue.track(showQueue.upcoming[showQueue.current?0:1])):
        controlling&&desk.dj.live?desk.dj.next:songs.length>1?
            songs[(songs.findIndex(t=>t.id===first?.id)+1)%songs.length]:null
    readonly property int linked:{
        if(!visible||!desk.dj.values.stems)return 0
        const parts=desk.dj.stemLinks()
        return songs.filter(t=>!!parts[t.id]?.vocal).length
    }
    readonly property bool canPrepare:!program&&!!first&&!desk.deck.broadcasting&&!desk.deck.playing&&!desk.dj.active
    confirmText:controlling?qsTr("Done"):desk.dj.active?qsTr("Play playlist"):qsTr("Start Auto DJ")
    confirmIcon:controlling?"check":"auto-dj"
    canAccept:controlling||songs.length>=2
    extraText:desk.dj.active?qsTr("Turn off Auto DJ"):""
    extraIcon:"square"
    cancelText:controlling?"":qsTr("Close")
    onExtra:desk.dj.disable()
    onClosed:{
        const run=pending
        pending=null
        if(run)run()
    }
    onAccepted:{
        if(controlling){close();return}
        if(desk.dj.start(sourceId))sourceId=program?0:player.sourcePlaylist
    }
    function showProgram(){
        program=true
        sourceId=0
        open()
    }
    function show(id=0){
        program=false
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
            visible:!desk.program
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
            visible:desk.program;Layout.fillWidth:true
            text:qsTr("Broadcast queue");color:ui.active;font.weight:Font.DemiBold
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
            symbol:desk.deck.playing?"pause":"play";solid:true
            hint:desk.deck.playing?qsTr("Pause"):qsTr("Play")
            onClicked:desk.deck.toggleCurrent()
        }
        Btn {
            visible:desk.controlling
            objectName:"autoDjMixNow"
            enabled:desk.dj.canMix
            symbol:"blend";kind:"outline"
            text:qsTr("Mix now")
            onClicked:desk.dj.mixNow()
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
        controller:desk.dj
        leftTrack:desk.first
        rightTrack:desk.second
        onDeck:desk.same&&desk.first?.id===desk.deck.idNow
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
            enabled:!!desk.dj.edits[desk.dj.mode]
            implicitHeight:ui.px(26);textSize:ui.sm;pad:0
            onClicked:desk.dj.resetProfile()
        }
    }
    GridLayout {
        Layout.fillWidth:true
        columns:desk.width<ui.px(500)?2:4
        rowSpacing:ui.px(win.compactHeight?6:8);columnSpacing:ui.px(8)
        Repeater {
            model:desk.dj.profiles
            delegate:AutoDjTile {
                required property var modelData
                controller:desk.dj
                profile:modelData
                Layout.fillWidth:true
                Layout.preferredWidth:1
            }
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap
        text:desk.dj.preset.note;color:ui.soft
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
                low:2; high:32;value:desk.dj.values.fade
                onEdited:n=>desk.dj.setOption("fade",n)
            }
        }
        RowLayout {
            Layout.fillWidth:true;Layout.preferredWidth:1
            Txt {Layout.fillWidth:true;text:qsTr("Tempo limit (±%)");color:ui.soft}
            StepBox {
                objectName:"autoDjTempo";label:qsTr("Tempo limit (±%)")
                low:0;high:8;value:desk.dj.values.sync
                onEdited:n=>desk.dj.setOption("sync",n)
            }
        }
        Flip {
            objectName:"autoDjSmart"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:qsTr("Smart order")
            on:desk.dj.values.smart&&!desk.shuffled
            onToggledTo:value=>{
                if(value&&desk.shuffled)player.shuffle=false
                desk.dj.setOption("smart",value)
            }
        }
        Flip {
            objectName:"autoDjRepeat"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:desk.program?qsTr("Loop broadcast queue"):qsTr("Loop queue")
            on:desk.dj.active||desk.program?desk.deck.repeatMode===1:desk.dj.loop
            onToggledTo:value=>desk.dj.setLoop(value)
        }
        Flip {
            objectName:"autoDjTrim"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:qsTr("Skip quiet edges")
            on:desk.dj.values.trim
            onToggledTo:value=>desk.dj.setOption("trim",value)
        }
        Flip {
            objectName:"autoDjLevel"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:qsTr("Balance loudness")
            on:desk.dj.values.level
            onToggledTo:value=>desk.dj.setOption("level",value)
        }
        Flip {
            objectName:"autoDjStems"
            Layout.fillWidth:true;Layout.preferredWidth:1
            text:qsTr("Use saved stems")
            on:desk.dj.values.stems
            onToggledTo:value=>desk.dj.setOption("stems",value)
        }
        Txt {
            Layout.fillWidth:true;Layout.preferredWidth:1
            color:desk.linked?ui.green:ui.muted
            text:!desk.dj.values.stems?qsTr("Original audio only"):
                 desk.linked?qsTr("Songs with stems · %1 / %2").arg(desk.linked).arg(desk.songs.length):
                 qsTr("No linked stems · using full tracks")
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap
        color:ui.muted;font.pixelSize:ui.sm
        visible:desk.controlling||desk.songs.length>=2
        text:desk.program&&desk.deck.broadcasting?qsTr("You are broadcasting. Listeners will hear your changes."):
            desk.dj.status.fading?qsTr("This blend is in progress. Changes apply to the next transition."):
            desk.dj.values.smart&&!desk.shuffled?qsTr("Smart order matches tempo, key and energy without changing your playlist."):
            desk.shuffled?qsTr("Shuffle sets the order. Turn on Smart order to match tempo, key and energy."):
            qsTr("Follows queue order. Auto DJ uses saved stems to keep lead vocals apart.")
    }
}
