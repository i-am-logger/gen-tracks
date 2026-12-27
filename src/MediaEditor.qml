pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"mediaEditor"
    heading:qsTr("Edit selected tracks")
    targetWidth:ui.px(668)
    gap:ui.px(10)
    property var ids:[]
    property string picture:""
    property bool submitting:false
    property int first:1
    property bool append:true
    readonly property var inputs:[artist,album,genre,keyName,bpm,tags,notes]
    readonly property var fields:{
        const result={}
        for(const input of inputs){
            if(input.checked)result[input.key]=input===bpm?Number(input.text):input.text.trim()
        }
        if(picture)result.artwork=picture
        return result
    }
    readonly property bool changed:titles.checked||Object.keys(fields).length>0
    readonly property bool available:ids.length>1&&ids.every(id=>win.trackMap[id]&&!win.trackMap[id].meta.trashed)
    readonly property var preview:!visible||!titles.checked?[]:ids.slice(0,3).map((id,i)=>{
        const old=win.trackMap[id]?.meta.title||""
        return titles.text.split("{number}").join(String(first+i).padStart(2,"0")).split("{title}").join(old).trim()
    })
    protect:changed||submitting
    confirmText:qsTr("Save changes")
    canAccept:available&&!submitting&&!picker.pending&&changed&&(!titles.checked||!!titles.text.trim())&&
        (!bpm.checked||!bpm.text||bpm.input.acceptableInput)&&(!tags.checked||!append||!!tags.text.trim())
    function show(selection){
        ids=selection.slice()
        picker.reset()
        picture=""
        submitting=false
        first=1
        append=true
        for(const input of inputs.concat([titles])){input.text="";input.checked=false}
        open()
    }
    onDismiss:if(!submitting)win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Discard"),()=>dialog.close())
    onAccepted:{
        start.commit()
        if(!canAccept)return
        submitting=true
        backend.request({op:"edit",ids:ids,fields:fields,transform:{
            pattern:titles.checked?titles.text:null,first:first,append_tags:tags.checked&&append}})
    }
    component ChangeField:RowLayout {
        id:inputRow
        required property string label
        required property string key
        property bool checked:false
        property alias text:field.text
        property alias input:field
        property string hint:""
        Layout.fillWidth:true
        spacing:ui.px(7)
        Btn {
            objectName:"apply"+inputRow.key
            symbol:inputRow.checked?"square-check-big":"square"
            iconSize:ui.px(16);ink:inputRow.checked?ui.active:ui.muted
            Layout.preferredWidth:ui.px(28);implicitHeight:ui.px(34)
            hint:inputRow.label;Accessible.role:Accessible.CheckBox;Accessible.checked:inputRow.checked
            onClicked:inputRow.checked=!inputRow.checked
        }
        Txt {
            Layout.preferredWidth:ui.px(86)
            text:inputRow.label;font.weight:Font.Medium
            color:inputRow.checked?ui.active:ui.soft
        }
        Field {
            id:field
            objectName:"bulk"+inputRow.key
            Layout.fillWidth:true;implicitHeight:ui.px(37)
            Accessible.name:inputRow.label
            placeholderText:inputRow.hint||(inputRow.checked?qsTr("Clear on all selected tracks"):qsTr("Leave unchanged"))
            onTextEdited:inputRow.checked=true
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm
        color:dialog.available?ui.muted:ui.orange
        text:dialog.available?qsTr("%Ln tracks selected","",dialog.ids.length)+"   ·   "+
            qsTr("Only checked fields will change. Files keep their names."):qsTr("The selection changed. Select tracks again.")
    }
    ChangeField {
        id:titles;key:"Title";label:qsTr("Title")
        hint:qsTr("Example  ·  {number} – {title}");input.maximumLength:240
        StepBox {
            id:start;objectName:"bulkStart";visible:titles.checked
            low:1;high:9999;value:dialog.first;label:qsTr("Start number")
            onEdited:n=>dialog.first=n
        }
    }
    RowLayout {
        Layout.fillWidth:true;Layout.leftMargin:ui.px(128)
        spacing:ui.px(6)
        Btn{
            objectName:"insertNumber";text:"{number}";hint:qsTr("Insert track number")
            kind:"outline";textSize:ui.sm;implicitHeight:ui.px(28)
            onClicked:{titles.input.insert(titles.input.cursorPosition,text);titles.checked=true;titles.input.forceActiveFocus()}
        }
        Btn{
            objectName:"insertTitle";text:"{title}";hint:qsTr("Insert original title")
            kind:"outline";textSize:ui.sm;implicitHeight:ui.px(28)
            onClicked:{titles.input.insert(titles.input.cursorPosition,text);titles.checked=true;titles.input.forceActiveFocus()}
        }
        Item{Layout.fillWidth:true}
        Txt{text:qsTr("Start number");visible:titles.checked;color:ui.muted;font.pixelSize:ui.sm}
    }
    Rectangle {
        Layout.fillWidth:true;Layout.leftMargin:ui.px(128)
        visible:titles.checked;implicitHeight:samples.implicitHeight+ui.px(18)
        color:ui.alpha(ui.active,0.055);radius:ui.radius
        ColumnLayout {
            id:samples
            anchors.left:parent.left;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter
            anchors.margins:ui.px(12);spacing:ui.px(5)
            Repeater {
                model:dialog.preview
                delegate:Txt {
                    required property int index
                    required property string modelData
                    objectName:"bulkSample"+index
                    Layout.fillWidth:true
                    text:modelData;color:ui.active;font.pixelSize:ui.sm
                }
            }
        }
    }
    Divider{Layout.fillWidth:true}
    ChangeField{id:artist;key:"artist";label:qsTr("Artist")}
    ChangeField{id:album;key:"album";label:qsTr("Album")}
    ChangeField{id:genre;key:"genre";label:qsTr("Genre");input.maximumLength:80}
    RowLayout{
        Layout.fillWidth:true;spacing:ui.px(12)
        ChangeField{id:keyName;key:"key";label:qsTr("Key")}
        ChangeField{id:bpm;key:"bpm";label:qsTr("Tempo");input.validator:IntValidator{bottom:0;top:999}}
    }
    ChangeField{
        id:tags;key:"tags";label:qsTr("Tags")
        hint:checked&&!dialog.append?qsTr("Clear on all selected tracks"):qsTr("Separate tags with commas")
        Pick {
            objectName:"bulkTagMode";implicitHeight:ui.px(37);textSize:ui.sm
            items:[{key:true,label:qsTr("Add tags")},{key:false,label:qsTr("Replace tags")}]
            value:dialog.append;onSelected:k=>dialog.append=k
        }
    }
    ChangeField{id:notes;key:"notes";label:qsTr("Notes")}
    RowLayout {
        Layout.fillWidth:true
        Btn {
            objectName:"bulkArtReset";Layout.preferredWidth:ui.px(28)
            symbol:dialog.picture?"square-check-big":"square";iconSize:ui.px(16)
            ink:dialog.picture?ui.active:ui.muted
            hint:dialog.picture?qsTr("Keep individual covers"):qsTr("Choose image")
            Accessible.role:Accessible.CheckBox;Accessible.checked:!!dialog.picture
            enabled:picker.enabled
            onClicked:if(dialog.picture)dialog.picture="";else picker.click()
        }
        Txt {
            Layout.fillWidth:true;font.weight:Font.Medium;color:dialog.picture?ui.active:ui.soft
            text:dialog.picture?qsTr("One cover for all selected tracks"):qsTr("Cover art")
        }
        Cover {visible:!!dialog.picture;edge:ui.px(42);custom:dialog.picture}
        ImageChooser {
            id:picker;objectName:"bulkImage";blocked:!dialog.available||dialog.submitting
            onChosen:(id,path)=>dialog.picture=id
        }
        Btn {
            objectName:"bulkGenerateCover";text:qsTr("Generate cover")
            kind:"outline";symbol:"wand-sparkles";iconColor:ui.active
            enabled:picker.enabled
            onClicked:coverDialog.show(win.findTrack(dialog.ids[0]),"media",
                {title:dialog.fields.album,genre:dialog.fields.genre,artwork:dialog.picture||undefined})
        }
    }
}
