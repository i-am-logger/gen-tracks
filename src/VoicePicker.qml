pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:picker
    objectName:"voicePicker"
    property int slot:-1
    property int boardId:0
    property int preview:0
    property var pinned:null
    property bool all:false
    property var onChoice:null
    readonly property var board:voiceBoard.boards[boardId]||voiceBoard.current
    readonly property var rows:{
        if(!visible||pinned)return []
        const q=filter.text.trim().toLowerCase()
        return (all?win.activeTracks:voiceBoard.speech).filter(t=>
            [t.meta.title,t.meta.artist,t.meta.album,t.meta.genre].join(" ").toLowerCase().includes(q))
    }
    function choose(pad,callback=null){
        filter.clear()
        pinned=null;slot=pad;onChoice=callback
        boardId=voiceBoard.index;all=false
        open()
        filter.forceActiveFocus()
    }
    function pin(track){
        pinned=track;onChoice=null
        boardId=voiceBoard.index;slot=-1
        open()
    }
    function assign(track,pad){
        const fn=onChoice
        close()
        if(fn){
            if(track.meta.kind==="speech")fn(track.id)
            else win.ask(qsTr("Mark this recording as speech?"),track.meta.title,qsTr("Set media type"),()=>{
                win.mark([track.id],{kind:"speech"})
                fn(track.id)
            },false)
            return
        }
        voiceBoard.index=boardId
        voiceBoard.expanded=true
        voiceBoard.place(pad,track.id)
    }
    heading:pinned?qsTr("Add to soundboard"):qsTr("Choose a voice recording")
    targetWidth:ui.px(586)
    extraText:pinned?"":qsTr("Import audio")
    extraIcon:"import"
    onExtra:{all=true;filter.clear();backend.importFiles()}
    onAboutToHide:{
        if(preview&&backend.broadcast.privateVoice&&backend.broadcast.voiceId===preview)backend.broadcast.stopVoice()
        preview=0
    }
    RowLayout {
        Layout.fillWidth:true;visible:!!picker.pinned
        Txt {
            Layout.fillWidth:true
            text:picker.pinned?.meta.title||""
            color:ui.soft
        }
        Pick {
            objectName:"chooseBoard"
            Layout.maximumWidth:ui.px(224)
            items:voiceBoard.boards.map((b,i)=>({key:i,label:voiceBoard.title(i)}))
            value:picker.boardId
            onSelected:key=>picker.boardId=key
        }
    }
    GridLayout {
        visible:!!picker.pinned;Layout.fillWidth:true
        columns:2;columnSpacing:ui.px(10);rowSpacing:ui.px(10)
        Repeater {
            model:6
            delegate:Btn {
                required property int index
                readonly property var recording:voiceBoard.recording(picker.board.pads[index])
                objectName:"pinPad"+index
                Layout.fillWidth:true;Layout.preferredWidth:1
                text:(index+1)+"  ·  "+(recording?.meta.title||qsTr("Empty pad"))
                hint:text;symbol:recording?"replace":"plus"
                kind:"outline";ink:recording?ui.soft:ui.active
                implicitHeight:ui.px(56)
                onClicked:picker.assign(picker.pinned,index)
            }
        }
    }
    RowLayout {
        visible:!picker.pinned
        Layout.fillWidth:true
        Field {
            id:filter;objectName:"dropSearch"
            Layout.fillWidth:true;placeholderText:qsTr("Search your library");symbol:"search"
        }
        Pick {
            objectName:"dropKind";value:picker.all
            items:[{key:false,label:qsTr("Speech"),icon:"mic"},{key:true,label:qsTr("All types")}]
            onSelected:key=>picker.all=key
        }
    }
    Btn {
        visible:!picker.pinned&&!player.volume
        symbol:"volume-2";text:qsTr("Unmute monitor")
        ink:ui.active;textSize:ui.sm
        onClicked:player.mute()
    }
    ListView {
        id:results
        visible:!picker.pinned
        Layout.fillWidth:true
        implicitHeight:Math.max(ui.px(150),Math.min(ui.px(344),win.height-ui.px(320)))
        clip:true;spacing:ui.px(3)
        boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ScrollBar{}
        model:picker.rows
        delegate:Rectangle {
            id:row
            required property var modelData
            required property int index
            width:results.width-ui.px(10)
            height:ui.px(57);radius:ui.radius
            color:hot.hovered?ui.hover:"transparent"
            HoverHandler{id:hot}
            RowLayout {
                anchors.fill:parent;anchors.margins:ui.px(7);spacing:ui.px(10)
                Cover {edge:ui.px(40);meta:row.modelData.meta}
                ColumnLayout {
                    Layout.fillWidth:true
                    Txt {Layout.fillWidth:true;text:row.modelData.meta.title;font.weight:Font.DemiBold}
                    Txt {
                        Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted
                        text:[row.modelData.meta.artist,row.modelData.meta.genre,ui.time(row.modelData.duration)].filter(Boolean).join("  ·  ")
                    }
                    TapHandler {onTapped:picker.assign(row.modelData,picker.slot)}
                    HoverHandler {cursorShape:Qt.PointingHandCursor}
                }
                Btn {
                    objectName:"listenRecording"+row.index
                    readonly property bool listening:backend.broadcast.privateVoice&&backend.broadcast.voiceId===row.modelData.id
                    hint:listening?qsTr("Stop"):qsTr("Preview in headphones")
                    symbol:listening?"square":"headphones";active:listening
                    onClicked:{picker.preview=row.modelData.id;voiceBoard.play(row.modelData,true)}
                }
                Btn {
                    objectName:"pickDrop"+row.index;kind:"outline";symbol:"plus"
                    hint:qsTr("Assign voice");onClicked:picker.assign(row.modelData,picker.slot)
                }
            }
        }
        Empty {
            anchors.fill:parent;symbol:"mic";visible:!results.count
            heading:qsTr("No matching recordings")
            action:picker.all?qsTr("Import audio"):qsTr("All types")
            onClicked:if(picker.all)picker.extra();else picker.all=true
        }
    }
    Btn {
        visible:!picker.pinned&&!picker.onChoice
        text:qsTr("Create voice-over");symbol:"mic";ink:ui.active
        Layout.fillWidth:true;kind:"outline"
        onClicked:{picker.close();voiceStudio.show(0,picker.slot)}
    }
}
