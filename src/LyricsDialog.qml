import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"lyricsDialog"
    heading:qsTr("Vocals & lyrics")
    targetWidth:ui.px(570)
    property bool instrumental:true
    property string language:"en"
    function show() {
        instrumental=compose.instrumental;language=compose.language;words.text=compose.lyrics;open()
    }
    protect:instrumental!==compose.instrumental||language!==compose.language||words.text!==compose.lyrics
    confirmText:qsTr("Apply")
    canAccept:instrumental || (words.text.trim().length>0 && words.text.length<4096)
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
        Btn {objectName:"withVocals";Layout.fillWidth:true;symbol:"mic";text:qsTr("With vocals");active:!dialog.instrumental;kind:"outline";onClicked:{dialog.instrumental=false;words.editor.forceActiveFocus()}}
    }
    Txt {
        visible:dialog.instrumental
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted
        text:qsTr("Generate music without vocals. Your lyrics stay in the draft.")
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
    Tagline {visible:!dialog.instrumental;text:qsTr("Lyrics")}
    Memo {
        id:words;objectName:"words";visible:!dialog.instrumental
        Layout.fillWidth:true
        Layout.preferredHeight:Math.min(win.height*0.38,350)
        placeholder:qsTr("Write or paste your lyrics. Use [Verse] and [Chorus] to mark sections.")
    }
    Txt {visible:!dialog.instrumental;Layout.alignment:Qt.AlignRight;text:words.text.length+" / 4095";font.pixelSize:ui.sm;color:words.text.length>=4096?ui.danger:ui.muted}
}
