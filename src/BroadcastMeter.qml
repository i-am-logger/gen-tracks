pragma ComponentBehavior: Bound
import QtQuick

// Keep the dBFS scale and channel markings in the same orientation as
// studio meters, regardless of the interface's reading direction.
Item {
    id:meter
    required property var air
    implicitHeight:ui.px(43)
    LayoutMirroring.enabled:false
    LayoutMirroring.childrenInherit:true
    readonly property int gutter:ui.px(18)
    readonly property int span:Math.max(1,width-gutter-ui.px(6))
    component Label:Txt {
        font.family:"Adwaita Mono"
        font.pixelSize:Math.max(10,ui.px(11))
        color:ui.muted
    }
    component Channel:Item {
        id:channel
        required property real peak
        required property string side
        readonly property real db:Math.max(-48,20*Math.log10(Math.max(peak,.001)))
        width:meter.width
        height:ui.px(13)
        Label {text:channel.side;anchors.verticalCenter:parent.verticalCenter}
        Item {
            width:meter.span
            height:ui.px(7)
            x:meter.gutter
            anchors.verticalCenter:parent.verticalCenter
            Repeater {
                model:48
                delegate:Rectangle {
                    required property int index
                    x:Math.round(index*meter.span/48)
                    width:Math.max(1,Math.round((index+1)*meter.span/48)-x-1)
                    height:parent.height
                    radius:Math.min(1,ui.radius)
                    color:index===47&&meter.air.overloaded?ui.danger:
                        index>=channel.db+48?ui.line:index>=45?ui.danger:index>=39?ui.orange:ui.green
                }
            }
        }
    }
    Channel {side:"L";peak:meter.visible?meter.air.left:0}
    Channel {side:"R";peak:meter.visible?meter.air.right:0;y:ui.px(13)}
    Repeater {
        model:[-48,-36,-24,-12,-6,0]
        delegate:Label {
            required property int modelData
            text:String(modelData)
            x:Math.round(meter.gutter+(1+modelData/48)*meter.span-width/2)
            y:ui.px(28)
        }
    }
}
