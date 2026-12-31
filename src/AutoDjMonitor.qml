pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Rectangle {
    id:meter
    required property var controller
    required property var leftTrack
    required property var rightTrack
    required property bool onDeck
    readonly property bool live:onDeck&&meter.controller.live
    readonly property var info:live?meter.controller.status:({})
    readonly property real span:info.span||Math.min(meter.controller.values.fade,
        leftTrack?leftTrack.duration/3:32,rightTrack?rightTrack.duration/3:32)
    readonly property color leftColor:"#72e5cb"
    readonly property color rightColor:"#ffac85"
    implicitHeight:ui.px(win.compactHeight?112:158)
    radius:Math.max(ui.panel,ui.px(9))
    gradient:Gradient {
        orientation:Gradient.Horizontal
        GradientStop{position:0;color:win.rtl?"#32232b":"#152a30"}
        GradientStop{position:.5;color:"#12141f"}
        GradientStop{position:1;color:win.rtl?"#152a30":"#32232b"}
    }
    border.color:"#23ffffff"
    component Deck: RowLayout {
        id:side
        required property bool incoming
        readonly property var track:incoming?meter.rightTrack:meter.leftTrack
        readonly property var meta:track?.meta
        readonly property color tone:incoming?meter.rightColor:meter.leftColor
        readonly property real tempo:(incoming?meter.info.nextBpm:meter.info.bpm)||meta?.bpm||0
        readonly property string keyName:(incoming?meter.info.nextKey:meter.info.key)||meta?.key||""
        readonly property real speed:incoming?(meter.info.nextSpeed||1):1
        readonly property int layers:(incoming?meter.info.nextLayers:meter.info.layers)||0
        Layout.fillWidth:true
        Layout.preferredWidth:1
        spacing:ui.px(win.compactHeight?7:11)
        Cover {edge:ui.px(win.compactHeight?42:59);rounding:ui.px(7);meta:side.meta||null;visible:!!side.track&&meter.width>=ui.px(470)}
        ColumnLayout {
            Layout.fillWidth:true
            spacing:ui.px(win.compactHeight?1:3)
            RowLayout {
                Layout.fillWidth:true
                spacing:ui.px(6)
                Txt {
                    Layout.fillWidth:true
                    color:side.tone;font.weight:Font.Bold;font.pixelSize:ui.px(11);font.letterSpacing:1
                    text:(side.incoming?(meter.info.fading?qsTr("Mixing in"):qsTr("Up next")):
                        meter.onDeck&&meter.controller.deck.playing?qsTr("Now playing"):meter.live?qsTr("Paused"):qsTr("First track")).toUpperCase()
                }
                Txt {
                    objectName:side.incoming?"autoDjNextLayers":"autoDjCurrentLayers"
                    visible:meter.live&&!!side.track&&!!meter.info.stems
                    text:side.layers===2?qsTr("Vocals + bass"):side.layers?qsTr("Vocals"):qsTr("Original")
                    color:side.layers?side.tone:"#acb2bc"
                    font.pixelSize:ui.px(11);font.weight:Font.Medium
                }
            }
            Txt {
                objectName:side.incoming?"autoDjNextTitle":"autoDjCurrentTitle"
                Layout.fillWidth:true
                font.pixelSize:ui.px(win.compactHeight?14:17);font.weight:Font.Bold;color:"white"
                text:side.meta?.title||(side.incoming?(meter.info.waiting?qsTr("Finding the next track…"):
                    meter.live?qsTr("End of queue"):qsTr("Add another song")):meter.controller.show?qsTr("Add tracks, playlists or speech"):qsTr("Choose a playlist"))
            }
            Txt {
                Layout.fillWidth:true
                color:"#c1c6d2";font.pixelSize:ui.sm
                text:[side.tempo?qsTr("%1 BPM").arg(Math.round(side.tempo)+(Math.abs(side.speed-1)>.001?
                    " → "+Math.round(side.tempo*side.speed):"")):"",side.keyName].filter(Boolean).join("   ·   ")||
                    side.meta?.artist||side.meta?.genre||""
            }
        }
    }
    ColumnLayout {
        anchors.fill:parent
        anchors.leftMargin:ui.px(win.compactHeight?10:16);anchors.rightMargin:anchors.leftMargin
        anchors.topMargin:ui.px(win.compactHeight?8:14);anchors.bottomMargin:ui.px(win.compactHeight?6:10)
        spacing:ui.px(win.compactHeight?4:7)
        RowLayout {
            Layout.fillWidth:true
            spacing:ui.px(12)
            Deck{incoming:false}
            Rectangle{
                implicitWidth:ui.px(32);implicitHeight:width;radius:width/2
                color:"#14ffffff";border.color:"#2cffffff"
                Glyph{anchors.centerIn:parent;name:"blend";edge:ui.px(17);tint:meter.info.fading?meter.leftColor:"#dce2fb"}
            }
            Deck{incoming:true}
        }
        Item {
            id:display
            Layout.fillWidth:true;Layout.fillHeight:true
            LayoutMirroring.enabled:false
            LayoutMirroring.childrenInherit:true
            transform:Scale{origin.x:display.width/2;xScale:win.rtl?-1:1}
            Canvas {
                id:scope
                anchors.fill:parent
                readonly property string tail:meter.leftTrack?.wave||""
                readonly property string head:meter.rightTrack?.wave||""
                readonly property real fade:meter.span
                onTailChanged:requestPaint()
                onHeadChanged:requestPaint()
                onFadeChanged:requestPaint()
                onPaint:{
                    const p=getContext("2d")
                    const w=width,h=height
                    p.clearRect(0,0,w,h)
                    if(!w||!h)return
                    p.fillStyle="#09ffffff";p.fillRect(.375*w,0,.25*w,h)
                    function side(samples,seconds,right,tint){
                        const length=Math.round(w*.625)
                        const columns=Math.max(1,Math.floor(length/ui.px(4)))
                        const range=Math.min(1,scope.fade*2.5/Math.max(1,seconds))
                        for(let i=0;i<columns;++i){
                            const pos=(i+.5)/columns
                            const x=(right ? .375:0)*w+length*pos
                            const index=Math.min(samples.length-1,Math.floor(samples.length*(right?range*pos:1-range+range*pos)))
                            const value=samples?Math.max(.05,Math.min(1,(samples.charCodeAt(index)-48)/74)):0
                            const amount=Math.max(0,Math.min(1,((right?pos:1-pos)/.4)))
                            const size=Math.max(1.6,h*value*amount)
                            p.fillStyle=ui.alpha(tint,(value ? .88:.22)*amount)
                            p.beginPath()
                            p.roundedRect(x,(h-size)/2,Math.max(1.6,length/columns*.63),size,1,1)
                            p.fill()
                        }
                    }
                    side(tail,meter.leftTrack?.duration||1,false,meter.leftColor)
                    side(head,meter.rightTrack?.duration||1,true,meter.rightColor)
                    p.strokeStyle="#48ffffff";p.lineWidth=1
                    for(const pos of [.375,.625]){
                        p.beginPath();p.moveTo(pos*w,0);p.lineTo(pos*w,h);p.stroke()
                    }
                }
            }
            Rectangle {
                visible:!!meter.info.fading
                height:parent.height;width:2
                x:parent.width*(.375+meter.controller.progress*.25)
                color:"white"
            }
        }
        RowLayout {
            Layout.fillWidth:true
            spacing:ui.px(9)
            Txt {
                Layout.fillWidth:true
                Layout.preferredWidth:1
                font.pixelSize:ui.sm;color:meter.leftColor
                text:meter.info.sync?qsTr("Beat sync"):meter.live?
                     meter.info.waiting?qsTr("Analyzing…"):meter.info.next?qsTr("Crossfade"):qsTr("End of queue"):qsTr("Transition preview")
            }
            Txt {
                color:"white";font.weight:Font.DemiBold
                text:meter.live&&!meter.info.next?"":meter.info.fading?qsTr("Mixing · %1%").arg(Math.round(meter.controller.progress*100)):
                    qsTr("%1 s crossfade").arg(Number(meter.span.toFixed(1)))
            }
            Txt {
                Layout.fillWidth:true
                Layout.preferredWidth:1
                font.pixelSize:ui.sm;horizontalAlignment:Text.AlignRight;color:meter.rightColor
                text:meter.live&&meter.info.start&&!meter.info.fading?
                    qsTr("In %1").arg(ui.time(Math.max(0,(meter.info.start-meter.controller.deck.position)/(meter.info.speed||1)))):
                    meter.controller.preset.label
            }
        }
    }
}
