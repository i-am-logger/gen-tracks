pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"djPartDialog"
    targetWidth:ui.px(534)
    heading:qsTr("Edit track idea")
    property int slot:0
    function show(n){
        slot=n
        const p=djDialog.parts[n]
        titleField.text=p.recipe.title
        change.text=p.arrangement||""
        open()
    }
    function replace(idea) {
        const list=djDialog.ideas.slice()
        while(list.length<=slot)list.push(null)
        list[slot]=idea
        while(list.length&&!list[list.length-1])list.pop()
        djDialog.ideas=list
        close()
    }
    extraText:djDialog.ideas[slot]?qsTr("Reset"):""
    onExtra:replace(null)
    confirmText:qsTr("Apply")
    confirmIcon:"check"
    canAccept:!!titleField.text.trim()&&!!change.text.trim()&&Array.from(change.text.trim()).length<=200
    onAccepted:replace({title:titleField.text.trim(),arrangement:change.text.trim()})
    Tagline {text:qsTr("Title")}
    Field {id:titleField;objectName:"setPartName";Layout.fillWidth:true;maximumLength:180;placeholderText:qsTr("Title")}
    Tagline {text:qsTr("Arrangement")}
    Memo {id:change;objectName:"setArrangement";Layout.fillWidth:true;placeholder:qsTr("Describe what makes this track different.")}
    RowLayout {
        Layout.fillWidth:true
        Txt {Layout.fillWidth:true;color:ui.muted;wrapMode:Text.Wrap;font.pixelSize:ui.sm;text:qsTr("Your set direction and section notes still apply.")}
        Txt {text:Array.from(change.text.trim()).length+" / 200";color:dialog.canAccept?ui.muted:ui.orange}
    }
}
