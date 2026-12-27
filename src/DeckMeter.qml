pragma ComponentBehavior: Bound
import QtQuick

Item {
    id:meter
    required property var face
    property int columns:24
    property bool leds:false
    property color tint:"#6af2f0"
    readonly property var values:face.levels
    readonly property real spacing:width/columns
    Repeater {
        model:meter.columns
        delegate:Item {
            id:bar
            required property int index
            readonly property real t:index/meter.columns
            readonly property int slot:Math.min(39,Math.floor(t*40))
            readonly property real sample:meter.values[slot]||0
            property real peak:0
            onSampleChanged:if(meter.leds&&sample>peak){decay.stop();peak=sample;hold.restart()}
            Timer{id:hold;interval:170;onTriggered:decay.start()}
            NumberAnimation{id:decay;target:bar;property:"peak";to:0;duration:530}
            x:Math.floor(meter.spacing*index)
            width:Math.max(1,Math.floor(meter.spacing)-1)
            height:meter.height
            Rectangle{
                anchors.fill:parent
                color:ui.alpha(meter.tint,meter.leds?.05:0)
            }
            Rectangle{
                width:parent.width
                anchors.horizontalCenter:parent.horizontalCenter
                y:bar.height-height
                height:Math.max(2,bar.sample*bar.height)
                radius:meter.leds?0:width/2
                color:meter.tint
                opacity:meter.face.animate?1:.64
                Behavior on height{NumberAnimation{duration:ui.ms(100);easing.type:Easing.OutCubic}}
                gradient:meter.leds?ledGlow:null
                Gradient{
                    id:ledGlow
                    GradientStop{position:0;color:bar.sample>.78?"#ff734a":bar.sample>.5?"#ffe43b":"#89f532"}
                    GradientStop{position:.25;color:bar.sample>.78?"#fff134":"#88f328"}
                    GradientStop{position:1;color:"#20c35a"}
                }
            }
            Rectangle{
                visible:meter.leds&&meter.face.animate&&bar.peak>.05
                width:parent.width;height:2;color:"#ffd061"
                y:Math.max(0,bar.height*(1-bar.peak)-4)
            }
        }
    }
    Repeater{
        model:meter.leds?12:0
        delegate:Rectangle{
            required property int index
            x:0;y:Math.floor((index+1)*parent.height/13);width:parent.width;height:1;color:"#081113"
        }
    }
}
