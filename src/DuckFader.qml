pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// The broadcast mixer stores an attenuation in dB. Show the remaining
// music as a percentage and expose that attenuation only during editing.
GridLayout {
    id:control
    required property real depth
    readonly property real level:depth>0?-depth:0
    property bool percentage:true
    readonly property real percent:backend.broadcast.musicPercent(depth)
    property bool stacked:false
    property color tone:ui.orange
    signal edited(real amount)
    Layout.fillWidth:true
    columns:2
    columnSpacing:ui.px(8)
    rowSpacing:0
    Txt {
        objectName:control.objectName+"Label"
        visible:control.stacked
        Layout.column:0;Layout.row:0
        Layout.fillWidth:true
        Layout.preferredWidth:0
        text:control.width>=ui.px(172)?qsTr("Music level"):qsTr("Music")
        color:ui.soft;font.pixelSize:ui.sm
    }
    BroadcastFader {
        objectName:control.objectName+"Slider"
        Layout.column:0;Layout.row:control.stacked?1:0
        Layout.columnSpan:control.stacked?2:1
        Layout.minimumWidth:ui.px(48)
        value:control.percentage?Math.round(control.percent):control.level
        from:control.percentage?0:-30;to:control.percentage?100:0
        stepSize:control.percentage?1:.5
        tone:control.tone
        Accessible.name:qsTr("Music level")
        Accessible.description:amount.formatted
        onMoved:control.edited(control.percentage?backend.broadcast.musicReduction(value):Math.abs(value))
    }
    Field {
        id:amount
        objectName:control.objectName+"Value"
        Layout.column:1;Layout.row:0
        Layout.preferredWidth:ui.px(control.percentage?84:80)
        implicitHeight:ui.px(control.stacked?24:28)
        font.family:"Adwaita Mono"
        font.pixelSize:ui.px(13)
        leftPadding:ui.px(4);rightPadding:activeFocus?ui.px(23):leftPadding
        horizontalAlignment:TextInput.AlignHCenter
        inputMethodHints:Qt.ImhFormattedNumbersOnly
        Accessible.name:qsTr("Music level in dB")
        Accessible.description:activeFocus?number+" dB":formatted
        property string input:""
        property bool dirty:false
        readonly property string number:{
            const language=translator.language
            if(control.percentage&&control.percent===0)return "−∞"
            return control.level.toLocaleString(Qt.locale(),"f",control.percentage?2:1)
        }
        readonly property string formatted:{
            const language=translator.language
            if(!control.percentage)return number+" dB"
            const p=control.percent
            return p.toLocaleString(Qt.locale(),"f",p>0&&p<1?1:0)+"%"
        }
        hoverEnabled:true
        ToolTip.visible:hovered&&!activeFocus&&!options.visible
        ToolTip.delay:450
        ToolTip.text:number+" dB  ·  "+qsTr("Click to edit in dB")
        Txt {
            visible:amount.activeFocus
            anchors.right:parent.right;anchors.rightMargin:ui.px(5)
            anchors.verticalCenter:parent.verticalCenter
            text:"dB";font.pixelSize:ui.sm;color:ui.soft
        }
        color:control.tone
        fill:activeFocus?ui.input:ui.alpha(color,.08)
        onActiveFocusChanged:{
            if(activeFocus){
                text=number
                dirty=false
                selectAll()
            }
        }
        onTextEdited:{input=text;dirty=true}
        onEditingFinished:{
            if(!dirty){focus=false;return}
            dirty=false
            let n=NaN
            const v=input.trim().replace("−","-").replace(/\s*dB$/i,"")
            if(v){
                try {n=Number.fromLocaleString(Qt.locale(),v)}catch(e){}
                if(!Number.isFinite(n))n=Number(v.replace(",","."))
            }
            if(Number.isFinite(n)){
                const magnitude=Math.abs(n)
                control.edited(control.percentage?magnitude:Math.round(Math.min(30,magnitude)*2)/2)
            }else if(control.percentage&&v==="-∞")control.edited(backend.broadcast.musicReduction(0))
            focus=false
        }
        // Cancel here before the window shortcut changes focus and commits the edit.
        Keys.onShortcutOverride:event=>{if(event.key===Qt.Key_Escape)event.accepted=true}
        Keys.onEscapePressed:{dirty=false;focus=false}
        Binding {target:amount;property:"text";value:amount.formatted;when:!amount.activeFocus;restoreMode:Binding.RestoreNone}
    }
}
