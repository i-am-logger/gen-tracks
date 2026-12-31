pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// An in-app monitor only. An Icecast-only session runs no video renderer.
Rectangle {
    id:monitor
    objectName:"broadcastAudioOnly"
    required property var desk
    readonly property bool animate:visible&&win.motion&&player.playing
    readonly property var levels:animate?backend.spectrum.levels:[]
    readonly property int margin:Math.round(Math.min(width*.065,height*.10))
    color:"#10121b"
    Image {
        anchors.fill:parent
        source:player.current?"image://cover/"+art.cover+"/wash"+art.filePart:""
        smooth:true
        opacity:.63
    }
    Rectangle {
        anchors.fill:parent
        gradient:Gradient {
            GradientStop {position:0;color:"#2406060b"}
            GradientStop {position:1;color:"#ad070711"}
        }
        border.color:"#27ffffff"
    }
    ColumnLayout {
        anchors.fill:parent;anchors.margins:monitor.margin
        spacing:ui.px(12)
        RowLayout {
            Layout.fillWidth:true;spacing:ui.px(9)
            Glyph {name:"radio";edge:ui.px(22);tint:"#f5bd92"}
            Txt {
                Layout.fillWidth:true;text:monitor.desk.stationName;color:"white"
                font.pixelSize:ui.px(18);font.weight:Font.Bold
            }
            Tagline {text:qsTr("Audio only");color:"#dadbe5"}
        }
        Item {Layout.fillHeight:true}
        RowLayout {
            Layout.fillWidth:true;spacing:monitor.margin*.73
            Cover {
                id:art
                meta:player.current?.meta||null
                edge:Math.round(Math.min(monitor.width*.29,monitor.height*.43))
                rounding:ui.px(10)
            }
            ColumnLayout {
                Layout.fillWidth:true;spacing:ui.px(8)
                Tagline {
                    Layout.fillWidth:true
                    text:player.playing?qsTr("Now playing").toUpperCase():qsTr("Paused").toUpperCase()
                    color:"#f5bd92";font.letterSpacing:1.2
                }
                Txt {
                    Layout.fillWidth:true
                    text:player.current?.meta?.title||qsTr("Nothing playing")
                    color:"white";font.pixelSize:Math.round(Math.min(ui.px(42),monitor.width*.054))
                    font.weight:Font.Bold;font.letterSpacing:-.9
                    wrapMode:Text.Wrap;maximumLineCount:2
                }
                Txt {
                    Layout.fillWidth:true
                    text:[player.current?.meta?.artist,player.current?.meta?.genre].filter(Boolean).join("   ·   ")
                    color:"#dbdce5";font.pixelSize:ui.px(16)
                }
            }
        }
        Item {Layout.fillHeight:true}
        RowLayout {
            Layout.fillWidth:true;spacing:monitor.margin*.7
            DeckMeter {
                Layout.fillWidth:true;Layout.preferredHeight:monitor.height*.13
                columns:40;tint:"#f5bd92";face:monitor
            }
            Tagline {
                text:"MP3   ·   192 kbps"
                color:"#dadbe5"
                font.family:"Adwaita Mono"
            }
        }
    }
}
