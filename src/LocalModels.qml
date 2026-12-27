pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: panel
    required property bool pathChanged
    readonly property var info:win.installProgress
    readonly property var progress:info.total?Math.min(1,info.received/info.total):0
    readonly property var ordered:win.localCatalog.filter(m=>ui.miniMax(m.id))
        .concat(win.localCatalog.filter(m=>!ui.miniMax(m.id)))
    spacing:ui.px(3)

    function currentStage() {
        if(win.cancelingInstall)return qsTr("Stopping…")
        switch(info.stage) {
        case "runtime":return qsTr("Downloading runtime")
        case "dependencies":return qsTr("Installing dependencies")
        case "build":return qsTr("Building the local runner")
        case "copy":return qsTr("Copying verified files")
        case "weights":return qsTr("Downloading weights")
        case "verify":return qsTr("Verifying files")
        default:return qsTr("Checking installation")
        }
    }

    RowLayout {
        Layout.fillWidth:true;Layout.topMargin:ui.px(4)
        Tagline {text:qsTr("Music models")}
        Item {Layout.fillWidth:true}
        Txt {font.pixelSize:ui.sm;color:ui.muted;text:qsTr("%1 active").arg(win.modelCount)}
    }
    Repeater {
        model:panel.ordered
        delegate:Rectangle {
            id:row
            required property var modelData
            readonly property string key:modelData.id
            readonly property bool active:modelData.ready&&modelData.enabled!==false
            readonly property bool working:win.installingId===key
            readonly property bool current:active&&(djDialog.visible?djDialog.modelId:compose.modelId)===key
            readonly property color tone:ui.modelColor(key)
            Layout.fillWidth:true
            implicitHeight:ui.px(55)
            radius:ui.radius
            color:current||working?ui.alpha(tone,ui.light?0.065:0.09):hover.hovered?ui.hover:"transparent"
            HoverHandler {id:hover}
            RowLayout {
                anchors.fill:parent;anchors.leftMargin:ui.px(9);anchors.rightMargin:ui.px(9)
                spacing:ui.px(10)
                Rectangle {
                    implicitWidth:ui.px(35);implicitHeight:implicitWidth;radius:Math.min(ui.radius,ui.px(10))
                    color:ui.alpha(row.tone,0.13)
                    Glyph {anchors.centerIn:parent;name:ui.modelIcon(row.key);tint:row.tone;edge:ui.px(19)}
                }
                ColumnLayout {
                    Layout.fillWidth:true;spacing:ui.px(3)
                    Txt {Layout.fillWidth:true;text:row.modelData.name;font.weight:Font.DemiBold}
                    Txt {
                        Layout.fillWidth:true; font.pixelSize:ui.sm;color:row.working?ui.active:ui.muted
                        text:row.working?panel.currentStage():ui.modelDescription(row.modelData)
                    }
                }
                Glyph {visible:row.current;name:"circle-check";edge:ui.px(17);tint:row.tone;Layout.rightMargin:ui.px(9)}
                Btn {
                    objectName:"use"+row.key
                    visible:row.active&&!row.current&&(djDialog.visible||!compose.reference||ui.supportsReference(row.modelData))
                    text:qsTr("Use");textSize:ui.sm;pad:8;hint:qsTr("Use model")
                    enabled:!panel.pathChanged
                    onClicked:win.useLocal(row.key)
                }
                Btn {
                    visible:row.modelData.ready;objectName:"tune"+row.key
                    symbol:"sliders-horizontal";hint:qsTr("Model settings")
                    onClicked:tuningDialog.show(row.key)
                }
                Flip {
                    objectName:"enable"+row.key
                    visible:row.modelData.ready;enabled:!panel.pathChanged
                    Accessible.name:row.modelData.name
                    on:row.active
                    onToggledTo:b=>backend.request({op:"setModelEnabled",model:row.key,enabled:b})
                }
                Btn {
                    objectName:"install"+row.key
                    visible:!row.modelData.ready&&!row.working
                    symbol:"download";kind:"outline";textSize:ui.sm;iconSize:ui.px(15)
                    text:row.modelData.repair?qsTr("Repair"):row.modelData.partial?qsTr("Resume"):row.modelData.downloadBytes?ui.modelSize(row.modelData.downloadBytes):qsTr("Set up")
                    hint:qsTr("Set up %1").arg(row.modelData.name)
                    Accessible.name:hint
                    enabled:!win.installingId&&!panel.pathChanged
                    onClicked:modelInstallDialog.show(row.modelData)
                }
                Txt {
                    visible:row.working&&!!panel.info.total; font.pixelSize:ui.sm
                    text:Math.floor(100*panel.progress)+"%";color:ui.active
                }
                Btn {
                    objectName:"stop"+row.key;visible:row.working
                    symbol:"square";hint:qsTr("Cancel setup");kind:"outline"
                    enabled:!win.cancelingInstall
                    onClicked:{win.cancelingInstall=true;backend.request({op:"cancelInstall"})}
                }
            }
            Rectangle {
                anchors.bottom:parent.bottom;anchors.left:parent.left;anchors.right:parent.right
                anchors.leftMargin:ui.px(7);anchors.rightMargin:ui.px(7)
                height:ui.px(3);color:ui.line;radius:height;clip:true
                visible:row.working
                Rectangle {
                    height:parent.height;radius:height;color:row.tone
                    width:parent.width*(panel.info.total?panel.progress:0.32)
                    x:panel.info.total?0:(parent.width-width)*sweep
                    property real sweep:0.5
                    SequentialAnimation on sweep {
                        running:row.working&&!panel.info.total&&win.motion;loops:Animation.Infinite
                        NumberAnimation {from:0;to:1;duration:900;easing.type:Easing.InOutQuad}
                        NumberAnimation {from:1;to:0;duration:900;easing.type:Easing.InOutQuad}
                    }
                }
            }
        }
    }
    Txt {
        visible:!!win.installingId;Layout.fillWidth:true;wrapMode:Text.Wrap
        font.pixelSize:ui.sm;color:ui.soft
        text:panel.info.total?ui.modelSize(panel.info.received)+" / "+ui.modelSize(panel.info.total)+"  ·  "+panel.info.detail:
            panel.info.detail||qsTr("Checking installation")
    }
    RowLayout {
        Layout.fillWidth:true;visible:!!win.installIssue.id
        Glyph {name:"circle-alert";edge:ui.px(17);tint:ui.orange}
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap;elide:Text.ElideNone
            font.pixelSize:ui.sm;color:ui.orange
            text:win.installIssue.message||""
        }
        Btn {symbol:"x";hint:qsTr("Close");onClicked:win.installIssue={}}
    }
    Txt {
        visible:!win.installingId&&!win.installIssue.id;Layout.fillWidth:true
        wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.muted;Layout.topMargin:ui.px(5)
        text:qsTr("Turning a model off keeps its files, tracks and queued jobs.")
    }
}
