pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"trackTitles"
    targetWidth:ui.px(658)
    heading:setup?qsTr("Title writer"):automatic?(naming?qsTr("Naming tracks"):qsTr("Name tracks with OpenRouter?")):qsTr("Track titles")
    gap:ui.px(12)
    property string mode:""
    property var rows:[]
    property var names:[]
    property var kept:[]
    property var instant:[]
    // Defaults are saved with the library. A one-off choice while reviewing
    // a selection does not change how the next batch is named.
    property string preference:"auto"
    property string defaultRemote:"openrouter/free"
    property string choice:"auto"
    property string remote:"openrouter/free"
    property string issue:""
    property bool submitting:false
    property bool skipping:false
    property int token:0
    property var pending:null
    property var requested:[]
    property string suggestedBy:""
    property string requesting:""
    readonly property bool busy:token!==0
    readonly property bool library:mode==="library"
    readonly property bool setup:mode==="settings"
    readonly property bool automatic:mode==="prepare"
    // Keep the progress view while the modal fades out. A completed
    // local request must never briefly show cloud consent or key controls.
    readonly property bool naming:automatic&&(!cloud||requesting!=="")
    readonly property bool review:!setup&&!automatic
    readonly property bool small:width<ui.px(560)
    readonly property var catalog:podcast.localWriters.filter(w=>w.titles)
    readonly property var writers:catalog.filter(w=>w.ready)
    readonly property var missing:setup?catalog.find(w=>!w.ready&&w.id===choice):null
    readonly property bool installing:setup&&podcast.action==="installWriter"
    readonly property var preferred:writers.find(w=>w.id==="qwen3-4b")||
        writers.find(w=>w.id==="llama-3.2-3b")||writers[0]
    readonly property var writerOptions:[
        {key:"auto",label:qsTr("Auto")+" · "+(preferred?.name||qsTr("Instant")),icon:"sparkles",sub:qsTr("Local only")},
        ...writers.map(w=>({key:w.id,label:w.name,icon:"monitor",sub:qsTr("Local")})),
        {key:"openrouter",label:"OpenRouter",icon:"cloud",sub:qsTr("Choose an API model")},
        {key:"instant",label:qsTr("Instant"),icon:"zap",sub:qsTr("No model needed")},
        ...(setup?catalog.filter(w=>!w.ready).map(w=>({key:w.id,label:w.name,icon:"download",
            sub:qsTr("Download %1").arg(ui.modelSize(w.downloadBytes||w.bytes||0))})):[])
    ]
    readonly property string settingLabel:preference==="openrouter"?"OpenRouter · "+defaultRemote:
        writerOptions.find(w=>w.key===preference)?.label||qsTr("Instant")
    readonly property bool cloud:choice==="openrouter"
    readonly property var account:accounts.state("openrouter")
    readonly property var rate:cloud?routerPicker.catalog.find(m=>m.id===remote):null
    readonly property string writer:cloud?"openrouter":choice==="auto"?(preferred?.id||""):
        writers.find(w=>w.id===choice)?.id||""
    readonly property string writerName:cloud?remote:writers.find(w=>w.id===writer)?.name||qsTr("Instant")
    readonly property string disclosure:qsTr("OpenRouter may receive text from the prompts, genre, lyrics and arrangement notes. One text request may cost money. No audio is sent for naming.")
    readonly property string send:account.configured?qsTr("Send to OpenRouter"):qsTr("Add API key")
    readonly property var preferenceState:({writer:preference,model:defaultRemote})
    function restore(saved){
        preference=typeof saved?.writer==="string"?saved.writer:"auto"
        defaultRemote=typeof saved?.model==="string"?saved.model:"openrouter/free"
    }
    function settings(){begin("settings",[],true)}
    function choose(key){
        choice=key
        issue=""
        if(cloud)accounts.check("openrouter")
    }
    function apiKey(){
        if(settingsDialog.visible){
            settingsDialog.pane=3
            close()
        }else settingsDialog.show(3)
    }
    readonly property var edits:rows.map((row,i)=>({id:row.id,before:row.before,title:(names[i]||"").trim()}))
        .filter((edit,i)=>!kept[i]&&edit.title!==edit.before)
    readonly property bool duplicate:{
        const values=names.map((n,i)=>(kept[i]?rows[i].before:n).trim().toLowerCase().replace(/\s+/g," "))
        return values.some((n,i)=>n&&!kept[i]&&(values.indexOf(n)!==i||values.lastIndexOf(n)!==i))
    }
    readonly property bool invalid:names.length!==rows.length||names.some((n,i)=>!kept[i]&&!n.trim())
    readonly property bool changes:edits.length>0
    readonly property bool canReset:mode==="studio"&&compose.batchTitles.length>0
    readonly property bool hasAlternatives:instant.length>0&&instant.some((value,i)=>value!==names[i])
    protect:submitting||installing
    canAccept:!busy&&!submitting&&(setup?(!missing||!podcast.busy):(automatic?(!naming&&!!pending&&!account.busy&&!issue):!invalid&&!duplicate&&(!library||changes)))
    confirmText:setup?(missing?qsTr("Set up"):qsTr("Use writer")):automatic?(naming||issue?"":send):library?qsTr("Save titles"):qsTr("Use titles")
    confirmIcon:missing?"download":automatic?"cloud":"check"
    cancelText:installing?"":busy||naming?qsTr("Stop"):qsTr("Cancel")
    extraText:missing?.url?qsTr("Model terms"):automatic?qsTr("Use instant titles"):canReset?qsTr("Auto titles"):
        hasAlternatives&&!busy?qsTr("Reset titles"):""
    extraIcon:missing?.url?"external-link":automatic?"zap":"undo-2"
    onExtra:{
        if(missing?.url){Qt.openUrlExternally(missing.url);return}
        if(automatic){
            if(!busy){finish([]);return}
            if(!skipping){
                // Wait for the writer to release the render lock before queuing music.
                skipping=true
                backend.request({op:"stopLocal",token})
            }
            return
        }
        if(submitting||busy)return
        if(canReset){compose.batchTitles=[];close()}
        else{names=instant.slice();suggestedBy=""}
    }
    function source(r){
        return {prompt:r.prompt||"",genre:r.genre||"",lyrics:r.instrumental?"":r.lyrics||""}
    }
    function draftRows(recipe,count){
        const source=dialog.source(recipe)
        const titles=compose.batchTitles
        return Array.from({length:count},(_,i)=>({source, before:titles[i]||recipe.title||""}))
    }
    function studio(){
        if(!compose.prompt.trim()){compose.focusPrompt();return}
        begin("studio",draftRows(compose.recipe,compose.count),compose.batchTitles.length>0)
    }
    function setRows(){
        const b=djDialog.plan.brief
        return djDialog.parts.map((part,i)=>({
            source:{prompt:b.prompt||"",genre:b.genre||"",section:part.section,
                    note:b[part.section]||"",arrangement:part.arrangement||""},
            before:part.recipe.title,keep:!!djDialog.ideas[i]
        }))
    }
    function set(){begin("set",setRows(),true)}
    function eligible(t){
        return !!t&&!t.meta.trashed&&!t.dj&&(!t.meta.kind||t.meta.kind==="music")&&t.source==="generated"&&!!t.recipe?.prompt?.trim()
    }
    function saved(ids){
        const selected=[...new Set(ids)].map(id=>win.trackMap[id]).filter(t=>eligible(t))
        if(!selected.length||selected.length>100){
            win.notice(qsTr("Select 1 to 100 generated songs to suggest titles."));return
        }
        begin("library",selected.map(t=>({id:t.id,before:t.meta.title,
            source:Object.assign(source(t.recipe),{genre:t.meta.genre||t.recipe.genre||""})})),false)
    }
    function begin(kind,items,existing){
        mode=kind
        remote=defaultRemote
        choose(writerOptions.some(w=>w.key===preference)?preference:"instant")
        submitting=false
        skipping=false
        names=[]
        suggestedBy=""
        requesting=""
        instant=[]
        kept=items.map(row=>!!row.keep)
        rows=items
        if(existing){names=items.map(r=>r.before);instant=names.slice()}
        open()
        view.positionViewAtBeginning()
        if(review&&!existing)request("")
    }
    function prepare(items,done){
        const local=preference!=="openrouter"
        const available=preference==="auto"?preferred:writers.find(w=>w.id===preference)
        if(!items.some(item=>!item.keep)||preference==="instant"||
            (local&&(!available||backend.mediaJobs||win.running||win.installingId||win.coverRendering||podcast.busy))){
            done([])
            return
        }
        pending=done
        begin("prepare",items,false)
        if(!cloud)request(writer)
    }
    function finish(titles){
        const done=pending
        pending=null
        close()
        if(done)done(titles)
    }
    function request(model,consent=false){
        if(busy||submitting)return
        if(model==="openrouter"){
            if(!consent)return
            if(!account.configured){apiKey();return}
        }
        issue=""
        requested=rows.map((row,i)=>i).filter(i=>!kept[i])
        if(!requested.length)return
        requesting=model?writerName:"instant"
        token=++win.operation
        const task={kind:"titles",writer:model,sources:requested.map(i=>rows[i].source)}
        if(model==="openrouter"){task.remote=remote;task.allow_cloud=true}
        backend.request({op:"local",token,task})
    }
    function receive(event){
        token=0
        const list=event.value?.titles||[]
        if(event.error||list.length!==requested.length){
            if(automatic&&!cloud){finish([]);return}
            requesting=""
            issue=event.error||qsTr("Try suggesting titles again.")
            return
        }
        const result=rows.map((row,i)=>names[i]||row.before)
        requested.forEach((index,i)=>result[index]=list[i])
        names=result
        if(automatic){finish(duplicate||invalid?[]:names.slice());return}
        suggestedBy=requesting
        if(!instant.length)instant=names.slice()
    }
    function change(index,value){
        const next=names.slice()
        next[index]=value
        names=next
    }
    function toggle(index){
        const next=kept.slice()
        next[index]=!next[index]
        kept=next
    }
    onAboutToHide:{
        pending=null
        if(busy&&!skipping)backend.request({op:"stopLocal",token})
        token=0
    }
    onAccepted:{
        if(!canAccept)return
        if(setup){
            if(missing){podcast.installWriter(missing,message=>issue=message);return}
            preference=choice
            defaultRemote=remote
            win.saveDraft()
            close()
            return
        }
        if(automatic){request(writer,true);return}
        if(library){
            submitting=true
            backend.request({op:"edit",ids:edits.map(e=>e.id),fields:{},
                transform:{titles:edits.map(e=>({before:e.before,title:e.title}))}})
            return
        }
        const titles=names.map((name,i)=>kept[i]?rows[i].before:name.trim())
        if(mode==="set"){
            const ideas=djDialog.ideas.slice()
            titles.forEach((title,i)=>{
                if(title===rows[i].before)return
                while(ideas.length<=i)ideas.push(null)
                ideas[i]={title,arrangement:rows[i].source.arrangement}
            })
            djDialog.ideas=ideas
        }else{
            compose.title=titles.length===1?titles[0]:""
            compose.batchTitles=titles.length>1?titles:[]
        }
        close()
    }
    Connections {
        target:backend
        function onFailed(message){dialog.submitting=false}
        function onEventReceived(e){
            if(!dialog.visible)return
            if(e.event==="batchEdited"&&dialog.submitting){
                dialog.submitting=false
                dialog.close()
            }
            if(!dialog.busy||e.token!==dialog.token)return
            if(dialog.skipping){
                if(e.event==="mediaFinished"){
                    dialog.token=0
                    dialog.finish([])
                }
                return
            }
            if(e.event==="localResult")dialog.receive(e)
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.soft
        visible:!dialog.naming
        text:dialog.setup?qsTr("Choose how to name songs in Studio and DJ sets. Your own titles always take priority."):
            dialog.automatic?dialog.disclosure:
            dialog.library?qsTr("Compare each suggestion with its current title. Only checked songs will change. Files keep their names."):
            dialog.mode==="set"?qsTr("Edit the names in running order. Your arrangements and timing stay the same."):
            qsTr("Edit a title for each take. Suggestions use your prompt, genre and any lyrics.")
    }
    RowLayout {
        visible:!dialog.automatic
        Layout.fillWidth:true;spacing:ui.px(8)
        Txt {Layout.fillWidth:true;text:qsTr("Title writer");color:ui.soft;visible:!dialog.small||!dialog.review}
        Pick {
            objectName:"titleWriter"
            enabled:!dialog.busy&&!dialog.submitting&&!dialog.installing
            Layout.fillWidth:dialog.small&&dialog.review
            Layout.maximumWidth:ui.px(dialog.setup?370:270)
            value:dialog.choice
            items:dialog.writerOptions
            menuWidth:ui.px(294)
            onSelected:key=>dialog.choose(key)
        }
        Btn {
            objectName:"rewriteTitles"
            visible:dialog.review&&(!!dialog.writer||dialog.mode==="set"||dialog.canReset||(dialog.suggestedBy!==""&&dialog.suggestedBy!=="instant"))
            text:dialog.busy?qsTr("Working…"):dialog.cloud?dialog.send:qsTr("Suggest titles")
            symbol:dialog.cloud?"cloud":"wand-sparkles";ink:ui.active;kind:"subtle"
            enabled:!dialog.busy&&!dialog.submitting&&(!dialog.cloud||!dialog.account.busy)&&dialog.kept.some(k=>!k)
            onClicked:dialog.request(dialog.writer,dialog.cloud)
        }
    }
    RowLayout {
        visible:dialog.cloud&&!dialog.busy&&!dialog.naming
        Layout.fillWidth:true
        Btn {
            objectName:"chooseTitleModel"
            Layout.fillWidth:true
            kind:"outline";symbol:"cloud";iconColor:ui.pink;arrow:true
            text:dialog.remote
            onClicked:routerPicker.show(dialog.remote,id=>{dialog.remote=id;dialog.issue=""})
        }
        Btn {objectName:"titleUsage";symbol:"chart-column";hint:qsTr("API usage");onClicked:usageDialog.show()}
        Btn {objectName:"titleKey";symbol:"key-round";hint:qsTr("Cloud API keys");onClicked:dialog.apiKey()}
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm
        visible:dialog.cloud&&!dialog.busy&&!dialog.naming&&!!dialog.rate
        text:dialog.rate?qsTr("Input / output per million tokens")+"  ·  "+routerPicker.cost(dialog.rate):""
        color:dialog.rate?.free?ui.green:ui.muted
    }
    Txt {
        visible:dialog.setup||(dialog.cloud&&dialog.review&&!dialog.busy)
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
        text:dialog.missing?
            qsTr("Setup checks existing files first. Allow up to %1 for the download.").arg(ui.modelSize(dialog.missing.downloadBytes||dialog.missing.bytes||0))+
            (dialog.missing.id==="neutrino-2"?"  "+qsTr("NVIDIA CUDA required"):""):
            dialog.cloud?(dialog.setup?qsTr("Gen Tracks asks before sending text to OpenRouter. Your music model stays separate."):dialog.disclosure):
            dialog.choice==="instant"?qsTr("Use the words in your prompt and lyrics without loading a model."):
            qsTr("Use a local writer once per batch and unload it before rendering. If it’s busy or unavailable, use instant titles.")
    }
    PodcastProgress {desk:podcast;visible:dialog.installing;Layout.fillWidth:true}
    RowLayout {
        visible:dialog.naming
        Layout.fillWidth:true;spacing:ui.px(12)
        BusyIndicator {implicitWidth:ui.px(32);implicitHeight:implicitWidth;running:visible}
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            text:dialog.skipping?qsTr("Stopping…"):qsTr("Writing titles with %1…").arg(dialog.writerName)
        }
    }
    ListView {
        id:view
        visible:dialog.review
        objectName:"titleList"
        Layout.fillWidth:true
        readonly property int rowHeight:ui.px(dialog.mode==="studio"?54:72)
        Layout.preferredHeight:Math.min(Math.max(rowHeight,win.height*(win.compactHeight ? .32 : .43)),rowHeight*count)
        model:dialog.rows
        enabled:!dialog.busy&&!dialog.submitting
        clip:true
        boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ScrollBar{}
        delegate:RowLayout {
            id:row
            required property int index
            required property var modelData
            readonly property bool keep:!!dialog.kept[index]
            width:view.width-ui.px(10)
            height:view.rowHeight
            spacing:ui.px(9)
            Btn {
                visible:dialog.mode!=="studio"
                objectName:"keepTitle"+row.index
                hint:row.keep?qsTr("Use suggested title"):qsTr("Keep current title")
                symbol:row.keep?"square":"square-check-big"
                iconSize:ui.px(17)
                implicitHeight:ui.px(28)
                ink:row.keep?ui.muted:ui.active
                Accessible.role:Accessible.CheckBox
                Accessible.checked:!row.keep
                onClicked:dialog.toggle(row.index)
            }
            Txt {
                text:String(row.index+1).padStart(2,"0")
                font.pixelSize:ui.sm;color:ui.muted
                visible:!dialog.small||dialog.mode==="studio"
            }
            ColumnLayout {
                spacing:ui.px(4);Layout.fillWidth:true
                Txt {
                    visible:dialog.mode!=="studio"
                    Layout.fillWidth:true
                    text:row.modelData.before
                    font.pixelSize:ui.sm;color:ui.muted
                    ToolTip.visible:oldHover.hovered&&truncated
                    ToolTip.text:text
                    HoverHandler {id:oldHover}
                }
                Field {
                    objectName:"proposedTitle"+row.index
                    Layout.fillWidth:true;implicitHeight:ui.px(38)
                    placeholderText:dialog.busy?qsTr("Writing titles…"):qsTr("Track title")
                    text:row.keep?row.modelData.before:dialog.names[row.index]||""
                    Accessible.name:qsTr("Title for track %1").arg(row.index+1)
                    maximumLength:dialog.library?240:160
                    enabled:!row.keep
                    font.weight:Font.DemiBold
                    onActiveFocusChanged:if(activeFocus)view.positionViewAtIndex(row.index,ListView.Contain)
                    onTextEdited:dialog.change(row.index,text)
                }
            }
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm
        visible:(dialog.review&&!!text)||!!dialog.issue
        text:dialog.issue||(dialog.busy?qsTr("Writing titles…"):dialog.duplicate?qsTr("Give each track a different title."):
            dialog.library?qsTr("You can undo these changes together."):dialog.suggestedBy?
            qsTr("Suggestions from %1").arg(dialog.suggestedBy==="instant"?qsTr("Instant"):dialog.suggestedBy):"")
        color:dialog.issue||dialog.duplicate?ui.orange:dialog.busy?ui.active:ui.muted
    }
}
