pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"versionsDialog"
    heading:qsTr("Versions")
    targetWidth:ui.px(608)
    property int focusId:0
    readonly property var track:win.findTrack(focusId)
    readonly property var recipe:track?track.recipe:null
    readonly property var related: {
        if(!track||!visible)return []
        const items=[]
        for(const sibling of win.availableTracks) {
            if(sibling.id===focusId)continue
            let role=""
            if(sibling.id===recipe.parent)role=qsTr("Source track")
            else if(track.edit?.plan?.append===sibling.id)role=qsTr("Appended recording")
            else if(sibling.edit?.plan?.append===focusId)role=qsTr("Joined track")
            else if(sibling.recipe.parent===focusId&&sibling.stem)role=ui.stem(sibling.stem)
            else if(sibling.recipe.parent===focusId&&sibling.edit)role=qsTr("Edit")
            else if(sibling.recipe.parent===focusId&&sibling.recipe.change)role=sibling.recipe.change.mode==="replace"?qsTr("Reworked"):qsTr("Extended")
            else if(sibling.recipe.parent===focusId)role=qsTr("Variation")
            else if(track.batch&&sibling.batch===track.batch)role=qsTr("Same batch")
            else if(recipe.parent && recipe.parent===sibling.recipe.parent)role=qsTr("Same source")
            else if(recipe.reference&&sibling.path===recipe.reference.path)role=qsTr("Reference audio")
            else if(sibling.recipe.reference&&track.path===sibling.recipe.reference.path)role=qsTr("Uses this reference")
            if(role)items.push({track:sibling,role:role})
        }
        return items.sort((l,r)=>Number(r.track.id===recipe.parent)-Number(l.track.id===recipe.parent)
            || (track.batch && l.track.batch===track.batch && r.track.batch===track.batch?l.track.take-r.track.take:r.track.added-l.track.added))
    }
    function show(t){
        focusId=t.id
        open()
    }
    onClosed:focusId=0
    confirmText:qsTr("Create variation")
    confirmIcon:"git-branch"
    canAccept:!!track
    onAccepted: {const t=track;close();win.variation(t)}
    cancelText:qsTr("Close")
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(14)
        Cover{edge:ui.px(72);meta:dialog.track?dialog.track.meta:null}
        ColumnLayout{
            Layout.fillWidth:true;spacing:5
            Txt {Layout.fillWidth:true;text:dialog.track?dialog.track.meta.title:"";font.weight:Font.Bold;font.pixelSize:ui.px(18)}
            Txt {
                Layout.fillWidth:true;color:ui.muted;wrapMode:Text.Wrap
                text:dialog.recipe?[ui.model(dialog.recipe.model),
                    dialog.recipe.seed!=null?qsTr("Seed")+"  "+dialog.recipe.seed:"",
                    dialog.track.total>1?qsTr("Take %1 of %2").arg(dialog.track.take).arg(dialog.track.total):""].filter(Boolean).join("   ·   "):""
            }
        }
        Btn{
            symbol:"play";solid:true;kind:"outline";hint:qsTr("Play")
            onClicked:{const t=dialog.track;dialog.close();player.play(t,0,[t])}
        }
    }
    Txt {
        Layout.fillWidth:true;color:ui.soft;visible:!!text;wrapMode:Text.Wrap;maximumLineCount:4
        text:dialog.recipe?dialog.recipe.prompt:""
    }
    RowLayout {
        visible:!!dialog.recipe&&!!dialog.recipe.reference
        Layout.fillWidth:true
        Glyph{name:"audio-waveform";tint:ui.active}
        Txt{Layout.fillWidth:true;color:ui.muted;text:dialog.recipe&&dialog.recipe.reference?dialog.recipe.reference.title:""}
        Btn{
            objectName:"compareSource";symbol:"arrow-left-right";text:qsTr("Compare with reference");kind:"outline"
            onClicked:{const id=dialog.focusId;dialog.close();compareDialog.show([id],true)}
        }
    }
    Txt {
        Layout.fillWidth:true;color:ui.active;visible:!!text
        readonly property var change:dialog.recipe?.change
        text:!change?"":change.mode==="insert"?qsTr("Inserted %1 at %2").arg(ui.time(change.seconds)).arg(ui.time(change.at)):
            change.mode==="extend"?qsTr("Extended by %1").arg(ui.time(change.seconds)):
            qsTr("Replaced %1 – %2 s").arg(change.start).arg(change.end)
    }
    Divider{Layout.fillWidth:true}
    Txt{
        visible:!dialog.related.length
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted
        text:qsTr("New variations and other takes in this batch will appear here.")
    }
    ListView{
        id:list
        Layout.fillWidth:true
        Layout.preferredHeight:Math.min(ui.px(330),ui.px(64)*count)
        visible:count>0
        model:dialog.related
        clip:true
        ScrollBar.vertical:ScrollBar{}
        delegate:RowLayout {
            id:relative
            required property int index
            required property var modelData
            readonly property var t:modelData.track
            width:list.width-10;height:ui.px(64)
            spacing:ui.px(10)
            Cover{meta:relative.t.meta;edge:ui.px(44)}
            ColumnLayout {
                Layout.fillWidth:true
                spacing:3
                Txt {Layout.fillWidth:true;text:relative.t.meta.title;font.weight:Font.DemiBold}
                Txt {
                    Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted
                    text:relative.modelData.role+"   ·   "+ui.model(relative.t.recipe.model)+"   ·   "+ui.time(relative.t.duration)
                }
            }
            Btn {
                objectName:"compareVersion"+relative.index
                symbol:"columns-2";text:qsTr("Compare")
                onClicked:{const pair=[dialog.focusId,relative.t.id];dialog.close();compareDialog.show(pair)}
            }
            Btn{
                objectName:"openVersion"+relative.index
                symbol:win.rtl?"arrow-left":"arrow-right";hint:qsTr("Open version")
                onClicked:dialog.focusId=relative.t.id
            }
        }
    }
}
