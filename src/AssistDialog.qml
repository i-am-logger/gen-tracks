pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"assistDialog"
    targetWidth:ui.px(608)
    heading:tags?qsTr("Suggest tags"):drafting?qsTr("Draft lyrics"):qsTr("Enhance prompt")
    property string mode:"prompt"
    property bool large:false
    property bool useRouter:false
    property string writer:backend.status.writer||"openrouter/free"
    readonly property bool router:!tags&&useRouter
    readonly property var connection:accounts.state("openrouter")
    readonly property var writerRate:router?routerPicker.catalog.find(m=>m.id===writer):null
    readonly property bool needsKey:router&&!has&&!connection.configured&&!connection.busy
    property bool busy:false
    property bool tempo:false
    property bool key:false
    property bool append:false
    property bool genre:false
    property string issue:""
    property int token:0
    property var result:null
    property string initial:""
    property string initialTags:""
    readonly property bool tags:mode==="tags"
    readonly property bool drafting:mode==="lyrics"
    readonly property bool has:!!result
    readonly property var track:tags?win.findTrack(editor.trackId):null
    readonly property var installed:backend.status.assistant||{}
    readonly property bool nativeModel:large?!!installed.nativeLarge:!!installed.nativeSmall
    readonly property bool ready:router?!!connection.configured:(large?!!installed.large:!!installed.small)
        &&(!tags||nativeModel||win.models.some(m=>m.id==="turbo"&&m.ready))
    readonly property bool needsModel:!router&&!has&&!ready
    readonly property string missingGenre:{
        if(!has||mode!=="prompt")return ""
        const before=ui.genreWords(idea.text)
        const after=ui.genreWords(output.text)
        const style=(backend.status.genres||[]).find(g=>g!=="Instrumental"&&before.includes(ui.genreWords(g)))
        return style&&!after.includes(ui.genreWords(style))?style:""
    }
    readonly property string combined:!has?"":drafting&&append&&lyricsDialog.draftLyrics.trim()?lyricsDialog.draftLyrics.trim()+"\n\n"+output.text.trim():output.text.trim()
    readonly property int limit:drafting?4095:compose.modelId==="flash"||compose.miniMax||compose.stableAudio||compose.cloud?2000:511
    readonly property int size:{
        const genre=compose.genre.trim()
        const caption=!drafting&&compose.modelId!=="flash"&&!compose.miniMax&&!compose.stableAudio?ui.musicCaption(combined,genre):combined
        return Array.from(caption).length
    }
    function show(kind) {
        mode=kind
        if(router)accounts.check("openrouter")
        token=0;busy=false;result=null;issue="";tempo=false;key=false;genre=false
        append=drafting&&!!lyricsDialog.draftLyrics.trim()
        large=!!installed.large&&(!installed.small||compose.modelId==="gguf-xl-sft"||tags&&!!installed.nativeLarge&&!installed.nativeSmall)
        idea.text=compose.prompt
        output.text="";initial="";tagField.text="";initialTags=""
        open()
    }
    function run(){
        if(busy||!ready)return
        busy=true;issue=""
        token=++win.operation
        const task=router?{kind:"router",request:{model:writer,prompt:idea.text.trim(),draft:drafting,
            language:drafting?lyricsDialog.language:compose.language,allow_cloud:true}}:tags?{kind:"suggest",id:editor.trackId,large:large}:
            {kind:"writing",prompt:idea.text.trim(),draft:drafting,large:large,
             lyrics:drafting||compose.instrumental?"":compose.lyrics,
             language:drafting?lyricsDialog.language:compose.language}
        backend.request({op:"local",token:token,task:task})
    }
    function cancel(){
        if(!busy)return
        backend.request({op:"stopLocal",token:token})
        busy=false;token=0
    }
    function receive(data){
        result=data
        initial=drafting?data.lyrics:data.caption
        output.text=initial
        if(tags){
            genre=!!data.genre&&!editor.fields.genre
            initialTags=data.tags.join(", ")
            tagField.text=initialTags
        }
    }
    function fit(){
        const allowed=Array.from(output.text.trim()).length-(size-limit)
        if(allowed<=0)return
        const clip=Array.from(output.text.trim()).slice(0,allowed).join("")
        const end=Math.max(clip.lastIndexOf("."),clip.lastIndexOf("!"),clip.lastIndexOf("?"))
        const space=clip.lastIndexOf(" ")
        output.text=(end>clip.length*0.65?clip.slice(0,end+1):space>clip.length*0.65?clip.slice(0,space):clip).trim()
    }
    function use(){
        if(tags){
            editor.addSuggestions(genre?result.genre:"",tagField.text)
        }else if(drafting){
            lyricsDialog.draftLyrics=combined
        }else{
            compose.prompt=combined
            if(tempo)compose.bpm=result.bpm
            if(key)compose.keyName=result.key
        }
        close()
    }
    onAboutToHide:cancel()
    onOpened:if(!tags&&!idea.text)idea.editor.forceActiveFocus()
    onClosed:mode="prompt"
    protect:!busy&&has&&(tags?initialTags!==tagField.text:initial!==output.text)
    onDismiss:win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Discard"),()=>dialog.close())
    confirmText:busy?qsTr("Working…"):needsModel?qsTr("Local models"):needsKey?qsTr("Add API key"):missingGenre?qsTr("Use new style"):has?qsTr("Apply"):router?qsTr("Send to OpenRouter"):heading
    confirmIcon:needsModel?"layers":has?"check":"wand-sparkles"
    cancelText:busy?qsTr("Stop"):qsTr("Cancel")
    canAccept:needsKey||(!busy&&needsModel)||(!busy&&(has||ready)&&(has?(tags?genre||!!tagField.text.trim():!!output.text.trim()&&size<=limit):
        tags?!!track:!!idea.text.trim()&&idea.text.length<=2000))
    onAccepted:if(needsModel)settingsDialog.showAce();else if(needsKey)settingsDialog.show(3);else if(has)use();else run()
    extraText:has&&!busy&&ready?(router?qsTr("Send again"):qsTr("Try again")):""
    extraIcon:"rotate-ccw"
    onExtra:if(protect)win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Discard"),()=>dialog.run());else run()
    Connections {
        target:backend
        function onFailed(message){dialog.busy=false}
        function onEventReceived(e){
            if(!dialog.visible||e.token!==dialog.token||e.event!=="localResult")return
            dialog.busy=false
            if(e.error)dialog.issue=e.error
            else dialog.receive(e.value)
        }
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(12)
        Cover{visible:dialog.tags;edge:ui.px(45);meta:dialog.track?dialog.track.meta:null}
        ColumnLayout{
            Layout.fillWidth:true
            Txt{Layout.fillWidth:true;font.weight:Font.DemiBold;text:dialog.track?dialog.track.meta.title:dialog.router?"OpenRouter":"ACE-Step 5Hz"}
            Txt{Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm;wrapMode:Text.Wrap
                text:dialog.tags?qsTr("Analyze up to one minute of audio locally."):dialog.router?qsTr("Only the idea below and language are shared. Charges may apply."):qsTr("Local writing suggestions. You choose what to keep.")}
        }
        Pick{
            objectName:"assistantModel"
            enabled:!dialog.busy
            value:dialog.router?"router":dialog.large?"large":"small"
            menuWidth:ui.px(227)
            items:[{key:"small",label:"5Hz · 0.6B",disabled:!dialog.installed.small},{key:"large",label:dialog.installed.nativeLarge?"5Hz · 4B":"5Hz · 1.7B",disabled:!dialog.installed.large}]
                .concat(dialog.tags?[]:[{key:"router",label:"OpenRouter",icon:"cloud",color:ui.pink}])
            onSelected:k=>{
                dialog.useRouter=k==="router"
                if(dialog.router)accounts.check("openrouter")
                else dialog.large=k==="large"
                dialog.issue=""
            }
        }
    }
    RowLayout {
        Layout.fillWidth:true
        visible:dialog.router
        Btn {
            objectName:"chooseWriter";Layout.fillWidth:true
            enabled:!dialog.busy
            symbol:"wand-sparkles";iconColor:ui.pink;kind:"outline";arrow:true
            text:dialog.writer
            onClicked:routerPicker.show()
        }
        Btn {symbol:"chart-column";hint:qsTr("API usage");onClicked:usageDialog.show()}
        Btn {symbol:"key-round";hint:qsTr("Cloud API keys");onClicked:settingsDialog.show(3)}
    }
    Txt {
        objectName:"writerRate"
        visible:!!dialog.writerRate && !dialog.busy && !dialog.has
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm
        color:dialog.writerRate?.free?ui.green:ui.muted
        text:dialog.writerRate?qsTr("Input / output per million tokens")+"  ·  "+routerPicker.cost(dialog.writerRate):""
    }
    Memo {
        id:idea;objectName:"idea";Layout.fillWidth:true;enabled:!dialog.busy
        visible:!dialog.tags
        implicitHeight:ui.px(dialog.has?78:124)
        placeholder:dialog.drafting?qsTr("Describe the story, point of view and mood…"):qsTr("Describe the sound, mood, and instruments…")
    }
    Rectangle {
        visible:dialog.busy
        Layout.fillWidth:true;implicitHeight:ui.px(46);clip:true;radius:ui.radius;color:ui.selected
        Rectangle{
            visible:win.motion;color:ui.active;width:parent.width/3;height:2;anchors.bottom:parent.bottom
            NumberAnimation on x{
                running:win.motion&&dialog.visible&&dialog.busy;loops:Animation.Infinite;duration:1550
                from:-dialog.width/3;to:dialog.width;easing.type:Easing.InOutSine
            }
        }
        Txt{anchors.centerIn:parent;color:ui.active;text:dialog.tags?qsTr("Listening to the recording…"):qsTr("Writing a suggestion…")}
    }
    Txt{
        visible:!!text;Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.orange;font.pixelSize:ui.sm
        text:dialog.issue||(dialog.router?(dialog.connection.error||(dialog.needsKey?qsTr("Add your OpenRouter key in Settings → Cloud."):"")):
                !dialog.ready?qsTr("Set up an ACE-Step GGUF model to use local suggestions."):"")
    }
    ColumnLayout {
        Layout.fillWidth:true;visible:dialog.has&&!dialog.busy;spacing:ui.px(10)
        Txt {
            objectName:"styleChange"
            visible:!!dialog.missingGenre
            Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.orange;font.pixelSize:ui.sm
            text:qsTr("This suggestion leaves out %1. Edit the text or try again to keep that style.").arg(dialog.missingGenre)
        }
        RowLayout{
            Layout.fillWidth:true
            Tagline{Layout.fillWidth:true;text:dialog.tags?qsTr("Audio description"):qsTr("Suggestion")}
            Txt{
                visible:!dialog.tags;text:dialog.size+" / "+dialog.limit
                color:dialog.size>dialog.limit?ui.danger:ui.muted;font.pixelSize:ui.sm
            }
            Btn{objectName:"fitSuggestion";symbol:"scissors";visible:!dialog.tags&&!dialog.drafting&&dialog.size>dialog.limit;text:qsTr("Fit prompt");onClicked:dialog.fit()}
            Btn{symbol:"copy";hint:qsTr("Copy");onClicked:{backend.copy(output.text);win.notice(qsTr("Copied"))}}
        }
        Txt {
            objectName:"textUsage"
            visible:!!dialog.result?.model
            Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm
            text:visible?[dialog.result.model,dialog.result.tokens!=null?qsTr("%1 tokens").arg(dialog.result.tokens):"",
                dialog.result.cost!=null?accounts.price(dialog.result.cost*100):""].filter(Boolean).join("  ·  "):""
        }
        Memo{
            id:output;objectName:"suggestion";Layout.fillWidth:true
            implicitHeight:ui.px(dialog.drafting?216:142)
            editor.readOnly:dialog.tags
        }
        Flip{
            objectName:"applyTempo"
            Layout.fillWidth:true;visible:dialog.mode==="prompt"&&dialog.result?.bpm>=30&&dialog.result?.bpm<=300
            text:qsTr("Set tempo to %1 BPM").arg(dialog.result?.bpm||0)
            on:dialog.tempo;onToggledTo:v=>dialog.tempo=v
        }
        Flip{
            objectName:"applyKey"
            Layout.fillWidth:true;visible:dialog.mode==="prompt"&&!!dialog.result?.key&&dialog.result.key.length<20
            text:qsTr("Set key to %1").arg(dialog.result?.key||"")
            on:dialog.key;onToggledTo:v=>dialog.key=v
        }
        Flip {
            Layout.fillWidth:true;visible:dialog.drafting&&!!lyricsDialog.draftLyrics.trim()
            text:qsTr("Append to existing lyrics");on:dialog.append;onToggledTo:v=>dialog.append=v
        }
        Flip{
            objectName:"applyGenre";Layout.fillWidth:true;visible:dialog.tags&&!!dialog.result?.genre
            text:qsTr("Set genre to %1").arg(dialog.result?.genre||"")
            on:dialog.genre;onToggledTo:v=>dialog.genre=v
        }
        Tagline{visible:dialog.tags;text:qsTr("Tags to add")}
        Field{id:tagField;objectName:"suggestedTags";Layout.fillWidth:true;visible:dialog.tags;placeholderText:qsTr("Separate tags with commas")}
    }
}
