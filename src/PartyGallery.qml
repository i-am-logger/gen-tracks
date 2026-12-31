pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Each thumbnail comes from the corresponding renderer. Load reduced versions
// on demand so that browsing does not start the other visualizers.
Rectangle {
    id:gallery
    objectName:"partyGallery"
    required property string selected
    signal chosen(string scene)
    signal dismissed()
    color:"#be080912"
    // Scale the gallery independently for an unscaled TV or projector.
    readonly property real pixelScale:Math.min(Math.max(ui.scale,Math.min(2.08,width/1800,height/1050)),
        Math.max(.72,width/(columns*172+32)),Math.max(.72,height/(rows*134+114)))
    function px(size){return Math.round(size*pixelScale)}
    readonly property int columns:width<height*.73?2:width<height*1.22?3:4
    property int cursor:listening.scenes.findIndex(s=>s.id===selected)
    function move(delta) {
        const count=listening.scenes.length
        cursor=(cursor+delta+count)%count
        tiles.itemAt(cursor).forceActiveFocus(Qt.TabFocusReason)
    }
    focus:true
    Keys.onLeftPressed:move(win.rtl?1:-1)
    Keys.onRightPressed:move(win.rtl?-1:1)
    Keys.onDownPressed:move(columns)
    Keys.onUpPressed:move(-columns)
    Keys.onReturnPressed:chosen(listening.scenes[cursor].id)
    Keys.onEnterPressed:chosen(listening.scenes[cursor].id)
    readonly property int gap:gallery.px(width<920?11:19)
    readonly property int rows:Math.ceil(listening.scenes.length/columns)
    readonly property int tileWidth:Math.max(1,Math.floor(Math.min(gallery.px(345),
        (width*.91-gap*(columns-1))/columns,
        ((height-gallery.px(121)-gap*(rows-1))/rows-gallery.px(35))*16/9)))
    readonly property int tileHeight:Math.floor(tileWidth*9/16)
    MouseArea{anchors.fill:parent;hoverEnabled:true;onClicked:gallery.dismissed()}
    Column {
        id:body
        anchors.centerIn:parent
        width:gallery.columns*gallery.tileWidth+(gallery.columns-1)*gallery.gap
        spacing:gallery.px(17)
        RowLayout {
            width:parent.width
            Txt{
                Layout.fillWidth:true
                font.pixelSize:gallery.px(24);font.weight:Font.Bold
                text:qsTr("Visual effects")
                horizontalAlignment:Text.AlignLeft
                color:"#ffffff"
            }
            Btn{
                symbol:"x";hint:qsTr("Close")
                implicitHeight:gallery.px(36);corners:height/2
                fill:"#2bffffff";ink:"#ffffff"
                onClicked:gallery.dismissed()
            }
        }
        Grid {
            width:parent.width
            columns:gallery.columns
            spacing:gallery.gap
            Repeater{
                id:tiles
                model:listening.scenes
                delegate:AbstractButton{
                    id:tile
                    required property var modelData
                    required property int index
                    readonly property bool current:gallery.selected===modelData.id
                    objectName:"scene"+modelData.id
                    text:modelData.name
                    implicitWidth:gallery.tileWidth
                    implicitHeight:gallery.tileHeight+gallery.px(35)
                    hoverEnabled:true;focusPolicy:Qt.TabFocus
                    padding:0
                    Accessible.name:text
                    Accessible.description:modelData.show?listening.showHint:""
                    Accessible.role:Accessible.RadioButton
                    Accessible.checked:current
                    Keys.onReturnPressed:click()
                    Keys.onEnterPressed:click()
                    onActiveFocusChanged:if(activeFocus)gallery.cursor=index
                    onClicked:gallery.chosen(modelData.id)
                    HoverHandler{cursorShape:Qt.PointingHandCursor}
                    background:Item{}
                    contentItem:Item {
                        Image{
                            width:parent.width;height:gallery.tileHeight
                            source:"image://scene/"+tile.modelData.id
                            sourceSize.width:Math.min(640,Math.round(2*width))
                            smooth:true;mipmap:true
                            opacity:tile.current||tile.hovered||tile.visualFocus?1:.86
                            Behavior on opacity{NumberAnimation{duration:ui.ms(95)}}
                        }
                        Rectangle {
                            readonly property int line:gallery.px(3)
                            width:parent.width+2*line;height:gallery.tileHeight+2*line
                            x:-line;y:-line;radius:parent.width*.047+line
                            color:"transparent"
                            border.width:gallery.px(2)
                            border.color:tile.visualFocus?"#ffffff":tile.current?tile.modelData.color:
                                tile.hovered?"#90ffffff":"transparent"
                        }
                        Rectangle {
                            visible:tile.current
                            anchors.right:parent.right;anchors.top:parent.top
                            anchors.margins:gallery.px(10)
                            width:gallery.px(24);height:width;radius:width*.5
                            color:tile.modelData.color
                            Glyph{anchors.centerIn:parent;edge:gallery.px(16);name:"check";tint:"#100f19"}
                        }
                        RowLayout {
                            anchors.bottom:parent.bottom
                            anchors.left:parent.left;anchors.right:parent.right
                            anchors.bottomMargin:gallery.px(2);spacing:gallery.px(10)
                            Glyph {
                                visible:!!tile.modelData.show&&tile.width>=gallery.px(168)
                                edge:gallery.px(16);name:"sparkles";tint:tile.modelData.color
                            }
                            Txt{
                                Layout.fillWidth:true
                                horizontalAlignment:Text.AlignLeft
                                text:tile.text;font.pixelSize:gallery.px(16);font.weight:Font.DemiBold
                                fontSizeMode:Text.HorizontalFit;minimumPixelSize:gallery.px(12)
                                color:tile.current?tile.modelData.color:"#f2efff"
                            }
                            Rectangle {
                                implicitWidth:gallery.px(24);implicitHeight:gallery.px(21)
                                radius:gallery.px(5);color:"#1cffffff"
                                Txt{
                                    anchors.centerIn:parent
                                    text:listening.sceneKey(tile.index)
                                    font.pixelSize:gallery.px(12);font.weight:Font.Medium;color:"#f8f5ff"
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
