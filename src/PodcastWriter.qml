pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal{
    id:dialog
    required property var desk
    objectName:"podcastWriterDialog";heading:qsTr("Script writer")
    targetWidth:ui.px(598)
    property string writer:"omarchy"
    property var local:[]
    property string choice:""
    property int contextSize:0
    property string problem:""
    readonly property bool managed:writer==="managed"
    readonly property bool onDevice:managed||writer==="omarchy"
    readonly property var selected:managed?desk.localWriters.find(m=>m.id===choice):local.find(m=>m.id===choice)
    readonly property bool setup:managed&&!!selected&&!selected.ready
    readonly property bool installing:desk.action==="installWriter"
    readonly property var modelChoices:{
        const built=desk.localWriters.map(m=>({
            key:"managed/"+m.id,label:m.name,icon:m.ready?"circle-check":"download",color:m.ready?ui.green:ui.muted,
            sub:m.provider+"   ·   "+(m.ready?qsTr("Installed"):qsTr("Download %1").arg(ui.modelSize(m.downloadBytes)))
        }))
        return built.concat(local.map(m=>({key:"omarchy/"+m.id,label:m.name,icon:"monitor",
            sub:m.state==="active"?qsTr("Omarchy · Running"):qsTr("Omarchy · Stopped")})))
    }
    readonly property bool endpoint:["local","ollama"].includes(writer)
    readonly property bool installed:managed||!!desk.available[writer]
    readonly property bool running:selected?.state==="active"
    readonly property bool validAddress:{
        if(!endpoint||(!url.text.trim()&&writer==="ollama"))return true
        const m=/^http:\/\/(?:localhost|127\.0\.0\.1|\[::1\]):(\d{4,5})(?:\/v1)?\/?$/.exec(url.text.trim())
        return !!m&&Number(m[1])>=1024&&Number(m[1])<=65535
    }
    function show(fromTour=false){
        writer=desk.project.writer
        choice=desk.project.model
        if(fromTour&&writer==="omarchy"&&!choice&&desk.localWriters.some(m=>m.ready))
            writer="managed"
        contextSize=desk.project.writerContext||0
        model.text=choice
        url.text=desk.project.endpoint
        problem=""
        open()
        if(onDevice)refresh()
    }
    function defaultModel(){
        if(!onDevice||selected)return
        const ready=desk.localWriters.find(m=>m.ready)
        contextSize=0
        if(!managed&&local.length)choice=local.find(m=>m.state==="active")?.id||local[0].id
        else if(desk.localWriters.length){
            writer="managed"
            choice=ready?.id||desk.localWriters[0].id
        }
    }
    function refresh(){
        backend.request({op:"scanModels"})
        if(desk.available.omarchy)service("list")
        else defaultModel()
    }
    function service(operation){
        problem=""
        const id=choice
        const act=()=>desk.run({action:"textModel",operation:operation,model:id},result=>{
            local=result.models
            defaultModel()
        },message=>{
            defaultModel()
            if(!managed)problem=message
        })
        if(operation==="stop"||operation==="restart")
            win.ask(qsTr("Change the Omarchy service?"),qsTr("Other applications may use %1. Gen Tracks will leave it running if Omarchy reports it in use.").arg(selected.name),
                operation==="stop"?qsTr("Stop model"):qsTr("Restart"),act)
        else act()
    }
    function change(key){
        if(key===writer||(key==="managed"&&onDevice))return
        writer=key==="managed"&&desk.project.writer==="omarchy"?"omarchy":key
        problem=""
        choice=writer===desk.project.writer?desk.project.model:""
        model.text=choice||(key==="openrouter"?(backend.status.writer||"openrouter/free"):"")
        url.text=key===desk.project.writer?desk.project.endpoint:
            key==="ollama"?"http://127.0.0.1:11434":key==="local"?"http://127.0.0.1:8080/v1":""
        contextSize=writer===desk.project.writer?desk.project.writerContext||0:0
        if(onDevice)refresh()
    }
    function selectModel(key){
        const parts=key.split("/")
        writer=parts[0]
        choice=parts[1]
        contextSize=writer===desk.project.writer&&choice===desk.project.model?desk.project.writerContext||0:0
        problem=""
    }
    function install(){
        const item=selected
        win.ask(item.ready?qsTr("Check and repair %1?").arg(item.name):qsTr("Set up %1?").arg(item.name),
            qsTr("Download up to %1 into the models folder. Gen Tracks checks every weight file and reuses compatible files already on this computer.").arg(ui.modelSize(item.ready?item.bytes:item.downloadBytes))+
            "\n\n"+item.license,item.ready?qsTr("Repair"):qsTr("Set up"),()=>{
                problem=""
                desk.run({action:"installWriter",model:item.id},()=>{
                    backend.request({op:"scanModels"})
                    win.notice(qsTr("%1 is ready").arg(item.name))
                },message=>problem=message)
            },false)
    }
    confirmText:setup?qsTr("Set up"):qsTr("Use writer")
    confirmIcon:setup?"download":""
    canAccept:installed&&!desk.busy&&validAddress&&(onDevice?!!selected:writer!=="openrouter"||!!model.text.trim())
    onAccepted:{
        if(setup){install();return}
        desk.update({writer:writer,model:onDevice?choice:model.text.trim(),writerContext:managed?contextSize:0,endpoint:endpoint?url.text.trim():""})
        close()
    }
    extraText:writer==="openrouter"?qsTr("Cloud API keys"):managed&&selected?.url?qsTr("Model terms"):""
    extraIcon:managed?"external-link":"key-round"
    onExtra:if(managed)Qt.openUrlExternally(selected.url);else settingsDialog.show(3)
    Tagline{text:qsTr("Write with")}
    Pick{
        objectName:"writerChoice";Layout.fillWidth:true;enabled:!dialog.desk.busy
        items:dialog.desk.writers.map(m=>Object.assign({},m,{label:m.label+(m.key==="managed"||dialog.desk.available[m.key]?"":"   ·   "+qsTr("Not installed"))}))
        value:dialog.onDevice?"managed":dialog.writer
        onSelected:k=>dialog.change(k)
    }
    Txt{
        visible:!dialog.onDevice
        Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
        text:!dialog.installed?qsTr("This client is missing. Install it and sign in on this desktop or choose another writer."):
            dialog.writer==="local"?qsTr("The server stays under your control. Stop it yourself before using GPU memory for music."):
            dialog.writer==="ollama"?qsTr("Gen Tracks asks Ollama to unload models it starts. Already running models stay available."):
            dialog.writer==="openrouter"?qsTr("Use your OpenRouter key from Settings. Reported tokens and costs appear in API usage."):
            qsTr("Use the selected CLI’s existing sign-in. The CLI may keep its own history. Check the account and usage limits before sending your brief.")
        color:dialog.installed?ui.soft:ui.orange
    }
    ColumnLayout {
        Layout.fillWidth:true
        spacing:ui.px(10)
        visible:dialog.onDevice
        Tagline{text:qsTr("Text model")}
        RowLayout {
            Layout.fillWidth:true
            Pick {
                objectName:"omarchyTextModel";Layout.fillWidth:true
                items:dialog.modelChoices
                placeholder:dialog.desk.busy?qsTr("Checking local models"):qsTr("No text models installed")
                value:dialog.writer+"/"+dialog.choice;enabled:!dialog.desk.busy
                onSelected:k=>dialog.selectModel(k)
            }
            Btn {
                objectName:"repairWriter";symbol:"search-check";hint:qsTr("Repair")
                visible:dialog.managed&&!!dialog.selected?.ready;enabled:!dialog.desk.busy
                onClicked:dialog.install()
            }
            Btn {symbol:"refresh-cw";hint:qsTr("Refresh");enabled:!dialog.desk.busy;onClicked:dialog.refresh()}
        }
        PodcastLocalWriter {Layout.fillWidth:true;picker:dialog;visible:dialog.managed&&!!dialog.selected}
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone;color:ui.soft
            visible:!dialog.managed&&!!dialog.selected
            text:qsTr("Use an installed Omarchy text model. Drafting starts it if needed and releases it afterwards. Models you start yourself stay running.")
        }
        RowLayout{
            Layout.fillWidth:true;visible:!dialog.managed&&!!dialog.selected;enabled:!dialog.desk.busy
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
        visible:!dialog.onDevice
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
    PodcastProgress {desk:dialog.desk;visible:dialog.desk.action==="textModel"||dialog.installing;Layout.fillWidth:true}
}
