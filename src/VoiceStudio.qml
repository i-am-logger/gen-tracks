pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:composer
    objectName:"voiceStudio"
    heading:qsTr("Create voice-over")
    targetWidth:ui.px(552)
    gap:ui.px(10)
    property var host:({})
    property var take:null
    property int takeToken:0
    property int destination:0
    property int pad:-1
    property bool cpu:false
    property bool saving:false
    signal savedRecording(int id)
    property bool exportCopy:false
    readonly property bool busy:podcast.busy
    readonly property var engine:podcast.engine(host.engine)
    readonly property bool listeningNow:!!take&&backend.broadcast.voiceId===-takeToken
    readonly property bool canRecord:!!words.text.trim()&&words.text.length<=320&&!!engine?.ready
    readonly property string proposed:words.text.trim().replace(/\s+/g," ").slice(0,60)
    readonly property var padList:[{key:-1,label:qsTr("No pad")}].concat(voiceBoard.current.pads.map((id,i)=>({
        key:i,label:(i+1)+"  ·  "+(voiceBoard.recording(id)?.meta.title||qsTr("Empty pad"))})))
    function show(list=0,slot=-1){
        if(podcast.busy){win.notice(qsTr("Finish the current speech task first."));return}
        take=null;takeToken=0
        destination=list;pad=slot;exportCopy=false
        host=Object.assign({},podcast.speakers[0]||podcast.host(0))
        const installed=podcast.enginesList.find(e=>e.ready)
        if(!podcast.engine(host.engine)?.ready&&installed)selectEngine(installed.id)
        cpu=podcast.project.cpu
        words.text="";title.text=""
        saving=false
        open()
    }
    function useTake(){
        if(!podcast.previewTrack||!podcast.previewId||busy)return
        show(win.manualPage?win.playlistId:0)
        take=podcast.previewTrack
        takeToken=podcast.previewId
        words.text=take.recipe?.lyrics||""
        host=podcast.lastSpeaker
        podcast.previewId=0
        podcast.stopSample()
    }
    function selectEngine(key){
        const engine=podcast.engine(key)
        if(engine)host=Object.assign({},host,{engine:key,voice:engine.voices[0]})
    }
    function releaseTake(){
        if(listeningNow)backend.broadcast.stopVoice()
        if(takeToken)backend.request({op:"closeEdit",token:takeToken})
        takeToken=0;take=null
    }
    function audition(){
        if(listeningNow){backend.broadcast.stopVoice();return}
        if(backend.broadcast.voiceId&&!backend.broadcast.privateVoice){
            win.notice(qsTr("Stop the live voice drop before previewing."));return
        }
        backend.equalizer.watchMonitors()
        backend.broadcast.playVoice(-takeToken,take.path,true)
    }
    function record(){
        if(busy||!canRecord)return
        releaseTake()
        podcast.stopSample()
        podcast.run({action:"sample",host:host,text:words.text.trim(),cpu:cpu,seed:podcast.project.seed},value=>{
            if(!composer.visible){backend.request({op:"closeEdit",token:podcast.token});return}
            composer.takeToken=podcast.token
            composer.take=value.track
            if(!backend.broadcast.active&&player.volume>0&&!backend.broadcast.voiceId)composer.audition()
        })
    }
    function save(){
        if(saving||!take||busy)return
        saving=true
        if(listeningNow)backend.broadcast.stopVoice()
        podcast.run({action:"saveVoice",previewToken:takeToken,title:title.text.trim()||proposed,playlist:destination||null},value=>{
            composer.saving=false
            composer.takeToken=0;composer.take=null
            if(composer.pad>=0){
                voiceBoard.assign(composer.pad,value.id)
                voiceBoard.expanded=true
            }
            const copy=composer.exportCopy
            composer.close()
            composer.savedRecording(value.id)
            win.notice(qsTr("Voice-over saved"),qsTr("Add to playlist"),()=>addDialog.show(value.track))
            if(copy)Qt.callLater(()=>exportDialog.show(value.track))
        },message=>{composer.saving=false;win.error(message)})
    }
    protect:busy
    onDismiss:if(!saving){podcast.cancel();close()}
    onAboutToHide:if(!saving)releaseTake()
    confirmText:saving?qsTr("Saving…"):take?qsTr("Save voice-over"):engine?.ready?qsTr("Generate voice"):qsTr("Set up voices")
    confirmIcon:take?"check":"mic"
    canAccept:!busy&&(take?!!title.text.trim()||!!proposed:!engine?.ready||canRecord)
    onAccepted:{
        if(take){
            const old=voiceBoard.recording(voiceBoard.current.pads[pad])
            if(old)win.ask(qsTr("Replace %1?").arg(old.meta.title),qsTr("The original recording stays in your library."),qsTr("Replace"),()=>save(),false)
            else save()
        }else if(engine?.ready)record()
        else podcast.engines()
    }
    cancelText:saving?"":busy?qsTr("Stop"):qsTr("Cancel")
    extraText:take?qsTr("Edit & retry"):""
    extraIcon:"pencil"
    onExtra:if(!busy)releaseTake()
    Txt {
        Layout.fillWidth:true
        wrapMode:Text.Wrap;color:ui.soft
        text:backend.broadcast.active?qsTr("You’re live. Previews go to your monitor only. Saving a recording never plays it on air."):
            qsTr("Write a station ID, announcement or intro. Save the take you hear.")
    }
    Field {
        id:title;objectName:"dropTitle"
        Layout.fillWidth:true
        placeholderText:composer.proposed||qsTr("Name this recording")
        maximumLength:90
        enabled:!composer.busy
    }
    Memo {
        id:words;objectName:"dropWords"
        Layout.fillWidth:true;implicitHeight:ui.px(107)
        enabled:!composer.take&&!composer.busy
        placeholder:qsTr("Type the exact words to speak.")
    }
    RowLayout {
        Layout.fillWidth:true
        visible:!composer.take
        enabled:!composer.busy
        spacing:ui.px(10)
        Pick {
            objectName:"dropEngine"
            Layout.fillWidth:true;Layout.preferredWidth:1;menuWidth:ui.px(238)
            items:podcast.enginesList.map(e=>({key:e.id,label:e.name,icon:e.ready?"mic":"download"}))
            value:composer.host.engine||""
            placeholder:qsTr("Speech engine")
            onSelected:key=>composer.selectEngine(key)
        }
        Pick {
            objectName:"dropSpeaker"
            Layout.fillWidth:true;Layout.preferredWidth:1;menuWidth:ui.px(222)
            items:(composer.engine?.voices||[]).map(id=>({key:id,label:id.replace(/_/g," ")}))
            value:composer.host.voice||""
            placeholder:qsTr("Voice")
            onSelected:key=>composer.host=Object.assign({},composer.host,{voice:key})
        }
        Pick {
            objectName:"dropSpeed"
            items:[.75,.85,.95,1,1.05,1.15,1.25,1.35].map(speed=>({key:speed,label:speed.toLocaleString(Qt.locale(),"f",2)+"×"}))
            value:composer.host.speed||1;placeholder:value+"×"
            onSelected:key=>composer.host=Object.assign({},composer.host,{speed:key})
        }
    }
    RowLayout {
        visible:!composer.take
        Layout.fillWidth:true
        Flip {text:qsTr("CPU only");on:composer.cpu;enabled:!composer.busy;onToggledTo:v=>composer.cpu=v}
        Item {Layout.fillWidth:true}
        Txt {text:words.text.length+" / 320";color:words.text.length>320?ui.orange:ui.muted;font.pixelSize:ui.sm}
    }
    RowLayout {
        visible:!!composer.take
        Layout.fillWidth:true
        enabled:!composer.busy
        Btn {
            objectName:"listenDrop"
            symbol:composer.listeningNow?"square":!player.volume?"volume-2":"headphones"
            text:composer.listeningNow?qsTr("Stop"):!player.volume?qsTr("Unmute monitor"):qsTr("Preview in headphones")
            kind:"outline"
            onClicked:if(!player.volume&&!composer.listeningNow)player.mute();else composer.audition()
        }
        Item {Layout.fillWidth:true}
        Txt {
            text:(composer.take?.meta.artist||"")+"  ·  "+ui.time(composer.take?.duration||0)
            color:ui.soft;Layout.maximumWidth:ui.px(165)
        }
    }
    Divider {Layout.fillWidth:true}
    RowLayout {
        enabled:!composer.busy
        Layout.fillWidth:true;spacing:ui.px(12)
        ColumnLayout {
            Layout.fillWidth:true;Layout.preferredWidth:1
            Tagline {text:qsTr("Playlist")}
            Pick {
                objectName:"dropPlaylist";Layout.fillWidth:true;menuWidth:width
                items:win.destinations;value:composer.destination
                placeholder:qsTr("Choose playlist")
                onSelected:key=>composer.destination=key
            }
        }
        ColumnLayout {
            Layout.fillWidth:true;Layout.preferredWidth:1
            Tagline {text:qsTr("Soundboard") }
            Pick {
                objectName:"dropDestination";Layout.fillWidth:true;menuWidth:width
                items:composer.padList;value:composer.pad
                onSelected:key=>composer.pad=key
            }
        }
    }
    Flip {
        visible:!!composer.take;enabled:!composer.busy
        Layout.fillWidth:true;text:qsTr("Export a copy after saving")
        on:composer.exportCopy;onToggledTo:value=>composer.exportCopy=value
    }
    Txt {
        visible:composer.busy;Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.active
        text:composer.saving?qsTr("Saving…"):composer.busy?podcast.label():""
    }
}
