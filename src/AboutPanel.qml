pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

GridLayout {
    id: panel
    objectName: "aboutPanel"
    readonly property bool compact: win.height < ui.px(630)
    columns:1
    rowSpacing:ui.px(compact?9:13)
    readonly property var info: win.updates
    readonly property bool installedBeta: info.installedChannel==="beta" && !!info.installedTag
    Rectangle {
        Layout.row:panel.compact?1:0;Layout.column:0
        Layout.fillWidth:true
        implicitHeight:ui.px(panel.compact?64:92);color:"#0e0e21"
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
                    Layout.maximumWidth:panel.width*0.46
                    text:panel.installedBeta?panel.info.installedTag:"v"+(panel.info.version||Qt.application.version)
                    fontSizeMode:Text.HorizontalFit;minimumPixelSize:ui.px(11)
                    font.pixelSize:ui.px(panel.installedBeta?16:18);font.weight:Font.Bold;color:"white"
                }
                Txt {
                    Layout.alignment:Qt.AlignRight
                    text:panel.installedBeta?qsTr("Beta installed"):panel.info.build?qsTr("Build %1").arg(panel.info.build):"Omarchy"
                    color:"#d6d7ed";font.pixelSize:ui.sm
                }
            }
            Btn {
                objectName:"copyInstalledVersion"
                visible:!!panel.info.installedTag
                implicitHeight:ui.px(32);iconSize:ui.px(16)
                ink:copied.running?"#81edd1":"#d6d7ed"
                symbol:copied.running?"check":"copy"
                hint:copied.running?qsTr("Copied"):qsTr("Copy installed version")
                onClicked:{
                    backend.copy(panel.info.installedTag)
                    copied.restart()
                }
                Timer {id:copied;interval:1500}
            }
        }
    }
    AppUpdates {
        Layout.row:panel.compact?0:1;Layout.column:0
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
}
