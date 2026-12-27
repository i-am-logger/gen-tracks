pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id:tape
    property real progress:0
    property bool running:false
    color:"#282623";border.color:"#0f0e0b";border.width:2
    radius:width*.055
    Rectangle{
        anchors.fill:parent;anchors.margins:3
        radius:width*.05;color:"#3e3a34";border.color:"#5a5348"
    }
    Rectangle {
        anchors.horizontalCenter:parent.horizontalCenter
        y:parent.height*.09;width:parent.width*.86;height:parent.height*.72
        radius:width*.045;clip:true;color:"#f8ebcf"
        Row {
            x:parent.width*.06;y:parent.height*.083
            width:parent.width*.88;spacing:ui.px(5)
            Rectangle{width:parent.width*.085;height:width;radius:1;color:"#201e1c"
                Txt{anchors.centerIn:parent;color:"#fff8ed";text:"A";font.weight:Font.Black;font.pixelSize:Math.max(6,parent.width*.82)}}
            Column{
                width:parent.width*.68;spacing:ui.px(3);y:ui.px(3)
                Repeater{model:2;Rectangle{width:parent.width;height:1;color:"#8f826f"}}
            }
            Txt{text:"90";font.italic:true;font.weight:Font.Black;font.pixelSize:ui.px(10);color:"#241f1b"}
        }
        Column{
            y:parent.height*.29;width:parent.width;height:parent.height*.63
            Repeater {
                model:["#edb536","#ed842c","#d94123","#8f201a"]
                delegate:Rectangle{
                    required property string modelData
                    width:parent.width;height:Math.ceil(parent.height/4)
                    color:modelData
                }
            }
        }
        Rectangle{
            id:windowBox
            width:parent.width*.79;height:parent.height*.49
            anchors.horizontalCenter:parent.horizontalCenter;y:parent.height*.35
            color:"#141516";radius:height/2
            Rectangle{
                anchors.centerIn:parent
                width:parent.width*.38;height:parent.height*.57
                color:"#a79478";clip:true
                Repeater{
                    model:2
                    delegate:Rectangle{
                        required property int index
                        property real ratio:index===0?1-tape.progress:tape.progress
                        width:parent.height*(1.15+1.7*Math.sqrt(ratio));height:width;radius:width/2
                        y:(parent.height-height)/2
                        x:(index===0?-width*.62:parent.width-width*.38)
                        color:"#403128"
                    }
                }
                Rectangle{width:1;height:parent.height*.45;anchors.centerIn:parent;color:"#ead8b6"}
            }
            Repeater {
                model:2
                delegate:Rectangle {
                    required property int index
                    width:windowBox.height*.72;height:width;radius:width/2
                    x:index===0?(parent.height-height)/2:parent.width-(parent.height+height)/2
                    y:(parent.height-height)/2
                    color:"#eee8d8"
                    Rectangle{
                        anchors.centerIn:parent
                        width:parent.width*.66;height:width;radius:width/2;color:"#272523"
                    }
                    Repeater {
                        model:6
                        delegate:Item{
                            required property int index
                            anchors.fill:parent;rotation:index*60
                            Rectangle{
                                width:parent.width*.13;height:parent.height*.24
                                y:parent.height*.1;color:"#eee8d8";anchors.horizontalCenter:parent.horizontalCenter
                            }
                        }
                    }
                    RotationAnimator on rotation {
                        from:0;to:360;duration:2400;loops:Animation.Infinite;running:tape.running
                    }
                }
            }
        }
    }
    Rectangle {
        width:parent.width*.60;height:parent.height*.13
        anchors.bottom:parent.bottom;anchors.horizontalCenter:parent.horizontalCenter
        color:"#242320";radius:2
        Repeater {
            model:4
            delegate:Rectangle{
                required property int index
                width:parent.height*(index===1||index===2?.38:.60);height:width;radius:width/2
                color:"#0c0c0b";anchors.verticalCenter:parent.verticalCenter
                x:parent.width*[.10,.23,.77,.9][index]-width/2
            }
        }
    }
    Repeater {
        model:4
        delegate:Rectangle {
            required property int index
            width:tape.width*.031;height:width;radius:width/2;color:"#938e83"
            x:tape.width*(index%2?.95:.05)-width/2
            y:tape.height*(index<2?.085:.90)-height/2
            rotation:22+index*19
            Rectangle{anchors.centerIn:parent;color:"#282723";height:1;width:parent.width*.78}
        }
    }
}
