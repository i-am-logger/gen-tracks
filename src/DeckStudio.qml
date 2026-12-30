pragma ComponentBehavior: Bound
import QtQuick

// A pocket album sleeve. The user's actual cover is the entire upper surface.
Rectangle {
    id:sleeve
    required property var face
    color:"#0d0d11"
    radius:22
    readonly property color light:ui.light?ui.mix(ui.accent,"white",.68):ui.accent
    Cover {edge:326;rounding:22;meta:sleeve.face.meta;station:!!sleeve.face.program}
    Rectangle{
        anchors.fill:parent;radius:22
        gradient:Gradient{
            GradientStop{position:0;color:"#4c030409"}
            GradientStop{position:.21;color:"#00030409"}
            GradientStop{position:.36;color:"#10030409"}
            GradientStop{position:.56;color:"#d20a0b0f"}
            GradientStop{position:.74;color:"#fa0d0d11"}
            GradientStop{position:1;color:"#0d0d11"}
        }
        border.width:1;border.color:"#30ffffff"
    }
    component Glass:DeckKey {
        fill:"#6905090e";edge:16
        width:33;height:33
    }
    Glass{x:14;y:13;command:"themes"}
    Glass{x:53;y:13;command:"more"}
    Glass{x:240;y:13;command:"heart";accent:"#ff88a3"}
    Glass{x:279;y:13;command:"close"}
    Txt{
        objectName:"miniTitle"
        x:20;y:183;width:286;height:40
        color:"#ffffff";font.weight:Font.Bold;font.pixelSize:29;font.letterSpacing:-.8
        text:sleeve.face.title
    }
    Txt{
        x:21;y:222;width:249;height:22
        color:"#dddce2";font.pixelSize:15;font.weight:Font.Medium
        text:[sleeve.face.meta?.artist,sleeve.face.meta?.genre].filter(Boolean).join("   ·   ")||sleeve.face.artist
    }
    DeckMeter{x:274;y:224;width:30;height:16;columns:8;face:sleeve.face;tint:sleeve.light}
    Wave{
        objectName:"miniWave";x:21;y:253;width:284;height:30
        samples:sleeve.face.track?.wave||"";pitch:3
        progress:sleeve.face.progress
        played:sleeve.light;resting:"#55555d"
        seekable:!sleeve.face.preview&&!!sleeve.face.track
        onSeek:at=>player.seekTrack(sleeve.face.track,at)
    }
    component Stamp:Txt{
        y:281;color:"#b8b8c2";font.family:sleeve.face.mono;font.pixelSize:10
    }
    Stamp{x:21;text:sleeve.face.elapsed}
    Stamp{anchors.right:parent.right;anchors.rightMargin:21;text:sleeve.face.duration}
    DeckKey{x:17;y:302;command:"eq";edge:18;width:34;height:35;ink:"#c2c5d1";accent:sleeve.light}
    DeckKey{x:66;y:297;command:"previous";width:44;height:44;edge:23}
    DeckKey{x:135;y:291;command:"play";width:56;height:56;edge:26;ink:"#14131a";fill:"#ffffff"}
    DeckKey{x:216;y:297;command:"next";width:44;height:44;edge:23}
    DeckKey{x:275;y:302;command:"party";width:34;height:35;edge:18;ink:"#c2c5d1"}
    DeckKey{x:19;y:348;command:"shuffle";ink:"#a6a5b1";accent:sleeve.light}
    DeckKey{x:64;y:348;command:"mute";ink:"#d0cfd9";edge:14}
    VolumeControl{
        x:95;y:347;width:154;value:player.volume;onMoved:player.volume=value
        rail:"#393a42";tone:"#aaaab4";grip:"#f7f7f8";highlight:sleeve.light
    }
    DeckKey{x:278;y:348;command:"repeat";ink:"#a6a5b1";accent:sleeve.light}
}
