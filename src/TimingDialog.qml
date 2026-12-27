pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"timingDialog"
    heading:qsTr("Time lyrics")
    targetWidth:ui.px(644)
    property int trackId:0
    property string original:""
    property string readPath:""
    property bool submitting:false
    property real resumeAt:0
    readonly property var track:win.findTrack(trackId)
    readonly property var sound:engine.item
    readonly property bool playing:!!sound&&sound.playing
    readonly property real seconds:sound&&sound.trackId?sound.position:resumeAt
    readonly property bool changed:words.text!==original
    readonly property bool synced:!!track?.meta?.cues?.length
    function stamp(ms) {
        const n=Math.max(0,Math.round(ms))
        return "["+String(Math.floor(n/60000)).padStart(2,"0")+":"+String(Math.floor(n/1000)%60).padStart(2,"0")+"."+String(n%1000).padStart(3,"0")+"]"
    }
    function show(t){
        if(!t)return
        win.stopMonitor()
        if(player.playing)player.sound.pause()
        trackId=t.id
        resumeAt=player.current?.id===t.id?player.position:0
        original=synced?t.meta.cues.map(c=>stamp(c.ms)+c.text).join("\n"):
            t.recipe.instrumental?"":t.recipe.lyrics.split("\n").filter(s=>!s.trim().match(/^\[[^\]]+\]$/)).join("\n")
        readPath="";submitting=false;words.text=original
        words.editor.cursorPosition=0
        open()
    }
    function tap(){
        const ms=seconds*1000
        const field=words.editor
        const pos=field.cursorPosition
        const from=pos>0?words.text.lastIndexOf("\n",pos-1)+1:0
        const newline=words.text.indexOf("\n",pos)
        const to=newline<0?words.text.length:newline
        const current=words.text.slice(from,to)
        const label=stamp(ms)
        const clean=current.replace(/^(\s*\[\d+:\d+(?:[.:]\d+)?\])+\s*/,"")
        const row=label+clean
        const tail=words.text.slice(to)
        const skip=tail.match(/^\s*/)[0].length
        field.remove(from,to)
        field.insert(from,row)
        field.cursorPosition=Math.min(words.text.length,from+String(row).length+skip)
        field.forceActiveFocus()
    }
    function listen(){
        if(playing)sound.pause()
        else if(sound.trackId===trackId)sound.resume()
        else sound.begin(track,resumeAt/track.duration)
    }
    function submit(){
        submitting=true
        backend.request({op:"setLyrics",id:trackId,text:words.text.trim()})
    }
    protect:submitting||changed
    canAccept:!!track&&!submitting&&!readPath&&changed&&(synced||!!words.text.trim())
    confirmText:synced&&!words.text.trim()?qsTr("Remove timings"):qsTr("Save timings")
    confirmIcon:"check"
    onDismiss:if(!submitting)win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Discard"),()=>dialog.close())
    onAccepted:if(synced&&!words.text.trim())win.ask(qsTr("Remove timings?"),qsTr("The original lyrics and audio will stay unchanged."),qsTr("Remove"),()=>dialog.submit());else submit()
    onAboutToHide:if(sound)sound.stop()
    onClosed:trackId=0
    Loader{id:engine;visible:false;active:dialog.visible;source:"AudioEngine.qml"}
    Binding{target:dialog.sound;property:"level";when:!!dialog.sound;value:player.volume}
    Connections{
        target:dialog.sound;ignoreUnknownSignals:true
        function onErrorMessage(message){win.error(message)}
    }
    Connections{
        target:backend
        function onSent(action){if(action.op==="readLyrics"&&dialog.visible)dialog.readPath=action.path}
        function onFailed(message){dialog.readPath="";dialog.submitting=false}
        function onEventReceived(e){
            if(!dialog.visible)return
            if(e.event==="lyricsRead"&&e.path===dialog.readPath){
                dialog.readPath=""
                const load=()=>{words.text=e.text.trim();words.editor.cursorPosition=0}
                if(dialog.changed)win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Replace"),load)
                else load()
            }else if(e.event==="edited"&&dialog.submitting&&e.id===dialog.trackId&&e.fields.cues!==undefined){
                dialog.submitting=false;dialog.close();win.notice(qsTr("Timed lyrics saved"))
            }
        }
    }
    Shortcut{sequence:"Ctrl+Return";enabled:dialog.opened&&win.dialogDepth===1&&!!words.text.trim();onActivated:dialog.tap()}
    Shortcut{sequence:"Ctrl+Space";enabled:dialog.opened&&win.dialogDepth===1;onActivated:dialog.listen()}
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(12)
        Cover{edge:ui.px(44);meta:dialog.track?dialog.track.meta:null}
        Txt{Layout.fillWidth:true;text:dialog.track?dialog.track.meta.title:"";font.weight:Font.DemiBold;font.pixelSize:ui.px(16)}
        Btn{objectName:"loadLrc";kind:"outline";symbol:"file-music";text:qsTr("Open LRC or text");onClicked:backend.pickLyrics()}
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(12)
        Btn{
            objectName:"timePlay";symbol:dialog.playing?"pause":"play";solid:true;kind:"primary";corners:width/2
            hint:dialog.playing?qsTr("Pause"):qsTr("Play");onClicked:dialog.listen()
        }
        Wave{
            objectName:"timeWave";Layout.fillWidth:true;implicitHeight:ui.px(54)
            samples:dialog.track?dialog.track.wave:""
            progress:dialog.track?dialog.seconds/dialog.track.duration:0
            onSeek:at=>{if(dialog.sound.trackId)dialog.sound.seek(at);else dialog.resumeAt=at*dialog.track.duration}
        }
        PlaybackTime {
            color:ui.active
            text:dialog.stamp(dialog.seconds*1000).slice(1,-1)
            widthSample:dialog.stamp((dialog.track?.duration||0)*1000).slice(1,-1)
        }
        VolumeControl{implicitWidth:ui.px(74);value:player.volume;onMoved:player.volume=value}
    }
    Txt{
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
        text:qsTr("Type or paste one line per lyric. Press Ctrl + Space to play, then Ctrl + Enter at the start of each line. Edit timestamps directly to fine-tune them.")
    }
    Memo{
        id:words;objectName:"timingText"
        Layout.fillWidth:true;Layout.preferredHeight:Math.min(win.height*0.38,ui.px(300))
        placeholder:qsTr("Your lyrics or timed LRC text…")
    }
    RowLayout{
        Layout.fillWidth:true
        Btn{objectName:"stampLine";symbol:"timer";text:qsTr("Time this line");kind:"outline";enabled:!!words.text.trim();onClicked:dialog.tap()}
        Btn{symbol:"undo-2";hint:qsTr("Undo");enabled:words.editor.canUndo;onClicked:words.editor.undo()}
        Item{Layout.fillWidth:true}
        Btn{symbol:"rotate-ccw";text:qsTr("Reset");enabled:dialog.changed;onClicked:win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Reset"),()=>{words.text=dialog.original;words.editor.cursorPosition=0})}
    }
}
