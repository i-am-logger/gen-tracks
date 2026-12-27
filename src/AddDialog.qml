pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"addDialog"
    heading:win.page==="media"?qsTr("Manage playlists"):qsTr("Add to playlist")
    property var ids:[]
    property string label:""
    property bool bulk:false
    function show(t){ids=[t.id];label=t.meta.title;bulk=false;open()}
    function showMany(tracks){
        ids=tracks.slice()
        label=qsTr("%Ln tracks selected","",ids.length)
        bulk=true
        open()
    }
    confirmText:qsTr("Done");cancelText:""
    extraText:qsTr("New playlist");extraIcon:"plus"
    onExtra:{close();nameDialog.playlist(null,ids)}
    onAccepted:{if(bulk)collection.endSelection();close()}
    Txt {Layout.fillWidth:true;text:dialog.label;color:ui.muted}
    Txt {
        visible:win.page==="media"&&win.manualPlaylists.length>0
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.soft
        text:qsTr("Click a playlist to add the selection. Click a checked playlist to remove it. Changes apply immediately.")
    }
    Repeater {
        model:dialog.visible?win.manualPlaylists:[]
        delegate:NavRow {
            required property var modelData
            objectName:"addTo"+modelData.id
            readonly property int included: {
                const members=new Set(modelData.members)
                return dialog.ids.filter(id=>members.has(id)).length
            }
            Layout.fillWidth:true
            current:included===dialog.ids.length
            symbol:current?"circle-check":included?"minus":"list-music"
            badge:dialog.bulk?included+" / "+dialog.ids.length:""
            text:modelData.name;compact:false
            onClicked:{
                const action={op:"membership",list:modelData.id,present:!current}
                if(dialog.bulk)action.ids=dialog.ids
                else action.id=dialog.ids[0]
                backend.request(action)
            }
        }
    }
    Txt {visible:!win.manualPlaylists.length;text:qsTr("Create a playlist to add your selection.");color:ui.soft;wrapMode:Text.Wrap;Layout.fillWidth:true}
}
