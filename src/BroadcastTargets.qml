pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id:panel
    required property var desk
    readonly property var air:desk.air
    readonly property int inset:ui.px(win.compactHeight?12:16)
    readonly property var listChoices:[{key:0,label:qsTr("All tracks"),icon:"library"}]
        .concat(win.playlists.map(p=>({key:p.id,label:p.name,icon:p.mix?"disc-3":"list-music"})))
    spacing:ui.px(win.compactHeight?10:15)

    function sent(n) {
        if(n<1000000)return qsTr("%1 KB").arg(Math.ceil(n/1000).toLocaleString(Qt.locale(),"f",0))
        if(n<1000000000)return qsTr("%1 MB").arg(Number(n/1000000).toLocaleString(Qt.locale(),"f",1))
        return ui.modelSize(n)
    }

    component Card:Rectangle {
        default property alias rows:body.data
        Layout.fillWidth:true
        implicitHeight:body.implicitHeight+2*panel.inset
        color:ui.raised;border.color:ui.line;radius:ui.panel
        ColumnLayout {
            id:body
            anchors.fill:parent;anchors.margins:panel.inset
            spacing:ui.px(win.compactHeight?8:11)
        }
    }
    component Heading:Txt {
        Layout.fillWidth:true
        font.pixelSize:ui.px(17)
        font.weight:Font.Bold
    }
    component Level:Rectangle {
        required property real signalLevel
        Layout.fillWidth:true
        implicitHeight:ui.px(5)
        radius:height/2;color:ui.line
        Rectangle {
            height:parent.height;radius:height/2
            width:parent.width*Math.max(0,Math.min(1,1+Math.log10(Math.max(.001,parent.signalLevel))/2.4))
            color:parent.signalLevel>.97?ui.danger:parent.signalLevel>.82?ui.orange:ui.green
            Behavior on width{NumberAnimation{duration:ui.ms(75)}}
        }
    }
    Card {
        RowLayout {
            Layout.fillWidth:true
            Heading {text:qsTr("Destinations")}
            Tagline {
                color:panel.desk.enabledChannels.length?ui.active:ui.muted
                text:panel.air.active?panel.air.liveCount+" / "+panel.desk.enabledChannels.length:
                     panel.desk.enabledChannels.length+" / 3"
            }
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            color:ui.muted;font.pixelSize:ui.px(13)
            text:panel.air.loading?qsTr("Checking keyring…"):panel.air.active?
                qsTr("Live indicates a connection to the server. Check your event for public visibility."):
                panel.desk.enabledChannels.length>1?qsTr("Simulcast to all selected services."):
                qsTr("Select one service or stream to several at once.")
        }
        Repeater {
            model:panel.desk.channels
            delegate:ColumnLayout {
                id:row
                required property var modelData
                readonly property var channel:modelData
                readonly property string service:channel.service
                readonly property string label:panel.desk.serviceName(service)
                readonly property bool busy:panel.air.loading||channel.busy
                readonly property bool streaming:panel.air.active&&channel.selected
                readonly property bool retryable:channel.state==="failed"||channel.state==="reconnecting"
                readonly property bool sending:channel.state==="live"
                readonly property string status:!channel.configured?
                    (service==="icecast"?qsTr("Audio only"):qsTr("Video + audio")):
                    sending?qsTr("Live")+"  ·  "+panel.sent(channel.bytes):
                    channel.state==="connecting"?qsTr("Connecting"):channel.state==="reconnecting"?qsTr("Retry %1/3").arg(channel.retries):
                    channel.state==="failed"?qsTr("Disconnected"):channel.selected?qsTr("Ready"):qsTr("Off")
                Layout.fillWidth:true
                spacing:ui.px(9)
                Divider {Layout.fillWidth:true}
                RowLayout {
                    Layout.fillWidth:true
                    spacing:ui.px(10)
                    Rectangle {
                        implicitWidth:ui.px(35);implicitHeight:width;radius:ui.px(10)
                        color:row.service==="icecast"?ui.alpha(ui.blue,.13):row.service==="youtube"?"#f71839":"#090a0d"
                        border.color:row.service==="x"?"#38ffffff":"transparent"
                        Glyph {
                            anchors.centerIn:parent
                            visible:row.service!=="x"
                            name:row.service==="icecast"?"radio":"play"
                            edge:ui.px(row.service==="icecast"?20:17)
                            solid:row.service==="youtube";tint:row.service==="icecast"?ui.blue:"white"
                        }
                        Txt {
                            anchors.centerIn:parent
                            visible:row.service==="x";text:"𝕏";color:"#ffffff"
                            font.pixelSize:ui.px(20);font.weight:Font.Medium
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:ui.px(2)
                        Txt {
                            Layout.fillWidth:true;font.weight:Font.DemiBold
                            horizontalAlignment:Text.AlignLeft;text:row.label
                        }
                        Txt {
                            Layout.fillWidth:true
                            text:row.status;font.pixelSize:ui.sm
                            color:row.sending?ui.green:row.retryable?ui.orange:row.channel.selected?ui.active:ui.muted
                        }
                    }
                    Btn {
                        visible:!panel.air.active
                        objectName:"broadcastSetup"+row.service
                        text:row.channel.configured?"":qsTr("Set up")
                        symbol:row.channel.configured?"settings-2":""
                        kind:row.channel.configured?"plain":"outline"
                        hint:qsTr("Set up %1").arg(row.label)
                        enabled:!row.busy
                        textSize:ui.px(13)
                        implicitHeight:ui.px(32)
                        onClicked:panel.desk.setup(row.channel)
                    }
                    Flip {
                        visible:!panel.air.active&&row.channel.configured
                        objectName:"broadcastEnable"+row.service
                        Accessible.name:row.label
                        enabled:!row.busy
                        on:row.channel.selected
                        onToggledTo:value=>row.channel.selected=value
                    }
                    Btn {
                        visible:row.streaming&&row.retryable
                        symbol:"refresh-cw";hint:qsTr("Retry")
                        onClicked:row.channel.retry()
                    }
                    Btn {
                        visible:row.streaming
                        objectName:"broadcastStop"+row.service
                        symbol:"square";hint:qsTr("Stop %1").arg(row.label)
                        kind:"danger";implicitHeight:ui.px(32)
                        onClicked:row.channel.disconnectStream()
                    }
                }
                Txt {
                    Layout.fillWidth:true;wrapMode:Text.Wrap
                    visible:row.retryable&&!!text
                    text:row.channel.error
                    color:ui.orange;font.pixelSize:ui.sm
                }
            }
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            color:ui.orange;font.pixelSize:ui.sm
            visible:!!text
            text:panel.air.error||(!player.hasSong?qsTr("Play or import a track before going live."):
                panel.desk.sendsVideo&&!panel.desk.feed.ready?qsTr("Set up a video source to go live."):"")
        }
        Txt {
            visible:panel.air.active&&panel.air.drops>0
            color:ui.orange;font.pixelSize:ui.sm
            text:qsTr("Dropped frames: %1").arg(panel.air.drops)
        }
    }
    Card {
        RowLayout {
            Layout.fillWidth:true
            Heading {text:qsTr("Program audio")}
            Glyph {name:"audio-lines";tint:player.playing?ui.active:ui.muted;edge:ui.px(19)}
        }
        RowLayout {
            Layout.fillWidth:true
            spacing:ui.px(10)
            Cover { meta:player.current?.meta||null;edge:ui.px(42);rounding:ui.radius }
            ColumnLayout {
                Layout.fillWidth:true;spacing:ui.px(2)
                Txt {
                    Layout.fillWidth:true;font.weight:Font.DemiBold
                    text:player.current?.meta?.title||qsTr("Nothing playing")
                }
                Txt {
                    Layout.fillWidth:true
                    text:player.current?.meta?.artist||player.current?.meta?.genre||qsTr("Main player")
                    color:ui.muted;font.pixelSize:ui.sm
                }
            }
            Btn {
                objectName:"broadcastPlay"
                symbol:player.playing?"pause":"play";solid:true
                enabled:player.hasSong
                hint:player.playing?qsTr("Pause"):qsTr("Play")
                ink:ui.active;fill:ui.selected;corners:height/2
                onClicked:player.toggleCurrent()
            }
        }
        ColumnLayout {
            Layout.fillWidth:true
            spacing:3
            visible:panel.air.active
            Level {signalLevel:panel.air.left}
            Level {signalLevel:panel.air.right}
        }
        Pick {
            objectName:"broadcastPlaylist"
            Layout.fillWidth:true
            menuWidth:ui.px(293)
            items:panel.listChoices
            value:player.sourcePlaylist||(!player.order.length?"":player.order.length===win.activeTracks.length?0:"")
            placeholder:qsTr("Current queue")
            hint:qsTr("Play a playlist")
            onSelected:id=>panel.desk.playList(id)
        }
        RowLayout {
            Layout.fillWidth:true
            spacing:ui.px(6)
            Btn {
                Layout.fillWidth:true
                objectName:"broadcastAutoDj"
                symbol:"auto-dj";kind:autoDj.active?"plain":"outline"
                active:autoDj.active
                text:autoDj.active?qsTr("Auto DJ · %1").arg(autoDj.preset.label):qsTr("Auto DJ")
                hint:qsTr("Mix songs during playback")
                onClicked:autoDjDialog.show()
            }
            Btn {
                visible:autoDj.active
                objectName:"broadcastMixNow"
                enabled:autoDj.canMix
                symbol:"blend";hint:qsTr("Mix now")
                onClicked:autoDj.mixNow()
            }
        }
        Txt {
            Layout.fillWidth:true
            visible:!!autoDj.next
            text:qsTr("Up next · %1").arg(autoDj.next?.meta.title||"")
            color:ui.muted;font.pixelSize:ui.sm
        }
        Flip {
            Layout.fillWidth:true
            objectName:"broadcastRepeat"
            text:qsTr("Loop queue on air")
            on:panel.air.active?player.repeatMode===1:panel.desk.loop
            onToggledTo:value=>{
                if(panel.air.active)player.repeatMode=value?1:0
                else panel.desk.loop=value
            }
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            color:ui.muted;font.pixelSize:ui.sm
            text:qsTr("Only Gen Tracks audio goes out. Speaker volume and mute are local.")
        }
    }
    Card {
        Heading {text:qsTr("Station name")}
        Field {
            Layout.fillWidth:true
            objectName:"broadcastName"
            symbol:"radio"
            maximumLength:80
            placeholderText:"Gen Tracks Radio"
            text:panel.desk.name
            enabled:!panel.air.active
            onTextEdited:panel.desk.name=text
        }
    }
}
