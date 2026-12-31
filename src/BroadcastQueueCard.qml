pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id:card
    objectName:"broadcastQueueCard"
    readonly property var queue:showQueue
    readonly property var current:queue.current
    readonly property bool compact:width<ui.px(335)
    readonly property int rowHeight:ui.px(win.compactHeight?47:54)
    Layout.fillWidth:true
    spacing:ui.px(10)

    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(6)
        Txt {
            Layout.fillWidth:true
            text:qsTr("Broadcast queue")
            font.pixelSize:ui.px(17);font.weight:Font.Bold
        }
        Btn {
            objectName:"broadcastAutoDj"
            symbol:"auto-dj";active:card.queue.dj.active
            text:card.width>=ui.px(355)&&!card.queue.dj.active?qsTr("Auto DJ"):""
            textSize:ui.sm;pad:text?ui.px(6):0;implicitHeight:ui.px(31)
            hint:active?qsTr("Auto DJ · %1").arg(card.queue.dj.preset.label):qsTr("Mix songs in the broadcast queue")
            onClicked:autoDjDialog.showProgram()
        }
        Btn {
            visible:card.queue.dj.active
            objectName:"broadcastMixNow"
            enabled:card.queue.dj.canMix
            symbol:"blend";hint:qsTr("Mix now");implicitHeight:ui.px(31)
            onClicked:card.queue.dj.mixNow()
        }
        Btn {
            objectName:"broadcastRepeat"
            symbol:"repeat";hint:qsTr("Loop broadcast queue")
            active:station.loop
            implicitHeight:ui.px(31)
            Accessible.role:Accessible.CheckBox;Accessible.checked:active
            onClicked:station.loop=!station.loop
        }
        Btn {
            objectName:"broadcastQueueAdd"
            kind:"primary";symbol:"plus";text:qsTr("Add")
            hint:qsTr("Add tracks, playlists or speech")
            implicitHeight:ui.px(31);textSize:ui.px(13)
            pad:ui.px(10);iconSize:ui.px(16)
            onClicked:showPicker.browse()
        }
    }
    Txt {
        visible:!card.queue.hasSong
        Layout.fillWidth:true
        wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.px(13)
        text:qsTr("Add tracks, playlists or speech. Press Play when you’re ready.")
    }
    RowLayout {
        visible:card.queue.hasSong
        Layout.fillWidth:true;spacing:ui.px(9)
        Cover {
            visible:!!card.current
            edge:ui.px(card.compact?40:46)
            meta:card.current?.meta||null;station:true;rounding:ui.radius
        }
        ColumnLayout {
            Layout.fillWidth:true;spacing:ui.px(2)
            RowLayout {
                Layout.fillWidth:true;spacing:ui.px(6)
                Rectangle {
                    visible:card.queue.playing
                    implicitWidth:ui.px(6);implicitHeight:implicitWidth;radius:width/2;color:ui.green
                }
                Tagline {
                    Layout.fillWidth:true
                    text:!card.current?qsTr("Ready"):card.queue.loading?qsTr("Loading…"):
                        card.queue.playing?qsTr("Now playing")+(card.queue.dj.active?"  ·  "+card.queue.dj.preset.label:""):qsTr("Paused")
                    color:card.queue.playing?ui.green:ui.active
                }
            }
            Txt {
                objectName:"broadcastNowTitle"
                Layout.fillWidth:true;font.weight:Font.DemiBold
                text:card.current?.meta?.title||qsTr("Start queue")
            }
            Txt {
                Layout.fillWidth:true;visible:!!text
                color:ui.muted;font.pixelSize:ui.sm
                text:[card.current?.meta?.artist,card.current?.meta?.genre].filter(Boolean).join("  ·  ")
            }
        }
        Btn {
            objectName:"broadcastPlay"
            symbol:card.queue.busy?"pause":"play";solid:true
            enabled:card.queue.hasSong
            hint:card.queue.busy?qsTr("Pause broadcast audio"):qsTr("Play broadcast queue")
            ink:ui.base;fill:ui.ink;corners:height/2
            implicitHeight:ui.px(36);iconSize:ui.px(16)
            onClicked:card.queue.toggleCurrent()
        }
        Btn {
            visible:!!card.current
            objectName:"broadcastNext"
            symbol:"skip-forward";solid:true
            enabled:!!card.queue.upcoming.length
            hint:qsTr("Next in broadcast queue")
            implicitHeight:ui.px(28)
            onClicked:card.queue.skip()
        }
    }
    ColumnLayout {
        visible:!!card.current
        Layout.fillWidth:true;spacing:ui.px(4)
        Wave {
            objectName:"broadcastTimeline"
            Layout.fillWidth:true
            implicitHeight:ui.px(22)
            samples:card.current?.wave||"";rail:!samples
            progress:card.queue.fraction;played:ui.green
            seekable:!!card.current&&!card.queue.locked
            commitOnRelease:true
            ToolTip.visible:hoverAt>=0&&seekable
            ToolTip.text:ui.time(Math.max(0,hoverAt)*(card.current?.duration||0))
            onSeek:at=>card.queue.seek(at)
        }
        RowLayout {
            Layout.fillWidth:true
            PlaybackTime {text:ui.time(card.queue.position);font.pixelSize:ui.sm;color:ui.muted}
            Item {Layout.fillWidth:true}
            PlaybackTime {
                text:"−"+ui.time(Math.max(0,(card.current?.duration||0)-card.queue.position))
                font.pixelSize:ui.sm;color:ui.muted
            }
        }
    }
    Divider {visible:card.queue.hasSong;Layout.fillWidth:true}
    RowLayout {
        visible:card.queue.hasSong
        Layout.fillWidth:true;spacing:ui.px(7)
        Txt {text:qsTr("Up next");font.weight:Font.DemiBold}
        Txt {
            objectName:"broadcastQueueSummary"
            Layout.fillWidth:true
            text:card.queue.upcoming.length?qsTr("%Ln tracks","",card.queue.upcoming.length)+"  ·  "+ui.time(card.queue.remaining):qsTr("End of queue")
            color:ui.muted;font.pixelSize:ui.sm
        }
        Btn {
            objectName:"broadcastQueueClear"
            visible:card.queue.upcoming.length>0
            enabled:!card.queue.locked
            text:qsTr("Clear");hint:qsTr("Clear upcoming items")
            textSize:ui.sm;ink:ui.muted;pad:ui.px(5);implicitHeight:ui.px(25)
            onClicked:card.queue.clear()
        }
    }

    ListView {
        id:list
        objectName:"broadcastQueueItems"
        visible:count>0;clip:true
        Layout.fillWidth:true
        Layout.preferredHeight:card.rowHeight*Math.min(count,win.tallWindow?6:win.shortWindow?3:4)
        boundsBehavior:Flickable.StopAtBounds
        model:card.queue.upcoming
        property int dragKey:0
        property int slot:-1
        property real pointerY:0
        currentIndex:-1
        function updateSlot(){
            slot=Math.min(count-1,Math.max(0,Math.floor((pointerY+contentY-originY)/card.rowHeight)))
        }
        function finish(commit){
            const key=dragKey,to=slot
            dragKey=0;slot=-1
            if(commit&&key&&to>=0)card.queue.move(key,to)
        }
        Timer {
            running:!!list.dragKey
            repeat:true;interval:28
            onTriggered:{
                const distance=list.pointerY<ui.px(16)?-1:list.pointerY>list.height-ui.px(16)?1:0
                if(!distance)return
                list.contentY=Math.max(list.originY,Math.min(list.originY+list.contentHeight-list.height,list.contentY+distance*ui.px(7)))
                list.updateSlot()
            }
        }
        ScrollBar.vertical:ScrollBar {width:ui.px(5);policy:list.contentHeight>list.height?ScrollBar.AsNeeded:ScrollBar.AlwaysOff}
        delegate:Rectangle {
            id:line
            required property var modelData
            required property int index
            readonly property var track:card.queue.track(modelData)
            readonly property bool locked:card.queue.locked===modelData.key
            readonly property bool preview:!!track&&player.idNow===track.id&&player.playing
            readonly property bool speech:track?.meta.kind==="speech"
            readonly property bool selected:list.dragKey===modelData.key
            width:list.width;height:card.rowHeight
            radius:ui.radius
            color:selected?ui.alpha(ui.active,.14):hover.hovered?ui.hover:"transparent"
            objectName:"broadcastQueueItem"+index
            function optionsFor(anchor){
                const key=modelData.key
                options.show(anchor,[
                    {key:"next",label:qsTr("Play next"),icon:"arrow-up-to-line",disabled:index===0||!!card.queue.locked},
                    {key:"up",label:qsTr("Move up"),icon:"arrow-up",disabled:index===0||!!card.queue.locked},
                    {key:"down",label:qsTr("Move down"),icon:"arrow-down",disabled:index===list.count-1||!!card.queue.locked},
                    {key:"remove",label:qsTr("Remove from queue"),icon:"minus",disabled:locked}
                ],action=>{
                    const pos=card.queue.upcoming.findIndex(e=>e.key===key)
                    if(pos<0)return
                    if(action==="remove")card.queue.remove(key)
                    else card.queue.move(key,action==="next"?0:pos+(action==="up"?-1:1))
                },ui.px(220))
            }
            HoverHandler {id:hover}
            RowLayout {
                anchors.fill:parent;anchors.rightMargin:ui.px(4);spacing:ui.px(card.compact?3:7)
                MouseArea {
                    id:grip
                    objectName:"broadcastQueueGrip"+line.index
                    enabled:!card.queue.locked&&list.count>1
                    implicitWidth:ui.px(18);Layout.fillHeight:true
                    cursorShape:pressed?Qt.ClosedHandCursor:Qt.OpenHandCursor
                    preventStealing:true
                    onPressed:event=>{
                        list.dragKey=line.modelData.key
                        list.pointerY=mapToItem(list,event.x,event.y).y
                        list.slot=line.index
                    }
                    onPositionChanged:event=>{
                        if(!pressed||!line.selected)return
                        list.pointerY=mapToItem(list,event.x,event.y).y
                        list.updateSlot()
                    }
                    onCanceled:list.finish(false)
                    onReleased:list.finish(true)
                    Glyph {
                        anchors.centerIn:parent;edge:ui.px(16)
                        name:line.locked?"blend":"grip-vertical"
                        tint:grip.pressed||line.locked?ui.active:ui.faint
                    }
                }
                Item {
                    implicitWidth:ui.px(card.compact?31:37);implicitHeight:implicitWidth
                    Cover {visible:!line.speech;meta:line.track?.meta||null;edge:parent.width;rounding:ui.radius}
                    Rectangle {
                        visible:line.speech;anchors.fill:parent;color:ui.alpha(ui.pink,.13);radius:ui.radius
                        Glyph {anchors.centerIn:parent;name:"mic";tint:ui.pink}
                    }
                }
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;spacing:ui.px(1)
                    Txt {
                        Layout.fillWidth:true;font.weight:Font.DemiBold;font.pixelSize:ui.px(13)
                        text:line.track?.meta.title||""
                    }
                    Txt {
                        Layout.fillWidth:true;color:line.locked?ui.active:ui.muted;font.pixelSize:ui.sm
                        text:line.locked?qsTr("Mixing in"):line.speech?qsTr("Speech"):
                            line.modelData.cues?.length?qsTr("Voice-overs"):line.track?.meta.artist||line.track?.meta.genre||qsTr("Music")
                    }
                }
                Txt {text:ui.time(line.track?.duration||0);font.pixelSize:ui.sm;color:ui.muted}
                Btn {
                    objectName:"broadcastPreviewItem"+line.index
                    symbol:line.preview?"pause":"headphones";ink:line.preview?ui.blue:ui.soft
                    implicitHeight:ui.px(28);iconSize:ui.px(16)
                    hint:line.preview?qsTr("Pause private preview"):qsTr("Preview in headphones")
                    onClicked:card.queue.preview(line.track)
                }
                Btn {
                    objectName:"broadcastQueueMenu"+line.index
                    symbol:"ellipsis";hint:qsTr("Queue actions")
                    implicitHeight:ui.px(27);iconSize:ui.px(16)
                    onClicked:line.optionsFor(this)
                }
            }
            Rectangle {
                visible:list.slot===line.index&&!line.selected
                width:parent.width;height:ui.px(2);color:ui.active
                y:line.index>card.queue.upcoming.findIndex(e=>e.key===list.dragKey)?parent.height-height:0
            }
        }
    }
}
