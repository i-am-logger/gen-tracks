pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id:stage
    objectName:"nowPlaying"
    color:ui.base
    LayoutMirroring.enabled:win.rtl
    LayoutMirroring.childrenInherit:true
    focus:true
    readonly property var track:player.current
    readonly property var meta:track?.meta
    readonly property bool small:width<ui.px(1030)||height<ui.px(685)
    readonly property bool portrait:height>width*1.16
    readonly property int inset:Math.round(Math.max(ui.px(24),width*0.052))
    readonly property var cues:meta?.cues||[]
    readonly property var lines:{
        if(cues.length)return cues
        const text=track?.recipe?.lyrics||""
        return !text||track?.recipe?.instrumental?[]:text.split("\n").filter(s=>s.trim()).map(s=>({text:s,ms:-1}))
    }
    readonly property int line:{
        const now=player.position*1000
        let a=0,b=cues.length
        while(a<b){
            const middle=(a+b)>>1
            if(cues[middle].ms<=now)a=middle+1
            else b=middle
        }
        return a-1
    }
    property bool showWords:true
    readonly property bool hasWords:showWords&&lines.length>0
    readonly property bool shortcuts:win.dialogDepth===0&&!options.visible
    onTrackChanged:if(!track&&win.fullView)Qt.callLater(win.leaveStage)

    // An inexpensive, downsampled wash of the actual cover colors.
    Image {
        anchors.fill:parent
        source:stage.track?"image://cover/"+art.cover+"/wash"+art.filePart:""
        sourceSize:Qt.size(128,128)
        smooth:true;fillMode:Image.PreserveAspectCrop
        opacity:ui.light?0.28:0.64
    }
    Rectangle {
        anchors.fill:parent
        gradient: Gradient {
            GradientStop{position:0;color:ui.alpha(ui.base,.38)}
            GradientStop{position:.48;color:ui.alpha(ui.base,.18)}
            GradientStop{position:1;color:ui.alpha(ui.base,.95)}
        }
    }
    ColumnLayout{
        anchors.fill:parent
        anchors.leftMargin:stage.inset;anchors.rightMargin:stage.inset
        anchors.topMargin:ui.px(stage.small?14:26)
        anchors.bottomMargin:ui.px(stage.small?22:38)
        spacing:ui.px(stage.small?12:20)
        RowLayout {
            Layout.fillWidth:true;spacing:ui.px(10)
            Btn{
                objectName:"leaveStage";symbol:"minimize-2";iconSize:ui.px(21)
                hint:qsTr("Exit full screen");onClicked:win.leaveStage()
            }
            Txt{
                Layout.fillWidth:true;text:qsTr("Now playing");font.pixelSize:ui.px(17)
                font.weight:Font.DemiBold
            }
            Btn{
                objectName:"stageParty";symbol:"sparkles";hint:qsTr("Party mode")
                text:stage.small?"":hint
                onClicked:win.toggleParty()
            }
            Btn{
                objectName:"stageEq";symbol:"sliders-horizontal";hint:qsTr("Equalizer")
                active:listening.enabled;onClicked:equalizerDialog.open()
            }
            Btn{
                objectName:"visualizer";active:win.visualizer;symbol:"chart-no-axes-column"
                text:stage.small?"":qsTr("Visualizer");hint:qsTr("Visualizer")
                onClicked:win.visualizer=!win.visualizer
            }
            Btn{
                objectName:"showWords";symbol:"text";text:qsTr("Lyrics")
                visible:stage.lines.length>0;active:stage.hasWords;onClicked:stage.showWords=!stage.showWords
            }
            Btn{
                objectName:"syncWords";symbol:"file-music";text:stage.small?"":qsTr("Time lyrics")
                hint:qsTr("Time lyrics");onClicked:timingDialog.show(stage.track)
            }
        }
        Item{
            id:canvas
            Layout.fillWidth:true;Layout.fillHeight:true
            Layout.maximumWidth:ui.px(1450)
            Layout.alignment:Qt.AlignHCenter
            readonly property int size:Math.max(1,Math.floor(Math.min(stage.portrait?height*.43:height*.91,width*(stage.portrait ? .85 : .44),ui.px(605))))
            readonly property real space:stage.portrait?ui.px(18):width*.075
            readonly property real copyWidth:stage.portrait?width:Math.min(ui.px(620),width*.48)
            readonly property real offset:stage.portrait?0:(width-size-space-copyWidth)/2
            Rectangle{
                anchors.fill:art
                anchors.margins:-1
                radius:art.rounding+1;color:ui.alpha(ui.ink,.17)
            }
            Cover{
                id:art
                edge:canvas.size;meta:stage.meta||null
                rounding:ui.panel?ui.px(19):0
                x:stage.portrait?(parent.width-width)/2:stage.rtlOffset(canvas.offset,width)
                y:stage.portrait?0:(parent.height-height)/2
            }
            ColumnLayout {
                id:details
                width:canvas.copyWidth
                height:stage.portrait?canvas.height-canvas.size-canvas.space:canvas.height
                x:stage.portrait?0:stage.rtlOffset(canvas.offset+canvas.size+canvas.space,width)
                y:stage.portrait?canvas.size+canvas.space:0
                spacing:ui.px(stage.small?10:16)
                Item{Layout.fillHeight:true;Layout.maximumHeight:stage.hasWords?ui.px(36):100000}
                RowLayout{
                    Layout.fillWidth:true;spacing:ui.px(8)
                    Glyph{name:stage.track?ui.modelIcon(stage.track.recipe.model):"music-2";tint:ui.active;edge:ui.px(18)}
                    Txt{
                        Layout.fillWidth:true;color:ui.active;font.weight:Font.DemiBold
                        font.pixelSize:ui.px(stage.small?13:15)
                        text:stage.track?[ui.stem(stage.track.stem)||ui.model(stage.track.recipe.model),stage.meta?.genre,
                            stage.meta?.bpm?stage.meta.bpm+" BPM":"",stage.meta?.key].filter(Boolean).join(stage.small?"  ·  ":"    ·    "):""
                    }
                }
                Txt{
                    objectName:"stageTitle";Layout.fillWidth:true;text:stage.meta?.title||""
                    font.weight:Font.Bold;font.letterSpacing:-.75
                    font.pixelSize:Math.round(Math.max(ui.px(24),Math.min(details.width*.098,ui.px(stage.hasWords?43:57))))
                    wrapMode:Text.Wrap;maximumLineCount:2
                }
                Txt{
                    Layout.fillWidth:true;visible:!!text;color:ui.soft
                    font.pixelSize:ui.px(stage.small?16:21);font.weight:Font.Medium
                    text:[stage.meta?.artist,stage.meta?.album].filter(Boolean).join("  ·  ")
                }
                ListView{
                    id:lyrics
                    objectName:"stageLyrics"
                    Layout.fillWidth:true;Layout.fillHeight:true
                    Layout.topMargin:ui.px(6)
                    visible:stage.hasWords
                    clip:true;model:visible?stage.lines:[]
                    currentIndex:stage.line
                    highlightMoveDuration:300
                    highlightMoveVelocity:-1
                    preferredHighlightBegin:height*.28
                    preferredHighlightEnd:height*.55
                    highlightRangeMode:ListView.ApplyRange
                    boundsBehavior:Flickable.StopAtBounds
                    ScrollBar.vertical:ScrollBar{}
                    delegate:Txt{
                        id:lyric
                        required property var modelData
                        required property int index
                        width:lyrics.width-ui.px(18)
                        wrapMode:Text.Wrap;elide:Text.ElideNone
                        topPadding:ui.px(7);bottomPadding:ui.px(7)
                        text:modelData.text||"♪"
                        color:ListView.isCurrentItem?ui.ink:stage.cues.length?ui.muted:ui.soft
                        font.weight:ListView.isCurrentItem?Font.Bold:Font.Medium
                        font.pixelSize:ui.px(stage.small?20:26)
                        Behavior on color{ColorAnimation{duration:ui.ms(210)}}
                        TapHandler{enabled:lyric.modelData.ms>=0;onTapped:player.seekTrack(stage.track,lyric.modelData.ms/(1000*stage.track.duration))}
                        HoverHandler{enabled:lyric.modelData.ms>=0;cursorShape:Qt.PointingHandCursor}
                    }
                }
                Item{
                    id:bars
                    visible:win.visualizer
                    Layout.fillWidth:true
                    Layout.topMargin:ui.px(stage.hasWords?1:18)
                    Layout.preferredHeight:stage.hasWords?ui.px(45):Math.min(canvas.height*.20,ui.px(112))
                    readonly property var values:backend.spectrum.levels
                    Repeater{
                        model:bars.visible?40:0
                        delegate:Rectangle{
                            required property int index
                            readonly property real step:bars.width/40
                            readonly property real level:player.playing?(bars.values[index]||0):0
                            width:Math.max(2,step*.58)
                            x:step*index
                            anchors.verticalCenter:parent.verticalCenter
                            radius:width/2
                            height:Math.max(width*.65,bars.height*level)
                            color:ui.mix(ui.active,ui.pink,index/45)
                            opacity:player.playing ? .92 : .48
                            Behavior on height{NumberAnimation{duration:ui.ms(115);easing.type:Easing.OutCubic}}
                        }
                    }
                }
                Item{Layout.fillHeight:true;Layout.maximumHeight:stage.hasWords?ui.px(16):100000}
            }
        }
        RowLayout{
            Layout.fillWidth:true;Layout.maximumWidth:ui.px(1390);Layout.alignment:Qt.AlignHCenter
            spacing:ui.px(19)
            LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
            PlaybackTime{color:ui.soft;text:ui.time(player.position);widthSample:totalTime.text}
            Wave{
                objectName:"stageWave";Layout.fillWidth:true;implicitHeight:ui.px(stage.small?44:60)
                samples:stage.track?stage.track.wave:"";progress:player.fraction
                resting:ui.alpha(ui.ink,.29)
                onSeek:at=>player.seekTrack(stage.track,at)
                ToolTip.visible:hoverAt>=0
                ToolTip.text:ui.time(hoverAt*(stage.track?.duration||0))
            }
            PlaybackTime{id:totalTime;color:ui.soft;text:ui.time(Math.round(stage.track?.duration||0))}
        }
        Item{
            Layout.fillWidth:true;Layout.maximumWidth:ui.px(1390);Layout.alignment:Qt.AlignHCenter
            implicitHeight:ui.px(stage.small?57:72)
            RowLayout{
                anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter
                Btn{
                    objectName:"stageFavorite";symbol:"heart";solid:!!stage.meta?.favorite;iconSize:ui.px(22);ink:solid?ui.pink:ui.soft
                    hint:qsTr("Toggle favorite");onClicked:win.favorite(stage.track)
                }
                Stars{visible:!stage.small;value:stage.meta?.rating||0;onRated:n=>win.mark([stage.track.id],{rating:n})}
            }
            RowLayout{
                anchors.centerIn:parent;spacing:ui.px(stage.small?12:24)
                LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
                Btn{
                    symbol:"shuffle";active:player.shuffle;hint:qsTr("Shuffle")
                    iconSize:ui.px(21);onClicked:player.shuffle=!player.shuffle
                }
                Btn{symbol:"skip-back";solid:true;hint:qsTr("Previous track");iconSize:ui.px(28);onClicked:player.skip(-1,false)}
                Btn{
                    objectName:"stagePlay";symbol:player.playing?"pause":"play";solid:true;iconSize:ui.px(stage.small?26:32)
                    implicitHeight:ui.px(stage.small?57:72);fill:ui.ink;ink:ui.base;corners:width/2
                    hint:player.playing?qsTr("Pause"):qsTr("Play")
                    onClicked:player.toggleCurrent()
                }
                Btn{objectName:"stageNext";symbol:"skip-forward";solid:true;hint:qsTr("Next track");iconSize:ui.px(28);onClicked:player.skip(1,false)}
                Btn{
                    symbol:player.repeatMode===2?"repeat-1":"repeat";active:!!player.repeatMode
                    hint:[qsTr("Repeat off"),qsTr("Repeat all"),qsTr("Repeat one")][player.repeatMode]
                    iconSize:ui.px(21);onClicked:player.repeatMode=(player.repeatMode+1)%3
                }
            }
            RowLayout{
                anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
                Btn{symbol:player.volume?"volume-2":"volume-x";hint:player.volume?qsTr("Mute"):qsTr("Unmute");onClicked:player.mute()}
                VolumeControl{visible:stage.width>ui.px(685);implicitWidth:ui.px(stage.small?74:115);value:player.volume;onMoved:player.volume=value}
            }
        }
    }
    function rtlOffset(left,w){return win.rtl?canvas.width-left-w:left}
    Shortcut{sequence:"Escape";enabled:stage.shortcuts;onActivated:win.leaveStage()}
    Shortcut{sequence:"Space";enabled:stage.shortcuts;onActivated:player.toggleCurrent()}
    Shortcut{sequence:"Left";enabled:stage.shortcuts;onActivated:player.jump(-10)}
    Shortcut{sequence:"Right";enabled:stage.shortcuts;onActivated:player.jump(10)}
    Shortcut{sequence:"Ctrl+Right";enabled:stage.shortcuts;onActivated:player.skip(1,false)}
    Shortcut{sequence:"Ctrl+Left";enabled:stage.shortcuts;onActivated:player.skip(-1,false)}
    Shortcut{sequence:"Ctrl+Shift+L";enabled:stage.shortcuts;onActivated:timingDialog.show(stage.track)}
}
