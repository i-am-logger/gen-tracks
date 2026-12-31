pragma ComponentBehavior: Bound
import QtQuick

// A queue entry is an occurrence, distinct from a library track. This lets
// the same recording appear twice with different timing and voice cues.
Item {
    id:lineup
    objectName:"broadcastQueue"
    visible:false
    readonly property var air:backend.broadcast
    readonly property var engine:air.deck
    readonly property alias dj:mix
    AutoDj {id:mix;show:lineup}
    property int serial:0
    property int revision:0
    property int generation:0
    property var entry:null
    property var upcoming:[]
    property bool playing:false
    property bool loading:false
    property bool counted:false
    property bool mixing:false
    property bool held:false
    property bool followingPlan:false
    property real offset:0
    property real speed:1
    readonly property bool busy:playing||loading
    readonly property bool broadcasting:air.active
    readonly property int repeatMode:station.loop?1:0
    readonly property int idNow:entry?.id||0
    readonly property var current:track(entry)
    readonly property var first:current||track(upcoming[0])
    readonly property bool hasSong:!!first
    readonly property real position:playing?engine.position:offset
    readonly property real fraction:current?.duration?Math.min(1,position/current.duration):0
    readonly property int locked:mixing&&engine.dj.fading?engine.dj.next||0:0
    readonly property int nextKey:locked||upcoming[0]?.key||0
    readonly property real remaining:duration(upcoming)
    readonly property bool hasSpeech:[entry].concat(upcoming).some(e=>e?.cues?.length||track(e)?.meta.kind==="speech")
    readonly property var saved:(entry?[entry].concat(upcoming):upcoming).map(e=>
        e.cues?.length?{id:e.id,cues:e.cues}:e.id)
    onUpcomingChanged:{
        if(followingPlan)return
        ++revision
        if(mixing)mix.changed()
    }
    onEntryChanged:++revision

    function track(e){
        const t=e&&win.trackMap[e.id]
        return t&&!t.meta.trashed&&t.meta.review!=="archive"?t:null
    }
    function duration(items){
        // Intro and outro cues overlap the song. Only separate breaks add time.
        let length=0
        for(const e of items){
            length+=track(e)?.duration||0
            for(const c of e.cues||[]){
                if(c.placement==="before"||c.placement==="after")length+=track({id:c.voice})?.duration||0
            }
        }
        return length
    }
    function create(id,cues=[]){
        return {key:++serial,id:id,cues:cues}
    }
    function copyCue(c){
        if(!Number.isSafeInteger(c?.voice)||track({id:c.voice})?.meta.kind!=="speech"||
           !["before","after","intro","outro"].includes(c.placement)||
           !Number.isFinite(c.gain)||c.gain< -36||c.gain>6||
           !Number.isFinite(c.duck)||c.duck<0||c.duck>30)return null
        return {voice:c.voice,placement:c.placement,gain:c.gain,duck:c.duck}
    }
    function restore(list){
        if(entry||upcoming.length||!list||typeof list.map!=="function")return
        const items=[]
        for(const raw of list){
            const id=typeof raw==="number"?raw:raw?.id
            if(!Number.isSafeInteger(id)||!track({id:id}))continue
            const cues=typeof raw?.cues?.map==="function"?Array.from(raw.cues,copyCue).filter(Boolean):[]
            items.push(create(id,cues))
        }
        upcoming=items
    }
    function reconcile(){
        const next=upcoming.filter(e=>!!track(e))
        if(next.length!==upcoming.length)upcoming=next
        if(entry&&!current)advance(busy,false)
        else if(mixing)mix.changed()
    }
    function forList(list){
        // Copy the placement instructions, never the audio paths. Later
        // edits to a saved playlist cannot silently reorder a live show.
        if(!list)return []
        const linked={},placed=new Set()
        for(const c of list.cues||[]){
            if(track({id:c.voice})?.meta.kind!=="speech")continue
            placed.add(c.voice)
            const cue=copyCue(c)
            if(!cue||!mix.song(track({id:c.anchor})))continue
            if(!linked[c.anchor])linked[c.anchor]=[]
            linked[c.anchor].push(cue)
        }
        return Array.from(list.members).filter(id=>!placed.has(id)&&track({id:id}))
            .map(id=>({id:id,cues:linked[id]||[]}))
    }
    function change(next,message,stopLoop=false){
        const prior=upcoming,loop=station.loop
        if(stopLoop)station.loop=false
        upcoming=next
        const token=revision
        win.notice(message,qsTr("Undo"),()=>{
            if(revision!==token||locked){
                win.notice(qsTr("Playback has moved on. The live queue was kept."))
                return
            }
            if(stopLoop)station.loop=loop
            upcoming=prior.filter(e=>!!track(e))
        })
    }
    function append(items){
        const add=items.filter(e=>!!track(e)).map(e=>create(e.id,e.cues||[]))
        if(!add.length){win.notice(qsTr("This playlist has no playable tracks."));return false}
        change(upcoming.concat(add),add.length===1?qsTr("Added to broadcast queue · %1").arg(track(add[0]).meta.title):
            qsTr("Added %Ln items to the broadcast queue","",add.length))
        return true
    }
    function addTrack(t){return !!t&&append([{id:t.id}])}
    function addList(p){return append(forList(p))}
    function addNext(t){
        if(!t||locked||!track(t))return
        if(mix.active&&mix.values.smart&&mix.song(t))mix.setOption("smart",false)
        change([create(t.id)].concat(upcoming),qsTr("Playing next · %1").arg(t.meta.title))
    }
    function remove(key){
        if(key===locked||!upcoming.some(e=>e.key===key))return
        change(upcoming.filter(e=>e.key!==key),qsTr("Removed from broadcast queue"))
    }
    function clear(){
        if(!upcoming.length||locked)return
        change([],qsTr("Cleared upcoming items"),true)
    }
    function move(key,index){
        const next=upcoming.slice(),from=next.findIndex(e=>e.key===key)
        if(from<0||from===index||index<0||index>=next.length||locked)return
        next.splice(index,0,next.splice(from,1)[0])
        // A presenter choosing the order takes precedence over smart sorting.
        if(mix.active&&mix.values.smart)mix.setOption("smart",false)
        change(next,qsTr("Updated broadcast order"))
    }
    function preview(t){
        if(!t)return
        backend.equalizer.watchMonitors()
        if(!backend.equalizer.monitorAvailable){
            win.notice(qsTr("Connect headphones or choose another monitor output."));return
        }
        if(!player.volume){
            win.notice(qsTr("Private preview is muted."),qsTr("Unmute"),()=>{if(!player.volume)player.mute()})
            return
        }
        if(air.privateVoice)air.stopVoice()
        if(player.idNow===t.id&&player.sound&&player.playing){player.sound.pause();return}
        if(!autoDj.active&&player.idNow===t.id&&player.sound&&!player.failed){
            player.toggle(t,[t]);return
        }
        autoDj.disable(false)
        player.play(t,0,[t])
    }

    // Cue points and full tracks use separate lanes. The DJ worker only
    // sees consecutive songs, so a spoken break cannot be skipped or mixed.
    function mixItem(e,links){
        const t=track(e),item=mix.item(t,links)
        item.id=e.key
        for(const c of e.cues||[]){
            const voice=track({id:c.voice})
            if(voice?.meta.kind==="speech")
                item.voices.push({id:voice.id,path:voice.path,duration:voice.duration,
                    placement:c.placement,gain:c.gain,duck:c.duck})
        }
        return item
    }
    function songs(){
        const pool=entry?[entry].concat(upcoming):upcoming
        return pool.map(e=>track(e)).filter(t=>mix.song(t))
    }
    function find(key){
        return track(upcoming.find(e=>e.key===key))
    }
    function mixQueue(){
        const links=mix.stemLinks(),items=[]
        if(current)items.push(mixItem(entry,links))
        for(const e of upcoming){
            if(!mix.song(track(e)))break
            items.push(mixItem(e,links))
        }
        // Repeating adds a fresh occurrence to the tail at each handoff.
        return {settings:Object.assign({},mix.settings,{repeat:0}),tracks:items}
    }
    function setDj(value){
        if(value===mix.active)return true
        if(value&&songs().length<2){
            win.notice(qsTr("Choose at least two playable songs."));return false
        }
        const at=position
        mix.active=value
        if(!value)speed=1
        if(!entry&&value)toggleCurrent()
        else if(current&&mix.song(current)){
            if(busy)begin(at)
            else {engine.halt();held=false;mixing=false;offset=at}
        }
        return true
    }
    function begin(seconds=0){
        if(!current)return
        ++generation
        engine.halt()
        playing=false;loading=true;held=false;offset=seconds
        mixing=mix.active&&mix.song(current)
        if(mixing){
            mix.skipped=0
            const next=mixQueue()
            engine.playDj(current.path,seconds,{radio:true,track:next.tracks[0],speed:speed,queue:next})
        }else if(entry.cues?.length){
            const req=mix.straight(current,null)
            req.track=mixItem(entry,{})
            engine.playDj(current.path,seconds,req)
        }else engine.playFile(current.path,seconds,current.meta.kind==="speech")
    }
    function seek(fraction){
        if(!current||locked||!current.duration)return
        const at=Math.max(0,Math.min(current.duration-.01,fraction*current.duration))
        if(busy)begin(at)
        else {engine.halt();held=false;offset=at}
    }
    function pause(){
        ++generation
        if(!busy)return
        offset=position
        // A pending decoder can still emit started. Cancel that load rather
        // than suspending an audio sink which has not started yet.
        held=playing&&engine.holdBlend(false)
        playing=false;loading=false
        if(!held)engine.halt()
    }
    function toggleCurrent(){
        if(busy){pause();return}
        if(!current){advance(true,false);return}
        if(held&&engine.resumeBlend()){held=false;playing=true;return}
        begin(offset)
    }
    function advance(run=true,recycle=true){
        ++generation
        const next=upcoming.filter(e=>!!track(e))
        if(recycle&&entry&&current&&station.loop)next.push(create(entry.id,entry.cues))
        engine.halt()
        held=false;playing=false;loading=false;mixing=false;offset=0;speed=1;counted=false
        entry=next.shift()||null
        upcoming=next
        if(!entry){mix.active=false;return}
        if(run)begin()
    }
    function skip(){
        if(!upcoming.length)return
        const i=upcoming.findIndex(e=>e.key===nextKey)
        if(i>0){
            const list=upcoming.slice()
            list.unshift(list.splice(i,1)[0])
            upcoming=list
        }
        advance(busy)
    }
    function count(){
        if(counted||!current)return
        counted=true
        backend.request({op:"played",id:idNow})
    }
    function followPlan(){
        // Keep the first visible row aligned with Smart order. This is a
        // display of the worker's own choice, not a request to plan again.
        const next=engine.dj.next
        if(!mixing||!mix.values.smart||!next||engine.dj.id!==entry?.key)return
        const i=upcoming.findIndex(e=>e.key===next)
        if(i<1||upcoming.slice(0,i).some(e=>!mix.song(track(e))))return
        const rows=upcoming.slice()
        rows.unshift(rows.splice(i,1)[0])
        followingPlan=true
        upcoming=rows
        followingPlan=false
    }
    function handoff(key,initial){
        if(!mixing||!entry||entry.key===key)return
        const list=upcoming.slice(),i=list.findIndex(e=>e.key===key)
        if(i<0){advance(busy,false);return}
        const incoming=list.splice(i,1)[0]
        if(!initial&&station.loop&&current)list.push(create(entry.id,entry.cues))
        entry=incoming;upcoming=list
        counted=false
        count()
    }
    Connections {
        target:lineup.engine
        function onStarted(){
            lineup.loading=false;lineup.playing=true
            if(!lineup.mixing)lineup.count()
        }
        function onDjChanged(){
            if(lineup.mixing&&lineup.engine.dj.speed>0)lineup.speed=lineup.engine.dj.speed
            lineup.followPlan()
        }
        function onHandoff(id,newPass,initial){
            lineup.handoff(id,initial)
            if(initial)lineup.count()
        }
        function onEnded(){
            const token=lineup.generation
            lineup.playing=false;lineup.loading=false
            Qt.callLater(()=>{if(token===lineup.generation)lineup.advance()})
        }
        function onFailure(message){
            const token=lineup.generation
            lineup.playing=false;lineup.loading=false
            win.notice(qsTr("Broadcast playback failed. %1").arg(message))
            Qt.callLater(()=>{
                if(token!==lineup.generation)return
                if(lineup.engine.supported())lineup.advance(true,false)
                else {mix.active=false;lineup.mixing=false;lineup.offset=0}
            })
        }
    }
}
