pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id:editor
    required property string fieldName
    property bool speech:false
    property string mode:"random"
    property alias text:number.text
    readonly property bool fixed:mode==="fixed"
    readonly property bool valid:mode==="random"||(number.acceptableInput&&Number(text)<=2147483647)
    spacing:ui.px(6)
    function reset(value="",locked=false){
        number.text=value==null?"":String(value)
        mode=!number.text?"random":locked?"fixed":"sequence"
    }
    function roll(){
        number.text=String(Math.floor(Math.random()*2147483648))
        if(mode==="random")mode="fixed"
    }
    RowLayout {
        Layout.fillWidth:true
        Txt {Layout.fillWidth:true;text:editor.speech?qsTr("Voice seed"):qsTr("Seed")}
        Pick {
            objectName:editor.fieldName+"Mode"
            value:editor.mode
            items:[{key:"random",label:qsTr("Random"),icon:"shuffle"},
                {key:"fixed",label:qsTr("Fixed"),icon:"lock-keyhole"},
                {key:"sequence",label:qsTr("Sequence"),icon:"list-music"}].filter(item=>!editor.speech||item.key!=="sequence")
            textSize:ui.px(13);pad:ui.px(9)
            onSelected:key=>{
                editor.mode=key
                if(key==="random")number.clear()
                else if(!number.text)editor.roll()
            }
        }
        Field {
            id:number;objectName:editor.fieldName
            Layout.preferredWidth:ui.px(116)
            placeholderText:qsTr("Random");maximumLength:10
            validator:RegularExpressionValidator{regularExpression:/[0-9]{1,10}/}
            onTextEdited:{
                if(!text)editor.mode="random"
                else if(editor.mode==="random")editor.mode="fixed"
            }
        }
        Btn{
            objectName:editor.fieldName+"Roll";symbol:"dices"
            hint:qsTr("Pick a new seed");onClicked:editor.roll()
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
        font.pixelSize:ui.sm;color:ui.muted
        text:editor.speech?qsTr("Qwen and Chatterbox use one fixed number or a new seed per line. Kokoro ignores this setting."):
             editor.fixed?qsTr("Every take uses this number. Identical settings may sound alike."):
             editor.mode==="sequence"?qsTr("Start here and add one for each take."):
             qsTr("Choose a new random seed for each take.")
    }
}
