pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

GridLayout {
    id:gallery
    property string selected:listening.skin
    property bool compact:false
    property string tilePrefix:compact?"miniSkin":"appearanceSkin"
    property var desk:null
    signal chosen(string skin)
    columns:compact?3:2
    rowSpacing:ui.px(9)
    columnSpacing:ui.px(9)
    Repeater {
        model:gallery.desk?gallery.desk.skins:listening.skins
        delegate:AbstractButton {
            id:tile
            required property var modelData
            required property int index
            readonly property bool current:gallery.selected===modelData.id
            objectName:gallery.tilePrefix+modelData.id
            text:modelData.name
            Layout.fillWidth:true;Layout.fillHeight:true
            Layout.preferredWidth:1;Layout.preferredHeight:1
            padding:ui.px(6)
            focusPolicy:Qt.StrongFocus
            hoverEnabled:true
            Accessible.role:Accessible.RadioButton
            Accessible.checked:current
            Accessible.name:text
            Keys.onReturnPressed:click()
            Keys.onEnterPressed:click()
            onClicked:gallery.chosen(modelData.id)
            HoverHandler{cursorShape:Qt.PointingHandCursor}
            background:Rectangle{
                color:tile.current?ui.selected:tile.hovered?ui.hover:ui.base
                radius:12
                border.color:tile.current||tile.visualFocus?ui.active:ui.border
                border.width:tile.current||tile.visualFocus?2:1
            }
            contentItem:ColumnLayout{
                spacing:ui.px(3)
                Loader {
                    Layout.fillHeight:true;Layout.fillWidth:true
                    Layout.margins:ui.px(3);Layout.minimumHeight:1
                    active:gallery.visible
                    enabled:false
                    scale:tile.hovered?1.035:1
                    Behavior on scale{NumberAnimation{duration:ui.ms(130)}}
                    sourceComponent:tile.modelData.poster?poster:deck
                    Component {id:deck;DeckFace{spec:tile.modelData;preview:true}}
                    Component {id:poster;RadioPoster{desk:gallery.desk;styleId:tile.modelData.id;preview:true}}
                }
                RowLayout {
                    Layout.fillWidth:true;spacing:ui.px(7)
                    Layout.leftMargin:ui.px(6);Layout.rightMargin:ui.px(6)
                    Layout.preferredHeight:ui.px(23)
                    Txt{
                        text:Number(tile.index+1).toLocaleString(Qt.locale(),"f",0)
                        font.pixelSize:ui.px(11);color:ui.muted
                    }
                    Txt{
                        Layout.fillWidth:true;font.pixelSize:ui.px(13)
                        text:tile.text;font.weight:Font.DemiBold;color:tile.current?ui.active:ui.ink
                    }
                    Glyph{visible:tile.current;name:"check";edge:ui.px(15);tint:ui.active}
                }
            }
        }
    }
}
