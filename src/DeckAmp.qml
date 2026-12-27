pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id:amp
    required property var face
    readonly property color green:"#a6ff42"
    readonly property color panel:"#070d11"
    color:"#10111a";radius:4
    Rectangle{
        anchors.fill:parent;anchors.margins:1;radius:3
        gradient:Gradient{
            GradientStop{position:0;color:"#83879b"}
            GradientStop{position:.013;color:"#4b4f64"}
            GradientStop{position:.14;color:"#2c2e40"}
            GradientStop{position:.74;color:"#50566c"}
            GradientStop{position:.986;color:"#393b4c"}
            GradientStop{position:1;color:"#191a21"}
        }
        border.color:"#b7bdcc";border.width:1
    }
    component Well:Rectangle{
        color:amp.panel
        border.color:"#1a1b2a";border.width:2
        Rectangle{
            z:-1;anchors.fill:parent;anchors.margins:-1
            gradient:Gradient{
                GradientStop{position:0;color:"#060811"}
                GradientStop{position:1;color:"#aeb4c1"}
            }
        }
    }
    component Label:Txt{
        font.family:amp.face.mono;font.pixelSize:11;font.weight:Font.Bold;color:amp.green
        font.capitalization:Font.AllUppercase
    }
    component Rake:Column{
        spacing:2
        Repeater{model:3;Rectangle{
            width:parent.width;height:2
            color:"#171b29"
            Rectangle{y:1;width:parent.width;height:1;color:"#9ea6bf"}
        }}
    }
    Rake{x:40;y:11;width:97}
    Rake{x:309;y:11;width:75}
    Row {
        anchors.horizontalCenter:parent.horizontalCenter;y:8;spacing:7
        Glyph{name:"zap";tint:"#ffc53e";solid:true;edge:15}
        Label{text:"GEN TRACKS";color:"#ffffff";font.pixelSize:12;font.letterSpacing:1.3}
        Label{text:"98";color:"#ffc53e";font.pixelSize:12;font.italic:true}
    }
    DeckKey{x:6;y:4;width:28;height:23;command:"themes";edge:14;corners:2;ink:"#ffd76d"}
    DeckKey{x:396;y:4;width:24;height:23;command:"more";corners:1;edge:17}
    DeckKey{x:425;y:4;width:27;height:23;command:"close";corners:1;edge:15}
    Well{
        x:12;y:33;width:160;height:90
        Glyph{
            x:9;y:15;edge:13;name:player.playing?"play":"pause";solid:true;tint:amp.green
        }
        DeckDigits{
            x:27;y:6;width:121;height:33
            text:(amp.face.elapsed.length===4?"0":"")+amp.face.elapsed
            tint:amp.green
        }
        DeckMeter{
            face:amp.face;leds:true;columns:29;x:9;y:46;width:142;height:36
        }
    }
    Well{
        x:182;y:33;width:265;height:55
        Label{
            objectName:"miniTitle";x:9;y:5;height:23;width:246
            font.pixelSize:17;font.letterSpacing:1
            text:amp.face.title
        }
        Label{x:10;y:30;width:178;height:18;color:"#88d639"
            text:amp.face.artist}
        Label{anchors.right:parent.right;anchors.rightMargin:10;y:32;text:amp.face.duration}
    }
    Well{
        x:182;y:96;width:133;height:27
        Label{x:8;y:6;text:amp.face.track?.format||"—";width:44;font.pixelSize:10}
        Label{x:49;y:6;text:amp.face.track?.sample_rate?
            (amp.face.track.sample_rate/1000)+" kHz":"—";font.pixelSize:10;color:"#ffffff";width:65}
        Rectangle{x:117;y:10;width:6;height:6;radius:3;color:player.playing?amp.green:"#43543a"}
    }
    component SwitchKey:DeckKey{
        width:40;height:27;edge:12;ink:"#1b1d2e";accent:"#06631d";finish:"amp";corners:2
        Rectangle{
            width:6;height:3;x:4;y:4;color:parent.lit?"#9eff3b":"#666979";visible:parent.command==="eq"
        }
    }
    SwitchKey{x:320;y:96;command:"eq";text:"EQ"}
    SwitchKey{x:363;y:96;command:"party";text:"FX"}
    SwitchKey{x:406;y:96;command:"heart";edge:14;accent:"#b81742"}
    Well{x:13;y:133;width:434;height:11}
    DeckSeek{
        x:11;y:126;width:438;face:amp.face
        accent:"#ffbc43";track:"#262832";thickness:4;square:true;thumb:22
    }
    Row {
        x:12;y:154;spacing:1
        SwitchKey{width:40;height:31;command:"previous";edge:16}
        SwitchKey{width:53;height:31;command:"play";edge:19}
        SwitchKey{width:40;height:31;command:"next";edge:16}
    }
    DeckKey{x:150;y:154;command:"mute";edge:16;ink:"#eceef7"}
    VolumeControl{x:181;y:154;width:107;value:player.volume;onMoved:player.volume=value
        rail:"#181924";tone:"#75db5e";grip:"#e1e1e1";highlight:amp.green}
    component Latch:DeckKey{
        corners:2;fill:"#272934";height:29;y:155
        ink:"#c3c5d2";accent:amp.green;edge:10
        Rectangle{x:7;y:12;width:5;height:5;color:parent.lit?amp.green:"#666674"}
    }
    Latch{x:301;width:72;command:"shuffle";text:"  SHUF"}
    Latch{x:376;width:71;command:"repeat";text:player.repeatMode===2?"  REP 1":"  REP"}
}
