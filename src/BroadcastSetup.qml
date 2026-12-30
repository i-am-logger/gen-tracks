pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"broadcastSetup"
    required property var desk
    property var channel:null
    readonly property bool ice:channel?.service==="icecast"
    readonly property bool youtube:channel?.service==="youtube"
    readonly property bool checking:desk.air.loading
    readonly property bool busy:!!channel?.busy||checking
    readonly property bool keyringUnavailable:desk.air.keyringUnavailable
    readonly property bool cleartext:address.text.trim().startsWith("http:")||address.text.trim().startsWith("rtmp:")
    readonly property string service:channel?desk.serviceName(channel.service):""
    property bool remember:false
    property bool submitted:false
    heading:qsTr("Set up %1").arg(service)
    targetWidth:ui.px(526)
    confirmText:checking?qsTr("Checking…"):busy?qsTr("Saving…"):qsTr("Save")
    extraText:channel?.configured?qsTr("Remove"):""
    extraIcon:"trash-2"
    protect:busy
    canAccept:!!channel&&!busy&&!!address.text.trim()&&!!password.text&&(!ice||!!user.text.trim())
    function edit(dest) {
        if(!dest||dest.busy||desk.air.active)return
        channel=dest
        submitted=false
        remember=dest.remembered
        address.text=dest.endpoint||(youtube?"rtmps://a.rtmps.youtube.com:443/live2":"")
        user.text=dest.user||(ice?"source":"")
        password.clear()
        open()
    }
    onOpened:if(address.text)password.forceActiveFocus();else address.forceActiveFocus()
    onClosed:{password.clear();channel=null}
    onAccepted:{
        submitted=true
        channel.configure(address.text,user.text,password.text,remember)
    }
    onExtra:{
        if(busy)return
        win.ask(qsTr("Remove %1?").arg(service),qsTr("This removes the connection and any saved credentials from this computer."),qsTr("Remove"),()=>{
            submitted=true
            channel.forget()
        })
    }
    Connections {
        target:dialog.channel
        function onSaved(removed){dialog.close()}
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap
        color:ui.soft
        text:dialog.ice?qsTr("Enter the full mount URL and source credentials from your Icecast server."):
            dialog.youtube?qsTr("Copy your stream key from YouTube Studio. Use the primary stream URL below or paste the one YouTube provides."):
            qsTr("Create an RTMPS source in X Media Studio Producer, then copy the server URL and stream key into separate fields.")
    }
    ColumnLayout {
        Layout.fillWidth:true;spacing:ui.px(5)
        Tagline {text:dialog.ice?qsTr("Mount URL"):qsTr("Server URL without key")}
        Field {
            id:address
            objectName:"broadcastUrl"
            Layout.fillWidth:true
            placeholderText:dialog.ice?"https://radio.example.org:8443/live.mp3":"rtmps://…"
            enabled:!dialog.busy
            maximumLength:1024
            inputMethodHints:Qt.ImhUrlCharactersOnly|Qt.ImhNoPredictiveText
        }
    }
    ColumnLayout {
        visible:dialog.ice
        Layout.fillWidth:true;spacing:ui.px(5)
        Tagline {text:qsTr("Source username")}
        Field {
            id:user
            objectName:"broadcastUser"
            Layout.fillWidth:true
            placeholderText:"source"
            enabled:!dialog.busy
            maximumLength:128
        }
    }
    ColumnLayout {
        Layout.fillWidth:true;spacing:ui.px(5)
        Tagline {text:dialog.ice?qsTr("Source password"):qsTr("Stream key")}
        Field {
            id:password
            objectName:"broadcastSecret"
            Layout.fillWidth:true
            echoMode:TextInput.Password
            inputMethodHints:Qt.ImhHiddenText|Qt.ImhSensitiveData|Qt.ImhNoPredictiveText
            placeholderText:dialog.channel?.configured?qsTr("Re-enter to replace this connection"):dialog.ice?qsTr("Source password"):qsTr("Stream key")
            enabled:!dialog.busy
            maximumLength:1024
            symbol:"key-round"
        }
    }
    ColumnLayout {
        spacing:2;Layout.fillWidth:true
        RowLayout {
            Layout.fillWidth:true
            Flip {
                objectName:"broadcastRemember"
                Layout.fillWidth:true
                enabled:!dialog.busy&&!dialog.keyringUnavailable
                text:qsTr("Save in desktop keyring")
                on:dialog.remember
                onToggledTo:enabled=>{dialog.remember=enabled;dialog.submitted=false}
            }
            Btn {
                objectName:"broadcastRetryKeyring"
                visible:dialog.keyringUnavailable
                enabled:!dialog.busy
                symbol:"refresh-cw";text:qsTr("Retry");textSize:ui.sm
                onClicked:dialog.desk.air.loadProfiles(true)
            }
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            visible:!dialog.remember
            font.pixelSize:ui.sm;color:ui.muted
            text:dialog.keyringUnavailable?qsTr("The desktop keyring is unavailable. Save will keep these credentials only until you close Gen Tracks."):
                dialog.channel?.remembered?qsTr("For this session only. The saved connection will return next time."):
                qsTr("For this session only. Closing Gen Tracks clears these credentials.")
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap
        color:ui.orange;visible:dialog.cleartext
        text:qsTr("An unencrypted connection can expose your key and stream. Use HTTPS or RTMPS when available.")
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap
        color:ui.danger;visible:dialog.submitted&&!!text
        text:dialog.channel?.error||""
    }
    Btn {
        symbol:"external-link";pad:0;ink:ui.active;textSize:ui.sm
        text:qsTr("%1 setup guide").arg(dialog.service)
        onClicked:Qt.openUrlExternally(dialog.ice?"https://icecast.org/docs/icecast-trunk/basic_setup/":
            dialog.youtube?"https://support.google.com/youtube/answer/2907883":"https://help.x.com/en/using-x/how-to-use-live-producer")
    }
}
