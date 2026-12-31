import QtQuick

// The menu next to Enhance and Settings edit the library preference.
// Changes made while reviewing a suggestion apply to that request only.
QtObject {
    property string preference:"follow"
    property string savedModel:""
    property string choice:"follow"
    property string remote:"openrouter/free"
    readonly property var preferenceState:({writer:preference,model:savedModel})
    readonly property var ace:backend.status.assistant||{}
    readonly property string aceLarge:ace.nativeLarge?"5Hz · 4B":"5Hz · 1.7B"
    readonly property var local:trackTitles.catalog
    readonly property string autoLocal:trackTitles.preferred?.id||
        (ace.large&&(!ace.small||compose.modelId==="gguf-xl-sft")?"5hz-large":ace.small?"5hz-small":
         local.find(w=>w.id==="qwen3-4b")?.id||local[0]?.id||"")
    readonly property bool linked:trackTitles.preference==="openrouter"||local.some(w=>w.id===trackTitles.preference)||
        (trackTitles.preference==="auto"&&!!trackTitles.preferred)
    readonly property string follow:linked&&trackTitles.preference!=="auto"?trackTitles.preference:autoLocal
    readonly property string idForRequest:resolve(choice)
    readonly property bool cloud:idForRequest==="openrouter"
    readonly property bool nativeModel:idForRequest==="5hz-small"||idForRequest==="5hz-large"
    readonly property var missing:local.find(w=>w.id===idForRequest&&!w.ready)
    readonly property bool ready:cloud||available(idForRequest)
    readonly property string selectedModel:choice==="follow"?trackTitles.defaultRemote:remote
    readonly property string label:name(resolve(preference))
    readonly property string settingsLabel:(preference==="follow"&&linked?qsTr("Same as titles")+" · ":"")+
        (resolve(preference)==="openrouter"?"OpenRouter · "+
        (preference==="follow"?trackTitles.defaultRemote:savedModel||backend.status.writer||"openrouter/free"):label)
    readonly property var items:[
        ...(linked?[{key:"follow",label:qsTr("Same as titles"),sub:name(follow),
            icon:follow==="openrouter"?"cloud":"wand-sparkles"}]:[]),
        {key:"auto",label:qsTr("Auto")+" · "+name(autoLocal),icon:"sparkles",sub:qsTr("Local only")},
        ...local.filter(w=>w.ready).map(w=>({key:w.id,label:w.name,icon:"monitor",sub:qsTr("Local")})),
        ...(ace.small?[{key:"5hz-small",label:name("5hz-small"),icon:"monitor",sub:"ACE-Step"}]:[]),
        ...(ace.large?[{key:"5hz-large",label:name("5hz-large"),icon:"monitor",sub:"ACE-Step"}]:[]),
        {key:"openrouter",label:"OpenRouter",icon:"cloud",sub:qsTr("Choose an API model")},
        ...local.filter(w=>!w.ready).map(w=>({key:w.id,label:w.name,icon:"download",
            sub:qsTr("Download %1").arg(ui.modelSize(w.downloadBytes||w.bytes||0))}))
    ]
    // Keep a finished suggestion available while comparing other writers.
    // Installation is offered in setup and before the first request.
    readonly property var retryItems:items.filter(item=>{
        const id=resolve(item.key)
        return id==="openrouter"||available(id)
    })
    function resolve(id){
        if(id==="follow")return follow
        if(id==="auto")return autoLocal
        return id
    }
    function name(id){
        if(id==="5hz-large")return aceLarge
        if(id==="5hz-small")return "5Hz · 0.6B"
        if(id==="openrouter")return "OpenRouter"
        return local.find(w=>w.id===id)?.name||qsTr("Choose a model")
    }
    function available(id){
        if(id==="5hz-large")return !!ace.large
        if(id==="5hz-small")return !!ace.small
        return local.some(w=>w.id===id&&w.ready)
    }
    function restore(saved){
        preference=typeof saved?.writer==="string"?saved.writer:"follow"
        savedModel=typeof saved?.model==="string"?saved.model:""
    }
    function begin(){
        choice=items.some(m=>m.key===preference)?preference:"auto"
        remote=savedModel||backend.status.writer||"openrouter/free"
    }
    function save(){
        preference=choice
        if(choice==="openrouter")savedModel=remote
        win.saveDraft()
    }
    function task(idea){
        const vocals=!compose.instrumental
        const request={writer:idForRequest,prompt:idea.trim(),target:{
            model:compose.modelId,seconds:compose.seconds,genre:compose.genre,
            bpm:compose.bpm,key:compose.keyName,instrumental:!vocals,
            language:vocals?compose.language:"",lyric_chars:vocals?ui.characters(compose.lyrics).length:0}}
        if(nativeModel&&vocals)request.lyrics=compose.lyrics
        if(cloud){request.model=selectedModel;request.allow_cloud=true}
        return {kind:"enhance",request}
    }
}
