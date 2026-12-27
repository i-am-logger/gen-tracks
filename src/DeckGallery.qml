pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

GridLayout {
    id:gallery
    property string selected:listening.skin
    property bool compact:false
    signal chosen(string skin)
    columns:3;rowSpacing:ui.px(6);columnSpacing:ui.px(compact?7:10)
    Repeater {
        model:listening.skins
        delegate:AbstractButton {
            id:tile
            required property var modelData
            required property int index
            readonly property bool current:gallery.selected===modelData.id
            objectName:(gallery.compact?"miniSkin":"appearanceSkin")+modelData.id
            text:modelData.name
            Layout.fillWidth:true
            Layout.fillHeight:true
            Layout.preferredWidth:1
            Layout.preferredHeight:1
            padding:ui.px(3)
            focusPolicy:Qt.StrongFocus
            hoverEnabled:true
            Accessible.role:Accessible.RadioButton
            Accessible.checked:current
            Accessible.name:text
            Keys.onReturnPressed:click()
            Keys.onEnterPressed:click()
            onClicked:gallery.chosen(modelData.id)
            HoverHandler{cursorShape:Qt.PointingHandCursor}
            DeckStyle{id:swatch;key:tile.modelData.id}
            background:Rectangle{
                color:tile.current?ui.selected:tile.hovered?ui.hover:ui.base
                radius:ui.radius
                border.color:tile.current||tile.visualFocus?ui.active:ui.border
                border.width:tile.current||tile.visualFocus?2:1
            }
            contentItem:ColumnLayout{
                spacing:ui.px(2)
                Rectangle {
                    id:surface
                    Layout.fillHeight:true;Layout.fillWidth:true
                    color:swatch.base
                    clip:true
                    Loader{
                        anchors.centerIn:parent
                        active:gallery.visible;enabled:false
                        width:ui.px(448);height:ui.px(150)
                        scale:Math.min(surface.width/width,surface.height/height)
                        sourceComponent:DeckFace{skin:swatch;preview:true}
                    }
                }
                RowLayout {
                    Layout.fillWidth:true;spacing:ui.px(6)
                    Layout.leftMargin:ui.px(5);Layout.rightMargin:ui.px(5)
                    Layout.preferredHeight:ui.px(22)
                    Txt{
                        text:Number(tile.index+1).toLocaleString(Qt.locale(),"f",0)
                        font.pixelSize:ui.px(11);color:ui.muted
                    }
                    Txt{
                        Layout.fillWidth:true;font.pixelSize:gallery.compact?ui.sm:ui.body
                        text:tile.text;font.weight:Font.DemiBold;color:tile.current?ui.active:ui.ink
                    }
                    Glyph{visible:tile.current;name:"check";edge:ui.px(15);tint:ui.active}
                }
            }
        }
    }
}
