pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id:mixer
    required property var desk
    readonly property var air:desk.air
    readonly property var output:backend.equalizer
    property bool expanded:true
    readonly property bool signalWarning:air.streamMuted||air.silent
    readonly property string status:signalWarning?desk.warningText:
        air.overloaded?qsTr("Peak caught"):air.reduction>.15?qsTr("Limiting"):
        air.autoLevel?qsTr("Auto level"):air.locked?qsTr("Locked"):qsTr("Listeners")
    spacing:ui.px(8)

    // A default device switch can briefly report no outputs. Only alert
    // when monitoring stays unavailable, including on other pages.
    Timer {
        running:mixer.air.active&&!mixer.output.monitorAvailable
        interval:900
        onTriggered:win.notice(qsTr("Monitor unavailable. Your broadcast is still running."),qsTr("Audio settings"),()=>{
            win.go("broadcast")
            Qt.callLater(mixer.desk.showMixer)
            settings.open()
        })
    }

    RowLayout {
        Layout.fillWidth:true
        Layout.topMargin:-ui.px(5)
        spacing:ui.px(7)
        Btn {
            objectName:"programDetails"
            symbol:mixer.expanded?"chevron-down":win.rtl?"chevron-left":"chevron-right"
            text:qsTr("Program audio");ink:ui.ink;textSize:ui.px(16)
            iconSize:ui.px(15);implicitHeight:ui.px(28);pad:ui.px(2)
            hint:qsTr("Show or hide volume controls")
            onClicked:mixer.expanded=!mixer.expanded
        }
        Txt {
            Layout.fillWidth:true;Layout.minimumWidth:0
            text:mixer.expanded?"":mixer.signalWarning?mixer.desk.warningText:mixer.desk.db(mixer.air.streamGain)
            horizontalAlignment:Text.AlignRight
            color:mixer.signalWarning?ui.orange:ui.green;font.pixelSize:ui.sm
        }
        Btn {
            objectName:"broadcastInputs"
            implicitHeight:ui.px(30)
            text:qsTr("Inputs")
            symbol:"mic"
            textSize:ui.px(13);pad:ui.px(9)
            active:mixer.desk.hasInputs
            kind:"outline"
            hint:qsTr("Mix music, microphone and desktop audio")
            onClicked:inputs.open()
        }
        Btn {
            objectName:"broadcastAudioSettings"
            implicitHeight:ui.px(30)
            symbol:"sliders-horizontal"
            hint:qsTr("Audio settings")
            onClicked:settings.open()
        }
    }

    component Fader:RowLayout {
        id:row
        required property bool stream
        readonly property bool locked:stream&&mixer.air.locked
        readonly property bool muted:stream?mixer.air.streamMuted:mixer.desk.monitorLevel===0
        readonly property color tone:stream?ui.green:ui.active
        readonly property string label:stream?qsTr("On air"):qsTr("Monitor")
        readonly property string volume:stream?mixer.desk.db(mixer.air.streamGain):
            Math.round(mixer.desk.monitorLevel*100).toLocaleString(Qt.locale(),"f",0)+"%"
        Layout.fillWidth:true
        spacing:ui.px(11)
        Btn {
            objectName:row.stream?"streamMute":"monitorMute"
            symbol:row.muted?"volume-x":"volume-2"
            hint:row.stream?(row.muted?qsTr("Unmute stream"):qsTr("Mute stream")):
                row.muted?qsTr("Unmute monitor"):qsTr("Mute monitor")
            enabled:!row.locked
            implicitHeight:ui.px(36)
            corners:height/2
            ink:row.muted?(row.stream?ui.orange:ui.soft):row.tone
            fill:ui.alpha(ink,.12)
            opacity:enabled||row.muted?1:.66
            onClicked:if(row.stream)mixer.air.streamMuted=!row.muted;else mixer.desk.muteMonitor()
        }
        ColumnLayout {
            Layout.fillWidth:true
            spacing:0
            RowLayout {
                Layout.fillWidth:true
                spacing:ui.px(5)
                Txt {
                    text:row.label;font.weight:Font.DemiBold
                    Layout.maximumWidth:ui.px(96)
                }
                Btn {
                    visible:row.stream
                    objectName:"streamLock"
                    symbol:row.locked?"lock-keyhole":"lock-open"
                    iconSize:ui.px(14)
                    pad:ui.px(6)
                    implicitHeight:ui.px(23)
                    ink:row.locked?ui.green:ui.soft
                    fill:ui.alpha(ink,.1)
                    hint:row.locked?qsTr("Unlock stream volume"):qsTr("Lock stream volume")
                    onClicked:mixer.air.locked=!mixer.air.locked
                }
                Txt {
                    objectName:row.stream?"broadcastSignalStatus":""
                    Layout.fillWidth:true
                    Layout.minimumWidth:0
                    text:row.stream?mixer.status:mixer.output.monitorAvailable?"·  "+qsTr("Only you"):""
                    color:!row.stream?ui.muted:mixer.signalWarning?ui.orange:mixer.air.overloaded?ui.danger:
                        mixer.air.reduction>.15?ui.orange:mixer.air.autoLevel||row.locked?ui.green:ui.muted
                    font.pixelSize:ui.sm
                }
                Txt {
                    objectName:row.stream?"streamValue":"monitorValue"
                    text:!row.stream&&!mixer.output.monitorAvailable?qsTr("Unavailable"):row.volume
                    font.family:"Adwaita Mono";font.pixelSize:ui.px(13)
                    color:!row.stream&&!mixer.output.monitorAvailable?ui.orange:row.muted?ui.muted:row.tone
                }
            }
            BroadcastFader {
                objectName:row.stream?"streamGain":"monitorVolume"
                tone:row.tone
                muted:row.muted
                from:row.stream?-36:0
                to:row.stream?6:1
                stepSize:row.stream?.5:.01
                value:row.stream?mixer.air.streamGain:mixer.desk.monitorLevel
                enabled:!row.locked
                Accessible.name:row.stream?qsTr("Stream volume"):qsTr("Monitor volume")
                Accessible.description:row.volume
                onMoved:if(row.stream)mixer.air.streamGain=value;else mixer.desk.monitorLevel=value
            }
        }
    }
    Fader {stream:false;visible:mixer.expanded}
    Divider {Layout.fillWidth:true;visible:mixer.expanded}
    Fader {stream:true;visible:mixer.expanded}
    BroadcastMeter {air:mixer.air;Layout.fillWidth:true;visible:mixer.expanded||mixer.air.active}

    RowLayout {
        id:quick
        visible:mixer.desk.hasInputs||mixer.air.musicMuted
        Layout.fillWidth:true
        spacing:ui.px(6)
        component ChannelButton:Btn {
            required property var input
            required property color tint
            visible:input.enabled
            Layout.fillWidth:true
            implicitHeight:ui.px(32)
            pad:ui.px(9)
            textSize:ui.sm
            ink:input.muted?ui.muted:tint
            fill:ui.alpha(ink,.12)
            onClicked:input.muted=!input.muted
        }
        ChannelButton {
            objectName:"micMute"
            input:mixer.desk.mic;tint:ui.danger
            symbol:input.muted?"mic-off":"mic"
            text:qsTr("Mic")
            hint:(input.muted?qsTr("Unmute microphone"):qsTr("Mute microphone"))+"  ·  Ctrl+Shift+B"
        }
        ChannelButton {
            objectName:"desktopMute"
            input:mixer.desk.apps;tint:ui.blue
            symbol:input.muted?"volume-x":"monitor"
            text:qsTr("Apps")
            hint:input.muted?qsTr("Unmute desktop audio"):qsTr("Mute desktop audio")
        }
        Btn {
            objectName:"resumeMusic"
            visible:mixer.air.musicMuted
            text:qsTr("Unmute music")
            implicitHeight:ui.px(32);textSize:ui.sm;pad:ui.px(6)
            ink:ui.orange;fill:ui.alpha(ink,.12)
            onClicked:mixer.air.musicMuted=false
        }
    }
    TalkOver {air:mixer.air;visible:mixer.expanded||mixer.air.active||mixer.air.lowerMusic}
    BroadcastInputs {id:inputs;desk:mixer.desk}

    Modal {
        id:settings
        objectName:"broadcastSound"
        heading:qsTr("Audio settings")
        confirmText:qsTr("Done")
        cancelText:""
        onAccepted:close()
        targetWidth:ui.px(456)
        RowLayout {
            Layout.fillWidth:true
            Glyph {name:"headphones";tint:ui.active}
            Txt {text:qsTr("Monitor output");font.weight:Font.Bold;Layout.fillWidth:true}
        }
        Pick {
            objectName:"monitorOutput"
            Layout.fillWidth:true
            items:[{key:"",label:qsTr("System default")}].concat(Array.from(mixer.output.monitors))
            value:mixer.output.monitorId
            placeholder:qsTr("Disconnected output")
            onSelected:key=>mixer.output.monitorId=key
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            color:mixer.output.monitorAvailable?ui.soft:ui.orange
            text:!mixer.output.monitorAvailable?qsTr("No compatible monitor. Connect a stereo output or choose another device. You can still broadcast."):
                qsTr("Your system volume and device changes only affect what you hear.")
        }
        Divider {Layout.fillWidth:true}
        RowLayout {
            Layout.fillWidth:true
            Glyph {name:"radio";tint:ui.green}
            Txt {text:qsTr("On air");font.weight:Font.Bold;Layout.fillWidth:true}
            Btn {
                objectName:"streamReset"
                symbol:mixer.air.locked?"lock-keyhole":"rotate-ccw"
                text:mixer.air.locked?qsTr("Unlock"):qsTr("Reset to 0 dB")
                kind:"outline";textSize:ui.px(13)
                enabled:mixer.air.locked||mixer.air.streamGain!==0
                onClicked:if(mixer.air.locked)mixer.air.locked=false;else mixer.air.streamGain=0
            }
        }
        Flip {
            objectName:"streamLeveling"
            Layout.fillWidth:true
            text:qsTr("Automatic leveling")
            enabled:!mixer.air.locked
            on:mixer.air.autoLevel
            onToggledTo:value=>mixer.air.autoLevel=value
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            color:ui.soft
            text:qsTr("Balances quiet and loud tracks around −16 LUFS before the On air adjustment.")
        }
        RowLayout {
            visible:mixer.air.autoLevel
            Layout.fillWidth:true
            Txt {Layout.fillWidth:true;text:qsTr("Level adjustment");color:ui.muted;font.pixelSize:ui.sm}
            Txt {
                text:showQueue.playing?mixer.desk.db(mixer.air.adjustment):"—"
                font.family:"Adwaita Mono";font.pixelSize:ui.sm
                color:ui.soft
            }
        }
        RowLayout {
            Layout.fillWidth:true
            Glyph {name:"check";tint:ui.green}
            Txt {Layout.fillWidth:true;text:qsTr("Peak limiter");font.weight:Font.DemiBold}
            Txt {color:ui.green;text:qsTr("Always on") + "  ·  \u2066−1 dBFS\u2069"}
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            color:ui.muted;font.pixelSize:ui.sm
            text:qsTr("On air sends the same mix to every destination. It locks when you go live. Use the padlock to make changes.")
        }
    }
}
