import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"lyricsDialog"
    heading:qsTr("Vocals & lyrics")
    targetWidth:ui.px(570)
    property bool instrumental:true
    property string language:"en"
    property alias draftLyrics:words.text
    readonly property var sections:{
        const result=[]
        const regex=/^\s*\[[^\]\n]+\]/gm
        let match
        while((match=regex.exec(words.text))!==null)result.push(match.index+match[0].indexOf("["))
        return result
    }
    readonly property int section:sections.filter(p=>p<=words.editor.cursorPosition).length-1
    function insertSection(name){
        const at=words.editor.cursorPosition
        const before=words.text.slice(0,at)
        const prefix=before&&!before.endsWith("\n")?"\n\n":""
        const mark=prefix+"["+name+"]\n"
        words.editor.insert(at,mark)
        words.editor.cursorPosition=at+mark.length
        words.editor.forceActiveFocus()
    }
    function shift(by){
        const next=section+by
        if(section<0||next<0||next>=sections.length)return
        const prefix=words.text.slice(0,sections[0])
        const cuts=sections.map((p,i)=>words.text.slice(p,sections[i+1]??words.text.length).replace(/\s+$/,""))
        const part=cuts[section]
        cuts[section]=cuts[next]
        cuts[next]=part
        words.text=prefix+cuts.join("\n\n")
        words.editor.cursorPosition=sections[next]
        words.editor.forceActiveFocus()
    }
    function show() {
        instrumental=compose.instrumental;language=compose.language;words.text=compose.lyrics;open()
    }
    protect:instrumental!==compose.instrumental||language!==compose.language||words.text!==compose.lyrics
    confirmText:qsTr("Apply")
    canAccept:instrumental || (!compose.stableAudio&&words.text.trim().length>0 && words.text.length<4096)
    onAccepted:{
        compose.instrumental=instrumental
        compose.language=language
        compose.lyrics=words.text
        close()
    }
    onDismiss:win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Discard"),()=>dialog.close())
    RowLayout {
        Layout.fillWidth:true
        Btn {Layout.fillWidth:true;symbol:"music-2";text:qsTr("Instrumental");active:dialog.instrumental;kind:"outline";onClicked:dialog.instrumental=true}
        Btn {objectName:"withVocals";enabled:!compose.stableAudio;Layout.fillWidth:true;symbol:"mic";text:qsTr("With vocals");active:!dialog.instrumental;kind:"outline";onClicked:{dialog.instrumental=false;words.editor.forceActiveFocus()}}
    }
    Txt {
        visible:dialog.instrumental||compose.stableAudio
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted
        text:compose.stableAudio?qsTr("Stable Audio 3 is instrumental only. Choose a different model for vocals. Your lyrics stay in the draft."):qsTr("Generate music without vocals. Your lyrics stay in the draft.")
    }
    RowLayout {
        visible:!dialog.instrumental
        Layout.fillWidth:true
        Txt{Layout.fillWidth:true;text:qsTr("Vocal language")}
        Pick {
            value:dialog.language
            menuWidth:232
            items:["unknown","en","es","fr","de","ja","ko","zh","ar","az","bg","bn","ca","cs","da","el","fa","fi","he","hi","hr","ht","hu","id",
                  "is","it","la","lt","ms","ne","nl","no","pa","pl","pt","ro","ru","sa","sk","sr","sv","sw","ta","te","th","tl","tr","uk","ur","vi","yue"]
                  .map(c=>({key:c,label:c==="unknown"?qsTr("Automatic"):Qt.locale(c).nativeLanguageName+" · "+c}))
            onSelected:k=>dialog.language=k
        }
    }
    RowLayout{
        Layout.fillWidth:true
        visible:!dialog.instrumental
        Pick{
            objectName:"insertSection";symbol:"plus";placeholder:qsTr("Section")
            items:[{key:"Intro",label:qsTr("Intro")},{key:"Verse",label:qsTr("Verse")},{key:"Pre-Chorus",label:qsTr("Pre-chorus")},
                   {key:"Chorus",label:qsTr("Chorus")},{key:"Bridge",label:qsTr("Bridge")},{key:"Instrumental",label:qsTr("Instrumental")},
                   {key:"Outro",label:qsTr("Outro")}]
            onSelected:k=>dialog.insertSection(k)
        }
        Btn{objectName:"sectionUp";symbol:"arrow-up";hint:qsTr("Move section up");enabled:dialog.section>0;onClicked:dialog.shift(-1)}
        Btn{objectName:"sectionDown";symbol:"arrow-down";hint:qsTr("Move section down");enabled:dialog.section>=0&&dialog.section<dialog.sections.length-1;onClicked:dialog.shift(1)}
        Item{Layout.fillWidth:true}
        Btn{
            objectName:"draftWords";text:qsTr("Draft lyrics");symbol:"wand-sparkles";iconColor:ui.active
            onClicked:assistDialog.show("lyrics")
        }
    }
    Memo {
        id:words;objectName:"words";visible:!dialog.instrumental
        Layout.fillWidth:true
        Layout.preferredHeight:Math.min(win.height*0.38,350)
        placeholder:qsTr("Write or paste your lyrics. Use [Verse] and [Chorus] to mark sections.")
    }
    Txt {visible:!dialog.instrumental;Layout.alignment:Qt.AlignRight;text:words.text.length+" / 4095";font.pixelSize:ui.sm;color:words.text.length>=4096?ui.danger:ui.muted}
}
