pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

AbstractButton {
    id:tile
    required property var controller
    required property var profile
    readonly property bool selected:tile.controller.mode===profile.id
    readonly property color ink:profile.color
    readonly property int seconds:tile.controller.edits[profile.id]?.fade??profile.fade
    objectName:"autoDjProfile"+profile.id
    implicitHeight:ui.px(win.compactHeight?50:64)
    implicitWidth:ui.px(148)
    hoverEnabled:true
    Accessible.name:profile.label
    Accessible.role:Accessible.RadioButton
    Accessible.checked:selected
    Keys.onReturnPressed:click()
    Keys.onEnterPressed:click()
    onClicked:tile.controller.mode=profile.id
    HoverHandler {cursorShape:Qt.PointingHandCursor}
    background:Rectangle {
        radius:Math.max(ui.radius,ui.px(7))
        color:ui.mix("#11131d",tile.ink,tile.down ? .32:tile.selected ? .18:tile.hovered ? .14:.065)
        border.color:tile.visualFocus?"white":tile.selected?tile.ink:ui.alpha(tile.ink,tile.hovered ? .6:.19)
        border.width:tile.selected||tile.visualFocus?2:1
        Canvas {
            id:lines
            anchors.fill:parent;anchors.margins:2
            transform:Scale{origin.x:lines.width/2;xScale:win.rtl?-1:1}
            // A small print for each style. Only repaints on size/theme changes.
            onPaint:{
                const p=getContext("2d"),w=width,h=height
                p.clearRect(0,0,w,h)
                if(!w||!h)return
                const kind=tile.profile.id
                const g=p.createLinearGradient(.28*w,0,w,0)
                g.addColorStop(0,ui.alpha(tile.ink,0))
                g.addColorStop(.65,ui.alpha(tile.ink,.75))
                g.addColorStop(1,ui.alpha(tile.ink,.25))
                p.strokeStyle=g
                p.lineWidth=1.2
                p.lineCap="round"
                const tau=2*Math.PI
                for(let i=0;i<15;i++){
                    const z=(i-7)/7
                    p.beginPath()
                    for(let k=0;k<=100;k++){
                        const u=k/100,x=w*(.22+.78*u)
                        let y
                        switch(kind){
                        case "edm":y=.42+.21*z+.20*Math.sin(14*u+z*1.4)+.06*Math.cos(29*u);break
                        case "festival":y=.72+z*.19-.54*Math.pow(Math.abs(Math.sin(9*u+z*.57)),5);break
                        case "house":y=.54+.24*z+.16*Math.asin(Math.cos(13*u-z));break
                        case "hiphop":y=.53+z*.25+.15*Math.sign(Math.sin(12*u-z))+.07*Math.cos(27*u);break
                        case "lounge":y=.61+.26*z+.16*Math.sin(7*u+3*z)+.08*Math.cos(8*u-z);break
                        case "ambient":y=.68+.27*z+.14*Math.cos(6*u+z)+.1*Math.sin(4*u-z);break
                        case "pop":y=.53+.15*z+.24*Math.sin(tau*u+z)*Math.cos(7*u-z);break
                        default:y=.53+.16*z+.24*Math.sin(tau*u-z*1.6)
                        }
                        if(!k)p.moveTo(x,y*h)
                        else p.lineTo(x,y*h)
                    }
                    p.stroke()
                }
            }
        }
    }
    contentItem:Item {
        Column {
            anchors.left:parent.left;anchors.leftMargin:ui.px(12)
            anchors.verticalCenter:parent.verticalCenter
            spacing:ui.px(win.compactHeight?2:4)
            Txt {text:tile.profile.label;color:"#ffffff";font.pixelSize:ui.px(win.compactHeight?13:15);font.weight:Font.Bold}
            Txt {text:qsTr("%1 s").arg(tile.seconds);color:tile.ink;font.pixelSize:ui.px(12);font.weight:Font.DemiBold}
        }
        Rectangle {
            visible:tile.selected
            anchors.top:parent.top;anchors.right:parent.right;anchors.margins:ui.px(8)
            height:ui.px(16);width:height;radius:height/2
            color:tile.ink
            Glyph {anchors.centerIn:parent;name:"check";edge:ui.px(13);tint:"#131622"}
        }
    }
}
