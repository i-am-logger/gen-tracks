pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: panel
    objectName: "aboutPanel"
    readonly property bool compact: win.height < ui.px(630)
    spacing: ui.px(compact?9:13)
    readonly property var info: win.updates
    readonly property bool ready: info.phase==="ready"
    readonly property bool available: info.phase==="available"
    readonly property bool busy: win.checkingUpdates
    readonly property string status: {
        if (busy) return qsTr("Checking signed releases…")
        if (ready) return qsTr("%1 is verified. Quit all Gen Tracks windows and reopen to update.").arg(info.latest)
        if (available) return qsTr("%1 is available.").arg(info.latest)
        if (info.phase==="current") return qsTr("Gen Tracks is up to date.")
        if (info.phase==="unsupported") return qsTr("This copy is managed separately. Update it using the original installation method.")
        if (info.phase==="error") {
            switch (info.reason) {
            case "login": return qsTr("GitHub declined the release request. Try again later. Public updates need no login.")
            case "network": return qsTr("Could not reach GitHub. Check your connection and try again.")
            case "busy": return qsTr("Another window is checking for updates.")
            case "incompatible": return qsTr("The new build needs different system libraries. Update Omarchy, then check again.")
            case "invalid": return qsTr("Verification failed. The installed version was kept.")
            default: return qsTr("Could not save the update. Check free space and folder permissions.")
            }
        }
        return info.automatic?qsTr("New builds are verified and installed on the next launch."):qsTr("Automatic updates are off. You can still check manually.")
    }
    Rectangle {
        Layout.fillWidth:true
        implicitHeight:ui.px(panel.compact?82:100);color:"#0e0e21"
        Image {
            anchors.fill:parent
            source:"qrc:/scenes/silk.jpg";fillMode:Image.PreserveAspectCrop
            sourceSize.width:920
            opacity:0.83
        }
        RowLayout {
            anchors.fill:parent;anchors.leftMargin:ui.px(23);anchors.rightMargin:ui.px(23)
            Brand {onPhoto:true}
            Item {Layout.fillWidth:true}
            ColumnLayout {
                spacing:1
                Txt {
                    objectName:"appVersion"
                    Layout.alignment:Qt.AlignRight
                    text:"v"+(panel.info.version||Qt.application.version)
                    font.pixelSize:ui.px(18);font.weight:Font.Bold;color:"white"
                }
                Txt {
                    Layout.alignment:Qt.AlignRight
                    text:panel.info.build?qsTr("Build %1").arg(panel.info.build):"Omarchy"
                    color:"#d6d7ed";font.pixelSize:ui.sm
                }
            }
        }
    }
    component CreditName: ColumnLayout {
        property alias heading:roleLabel.text
        property alias name:person.text
        Layout.fillWidth:true
        spacing:ui.px(1)
        Txt {
            id:roleLabel
            visible:!!text
            color:ui.muted;font.pixelSize:ui.sm
            Accessible.role:Accessible.Heading
        }
        Txt {
            id:person
            Layout.fillWidth:true
            horizontalAlignment:Text.AlignLeft
            font.pixelSize:ui.px(17);font.weight:Font.DemiBold
        }
    }
    component CreditLink: Btn {
        symbol:"external-link";kind:"outline";iconSize:ui.px(15)
        onClicked:Qt.openUrlExternally(hint)
    }
    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(6)
        CreditName {heading:qsTr("Built by");name:"Martin M"}
        CreditLink {
            objectName:"aboutWebsite"
            text:"devsecai.sh"
            hint:"https://devsecai.sh"
        }
        CreditLink {
            objectName:"aboutX"
            text:qsTr("Follow %1 on X").arg("@devsec_ai")
            hint:"https://x.com/devsec_ai"
        }
    }
    Divider {Layout.fillWidth:true}
    Repeater {
        model:[{name:"Logger",login:"i-am-logger",pulls:[1,2]}]
        delegate:RowLayout {
            id:credit
            required property var modelData
            required property int index
            Layout.fillWidth:true
            spacing:ui.px(6)
            CreditName {
                objectName:"contributorName-"+credit.modelData.login
                heading:credit.index===0?qsTr("Contributors"):""
                name:credit.modelData.name
            }
            CreditLink {
                objectName:"contributorProfile-"+credit.modelData.login
                text:"@"+credit.modelData.login
                hint:"https://github.com/"+credit.modelData.login
            }
            Repeater {
                model:credit.modelData.pulls
                delegate:CreditLink {
                    required property int modelData
                    objectName:"contributorPull-"+credit.modelData.login+"-"+modelData
                    text:"#"+modelData
                    Accessible.name:qsTr("Pull request #%1").arg(modelData)
                    symbol:"git-branch"
                    hint:"https://github.com/marcho78/gen-tracks/pull/"+modelData
                }
            }
        }
    }
    Divider {Layout.fillWidth:true}
    Flip {
        objectName:"automaticUpdates"
        Layout.fillWidth:true
        text:qsTr("Automatic updates")
        on:!!panel.info.automatic
        enabled:!!panel.info.managed&&!panel.busy
        onToggledTo:value=>win.updateApp(value?"enable":"disable")
    }
    Txt {
        Layout.fillWidth:true
        visible:!!panel.info.managed
        color:ui.muted;wrapMode:Text.Wrap;font.pixelSize:ui.sm
        text:qsTr("Check GitHub at launch and hourly while active. Verified builds take effect the next time you open Gen Tracks.")
    }
    RowLayout {
        Layout.fillWidth:true
        spacing:ui.px(15)
        ColumnLayout {
            Layout.fillWidth:true;spacing:ui.px(4)
            Txt {
                objectName:"updateStatus"
                Layout.fillWidth:true;wrapMode:Text.Wrap
                text:panel.status
                color:panel.info.phase==="error"?ui.orange:panel.ready||panel.available?ui.active:ui.soft
            }
            Txt {
                visible:!!panel.info.checked
                Layout.fillWidth:true;wrapMode:Text.Wrap
                text:panel.info.checked?qsTr("Last checked %1").arg(new Date(panel.info.checked).toLocaleString(Qt.locale(),Locale.ShortFormat)):""
                font.pixelSize:ui.sm;color:ui.muted
            }
        }
        Btn {
            objectName:"checkUpdates"
            visible:!!panel.info.managed
            enabled:!panel.busy
            symbol:panel.ready?"x":panel.available?"download":"refresh-cw"
            kind:panel.available?"primary":"outline"
            text:panel.ready?qsTr("Discard update"):panel.available?qsTr("Download update"):qsTr("Check now")
            onClicked:win.updateApp(panel.ready?"discard":panel.available||panel.info.automatic?"download":"check")
        }
    }
}
