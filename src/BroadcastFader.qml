import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Slider {
    id:slider
    property color tone:ui.active
    property bool muted:false
    Layout.fillWidth:true
    implicitWidth:ui.px(70)
    implicitHeight:ui.px(24)
    leftPadding:0;rightPadding:0
    from:-36
    to:6
    stepSize:.5
    snapMode:Slider.SnapAlways
    // A focused fader owns the arrow keys. Never seek the live track.
    Keys.onShortcutOverride:event=>{
        if(!event.modifiers&&(event.key===Qt.Key_Left||event.key===Qt.Key_Right))event.accepted=true
    }
    background:Rectangle {
        x:slider.leftPadding
        y:(slider.height-height)/2
        width:slider.availableWidth
        height:ui.px(5)
        radius:height/2
        color:ui.border
        Rectangle {
            width:knob.width/2+(parent.width-knob.width)*slider.position
            height:parent.height
            radius:parent.radius
            x:slider.mirrored?parent.width-width:0
            color:slider.muted?ui.faint:slider.tone
        }
        Rectangle {
            visible:slider.from<0&&slider.to>0
            readonly property real neutral:-slider.from/(slider.to-slider.from)
            x:knob.width/2+(parent.width-knob.width)*(slider.mirrored?1-neutral:neutral)-width/2
            height:ui.px(11);width:ui.px(2)
            anchors.verticalCenter:parent.verticalCenter
            color:ui.soft
        }
    }
    handle:Rectangle {
        id:knob
        implicitWidth:ui.px(13);implicitHeight:implicitWidth;radius:width/2
        x:slider.leftPadding+slider.visualPosition*(slider.availableWidth-width)
        y:(slider.height-height)/2
        color:!slider.enabled?slider.tone:ui.ink
        border.color:slider.visualFocus?slider.tone:ui.raised
        border.width:slider.visualFocus?ui.px(3):1
        scale:slider.pressed||slider.visualFocus?1.2:1
        Behavior on scale {NumberAnimation{duration:ui.ms(90)}}
    }
}
