pragma ComponentBehavior: Bound
import QtQuick

// Only preferences survive app restarts. Enabling the second deck and
// selecting a source are deliberate playback actions in this session.
Item {
    id: mix
    visible:false
    property var show:null
    readonly property var deck:show||player
    readonly property var engine:show?show.engine:backend.equalizer
    property bool active:false
    property string mode:"balanced"
    property var edits:({})
    property bool loop:true
    property int priorRepeat:0
    property var heard:[]
    property int skipped:0
    // Bass is the fraction of the overlap devoted to the bass exchange.
    // Vocal is the instant (0..1) where the lead changes hands.
    readonly property var profiles:[
        {id:"balanced",label:qsTr("Balanced"),color:"#74dcc1",fade:8,sync:3,beats:4,bass:.36,vocal:.50,energy:.52,
            note:qsTr("Even levels and a gentle bass handoff for mixed playlists.")},
        {id:"edm",label:qsTr("EDM"),color:"#70baff",fade:16,sync:6,beats:8,bass:.18,vocal:.45,energy:.82,
            note:qsTr("Long beat-aligned blends with a tight bass swap.")},
        {id:"festival",label:qsTr("Festival"),color:"#ff996c",fade:8,sync:7,beats:4,bass:.12,vocal:.36,energy:.96,smart:true,
            note:qsTr("Fast bass swaps and an early lead change. Smart order favors high energy.")},
        {id:"lounge",label:qsTr("Lounge"),color:"#ffd687",fade:18,sync:2,beats:4,bass:.72,vocal:.58,energy:.28,
            note:qsTr("Soft, unhurried fades with minimal tempo changes.")},
        {id:"house",label:qsTr("House"),color:"#ad9bff",fade:24,sync:5,beats:8,bass:.28,vocal:.56,energy:.66,
            note:qsTr("Extended rhythmic overlaps for a steady groove.")},
        {id:"pop",label:qsTr("Pop"),color:"#ff94c5",fade:5,sync:3,beats:2,bass:.48,vocal:.60,energy:.61,
            note:qsTr("Short fades leave space for the outgoing vocal.")},
        {id:"hiphop",label:qsTr("Hip-hop"),color:"#c3e974",fade:4,sync:5,beats:2,bass:.20,vocal:.50,energy:.62,
            note:qsTr("Quick vocal exchanges and half-time beat matching.")},
        {id:"ambient",label:qsTr("Ambient"),color:"#94d6fa",fade:30,sync:0,beats:0,bass:1,vocal:.50,energy:.15,
            note:qsTr("Slow, spacious blends at the original tempo.")}
    ]
    readonly property var preset:profiles.find(p=>p.id===mode)||profiles[0]
    readonly property var values:Object.assign({level:true,trim:true,stems:true,smart:false},preset,edits[mode]||{})
    readonly property var saved:({mode:mode,edits:edits,loop:loop})
    readonly property var status:engine.dj
    readonly property bool live:active&&!!status.id&&(!show||show.mixing)
    readonly property var next:live&&status.next?(show?show.find(status.next):win.trackMap[status.next]||null):null
    readonly property bool canMix:!!next&&deck.playing&&!status.fading
    readonly property real progress:live&&status.fading&&status.span>0?
        Math.min(1,Math.max(0,(deck.position-status.start)/(status.span*status.speed))):0
    readonly property int repeatMode:show?show.repeatMode:win.party?1:player.repeatMode
    readonly property var settings:({
        fade:values.fade,sync:values.sync,beats:preset.beats,
        bass:preset.bass,vocal:preset.vocal,energy:preset.energy,
        smart:values.smart&&(!!show||!player.shuffle),trim:values.trim,level:values.level,
        stems:values.stems,repeat:repeatMode
    })
    onSavedChanged:if(win.ready)draftTimer.restart()
    onSettingsChanged:if(active)refresh.restart()
    onStatusChanged:{
        if(!active||!status.id||!status.skipped||status.skipped<=skipped)return
        skipped=status.skipped
        win.notice(qsTr("Auto DJ skipped silent or unavailable audio."))
    }

    function clean(input) {
        const out={}
        if(!input)return out
        for(const key of ["level","smart","stems","trim"])if(typeof input[key]==="boolean")out[key]=input[key]
        if(Number.isInteger(input.fade)&&input.fade>=2&&input.fade<=32)out.fade=input.fade
        if(Number.isInteger(input.sync)&&input.sync>=0&&input.sync<=8)out.sync=input.sync
        return out
    }
    function restore(value) {
        if(!value||active)return
        const map={}
        for(const p of profiles){
            const custom=clean(value.edits?.[p.id])
            if(Object.keys(custom).length)map[p.id]=custom
        }
        edits=map
        mode=profiles.some(p=>p.id===value.mode)?value.mode:"balanced"
        loop=value.loop!==false
    }
    function setOption(key,value) {
        const map=Object.assign({},edits)
        const custom=Object.assign({},map[mode]||{})
        custom[key]=value
        map[mode]=clean(custom)
        edits=map
    }
    function resetProfile(){
        const map=Object.assign({},edits)
        delete map[mode]
        edits=map
    }
    function song(t) {return !!t&&!t.meta.kind&&!t.meta.trashed&&t.meta.review!=="archive"&&!t.dj&&!t.stem}
    function pool(id) {
        if(show)return show.songs()
        const list=id?win.playlists.find(p=>p.id===id):null
        if(id&&!list)return []
        const ids=list?list.members:player.order
        return (list||ids.length?ids.map(n=>win.trackMap[n]):win.activeTracks).filter(song)
    }
    function stemLinks(){
        const links={}
        if(!values.stems)return links
        for(const part of win.tracks){
            const parent=part.recipe?.parent
            if(!parent||part.source!=="stem"||!["vocals","bass"].includes(part.stem)||
               part.meta.trashed||part.meta.review==="archive")continue
            const original=win.trackMap[parent]
            if(!original||Math.abs(part.duration-original.duration)>.15)continue
            const linked=links[parent]||(links[parent]={})
            const role=part.stem==="vocals"?"vocal":"bass"
            if(!linked[role]||part.id>linked[role].id)linked[role]=part
        }
        return links
    }
    // Placements follow their songs in smart order. Unscheduled speech
    // plays as its own row normally and becomes a break for Auto DJ.
    function makePlan(id,dj){
        const list=id?win.playlists.find(p=>p.id===id):null
        const linked={},placed=new Set()
        const add=(anchor,t,placement,gain=0,duck=12)=>{
            if(!linked[anchor])linked[anchor]=[]
            linked[anchor].push({id:t.id,path:t.path,duration:t.duration,placement:placement,gain:gain,duck:duck})
        }
        for(const cue of list?.cues||[]){
            const voice=win.trackMap[cue.voice]
            if(voice?.meta.kind!=="speech")continue
            // A hidden or missing anchor must never turn a placed clip into an unscheduled break.
            placed.add(voice.id)
            if(!song(win.trackMap[cue.anchor]))continue
            if(!voice.meta.trashed&&voice.meta.review!=="archive")add(cue.anchor,voice,cue.placement,cue.gain,cue.duck)
        }
        // Only a deliberately assembled playlist opts into speech. Never
        // insert arbitrary library recordings when mixing All tracks.
        if(dj&&list&&!list.rule){
            let prior=0
            const opening=[]
            for(const n of list.members){
                const t=win.trackMap[n]
                if(!t||t.meta.trashed||t.meta.review==="archive")continue
                if(song(t)){
                    if(!prior)for(const clip of opening)add(n,clip,"before")
                    prior=n
                }else if(!placed.has(n)&&t.meta.kind==="speech"){
                    if(prior)add(prior,t,"after")
                    else opening.push(t)
                }
            }
        }
        return {linked:linked,placed:placed}
    }
    function item(t,parts,plan) {
        const linked=parts[t.id]
        return {id:t.id,path:t.path,duration:t.duration,bpm:Math.min(999,Math.max(0,Math.round(t.meta.bpm||0))),
            key:t.meta.key||"",vocal:linked?.vocal?.path||"",bass:linked?.bass?.path||"",
            vocal_gain:linked?.vocal?.stem_gain||1,bass_gain:linked?.bass?.stem_gain||1,
            voices:plan?.linked[t.id]||[]}
    }
    function queue(links,plan=makePlan(player.cuePlaylist,true)) {
        return {settings:settings,tracks:player.order.map(id=>win.trackMap[id]).filter(song).map(t=>item(t,links,plan))}
    }
    function straight(t,plan){
        const defaults=Object.assign({},settings,{trim:false,level:false,stems:false,smart:false,repeat:0})
        return {radio:true,straight:true,track:item(t,{},plan),queue:{settings:defaults,tracks:[]}}
    }
    function request(t,speed) {
        skipped=0
        const links=stemLinks()
        const plan=makePlan(player.cuePlaylist,true)
        return {radio:true,track:item(t,links,plan),speed:speed,history:heard,queue:queue(links,plan)}
    }
    function changed() { if(active)refresh.restart() }
    Timer {
        id:refresh;interval:50
        onTriggered:{
            if(!mix.active)return
            if(mix.show){
                if(mix.show.mixing&&mix.show.current)mix.engine.djCommand({queue:mix.show.mixQueue()})
            }else if(player.sound?.mixing)mix.engine.djCommand({queue:mix.queue(mix.stemLinks())})
        }
    }
    function remember(id,reset) {
        if(!active)return
        if(reset)heard=[]
        if(!heard.includes(id))heard=heard.concat([id])
    }
    function mixNow(){
        if(canMix)engine.djCommand({mix:true})
    }
    function setLoop(value){
        if(show){station.loop=value;return}
        if(active)player.repeatMode=value?1:0
        loop=value
    }
    function start(id) {
        if(show)return show.setDj(true)
        const tracks=pool(id)
        if(tracks.length<2){win.notice(qsTr("Choose at least two playable songs."));return false}
        if(!backend.equalizer.supported()){
            win.error(qsTr("Auto DJ needs a 48 kHz stereo audio output. Check your playback device."))
            return false
        }
        const reuse=player.idNow&&player.sound&&tracks.some(t=>t.id===player.idNow)&&(!id||id===player.sourcePlaylist)
        if(!active){
            priorRepeat=player.repeatMode
            player.repeatMode=loop?1:0
            active=true
        }
        heard=[]
        win.stopMonitor()
        if(reuse){
            player.sound.changeMode(true)
        }else{
            player.play(tracks[0],0,tracks,id)
        }
        return active
    }
    function disable(continuePlaying=true){
        if(show){show.setDj(false);return}
        if(!active)return
        active=false
        refresh.stop()
        heard=[]
        player.repeatMode=priorRepeat
        if(continuePlaying&&player.sound?.mixing)player.sound.changeMode(false)
    }
    function retryPrevious(){
        if(!active||heard.length<2)return false
        for(let i=heard.indexOf(player.idNow);i>0;--i){
            if(!player.order.includes(heard[i-1])||!song(win.trackMap[heard[i-1]]))continue
            heard=heard.slice(0,i)
            player.play(win.trackMap[heard[i-1]],0)
            return true
        }
        return false
    }
}
