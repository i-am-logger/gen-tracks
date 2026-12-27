pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    required property var desk
    objectName:"podcastSourcesDialog"
    heading:qsTr("Sources")
    targetWidth:ui.px(660)
    property string method:"none"
    property var reviewed:[]
    property string keyState:""
    property string issue:""
    readonly property bool api:method==="newsapi"||method==="tavily"
    readonly property bool links:method==="links"
    readonly property bool loaded:method==="reviewed"||reviewed.length>0
    readonly property bool localBusy:desk.busy&&(desk.action==="newsKey"||desk.action==="sources")
    function keyAction(op){
        const task={action:"newsKey",service:method,operation:op}
        if(op==="save")task.key=keyInput.text.trim()
        keyInput.clear()
        issue=""
        desk.run(task,v=>keyState=v.configured?"saved":"empty",message=>issue=message)
    }
    function choose(method){
        if(this.method===method)return
        this.method=method
        issue=""
        keyInput.clear()
        keyState=""
        if(method==="reviewed")reviewed=desk.project.sources
        else {
            reviewed=[]
            const saved=desk.project.links||""
            urls.text=method!=="none"&&links===saved.trim().startsWith("https://")?saved:""
        }
        if(api)keyAction("status")
    }
    function settings(){
        return {lookup:reviewed.length?"reviewed":method,links:urls.text,search:query.text,sources:reviewed}
    }
    function fetch(){
        const project=Object.assign({},desk.project,settings(),{lookup:method,sources:[]})
        const message=api?qsTr("Send this search and your site filters to %1? This may use API credits.").arg(desk.sourceNames[method]):qsTr("Read these public HTTPS links now? No account key is needed.")
        issue=""
        win.ask(qsTr("Look up sources?"),message,qsTr("Find articles"),
            ()=>desk.run({action:"sources",project:project,allowNetwork:true},v=>reviewed=v.sources,message=>issue=message),false)
    }
    onAboutToShow:{
        method=desk.project.lookup
        query.text=desk.project.search
        urls.text=desk.project.links
        reviewed=desk.project.sources
        keyState="";issue="";keyInput.clear()
        if(api&&!desk.busy)keyAction("status")
    }
    onClosed:keyInput.clear()
    confirmText:reviewed.length?qsTr("Use selected"):qsTr("Apply")
    canAccept:!desk.busy&&!keyInput.text&&
        (method==="none"||reviewed.length>0||links&&!!urls.text.trim()||api&&keyState==="saved")
    onAccepted:{
        const changes=settings()
        const changed=JSON.stringify(changes.sources)!==JSON.stringify(desk.project.sources)
        const apply=()=>{desk.update(changes);close()}
        if(changed&&desk.parts.some(s=>s.citations?.length)){
            changes.segments=desk.parts.map(s=>Object.assign({},s,{citations:[]}))
            win.ask(qsTr("Replace sources?"),qsTr("References in the existing script will be cleared. Draft again to cite the new sources."),qsTr("Replace"),apply)
        }else apply()
    }
    ColumnLayout{
        Layout.fillWidth:true;spacing:ui.px(11);enabled:!dialog.desk.busy
        Pick{
            objectName:"sourceChoice";Layout.fillWidth:true
            items:["none","links","newsapi","tavily","reviewed"].filter(k=>k!=="reviewed"||dialog.desk.project.sources.length>0).map(k=>({key:k,label:dialog.desk.sourceNames[k],icon:k==="none"?"text":k==="links"?"external-link":k==="reviewed"?"check":"search"}))
            value:dialog.method
            onSelected:k=>dialog.choose(k)
        }
        Txt{
            Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.soft
            text:dialog.method==="none"?qsTr("Choose articles, RSS feeds or a news service for a researched draft. Pasted scripts skip online research."):
                dialog.method==="reviewed"?qsTr("These excerpts are stored with the episode. Verify each claim against its original source."):
                dialog.links?qsTr("Paste up to eight public HTTPS articles or RSS or Atom feeds, one per line. Use public links without passwords or signed tokens."):
                qsTr("Add a news API key to the desktop keyring. The query defaults to your topic. A blank site filter searches all available publications.")
        }
        RowLayout{
            visible:dialog.api;Layout.fillWidth:true
            Field{
                objectName:"newsKeyInput"
                id:keyInput;Layout.fillWidth:true;echoMode:TextInput.Password
                maximumLength:512;symbol:"key-round"
                placeholderText:dialog.keyState==="saved"?qsTr("Key saved in keyring"):qsTr("Enter API key")
            }
            Btn{
                objectName:"saveNewsKey";kind:"outline";text:qsTr("Save key")
                enabled:!!keyInput.text.trim()
                onClicked:dialog.keyAction("save")
            }
            Btn{
                visible:dialog.keyState==="saved";symbol:"trash-2";hint:qsTr("Remove key")
                onClicked:win.ask(qsTr("Remove key?"),qsTr("Remove the saved key for %1 from this library’s keyring?").arg(dialog.desk.sourceNames[dialog.method]),qsTr("Remove"),()=>dialog.keyAction("remove"))
            }
        }
        Field{
            id:query;objectName:"newsQuery"
            visible:dialog.api;Layout.fillWidth:true
            maximumLength:400;symbol:"search";placeholderText:qsTr("Search terms · defaults to your topic")
            onTextEdited:dialog.reviewed=[]
        }
        Memo{
            id:urls;objectName:"sourceLinks"
            Layout.fillWidth:true;visible:dialog.api||dialog.links
            implicitHeight:ui.px(dialog.links?108:65)
            placeholder:dialog.links?"https://www.nasa.gov/feed/":qsTr("Optional domains, e.g. nasa.gov, esa.int")
            onTextChanged:if(editor.activeFocus)dialog.reviewed=[]
        }
        RowLayout{
            Layout.fillWidth:true;visible:dialog.links||dialog.api
            Txt {Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted;wrapMode:Text.Wrap;text:qsTr("Review now or fetch automatically when drafting.")}
            Btn {
                objectName:"fetchSources";kind:"outline";symbol:"search";text:qsTr("Find articles")
                enabled:dialog.links?!!urls.text.trim():dialog.keyState==="saved"&&!!(query.text.trim()||dialog.desk.project.topic.trim())
                onClicked:dialog.fetch()
            }
        }
    }
    Txt {
        visible:!!dialog.issue;Layout.fillWidth:true;color:ui.orange;wrapMode:Text.Wrap;elide:Text.ElideNone;text:dialog.issue
    }
    PodcastProgress{desk:dialog.desk;visible:dialog.localBusy;Layout.fillWidth:true}
    Repeater{
        model:dialog.reviewed
        delegate:Rectangle {
            id:story
            required property var modelData
            required property int index
            property bool expanded:false
            Layout.fillWidth:true;implicitHeight:article.implicitHeight+ui.px(18)
            color:ui.input;radius:ui.radius;border.color:ui.line
            ColumnLayout{
                id:article;anchors.verticalCenter:parent.verticalCenter;anchors.left:parent.left;anchors.right:parent.right;anchors.margins:ui.px(12)
                spacing:ui.px(5)
                RowLayout{
                    Layout.fillWidth:true
                    Txt{
                        Layout.fillWidth:true;text:"["+(story.index+1)+"]  "+story.modelData.title
                        font.weight:Font.DemiBold;wrapMode:Text.Wrap;maximumLineCount:2
                    }
                    Btn{
                        symbol:"external-link";hint:qsTr("Read original")
                        enabled:/^https:\/\/[a-zA-Z0-9.-]+(?::443)?(?:[/?#]|$)/.test(story.modelData.url)
                        onClicked:Qt.openUrlExternally(story.modelData.url)
                    }
                    Btn{
                        symbol:"x";hint:qsTr("Exclude source")
                        onClicked:dialog.reviewed=dialog.reviewed.filter((_,n)=>n!==story.index)
                    }
                }
                Txt {
                    Layout.fillWidth:true;color:ui.active;font.pixelSize:ui.sm
                    text:story.modelData.url.split("/")[2]+(story.modelData.published?"    ·    "+story.modelData.published:"")
                }
                Txt{
                    visible:!!text;Layout.fillWidth:true;color:ui.soft;font.pixelSize:ui.sm
                    wrapMode:Text.Wrap;maximumLineCount:story.expanded?100:2
                    text:story.modelData.summary
                    TapHandler{onTapped:story.expanded=!story.expanded}
                    HoverHandler{cursorShape:Qt.PointingHandCursor}
                }
            }
        }
    }
}
