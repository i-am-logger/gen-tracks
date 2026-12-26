import QtQuick
import QtQuick.Layouts

Item {
    id: card
    required property var track
    readonly property bool checked:collection.choosing && collection.marked.includes(track.id)
    readonly property bool playing: player.idNow===track.id && player.playing
    HoverHandler { id:hover }
    Cover { id:image;meta:card.track.meta;edge:Math.round(card.width);rounding:ui.panel }
    Rectangle {
        anchors.fill:image
        color:hover.hovered?"#41050712":"transparent"
        radius:image.rounding
        border.color:card.checked||card.playing?ui.accent:"transparent";border.width:card.checked?3:2
        Behavior on color { ColorAnimation{duration:ui.ms(120)} }
        MouseArea {
            anchors.fill:parent
            acceptedButtons:Qt.LeftButton|Qt.RightButton
            cursorShape:Qt.PointingHandCursor
            onClicked:e=>{
                if(collection.choosing || e.modifiers&(Qt.ControlModifier|Qt.ShiftModifier))
                    collection.toggle(card.track.id,!!(e.modifiers&Qt.ShiftModifier))
                else if(e.button===Qt.RightButton)win.trackMenu(more,card.track)
                else if(!card.track.meta.trashed)player.toggle(card.track,collection.rows)
            }
        }
        Btn {
            objectName:card.objectName+"Select"
            visible:collection.choosing
            anchors.right:parent.right;anchors.top:parent.top;anchors.margins:8
            symbol:card.checked?"square-check-big":"square";hint:qsTr("Select track")
            fill:card.checked?ui.accent:"#95080812";ink:card.checked?ui.accentText:"white";implicitHeight:31;iconSize:17
            onClicked:collection.toggle(card.track.id)
        }
        Btn {
            visible:!collection.choosing&&(hover.hovered||card.playing)&&!card.track.meta.trashed
            symbol:card.playing?"pause":"play";solid:true;ink:"#16151c";fill:"white"
            implicitHeight:ui.px(44);corners:width/2
            anchors.centerIn:parent
            onClicked:player.toggle(card.track,collection.rows)
            hint:card.playing?qsTr("Pause"):qsTr("Play")
        }
        Btn {
            visible:!collection.choosing&&!card.track.meta.trashed&&(hover.hovered||card.track.meta.favorite)
            anchors.right:parent.right;anchors.top:parent.top;anchors.margins:8
            symbol:"heart";solid:card.track.meta.favorite;hint:qsTr("Toggle favorite")
            fill:"#95080812";ink:solid?"#ff85b2":"white";implicitHeight:30;iconSize:16
            onClicked:win.favorite(card.track)
        }
        Btn {
            objectName:card.objectName+"Review"
            visible:!collection.choosing&&!card.track.meta.trashed&&(hover.hovered||!!card.track.meta.rating||!!card.track.meta.review)
            anchors.left:parent.left;anchors.top:parent.top;anchors.margins:8
            symbol:card.track.meta.review?ui.decision(card.track.meta.review).icon:"star"
            text:card.track.meta.rating?String(card.track.meta.rating):""
            textSize:ui.px(12);pad:6
            solid:!!card.track.meta.rating&&!card.track.meta.review
            hint:qsTr("Rate & review")
            fill:"#c2080812";ink:"#ffcf8f";implicitHeight:30;iconSize:16
            onClicked:{win.selectedId=card.track.id;reviewDialog.show([card.track.id])}
        }
        Rectangle {
            anchors.bottom:parent.bottom;anchors.right:parent.right;anchors.margins:9
            color:"#ac080812";width:timeLabel.implicitWidth+12;height:timeLabel.implicitHeight+6;radius:5
            Txt { id:timeLabel;anchors.centerIn:parent;color:"white";font.pixelSize:ui.sm;text:ui.time(Math.round(card.track.duration)) }
        }
    }
    RowLayout {
        anchors.top:image.bottom;anchors.topMargin:10
        width:parent.width
        spacing:0
        ColumnLayout {
            Layout.fillWidth:true
            spacing:4
            Txt {
                Layout.fillWidth:true;font.weight:Font.DemiBold;text:card.track.meta.title
                color:card.playing?ui.active:ui.ink
            }
            Txt { Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm;text:[card.track.meta.genre,ui.model(card.track.recipe.model)].filter(Boolean).join(" · ") }
            TapHandler {onTapped:win.inspect(card.track)}
            HoverHandler {cursorShape:Qt.PointingHandCursor}
        }
        Btn { id:more;symbol:"ellipsis";implicitHeight:28;hint:qsTr("Track options");onClicked:win.trackMenu(more,card.track) }
    }
}
