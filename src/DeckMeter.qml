pragma ComponentBehavior: Bound
import QtQuick

Item {
    id:meter
    required property var face
    property int columns:24
    property bool circular:false
    property bool leds:false
    property bool mirror:false
    property color tint:face.skin.accent
    readonly property var values:face.animate?backend.spectrum.levels:[]
    readonly property real spacing:width/columns
    Repeater {
        model:meter.columns
        delegate:Item {
            id:bar
            required property int index
            readonly property real t:index/meter.columns
            readonly property int slot:Math.min(39,Math.floor((meter.circular?Math.abs(2*t-1):t)*40))
            readonly property real sample:meter.values[slot]||0
            readonly property int size:Math.max(1,Math.round(meter.height*.075))
            x:meter.circular?0:Math.floor(meter.spacing*index)
            width:meter.circular?meter.width:Math.max(1,Math.floor(meter.spacing)-1)
            height:meter.height
            rotation:meter.circular?360*t:0
            Rectangle{
                visible:!meter.circular
                anchors.fill:parent
                color:ui.alpha(meter.tint,meter.leds?.05:0)
            }
            Rectangle{
                width:meter.circular?Math.max(1,bar.width*.013):parent.width
                anchors.horizontalCenter:parent.horizontalCenter
                y:meter.circular?bar.height*.226-height:meter.mirror?(bar.height-height)/2:bar.height-height
                height:Math.max(meter.circular?bar.height*.025:2,
                    bar.sample*bar.height*(meter.circular?.19:1))
                radius:meter.leds?0:width/2
                color:meter.circular?ui.mix(meter.tint,"#528dff",bar.t):meter.tint
                opacity:meter.face.animate||meter.circular?1:.64
                Behavior on height{NumberAnimation{duration:ui.ms(100);easing.type:Easing.OutCubic}}
                gradient:meter.leds?ledGlow:null
                Gradient{
                    id:ledGlow
                    GradientStop{position:0;color:bar.sample>.78?"#ff734a":bar.sample>.5?"#ffe43b":"#89f532"}
                    GradientStop{position:.25;color:bar.sample>.78?"#fff134":"#88f328"}
                    GradientStop{position:1;color:"#20c35a"}
                }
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
