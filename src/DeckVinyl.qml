pragma ComponentBehavior: Bound
import QtQuick

Item {
    id:phonograph
    required property var face
    FontLoader{id:serif;source:"qrc:/fonts/InstrumentSerif-Regular.ttf"}
    Image{anchors.fill:parent;source:"image://deck/vinyl";sourceSize.width:1240;mipmap:true}
    Rectangle{
        anchors.fill:parent;radius:13;color:"#320f0702"
        border.color:"#79543b";border.width:1
    }
    Rectangle{
        x:84;y:83;width:83;height:85;radius:42;color:"#100c0a"
        Cover{
            id:label;anchors.centerIn:parent;edge:80;rounding:40;meta:phonograph.face.meta;station:!!phonograph.face.program
            FrameAnimation{
                running:phonograph.face.animate
                onTriggered:label.rotation=(label.rotation+frameTime*200)%360
            }
        }
        Rectangle{
            anchors.centerIn:parent;width:8;height:8;radius:4;border.color:"#654b31"
            gradient:Gradient{
                GradientStop{position:0;color:"white"}
                GradientStop{position:.4;color:"#c9b49d"}
                GradientStop{position:1;color:"#7b6653"}
            }
        }
    }
    Rectangle{
        x:292;y:10;width:193;height:242;radius:6
        color:"#ee221c18";border.color:"#ab723b"
        Rectangle{anchors.fill:parent;anchors.margins:2;radius:4;color:"transparent";border.color:"#563c2b"}
        component Etch:DeckKey{ink:"#e4cfad";accent:"#ffb457";edge:14;width:29;height:29}
        Etch{x:10;y:6;command:"themes"}
        Etch{x:46;y:6;command:"eq";text:"EQ";edge:11}
        Etch{x:82;y:6;command:"party"}
        Etch{x:118;y:6;command:"more"}
        Etch{x:154;y:6;command:"close"}
        Txt{
            objectName:"miniTitle";x:10;y:35;width:173;height:34
            text:phonograph.face.title;color:"#fff0d1";font.pixelSize:29;font.family:serif.name
            fontSizeMode:Text.HorizontalFit;minimumPixelSize:20
            horizontalAlignment:Text.AlignHCenter
        }
        Txt{
            x:12;y:70;width:169;height:16
            text:phonograph.face.artist;color:"#d5ae7b"
            font.pixelSize:10;font.weight:Font.DemiBold;font.letterSpacing:1.4
            font.capitalization:Font.AllUppercase;horizontalAlignment:Text.AlignHCenter
        }
        DeckGauge{x:12;y:94;width:83;height:48;caption:"LO"
            level:Math.max(phonograph.face.bands[1]||0,phonograph.face.bands[2]||0,phonograph.face.bands[3]||0)}
        DeckGauge{x:98;y:94;width:83;height:48;caption:"HI"
            level:Math.max(phonograph.face.bands[6]||0,phonograph.face.bands[7]||0,phonograph.face.bands[8]||0)}
        Txt{x:13;y:150;font.pixelSize:10;font.family:phonograph.face.mono;text:phonograph.face.elapsed;color:"#ebd4ae"}
        DeckSeek{x:54;y:146;height:22;width:130;face:phonograph.face;accent:"#edb96e";track:"#735539";thumb:8}
        component Cap:DeckKey{finish:"chrome";corners:4;edge:16;height:32;ink:"#322d27"}
        Cap{x:13;y:171;width:48;command:"previous"}
        Cap{x:63;y:171;width:67;command:"play";finish:"ivory"}
        Cap{x:132;y:171;width:48;command:"next"}
        Etch{x:10;y:205;command:"mute"}
        VolumeControl{x:39;y:205;width:112;value:player.volume;onMoved:player.volume=value
            rail:"#64472f";tone:"#dbac69";grip:"#f8edce";highlight:"#f5c06e"}
        Etch{x:153;y:205;command:"heart";accent:"#f4a280"}
    }
}
