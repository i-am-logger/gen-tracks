import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: playerBar
    objectName: "player"
    property int idNow: 0
    property int sourcePlaylist: 0
    // Sorted and filtered queues keep their own order but still use the
    // voice placements of the playlist they came from.
    property int cuePlaylist: 0
    property var order: []
    property var originalOrder: []
    property bool shuffle: false
    property int repeatMode: 0
    readonly property bool broadcasting:backend.broadcast.active
    readonly property bool atDesk:win.page==="broadcast"
    readonly property bool privateMode:atDesk||broadcasting||showQueue.busy
    readonly property string muteHint:privateMode?(volume===0?qsTr("Unmute preview"):qsTr("Mute preview")):
        volume===0?qsTr("Unmute"):qsTr("Mute")
    onRepeatModeChanged:if(autoDj.active&&repeatMode!==2)autoDj.loop=repeatMode===1
    onOrderChanged:autoDj.changed()
    property real volume: 0.72
    property real unmuted: 0.72
    property bool failed: false
    readonly property var sound: loader.item
    readonly property var current: win.availableTracks.find(t=>t.id===idNow) || (win.isCollection && !collection.bin && collection.rows.length ? collection.first : win.activeTracks[0]) || null
    readonly property bool playing: !!sound && sound.playing
    readonly property real position: sound && current && sound.trackId===current.id ? sound.position : 0
    readonly property real fraction: current && current.duration>0 ? position/current.duration : 0
    readonly property bool compact: width<ui.px(1150)
    readonly property bool narrow: win.narrowWindow||width<ui.px(920)
    readonly property bool tight: width<ui.px(720)
    readonly property bool hasSong: !!current
    color: ui.light ? "#ffffff" : ui.mix(ui.side,ui.ink,0.032)
    implicitHeight: ui.barHeight(win.compactHeight ? 62 : win.shortWindow ? 74 : 88)
    function showMore(anchor) {
        const buttons=[shuffleButton,repeatButton,eqButton,partyButton,fullButton,miniButton,infoButton]
        const entries=buttons.filter(b=>!b.visible).map(b=>({
            key:b,label:b.hint,icon:b.symbol,disabled:!b.enabled,selected:b.active
        }))
        options.show(anchor,entries,button=>button.click(),ui.px(228),true)
    }
    readonly property var mediaStatus: ({
        id:current && idNow===current.id && !failed ? idNow : 0,
        playing:playing,available:hasSong,duration:current?current.duration:0,
        title:current?current.meta.title:"",artist:current?current.meta.artist:"",
        album:current?current.meta.album:"",genre:current?current.meta.genre:"",
        repeat:win.party?1:repeatMode,shuffle:shuffle,volume:volume
    })
    onMediaStatusChanged:backend.media.update(mediaStatus)
    onPositionChanged:backend.media.clock(position,false)
    Connections {
        target:backend.media
        function onControl(action,value){
            if(action==="raise"){if(!win.fullView)win.showNormal();win.raise();win.requestActivate();return}
            if(action==="shuffle"){playerBar.shuffle=value;return}
            if(action==="repeat"){playerBar.repeatMode=value;return}
            if(action==="volume"){playerBar.volume=value;return}
            for(const preview of [audioEditor,changeDialog,stemsDialog,timingDialog]) {
                if(!preview.visible)continue
                if(preview.sound&&["toggle","pause","stop"].includes(action))preview.sound.pause()
                return
            }
            if(compareDialog.visible) {
                if(action==="toggle" || (action==="play"&&!compareDialog.playing))compareDialog.toggle()
                else if(action==="pause"||action==="stop")compareDialog.stopBoth()
                return
            }
            if(["pause","stop","toggle"].includes(action)){
                if(win.monitoring){win.stopMonitor();return}
                if(referenceDialog.sound && referenceDialog.sound.playing){referenceDialog.sound.pause();return}
            }
            if(referenceDialog.visible || !playerBar.current)return
            switch(action){
            case "toggle":playerBar.toggleCurrent();break
            case "play":if(!playerBar.playing)playerBar.toggleCurrent();break
            case "pause":if(playerBar.playing)playerBar.sound.pause();break
            case "stop":playerBar.stop();break
            case "next":playerBar.skip(1,false);break
            case "previous":playerBar.skip(-1,false);break
            case "seek":
                if(playerBar.position+value>playerBar.current.duration)playerBar.skip(1,false)
                else playerBar.jump(value)
                break
            case "position":playerBar.seekTrack(playerBar.current,value/playerBar.current.duration);break
            }
        }
    }
    function permute(values,start) {
        const array=values.filter(i=>i!==start)
        for(let i=array.length-1;i>0;i--) {
            let j=Math.floor(Math.random()*(i+1))
            let val=array[i];array[i]=array[j];array[j]=val
        }
        if(start)array.unshift(start)
        return array
    }
    function refreshOrder() {
        if(!sourcePlaylist)return
        const p=win.playlists.find(pl=>pl.id===sourcePlaylist)
        if(!p){if(autoDj.active)stop();else {sourcePlaylist=0;cuePlaylist=0}return}
        const plan=autoDj.makePlan(p.id,false)
        const available=p.members.filter(id=>!plan.placed.has(id)&&win.trackMap[id] && !win.trackMap[id].meta.trashed && win.trackMap[id].meta.review!=="archive")
        if(win.party&&!available.length){
            stop()
            win.leaveStage()
            return
        }
        originalOrder=available
        if(shuffle){
            const before=new Set(order)
            const existing=new Set(available)
            order=order.filter(id=>existing.has(id)).concat(permute(available.filter(id=>!before.has(id)),0))
        } else order=available
    }
    function firstIn(songs,id){
        if(!id||!songs.length)return songs[0]
        const placed=autoDj.makePlan(id,false).placed
        return songs.find(t=>!placed.has(t.id))||songs[0]
    }
    function play(track, at, songs,listId=0) {
        if(!track || track.meta.trashed)return
        voiceBoard.cancelContinuation()
        if(voiceBoard.pending)voiceBoard.cancelQueue()
        if(autoDj.active&&!autoDj.song(track))autoDj.disable(false)
        win.stopMonitor()
        if(songs){
            const shelf=collection.inPlaylist&&songs===collection.rows
            sourcePlaylist=listId||(shelf&&!collection.hasFilter&&collection.sortMode==="position"?win.playlistId:0)
            cuePlaylist=listId||(shelf?win.playlistId:0)
            if(cuePlaylist){
                const plan=autoDj.makePlan(cuePlaylist,false)
                if(plan.placed.has(track.id)){
                    // Explicitly playing the recording itself is a solo audition.
                    sourcePlaylist=0;cuePlaylist=0;songs=[track]
                }else songs=songs.filter(t=>!plan.placed.has(t.id))
            }
            originalOrder=songs.map(t=>t.id)
            order=shuffle?permute(originalOrder,track.id):originalOrder
            if(autoDj.active)autoDj.heard=[]
        }
        failed=false
        idNow=track.id
        win.selectedId=track.id
        loader.active=true
        if(sound) sound.begin(track,Math.max(0,at||0))
    }
    function toggle(track,songs) {
        if(!track)return
        if(!sound || sound.trackId!==track.id || failed){play(track,0,songs||win.activeTracks);return}
        if(songs?.length===1&&songs!==collection.rows&&songs[0].id===track.id)playOnly(track)
        if(playing)sound.pause()
        else {win.stopMonitor();sound.resume()}
    }
    function playOnly(track) {
        sourcePlaylist=0;cuePlaylist=0
        originalOrder=[track.id]
        order=originalOrder
    }
    function toggleCurrent() {
        const useCollection=win.isCollection && !idNow && !collection.bin && collection.rows.length
        if(useCollection)toggle(collection.first,collection.rows)
        else toggle(current,win.activeTracks)
    }
    function seekTrack(track, at, songs) {
        if(!track)return
        if(!sound || sound.trackId!==track.id || failed)play(track,at,songs||win.activeTracks)
        else {
            if(songs?.length===1&&songs!==collection.rows&&songs[0].id===track.id)playOnly(track)
            sound.seek(at)
            backend.media.clock(Math.min(1,Math.max(0,at))*track.duration,true)
        }
    }
    function mute(){
        if(volume===0)volume=unmuted
        else {unmuted=volume;volume=0}
    }
    function jump(delta) { if(current)seekTrack(current,(position+delta)/current.duration) }
    function skip(delta,ended) {
        if(!current)return
        if(!ended&&autoDj.live){
            if(delta>0&&autoDj.next){play(autoDj.next,0);return}
            if(delta<0&&autoDj.retryPrevious())return
        }
        const live=new Set(win.availableTracks.map(t=>t.id))
        let pool=order.filter(i=>live.has(i)&&(!autoDj.active||autoDj.song(win.trackMap[i])))
        // A smart playlist can change as a song plays. Stay inside its
        // remaining members even if the current track no longer qualifies.
        if((autoDj.active||win.party&&sourcePlaylist) && !pool.includes(current.id)){
            if(pool.length)play(win.findTrack(pool[delta<0?pool.length-1:0]),0)
            return
        }
        if(!pool.length || !pool.includes(current.id)){
            if(win.isCollection && collection.rows.some(t=>t.id===current.id))pool=collection.rows.map(t=>t.id)
            else pool=win.activeTracks.map(t=>t.id)
            originalOrder=pool
            order=pool
        }
        if(!pool.length)return
        const partyLoop=win.party
        if(ended && !partyLoop && repeatMode===2) {play(current,0);return}
        let next=pool.indexOf(current.id)+delta
        if(ended && !partyLoop && next>=pool.length && repeatMode===0){
            if(sound){sound.pause(); sound.seek(0)}
            return
        }
        next=(next+pool.length)%pool.length
        play(win.findTrack(pool[next]),0)
    }
    function clearUpcoming() {
        if(autoDj.active||win.party)return
        sourcePlaylist=0;cuePlaylist=0
        repeatMode=0
        originalOrder=idNow?[idNow]:[]
        order=originalOrder
    }
    function stop() {
        voiceBoard.cancelQueue()
        voiceBoard.cancelContinuation()
        autoDj.disable(false)
        if(sound)sound.stop()
        idNow=0;sourcePlaylist=0;cuePlaylist=0;order=[];originalOrder=[]
    }

    Loader {
        id: loader
        active: false
        source: "LibraryAudio.qml"
        onStatusChanged: if(status===Loader.Error)win.error(qsTr("Could not load Qt Multimedia."))
    }
    Binding {target:playerBar.sound;property:"level";value:playerBar.volume;when:!!playerBar.sound}
    Connections {
        target:playerBar.sound
        ignoreUnknownSignals:true
        function onPlayed(id){ if(id)backend.request({op:"played",id:id}) }
        function onTransitioned(id,newPass){
            const oldId=playerBar.idNow
            playerBar.idNow=id
            win.selectedId=id
            autoDj.remember(id,newPass)
            if(voiceBoard.pending)Qt.callLater(()=>{if(playerBar.idNow===id&&autoDj.active)voiceBoard.boundary(oldId,true)})
        }
        function onFinished(){
            const oldId=playerBar.idNow
            Qt.callLater(()=>{
                if(oldId&&oldId===playerBar.idNow&&!voiceBoard.boundary(oldId,false))playerBar.skip(1,true)
            })
        }
        function onErrorMessage(message){playerBar.failed=true;win.error(qsTr("Playback failed. %1").arg(message))}
    }
    onShuffleChanged: order=shuffle?permute(originalOrder,idNow):originalOrder
    Divider {width:parent.width}
    RowLayout {
        anchors.fill:parent
        anchors.leftMargin: ui.px(playerBar.narrow?10:24)
        anchors.rightMargin: ui.px(playerBar.narrow?10:24)
        spacing:ui.px(playerBar.tight?4:playerBar.compact?6:12)
        RowLayout {
            objectName:"privatePlayerLabel"
            visible:playerBar.privateMode
            spacing:ui.px(9)
            Glyph {name:"headphones";edge:ui.px(playerBar.narrow?18:22);tint:ui.blue}
            ColumnLayout {
                visible:!playerBar.narrow&&playerBar.atDesk
                spacing:ui.px(2)
                Txt {text:qsTr("Private preview");color:ui.blue;font.weight:Font.DemiBold;font.pixelSize:ui.px(13)}
                Txt {text:qsTr("Only you");color:ui.muted;font.pixelSize:ui.sm}
            }
            Rectangle {
                visible:!playerBar.narrow&&playerBar.atDesk
                Layout.leftMargin:ui.px(6)
                implicitWidth:1;implicitHeight:ui.px(32);color:ui.line
            }
        }
        Item {
            visible:!playerBar.atDesk||!playerBar.tight
            implicitWidth: ui.px(win.compactHeight||playerBar.tight?40:win.shortWindow?46:54); implicitHeight:implicitWidth
            Cover { visible:playerBar.hasSong; meta:playerBar.current?playerBar.current.meta:null;edge:parent.width }
            Rectangle {
                anchors.fill:parent;radius:ui.radius;visible:!playerBar.hasSong;color:ui.raised
                Glyph { anchors.centerIn:parent;name:"disc-3";tint:ui.faint;edge:24 }
            }
            TapHandler { onTapped: if(playerBar.current)win.inspect(playerBar.current) }
            HoverHandler {cursorShape:Qt.PointingHandCursor}
        }
        ColumnLayout {
            id:details
            readonly property var drop:voiceBoard.onDeck||voiceBoard.cue
            Layout.preferredWidth:Math.min(ui.px(264),playerBar.width*(playerBar.narrow?0.21:0.144))
            Layout.minimumWidth:ui.px(65)
            Layout.leftMargin:playerBar.tight?ui.px(4):0
            spacing:win.compactHeight?2:5
            Txt {
                objectName:"nowTitle"
                Layout.fillWidth:true
                font.pixelSize:ui.px(14);font.weight:Font.DemiBold
                text:playerBar.current?playerBar.current.meta.title:qsTr("Nothing playing")
            }
            Txt {
                Layout.fillWidth:true
                text:playerBar.privateMode&&(playerBar.narrow||!playerBar.atDesk)?qsTr("Private preview"):details.drop?(backend.broadcast.privateVoice?qsTr("Preview"):qsTr("Voice-over"))+"  ·  "+details.drop.meta.title:
                    playerBar.current?[playerBar.current.meta.artist||playerBar.current.meta.genre,ui.model(playerBar.current.recipe.model)].filter(Boolean).join("  ·  ") : qsTr("Choose a track")
                color:playerBar.privateMode&&(playerBar.narrow||!playerBar.atDesk)?ui.blue:details.drop?ui.active:ui.muted;font.pixelSize:ui.sm
            }
            TapHandler { onTapped: if(playerBar.current)win.inspect(playerBar.current) }
            HoverHandler {cursorShape:Qt.PointingHandCursor}
        }
        Btn {
            visible:!playerBar.atDesk&&!playerBar.compact&&!voiceBoard.onDeck
            enabled:playerBar.hasSong
            objectName:"nowHeart"
            symbol:"heart";solid:!!playerBar.current && playerBar.current.meta.favorite
            ink:solid?ui.pink:ui.muted
            hint:qsTr("Toggle favorite")
            onClicked:win.favorite(playerBar.current)
        }
        Btn {
            visible:!playerBar.compact&&!!voiceBoard.onDeck
            objectName:"playerStopDrop"
            symbol:"square";solid:true;ink:ui.danger
            hint:qsTr("Stop voice drops")+"  ·  Ctrl+Shift+X"
            onClicked:backend.broadcast.stopVoice()
        }
        RowLayout {
            spacing:ui.px(playerBar.tight?1:3)
            enabled:playerBar.hasSong
            LayoutMirroring.enabled:false
            LayoutMirroring.childrenInherit:true
            Btn {
                id:shuffleButton
                objectName:"shuffle";visible:!playerBar.atDesk&&!playerBar.narrow
                symbol:"shuffle";hint:qsTr("Shuffle")
                ink:playerBar.shuffle?ui.active:ui.muted;active:playerBar.shuffle
                onClicked:playerBar.shuffle=!playerBar.shuffle
            }
            Btn {
                objectName:"previous";symbol:"skip-back";solid:true
                implicitHeight:ui.px(playerBar.tight?31:36)
                hint:qsTr("Previous track");onClicked:playerBar.skip(-1,false)
                iconSize:ui.px(18)
            }
            Btn {
                objectName:"play"
                symbol:playerBar.playing?"pause":"play";solid:true
                hint:playerBar.playing?qsTr("Pause"):qsTr("Play")
                fill:playerBar.privateMode?ui.alpha(ui.blue,.16):ui.ink;ink:playerBar.privateMode?ui.blue:ui.base
                iconSize:ui.px(19);implicitHeight:ui.px(playerBar.tight?38:42);corners:width/2
                onClicked:playerBar.toggleCurrent()
            }
            Btn {
                objectName:"next";symbol:"skip-forward";solid:true
                implicitHeight:ui.px(playerBar.tight?31:36)
                hint:qsTr("Next track");onClicked:playerBar.skip(1,false)
                iconSize:ui.px(18)
            }
            Btn {
                id:repeatButton
                objectName:"repeat"; visible:!playerBar.atDesk&&!playerBar.narrow
                symbol:playerBar.repeatMode===2?"repeat-1":"repeat"
                hint:[qsTr("Repeat off"),qsTr("Repeat all"),qsTr("Repeat one")][playerBar.repeatMode]
                ink:playerBar.repeatMode?ui.active:ui.muted;active:!!playerBar.repeatMode
                onClicked:playerBar.repeatMode=(playerBar.repeatMode+1)%3
            }
        }
        RowLayout {
            Layout.fillWidth:true
            LayoutMirroring.enabled:false
            LayoutMirroring.childrenInherit:true
            spacing:ui.px(playerBar.narrow?7:12)
            PlaybackTime {
                objectName:"playerElapsed"
                text:ui.time(playerBar.position);widthSample:totalTime.text
                font.pixelSize:ui.sm;color:ui.muted
            }
            Wave {
                id:timeline
                objectName:"timeline"
                Layout.fillWidth:true
                Layout.minimumWidth:48
                implicitHeight:ui.px(38)
                resting:ui.mix(ui.base,ui.ink,0.40)
                samples:playerBar.current?playerBar.current.wave:""
                progress:playerBar.fraction
                seekable:playerBar.hasSong
                onSeek: at=>playerBar.seekTrack(playerBar.current,at)
                ToolTip.visible: hoverAt>=0 && seekable
                ToolTip.text:ui.time(Math.max(0,hoverAt)*(playerBar.current?playerBar.current.duration:0))
            }
            PlaybackTime {
                id:totalTime
                visible:playerBar.width>=ui.px(565)
                text:ui.time(Math.round(playerBar.current?.duration||0))
                font.pixelSize:ui.sm;color:ui.muted
            }
        }
        RowLayout {
            spacing:2
            Btn {
                symbol:playerBar.volume===0?"volume-x":playerBar.volume<0.5?"volume-1":"volume-2"
                hint:playerBar.muteHint
                onClicked:playerBar.mute()
            }
            VolumeControl {
                objectName:"volume"
                visible:!playerBar.tight
                implicitWidth:playerBar.compact?68:98
                value:playerBar.volume
                onMoved:playerBar.volume=value
            }
        }
        Btn {
            objectName:"playerMic"
            visible:playerBar.broadcasting&&station.mic.enabled
            symbol:station.mic.muted?"mic-off":"mic"
            ink:station.mic.muted?ui.muted:ui.danger
            fill:ui.alpha(ink,.12)
            corners:height/2
            hint:(station.mic.muted?qsTr("Unmute microphone"):qsTr("Mute microphone"))+"  ·  Ctrl+Shift+B"
            onClicked:station.mic.muted=!station.mic.muted
        }
        Btn {
            objectName:"previewToQueue"
            visible:playerBar.privateMode
            enabled:playerBar.hasSong&&playerBar.current?.meta.review!=="archive"
            symbol:"list-plus"
            kind:"outline";iconColor:ui.active;textSize:ui.px(13)
            text:playerBar.atDesk&&!playerBar.narrow?qsTr("Add to queue"):""
            hint:qsTr("Add to broadcast queue")
            onClicked:showQueue.addTrack(playerBar.current)
        }
        Btn {
            visible:!playerBar.atDesk
            objectName:"playerAutoDj";symbol:"auto-dj"
            text:playerBar.width>=ui.px(1200)?qsTr("Auto DJ"):""
            hint:qsTr("Auto DJ")+"  ·  Ctrl+Shift+D"
            active:autoDj.active
            pad:text?ui.px(10):0
            onClicked:autoDjDialog.show()
        }
        Btn {
            id:eqButton
            visible:!playerBar.atDesk&&playerBar.width>=ui.px(580)
            objectName:"playerEq";symbol:"sliders-horizontal"
            hint:qsTr("Equalizer");active:listening.enabled
            onClicked:equalizerDialog.open()
        }
        Btn {
            id:partyButton
            visible:!playerBar.atDesk&&!playerBar.narrow
            objectName:"playerParty";symbol:"sparkles"
            hint:qsTr("Party mode");enabled:playerBar.hasSong
            onClicked:win.toggleParty()
        }
        Btn {
            id:fullButton
            visible:!playerBar.atDesk&&!playerBar.narrow
            objectName:"fullScreen";symbol:"maximize-2"
            hint:qsTr("Full-screen player")
            enabled:playerBar.hasSong
            onClicked:win.showStage()
        }
        Btn {
            id:miniButton
            visible:!playerBar.atDesk&&!playerBar.narrow
            objectName:"popPlayer";symbol:"picture-in-picture-2"
            active:miniPlayer.visible;hint:qsTr("Mini player")
            enabled:playerBar.hasSong
            onClicked:miniPlayer.toggle()
        }
        Btn {
            id:infoButton
            visible:!playerBar.atDesk&&!playerBar.narrow
            symbol:"panel-right"
            active:win.inspectorVisible
            hint:qsTr("Track info")
            enabled:playerBar.hasSong
            onClicked:win.toggleInspector()
        }
        Btn {
            objectName:"playerMore"
            visible:playerBar.atDesk||playerBar.narrow
            symbol:"ellipsis";hint:qsTr("More options")
            onClicked:playerBar.showMore(this)
        }
    }
}
