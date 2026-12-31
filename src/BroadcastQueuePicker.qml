pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:picker
    objectName:"broadcastQueuePicker"
    heading:qsTr("Add to broadcast queue")
    targetWidth:ui.px(570)
    gap:ui.px(10)
    property string section:"tracks"
    property int expanded:0
    readonly property var preview:player.idNow?player.current:null
    readonly property bool compact:width<ui.px(428)
    readonly property var results:{
        if(!visible)return []
        const query=search.text.trim().toLowerCase()
        const rows=[]
        if(section==="playlists"){
            for(const list of win.playlists){
                if(query&&!list.name.toLowerCase().includes(query))continue
                const items=showQueue.forList(list)
                rows.push({list:list,items:items})
                if(expanded===list.id)for(const e of items)rows.push({entry:e,child:true})
            }
        }else{
            for(const t of win.activeTracks){
                if((t.meta.kind==="speech")!==(section==="speech"))continue
                if(query&&![t.meta.title,t.meta.artist,t.meta.genre,t.meta.album].join(" ").toLowerCase().includes(query))continue
                rows.push({entry:{id:t.id}})
            }
        }
        return rows
    }
    function browse(){
        section="tracks";expanded=0;search.clear()
        open()
    }
    function switchTo(key){
        section=key;expanded=0;search.clear()
        resultsView.positionViewAtBeginning()
    }
    function toggleList(id,index){
        expanded=expanded===id?0:id
        if(expanded)Qt.callLater(()=>resultsView.positionViewAtIndex(index,ListView.Beginning))
    }
    onOpened:search.forceActiveFocus()
    Field {
        id:search
        objectName:"broadcastQueueSearch"
        Layout.fillWidth:true
        symbol:"search"
        placeholderText:picker.section==="playlists"?qsTr("Search playlists"):qsTr("Search tracks")
        onTextChanged:resultsView.positionViewAtBeginning()
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(6)
        Repeater {
            model:[{id:"tracks",name:qsTr("Tracks")},{id:"playlists",name:qsTr("Playlists")},{id:"speech",name:qsTr("Speech")}]
            delegate:Btn {
                required property var modelData
                objectName:"broadcastBrowse"+modelData.id
                text:modelData.name;active:picker.section===modelData.id
                pad:ui.px(12);implicitHeight:ui.px(32)
                textSize:ui.px(13)
                onClicked:picker.switchTo(modelData.id)
            }
        }
        Item {Layout.fillWidth:true}
    }
    ListView {
        id:resultsView
        objectName:"broadcastChoices"
        Layout.fillWidth:true
        Layout.preferredHeight:Math.min(ui.px(375),Math.max(ui.px(140),win.height-ui.px(308)))
        model:picker.results
        clip:true;boundsBehavior:Flickable.StopAtBounds
        currentIndex:-1
        ScrollBar.vertical:ScrollBar {width:ui.px(5);policy:ScrollBar.AsNeeded}
        delegate:Rectangle {
            id:row
            required property var modelData
            required property int index
            readonly property var list:modelData.list
            readonly property var track:showQueue.track(modelData.entry)
            readonly property bool child:!!modelData.child
            readonly property bool listening:!!track&&player.idNow===track.id&&player.playing
            readonly property bool openList:!!list&&picker.expanded===list.id
            readonly property bool speech:track?.meta.kind==="speech"
            width:resultsView.width
            height:ui.px(child?51:59)
            color:pointer.hovered?ui.hover:"transparent";radius:ui.radius
            HoverHandler {id:pointer}
            Rectangle {
                visible:row.child
                x:win.rtl?parent.width-ui.px(20):ui.px(19);width:1;height:parent.height;color:ui.border
            }
            RowLayout {
                anchors.fill:parent;anchors.leftMargin:ui.px(row.child?34:2);anchors.rightMargin:ui.px(9)
                spacing:ui.px(picker.compact?5:10)
                Rectangle {
                    visible:!!row.list||row.speech
                    implicitWidth:ui.px(row.child?33:39);implicitHeight:implicitWidth
                    color:ui.alpha(row.speech?ui.pink:ui.active,.11);radius:ui.radius
                    Glyph {
                        anchors.centerIn:parent;tint:row.speech?ui.pink:ui.active
                        name:row.speech?"mic":"list-music"
                    }
                    TapHandler {enabled:!!row.list;onTapped:picker.toggleList(row.list.id,row.index)}
                }
                Cover {
                    visible:!row.list&&!row.speech
                    edge:ui.px(row.child?33:39);rounding:ui.radius
                    meta:row.track?.meta||null
                }
                ColumnLayout {
                    objectName:row.list?"broadcastInspect"+row.list.id:""
                    spacing:ui.px(3);Layout.fillWidth:true;Layout.minimumWidth:0
                    Txt {
                        Layout.fillWidth:true;font.weight:Font.DemiBold
                        text:row.list?.name||row.track?.meta.title||""
                        color:row.openList?ui.active:ui.ink
                    }
                    Txt {
                        Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted
                        text:row.list?qsTr("%Ln tracks","",row.modelData.items.length)+"  ·  "+
                            ui.time(showQueue.duration(row.modelData.items)):
                            [row.speech?qsTr("Speech"):row.track?.meta.artist||row.track?.meta.genre,
                                row.modelData.entry?.cues?.length?qsTr("Voice-overs"):"",
                                ui.time(row.track?.duration||0)].filter(Boolean).join("  ·  ")
                    }
                    TapHandler {enabled:!!row.list;onTapped:picker.toggleList(row.list.id,row.index)}
                    HoverHandler {enabled:!!row.list;cursorShape:Qt.PointingHandCursor}
                }
                Btn {
                    objectName:row.list?"broadcastExpand"+row.list.id:"broadcastListen"+(row.track?.id||0)
                    symbol:row.list?(row.openList?"chevron-down":win.rtl?"chevron-left":"chevron-right"):row.listening?"pause":"headphones"
                    implicitHeight:ui.px(31);iconSize:ui.px(16)
                    hint:row.list?qsTr("View playlist tracks"):row.listening?qsTr("Pause private preview"):qsTr("Preview in headphones")
                    ink:row.listening?ui.blue:ui.soft
                    onClicked:if(row.list)picker.toggleList(row.list.id,row.index);else showQueue.preview(row.track)
                }
                Btn {
                    objectName:row.list?"broadcastAppendList"+row.list.id:"broadcastAppend"+(row.track?.id||0)
                    enabled:row.list?row.modelData.items.length>0:!!row.track
                    symbol:"plus";ink:ui.active;kind:"outline";iconSize:ui.px(15)
                    pad:ui.px(9);implicitHeight:ui.px(31);textSize:ui.sm
                    text:row.list?qsTr("Add all"):qsTr("Add")
                    hint:qsTr("Add to end of broadcast queue")
                    onClicked:{
                        if(showQueue.append(row.list?row.modelData.items:[row.modelData.entry]))picker.close()
                    }
                }
            }
        }
        Txt {
            visible:resultsView.count===0
            anchors.centerIn:parent;color:ui.muted
            text:picker.section==="playlists"?qsTr("No matching playlists"):qsTr("No matching tracks")
        }
    }
    Divider {Layout.fillWidth:true}
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(10)
        Glyph {name:"headphones";tint:ui.blue}
        ColumnLayout {
            Layout.fillWidth:true;spacing:ui.px(2)
            Txt {
                Layout.fillWidth:true
                text:picker.preview?.meta.title||qsTr("Private preview")
                color:ui.blue;font.weight:Font.DemiBold
            }
            Txt {
                Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm
                text:!player.volume?qsTr("Private preview is muted."):picker.preview?
                    qsTr("Private preview")+"  ·  "+qsTr("Only you"):qsTr("New items go to the end. Playback continues.")
            }
        }
        VolumeControl {
            objectName:"broadcastPreviewVolume"
            visible:!picker.compact
            implicitWidth:ui.px(82)
            value:player.volume;tone:ui.blue
            onMoved:player.volume=value
        }
        PlaybackTime {
            visible:!!picker.preview
            font.pixelSize:ui.sm;color:ui.soft;text:ui.time(player.position)
        }
        Btn {
            visible:!!picker.preview||!player.volume
            objectName:"broadcastCueToggle"
            symbol:!player.volume?"volume-2":player.playing?"pause":"play";solid:!!player.volume
            ink:ui.blue;fill:ui.alpha(ink,.12);corners:height/2
            hint:!player.volume?qsTr("Unmute preview"):player.playing?qsTr("Pause private preview"):qsTr("Preview in headphones")
            onClicked:if(!player.volume)player.mute();else player.toggleCurrent()
        }
    }
}
