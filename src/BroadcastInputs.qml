pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:panel
    objectName:"inputMixer"
    required property var desk
    readonly property var air:desk.air
    readonly property var inputs:air.inputs
    heading:qsTr("Audio inputs")
    confirmText:qsTr("Done")
    cancelText:""
    targetWidth:ui.px(556)
    gap:ui.px(12)
    onAccepted:close()
    onAboutToShow:inputs.watch(true)
    onClosed:inputs.watch(false)
    function enable(input,enabled){
        if(!enabled||!air.active){input.enabled=enabled;return}
        const target=input.target
        const notice=input===desk.apps&&target==="all"?qsTr("Notifications and apps you open later will also be shared."):
            qsTr("Listeners will hear this input as soon as you add it.")
        win.ask(qsTr("Add %1 to the live mix?").arg(input.label),notice,qsTr("Add to stream"),()=>{
            if(panel.visible&&air.active&&input.target===target)input.enabled=true
        },false)
    }

    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(9)
        Glyph {name:panel.air.active?"radio":"headphones";tint:panel.air.active?ui.danger:ui.active}
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            color:panel.air.active?ui.orange:ui.soft
            text:panel.air.active?qsTr("Live changes reach all destinations. Use headphones to avoid echo."):
                qsTr("Check levels here before going live. Use headphones to avoid echo.")
        }
    }
    Txt {
        visible:!!text
        Layout.fillWidth:true;wrapMode:Text.Wrap
        color:ui.orange
        text:panel.inputs.error
    }
    component Strip:Rectangle {
        id:strip
        required property string key
        required property string title
        required property string icon
        required property color tone
        required property real peak
        property var input:null
        readonly property bool music:!input
        readonly property bool voice:key==="mic"
        readonly property bool lowered:(music&&showQueue.playing||key==="desktop"&&panel.air.duckDesktop)
            &&armed&&!muted&&panel.air.ducking>.1
        readonly property bool armed:music||input.enabled
        readonly property bool muted:music?panel.air.musicMuted:input.muted
        readonly property real trim:music?panel.air.musicGain:input.gain
        readonly property int inset:ui.px(13)
        Layout.fillWidth:true
        implicitHeight:body.implicitHeight+2*inset
        radius:ui.radius
        color:ui.input
        border.color:armed&&!muted?ui.alpha(tone,.34):ui.line

        ColumnLayout {
            id:body
            anchors.fill:parent
            anchors.margins:strip.inset
            spacing:ui.px(6)
            RowLayout {
                Layout.fillWidth:true
                spacing:ui.px(10)
                Btn {
                    objectName:strip.key+"InputMute"
                    implicitHeight:ui.px(33)
                    corners:height/2
                    enabled:strip.armed
                    symbol:strip.muted?(strip.voice?"mic-off":"volume-x"):strip.icon
                    ink:strip.muted?ui.orange:strip.tone
                    fill:ui.alpha(ink,.12)
                    hint:strip.muted?qsTr("Unmute %1").arg(strip.title):qsTr("Mute %1").arg(strip.title)
                    onClicked:if(strip.music)panel.air.musicMuted=!strip.muted;else strip.input.muted=!strip.muted
                }
                Txt {
                    text:strip.title
                    font.weight:Font.DemiBold
                    Layout.fillWidth:true
                }
                Txt {
                    visible:strip.muted||strip.lowered||(!strip.armed&&!!strip.input?.target)
                    text:strip.muted?qsTr("Muted"):strip.lowered?
                        Math.round(panel.air.musicPercent(panel.air.ducking))+"%":qsTr("Off")
                    color:strip.muted||strip.lowered?ui.orange:ui.muted
                    font.pixelSize:ui.sm
                    font.family:strip.lowered?"Adwaita Mono":ui.family
                    Layout.preferredWidth:strip.lowered?ui.px(68):implicitWidth
                    horizontalAlignment:Text.AlignRight
                }
                Item {
                    id:meter
                    visible:strip.armed&&!strip.muted
                    implicitWidth:ui.px(114)
                    implicitHeight:ui.px(9)
                    readonly property real level:visible?Math.max(0,1+20*Math.log10(Math.max(.001,strip.peak))/54):0
                    Repeater {
                        model:28
                        delegate:Rectangle {
                            required property int index
                            x:Math.round(index*meter.width/28)
                            width:Math.max(1,Math.round((index+1)*meter.width/28)-x-ui.px(1))
                            height:meter.height;radius:Math.min(1,ui.radius)
                            color:index>=meter.level*28?ui.border:index>25?ui.danger:index>22?ui.orange:strip.tone
                        }
                    }
                }
                Flip {
                    objectName:strip.key+"Enable"
                    visible:!strip.music
                    enabled:!!strip.input?.target
                    Accessible.name:strip.title
                    on:!strip.music&&strip.armed
                    onToggledTo:value=>panel.enable(strip.input,value)
                }
            }
            Pick {
                objectName:strip.key+"Source"
                visible:!strip.music
                Layout.fillWidth:true
                Layout.minimumWidth:0
                Layout.preferredWidth:1
                menuWidth:width
                items:Array.from(strip.input?.choices||[])
                value:strip.input?.target||""
                enabled:!strip.armed&&items.length>0
                arrow:enabled
                symbol:strip.armed?"lock-keyhole":""
                iconSize:ui.px(13)
                opacity:strip.armed?.88:enabled?1:.54
                placeholder:strip.voice?(items.length?qsTr("Choose a microphone"):qsTr("No microphone available")):
                    qsTr("Choose a playing app or all apps")
                implicitHeight:ui.px(34)
                textSize:ui.px(13)
                hint:strip.armed?qsTr("Turn off this input to change its source."):text
                onSelected:key=>strip.input.target=key
            }
            RowLayout {
                Layout.fillWidth:true
                visible:strip.music||!!strip.input?.target
                spacing:ui.px(9)
                BroadcastFader {
                    objectName:strip.key+"Gain"
                    tone:strip.tone;muted:strip.muted||!strip.armed
                    to:strip.music?6:12
                    value:strip.trim
                    Accessible.name:strip.title
                    Accessible.description:panel.desk.db(strip.trim)
                    onMoved:if(strip.music)panel.air.musicGain=value;else strip.input.gain=value
                }
                Btn {
                    Layout.preferredWidth:ui.px(78)
                    implicitHeight:ui.px(26)
                    text:panel.desk.db(strip.trim)
                    textSize:ui.px(13)
                    pad:ui.px(2)
                    ink:strip.armed?strip.tone:ui.muted
                    hint:qsTr("Reset to 0 dB")
                    onClicked:if(strip.music)panel.air.musicGain=0;else strip.input.gain=0
                }
            }
            Txt {
                Layout.fillWidth:true
                visible:!!text
                wrapMode:Text.Wrap
                color:strip.input?.error||strip.input?.target==="all"?ui.orange:ui.muted
                font.pixelSize:ui.sm
                text:strip.music?(showQueue.hasSpeech?qsTr("Music mute keeps speech audible. Pause the queue to stop both."):""):strip.input.error||(strip.voice?"":
                    strip.input.target==="all"?qsTr("Notifications and apps you open later will also be shared."):
                    !strip.input.target?qsTr("Play audio to list an app here. Gen Tracks is excluded."):"")
            }
        }
    }
    Strip {
        key:"music";title:qsTr("Music");icon:"music-2";tone:ui.green
        peak:panel.air.musicPeak
    }
    Strip {
        key:"mic";title:qsTr("Microphone");icon:"mic";tone:ui.pink
        input:panel.desk.mic;peak:panel.air.micPeak
    }
    Strip {
        key:"desktop";title:qsTr("Desktop audio");icon:"monitor";tone:ui.blue
        input:panel.desk.apps;peak:panel.air.desktopPeak
    }

    Flip {
        objectName:"autoDuck"
        Layout.fillWidth:true
        text:qsTr("Lower music when I speak")
        on:panel.air.autoDuck
        onToggledTo:value=>panel.air.autoDuck=value
    }
    ColumnLayout {
        Layout.fillWidth:true
        spacing:ui.px(6)
        RowLayout {
            Layout.fillWidth:true
            Txt {text:qsTr("Music level");Layout.fillWidth:true;font.weight:Font.DemiBold}
            Repeater {
                model:[24,18,12,6]
                delegate:Btn {
                    required property int modelData
                    objectName:"duckPreset"+modelData
                    text:"−"+modelData+" dB"
                    hint:qsTr("Music level")+"  ·  "+Math.round(panel.air.musicPercent(modelData))+"%"
                    Accessible.description:hint
                    active:panel.air.duckAmount===modelData
                    fill:ui.alpha(ink,active?.17:.06)
                    textSize:ui.sm;pad:ui.px(10);implicitHeight:ui.px(26)
                    onClicked:panel.air.duckAmount=modelData
                }
            }
        }
        DuckFader {
            objectName:"duckAmount"
            depth:panel.air.duckAmount
            onEdited:n=>panel.air.duckAmount=n
        }
        RowLayout {
            visible:panel.air.autoDuck
            Layout.fillWidth:true
            Txt {text:qsTr("Mic sensitivity");font.pixelSize:ui.sm}
            BroadcastFader {
                objectName:"duckSensitivity"
                from:18;to:54;stepSize:1
                tone:ui.pink
                Accessible.name:qsTr("Mic sensitivity")
                Accessible.description:panel.desk.db(-value)
                value:-panel.air.threshold
                onMoved:panel.air.threshold=-value
            }
            Txt {
                Layout.preferredWidth:ui.px(80)
                font.pixelSize:ui.sm
                color:ui.pink
                horizontalAlignment:Text.AlignHCenter
                text:panel.air.threshold+" dB"
            }
        }
        Btn {
            id:timing
            objectName:"duckTiming"
            property bool expanded:false
            text:qsTr("Fade timing")
            textSize:ui.sm;pad:0;implicitHeight:ui.px(25)
            symbol:expanded?"chevron-down":"chevron-right"
            hint:qsTr("How quickly music drops and returns")
            onClicked:expanded=!expanded
        }
        Repeater {
            model:timing.expanded?2:0
            delegate:RowLayout {
                id:line
                required property int index
                Layout.fillWidth:true
                Txt {
                    id:caption
                    Layout.preferredWidth:ui.px(116)
                    text:line.index?qsTr("Fade back up"):qsTr("Fade down")
                    font.pixelSize:ui.sm
                }
                BroadcastFader {
                    id:interval
                    objectName:line.index?"duckRelease":"duckAttack"
                    from:line.index?100:10;to:line.index?3000:500;stepSize:line.index?50:10
                    value:line.index?panel.air.release:panel.air.attack
                    Accessible.name:caption.text
                    onMoved:if(line.index)panel.air.release=value;else panel.air.attack=value
                }
                Txt {
                    text:interval.value+" ms";color:ui.soft
                    Layout.preferredWidth:ui.px(80)
                    font.pixelSize:ui.sm
                    horizontalAlignment:Text.AlignHCenter
                }
            }
        }
    }
    Flip {
        objectName:"duckDesktop"
        Layout.fillWidth:true
        visible:panel.desk.apps.enabled
        text:qsTr("Lower desktop audio too")
        on:panel.air.duckDesktop
        onToggledTo:value=>panel.air.duckDesktop=value
    }
    extraText:air.lowerMusic?qsTr("Restore music"):qsTr("Lower music")
    extraIcon:air.lowerMusic?"arrow-up":"arrow-down"
    onExtra:air.lowerMusic=!air.lowerMusic
}
