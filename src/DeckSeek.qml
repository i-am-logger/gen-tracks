pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Slider {
    id:seek
    required property var face
    property color accent:"white"
    property color track:"#66ffffff"
    property int thickness:3
    property bool square:false
    property int thumb:square?14:9
    objectName:"miniWave"
    width:200;height:26
    from:0;to:1;value:face.progress
    topPadding:0;bottomPadding:0;leftPadding:thumb/2;rightPadding:leftPadding
    enabled:!!face.track&&!face.preview&&!win.modalOpen
    focusPolicy:Qt.TabFocus;hoverEnabled:true
    onMoved:player.seekTrack(face.track,value)
    Accessible.name:qsTr("Seek")
    background:Rectangle{
        anchors.verticalCenter:parent.verticalCenter
        x:seek.leftPadding;width:seek.availableWidth
        height:seek.thickness;radius:height/2
        color:seek.track
        Rectangle{
            width:parent.width*seek.visualPosition;height:parent.height;radius:parent.radius;color:seek.accent
        }
    }
    handle:Rectangle{
        x:seek.availableWidth*seek.visualPosition;y:(seek.height-height)*.5
        width:seek.thumb;height:seek.square?13:width
        radius:seek.square?1:width/2
        color:seek.accent;border.color:seek.square?"#60100903":"transparent"
        scale:seek.pressed||seek.hovered||seek.visualFocus?1.22:1
        Row{
            visible:seek.square;anchors.centerIn:parent;spacing:2
            Repeater{model:3;Rectangle{height:7;width:1;color:"#800b0c10"}}
        }
    }
    HoverHandler{cursorShape:Qt.PointingHandCursor}
}
