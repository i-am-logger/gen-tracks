pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id:rack
    property bool media:false
    readonly property var air:backend.broadcast
    readonly property bool wide:width>=ui.px(568)
    readonly property bool tiny:width<ui.px(422)
    readonly property bool expanded:media||voiceBoard.expanded
    readonly property bool previewMode:voiceBoard.headphones||air.privateVoice
    function voiceFromBadge(badge){return badge?.voiceId||0}
    spacing:ui.px(9)
    Layout.fillWidth:true

    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(7)
        Btn {
            objectName:rack.media?"mediaBoard":"voiceDrops"
            symbol:rack.media?"layout-grid":rack.expanded?"chevron-down":"chevron-right"
            pad:ui.px(3);iconSize:ui.px(16)
            implicitHeight:ui.px(32)
            text:qsTr("Voice drops")
            textSize:ui.px(16)
            ink:ui.ink
            hint:rack.media?qsTr("Drag speech to a pad"):qsTr("Show or hide the soundboard")
            onClicked:if(rack.media)voiceBoard.boardMenu(this);else voiceBoard.expanded=!rack.expanded
        }
        Btn {
            objectName:rack.media?"mediaBoards":"selectBoard"
            visible:rack.expanded
            symbol:rack.tiny?"layout-grid":""
            Layout.maximumWidth:ui.px(146)
            text:rack.tiny?"":voiceBoard.name
            hint:qsTr("Soundboards")
            arrow:!rack.tiny
            kind:"outline";pad:rack.tiny?0:ui.px(9);textSize:ui.sm;implicitHeight:ui.px(29)
            onClicked:voiceBoard.boardMenu(this)
        }
        Txt {
            Layout.fillWidth:true
            font.pixelSize:ui.sm
            text:!rack.wide?"":rack.media?qsTr("Drag speech to a pad"):rack.air.active?
                (rack.previewMode?qsTr("Headphones only"):qsTr("Play on air")):!rack.expanded?
                voiceBoard.ready?voiceBoard.name:qsTr("Play a recording over your music"):""
            color:rack.air.active&&!rack.media?(rack.previewMode?ui.blue:ui.orange):ui.muted
        }
        Btn {
            objectName:"dropMonitor"
            visible:!rack.media&&rack.expanded
            symbol:"headphones"
            text:rack.wide?qsTr("Preview"):""
            hint:qsTr("Preview pads in headphones only")
            active:voiceBoard.headphones
            fill:active?ui.selected:"transparent"
            textSize:ui.sm;pad:rack.wide?ui.px(8):0;implicitHeight:ui.px(32)
            onClicked:{
                if(voiceBoard.headphones&&rack.air.privateVoice)rack.air.stopVoice()
                voiceBoard.headphones=!voiceBoard.headphones
            }
        }
        Btn {
            objectName:rack.media?"newMediaVoice":"newDrop"
            symbol:"mic"
            text:rack.tiny?"":qsTr("New voice")
            hint:qsTr("Generate a voice-over")
            ink:ui.active;fill:ui.alpha(ink,.1);pad:rack.tiny?0:ui.px(9)
            textSize:ui.px(13);implicitHeight:ui.px(32)
            onClicked:voiceStudio.show(0,rack.media?-1:voiceBoard.current.pads.indexOf(0))
        }
    }
    GridLayout {
        Layout.fillWidth:true
        visible:rack.expanded
        columns:rack.media&&rack.width>=ui.px(806)?6:rack.width<ui.px(482)?2:3
        columnSpacing:ui.px(7);rowSpacing:ui.px(7)
        Repeater {
            model:6
            delegate:Rectangle {
                id:tile
                required property int index
                readonly property var track:voiceBoard.recording(voiceBoard.current.pads[index])
                readonly property bool playing:!!track&&rack.air.voiceId===track.id
                readonly property bool waiting:!!track&&voiceBoard.pending===track.id
                readonly property color tint:playing?(rack.air.privateVoice?ui.blue:ui.active):
                    waiting?ui.orange:track?voiceBoard.colors[index]:ui.muted
                Layout.fillWidth:true;Layout.preferredWidth:1
                implicitHeight:ui.px(rack.media?52:62)
                radius:ui.radius
                color:ui.mix(ui.raised,tint,hit.pressed?.22:playing||zone.containsDrag?.16:hit.hovered?.1:track?.05:0)
                border.color:playing||hit.visualFocus||zone.containsDrag?ui.active:ui.alpha(tint,track?.38:.22)
                clip:true
                AbstractButton {
                    id:hit
                    objectName:(rack.media?"mediaPad":"voicePad")+tile.index
                    anchors.fill:parent
                    anchors.rightMargin:menu.visible?menu.width:0
                    focusPolicy:Qt.StrongFocus
                    hoverEnabled:true
                    Accessible.name:(tile.track?.meta.title||qsTr("Assign voice"))+" · Alt+"+(tile.index+1)
                    ToolTip.visible:hovered&&!options.visible
                    ToolTip.delay:540
                    ToolTip.text:Accessible.name
                    HoverHandler {cursorShape:Qt.PointingHandCursor}
                    Keys.onReturnPressed:click()
                    onClicked:{
                        if(rack.media&&collection.media.selectedTrack?.meta.kind==="speech")
                            voiceBoard.place(tile.index,collection.media.selectedTrack.id)
                        else if(rack.media||!tile.track)voicePicker.choose(tile.index)
                        else voiceBoard.fire(tile.index)
                    }
                    background:Item {}
                    contentItem:RowLayout {
                        spacing:ui.px(8)
                        Rectangle {
                            Layout.leftMargin:ui.px(10)
                            implicitHeight:ui.px(26);implicitWidth:implicitHeight
                            radius:ui.radius
                            color:ui.alpha(tile.tint,.12)
                            Glyph {
                                anchors.centerIn:parent
                                visible:tile.playing||tile.waiting||hit.hovered
                                name:tile.playing?"square":tile.waiting?"timer":!tile.track||rack.media?"plus":voiceBoard.headphones?"headphones":"play"
                                edge:ui.px(14);tint:tile.tint;solid:tile.playing
                            }
                            Txt {
                                anchors.centerIn:parent;visible:!tile.playing&&!tile.waiting&&!hit.hovered
                                text:tile.index+1;color:tile.tint;font.weight:Font.Bold;font.pixelSize:ui.px(13)
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth:true;Layout.minimumWidth:0
                            spacing:ui.px(3)
                            Txt {
                                Layout.fillWidth:true
                                text:tile.track?.meta.title||qsTr("Assign voice")
                                font.pixelSize:ui.px(13);font.weight:Font.DemiBold
                                color:tile.track?ui.ink:ui.muted
                            }
                            Txt {
                                Layout.fillWidth:true
                                visible:!!tile.track
                                text:tile.waiting?qsTr("After track"):tile.playing?
                                    (rack.air.privateVoice?qsTr("Preview"):qsTr("Playing"))+"  ·  "+ui.time(rack.air.voicePosition):
                                    ui.time(tile.track?.duration||0)+"  ·  Alt+"+(tile.index+1)
                                color:tile.playing||tile.waiting?tile.tint:ui.muted;font.pixelSize:ui.sm
                            }
                        }
                    }
                }
                Btn {
                    id:menu
                    objectName:(rack.media?"mediaPadMenu":"padMenu")+tile.index
                    visible:!!tile.track
                    anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                    implicitHeight:ui.px(30);symbol:"ellipsis";iconSize:ui.px(15)
                    hint:qsTr("Voice drop options")
                    onClicked:voiceBoard.padMenu(this,tile.index)
                }
                Rectangle {
                    visible:tile.playing;anchors.bottom:parent.bottom
                    width:parent.width*Math.min(1,rack.air.voicePosition/Math.max(.1,tile.track?.duration||1))
                    height:ui.px(3);color:tile.tint
                }
                DropArea {
                    id:zone
                    enabled:rack.media
                    anchors.fill:parent
                    keys:["gen-tracks-speech"]
                    onDropped:drop=>{
                        const id=voiceFromBadge(drop.source)
                        if(id&&win.findTrack(id)?.meta.kind==="speech"){drop.acceptProposedAction();voiceBoard.place(tile.index,id)}
                    }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth:true
        visible:(!rack.media&&rack.expanded)||!!voiceBoard.onDeck||voiceBoard.pending>0||!!voiceBoard.cue
        spacing:ui.px(8)
        Glyph {name:rack.previewMode?"headphones":"volume-2";tint:rack.previewMode?ui.blue:ui.soft;edge:ui.px(16)}
        Txt {
            Layout.fillWidth:true
            text:voiceBoard.onDeck?.meta.title||(rack.previewMode?qsTr("Headphones only"):voiceBoard.scheduled?
                qsTr("Next · %1").arg(voiceBoard.scheduled.meta.title):voiceBoard.cue?.meta.title||qsTr("Voice level"))
            font.pixelSize:ui.sm;color:rack.previewMode?ui.blue:ui.soft
        }
        Rectangle {
            visible:rack.wide
            Layout.preferredWidth:ui.px(86)
            implicitHeight:ui.px(5);radius:height/2
            color:ui.border
            Rectangle {
                height:parent.height;radius:parent.radius
                width:parent.width*Math.max(0,Math.min(1,1+20*Math.log10(Math.max(.001,rack.air.voicePeak))/48))
                color:rack.air.voicePeak>.92?ui.danger:ui.pink
            }
        }
        BroadcastFader {
            objectName:"dropVolume"
            Layout.fillWidth:false;Layout.preferredWidth:Math.min(ui.px(182),rack.width*.28)
            tone:ui.pink
            value:rack.air.voiceGain
            Accessible.name:qsTr("Voice drop volume")
            onMoved:rack.air.voiceGain=value
        }
        Btn {
            implicitHeight:ui.px(28);Layout.preferredWidth:ui.px(70)
            text:station.db(rack.air.voiceGain)
            hint:qsTr("Reset to 0 dB");pad:0;textSize:ui.sm
            onClicked:rack.air.voiceGain=0
        }
        Btn {
            objectName:"stopDrop";implicitHeight:ui.px(30)
            symbol:"square";solid:true;iconSize:ui.px(14)
            text:rack.tiny?"":qsTr("Stop");pad:rack.tiny?0:ui.px(8)
            enabled:rack.air.voiceId>0||voiceBoard.pending>0
            ink:enabled?ui.danger:ui.soft;fill:ui.alpha(ink,.12)
            hint:qsTr("Stop voice drops")+"  ·  Ctrl+Shift+X"
            onClicked:{voiceBoard.cancelQueue();rack.air.stopVoice()}
        }
    }
}
