import QtQuick

// A single PCM stream handles both bypass and live EQ, so the first
// adjustment never interrupts playback. Devices without stereo float PCM
// keep Qt's native decoder for ordinary playback and previews.
Item {
    id:audio
    property real level:.72
    property int trackId:0
    property string path:""
    property real duration:0
    property bool pcm:false
    property bool mixing:false
    property bool cued:false
    property real speed:1
    property bool streaming:false
    property bool countPlay:false
    property real offset:0
    readonly property var normal:fallback.item
    readonly property bool requirePcm:listening.enabled||backend.broadcast.active||!!backend.equalizer.monitorId
    readonly property bool playing:pcm?streaming:!!normal?.playing
    readonly property real position:pcm?(streaming&&!seekDelay.running?backend.equalizer.position:offset):normal?.position||0
    readonly property var playback:normal?.playback||null
    signal played(int id)
    signal transitioned(int id,bool newPass)
    signal finished()
    signal errorMessage(string message)

    function start(at) {
        offset=Math.max(0,Math.min(at,duration-.04))
        backend.equalizer.setLevel(level)
        listening.apply()
        const track=win.trackMap[trackId]
        mixing=autoDj.active&&autoDj.song(track)
        const plan=!mixing&&player.cuePlaylist?autoDj.makePlan(player.cuePlaylist,false):null
        cued=!!plan?.linked[trackId]?.length
        if(mixing)backend.equalizer.playDj(path,offset,autoDj.request(track,speed))
        else if(cued)backend.equalizer.playDj(path,offset,autoDj.straight(track,plan))
        else backend.equalizer.playFile(path,offset)
    }
    function changeMode(play) {
        if(!trackId)return
        const at=position
        const resume=play||playing||countPlay
        if(!pcm){
            if(normal)normal.stop()
            fallback.active=false
            pcm=true
        }
        seekDelay.stop()
        streaming=false
        speed=1
        mixing=false
        offset=at
        if(resume)start(at>=duration?0:at)
        else backend.equalizer.halt()
    }
    function begin(track,at) {
        stop()
        duration=track.duration
        path=track.path
        pcm=requirePcm||backend.equalizer.supported()
        trackId=track.id
        if(pcm) {
            countPlay=true
            start(at*duration)
        } else {
            fallback.active=true
            if(normal)normal.begin(track,at)
        }
    }
    function seek(at) {
        if(!pcm){if(normal)normal.seek(at);return}
        if(mixing&&backend.equalizer.dj.speed)speed=backend.equalizer.dj.speed
        offset=Math.min(.9999,Math.max(0,at))*duration
        if(streaming||countPlay){
            if(!seekDelay.running)backend.equalizer.halt()
            seekDelay.restart()
        }else if(mixing||cued)backend.equalizer.halt()
    }
    function resume() {
        if((mixing||cued)&&backend.equalizer.resumeBlend()){streaming=true;return}
        if(pcm)start(offset>=duration?0:offset)
        else if(normal)normal.resume()
    }
    function pause(interruption=false) {
        if(!pcm){if(normal)normal.pause();return}
        if(mixing&&backend.equalizer.dj.speed)speed=backend.equalizer.dj.speed
        offset=position
        streaming=false
        seekDelay.stop()
        if((mixing||cued)&&backend.equalizer.holdBlend(interruption))return
        backend.equalizer.halt()
    }
    function stop() {
        seekDelay.stop()
        if(pcm)backend.equalizer.halt()
        if(normal)normal.stop()
        fallback.active=false
        countPlay=false
        mixing=false
        cued=false
        speed=1
        offset=0
        streaming=false
        trackId=0
    }

    // Scrubbing publishes every cursor position but only seeks once the
    // pointer settles. A skip or pause cancels a queued seek.
    Timer{id:seekDelay;interval:42;onTriggered:audio.start(audio.offset)}
    onLevelChanged:if(pcm)backend.equalizer.setLevel(level)
    Component.onDestruction:if(pcm)backend.equalizer.halt()
    Loader{id:fallback;source:"AudioEngine.qml";active:false}
    Binding{target:audio.normal;property:"level";value:audio.level;when:!!audio.normal}
    Connections {
        target:audio.normal
        ignoreUnknownSignals:true
        function onPlayed(id){audio.played(id)}
        function onFinished(){audio.finished()}
        function onErrorMessage(message){audio.errorMessage(message)}
    }
    onRequirePcmChanged:{
        if(!requirePcm||pcm||!normal||!trackId)return
        const wasPlaying=normal.playing
        offset=normal.position
        countPlay=normal.newTrack
        normal.stop()
        fallback.active=false
        pcm=true
        if(wasPlaying)start(offset)
    }
    Connections {
        target:backend.equalizer
        function onHandoff(id,newPass,initial){
            if(!audio.mixing)return
            const t=win.trackMap[id]
            if(!autoDj.song(t)){player.stop();return}
            const changed=!initial||audio.trackId!==id
            audio.trackId=id
            audio.path=t.path
            audio.duration=t.duration
            audio.speed=backend.equalizer.dj.speed||1
            if(changed)audio.transitioned(id,newPass)
            else autoDj.remember(id,newPass)
            if(changed||audio.countPlay)audio.played(id)
            audio.countPlay=false
        }
        function onStarted() {
            if(!audio.pcm)return
            audio.streaming=true
            if(audio.countPlay&&!audio.mixing){
                audio.countPlay=false
                audio.played(audio.trackId)
            }
        }
        function onEnded(){
            if(!audio.pcm)return
            audio.offset=audio.duration
            audio.streaming=false
            if(audio.mixing){
                audio.mixing=false
                audio.speed=1
                autoDj.disable(false)
                voiceBoard.finalBreak(audio.trackId)
                return
            }
            audio.finished()
        }
        function onFailure(message){
            audio.offset=audio.position
            audio.streaming=false
            audio.countPlay=false
            if(audio.mixing){audio.mixing=false;autoDj.disable(false)}
            audio.errorMessage(message)
        }
    }
}
