pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id:order
    required property var desk
    readonly property var project:desk.project
    readonly property bool compact:width<ui.px(885)
    readonly property bool tight:width<ui.px(722)
    readonly property bool finished:!!desk.playerTrack&&!desk.playerTrack.meta.trashed
    spacing:ui.px(win.shortWindow?7:12)
    function reveal(at){
        Qt.callLater(()=>{if(at>=0&&at<parts.count)parts.positionViewAtIndex(at,ListView.Contain)})
    }
    function edit(i){
        const row=desk.parts[i]
        if(desk.spoken(row))desk.turn(i,row.kind,true)
        else if(row.kind==="recording")desk.turn(i,row.kind,true)
        else desk.recordings(i,"music",true)
    }
    function actions(btn,i){
        const rows=[
            {key:"talk",label:qsTr("Insert dialogue"),icon:"mic"},
            {key:"station",label:qsTr("Insert station ID"),icon:"radio"},
            {key:"music",label:qsTr("Insert music"),icon:"music"},
            {key:"recording",label:qsTr("Insert voice recording"),icon:"file-audio"},
            {line:true},{key:"copy",label:qsTr("Duplicate"),icon:"copy"},
            {key:"delete",label:qsTr("Remove part"),icon:"trash-2",danger:true}]
        if(desk.parts[i].kind==="recording")rows.splice(5,0,{key:"swap",label:qsTr("Replace recording"),icon:"replace"})
        options.show(btn,rows,key=>{
            if(key==="copy")desk.insert(i+1,[Object.assign({},desk.parts[i])])
            else if(key==="delete")desk.edit(desk.parts.filter((v,n)=>n!==i))
            else if(key==="swap")desk.recordings(i,"recording",true)
            else if(key==="music"||key==="recording")desk.recordings(i+1,key)
            else desk.turn(i+1,key)
        },ui.px(270),true)
    }
    function musicMenu(anchor){
        const rows=[{key:0,label:qsTr("Choose a track"),icon:"music"}]
        if(desk.lists.length)rows.push({line:true})
        options.show(anchor,rows.concat(desk.lists),key=>{
            if(!key){desk.recordings(desk.parts.length,"music");return}
            const list=desk.lists.find(t=>t.key===key)
            if(!list)return
            win.ask(qsTr("Add this playlist?"),qsTr("Space the music from %1 between the current parts, in playlist order.").arg(list.label),qsTr("Add music"),()=>desk.showOrder(list),false)
        },ui.px(338))
    }
    RowLayout {
        Layout.fillWidth:true
        Field {
            objectName:"showTitle"
            Layout.fillWidth:true
            text:order.project.title;maximumLength:160
            placeholderText:qsTr("Episode title")
            font.weight:Font.DemiBold;font.pixelSize:ui.px(18)
            onTextEdited:order.desk.update({title:text})
        }
        Btn{
            objectName:"undoShow";visible:!!order.desk.lastEdit;symbol:"undo-2";hint:qsTr("Undo last change")
            onClicked:{order.desk.update({segments:order.desk.lastEdit});order.desk.lastEdit=null}
        }
        Btn{
            objectName:"showMix";symbol:"sliders-horizontal";text:order.compact?"":qsTr("Mix settings")
            kind:"outline";hint:qsTr("Mix settings")
            onClicked:mix.show()
        }
    }
    RowLayout{
        Layout.fillWidth:true;spacing:ui.px(order.tight?4:8)
        Repeater {
            model:[{id:"talk",name:qsTr("Dialogue"),icon:"mic"},{id:"station",name:qsTr("Station ID"),icon:"radio"},
                   {id:"music",name:qsTr("Music"),icon:"music"},{id:"recording",name:qsTr("Recording"),icon:"file-audio"}]
            delegate:Btn {
                required property var modelData
                objectName:"append"+modelData.id
                text:modelData.name;symbol:modelData.icon;textSize:ui.px(order.compact?12:13);iconSize:ui.px(15)
                pad:ui.px(order.tight?7:11);kind:"subtle";implicitHeight:ui.px(35)
                onClicked:{
                    if(modelData.id==="music")order.musicMenu(this)
                    else if(modelData.id==="recording")order.desk.recordings(order.desk.parts.length,"recording")
                    else order.desk.turn(order.desk.parts.length,modelData.id)
                }
            }
        }
        Item{Layout.fillWidth:true}
        Txt{
            visible:!order.compact
            color:ui.muted;font.pixelSize:ui.sm
            text:qsTr("%Ln songs","",order.desk.music.length)
        }
    }
    ListView {
        id:parts
        objectName:"showParts"
        clip:true;spacing:ui.px(7)
        Layout.fillWidth:true;Layout.fillHeight:true
        boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ScrollBar{}
        model:order.visible?order.desk.parts.length:0
        delegate:Rectangle {
            id:row
            required property int index
            objectName:"showPart"+index
            readonly property var part:order.desk.parts[index]||{}
            readonly property var t:win.findTrack(part.track)
            readonly property bool voice:order.desk.spoken(part)
            readonly property bool music:part.kind==="music"
            readonly property bool overlay:part.placement==="intro"||part.placement==="outro"
            readonly property var host:order.desk.speakers[part.host-1]
            readonly property bool invalid:(!voice&&(!t||t.meta.trashed))||(overlay&&order.desk.parts[index-1]?.kind!=="music")
            readonly property color tint:invalid?ui.danger:music?ui.pink:voice?order.desk.colorFor((part.host||1)-1):ui.blue
            readonly property string name:voice?(part.kind==="station"?qsTr("Station ID")+"  ·  ":"")+(host?.name||""):music?qsTr("Music"):qsTr("Voice recording")
            readonly property string source:"part"+index
            readonly property string placement:overlay?(part.placement==="intro"?qsTr("Over intro"):qsTr("Over outro")):
                !music&&order.desk.parts[index-1]?.kind==="music"?qsTr("After track"):""
            readonly property var cue:order.desk.output?.timeline?.[index]
            width:parts.width-ui.px(9)
            height:ui.px(order.tight?82:78)
            color:hover.hovered?ui.hover:ui.raised;radius:ui.radius
            border.color:invalid?ui.danger:overlay?ui.alpha(tint,.46):ui.line
            HoverHandler{id:hover}
            RowLayout {
                anchors.fill:parent;anchors.leftMargin:ui.px(13);anchors.rightMargin:ui.px(7)
                spacing:ui.px(order.tight?5:10)
                Txt {
                    visible:!order.tight
                    Layout.preferredWidth:ui.px(row.cue?47:28)
                    text:row.cue?ui.time(row.cue.start):String(row.index+1).padStart(2,"0")
                    color:ui.muted;font.family:"monospace";font.pixelSize:ui.sm
                }
                Rectangle{
                    implicitWidth:ui.px(36);implicitHeight:width
                    color:ui.alpha(row.tint,.13);radius:row.music?ui.radius:width/2
                    Cover{visible:row.music&&!!row.t;edge:parent.width;meta:row.t?.meta||null}
                    Glyph{anchors.centerIn:parent;visible:!row.music||!row.t;name:row.invalid?"circle-alert":row.part.kind==="station"?"radio":"mic";tint:row.tint;edge:ui.px(18)}
                }
                ColumnLayout{
                    Layout.fillWidth:true;Layout.fillHeight:true;spacing:ui.px(4)
                    RowLayout{
                        Layout.fillWidth:true
                        Txt{
                            Layout.maximumWidth:order.width*.3;text:row.name;color:row.tint
                            font.weight:Font.DemiBold;font.pixelSize:ui.px(13)
                        }
                        Txt{
                            visible:!!row.placement
                            text:"·  "+row.placement+(row.part.offsetMs?" "+row.part.offsetMs/1000+"s":"")
                            font.pixelSize:ui.sm;color:row.invalid?ui.danger:ui.muted
                        }
                        Txt {
                            visible:!!row.part.citations?.length
                            text:(row.part.citations||[]).map(id=>"["+id+"]").join(" ")
                            font.pixelSize:ui.sm;color:ui.active
                        }
                        Item{Layout.fillWidth:true}
                        Txt{
                            visible:!order.compact;Layout.maximumWidth:ui.px(134)
                            text:row.voice?ui.model(row.host?.engine||""):ui.time(row.t?.duration||0)
                            color:ui.muted;font.pixelSize:ui.sm
                        }
                    }
                    Txt{
                        Layout.fillWidth:true;wrapMode:Text.Wrap;maximumLineCount:2
                        text:row.invalid?(row.overlay?qsTr("Place a song directly above this voice-over."):qsTr("Recording unavailable. Choose a replacement.")):
                            row.voice?row.part.text:row.t?.meta.title||""
                        color:row.invalid?ui.danger:ui.ink
                    }
                    TapHandler {onTapped:order.edit(row.index)}
                    HoverHandler {cursorShape:Qt.PointingHandCursor}
                }
                Btn{
                    objectName:"hearPart"+row.index;implicitWidth:ui.px(30)
                    symbol:order.desk.previewing===row.source?"square":"play"
                    solid:true;hint:qsTr("Preview");enabled:!backend.broadcast.active&&!row.invalid
                    onClicked:{
                        if(order.desk.previewing===row.source){order.desk.stopSample();return}
                        if(row.voice){
                            if(!order.desk.engine(row.host?.engine)?.ready){order.desk.engines();return}
                            order.desk.sample(row.host,row.part.text,row.source)
                        }else {order.desk.stopSample();order.desk.listen(row.t,row.source)}
                    }
                }
                Btn {
                    objectName:"editPart"+row.index;symbol:"pencil";implicitWidth:ui.px(31);hint:qsTr("Edit part")
                    onClicked:order.edit(row.index)
                }
                ColumnLayout{
                    spacing:0
                    Btn{
                        objectName:"movePartUp"+row.index
                        implicitHeight:ui.px(27);implicitWidth:ui.px(30);symbol:"arrow-up";iconSize:ui.px(14)
                        enabled:row.index>0;hint:qsTr("Move up")
                        onClicked:order.desk.move(row.index,row.index-1)
                    }
                    Btn{
                        objectName:"movePartDown"+row.index
                        implicitHeight:ui.px(27);implicitWidth:ui.px(30);symbol:"arrow-down";iconSize:ui.px(14)
                        enabled:row.index+1<parts.count;hint:qsTr("Move down")
                        onClicked:order.desk.move(row.index,row.index+1)
                    }
                }
                Btn {
                    objectName:"partMenu"+row.index
                    symbol:"ellipsis";implicitWidth:ui.px(29);hint:qsTr("Insert or remove parts")
                    onClicked:order.actions(this,row.index)
                }
            }
        }
        Empty{
            anchors.fill:parent;visible:!parts.count
            symbol:"mic";heading:qsTr("What comes first?")
            explanation:qsTr("Add music, a station ID or a recorded voice above. You can also start with a script.")
            action:qsTr("Write script")
            onClicked:order.desk.step=0
        }
    }
    RowLayout {
        Layout.fillWidth:true
        visible:!order.desk.busy
        spacing:ui.px(9)
        Txt{
            Layout.fillWidth:true;font.weight:Font.DemiBold;color:order.finished?ui.green:ui.soft
            text:order.finished?qsTr("Episode ready")+"  ·  "+ui.time(order.desk.playerTrack.duration):
                order.desk.missing.length?qsTr("Set up the missing voices"):!order.desk.parts.length?qsTr("No parts yet"):
                !order.desk.hasSpeech?qsTr("Add some speech"):!order.project.title.trim()?qsTr("Enter an episode title"):
                qsTr("Estimated length  ·  %1").arg(ui.time(order.desk.estimated))
        }
        Btn{
            visible:order.finished;symbol:backend.broadcast.active?"headphones":"play"
            hint:backend.broadcast.active?qsTr("Private preview"):qsTr("Play episode")
            text:order.compact?"":hint;kind:"outline"
            onClicked:player.toggle(order.desk.playerTrack,[order.desk.playerTrack])
        }
        Btn{
            visible:order.finished;symbol:"list-music";hint:qsTr("Open playlist");enabled:!!order.desk.output?.playlist
            onClicked:win.go("playlist",order.desk.output.playlist)
        }
        Btn{
            visible:order.finished;symbol:"folder-open";hint:qsTr("Show file")
            onClicked:backend.showFile(order.desk.playerTrack.path)
        }
        Btn{
            objectName:"renderEpisode";kind:"primary"
            symbol:order.desk.missing.length?"download":"audio-lines"
            enabled:order.desk.hasSpeech&&!!order.project.title.trim()
            text:order.desk.missing.length?qsTr("Set up voices"):order.finished?qsTr("Render again"):qsTr("Build episode")
            onClicked:order.desk.render()
        }
    }
    Modal{
        id:mix;objectName:"podcastMix"
        heading:qsTr("Mix settings")
        property int duck:14;property int pauseMs:300
        function show(){duck=order.project.duckDb;pauseMs=order.project.gapMs;voiceSeed.reset(order.project.seed,true);open()}
        confirmText:qsTr("Apply")
        canAccept:!voiceSeed.visible||voiceSeed.valid
        onAccepted:{order.desk.update({duckDb:duck,gapMs:pauseMs,seed:voiceSeed.text?Number(voiceSeed.text):null});close()}
        SeedChoice {
            id:voiceSeed;fieldName:"voiceSeed";speech:true
            visible:order.desk.speakers.some(h=>h.engine!=="kokoro");Layout.fillWidth:true
        }
        RowLayout{
            Layout.fillWidth:true
            Txt {Layout.fillWidth:true;text:qsTr("Music reduction")}
            StepBox {label:qsTr("Music reduction");value:mix.duck;low:4;high:32;onEdited:n=>mix.duck=n}
            Txt {text:"dB";color:ui.muted}
        }
        Txt{
            Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.soft
            text:qsTr("Music dips smoothly while a voice plays over the intro or outro. A higher number makes the music quieter.")
        }
        RowLayout{
            Layout.fillWidth:true
            Txt {Layout.fillWidth:true;text:qsTr("Pause between voices")}
            StepBox {label:qsTr("Pause");value:mix.pauseMs;low:0;high:3000;step:50;onEdited:n=>mix.pauseMs=n}
            Txt {text:"ms";color:ui.muted}
        }
    }
}
