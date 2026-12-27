pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"compareDialog"
    heading:qsTr("Compare takes")
    targetWidth:ui.px(750)
    gap:ui.px(14)
    property int first:0
    property int second:0
    property var pool:[]
    property int token:0
    property var levels:[]
    property var reference:null
    property real offset:0
    property real cursor:0
    property real length:0
    property int side:0
    property bool match:true
    property bool busy:false
    property bool switching:false
    property string warning:""
    readonly property var a:win.findTrack(first)
    readonly property var b:second?win.findTrack(second):reference
    readonly property var soundA:left.item
    readonly property var soundB:right.item
    readonly property var now:side===0?soundA:soundB
    readonly property bool playing:!!now&&now.playing
    readonly property bool measured:levels.length===2&&levels.every(v=>Number.isFinite(v))
    readonly property bool ready:!!a&&!!b&&length>0
    readonly property bool keys:opened&&!options.visible&&win.dialogDepth===1
    function show(ids,useReference=false){
        if(!ids || !ids.length)return
        pool=[...new Set(ids.concat(collection.ids,win.activeTracks.map(t=>t.id)))]
        first=ids[0]
        second=useReference?0:pool[1]||0
        if(!a || (!second&&!a.recipe.reference)) {
            win.notice(qsTr("Select two tracks or choose a take with a reference."))
            return
        }
        win.stopMonitor()
        if(player.playing)player.sound.pause()
        open()
        prepare()
    }
    function prepare(){
        stopBoth()
        token++
        levels=[]
        reference=null
        offset=0
        cursor=0
        warning=""
        side=0
        busy=true
        length=a&&b?Math.min(a.duration,b.duration):0
        if(soundA&&a)soundA.cue(a,0)
        if(soundB&&b)soundB.cue(b,0)
        backend.request({op:"compare",first:first,second:second||null,token:token})
    }
    function change(which,id){
        if(which===0) {
            first=id
            if(!second&&!a.recipe.reference)second=pool.find(n=>n!==first)||0
        }else second=id
        prepare()
    }
    function gain(index) {
        if(!measured || !match)return player.volume
        // The volume control maps its linear handle to a squared amplitude.
        return player.volume*Math.pow(10,(Math.min(...levels)-levels[index])/40)
    }
    function stopBoth() {
        if(soundA)soundA.pause()
        if(soundB)soundB.pause()
    }
    function listen(index,at=cursor,play=true){
        if(!ready || !now)return
        switching=true
        stopBoth()
        side=index
        cursor=Math.max(0,Math.min(at,Math.max(0,length-0.03)))
        const target=side===0?a:b
        const fraction=(cursor+(side===0?0:offset))/target.duration
        if(now.trackId!==target.id)now.cue(target,fraction)
        now.seek(fraction)
        if(play)now.resume()
        switching=false
    }
    function toggle(){
        if(playing)now.pause()
        else listen(side)
    }
    function finish(){
        if(switching)return
        stopBoth()
        cursor=0
    }
    function excerpt(track,index){
        if(!track||!track.duration)return ""
        const wave=track.wave||""
        const start=index===1?offset:0
        return wave.slice(Math.floor(wave.length*start/track.duration),Math.ceil(wave.length*(start+length)/track.duration))
    }
    onOpened:contentItem.forceActiveFocus()
    onAboutToHide:stopBoth()
    onClosed:{token++;pool=[];first=0;second=0;reference=null;busy=false}
    Shortcut{sequence:"A";enabled:dialog.keys;onActivated:dialog.listen(0)}
    Shortcut{sequence:"B";enabled:dialog.keys;onActivated:dialog.listen(1)}
    Shortcut{sequence:"Space";enabled:dialog.keys;onActivated:dialog.toggle()}
    Shortcut{sequence:"Left";enabled:dialog.keys;onActivated:dialog.listen(dialog.side,dialog.cursor-5,dialog.playing)}
    Shortcut{sequence:"Right";enabled:dialog.keys;onActivated:dialog.listen(dialog.side,dialog.cursor+5,dialog.playing)}
    Connections {
        target:backend
        function onEventReceived(e) {
            if(e.event!=="audition" || !dialog.visible || e.token!==dialog.token)return
            dialog.busy=false
            if(e.error) {
                dialog.warning=e.error
                return
            }
            dialog.levels=e.levels
            dialog.length=e.duration
            if(e.reference) {
                dialog.offset=e.offset
                dialog.reference=e.reference
                if(dialog.soundB)dialog.soundB.cue(dialog.b,dialog.offset/dialog.b.duration)
            }
        }
    }
    Loader{id:left;active:dialog.visible;visible:false;source:"AudioEngine.qml"}
    Loader{id:right;active:dialog.visible;visible:false;source:"AudioEngine.qml"}
    Binding{target:soundA;property:"level";value:dialog.gain(0);when:!!soundA}
    Binding{target:soundB;property:"level";value:dialog.gain(1);when:!!soundB}
    Connections {
        target:dialog.now
        ignoreUnknownSignals:true
        function onErrorMessage(message){dialog.warning=message;dialog.stopBoth()}
        function onFinished(){dialog.finish()}
        function onPositionChanged(){
            if(!dialog.playing||dialog.switching)return
            const at=dialog.now.position-(dialog.side===0?0:dialog.offset)
            if(at>=dialog.length)dialog.finish()
            else dialog.cursor=Math.max(0,at)
        }
    }
    Repeater {
        model:2
        delegate: Rectangle {
            id:deck
            required property int index
            readonly property bool active:dialog.side===index
            readonly property bool isRef:index===1 && !dialog.second
            readonly property var take:index===0?dialog.a:dialog.b
            readonly property string letter:index===0?"A":"B"
            readonly property color hue:index===0?ui.active:ui.green
            readonly property var choices:{
                if(!dialog.visible)return []
                const picks=[]
                if(index===1 && dialog.a && dialog.a.recipe.reference)
                    picks.push({key:0,label:qsTr("Reference audio"),icon:"audio-waveform",sub:dialog.a.recipe.reference.title})
                for(const id of dialog.pool) {
                    if(id===(index===0?dialog.second:dialog.first))continue
                    const t=win.findTrack(id)
                    if(t)picks.push({key:id,label:t.meta.title,sub:ui.model(t.recipe.model)+"  ·  "+ui.time(t.duration)})
                }
                return picks
            }
            Layout.fillWidth:true
            implicitHeight:content.implicitHeight+ui.px(26)
            radius:ui.panel
            color:active?ui.alpha(hue,0.07):ui.input
            border.color:active?ui.alpha(hue,0.62):ui.border
            Behavior on color{ColorAnimation{duration:ui.ms(100)}}
            ColumnLayout {
                id:content
                anchors.left:parent.left;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                anchors.margins:ui.px(14)
                spacing:ui.px(9)
                RowLayout {
                    Layout.fillWidth:true
                    spacing:ui.px(10)
                    Btn {
                        objectName:"listen"+deck.letter
                        text:deck.letter;textSize:ui.px(19)
                        symbol:deck.active&&dialog.playing?"audio-lines":"play";solid:!deck.active||!dialog.playing
                        iconSize:ui.px(14)
                        implicitHeight:ui.px(46)
                        fill:deck.active?deck.hue:ui.raised
                        ink:deck.active?(ui.light?"white":ui.base):deck.hue
                        hint:qsTr("Listen to %1").arg(deck.letter)
                        enabled:dialog.ready
                        onClicked:if(deck.active)dialog.toggle();else dialog.listen(index)
                    }
                    Cover {edge:ui.px(46);meta:deck.take?deck.take.meta:null}
                    ColumnLayout {
                        Layout.fillWidth:true;Layout.preferredWidth:1;spacing:0
                        Pick {
                            Layout.fillWidth:true;Layout.minimumWidth:60
                            objectName:"compareTrack"+deck.letter
                            menuWidth:ui.px(340)
                            kind:"plain";pad:3;implicitHeight:ui.px(28);textSize:ui.px(16)
                            value:deck.index===0?dialog.first:dialog.second
                            items:deck.choices
                            onSelected:n=>dialog.change(deck.index,n)
                        }
                        Txt {
                            Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm
                            horizontalAlignment:Text.AlignHCenter
                            text:deck.take?(deck.isRef?deck.take.meta.title+"  ·  "+ui.time(dialog.offset)+" – "+ui.time(dialog.offset+dialog.length):
                                [ui.model(deck.take.recipe.model),deck.take.meta.genre,deck.take.meta.bpm?deck.take.meta.bpm+" BPM":"",deck.take.meta.key].filter(s=>!!s).join("  ·  ")):""
                        }
                    }
                    ColumnLayout {
                        spacing:2;Layout.minimumWidth:ui.px(98)
                        Txt {
                            Layout.alignment:Qt.AlignRight
                            font.pixelSize:ui.sm;color:ui.muted
                            text:Number.isFinite(dialog.levels[deck.index])?dialog.levels[deck.index].toFixed(1)+" LUFS":""
                        }
                        Stars{
                            objectName:"compareStars"+deck.letter
                            visible:!deck.isRef&&!!deck.take
                            edge:ui.px(22);value:deck.take?deck.take.meta.rating||0:0
                            onRated:n=>backend.request({op:"edit",id:deck.take.id,fields:{rating:n}})
                        }
                    }
                    Btn {
                        visible:!deck.isRef&&!!deck.take
                        objectName:"winner"+deck.letter
                        symbol:"trophy";active:!!deck.take&&deck.take.meta.review==="winner"
                        hint:active?qsTr("Unreviewed"):qsTr("Winner")
                        iconColor:active?ui.orange:ui.muted
                        onClicked:backend.request({op:"edit",id:deck.take.id,fields:{review:active?"":"winner"}})
                    }
                }
                Wave {
                    objectName:"compareWave"+deck.letter
                    Layout.fillWidth:true;implicitHeight:ui.px(55)
                    played:deck.hue;resting:ui.alpha(deck.hue,deck.active?0.45:0.25)
                    samples:dialog.excerpt(deck.take,deck.index)
                    progress:dialog.length?dialog.cursor/dialog.length:0
                    seekable:dialog.ready
                    onSeek:at=>dialog.listen(deck.index,at*dialog.length)
                    Rectangle {
                        width:2;height:parent.height;x:parent.width*parent.progress
                        color:deck.hue;visible:dialog.ready&&dialog.cursor>0
                    }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(12)
        Btn {
            objectName:"comparePlay"
            symbol:dialog.playing?"pause":"play";solid:true
            kind:"primary";corners:width/2;implicitHeight:ui.px(42)
            hint:dialog.playing?qsTr("Pause"):qsTr("Play")
            enabled:dialog.ready;onClicked:dialog.toggle()
        }
        Btn {
            objectName:"compareSwitch"
            kind:"outline";text:qsTr("Switch A/B");symbol:"arrow-left-right"
            enabled:dialog.ready;onClicked:dialog.listen(1-dialog.side)
        }
        PlaybackTime {
            Layout.fillWidth:true;horizontalAlignment:Text.AlignHCenter
            readonly property string total:ui.time(dialog.length)
            text:ui.time(dialog.cursor)+" / "+total
            widthSample:total+" / "+total
            font.weight:Font.DemiBold
        }
        Glyph {name:player.volume>0?"volume-2":"volume-x";tint:ui.muted;edge:ui.px(18)}
        VolumeControl {implicitWidth:ui.px(100);value:player.volume;onMoved:player.volume=value}
    }
    Flip {
        Layout.fillWidth:true
        objectName:"matchVolume"
        text:dialog.busy?qsTr("Measuring loudness…"):dialog.measured?qsTr("Match loudness"):qsTr("Loudness matching unavailable")
        enabled:dialog.measured;on:dialog.measured&&dialog.match;onToggledTo:v=>dialog.match=v
    }
    Txt {
        Layout.fillWidth:true
        wrapMode:Text.Wrap;font.pixelSize:ui.sm
        color:dialog.warning?ui.orange:ui.muted
        text:dialog.warning||qsTr("A and B switch takes at the same time. Space pauses. The waveforms show the shared playback range.")
    }
}
