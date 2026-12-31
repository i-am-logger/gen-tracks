pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Only clip IDs, board names and the layout are saved. Playback, auditions
// and requests to play after the current track never survive a session.
Item {
    id:board
    visible:false
    readonly property var air:backend.broadcast
    readonly property bool managing:win.page==="media"&&collection.media.mediaKind==="speech"&&collection.media.scope==="active"
    property var boards:[{name:"",pads:[0,0,0,0,0,0]}]
    property int index:0
    readonly property var current:boards[index]||boards[0]
    readonly property string name:current.name||qsTr("Main")
    readonly property var saved:({index:index,boards:boards,expanded:expanded})
    onSavedChanged:if(win.ready)backend.request({op:"voiceBoards",value:saved})
    readonly property var speech:win.activeTracks.filter(t=>t.meta.kind==="speech")
    readonly property var onDeck:win.findTrack(air.voiceId)
    readonly property var cue:win.findTrack((air.active||station.viewing?air.deck:backend.equalizer).dj.voice||0)
    readonly property bool ready:current.pads.some(id=>!!recording(id))
    property bool expanded:false
    property bool headphones:false
    property int pending:0
    onScheduledChanged:if(pending&&!scheduled)cancelQueue()
    property int afterId:0
    property int resumeId:0
    property int resumeClip:0
    property bool continueDj:false
    readonly property var scheduled:recording(pending)
    readonly property var colors:[ui.active,ui.blue,ui.pink,ui.orange,ui.green,ui.blue]
    function recording(id){
        const t=win.findTrack(id)
        return t&&!t.meta.trashed&&t.meta.review!=="archive"?t:null
    }
    function restore(data){
        // A QVariantList from the desktop bridge is a Qt sequence, not
        // necessarily an Array. Copy the values into plain JS arrays.
        if(!data?.boards||typeof data.boards.map!=="function")return
        const clean=Array.from(data.boards).filter(b=>b&&typeof b.name==="string"&&typeof b.pads?.length==="number")
            .map(b=>({name:b.name.slice(0,48),pads:Array.from({length:6},(_,i)=>Number.isSafeInteger(b.pads[i])&&b.pads[i]>0?b.pads[i]:0)}))
        if(!clean.length)return
        expanded=data.expanded===true
        boards=clean
        index=Number.isInteger(data.index)&&data.index>=0&&data.index<clean.length?data.index:0
    }
    function title(i){return boards[i]?.name||qsTr("Main")}
    function rename(value,create){
        const all=boards.slice()
        if(create)all.push({name:value.trim(),pads:[0,0,0,0,0,0]})
        else all[index]={name:value.trim(),pads:current.pads}
        boards=all
        if(create)index=all.length-1
    }
    function remove(){
        if(boards.length<=1)return
        const all=boards.slice()
        all.splice(index,1)
        index=0;boards=all
    }
    function assign(slot,id){
        if(slot<0||slot>=6||id&&!recording(id))return
        const pads=current.pads.slice()
        pads[slot]=id
        const all=boards.slice()
        all[index]={name:current.name,pads:pads}
        boards=all
    }
    function place(slot,id){
        const old=recording(current.pads[slot])
        if(old&&old.id!==id){
            const target=index
            win.ask(qsTr("Replace %1?").arg(old.meta.title),qsTr("The original recording stays in your library."),qsTr("Replace"),
                ()=>{if(index===target)assign(slot,id)},false)
        }else assign(slot,id)
    }
    function boardMenu(anchor){
        const rows=boards.map((b,i)=>({key:i,label:title(i),selected:i===index,icon:"layout-grid"}))
        rows.push({line:true},{key:"new",label:qsTr("New soundboard"),icon:"plus"},
            {key:"rename",label:qsTr("Rename soundboard"),icon:"pencil"})
        if(boards.length>1)rows.push({key:"delete",label:qsTr("Delete soundboard"),icon:"trash-2",danger:true})
        options.show(anchor,rows,k=>{
            if(typeof k==="number")index=k
            else if(k==="delete")win.ask(qsTr("Delete %1?").arg(name),qsTr("All recordings stay in your library."),qsTr("Delete"),()=>remove())
            else boardName.show(k==="new")
        },ui.px(258))
    }
    function play(t,privateOnly=false){
        if(!t)return
        if(air.voiceId===t.id&&air.privateVoice===privateOnly){air.stopVoice();return}
        if(air.voiceId&&!air.privateVoice&&privateOnly){
            win.notice(qsTr("Stop the live voice drop before previewing."));return
        }
        if(!privateOnly&&pending===t.id)cancelQueue()
        if(privateOnly||!air.active)backend.equalizer.watchMonitors()
        if(!air.active&&!station.monitorLevel&&!privateOnly){
            win.notice(qsTr("Your monitor is muted."),qsTr("Unmute monitor"),()=>{if(!station.monitorLevel)station.muteMonitor()})
        }
        air.playVoice(t.id,t.path,privateOnly)
    }
    function fire(slot){
        const t=recording(current.pads[slot])
        if(t)play(t,headphones||air.privateVoice)
        else voicePicker.choose(slot)
    }
    function queue(t){
        if(!t||!player.playing||autoDj.status.fading)return
        afterId=player.idNow
        pending=t.id
        if(autoDj.active)backend.equalizer.djCommand({reserve:afterId})
    }
    function cancelQueue(){
        if(pending&&autoDj.active&&player.idNow===afterId)backend.equalizer.djCommand({reserve:0})
        pending=0;afterId=0
    }
    function finalBreak(id){
        if(!pending||afterId!==id)return
        const t=scheduled
        cancelQueue()
        if(t)air.playVoice(t.id,t.path,false)
    }
    function cancelContinuation(){resumeId=0;resumeClip=0;continueDj=false}
    function boundary(oldId,dj){
        if(!pending||afterId!==oldId)return false
        const t=scheduled
        cancelQueue()
        if(!t)return false
        air.stopVoice()
        if(dj)player.sound.pause(true)
        resumeId=player.idNow
        resumeClip=t.id
        continueDj=dj
        if(air.playVoice(t.id,t.path,false))return true
        cancelContinuation()
        if(dj)player.sound.resume()
        return false
    }
    function padMenu(anchor,i){
        const t=recording(current.pads[i])
        if(!t){voicePicker.choose(i);return}
        const program=air.active||station.viewing
        options.show(anchor,[
            {key:"play",icon:"radio",label:air.active?qsTr("Play on air"):qsTr("Play now")},
            {key:"listen",icon:"headphones",label:qsTr("Preview in headphones")},
            {key:"later",icon:"list-end",label:!program&&pending===t.id?qsTr("Cancel queued voice"):qsTr("After current track"),
                disabled:program?(!showQueue.current||!!showQueue.locked):pending!==t.id&&(!player.playing||!!autoDj.status.fading)},
            {key:"queue",icon:"list-plus",label:qsTr("Add to broadcast queue")},
            {key:"list",icon:"list-plus",label:qsTr("Add to playlist")},
            {line:true},{key:"change",icon:"replace",label:qsTr("Change clip")},
            {key:"remove",icon:"x",label:qsTr("Clear pad")}],k=>{
            if(k==="play"||k==="listen")play(t,k==="listen")
            if(k==="change")voicePicker.choose(i)
            if(k==="list")addDialog.show(t)
            if(k==="queue")showQueue.addTrack(t)
            if(k==="later"){if(program)showQueue.addNext(t);else if(pending===t.id)cancelQueue();else queue(t)}
            if(k==="remove")assign(i,0)
        },ui.px(248))
    }
    function cleanup(){
        // Going live must never silently switch a private pad to the stream.
        cancelQueue()
        air.stopVoice()
    }
    Connections {
        target:board.air
        function onVoiceEnded(id){
            if(!board.resumeId||board.resumeClip!==id)return
            const saved=board.resumeId,dj=board.continueDj
            board.cancelContinuation()
            Qt.callLater(()=>{
                if(player.idNow!==saved||player.playing||!player.sound)return
                if(dj){if(autoDj.active)player.sound.resume()}
                else player.skip(1,true)
            })
        }
    }
    Modal {
        id:boardName
        objectName:"boardName"
        property bool create:false
        function show(fresh){
            create=fresh
            field.text=fresh?"":board.name
            open()
        }
        targetWidth:ui.px(410)
        heading:create?qsTr("New soundboard"):qsTr("Rename soundboard")
        confirmText:create?qsTr("Create"):qsTr("Save")
        canAccept:!!field.text.trim()&&!board.boards.some((b,i)=>(i!==board.index||create)&&board.title(i).toLowerCase()===field.text.trim().toLowerCase())
        onAccepted:{board.rename(field.text,create);close()}
        onOpened:field.forceActiveFocus()
        Field {id:field;objectName:"soundboardName";maximumLength:48;Layout.fillWidth:true;placeholderText:qsTr("Soundboard name")
            onAccepted:if(boardName.canAccept)boardName.accepted()}
    }
}
