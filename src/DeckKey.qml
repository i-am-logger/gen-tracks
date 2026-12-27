pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

// Shared behavior. Each physical player supplies the shape and finish of its keys.
AbstractButton {
    id:key
    required property string command
    property color ink: "#f7fafc"
    property color accent: "#75ebfa"
    property color fill: "transparent"
    property int edge: 16
    property real corners: Math.min(width,height)/2
    property string finish: ""
    property bool lit: command==="eq"?listening.enabled:command==="shuffle"?player.shuffle:
        command==="repeat"?!!player.repeatMode:command==="heart"?!!player.current?.meta.favorite:false
    readonly property bool metal:finish==="chrome"||finish==="amp"
    readonly property bool mechanical:metal||finish==="ivory"||finish==="orange"||finish==="graphite"
    readonly property string symbol:({
        play:player.playing?"pause":"play", previous:"skip-back", next:"skip-forward",
        themes:"palette", eq:"sliders-horizontal", party:"sparkles", more:"ellipsis",
        heart:"heart", close:"x", shuffle:"shuffle", repeat:player.repeatMode===2?"repeat-1":"repeat",
        studio:"panels-top-left", mute:player.volume?"volume-2":"volume-x"
    })[command]||""
    readonly property string hint:({
        play:player.playing?qsTr("Pause"):qsTr("Play"),previous:qsTr("Previous track"),next:qsTr("Next track"),
        themes:qsTr("Mini player themes"),eq:qsTr("Equalizer"),party:qsTr("Party mode"),more:qsTr("Player controls"),
        heart:qsTr("Toggle favorite"),close:qsTr("Close"),shuffle:qsTr("Shuffle"),
        repeat:[qsTr("Repeat off"),qsTr("Repeat all"),qsTr("Repeat one")][player.repeatMode],
        studio:qsTr("Return to Studio"),mute:player.volume?qsTr("Mute"):qsTr("Unmute")
    })[command]||""
    objectName:command==="close"?"hideMini":command==="studio"?"studioReturn":
        "mini"+command.charAt(0).toUpperCase()+command.slice(1)
    implicitHeight:29
    implicitWidth:implicitHeight
    padding:0
    hoverEnabled:true
    focusPolicy:Qt.TabFocus
    Accessible.name:hint
    Accessible.checkable:["heart","shuffle","repeat","eq"].includes(command)
    Accessible.checked:lit
    ToolTip.visible:hovered&&enabled&&!down
    ToolTip.text:hint
    ToolTip.delay:650
    Keys.onReturnPressed:click()
    Keys.onEnterPressed:click()
    HoverHandler{cursorShape:Qt.PointingHandCursor}
    onClicked:{
        if(!miniPlayer.free&&command!=="close"&&command!=="studio")return
        switch(command){
        case "play":player.toggleCurrent();break
        case "next":player.skip(1,false);break
        case "previous":player.skip(-1,false);break
        case "shuffle":player.shuffle=!player.shuffle;break
        case "repeat":player.repeatMode=(player.repeatMode+1)%3;break
        case "mute":player.mute();break
        case "heart":if(player.current)win.favorite(player.current);break
        case "themes":miniPlayer.panel("themes");break
        case "more":miniPlayer.panel("controls");break
        case "eq":miniPlayer.panel("equalizer");break
        case "party":win.toggleParty();break
        case "studio":miniPlayer.returnToStudio();break
        case "close":miniPlayer.hide();break
        }
    }
    background:Rectangle {
        radius:key.corners
        color:key.mechanical?"#17171a":key.down?Qt.tint(key.fill,"#59777f8a"):
            key.hovered?Qt.tint(key.fill,"#35777f8a"):key.fill
        border.color:key.visualFocus?key.accent:"transparent"
        border.width:key.visualFocus?2:0
        Loader{
            anchors.fill:parent;anchors.margins:1;active:key.mechanical
            sourceComponent:Rectangle{
                id:capFace
                radius:Math.max(0,key.corners-1)
                property color cap:key.finish==="ivory"?"#e7dcc7":key.finish==="orange"?"#ff591f":
                    key.finish==="graphite"?"#35363a":key.finish==="chrome"?"#cdcbc3":"#b0b5c5"
                gradient:Gradient{
                    GradientStop{position:0;color:Qt.lighter(capFace.cap,1.5)}
                    GradientStop{position:.09;color:Qt.lighter(capFace.cap,1.12)}
                    GradientStop{position:.47;color:capFace.cap}
                    GradientStop{position:.88;color:Qt.darker(capFace.cap,1.17)}
                    GradientStop{position:.91;color:Qt.darker(capFace.cap,1.7)}
                    GradientStop{position:1;color:Qt.darker(capFace.cap,2.2)}
                }
                Rectangle{
                    anchors.fill:parent;radius:parent.radius
                    border.color:"#40ffffff";border.width:1
                    color:key.down?"#4a08080b":key.hovered?"#30ffffff":"transparent"
                }
            }
        }
    }
    contentItem:Item {
        readonly property color tone:key.lit?key.accent:key.ink
        Glyph {
            anchors.centerIn:parent;anchors.verticalCenterOffset:key.down?1:key.mechanical?-1:0
            visible:!key.text
            name:visible?key.symbol:""
            solid:["play","previous","next"].includes(key.command)||(key.command==="heart"&&key.lit)
            tint:parent.tone;edge:key.edge
        }
        Txt{
            visible:!!key.text
            text:key.text;anchors.centerIn:parent;anchors.verticalCenterOffset:key.down?1:key.mechanical?-1:0
            font.pixelSize:key.edge;font.weight:Font.Bold;color:parent.tone
        }
    }
}
