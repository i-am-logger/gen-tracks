pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal{
    id:dialog
    required property var desk
    objectName:"podcastWriterDialog";heading:qsTr("Script writer")
    targetWidth:ui.px(596)
    property string writer:"omarchy"
    property var local:[]
    property string choice:""
    property string problem:""
    readonly property var selected:local.find(m=>m.id===choice)
    readonly property bool managed:writer==="omarchy"
    readonly property bool endpoint:["local","ollama"].includes(writer)
    readonly property bool external:!managed&&!endpoint
    readonly property bool installed:!!desk.available[writer]
    readonly property bool running:selected?.state==="active"
    readonly property bool validAddress:{
        if(!endpoint||(!url.text.trim()&&writer==="ollama"))return true
        const m=/^http:\/\/(?:localhost|127\.0\.0\.1|\[::1\]):(\d{4,5})(?:\/v1)?\/?$/.exec(url.text.trim())
        return !!m&&Number(m[1])>=1024&&Number(m[1])<=65535
    }
    function show(){
        writer=desk.project.writer
        choice=desk.project.model
        model.text=choice
        url.text=desk.project.endpoint
        problem=""
        open()
        if(managed&&installed)service("list")
    }
    function service(operation){
        problem=""
        const id=choice
        const act=()=>desk.run({action:"textModel",operation:operation,model:id},result=>{
            local=result.models
            if(!local.some(m=>m.id===choice))choice=local.find(m=>m.state==="active")?.id||local[0]?.id||""
        },message=>problem=message)
        if(operation==="stop"||operation==="restart")
            win.ask(qsTr("Change the Omarchy service?"),qsTr("Other applications may use %1. Gen Tracks will leave it running if Omarchy reports it in use.").arg(selected.name),
                operation==="stop"?qsTr("Stop model"):qsTr("Restart"),act)
        else act()
    }
    function change(key){
        if(key===writer)return
        writer=key
        problem=""
        choice=key===desk.project.writer?desk.project.model:""
        model.text=choice||(key==="openrouter"?(backend.status.writer||"openrouter/free"):"")
        url.text=key===desk.project.writer?desk.project.endpoint:
            key==="ollama"?"http://127.0.0.1:11434":key==="local"?"http://127.0.0.1:8080/v1":""
        if(managed&&installed)service("list")
    }
    confirmText:qsTr("Use writer")
    canAccept:installed&&!desk.busy&&validAddress&&(managed?!!selected:writer!=="openrouter"||!!model.text.trim())
    onAccepted:{
        desk.update({writer:writer,model:managed?choice:model.text.trim(),endpoint:endpoint?url.text.trim():""})
        close()
    }
    extraText:writer==="openrouter"?qsTr("Cloud API keys"):""
    extraIcon:"key-round"
    onExtra:settingsDialog.show(3)
    Tagline{text:qsTr("Write with")}
    Pick{
        objectName:"writerChoice";Layout.fillWidth:true;enabled:!dialog.desk.busy
        items:dialog.desk.writers.map(m=>Object.assign({},m,{label:m.label+(dialog.desk.available[m.key]?"":"   ·   "+qsTr("Not installed"))}))
        value:dialog.writer
        onSelected:k=>dialog.change(k)
    }
    Txt{
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
        text:!dialog.installed?qsTr("This client is missing. Install it and sign in on this desktop or choose another writer."):
            dialog.managed?qsTr("Use an installed Omarchy text model. Drafting starts it if needed and releases it afterwards. Models you start yourself stay running."):
            dialog.endpoint?qsTr("Connect to a model running on this computer. No cloud fallback."):
            dialog.writer==="openrouter"?qsTr("Use your OpenRouter key from Settings. Reported tokens and costs appear in API usage."):
            qsTr("Use the selected CLI’s existing sign-in. The CLI may keep its own history. Check the account and usage limits before sending your brief.")
        color:dialog.installed?ui.soft:ui.orange
    }
    ColumnLayout {
        Layout.fillWidth:true
        spacing:ui.px(10)
        visible:dialog.managed&&dialog.installed
        RowLayout {
            Layout.fillWidth:true
            Pick {
                objectName:"omarchyTextModel";Layout.fillWidth:true
                items:dialog.local.map(m=>({key:m.id,label:m.name,icon:"monitor"}))
                placeholder:dialog.desk.busy?qsTr("Checking local models"):qsTr("No text models installed")
                value:dialog.choice;enabled:!dialog.desk.busy
                onSelected:k=>dialog.choice=k
            }
            Btn {symbol:"refresh-cw";hint:qsTr("Refresh");enabled:!dialog.desk.busy;onClicked:dialog.service("list")}
        }
        RowLayout{
            Layout.fillWidth:true;visible:!!dialog.selected;enabled:!dialog.desk.busy
            Txt {Layout.fillWidth:true;color:dialog.running?ui.green:ui.muted;text:dialog.running?qsTr("Running"):qsTr("Stopped")}
            Btn{objectName:"writerStart";text:qsTr("Start");symbol:"play";kind:"outline";enabled:!dialog.running;onClicked:dialog.service("start")}
            Btn{objectName:"writerStop";text:qsTr("Stop");symbol:"square";kind:"outline";enabled:dialog.running;onClicked:dialog.service("stop")}
            Btn{objectName:"writerRestart";text:qsTr("Restart");symbol:"rotate-cw";kind:"outline";enabled:dialog.running;onClicked:dialog.service("restart")}
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.orange
            visible:!dialog.desk.busy&&!dialog.selected&&!dialog.problem
            text:qsTr("Set up a local writer with omarchy models use best text, or choose another client.")
        }
    }
    ColumnLayout{
        visible:!dialog.managed
        Layout.fillWidth:true;spacing:ui.px(9)
        Tagline{text:qsTr("Local server");visible:dialog.endpoint}
        Field{
            id:url;objectName:"writerEndpoint";visible:dialog.endpoint
            Layout.fillWidth:true;maximumLength:220
            placeholderText:"http://127.0.0.1:8080/v1"
        }
        Txt{
            Layout.fillWidth:true;visible:!dialog.validAddress;color:ui.orange;wrapMode:Text.Wrap
            text:qsTr("Use a local HTTP address and port, for example http://127.0.0.1:8080/v1. Leave out keys and passwords.")
        }
        Tagline{text:qsTr("Model ID")}
        Field{
            id:model;objectName:"writerModel";Layout.fillWidth:true;maximumLength:150
            placeholderText:dialog.writer==="openrouter"?"openrouter/free":dialog.writer==="ollama"?qsTr("First installed text model"):qsTr("Client default")
        }
    }
    Txt{Layout.fillWidth:true;visible:!!dialog.problem;color:ui.orange;wrapMode:Text.Wrap;elide:Text.ElideNone;text:dialog.problem}
    PodcastProgress {desk:dialog.desk;visible:dialog.desk.action==="textModel";Layout.fillWidth:true}
}
