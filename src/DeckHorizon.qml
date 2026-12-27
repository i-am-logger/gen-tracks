pragma ComponentBehavior: Bound
import QtQuick

Item {
    id:night
    required property var face
    FontLoader{id:type;source:"qrc:/fonts/ChakraPetch-BoldItalic.ttf"}
    Image{anchors.fill:parent;source:"image://deck/horizon";sourceSize.width:1180;mipmap:true}
    Rectangle{
        anchors.fill:parent;radius:16
        gradient:Gradient{
            GradientStop{position:0;color:"#3003011f"}
            GradientStop{position:.52;color:"#0803031f"}
            GradientStop{position:.73;color:"#59050018"}
            GradientStop{position:.94;color:"#f1090319"}
            GradientStop{position:1;color:"#10061e"}
        }
        border.width:1;border.color:"#36ffc9e8"
    }
    component Glimmer:Rectangle {
        width:32;height:3;radius:2;color:"#fff2cd"
        opacity:Math.min(.83,(night.face.bands[1]||0)*.95)
        Behavior on opacity{NumberAnimation{duration:ui.ms(90)}}
    }
    Glimmer{x:339;y:168}
    Glimmer{x:339;y:173}
    Glimmer{x:420;y:171;width:27}
    Glimmer{x:420;y:176;width:27}
    Row{
        x:10;y:10;spacing:3
        DeckKey{command:"themes";ink:"#ffb5f1"}
        DeckKey{command:"eq";text:"EQ";edge:13;ink:"#ffffff";accent:"#61f9ff"}
        DeckKey{command:"party";edge:16}
        DeckKey{command:"more"}
    }
    DeckKey{command:"close";x:432;y:10;fill:"#66100826"}
    DeckKey{command:"heart";x:398;y:10;fill:"#66100826";accent:"#ff4c96"}
    DeckMeter{x:21;y:49;width:87;height:20;columns:22;face:night.face;tint:"#ffc277"}
    component Neon:Txt {
        x:18;y:71;width:229;height:46
        text:night.face.title
        font.family:type.name;font.italic:true;font.weight:Font.Bold
        font.pixelSize:33;font.letterSpacing:-.6;font.capitalization:Font.AllUppercase
        fontSizeMode:Text.HorizontalFit;minimumPixelSize:23
        style:Text.Raised;styleColor:"#a61e73"
    }
    Neon{x:20;y:75;color:"#ff2087"}
    Neon{x:17;y:70;color:"#37defe"}
    Neon{objectName:"miniTitle";color:"#fffbff";style:Text.Normal}
    Txt{
        x:21;y:111;width:208;height:24
        text:night.face.artist
        color:"#ffffff";font.pixelSize:15;font.weight:Font.DemiBold
        style:Text.Outline;styleColor:"#70230c38"
    }
    Row{
        x:14;y:149;spacing:6
        DeckKey{command:"previous";width:38;height:44;edge:21;fill:"#b3100824"}
        DeckKey{command:"play";width:62;height:44;edge:25;fill:"#fff5fe";ink:"#42122f";corners:6;rotation:-3}
        DeckKey{command:"next";width:38;height:44;edge:21;fill:"#b3100824"}
    }
    Txt{
        x:22;y:206;font.pixelSize:12;font.family:night.face.mono;color:"#78efff";text:night.face.elapsed
    }
    DeckSeek{x:17;y:229;width:438;face:night.face;accent:"#ff5cae";thickness:4;track:"#605776";thumb:12}
    Txt{anchors.right:parent.right;anchors.rightMargin:21;y:206;font.pixelSize:12;font.family:night.face.mono
        color:"#fff6ff";text:night.face.duration}
    Row{
        x:84;y:198;spacing:4
        DeckKey{command:"shuffle";edge:14;accent:"#69efff"}
        DeckKey{command:"repeat";edge:14;accent:"#69efff"}
        DeckKey{command:"mute";edge:14}
        VolumeControl{width:92;value:player.volume;onMoved:player.volume=value
            grip:"#aaf8ff";tone:"#5ddffc";rail:"#74528a";highlight:"#eab7ff"}
    }
}
