pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Item {
    id:deck
    required property DeckStyle skin
    property var track:player.current
    property bool preview:false
    readonly property bool animate:!preview&&visible&&player.playing&&win.motion
    readonly property real progress:preview?.42:Math.min(1,Math.max(0,player.fraction))
    readonly property var meta:track?.meta||null
    readonly property string title:meta?.title||(preview?qsTr("Track preview"):qsTr("Nothing playing"))
    readonly property string artist:[meta?.artist,meta?.genre||ui.model(track?.recipe?.model)].filter(Boolean).join("  ·  ")
    readonly property string elapsed:ui.time(preview?54:player.position)
    readonly property string duration:ui.time(Math.round(track?.duration||0))
    readonly property int gutter:ui.px(16)
    LayoutMirroring.enabled:false
    LayoutMirroring.childrenInherit:true
    clip:true

    component Title:Txt {
        objectName:deck.preview?"":"miniTitle"
        text:deck.title
        color:deck.skin.text
        font.weight:Font.Bold
        font.pixelSize:ui.px(23)
        font.letterSpacing:-.45
        horizontalAlignment:win.rtl?Text.AlignRight:Text.AlignLeft
    }
    component Artist:Txt {
        text:deck.artist
        color:deck.skin.soft
        font.pixelSize:ui.px(14)
        font.weight:Font.Medium
        horizontalAlignment:win.rtl?Text.AlignRight:Text.AlignLeft
    }
    component Timeline:RowLayout {
        spacing:ui.px(9)
        Txt{
            visible:!deck.skin.amp
            text:deck.elapsed;color:deck.skin.soft
            font.family:deck.skin.mono;font.pixelSize:ui.px(11)
        }
        Wave {
            objectName:deck.preview?"":"miniWave"
            Layout.fillWidth:true
            Layout.preferredWidth:1
            implicitHeight:ui.px(deck.skin.studio||deck.skin.orbit?32:24)
            pitch:deck.skin.studio?3:4
            samples:deck.track?.wave||""
            rail:deck.skin.amp||deck.skin.tape||deck.skin.vinyl
            progress:deck.progress;seekable:!deck.preview&&!!deck.track&&!win.modalOpen
            played:deck.skin.amp?"#ffbb59":deck.skin.accent
            resting:deck.skin.amp?"#171925":ui.mix(deck.skin.base,deck.skin.text,.3)
            onSeek:at=>player.seekTrack(deck.track,at)
        }
        Txt{
            text:deck.duration;color:deck.skin.soft
            font.family:deck.skin.mono;font.pixelSize:ui.px(11)
        }
    }
    component Stamp:Txt {
        text:[deck.meta?.bpm?deck.meta.bpm+" BPM":"",deck.meta?.key].filter(Boolean).join("  ·  ")
        color:deck.skin.accent
        font.pixelSize:ui.px(11);font.weight:Font.DemiBold
        font.family:deck.skin.mono
        font.capitalization:Font.AllUppercase
        font.letterSpacing:1
    }

    Loader {
        anchors.fill:parent
        sourceComponent:deck.skin.amp?ampFace:deck.skin.tape?tapeFace:deck.skin.vinyl?vinylFace:
            deck.skin.orbit?orbitFace:deck.skin.horizon?sunsetFace:studioFace
    }

    Component{
        id:studioFace
        Item {
            Rectangle{
                x:art.x-1;y:art.y-1;width:art.width+2;height:art.height+2
                radius:art.rounding+1;color:ui.alpha(deck.skin.text,.17)
            }
            Cover{
                id:art
                x:deck.gutter;anchors.verticalCenter:parent.verticalCenter
                edge:ui.px(124);meta:deck.meta
                rounding:Math.min(ui.panel,ui.px(15))
            }
            ColumnLayout{
                anchors.left:art.right;anchors.leftMargin:ui.px(19)
                anchors.right:parent.right;anchors.rightMargin:deck.gutter
                anchors.verticalCenter:parent.verticalCenter;spacing:ui.px(3)
                RowLayout {
                    Layout.fillWidth:true;spacing:ui.px(9)
                    Stamp{
                        Layout.fillWidth:true
                        text:[deck.meta?.genre||ui.model(deck.track?.recipe?.model),
                            deck.meta?.bpm?deck.meta.bpm+" BPM":""].filter(Boolean).join("  ·  ")
                    }
                    DeckMeter{
                        face:deck;columns:11;mirror:true
                        implicitWidth:ui.px(41);implicitHeight:ui.px(19)
                    }
                }
                Title{Layout.fillWidth:true;font.pixelSize:ui.px(22)}
                Artist{
                    Layout.fillWidth:true
                    text:[deck.meta?.artist,deck.meta?.album].filter(Boolean).join("  ·  ")||ui.model(deck.track?.recipe?.model)
                }
                Timeline {Layout.fillWidth:true;Layout.topMargin:ui.px(7)}
            }
        }
    }
    Component{
        id:ampFace
        Item{
            Rectangle{
                anchors.fill:parent;anchors.leftMargin:ui.px(9);anchors.rightMargin:ui.px(9)
                anchors.bottomMargin:ui.px(32);anchors.topMargin:ui.px(3)
                color:"#888b9d";border.color:"#1b1c27";border.width:2
                Rectangle{
                    anchors.fill:parent;anchors.margins:3;color:"#080f0e"
                    RowLayout{
                        anchors.fill:parent;anchors.margins:ui.px(9)
                        spacing:ui.px(13)
                        ColumnLayout {
                            Layout.fillHeight:true;spacing:ui.px(6);Layout.preferredWidth:ui.px(120)
                            DeckDigits {
                                Layout.fillWidth:true;implicitHeight:ui.px(37)
                                text:deck.elapsed.padStart(5,"0");tint:deck.skin.accent
                            }
                            DeckMeter{face:deck;leds:true;columns:24;Layout.fillHeight:true;Layout.fillWidth:true}
                        }
                        Rectangle{Layout.fillHeight:true;implicitWidth:2;color:"#314134"}
                        ColumnLayout{
                            Layout.fillWidth:true;spacing:ui.px(5)
                            Title{
                                Layout.fillWidth:true;color:deck.skin.accent
                                font.family:deck.skin.mono;font.pixelSize:ui.px(18)
                                font.capitalization:Font.AllUppercase;font.letterSpacing:.1
                            }
                            Artist{
                                color:"#8cca78";Layout.fillWidth:true
                                font.family:deck.skin.mono;font.pixelSize:ui.px(12)
                            }
                            Rectangle{Layout.fillWidth:true;implicitHeight:1;color:"#344731";Layout.topMargin:ui.px(3)}
                            RowLayout{
                                Layout.fillWidth:true;spacing:ui.px(10)
                                Rectangle {
                                    implicitWidth:ui.px(6);implicitHeight:implicitWidth;color:player.playing?"#8dff55":"#ffab49"
                                }
                                Txt{
                                    Layout.fillWidth:true;color:"#cddbb8"
                                    text:[(deck.track?.format||"").toUpperCase(),deck.track?.sample_rate?
                                        Number(deck.track.sample_rate/1000).toLocaleString(Qt.locale(),"f",deck.track.sample_rate%1000?1:0)+" kHz":"",
                                        deck.meta?.bpm?deck.meta.bpm+" BPM":""].filter(Boolean).join("  ")
                                    font.family:deck.skin.mono;font.pixelSize:ui.px(11)
                                }
                                Glyph{name:"headphones";tint:"#92fa56";edge:ui.px(15)}
                            }
                        }
                    }
                }
            }
            Timeline{
                anchors.bottom:parent.bottom;anchors.bottomMargin:ui.px(3)
                anchors.left:parent.left;anchors.right:parent.right;anchors.leftMargin:ui.px(12);anchors.rightMargin:ui.px(12)
            }
        }
    }
    Component{
        id:tapeFace
        Item {
            DeckCassette{
                id:tape
                x:deck.gutter;y:ui.px(9)
                width:ui.px(159);height:ui.px(102)
                progress:deck.progress;running:deck.animate
            }
            ColumnLayout{
                anchors.left:tape.right;anchors.leftMargin:ui.px(19)
                anchors.right:parent.right;anchors.rightMargin:deck.gutter
                anchors.verticalCenter:tape.verticalCenter;spacing:ui.px(4)
                RowLayout{
                    spacing:0
                    Repeater{
                        model:["#ce4727","#e88125","#ecb337"]
                        delegate:Rectangle{
                            required property string modelData
                            implicitWidth:ui.px(18);implicitHeight:ui.px(6);color:modelData
                        }
                    }
                    Stamp{Layout.leftMargin:ui.px(9);Layout.fillWidth:true}
                }
                Title{Layout.fillWidth:true;font.pixelSize:ui.px(23);font.italic:true;font.weight:Font.Black}
                Artist{Layout.fillWidth:true;font.pixelSize:ui.px(13)}
            }
            Timeline{
                anchors.bottom:parent.bottom;anchors.bottomMargin:ui.px(5)
                anchors.left:parent.left;anchors.right:parent.right;anchors.leftMargin:deck.gutter;anchors.rightMargin:deck.gutter
            }
        }
    }
    Component{
        id:vinylFace
        Item{
            DeckRecord {
                id:lp
                width:ui.px(135);height:width;x:ui.px(20);anchors.verticalCenter:parent.verticalCenter
                meta:deck.meta;progress:deck.progress;running:deck.animate
            }
            ColumnLayout{
                anchors.left:lp.right;anchors.leftMargin:ui.px(48)
                anchors.right:parent.right;anchors.rightMargin:ui.px(20)
                anchors.verticalCenter:parent.verticalCenter;spacing:ui.px(4)
                Stamp{
                    Layout.fillWidth:true
                    text:deck.meta?.album||deck.meta?.genre||ui.model(deck.track?.recipe?.model)
                }
                Title{
                    Layout.fillWidth:true
                    font.family:"serif";font.weight:Font.DemiBold;font.pixelSize:ui.px(26)
                    font.letterSpacing:-.65
                }
                Artist{Layout.fillWidth:true;text:deck.meta?.artist||ui.model(deck.track?.recipe?.model)}
                Timeline{Layout.fillWidth:true;Layout.topMargin:ui.px(6)}
            }
        }
    }
    Component{
        id:orbitFace
        Item {
            Canvas{
                anchors.fill:parent
                onPaint:{
                    const c=getContext("2d")
                    c.reset()
                    const g=c.createRadialGradient(width*.2,height*.5,0,width*.2,height*.5,height*.76)
                    g.addColorStop(0,"#5059d5fb");g.addColorStop(1,"#0007161e")
                    c.fillStyle=g;c.fillRect(0,0,width,height)
                    c.fillStyle="#373fdfde"
                    for(let y=6;y<height;y+=12)
                        for(let x=7;x<width;x+=12)c.fillRect(x,y,1,1)
                }
            }
            Item{
                id:rings
                x:ui.px(10);width:parent.height;height:width
                DeckMeter{anchors.fill:parent;face:deck;columns:86;circular:true}
                Rectangle {
                    anchors.centerIn:parent
                    width:parent.width*.506;height:width;radius:width/2
                    color:"transparent";border.color:"#61d2e5";border.width:1
                    Rectangle{width:ui.px(5);height:width;radius:width/2;anchors.horizontalCenter:parent.horizontalCenter;y:-height*.5;color:"white"}
                    RotationAnimator on rotation{from:0;to:360;duration:7600;loops:Animation.Infinite;running:deck.animate}
                }
                Cover{anchors.centerIn:parent;edge:Math.round(rings.width*.46);meta:deck.meta;rounding:edge/2}
            }
            ColumnLayout{
                anchors.left:rings.right;anchors.leftMargin:ui.px(4)
                anchors.right:parent.right;anchors.rightMargin:ui.px(20)
                anchors.verticalCenter:parent.verticalCenter;spacing:ui.px(5)
                Stamp{Layout.fillWidth:true;text:deck.meta?.genre||ui.model(deck.track?.recipe?.model)}
                Title{Layout.fillWidth:true;font.letterSpacing:.5;font.pixelSize:ui.px(20);font.capitalization:Font.AllUppercase}
                Artist{
                    Layout.fillWidth:true;font.family:deck.skin.mono;font.pixelSize:ui.px(12)
                    text:[deck.meta?.artist,deck.meta?.bpm?deck.meta.bpm+" BPM":"",deck.meta?.key].filter(Boolean).join("   /   ")
                }
                Timeline{Layout.fillWidth:true;Layout.topMargin:ui.px(4)}
            }
        }
    }
    Component{
        id:sunsetFace
        Item{
            DeckSky{anchors.fill:parent}
            ColumnLayout{
                x:ui.px(19);y:ui.px(13);width:parent.width*.58;spacing:ui.px(4)
                DeckMeter{face:deck;implicitWidth:ui.px(81);implicitHeight:ui.px(19);columns:19;tint:"#ffb16d"}
                Title{
                    Layout.fillWidth:true;font.italic:true;font.weight:Font.Black;font.pixelSize:ui.px(24)
                    font.capitalization:Font.AllUppercase
                    style:Text.Raised;styleColor:"#cc3db1"
                }
                Artist{Layout.fillWidth:true;font.pixelSize:ui.px(13)}
            }
            Timeline{
                width:parent.width*.56;x:ui.px(19);anchors.bottom:parent.bottom;anchors.bottomMargin:ui.px(8)
            }
        }
    }
}
