import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: lineItem
    required property var track
    required property int rowNumber
    readonly property bool checked: collection.choosing && collection.marked.includes(track.id)
    readonly property bool moving: rowNumber===collection.dragFrom
    Rectangle {
        width:parent.width;height:3;z:2;radius:1.5
        visible:lineItem.rowNumber===collection.dragTo && collection.dragTo!==collection.dragFrom
        y:collection.dragFrom<collection.dragTo?parent.height-height:0;color:ui.active
    }
    readonly property bool current: player.idNow===track.id
    readonly property bool playing: current && player.playing
    readonly property bool highlighted: collection.choosing ? checked : moving || current || (win.inspectorVisible && win.selectedId===track.id)
    readonly property bool narrow: width<ui.px(760)
    readonly property int art: ui.rowArt
    readonly property var meta: track.meta
    readonly property int placements:win.manualPage&&meta.kind==="speech"?
        (win.playlist.cues||[]).filter(c=>c.voice===track.id).length:0
    function toggle() {if(collection.choosing)collection.toggle(track.id);else if(!meta.trashed)player.toggle(track,collection.rows)}
    Rectangle {
        anchors.fill:parent;anchors.topMargin:2;anchors.bottomMargin:2
        radius:ui.radius
        color:lineItem.highlighted ? ui.alpha(ui.accent,0.10) : rowHover.hovered?ui.hover:"transparent"
        Behavior on color {ColorAnimation{duration:ui.ms(85)}}
    }
    Divider {anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right;color:ui.alpha(ui.ink,ui.light?0.10:0.067)}
    HoverHandler {id:rowHover}
    MouseArea {
        anchors.fill:parent
        acceptedButtons:Qt.LeftButton|Qt.RightButton
        onClicked: e=>{
            if(collection.choosing || e.modifiers&(Qt.ControlModifier|Qt.ShiftModifier))
                collection.toggle(lineItem.track.id,!!(e.modifiers&Qt.ShiftModifier))
            else if(e.button===Qt.RightButton)win.trackMenu(more,lineItem.track)
            else if(win.wide)win.inspect(lineItem.track)
            else lineItem.toggle()
        }
        onDoubleClicked: if(win.wide && !collection.choosing)lineItem.toggle()
        cursorShape:Qt.PointingHandCursor
    }
    RowLayout {
        anchors.fill:parent
        anchors.leftMargin:ui.px(8)
        anchors.rightMargin:ui.px(8)
        spacing:ui.px(lineItem.width<ui.px(480)?5:lineItem.narrow?10:15)
        Btn {
            objectName:lineItem.objectName+"Select"
            visible:collection.choosing
            implicitHeight:ui.px(29)
            symbol:lineItem.checked?"square-check-big":"square"
            ink:lineItem.checked?ui.active:ui.muted
            hint:qsTr("Select track")
            onClicked:collection.toggle(lineItem.track.id)
        }
        Item {
            visible:collection.canArrange
            implicitWidth:ui.px(20);implicitHeight:lineItem.art
            Glyph {anchors.centerIn:parent;name:"grip-vertical";tint:grip.containsMouse?ui.active:ui.faint}
            ToolTip.text:qsTr("Drag to reorder");ToolTip.visible:grip.containsMouse&&!grip.pressed;ToolTip.delay:480
            MouseArea {
                id:grip
                objectName:lineItem.objectName+"Drag"
                anchors.fill:parent
                preventStealing:true
                hoverEnabled:true
                cursorShape:pressed?Qt.ClosedHandCursor:Qt.OpenHandCursor
                property real yAt:0
                property real edge:0
                function update(){
                    const view=lineItem.ListView.view
                    if(!view)return
                    collection.dropAt(lineItem.rowNumber,view.contentY+yAt-view.originY)
                }
                onPressed:e=>{
                    yAt=mapToItem(lineItem.ListView.view,e.x,e.y).y
                    update()
                }
                onPositionChanged:e=>{
                    if(!pressed)return
                    const view=lineItem.ListView.view
                    yAt=mapToItem(view,e.x,e.y).y
                    edge=yAt<25?-1:yAt>=view.height-25?1:0
                    update()
                }
                onReleased:{edge=0;collection.finishDrag(true)}
                onCanceled:{edge=0;collection.finishDrag(false)}
                Timer {
                    interval:28;repeat:true;running:grip.pressed && grip.edge!==0
                    onTriggered:{
                        const view=lineItem.ListView.view
                        if(view){
                            view.contentY=Math.max(view.originY,Math.min(view.originY+view.contentHeight-view.height,view.contentY+grip.edge*11))
                            grip.update()
                        }
                    }
                }
            }
        }
        Item{
            Layout.preferredWidth:lineItem.art; Layout.preferredHeight:lineItem.art
            Cover { id: artImage;meta:lineItem.meta;edge:lineItem.art }
            Btn {
                objectName:lineItem.objectName+"Play"
                anchors.fill:parent
                visible:!lineItem.meta.trashed && !collection.choosing
                fill:rowHover.hovered || lineItem.playing ? "#96070a13":"transparent"
                corners:artImage.rounding
                symbol:rowHover.hovered || lineItem.playing?(lineItem.playing?"pause":"play"):""
                solid:true; ink:"white"; iconSize:19
                hint:lineItem.playing?qsTr("Pause"):qsTr("Play")
                onClicked:lineItem.toggle()
            }
        }
        ColumnLayout {
            Layout.fillWidth:true;Layout.minimumWidth:95
            Layout.preferredWidth:ui.px(lineItem.narrow?260:305)
            spacing:ui.px(5)
            Txt {
                Layout.fillWidth:true
                font.pixelSize:ui.px(15)
                font.weight:Font.DemiBold
                color:lineItem.current?ui.active:ui.ink
                text:lineItem.meta.title
                ToolTip.visible:rowHover.hovered && truncated
                ToolTip.text:text
                ToolTip.delay:800
            }
            Txt {
                Layout.fillWidth:true
                font.pixelSize:ui.px(12.5)
                color:lineItem.placements?ui.active:ui.muted
                text: [lineItem.placements?qsTr("Placements")+" · "+lineItem.placements:"",lineItem.meta.artist,lineItem.meta.genre,lineItem.meta.bpm?lineItem.meta.bpm+" BPM":"",lineItem.meta.key]
                          .filter(Boolean).join("  ·  ") || lineItem.track.format
            }
        }
        Wave {
            objectName:lineItem.objectName+"Wave"
            visible:lineItem.width>ui.px(640)
            Layout.preferredWidth:Math.min(ui.px(285),lineItem.width*0.205)
            Layout.maximumWidth:ui.px(330)
            Layout.fillWidth:true
            implicitHeight:ui.px(30)
            samples:lineItem.track.wave
            progress:lineItem.current?player.fraction:0
            resting:lineItem.current ? ui.alpha(ui.accent,0.5) : ui.mix(ui.base,ui.ink,rowHover.hovered?0.46:0.31)
            seekable:!lineItem.meta.trashed && !collection.choosing
            onSeek:at=>player.seekTrack(lineItem.track,at,collection.rows)
            ToolTip.visible:hoverAt>=0
            ToolTip.text:ui.time(Math.max(0,hoverAt)*lineItem.track.duration)
        }
        Txt{
            // Keep the duration column aligned for both songs and long sets.
            Layout.preferredWidth:ui.px(62)
            Layout.minimumWidth:ui.px(60)
            horizontalAlignment:Text.AlignHCenter
            color:ui.soft;font.pixelSize:ui.px(13);text:ui.time(Math.round(lineItem.track.duration))
        }
        RowLayout {
            visible:lineItem.width>=Math.max(700,ui.px(800))
            Layout.leftMargin:lineItem.narrow?0:ui.px(13)
            Layout.preferredWidth:ui.px(105)
            spacing:7
            Glyph {
                name:ui.modelIcon(lineItem.track.recipe.model)
                tint:ui.modelColor(lineItem.track.recipe.model)
                edge:ui.px(15)
            }
            Txt {
                Layout.fillWidth:true
                text:ui.model(lineItem.track.recipe.model)
                font.pixelSize:ui.px(13);color:ui.soft
            }
        }
        Txt {
            visible:lineItem.width>=ui.px(1080)
            Layout.preferredWidth:ui.px(106)
            text: { void translator.language;return new Date(lineItem.track.added).toLocaleDateString(Qt.locale(),"MMM d, yyyy") }
            font.pixelSize:ui.px(13);color:ui.muted
        }
        RowLayout {
            spacing:1
            visible:!collection.choosing
            Btn {
                objectName:lineItem.objectName+"Review"
                visible:!lineItem.meta.trashed
                readonly property var choice:ui.decision(lineItem.meta.review)
                symbol:lineItem.meta.review?choice.icon:"star"
                text:lineItem.meta.rating?String(lineItem.meta.rating):""
                textSize:ui.px(12);pad:4;iconSize:ui.px(16)
                solid:!!lineItem.meta.rating&&!lineItem.meta.review
                ink:lineItem.meta.review?choice.color:lineItem.meta.rating||hovered?ui.orange:ui.faint
                hint:qsTr("Rate & review")+"  ·  R"
                onClicked:{win.selectedId=lineItem.track.id;reviewDialog.show([lineItem.track.id])}
            }
            Btn {
                objectName:lineItem.objectName+"Heart"
                visible:!lineItem.meta.trashed
                symbol:"heart";solid:lineItem.meta.favorite
                hint:lineItem.meta.favorite?qsTr("Remove from favorites"):qsTr("Add to favorites")
                ink:solid||hovered?ui.pink:ui.muted
                onClicked:win.favorite(lineItem.track)
            }
            Btn {
                visible:lineItem.meta.trashed
                symbol:"undo-2"; hint:qsTr("Restore")
                onClicked:win.handleTrack(lineItem.track,"restore")
            }
            Btn {
                id:more
                objectName:lineItem.objectName+"More"
                hint:qsTr("Track options")
                symbol:"ellipsis";iconSize:ui.px(20);ink:ui.muted
                onClicked:win.trackMenu(more,lineItem.track)
            }
        }
    }
}
