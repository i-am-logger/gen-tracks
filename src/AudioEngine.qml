import QtQuick
import QtMultimedia

Item {
    id: sound
    readonly property alias playback: media
    property real level: 0.72
    property int trackId: 0
    property int pendingStart: 0
    property real fallbackDuration: 0
    property bool newTrack: false
    property bool playing: media.playing
    property real position: media.position / 1000
    signal played(int id)
    signal finished()
    signal errorMessage(string message)

    function cue(track, at) {
        const src=backend.localUrl(track.path)
        media.stop()
        trackId=track.id
        fallbackDuration=track.duration*1000
        pendingStart=Math.max(0,Math.round(at*track.duration*1000))
        newTrack=true
        if (media.source.toString()!==src.toString()) media.source=src
        else if(media.seekable){media.position=pendingStart;pendingStart=0}
    }
    function begin(track, at) {
        cue(track,at)
        media.play()
    }
    function seek(at) {
        let position=Math.floor(Math.min(0.9999,Math.max(0,at))*(media.duration || fallbackDuration))
        if(media.seekable){pendingStart=0;media.position=position}
        else pendingStart=position
    }
    function resume() {media.play()}
    function pause() {media.pause()}
    function stop() {media.stop(); trackId=0;media.source=""}
    MediaPlayer {
        id: media
        audioOutput: AudioOutput { volume: sound.level*sound.level }
        onPlayingChanged: if(media.playing && sound.newTrack) {
            sound.newTrack=false
            sound.played(sound.trackId)
        }
        onMediaStatusChanged: {
            if(media.mediaStatus===MediaPlayer.EndOfMedia) sound.finished()
            if((media.mediaStatus===MediaPlayer.LoadedMedia || media.mediaStatus===MediaPlayer.BufferedMedia) && sound.pendingStart>0 && seekable) {
                media.position=sound.pendingStart
                sound.pendingStart=0
            }
        }
        onErrorOccurred: (error,message)=>sound.errorMessage(message)
    }
}
