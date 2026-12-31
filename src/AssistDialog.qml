pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"assistDialog"
    targetWidth:ui.px(forPrompt?656:608)
    heading:setup?qsTr("Prompt writer"):tags?qsTr("Suggest tags"):drafting?qsTr("Draft lyrics"):qsTr("Enhance prompt")
    property string mode:"prompt"
    readonly property bool setup:mode==="settings"
    readonly property bool enhancing:mode==="prompt"
    readonly property bool forPrompt:setup||enhancing
    readonly property var missing:forPrompt?promptWriter.missing:null
    readonly property bool installing:forPrompt&&podcast.action==="installWriter"
    property bool large:false
    property bool useRouter:false
    property string writer:backend.status.writer||"openrouter/free"
    readonly property bool router:forPrompt?promptWriter.cloud:!tags&&useRouter
    readonly property string remote:forPrompt?promptWriter.selectedModel:writer
    readonly property var connection:accounts.state("openrouter")
    readonly property var writerRate:router?routerPicker.catalog.find(m=>m.id===remote):null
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
    property string writingWith:""
    property string suggestedBy:""
    readonly property bool tags:mode==="tags"
    readonly property bool drafting:mode==="lyrics"
    readonly property bool has:!!result
    readonly property var track:tags?win.findTrack(editor.trackId):null
    readonly property var installed:backend.status.assistant||{}
    readonly property bool nativeModel:large?!!installed.nativeLarge:!!installed.nativeSmall
    readonly property bool ready:router?!!connection.configured&&!connection.busy:forPrompt?promptWriter.ready:
        (large?!!installed.large:!!installed.small)&&(!tags||nativeModel||win.models.some(m=>m.id==="turbo"&&m.ready))
    readonly property bool needsModel:!router&&!has&&!ready
    readonly property bool localBusy:enhancing&&!router&&!busy&&!has&&
        (!!backend.mediaJobs||!!win.running||!!win.installingId||!!win.coverRendering||podcast.busy)
    readonly property string missingGenre:{
        if(!has||!enhancing)return ""
        const before=ui.genreWords(idea.text)
        const after=ui.genreWords(output.text)
        const style=(backend.status.genres||[]).find(g=>g!=="Instrumental"&&before.includes(ui.genreWords(g)))
        return style&&!after.includes(ui.genreWords(style))?style:""
    }
    // Preserve concrete details such as a 909 kick or a 7/8 meter. Let users
    // edit the suggestion instead of silently substituting a different sound.
    readonly property string missingDetails:{
        if(!has||!enhancing)return ""
        const details=s=>s.match(/\b(?:[1-9]\d?\/\d{1,2}|\d{2,4})\b/g)||[]
        const after=details(output.text)
        return [...new Set(details(idea.text).filter(d=>!after.includes(d)))].slice(0,4).join(", ")
    }
    readonly property string combined:!has?"":drafting&&append&&lyricsDialog.draftLyrics.trim()?lyricsDialog.draftLyrics.trim()+"\n\n"+output.text.trim():output.text.trim()
    readonly property int size:ui.characters(combined).length
    readonly property int limit:{
        if(drafting)return 4095
        if(result?.captionLimit==null)return 2000
        const extra=ui.characters(ui.musicCaption(combined,compose.genre)).length-size
        return Math.max(0,Math.min(2000,result.captionLimit-extra))
    }
    readonly property bool validIdea:!!idea.text.trim()&&ui.characters(idea.text.trim()).length<=2000
    readonly property string trackDetails:[compose.genre,compose.bpm?qsTr("%1 BPM").arg(compose.bpm):"",
        compose.keyName,ui.time(compose.seconds),compose.instrumental?qsTr("Instrumental"):qsTr("Vocals")].filter(Boolean).join("  ·  ")
    function show(kind) {
        if(visible)return
        mode=kind
        if(forPrompt)promptWriter.begin()
        if(router)accounts.check("openrouter")
        token=0;busy=false;result=null;issue="";tempo=false;key=false;genre=false;writingWith="";suggestedBy=""
        append=drafting&&!!lyricsDialog.draftLyrics.trim()
        large=!!installed.large&&(!installed.small||compose.modelId==="gguf-xl-sft"||tags&&!!installed.nativeLarge&&!installed.nativeSmall)
        idea.text=compose.prompt
        output.text="";initial="";tagField.text="";initialTags=""
        open()
        // Opening the writer settings or a cloud draft never sends a request.
        if(enhancing&&validIdea&&!router&&ready&&!localBusy)run()
    }
    function chooseWriter(k){
        if(forPrompt)promptWriter.choice=k
        else{
            useRouter=k==="router"
            if(!router)large=k==="large"
        }
        if(router)accounts.check("openrouter")
        issue=""
    }
    function apiKey(){
        if(settingsDialog.visible){
            settingsDialog.pane=3
            close()
        }else settingsDialog.show(3)
    }
    function chooseRemote(){
        if(!forPrompt){routerPicker.show();return}
        routerPicker.show(remote,id=>{
            promptWriter.choice="openrouter"
            promptWriter.remote=id
            dialog.issue=""
        })
    }
    function run(){
        if(busy||!ready||setup||(!tags&&!validIdea))return
        busy=true;issue=""
        writingWith=enhancing?promptWriter.name(promptWriter.idForRequest):""
        token=++win.operation
        const task=enhancing?promptWriter.task(idea.text):
            router?{kind:"router",request:{model:writer,prompt:idea.text.trim(),draft:true,
            language:lyricsDialog.language,allow_cloud:true}}:tags?{kind:"suggest",id:editor.trackId,large:large}:
            {kind:"writing",prompt:idea.text.trim(),draft:true,large:large,lyrics:"",language:lyricsDialog.language}
        backend.request({op:"local",token:token,task:task})
    }
    function cancel(){
        if(!busy)return
        backend.request({op:"stopLocal",token:token})
        busy=false;token=0
    }
    function receive(data){
        tempo=false;key=false
        result=data
        suggestedBy=writingWith
        initial=drafting?data.lyrics:data.caption
        output.text=initial
        if(tags){
            genre=!!data.genre&&!editor.fields.genre
            initialTags=data.tags.join(", ")
            tagField.text=initialTags
        }
    }
    function fit(){
        if(limit<=0)return
        const chars=ui.characters(output.text.trim())
        function shorten(maximum){
            const clip=chars.slice(0,maximum).join("")
            const end=Math.max(clip.lastIndexOf("."),clip.lastIndexOf("!"),clip.lastIndexOf("?"))
            const space=clip.lastIndexOf(" ")
            return (end>clip.length*0.65?clip.slice(0,end+1):space>clip.length*0.65?clip.slice(0,space):clip).trim()
        }
        let text=shorten(limit)
        // Finishing at a word or sentence can remove the only genre mention.
        // Account for the prefix Studio will then send to the generator.
        if(result?.captionLimit!=null&&ui.characters(ui.musicCaption(text,compose.genre)).length>result.captionLimit)
            text=shorten(Math.max(0,result.captionLimit-ui.characters(compose.genre.trim()+", ").length))
        output.text=text
    }
    function use(){
        if(tags){
            editor.addSuggestions(genre?result.genre:"",tagField.text)
        }else if(drafting){
            lyricsDialog.draftLyrics=combined
        }else{
            const before={prompt:compose.prompt,bpm:compose.bpm,key:compose.keyName}
            compose.prompt=combined
            if(tempo)compose.bpm=result.bpm
            if(key)compose.keyName=result.key
            const applied={prompt:compose.prompt,bpm:compose.bpm,key:compose.keyName}
            if(applied.prompt!==before.prompt||applied.key!==before.key||applied.bpm!==before.bpm)
                win.notice(qsTr("Prompt updated"),qsTr("Undo"),()=>{
                    if(compose.prompt!==applied.prompt||compose.bpm!==applied.bpm||compose.keyName!==applied.key){
                        win.notice(qsTr("The draft has newer edits. They’ve been kept."))
                        return
                    }
                    compose.prompt=before.prompt
                    compose.bpm=before.bpm
                    compose.keyName=before.key
                })
        }
        close()
    }
    onAboutToHide:cancel()
    onOpened:if(!tags&&!setup&&!idea.text)idea.editor.forceActiveFocus()
    onClosed:mode="prompt"
    protect:installing||(!busy&&has&&(tags?initialTags!==tagField.text:initial!==output.text))
    onDismiss:if(!installing)win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Discard"),()=>dialog.close())
    confirmText:busy?qsTr("Working…"):needsModel?(missing?qsTr("Set up"):qsTr("Local models")):
        setup?qsTr("Use writer"):needsKey?qsTr("Add API key"):missingGenre?qsTr("Use new style"):has?qsTr("Apply"):router?qsTr("Send to OpenRouter"):heading
    confirmIcon:needsModel?(missing?"download":"layers"):has||setup?"check":"wand-sparkles"
    cancelText:installing?"":busy?qsTr("Stop"):qsTr("Cancel")
    canAccept:!installing&&!busy&&(needsModel?(!missing||!podcast.busy):setup||needsKey||
        (has?(tags?genre||!!tagField.text.trim():!!output.text.trim()&&size<=limit):
            ready&&!localBusy&&(tags?!!track:validIdea)))
    onAccepted:{
        if(!canAccept)return
        if(needsModel){
            if(missing)podcast.installWriter(missing,message=>issue=message)
            else if(settingsDialog.visible){settingsDialog.pane=1;close()}
            else settingsDialog.showAce()
        }else if(setup){promptWriter.save();close()}
        else if(needsKey)apiKey()
        else if(has)use()
        else run()
    }
    extraText:missing?.url&&!has?qsTr("Model terms"):has&&!busy&&ready&&(tags||validIdea)?
        (router?(result.model?qsTr("Send again"):qsTr("Send to OpenRouter")):qsTr("Try again")):""
    extraIcon:missing?.url&&!has?"external-link":"rotate-ccw"
    onExtra:{
        if(missing?.url&&!has){Qt.openUrlExternally(missing.url);return}
        if(protect)win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Discard"),()=>dialog.run())
        else run()
    }
    Connections {
        target:backend
        function onFailed(message){if(dialog.busy){dialog.busy=false;dialog.token=0}}
        function onEventReceived(e){
            if(!dialog.visible||!dialog.busy||e.token!==dialog.token||e.event!=="localResult")return
            dialog.busy=false
            dialog.token=0
            if(e.error)dialog.issue=e.error
            else dialog.receive(e.value)
        }
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(12)
        Cover{visible:dialog.tags;edge:ui.px(45);meta:dialog.track?dialog.track.meta:null}
        ColumnLayout{
            Layout.fillWidth:true;spacing:ui.px(4)
            Txt{
                objectName:"enhanceTarget"
                Layout.fillWidth:true;font.weight:Font.DemiBold
                text:dialog.setup?qsTr("Text model"):dialog.enhancing?
                    qsTr("For %1").arg(compose.modelInfo?.name||ui.model(compose.modelId)):
                    dialog.track?dialog.track.meta.title:dialog.router?"OpenRouter":"ACE-Step 5Hz"
            }
            Txt{
                Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm;wrapMode:Text.Wrap
                visible:!dialog.setup
                text:dialog.enhancing?dialog.trackDetails:dialog.tags?qsTr("Analyze up to one minute of audio locally."):
                    dialog.router?qsTr("Only the idea below and language are shared. Charges may apply."):qsTr("Local writing suggestions. You choose what to keep.")
            }
        }
        Pick{
            objectName:"assistantModel"
            enabled:!dialog.busy&&!dialog.installing
            Layout.maximumWidth:dialog.width*(dialog.setup?0.63:0.48)
            text:dialog.forPrompt&&promptWriter.choice==="follow"&&!dialog.setup?
                promptWriter.name(promptWriter.follow):chosen?.label||""
            value:dialog.forPrompt?promptWriter.choice:dialog.router?"router":dialog.large?"large":"small"
            menuWidth:ui.px(dialog.forPrompt?310:227)
            items:dialog.forPrompt?(dialog.has?promptWriter.retryItems:promptWriter.items):
                [{key:"small",label:"5Hz · 0.6B",disabled:!dialog.installed.small},{key:"large",label:dialog.installed.nativeLarge?"5Hz · 4B":"5Hz · 1.7B",disabled:!dialog.installed.large}]
                .concat(dialog.tags?[]:[{key:"router",label:"OpenRouter",icon:"cloud",color:ui.pink}])
            onSelected:k=>dialog.chooseWriter(k)
        }
    }
    RowLayout {
        Layout.fillWidth:true
        visible:dialog.router
        Btn {
            objectName:"chooseWriter";Layout.fillWidth:true
            enabled:!dialog.busy
            symbol:"cloud";iconColor:ui.pink;kind:"outline";arrow:true
            text:dialog.remote
            onClicked:dialog.chooseRemote()
        }
        Btn {symbol:"chart-column";hint:qsTr("API usage");onClicked:usageDialog.show()}
        Btn {symbol:"key-round";hint:qsTr("Cloud API keys");onClicked:dialog.apiKey()}
    }
    Txt {
        objectName:"writerRate"
        visible:!!dialog.writerRate && !dialog.busy
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm
        color:dialog.writerRate?.free?ui.green:ui.muted
        text:dialog.writerRate?qsTr("Input / output per million tokens")+"  ·  "+routerPicker.cost(dialog.writerRate):""
    }
    Txt {
        objectName:"enhanceDisclosure"
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.soft
        visible:dialog.forPrompt&&!dialog.busy&&(dialog.setup||dialog.router||!!dialog.missing)
        text:dialog.missing?qsTr("Setup checks existing files first. Allow up to %1 for the download.").arg(ui.modelSize(dialog.missing.downloadBytes||dialog.missing.bytes||0))+
                (dialog.missing.id==="neutrino-2"?"  "+qsTr("NVIDIA CUDA required"):""):
            dialog.router?qsTr("OpenRouter receives your prompt, music model and track settings when you send. Lyrics and audio stay local. Charges may apply."):
            promptWriter.choice==="follow"&&promptWriter.linked?
                qsTr("Enhance follows the title writer, currently %1. Choose a different model here to set it separately.").arg(promptWriter.name(promptWriter.follow)):
                qsTr("Enhance uses this writer locally and unloads it after each suggestion. Your music model stays selected.")
    }
    PodcastProgress {desk:podcast;visible:dialog.installing;Layout.fillWidth:true}
    Tagline {Layout.fillWidth:true;visible:dialog.enhancing&&dialog.has;text:qsTr("Your prompt")}
    Memo {
        id:idea;objectName:"idea";Layout.fillWidth:true;enabled:!dialog.busy
        visible:!dialog.tags&&!dialog.setup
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
        Txt{anchors.centerIn:parent;color:ui.active;text:dialog.tags?qsTr("Listening to the recording…"):dialog.enhancing?qsTr("Writing with %1…").arg(dialog.writingWith):qsTr("Writing a suggestion…")}
    }
    Txt{
        visible:!!text;Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.orange;font.pixelSize:ui.sm
        objectName:"writingIssue"
        text:dialog.issue||(dialog.installing||dialog.missing?"":dialog.localBusy?qsTr("A local task is running. Wait for it to finish or choose a different writer."):
            dialog.enhancing&&!dialog.validIdea&&!!idea.text.trim()?qsTr("Keep the prompt within 2,000 characters."):dialog.router?(dialog.connection.error||(!dialog.connection.configured&&!dialog.connection.busy?qsTr("Add your OpenRouter key in Settings → Cloud."):"")):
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
        Txt {
            objectName:"detailChange"
            visible:!!dialog.missingDetails
            Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.orange;font.pixelSize:ui.sm
            text:qsTr("The suggestion leaves out %1. Check the details before applying it.").arg(dialog.missingDetails)
        }
        RowLayout{
            Layout.fillWidth:true
            Tagline{
                Layout.fillWidth:true
                text:dialog.tags?qsTr("Audio description"):dialog.enhancing&&dialog.suggestedBy?
                    qsTr("Suggestion from %1").arg(dialog.suggestedBy):qsTr("Suggestion")
            }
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
            Layout.fillWidth:true;visible:dialog.mode==="prompt"&&dialog.result?.bpm>=30&&dialog.result?.bpm<=300&&dialog.result?.bpm!==compose.bpm
            text:qsTr("Set tempo to %1 BPM").arg(dialog.result?.bpm||0)
            on:dialog.tempo;onToggledTo:v=>dialog.tempo=v
        }
        Flip{
            objectName:"applyKey"
            Layout.fillWidth:true;visible:dialog.mode==="prompt"&&!!dialog.result?.key&&dialog.result.key.length<20&&dialog.result.key!==compose.keyName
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
