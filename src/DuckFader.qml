pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Depth is a positive magnitude in the mixer. Show the change as a cut.
RowLayout {
    id:control
    required property real depth
    property color tone:ui.orange
    signal edited(real amount)
    Layout.fillWidth:true
    spacing:ui.px(8)
    BroadcastFader {
        objectName:control.objectName+"Slider"
        Layout.minimumWidth:ui.px(48)
        value:control.depth
        from:0;to:30
        tone:control.tone
        Accessible.name:qsTr("Music reduction")
        Accessible.description:amount.formatted
        onMoved:control.edited(value)
    }
    Field {
        id:amount
        objectName:control.objectName+"Value"
        Layout.preferredWidth:ui.px(80)
        implicitHeight:ui.px(28)
        font.family:"Adwaita Mono"
        font.pixelSize:ui.px(13)
        leftPadding:ui.px(4);rightPadding:leftPadding
        horizontalAlignment:TextInput.AlignHCenter
        inputMethodHints:Qt.ImhFormattedNumbersOnly
        Accessible.name:qsTr("Music reduction in dB")
        property string input:""
        property bool dirty:false
        readonly property string formatted:{
            const language=translator.language
            return (-control.depth).toLocaleString(Qt.locale(),"f",1)+" dB"
        }
        color:control.tone
        fill:activeFocus?ui.input:ui.alpha(color,.08)
        onActiveFocusChanged:{
            if(activeFocus){
                text=control.depth.toLocaleString(Qt.locale(),"f",1)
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
            if(Number.isFinite(n))control.edited(Math.round(Math.min(30,Math.abs(n))*2)/2)
            focus=false
        }
        Keys.onEscapePressed:{dirty=false;focus=false}
        Binding {target:amount;property:"text";value:amount.formatted;when:!amount.activeFocus;restoreMode:Binding.RestoreNone}
    }
}
