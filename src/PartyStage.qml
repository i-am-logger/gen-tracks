pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Rectangle {
    id:stage
    objectName:"partyStage"
    color:"#070819"
    focus:true
    LayoutMirroring.enabled:win.rtl
    LayoutMirroring.childrenInherit:true
    readonly property var track:player.current
    readonly property var source:win.playlists.find(list=>list.id===player.sourcePlaylist)
    readonly property var order:player.order.filter(id=>win.trackMap[id]&&!win.trackMap[id].meta.trashed)
    readonly property int slot:order.indexOf(player.idNow)
    readonly property var following:autoDj.live?autoDj.next:order.length>(slot<0?0:1)?win.trackMap[order[(slot+1)%order.length]]:null
    // The timer changes only this stage. Remember manual choices without
    // rewriting the studio draft every time the automatic scene changes.
    property string effect:listening.scene
    readonly property int sceneIndex:listening.scenes.findIndex(s=>s.id===effect)
    readonly property string nextEffect:listening.scenes[(sceneIndex+1)%listening.scenes.length].id
    readonly property bool small:width<ui.px(1000)||height<ui.px(710)
    readonly property bool tiny:width<ui.px(690)
    readonly property int inset:Math.round(Math.max(ui.px(20),width*.045))
    readonly property var scene:listening.scenes[sceneIndex]||listening.scenes[0]
    readonly property color accent:scene.color
    readonly property color copy:"#e4dfef"
    property bool browsing:false
    readonly property bool available:win.dialogDepth===0&&!options.visible
    readonly property bool shortcuts:available&&!browsing
    readonly property bool live:visible&&player.playing&&win.motion&&win.meters&&shortcuts
    property bool controls:true
    property bool quiet:false
    readonly property bool information:!quiet||controls
    function showTools(){
        quiet=false;controls=true
        if(shortcuts&&player.playing)idle.restart()
    }
    function hideTools(){quiet=true;controls=false;idle.stop()}
    function choose(id){
        effect=id
        listening.scene=id
        // Hold a manually chosen fireworks show or setting for the set.
        // The timer can still visit each one, and A resumes rotation.
        if(scene.fireworks)listening.autoScenes=false
        browsing=false
        if(rotationTimer.running)rotationTimer.restart()
        if(controls)showTools()
    }
    function toggleRotation(){
        listening.autoScenes=!listening.autoScenes
        listening.scene=effect
        showTools()
    }
    function skip(delta){showTools();player.skip(delta,false)}
    onTrackChanged:if(!track&&win.party)Qt.callLater(win.leaveStage)
    onShortcutsChanged:if(shortcuts)showTools()
    Component.onCompleted:showTools()
    Connections {
        target:player
        function onPlayingChanged(){if(!stage.quiet)stage.showTools()}
    }
    Timer {
        id:rotationTimer
        objectName:"partyRotation"
        interval:30000
        repeat:true
        running:stage.live&&listening.autoScenes
        onTriggered:stage.effect=stage.nextEffect
    }
    Timer{
        id:idle;interval:4700
        onTriggered:{
            if(!stage.shortcuts||!player.playing)return
            if(topHover.hovered||bottomHover.hovered)restart()
            else stage.controls=false
        }
    }
    component StageButton:Btn{
        corners:implicitHeight/2
        implicitHeight:ui.px(stage.small?36:42)
        iconSize:ui.px(stage.small?18:21)
        ink:active?stage.accent:"#f7f6ff"
        fill:active?ui.alpha(stage.accent,.16):hovered?"#28ffffff":"transparent"
        focusPolicy:Qt.TabFocus
    }

    PartyCanvas {
        anchors.fill:parent
        scene:stage.scene
        live:stage.live
    }
    Cover{
        visible:stage.effect==="halo"&&!!stage.track
        edge:Math.round(Math.min(stage.width,stage.height)*.33)
        rounding:Math.round(edge*.5)
        anchors.horizontalCenter:parent.horizontalCenter
        y:stage.height*.445-edge*.5
        meta:stage.track?.meta||null
    }
    MouseArea {
        anchors.fill:parent;hoverEnabled:true
        cursorShape:stage.controls?Qt.ArrowCursor:Qt.BlankCursor
        onPositionChanged:stage.showTools()
        onClicked:if(stage.controls)stage.hideTools();else stage.showTools()
        onDoubleClicked:stage.choose(stage.nextEffect)
    }
    Rectangle{
        id:header
        visible:!stage.browsing
        anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top
        height:ui.px(stage.small?100:128)
        opacity:stage.controls?1:0
        enabled:stage.controls&&!stage.browsing
        Behavior on opacity{NumberAnimation{duration:ui.ms(250)}}
        gradient:Gradient{
            GradientStop{position:0;color:"#bc070817"}
            GradientStop{position:1;color:"#00070817"}
        }
        HoverHandler{id:topHover}
        Item{
            anchors.left:parent.left;anchors.right:parent.right
            anchors.leftMargin:stage.inset;anchors.rightMargin:stage.inset
            anchors.top:parent.top;anchors.topMargin:ui.px(stage.small?14:25)
            height:ui.px(stage.small?42:49)
            RowLayout{
                anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter
                width:(parent.width-selector.width)/2-ui.px(8)
                spacing:ui.px(8)
                StageButton{
                    symbol:"minimize-2";hint:qsTr("Exit party mode")
                    objectName:"leaveParty";onClicked:win.toggleParty()
                }
                ColumnLayout{
                    visible:!stage.small;Layout.fillWidth:true;Layout.preferredWidth:1;spacing:2
                    Txt {
                        text:qsTr("Party mode");font.pixelSize:ui.px(17);font.weight:Font.Bold
                        color:"#ffffff";Layout.fillWidth:true
                    }
                    Txt{
                        visible:!!stage.source
                        text:stage.source?.name||"";color:stage.copy;font.pixelSize:ui.sm;Layout.fillWidth:true
                    }
                }
                Item{visible:stage.small;Layout.fillWidth:true}
            }
            Rectangle {
                id:selector
                anchors.centerIn:parent
                implicitWidth:effects.implicitWidth+ui.px(10)
                implicitHeight:ui.px(stage.small?42:49)
                color:"#b00d0d1b";border.color:"#40ffffff";radius:height/2
                RowLayout{
                    id:effects
                    anchors.centerIn:parent;spacing:ui.px(2)
                    StageButton{
                        visible:!stage.tiny
                        symbol:win.rtl?"chevron-right":"chevron-left";hint:qsTr("Previous visual effect")
                        iconSize:ui.px(17)
                        onClicked:stage.choose(listening.scenes[(stage.sceneIndex+listening.scenes.length-1)%listening.scenes.length].id)
                    }
                    StageButton {
                        objectName:"sceneMenu"
                        symbol:"layout-grid";iconSize:ui.px(17);iconColor:stage.accent
                        text:stage.scene.name
                        hint:stage.scene.show?listening.showHint:qsTr("Visual effects")+"  ·  G"
                        textSize:ui.px(15);pad:ui.px(10);arrow:stage.tiny
                        Accessible.name:qsTr("Visual effects")+" · "+text
                        onClicked:stage.browsing=true
                    }
                    StageButton{
                        objectName:"nextScene"
                        visible:!stage.tiny
                        symbol:win.rtl?"chevron-left":"chevron-right";hint:qsTr("Next visual effect")
                        iconSize:ui.px(17)
                        onClicked:stage.choose(stage.nextEffect)
                    }
                }
            }
            RowLayout {
                anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                spacing:ui.px(stage.small?3:8)
                StageButton {
                    objectName:"partyAuto"
                    visible:win.motion
                    symbol:"refresh-cw";hint:qsTr("Change visual effect every 30 seconds")
                    text:stage.small?"":qsTr("Auto");active:listening.autoScenes
                    Accessible.name:hint
                    Accessible.checkable:true
                    Accessible.checked:active
                    onClicked:stage.toggleRotation()
                }
                StageButton {
                    objectName:"partyEq"
                    symbol:"sliders-horizontal";hint:qsTr("Equalizer")
                    text:stage.small?"":"EQ";active:listening.enabled
                    onClicked:equalizerDialog.open()
                }
                StageButton {
                    objectName:"hidePartyTools"
                    symbol:"scan-line";hint:qsTr("Hide controls")
                    onClicked:stage.hideTools()
                }
            }
        }
    }
    Rectangle {
        id:foot
        visible:!stage.browsing
        height:Math.max(ui.px(stage.small?228:290),stage.height*.34)
        anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right
        gradient:Gradient{
            GradientStop{position:0;color:"#00050613"}
            GradientStop{position:.60;color:"#bb050613"}
            GradientStop{position:1;color:"#ed050613"}
        }
        opacity:stage.information?(stage.controls?1:.56):0
        Behavior on opacity{NumberAnimation{duration:ui.ms(310)}}
        enabled:stage.controls
        HoverHandler{id:bottomHover}
    }
    RowLayout {
        id:details
        visible:!stage.browsing
        anchors.left:parent.left;anchors.right:parent.right
        anchors.leftMargin:stage.inset;anchors.rightMargin:stage.inset
        anchors.bottom:parent.bottom
        anchors.bottomMargin:ui.px(stage.controls?(stage.small?107:134):(stage.small?19:32))
        Behavior on anchors.bottomMargin{NumberAnimation{duration:ui.ms(320);easing.type:Easing.InOutCubic}}
        spacing:ui.px(stage.small?12:17)
        opacity:stage.information?1:0;enabled:stage.controls&&!stage.browsing
        Behavior on opacity{NumberAnimation{duration:ui.ms(220)}}
        Cover{
            edge:ui.px(stage.small?54:74);meta:stage.track?.meta||null
            rounding:Math.min(ui.panel,ui.px(11))
        }
        ColumnLayout {
            Layout.fillWidth:true
            spacing:ui.px(3)
            Txt {
                objectName:"partyTitle"
                Layout.fillWidth:true
                horizontalAlignment:Text.AlignLeft
                font.pixelSize:ui.px(stage.small?23:33);font.weight:Font.Bold
                font.letterSpacing:-.6;color:"#ffffff"
                text:stage.track?.meta.title||""
            }
            Txt {
                Layout.fillWidth:true;color:stage.copy;font.pixelSize:ui.px(stage.small?13:16)
                horizontalAlignment:Text.AlignLeft
                text:[stage.track?.meta.artist,stage.track?.meta.genre,
                     stage.track?.meta.bpm?stage.track.meta.bpm+" BPM":""].filter(Boolean).join("   ·   ")
            }
        }
        ColumnLayout {
            visible:!!stage.following&&!stage.tiny
            Layout.preferredWidth:Math.min(ui.px(364),stage.width*.30)
            spacing:ui.px(4)
            Txt {
                Layout.fillWidth:true;color:stage.accent
                font.pixelSize:ui.px(11);font.weight:Font.Bold;font.letterSpacing:1.65
                horizontalAlignment:Text.AlignRight
                text:qsTr("Up next").toUpperCase()
            }
            Txt{
                objectName:"partyUpNext";Layout.fillWidth:true;color:stage.copy
                text:stage.following?.meta.title||""
                font.weight:Font.DemiBold;font.pixelSize:ui.px(stage.small?16:20)
                horizontalAlignment:Text.AlignRight
            }
        }
        Cover{
            visible:!!stage.following&&!stage.tiny
            edge:ui.px(stage.small?42:52);meta:stage.following?.meta||null
            rounding:Math.min(ui.panel,ui.px(8))
        }
    }
    ColumnLayout {
        visible:!stage.browsing
        anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom
        anchors.leftMargin:stage.inset;anchors.rightMargin:stage.inset
        anchors.bottomMargin:ui.px(stage.small?15:23)
        spacing:ui.px(4);enabled:stage.controls&&!stage.browsing
        opacity:stage.controls?1:0
        Behavior on opacity{NumberAnimation{duration:ui.ms(250)}}
        RowLayout {
            spacing:ui.px(14);Layout.fillWidth:true
            LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
            PlaybackTime{color:stage.copy;font.pixelSize:ui.sm;text:ui.time(player.position);widthSample:totalTime.text}
            Wave{
                objectName:"partyWave";Layout.fillWidth:true
                implicitHeight:ui.px(stage.small?29:39)
                played:stage.accent;resting:"#68718f"
                samples:stage.track?.wave||"";progress:player.fraction
                onSeek:at=>player.seekTrack(stage.track,at)
            }
            PlaybackTime{id:totalTime;color:stage.copy;font.pixelSize:ui.sm;text:ui.time(Math.round(stage.track?.duration||0))}
        }
        Item{
            Layout.fillWidth:true;implicitHeight:ui.px(stage.small?50:62)
            RowLayout {
                anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter;spacing:ui.px(5)
                StageButton{
                    symbol:"shuffle";active:player.shuffle;hint:qsTr("Shuffle")
                    onClicked:player.shuffle=!player.shuffle
                }
                StageButton{
                    visible:!stage.tiny;symbol:"heart";solid:!!stage.track?.meta.favorite
                    ink:solid?"#ff90b0":"#faf9ff";hint:qsTr("Toggle favorite")
                    onClicked:win.favorite(stage.track)
                }
            }
            RowLayout{
                anchors.centerIn:parent;spacing:ui.px(stage.small?16:24)
                LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
                StageButton{
                    symbol:"skip-back";hint:qsTr("Previous track")
                    iconSize:ui.px(24);solid:true;onClicked:stage.skip(-1)
                }
                StageButton{
                    objectName:"partyPlay";symbol:player.playing?"pause":"play";solid:true
                    iconSize:ui.px(stage.small?22:27)
                    implicitHeight:ui.px(stage.small?48:60)
                    ink:"#0d0b20";fill:"#fcfaff"
                    hint:player.playing?qsTr("Pause"):qsTr("Play");onClicked:player.toggleCurrent()
                }
                StageButton{
                    objectName:"partyNext";symbol:"skip-forward";hint:qsTr("Next track")
                    iconSize:ui.px(24);solid:true;onClicked:stage.skip(1)
                }
            }
            Item {
                anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                implicitWidth:volume.implicitWidth;implicitHeight:volume.implicitHeight
                RowLayout {
                    id:volume
                    LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
                    StageButton {
                        symbol:player.volume?"volume-2":"volume-x";hint:player.muteHint
                        onClicked:player.mute()
                    }
                    VolumeControl {
                        value:player.volume;implicitWidth:ui.px(stage.tiny?65:110)
                        rail:"#505470";tone:stage.copy;grip:"#ffffff";highlight:stage.accent
                        onMoved:player.volume=value
                    }
                }
            }
        }
    }
    Loader{
        active:stage.browsing
        anchors.fill:parent
        focus:active
        sourceComponent:PartyGallery{
            selected:stage.effect
            onChosen:id=>stage.choose(id)
            onDismissed:stage.browsing=false
        }
    }
    Repeater{
        model:listening.scenes
        delegate:Item{
            required property int index
            required property var modelData
            Shortcut{sequence:listening.sceneKey(index);enabled:stage.available;onActivated:stage.choose(modelData.id)}
        }
    }
    Shortcut{sequence:"Escape";enabled:stage.available;onActivated:if(stage.browsing)stage.browsing=false;else win.toggleParty()}
    Shortcut{sequence:"G";enabled:stage.available;onActivated:stage.browsing=!stage.browsing}
    Shortcut{sequence:"V";enabled:stage.shortcuts;onActivated:stage.choose(stage.nextEffect)}
    Shortcut{sequence:"A";enabled:stage.shortcuts&&win.motion;onActivated:stage.toggleRotation()}
    Shortcut{sequence:"H";enabled:stage.shortcuts;onActivated:if(stage.controls)stage.hideTools();else stage.showTools()}
    Shortcut{sequence:"Space";enabled:stage.available;onActivated:player.toggleCurrent()}
    Shortcut{sequence:"Left";enabled:stage.shortcuts;onActivated:{stage.showTools();player.jump(-10)}}
    Shortcut{sequence:"Right";enabled:stage.shortcuts;onActivated:{stage.showTools();player.jump(10)}}
    Shortcut{sequence:"Up";enabled:stage.shortcuts;onActivated:{stage.showTools();player.volume=Math.min(1,player.volume+.05)}}
    Shortcut{sequence:"Down";enabled:stage.shortcuts;onActivated:{stage.showTools();player.volume=Math.max(0,player.volume-.05)}}
    Shortcut{sequence:"Ctrl+Right";enabled:stage.shortcuts;onActivated:stage.skip(1)}
    Shortcut{sequence:"Ctrl+Left";enabled:stage.shortcuts;onActivated:stage.skip(-1)}
}
