pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id:vu
    property real level:0
    required property string caption
    radius:4;color:"#18150f"
    border.color:"#8b7a5b";border.width:1
    clip:true
    Rectangle{
        anchors.fill:parent;anchors.margins:4;radius:1
        gradient:Gradient{
            GradientStop{position:0;color:"#b98a4d"}
            GradientStop{position:.2;color:"#ffe8ad"}
            GradientStop{position:.78;color:"#e9c38a"}
            GradientStop{position:1;color:"#ba8d52"}
        }
        Canvas{
            anchors.fill:parent
            onPaint:{
                const c=getContext("2d"),r=height*1.04
                c.reset()
                c.translate(width/2,height+6)
                c.lineWidth=1
                c.strokeStyle="#513522"
                c.beginPath();c.arc(0,0,r*.85,Math.PI*1.21,Math.PI*1.79);c.stroke()
                c.rotate(-.84)
                for(let i=0;i<=20;i++){
                    c.strokeStyle=i<15?"#3f2a1e":"#be3618"
                    c.beginPath();c.moveTo(0,-r*.85)
                    c.lineTo(0,-r*(i%5===0?1:.93));c.stroke()
                    c.rotate(.084)
                }
            }
        }
        Txt{
            anchors.horizontalCenter:parent.horizontalCenter;y:height+11
            text:vu.caption;color:"#5c3d25";font.family:"Adwaita Mono";font.weight:Font.Bold;font.pixelSize:8
        }
        Rectangle{
            height:parent.height+3;width:1.5;x:(parent.width-width)/2;y:3
            transformOrigin:Item.Bottom;rotation:-51+100*Math.min(1,vu.level*1.17)
            color:"#ba3315"
            Behavior on rotation{NumberAnimation{duration:ui.ms(110);easing.type:Easing.OutCubic}}
        }
        Rectangle{
            width:parent.width;height:parent.height*.44;opacity:.28
            gradient:Gradient{
                GradientStop{position:0;color:"#ffffff"}GradientStop{position:1;color:"transparent"}
            }
        }
    }
}
