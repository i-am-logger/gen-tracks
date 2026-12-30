pragma ComponentBehavior: Bound
import QtQuick

// This is the complete video signal. Studio controls, dialogs and notices
// live in another window and can never appear in a generated scene.
Rectangle {
    id:film
    required property var desk
    readonly property var meta:desk.programMeta
    readonly property bool radio:desk.feed.mode==="radio"
    readonly property bool poster:radio&&!!desk.skinSpec.poster
    readonly property bool artwork:desk.feed.mode==="cover"
    readonly property bool animate:desk.animate
    readonly property var levels:animate&&!poster&&(radio||desk.titles)?desk.air.spectrum.levels:[]
    readonly property string title:desk.programTitle
    readonly property string subtitle:desk.programDetail
    readonly property color accent:radio?desk.radioColors[1]:artwork?"#eff3ff":desk.scene.color
    color:"#090a11"
    LayoutMirroring.enabled:false
    LayoutMirroring.childrenInherit:true
    Loader {
        anchors.fill:parent
        active:film.poster
        sourceComponent:RadioPoster { desk:film.desk;styleId:film.desk.skin }
    }

    Loader {
        anchors.fill:parent
        active:!film.radio&&!film.artwork
        sourceComponent:PartyCanvas { scene:film.desk.scene;live:film.animate;analyzer:film.desk.air.spectrum }
    }
    Loader {
        anchors.fill:parent
        active:film.artwork
        sourceComponent:Item {
            Image {
                anchors.fill:parent
                autoTransform:true
                source:film.desk.feed.cover
                visible:film.desk.hasCover
                sourceSize.width:1920;sourceSize.height:1920
                fillMode:film.desk.fillCover?Image.PreserveAspectCrop:Image.PreserveAspectFit
                smooth:true
            }
            Cover {
                visible:!film.desk.hasCover
                meta:film.meta;station:true
                edge:Math.round(film.desk.fillCover?parent.width:parent.height)
                anchors.centerIn:parent
                rounding:0
            }
        }
    }
    Rectangle {
        anchors.fill:parent
        visible:!film.radio&&film.desk.titles
        gradient:Gradient {
            GradientStop{position:0;color:"#82000711"}
            GradientStop{position:.23;color:"#00000711"}
            GradientStop{position:.58;color:"#00000711"}
            GradientStop{position:1;color:"#ec04050c"}
        }
    }

    // Fixed design coordinates keep typography identical across preview,
    // 720p and 1080p. The video never follows the desktop text scale.
    Item {
        visible:!film.poster
        width:1280;height:720
        scale:film.width/width
        transformOrigin:Item.TopLeft
        Loader {
            anchors.fill:parent
            active:film.radio&&!film.poster
            sourceComponent:Rectangle {
                gradient:Gradient {
                    orientation:Gradient.Horizontal
                    GradientStop{position:0;color:film.desk.radioColors[0]}
                    GradientStop{position:.92;color:"#090a11"}
                }
                Repeater {
                    model:14
                    delegate:Rectangle {
                        required property int index
                        width:390+index*78;height:width
                        radius:width/2
                        x:384-width/2;y:387-height/2
                        border.color:ui.alpha(film.accent,.19-index*.009)
                        border.width:2
                        color:"transparent"
                    }
                }
                DeckFace {
                    x:68;y:140;width:644;height:486
                    spec:film.desk.skinSpec
                    program:film.desk
                }
                Column {
                    x:773;width:440
                    anchors.verticalCenter:parent.verticalCenter
                    spacing:21
                    Image {
                        visible:film.desk.hasCover
                        width:132;height:132
                        autoTransform:true
                        source:film.desk.feed.cover
                        sourceSize:Qt.size(384,384)
                        fillMode:Image.PreserveAspectCrop
                    }
                    Txt {
                        width:parent.width
                        text:(film.desk.inputsOnly?qsTr("On air"):qsTr("Now playing")).toUpperCase()
                        color:film.accent
                        font.pixelSize:21;font.weight:Font.Bold;font.letterSpacing:3
                    }
                    Txt {
                        text:film.title
                        width:parent.width
                        maximumLineCount:3;wrapMode:Text.Wrap
                        color:"white"
                        font.pixelSize:52;font.weight:Font.Bold;font.letterSpacing:-1.5
                    }
                    Txt {
                        visible:!!text;width:parent.width
                        text:film.subtitle;color:"#c6c9d6"
                        font.pixelSize:27
                    }
                    DeckMeter { face:film;tint:film.accent;width:350;height:55;columns:40 }
                }
            }
        }
        Item {
            visible:film.desk.titles||film.radio
            x:62;y:44;width:1156;height:46
            Row {
                spacing:5;height:parent.height
                Repeater {
                    model:[15,30,43,30,15]
                    delegate:Rectangle {
                        required property int modelData
                        width:6;height:modelData;radius:3
                        color:film.accent
                        anchors.verticalCenter:parent.verticalCenter
                    }
                }
            }
            Txt {
                x:77;width:parent.width-x
                anchors.verticalCenter:parent.verticalCenter
                text:film.desk.stationName
                font.pixelSize:30;font.weight:Font.DemiBold
                color:"#ffffff"
            }
        }
        Item {
            visible:film.desk.titles&&!film.radio
            x:62;y:550;width:1156;height:108
            Cover {
                visible:!film.artwork&&!film.desk.hasCover
                edge:108;meta:film.meta;station:true;rounding:12
            }
            Image {
                visible:!film.artwork&&film.desk.hasCover
                width:108;height:108
                autoTransform:true;sourceSize:Qt.size(256,256)
                source:visible?film.desk.feed.cover:""
                fillMode:Image.PreserveAspectCrop
            }
            Column {
                x:film.artwork?0:138
                anchors.verticalCenter:parent.verticalCenter
                width:parent.width-x-265
                spacing:5
                Txt {
                    text:film.title;width:parent.width;color:"#fff"
                    font.pixelSize:51;font.weight:Font.Bold;font.letterSpacing:-1.2
                }
                Txt {
                    visible:!!text;width:parent.width
                    text:film.subtitle;color:"#d9dce7"
                    font.pixelSize:28;font.weight:Font.Medium
                }
            }
            DeckMeter { x:935;y:28;width:221;height:64;face:film;columns:32;tint:film.accent }
        }
    }
}
