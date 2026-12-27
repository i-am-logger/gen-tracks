pragma ComponentBehavior: Bound
import QtQuick

Item {
    id:tape
    required property var face
    FontLoader{id:marker;source:"qrc:/fonts/Kalam-Bold.ttf"}
    Image{
        anchors.fill:parent;source:"image://deck/tape";sourceSize.width:1085
        mipmap:true
    }
    readonly property color ink:"#231e1b"
    Rectangle{x:32;y:34;width:32;height:31;radius:4;color:tape.ink
        Txt{anchors.centerIn:parent;text:"A";font.pixelSize:24;font.weight:Font.Black;color:"#f7e9cc"}
    }
    Txt{
        objectName:"miniTitle";x:75;y:23;width:244;height:44
        rotation:-1.6
        color:"#151d30";text:tape.face.title
        font.family:marker.name;font.weight:Font.Bold;font.pixelSize:29
    }
    Rectangle{x:72;y:60;width:248;height:1;color:"#76675a";opacity:.66}
    Txt{
        x:74;y:61;width:254;height:21
        text:tape.face.artist;color:"#484039";font.family:marker.name;font.weight:Font.Bold;font.pixelSize:15
    }
    DeckKey{x:330;y:29;command:"themes";ink:tape.ink;edge:17}
    DeckKey{x:362;y:29;command:"close";ink:tape.ink}
    DeckKey{x:330;y:57;command:"heart";ink:tape.ink;accent:"#b12d17"}
    DeckKey{x:362;y:57;command:"more";ink:tape.ink}
    Txt{
        x:32;y:116;color:"#221916"
        text:"C 90";font.pixelSize:16;font.weight:Font.Black;font.letterSpacing:-.5
    }
    Txt{
        anchors.right:parent.right;anchors.rightMargin:33;y:119;color:"#221916"
        text:"TYPE II";font.pixelSize:11;font.weight:Font.Black;font.letterSpacing:.4
    }

    // Only the hubs turn. The shell and highlights remain stationary.
    component Reel:Item {
        id:hub;required property bool supply
        y:96.5;width:52;height:52
        Rectangle{
            anchors.fill:parent;radius:26
            gradient:Gradient{
                GradientStop{position:0;color:"#a89279"}
                GradientStop{position:.5;color:"#e9dbc2"}
                GradientStop{position:1;color:"#fff6e4"}
            }
        }
        Rectangle{
            id:rotor
            x:4;y:4;width:44;height:44;radius:22;color:"#0e0c0a"
            Repeater {
                model:6
                delegate:Item{
                    required property int index
                    anchors.fill:parent;rotation:60*index
                    Rectangle{
                        x:19;y:-.7;width:6;height:6;radius:.9
                        color:"#e2d3ba"
                    }
                }
            }
            Rectangle{anchors.centerIn:parent;width:15;height:15;radius:8;color:"#242225"
                border.color:"#555156";border.width:1}
            Rectangle{anchors.centerIn:parent;width:9;height:2;radius:1;color:"#050506"}
        }
        FrameAnimation{
            running:tape.face.animate
            onTriggered:{
                const spent=hub.supply?tape.face.progress:1-tape.face.progress
                rotor.rotation=(rotor.rotation+frameTime*120/Math.sqrt(1.5-spent))%360
            }
        }
    }
    Reel{x:99;supply:true}
    Reel{x:280.5;supply:false}
    Rectangle{
        anchors.horizontalCenter:parent.horizontalCenter;y:110
        width:72;height:25;radius:4;color:"#d9110e0d";border.color:"#46e6cba1"
        Txt{anchors.centerIn:parent;font.pixelSize:13;font.family:tape.face.mono
            text:tape.face.elapsed;color:"#ffd89f";font.weight:Font.Bold}
    }
    DeckSeek{x:82;y:160;width:264;height:23;face:tape.face;accent:"#bb3818";track:"#70594736";square:true}
    DeckKey{x:28;y:157;command:"shuffle";ink:tape.ink;accent:"#c33f1d"}
    DeckKey{x:365;y:157;command:"repeat";ink:tape.ink;accent:"#c33f1d"}
    Rectangle{
        x:45;y:204;width:344;height:46;radius:6;color:"#151311"
        border.color:"#5b5a52";border.width:1
        Row{
            x:4;y:4;spacing:1
            component Piano:DeckKey{
                width:42;height:38;corners:3
                finish:"ivory";ink:"#292622";edge:19;accent:"#b73313"
            }
            Piano{command:"previous"}
            Piano{command:"play";finish:"orange";width:57;ink:"#231611"}
            Piano{command:"next"}
            Piano{command:"eq";text:"EQ";edge:13}
            Piano{command:"party";finish:"graphite";ink:"#ffdfae"}
            Item{
                width:105;height:38
                DeckKey{x:2;y:4;command:"mute";ink:"#efdfc9";edge:13}
                VolumeControl{x:29;y:4;width:69;value:player.volume;onMoved:player.volume=value
                    grip:"#f4ede3";tone:"#f47732";rail:"#5c5046";highlight:"#ff8939"}
            }
        }
    }
}
