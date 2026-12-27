pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: pane
    objectName:"cloudSettings"
    spacing:ui.px(12)
    property var pending:[]
    property bool saveFailed:false
    property var inputs:[]
    readonly property bool hasInput:inputs.some(row=>row.entered)
    readonly property bool saving:pending.length>0
    readonly property bool busy:accounts.services.some(s=>!!accounts.state(s.id).busy)
    signal savedAll()
    function clearInputs(){
        for(const row of inputs)row.clear()
    }
    function apply(){
        const changed=inputs.filter(row=>row.entered)
        if(!changed.length){savedAll();return}
        saveFailed=false
        pending=changed.map(r=>r.provider)
        for(const item of changed)item.submit()
    }
    Connections {
        target:accounts
        function onFinished(provider,operation,success) {
            if(operation!=="save"||!pane.pending.includes(provider))return
            if(!success)pane.saveFailed=true
            pane.pending=pane.pending.filter(p=>p!==provider)
            if(!pane.saving&&!pane.saveFailed)pane.savedAll()
        }
    }
    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(9)
        Glyph{name:"lock-keyhole";edge:ui.px(15);tint:ui.muted}
        Txt {
            Layout.fillWidth:true;color:ui.muted;wrapMode:Text.Wrap;font.pixelSize:ui.sm
            text:qsTr("Keys stay in your desktop keyring. Tests never generate music.")
        }
    }
    Repeater {
        id:rows
        onItemAdded:(index,item)=>pane.inputs=pane.inputs.concat([item])
        onItemRemoved:(index,item)=>pane.inputs=pane.inputs.filter(row=>row!==item)
        model:accounts.services.filter(s=>!!s.keys)
        delegate:ColumnLayout {
            id:serviceRow
            required property var modelData
            required property int index
            readonly property string provider:modelData.id
            readonly property var connection:accounts.state(provider)
            readonly property bool entered:!!field.text.trim()
            readonly property bool configured:!!connection.configured
            Layout.fillWidth:true
            spacing:ui.px(5)
            function clear() {field.clear()}
            function submit() {
                if(!entered||connection.busy)return
                accounts.saving(provider)
                backend.request({op:"cloud",operation:"save",provider:provider,key:field.text.trim()})
                field.clear()
            }
            RowLayout {
                Layout.fillWidth:true
                spacing:ui.px(8)
                Glyph{name:serviceRow.modelData.symbol;tint:serviceRow.modelData.tint;edge:ui.px(17)}
                Txt {text:serviceRow.modelData.name;font.weight:Font.DemiBold}
                Btn {
                    symbol:"external-link";iconSize:ui.px(14);implicitHeight:ui.px(24)
                    hint:qsTr("Get an API key for %1").arg(serviceRow.modelData.name)
                    onClicked:Qt.openUrlExternally(serviceRow.modelData.keys)
                }
                Item {Layout.fillWidth:true}
                Rectangle {
                    implicitWidth:ui.px(6);implicitHeight:width;radius:width
                    color:indicator.color
                }
                Txt {
                    id:indicator;objectName:"keyStatus"+serviceRow.provider
                    font.pixelSize:ui.sm
                    color:serviceRow.connection.error?ui.orange:serviceRow.connection.connected?ui.green:serviceRow.configured?ui.active:ui.muted
                    text:serviceRow.connection.busy?qsTr("Checking…"):serviceRow.connection.error?qsTr("Needs attention"):
                        serviceRow.connection.connected?qsTr("Connected"):serviceRow.configured?qsTr("Key saved"):qsTr("No key")
                }
            }
            RowLayout {
                spacing:ui.px(8)
                Layout.fillWidth:true
                Field {
                    id:field
                    objectName:"apiKey"+serviceRow.provider
                    Layout.fillWidth:true
                    implicitHeight:ui.px(38)
                    enabled:!serviceRow.connection.busy
                    echoMode:TextInput.Password
                    passwordMaskDelay:0
                    maximumLength:1024
                    inputMethodHints:Qt.ImhHiddenText|Qt.ImhNoPredictiveText|Qt.ImhSensitiveData
                    symbol:"key-round"
                    placeholderText:serviceRow.configured?qsTr("Paste a new key to replace"):qsTr("Enter API key")
                    Accessible.name:qsTr("%1 API key").arg(serviceRow.modelData.name)
                    onAccepted:serviceRow.submit()
                }
                Btn {
                    objectName:"manageKey"+serviceRow.provider
                    Layout.preferredWidth:ui.px(91)
                    implicitHeight:ui.px(38);pad:7
                    kind:serviceRow.entered?"primary":"outline"
                    text:serviceRow.entered?qsTr("Save key"):qsTr("Test")
                    enabled:!serviceRow.connection.busy && (serviceRow.configured || serviceRow.entered)
                    onClicked:serviceRow.entered?serviceRow.submit():accounts.run(serviceRow.provider,"test")
                }
                Btn {
                    objectName:"removeKey"+serviceRow.provider
                    symbol:"trash-2";implicitHeight:ui.px(32)
                    enabled:serviceRow.configured&&!serviceRow.connection.busy&&!serviceRow.entered
                    hint:qsTr("Remove API key")
                    onClicked:win.ask(qsTr("Remove API key?"),qsTr("Forget the %1 key in this library. Pending tracks need a saved key to run.").arg(serviceRow.modelData.name),
                        qsTr("Remove"),()=>accounts.run(serviceRow.provider,"remove"))
                }
            }
            Txt {
                Layout.fillWidth:true;visible:!!text
                text:serviceRow.connection.error||""
                color:ui.orange;wrapMode:Text.Wrap;font.pixelSize:ui.sm
            }
        }
    }
    Divider{Layout.fillWidth:true;Layout.topMargin:ui.px(3)}
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(11)
        Glyph{name:"mic";edge:ui.px(19);tint:ui.active}
        ColumnLayout{
            Layout.fillWidth:true;spacing:3
            Txt{text:qsTr("Podcast research");font.weight:Font.DemiBold}
            Txt{
                Layout.fillWidth:true;color:ui.muted;font.pixelSize:ui.sm;wrapMode:Text.Wrap
                text:qsTr("Choose NewsAPI or Tavily in Sources to add or remove its key.")
            }
        }
        Btn{
            objectName:"newsKeys";kind:"outline";symbol:"key-round";text:qsTr("Sources")
            enabled:!podcast.busy;onClicked:podcast.sources()
        }
    }
    Divider{Layout.fillWidth:true}
    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(11)
        Glyph {name:"server";edge:ui.px(19);tint:ui.green}
        ColumnLayout {
            Layout.fillWidth:true;spacing:3
            Txt {text:qsTr("ACE subscription on Hermes");font.weight:Font.DemiBold}
            Txt {
                Layout.fillWidth:true;wrapMode:Text.Wrap
                font.pixelSize:ui.sm
                readonly property var connection:accounts.state("hermes")
                color:connection.error?ui.orange:connection.connected?ui.green:ui.muted
                text:connection.error||(connection.connected?qsTr("Connected through Agent DJ"):qsTr("Uses the Agent DJ login over SSH. No API key needed."))
            }
        }
        Btn {
            objectName:"testHermes";kind:"outline"
            text:enabled?qsTr("Test"):qsTr("Checking…")
            enabled:!accounts.state("hermes").busy
            onClicked:accounts.run("hermes","test")
        }
    }
}
