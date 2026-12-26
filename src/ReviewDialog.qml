pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName: "reviewDialog"
    heading: qsTr("Rate & review")
    property var ids: []
    property int rating: -1
    property string decision: "*"
    property int initialRating: -1
    property string initialDecision: "*"
    readonly property var track: ids.length===1 ? win.findTrack(ids[0]) : null
    targetWidth: ui.px(454)
    confirmText: qsTr("Apply")
    canAccept: rating!==initialRating || decision!==initialDecision
    function show(selection) {
        ids=selection.slice()
        const first=win.findTrack(ids[0])
        if(!first)return
        const values=ids.map(i=>win.findTrack(i)).filter(Boolean)
        initialRating=rating=values.every(t=>(t.meta.rating||0)===(first.meta.rating||0)) ? (first.meta.rating||0) : -1
        initialDecision=decision=values.every(t=>(t.meta.review||"")===(first.meta.review||"")) ? (first.meta.review||"") : "*"
        open()
    }
    onAccepted: {
        const fields={}
        if(decision!==initialDecision)fields.review=decision
        if(rating!==initialRating)fields.rating=rating
        win.mark(ids,fields)
        close()
    }
    RowLayout {
        Layout.fillWidth:true;spacing:12
        Cover {visible:!!dialog.track;meta:dialog.track?dialog.track.meta:null;edge:ui.px(56)}
        ColumnLayout {
            Layout.fillWidth:true
            Txt {
                text:dialog.track?dialog.track.meta.title:qsTr("%Ln tracks selected","",dialog.ids.length)
                Layout.fillWidth:true
                font.pixelSize:ui.px(16);font.weight:Font.DemiBold
            }
            Txt {
                visible:!!dialog.track
                text:dialog.track?[dialog.track.meta.genre,ui.model(dialog.track.recipe.model),ui.time(dialog.track.duration)].filter(Boolean).join("  ·  "):""
                color:ui.muted;Layout.fillWidth:true
            }
        }
    }
    Divider {Layout.fillWidth:true}
    RowLayout {
        Layout.fillWidth:true
        Stars {objectName:"reviewStar";value:dialog.rating;edge:ui.px(38);onRated:n=>dialog.rating=n}
        Item {Layout.fillWidth:true}
        Txt {visible:dialog.rating<0;text:qsTr("Mixed");color:ui.muted}
        Btn {objectName:"clearRating";visible:dialog.rating!==0;text:qsTr("Clear");onClicked:dialog.rating=0}
    }
    ColumnLayout {
        Layout.fillWidth:true;spacing:3
        Repeater {
            model:ui.decisions
            delegate: NavRow {
                required property var modelData
                objectName:"mark"+modelData.key
                Layout.fillWidth:true
                compact:false
                current:dialog.decision===modelData.key
                symbol:modelData.icon
                iconColor:modelData.color
                text:modelData.label
                badge:current?"✓":""
                onClicked:dialog.decision=modelData.key
            }
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
        text:qsTr("Archived tracks stay in Review and keep their files and playlist positions.")
    }
}
