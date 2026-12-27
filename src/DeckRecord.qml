import QtQuick

Item {
    id:record
    property bool running:false
    property var meta:null
    property real progress:0
    Rectangle{anchors.fill:parent;anchors.margins:-2;color:"#3b211f";radius:width/2;opacity:.16}
    Canvas {
        anchors.fill:parent
        onPaint:{
            const c=getContext("2d")
            const r=width/2
            c.reset()
            c.translate(r,r)
            c.fillStyle="#171314"
            c.beginPath();c.arc(0,0,r,0,2*Math.PI);c.fill()
            for(let i=0;i<28;i++){
                c.strokeStyle=i%8===0?"#161216":"#3c3436";c.lineWidth=i%8===0?1.4:.65
                c.beginPath();c.arc(0,0,r*(.97-i*.022),0,2*Math.PI);c.stroke()
            }
            for(let j=0;j<2;j++){
                for(let i=0;i<44;i++){
                    c.beginPath();c.moveTo(0,0)
                    c.fillStyle="rgba(255,239,228,"+(.21*Math.pow(Math.sin(i*Math.PI/44),2))+")"
                    const d=-1.48+i*.022+j*Math.PI
                    c.arc(0,0,r*.97,d,d+.025)
                    c.closePath();c.fill()
                }
            }
        }
    }
    Rectangle{
        anchors.centerIn:parent
        color:"#f3e6d6";width:parent.width*.392;height:width;radius:width/2
        Cover {anchors.centerIn:parent;edge:Math.round(parent.width-3);meta:record.meta;rounding:edge/2}
        RotationAnimator on rotation {
            from:0;to:360;duration:7200;loops:Animation.Infinite;running:record.running
        }
        Rectangle{width:parent.width*.116;height:width;radius:width/2;anchors.centerIn:parent;color:"#eddccc";border.color:"#362527"}
    }
    Item {
        x:parent.width*1.04;y:parent.height*.095;width:parent.width*.1;height:width
        rotation:record.running?20+record.progress*15:7
        Behavior on rotation{NumberAnimation{duration:ui.ms(410);easing.type:Easing.OutCubic}}
        Rectangle{
            anchors.horizontalCenter:parent.horizontalCenter
            width:parent.width*.29;height:parent.height*5.4;color:"#fdf7f0";border.color:"#75625c"
        }
        Rectangle{
            anchors.centerIn:parent;width:parent.width*1.2;height:width;radius:width/2
            color:"#292120";border.color:"#eedfdb";border.width:2
            Rectangle{width:parent.width*.34;height:width;radius:width/2;anchors.centerIn:parent;color:"#ecdbd1"}
        }
        Rectangle{
            x:-parent.width*.1;y:parent.height*5.02
            rotation:27;width:parent.width*.73;height:parent.height*1.23;color:"#9c4347";border.color:"#6a3837"
        }
    }
}
