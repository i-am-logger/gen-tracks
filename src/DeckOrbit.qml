pragma ComponentBehavior: Bound
import QtQuick

Item {
    id:pod
    required property var face
    readonly property color ice:"#92faff"
    readonly property color amber:"#ff9b44"
    Image{anchors.fill:parent;source:"image://deck/orbit";sourceSize.width:890;mipmap:true}
    Rectangle{
        anchors.centerIn:parent;width:276;height:276;radius:138
        gradient:Gradient{
            GradientStop{position:0;color:"#103446"}
            GradientStop{position:.39;color:"#04171f"}
            GradientStop{position:.79;color:"#030b12"}
            GradientStop{position:1;color:"#13232e"}
        }
    }
    Repeater{
        model:96
        delegate:Item{
            id:tick
            required property int index
            anchors.centerIn:parent;width:276;height:276
            rotation:index*3.75
            readonly property int slot:Math.min(39,Math.floor(Math.abs(48-index)/48*40))
            Rectangle{
                x:136.5;y:2;width:3;radius:1.5
                height:3+(pod.face.levels[tick.slot]||0)*16
                opacity:tick.index/96<pod.face.progress?1:.28+.6*(pod.face.levels[tick.slot]||0)
                color:tick.index/96<pod.face.progress?pod.amber:pod.ice
                Behavior on height{NumberAnimation{duration:ui.ms(80);easing.type:Easing.OutCubic}}
            }
        }
    }
    // The illuminated rim is a second seek surface. Only claim presses
    // on that annulus so the inner controls and outer drag handle still work.
    MouseArea{
        id:dial
        objectName:"miniDial"
        anchors.fill:parent
        enabled:!pod.face.preview&&!!pod.face.track&&!win.modalOpen
        cursorShape:Qt.PointingHandCursor
        preventStealing:true
        containmentMask:QtObject{
            function contains(p:point):bool{
                const radius=Math.hypot(p.x-178,p.y-178)
                return radius>=118&&radius<=152
            }
        }
        function seekTo(x,y){
            const turn=Math.atan2(x-178,178-y)/(2*Math.PI)
            player.seekTrack(pod.face.track,turn<0?turn+1:turn)
        }
        onPressed:e=>seekTo(e.x,e.y)
        onPositionChanged:e=>{if(pressed)seekTo(e.x,e.y)}
    }
    Rectangle{
        x:141;y:63;width:74;height:74;radius:37;color:"#031923"
        border.color:"#4499a8";border.width:1
        Cover{anchors.centerIn:parent;edge:68;rounding:34;meta:pod.face.meta}
    }
    component SwitchKey:DeckKey{ink:pod.ice;accent:pod.amber;edge:16}
    SwitchKey{x:99;y:86;command:"themes"}
    SwitchKey{x:228;y:86;command:"close"}
    SwitchKey{x:74;y:118;command:"eq";text:"EQ";edge:12}
    SwitchKey{x:253;y:118;command:"party"}
    Txt{
        x:74;y:139;width:208;height:28;objectName:"miniTitle"
        horizontalAlignment:Text.AlignHCenter
        text:pod.face.title;color:"#ecfeff"
        font.pixelSize:21;font.letterSpacing:-.5;font.weight:Font.Bold
    }
    Txt{
        x:76;y:167;width:204;height:17
        text:pod.face.artist;color:"#8fbdc7";font.pixelSize:12
        font.letterSpacing:1.4;font.capitalization:Font.AllUppercase
        horizontalAlignment:Text.AlignHCenter
    }
    DeckSeek{x:102;y:184;width:152;height:24;face:pod.face;accent:pod.ice;track:"#275061";thumb:8}
    Txt{x:86;y:199;width:184;height:14;text:pod.face.elapsed+"   /   "+pod.face.duration;color:pod.ice
        font.pixelSize:10;font.family:pod.face.mono;horizontalAlignment:Text.AlignHCenter}
    SwitchKey{x:72;y:188;command:"heart";edge:13}
    SwitchKey{x:254;y:188;command:"more";edge:14}
    SwitchKey{x:101;y:223;command:"previous";width:36;height:36;edge:18}
    Rectangle{x:151;y:214;width:54;height:54;radius:27;color:"#492913";border.color:pod.amber}
    DeckKey{x:155;y:218;width:46;height:46;command:"play";fill:pod.amber;ink:"#1b1110";edge:21}
    SwitchKey{x:219;y:223;command:"next";width:36;height:36;edge:18}
    SwitchKey{x:115;y:262;command:"mute";edge:12}
    VolumeControl{x:143;y:262;width:81;value:player.volume;onMoved:player.volume=value
        rail:"#264959";tone:"#55cfeb";grip:"#b2fcff";highlight:pod.ice}
}
