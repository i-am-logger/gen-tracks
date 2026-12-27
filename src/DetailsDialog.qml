import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"detailsDialog"
    heading:qsTr("Track details")
    property int seconds:120
    property int destination:0
    property string keyName:""
    function show() {
        seconds=compose.seconds
        destination=compose.destination
        keyName=compose.keyName
        bpmField.text=compose.bpm?String(compose.bpm):""
        seedField.text=compose.seed
        open()
    }
    confirmText:qsTr("Apply")
    extraText:qsTr("Reset")
    canAccept:(!bpmField.text || bpmField.acceptableInput)&&(!seedField.text||seedField.acceptableInput)
    onExtra:{seconds=compose.bounded(120);destination=0;keyName="";bpmField.clear();seedField.clear()}
    onAccepted:{
        compose.seconds=seconds;compose.destination=destination
        compose.keyName=keyName;compose.bpm=Number(bpmField.text)||0;compose.seed=seedField.text
        close()
    }
    RowLayout {
        visible:compose.cloud
        Layout.fillWidth:true
        Glyph {name:"cloud";edge:ui.px(18);tint:ui.modelColor(compose.modelId)}
        Txt {Layout.fillWidth:true;text:compose.modelInfo?.name||"";font.weight:Font.DemiBold}
        Btn {symbol:"key-round";hint:qsTr("Cloud API keys");onClicked:settingsDialog.show(3)}
    }
    RowLayout {
        Layout.fillWidth:true
        Txt{Layout.fillWidth:true;text:qsTr("Duration")}
        Txt{text:ui.time(dialog.seconds);color:ui.active;font.weight:Font.DemiBold;Layout.rightMargin:8}
        StepBox {objectName:"seconds";value:dialog.seconds;low:compose.minimum;high:compose.maximum;enabled:low!==high;step:5;label:qsTr("Seconds");onEdited:n=>dialog.seconds=n}
        Txt{text:qsTr("sec");font.pixelSize:ui.sm;color:ui.muted}
    }
    RowLayout {
        Layout.fillWidth:true
        Txt{Layout.fillWidth:true;text:qsTr("Tempo")}
        Field{id:bpmField;objectName:"bpmField";placeholderText:qsTr("Auto");validator:IntValidator{bottom:30;top:300;locale:"C"}
        maximumLength:3;implicitWidth:116}
        Txt{text:"BPM";font.pixelSize:ui.sm;color:ui.muted}
    }
    RowLayout {
        Layout.fillWidth:true
        Txt{Layout.fillWidth:true;text:qsTr("Musical key")}
        Pick {
            value:dialog.keyName
            items:{
                let entries=[{key:"",label:qsTr("Auto")}]
                for (let note of ["C","C#","D","E♭","E","F","F#","G","A♭","A","B♭","B"])
                    for (let mode of ["major","minor"])entries.push({key:note+" "+mode,label:note+" "+(mode==="major"?qsTr("major"):qsTr("minor"))})
                return entries
            }
            onSelected:k=>dialog.keyName=k
        }
    }
    RowLayout {
        Layout.fillWidth:true
        visible:!compose.cloud
        Txt {Layout.fillWidth:true;text:qsTr("Starting seed")}
        Field {id:seedField;objectName:"seedField";placeholderText:qsTr("Random");maximumLength:10;validator:IntValidator{bottom:0;top:2147483647;locale:"C"}}
    }
    Txt {
        text:compose.miniMax&&compose.instrumental&&compose.modelSettings?.fill_duration?qsTr("MiniMax will fill the selected duration, up to 5 minutes."):
            compose.miniMax?qsTr("MiniMax may finish early. Set a limit between 10 seconds and 5 minutes."):compose.cloud?qsTr("The provider interprets tempo and key as suggestions. Actual duration may vary."):qsTr("Leave the seed blank for random takes. A fixed seed increases by one for each track.")
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.muted
    }
    Divider{Layout.fillWidth:true}
    Tagline{text:qsTr("Add finished tracks to")}
    RowLayout {
        Layout.fillWidth:true
        Pick{
            Layout.fillWidth:true
            objectName:"destination"
            value:dialog.destination
            items:[{key:0,label:qsTr("Library only"),icon:"library"}].concat(win.manualPlaylists.map(p=>({key:p.id,label:p.name,icon:"list-music"})))
            onSelected:k=>dialog.destination=k
        }
        Btn {
            kind:"outline";symbol:"plus";hint:qsTr("New playlist")
            onClicked:{nameDialog.playlist(null,null);nameDialog.chooseDestination=true}
        }
    }
}
