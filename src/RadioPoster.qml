pragma ComponentBehavior: Bound
import QtQuick

// Design at 1280 × 720. The gallery uses the same art direction with a
// stationary signal, so browsing themes doesn't start more visualizers.
Item {
    id:poster
    required property var desk
    required property string styleId
    property bool preview:false
    readonly property bool sleeve:styleId==="sleeve"
    readonly property bool dusk:styleId==="dusk"
    readonly property bool pulse:styleId==="pulse"
    readonly property bool animate:!preview&&desk.animate
    readonly property var levels:animate?desk.air.spectrum.levels:[]
    readonly property color ink:sleeve?"#232120":"#ffffff"
    readonly property color accent:sleeve?"#e74d22":dusk?"#ffc381":"#c3ff68"
    readonly property var meta:desk.programMeta
    readonly property string title:desk.programTitle
    readonly property string detail:desk.programDetail
    LayoutMirroring.enabled:false
    LayoutMirroring.childrenInherit:true
    FontLoader { id:book;source:"qrc:/fonts/InstrumentSerif-Regular.ttf" }
    FontLoader { id:racer;source:"qrc:/fonts/ChakraPetch-BoldItalic.ttf" }
    Item {
        anchors.centerIn:parent
        width:1280;height:720
        scale:Math.min(poster.width/width,poster.height/height)
        Image {
            anchors.fill:parent
            source:"image://radio/"+poster.styleId
            sourceSize.width:poster.preview?400:1920
            smooth:true
        }
        Row {
            x:63;y:45;height:47;spacing:5
            Repeater {
                model:[15,29,43,29,15]
                delegate:Rectangle {
                    required property int modelData
                    width:7;height:modelData;radius:4
                    color:poster.accent
                    anchors.verticalCenter:parent.verticalCenter
                }
            }
            Item {width:13;height:1}
            Txt {
                width:1000;anchors.verticalCenter:parent.verticalCenter
                text:poster.desk.stationName
                color:poster.ink;font.weight:Font.Bold;font.pixelSize:34;font.letterSpacing:-.6
            }
        }
        Rectangle {
            x:64;y:113;width:1152;height:2
            color:ui.alpha(poster.ink,poster.sleeve?.79:.32)
        }
        Item {
            x:poster.sleeve?64:poster.dusk?69:60
            y:poster.sleeve?130:poster.dusk?178:515
            width:poster.sleeve?474:poster.dusk?132:146;height:width
            Cover { visible:!poster.desk.hasCover;edge:parent.width;meta:poster.meta;station:true;rounding:0 }
            Image {
                visible:poster.desk.hasCover
                anchors.fill:parent
                source:poster.desk.feed.cover
                sourceSize:Qt.size(poster.preview?192:800,poster.preview?192:800)
                fillMode:Image.PreserveAspectCrop
                autoTransform:true
            }
            Rectangle {anchors.fill:parent; color:"transparent";border.color:"#45ffffff";border.width:2}
            Rectangle {width:4;height:parent.height;x:9;visible:poster.sleeve;color:"#31000000"}
        }
        Row {
            x:60;y:160;spacing:7
            visible:poster.pulse
            Repeater {
                model:poster.pulse?40:0
                delegate:Item {
                    id:band
                    required property int index
                    readonly property real idle:.1+Math.abs(Math.sin(index*.32+.3)*Math.cos(index*.22))*.8
                    readonly property real level:poster.preview?idle:poster.animate?poster.levels[index]||0:idle*.23
                    width:22;height:310
                    Rectangle {
                        width:parent.width;radius:4
                        anchors.verticalCenter:parent.verticalCenter
                        height:Math.max(10,296*band.level)
                        color:Qt.hsla(.205+band.index*.006,.96,.64,1)
                        Behavior on height { NumberAnimation {duration:ui.ms(84);easing.type:Easing.OutCubic} }
                    }
                }
            }
        }
        Column {
            x:poster.sleeve?725:poster.dusk?64:237
            y:poster.sleeve?350-height/2:poster.dusk?351:588-height/2
            width:poster.sleeve?486:poster.dusk?726:820
            spacing:poster.pulse?8:15
            Txt {
                visible:poster.sleeve
                width:parent.width
                text:(poster.desk.inputsOnly?qsTr("On air"):qsTr("Now playing")).toUpperCase()
                color:poster.accent
                font.pixelSize:24;font.weight:Font.Bold;font.letterSpacing:3
            }
            Txt {
                width:parent.width
                text:poster.title
                color:poster.ink
                wrapMode:Text.Wrap
                maximumLineCount:poster.pulse?1:2
                font.family:poster.sleeve?book.name:poster.dusk?racer.name:ui.family
                font.weight:poster.sleeve?Font.Normal:Font.Bold
                font.pixelSize:poster.sleeve?100:poster.dusk?79:63
                fontSizeMode:Text.Fit;minimumPixelSize:poster.pulse?39:49
                font.letterSpacing:-1.5
                lineHeight:.98
            }
            Txt {
                visible:!!text;width:parent.width
                color:poster.sleeve?"#49453d":poster.accent
                text:poster.detail
                font.weight:Font.Medium;font.pixelSize:32
            }
        }
        DeckMeter {
            visible:!poster.pulse
            x:poster.sleeve?726:68
            y:poster.sleeve?531:592
            width:poster.sleeve?476:540;height:68
            tint:poster.accent;face:poster;columns:40
        }
        Rectangle {
            visible:poster.sleeve
            x:62;y:643;width:1152;height:3;color:"#d7cdb6"
            Rectangle {width:poster.desk.inputsOnly?0:parent.width*showQueue.fraction;height:3;color:poster.accent}
        }
        Txt {
            visible:!poster.sleeve
            anchors.right:parent.right;anchors.rightMargin:64
            y:poster.pulse?568:612
            text:ui.time(poster.preview?54:poster.desk.inputsOnly?poster.desk.air.elapsed:showQueue.position)
            font.family:"Adwaita Mono";font.pixelSize:33
            color:poster.accent
        }
    }
}
