pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"audioEdit"
    heading:qsTr("Edit audio")
    targetWidth:ui.px(680)
    gap:ui.px(12)
    property int token:0
    property int trackId:0
    property int appendId:0
    property string mode:"trim"
    property int start:0
    property int stop:0
    property int cut:0
    property int repeats:2
    property int fadeIn:0
    property int fadeOut:0
    property bool processing:false
    property int target:14
    property bool normalize:false
    property int bass:0
    property int mid:0
    property int high:0
    property bool busy:false
    property var renders:[]
    property int part:-1
    readonly property var track:win.findTrack(trackId)
    readonly property var joined:win.findTrack(appendId)
    readonly property var sound:engine.item
    readonly property bool playing:!!sound&&sound.playing
    readonly property bool split:mode==="split"
    readonly property bool prepared:renders.length>0
    readonly property var source:part<0?track:renders[part]||null
    readonly property int ticks:track?Math.round(track.duration*10):0
    readonly property real upper:stop===ticks&&track?track.duration:stop/10
    readonly property real span:split?ticks/10:(upper-start/10)*(mode==="loop"?repeats:1)+(mode==="join"&&joined?joined.duration:0)
    readonly property real maxFade:split?Math.min(cut/10,(ticks-cut)/10):span
    readonly property var plan:({
        title:titleField.text.trim(),mode:mode,start:split?0:start/10,end:split||stop===ticks?null:stop/10,
        cut:split?cut/10:null,append:mode==="join"?appendId||null:null,repeats:mode==="loop"?repeats:null,
        fade_in:fadeIn/10,fade_out:fadeOut/10,bass:processing?bass:0,mid:processing?mid:0,
        high:processing?high:0,target:processing&&normalize?-target:null
    })
    readonly property bool valid:!!track&&!!plan.title&&ticks>=2&&maxFade>0&&((fadeIn+fadeOut)/10<=maxFade)
        &&(mode!=="join"||!!joined)&&(mode!=="loop"||upper-start/10<=600)&&span<=7200
    function show(t,second=0){
        win.stopMonitor()
        if(player.playing)player.sound.pause()
        trackId=t.id
        appendId=second
        titleField.text=t.meta.title.slice(0,130)+" · "+qsTr("Edit")
        mode=second?"join":"trim"
        start=0;stop=ticks;cut=Math.max(1,Math.floor(ticks/2))
        repeats=2;fadeIn=0;fadeOut=0
        processing=false;applyPreset("flat")
        busy=false
        part=-1;renders=[]
        open()
    }
    function applyPreset(id){
        const gains=({"warm":[3,0,-1,16],"clear":[-1,1,2,14],"punch":[3,-1,1,12],"balanced":[0,0,0,14]})[id]
        bass=gains?gains[0]:0;mid=gains?gains[1]:0;high=gains?gains[2]:0
        normalize=!!gains
        target=gains?gains[3]:14
    }
    function listen(index) {
        if(!sound)return
        if(part===index&&playing){sound.pause();return}
        sound.stop()
        part=index
        if(source)sound.begin(source,index<0&&!split?start/(10*track.duration):0)
    }
    function discard(){
        if(sound)sound.stop()
        part=-1
        if(prepared){renders=[];backend.request({op:"closeEdit",token:token})}
    }
    function submit(save){
        if(!valid||busy)return
        if(sound)sound.stop()
        busy=true
        if(prepared&&save)backend.request({op:"saveEdit",token:token})
        else backend.request({op:"editAudio",token:++token,id:trackId,plan:plan,save:save})
    }
    onPlanChanged:if(visible&&!busy&&(prepared||playing))discard()
    onAboutToHide:discard()
    onClosed:trackId=0
    protect:busy
    confirmText:busy?qsTr("Processing…"):split?qsTr("Save both parts"):qsTr("Save as new track")
    confirmIcon:"file-plus-2"
    canAccept:valid&&!busy
    cancelText:busy?"":qsTr("Cancel")
    onAccepted:submit(true)
    Loader{id:engine;visible:false;active:dialog.visible;source:"AudioEngine.qml"}
    Binding{target:dialog.sound;property:"level";when:!!dialog.sound;value:player.volume}
    Connections{
        target:dialog.sound;ignoreUnknownSignals:true
        function onErrorMessage(message){win.error(message)}
        function onPositionChanged(){
            if(dialog.part<0&&!dialog.split&&dialog.playing&&dialog.sound.position>=dialog.upper)dialog.sound.pause()
        }
    }
    Connections{
        target:backend
        function onFailed(message){dialog.busy=false}
        function onEventReceived(e){
            if(e.token!==dialog.token||!dialog.visible)return
            if(e.event==="audioPreview"){
                dialog.busy=false
                dialog.renders=e.tracks
                dialog.listen(0)
            }else if(e.event==="audioSaved"){
                dialog.busy=false
                dialog.renders=[]
                dialog.close()
            }
        }
    }
    ColumnLayout{
        Layout.fillWidth:true;spacing:ui.px(12)
        enabled:!dialog.busy
        RowLayout {
            Layout.fillWidth:true;spacing:ui.px(12)
            Cover{edge:ui.px(47);meta:dialog.track?dialog.track.meta:null}
            Field{id:titleField;objectName:"editTitle";Layout.fillWidth:true;placeholderText:qsTr("Title");maximumLength:160}
            Txt{
                text:ui.time(dialog.span);font.pixelSize:ui.px(18);font.weight:Font.DemiBold
                color:ui.active
            }
        }
        RowLayout {
            Layout.fillWidth:true
            Repeater{
                model:[["trim",qsTr("Trim"),"scissors"],["split",qsTr("Split"),"split"],["loop",qsTr("Loop"),"repeat"],["join",qsTr("Join"),"merge"]]
                delegate:Btn{
                    required property var modelData
                    objectName:"mode"+modelData[0]
                    Layout.fillWidth:true;Layout.preferredWidth:1
                    active:dialog.mode===modelData[0];outlined:active
                    symbol:modelData[2];text:modelData[1];pad:7
                    onClicked:dialog.mode=modelData[0]
                }
            }
        }
        Wave{
            id:wave
            objectName:"editWave"
            Layout.fillWidth:true;implicitHeight:ui.px(78)
            samples:dialog.track?dialog.track.wave:""
            progress:dialog.part<0&&dialog.playing&&dialog.track?dialog.sound.position/dialog.track.duration:0
            resting:ui.alpha(ui.active,0.47)
            onSeek:at=>{
                const point=Math.round(at*dialog.ticks)
                if(dialog.split)dialog.cut=Math.max(1,Math.min(dialog.ticks-1,point))
                else if(Math.abs(dialog.start-point)<=Math.abs(dialog.stop-point))dialog.start=Math.max(0,Math.min(dialog.stop-1,point))
                else dialog.stop=Math.max(dialog.start+1,Math.min(dialog.ticks,point))
            }
            Rectangle {
                visible:!dialog.split
                height:parent.height
                x:parent.width*dialog.start/Math.max(1,dialog.ticks)
                width:parent.width*(dialog.stop-dialog.start)/Math.max(1,dialog.ticks)
                color:ui.selected;border.color:ui.active;radius:ui.radius
                Rectangle{width:3;height:parent.height;color:ui.active;radius:2}
                Rectangle{anchors.right:parent.right;width:3;height:parent.height;color:ui.active;radius:2}
            }
            Rectangle {
                visible:dialog.split
                height:parent.height;width:3;radius:2;color:ui.orange
                x:(parent.width-width)*dialog.cut/Math.max(1,dialog.ticks)
            }
        }
        RowLayout{
            Layout.fillWidth:true;spacing:ui.px(9)
            Tagline{visible:!dialog.split;text:qsTr("Start (s)")}
            StepBox{visible:!dialog.split;objectName:"trimStart";label:qsTr("Start time");value:dialog.start;decimals:1;low:0;high:Math.max(0,dialog.stop-1);onEdited:n=>dialog.start=n}
            Tagline{visible:!dialog.split;text:qsTr("End (s)")}
            StepBox{visible:!dialog.split;objectName:"trimEnd";label:qsTr("End time");value:dialog.stop;decimals:1;low:dialog.start+1;high:dialog.ticks;onEdited:n=>dialog.stop=n}
            Tagline{visible:dialog.split;text:qsTr("Split at (s)")}
            StepBox{visible:dialog.split;label:qsTr("Split");objectName:"cutPoint";value:dialog.cut;decimals:1;high:Math.max(1,dialog.ticks-1);onEdited:n=>dialog.cut=n}
            Item{Layout.fillWidth:true}
            Btn{symbol:"rotate-ccw";hint:qsTr("Reset");onClicked:{dialog.start=0;dialog.stop=dialog.ticks;dialog.cut=Math.floor(dialog.ticks/2)}}
        }
        RowLayout {
            Layout.fillWidth:true;visible:dialog.mode==="join"
            Txt{Layout.fillWidth:true;text:qsTr("Append track")}
            Pick{
                objectName:"appendTrack";Layout.maximumWidth:dialog.width*0.6
                value:dialog.appendId;placeholder:qsTr("Choose another track")
                items:dialog.mode==="join"?win.activeTracks.filter(t=>t.id!==dialog.trackId).map(t=>({key:t.id,label:t.meta.title,sub:ui.time(t.duration)})):[]
                onSelected:n=>dialog.appendId=n
            }
        }
        RowLayout {
            Layout.fillWidth:true;visible:dialog.mode==="loop"
            Txt{Layout.fillWidth:true;text:qsTr("Repetitions")}
            StepBox{objectName:"repetitions";label:qsTr("Repetitions");low:2;high:16;value:dialog.repeats;onEdited:n=>dialog.repeats=n}
        }
        RowLayout {
            Layout.fillWidth:true;spacing:ui.px(12)
            Tagline{Layout.fillWidth:true;text:qsTr("Fade in (s)")}
            StepBox{objectName:"fadeIn";label:qsTr("Fade in (s)");value:dialog.fadeIn;low:0;high:Math.floor(dialog.maxFade*10);decimals:1;onEdited:n=>dialog.fadeIn=n}
            Tagline{Layout.fillWidth:true;text:qsTr("Fade out (s)")}
            StepBox{objectName:"fadeOut";label:qsTr("Fade out (s)");value:dialog.fadeOut;low:0;high:Math.floor(dialog.maxFade*10);decimals:1;onEdited:n=>dialog.fadeOut=n}
        }
        Divider{Layout.fillWidth:true}
        Flip{
            Layout.fillWidth:true
            objectName:"master"
            text:qsTr("Mastering & EQ")
            on:dialog.processing;onToggledTo:v=>dialog.processing=v
        }
        ColumnLayout {
            Layout.fillWidth:true;spacing:ui.px(8)
            visible:dialog.processing
            RowLayout {
                Layout.fillWidth:true
                Repeater {
                    model:[["flat",qsTr("Flat")],["warm",qsTr("Warm")],["clear",qsTr("Clarity")],["punch",qsTr("Punch")],["balanced",qsTr("Balanced")]]
                    delegate:Btn {
                        required property var modelData
                        objectName:"eq"+modelData[0]
                        text:modelData[1];kind:"outline";Layout.fillWidth:true;Layout.preferredWidth:1
                        pad:6;implicitHeight:ui.px(33)
                        onClicked:dialog.applyPreset(modelData[0])
                    }
                }
            }
            Repeater {
                model:[{id:"bass",label:qsTr("Bass")},{id:"mid",label:qsTr("Midrange")},{id:"high",label:qsTr("Treble")}]
                delegate:RowLayout {
                    id:band
                    required property var modelData
                    Layout.fillWidth:true
                    Tagline{text:band.modelData.label;Layout.preferredWidth:ui.px(108)}
                    VolumeControl{
                        Layout.fillWidth:true;implicitHeight:ui.px(23)
                        from:-12;to:12;stepSize:1
                        Accessible.name:band.modelData.label
                        value:dialog[band.modelData.id]
                        onMoved:dialog[band.modelData.id]=Math.round(value)
                    }
                    Txt{Layout.preferredWidth:ui.px(57);horizontalAlignment:Text.AlignRight;text:dialog[band.modelData.id]+" dB"}
                }
            }
            RowLayout{
                Layout.fillWidth:true
                Flip{Layout.fillWidth:true;text:qsTr("Normalize loudness");on:dialog.normalize;onToggledTo:b=>dialog.normalize=b}
                StepBox{visible:dialog.normalize;objectName:"targetLoudness";label:qsTr("Target loudness");low:-24;high:-9;value:-dialog.target;onEdited:n=>dialog.target=-n}
                Txt{visible:dialog.normalize;text:"LUFS"}
            }
        }
        Divider{Layout.fillWidth:true}
        RowLayout{
            Layout.fillWidth:true
            Btn{
                objectName:"original"
                kind:"outline";text:qsTr("Original")
                symbol:dialog.playing&&dialog.part===-1?"pause":"play";solid:true
                onClicked:dialog.listen(-1)
            }
            Btn {
                objectName:"tryEdit"
                text:dialog.prepared&&dialog.split?qsTr("Part 1"):qsTr("Preview edit")
                symbol:dialog.playing&&dialog.part===0?"pause":"play";solid:true
                active:dialog.part===0;kind:"outline";enabled:dialog.valid
                onClicked:if(dialog.prepared)dialog.listen(0);else dialog.submit(false)
            }
            Btn {
                objectName:"trySecond"
                visible:dialog.prepared&&dialog.split
                kind:"outline";text:qsTr("Part 2")
                symbol:dialog.playing&&dialog.part===1?"pause":"play";solid:true
                active:dialog.part===1
                onClicked:dialog.listen(1)
            }
            Item {Layout.fillWidth:true}
            PlaybackTime {
                visible:dialog.playing;color:ui.active
                text:ui.time(dialog.sound?.position||0)
                widthSample:ui.time(dialog.source?.duration||0)
            }
            VolumeControl {implicitWidth:ui.px(82);value:player.volume;onMoved:player.volume=value}
        }
        Wave{
            visible:dialog.part>=0
            Layout.fillWidth:true;implicitHeight:ui.px(34)
            samples:dialog.source?dialog.source.wave:""
            progress:dialog.part>=0&&dialog.sound&&dialog.source?dialog.sound.position/dialog.source.duration:0
            onSeek:at=>{dialog.sound.seek(at);dialog.sound.resume()}
        }
        Txt {
            Layout.fillWidth:true;font.pixelSize:ui.sm;wrapMode:Text.Wrap
            color:dialog.valid?ui.muted:ui.orange
            text:dialog.valid?qsTr("Click the waveform to adjust the selection. Saving creates new FLAC files and keeps the original.")
                :((dialog.fadeIn+dialog.fadeOut)/10>dialog.maxFade?qsTr("Shorten the fades to fit the selection."):
                dialog.mode==="join"&&!dialog.joined?qsTr("Choose another track"):qsTr("Check the title and selection length."))
        }
    }
}
