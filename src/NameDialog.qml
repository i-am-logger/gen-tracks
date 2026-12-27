import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"nameDialog"
    property string mode:""
    property int listId:0
    property var trackIds:[]
    property var chooseDestination:null
    heading:mode==="playlist" ? (listId?qsTr("Rename playlist"):qsTr("New playlist")) : mode==="genre"?qsTr("Custom genre"):qsTr("Save prompt")
    confirmText:mode==="genre"?qsTr("Apply"):mode==="playlist"&&!listId?qsTr("Create"):qsTr("Save")
    extraText:mode==="playlist"&&!listId&&!trackIds.length&&!chooseDestination?qsTr("Smart playlist"):""
    extraIcon:"list-filter"
    onExtra:{dialog.close();smartDialog.show()}
    canAccept:!!input.text.trim()
    function playlist(p,track,choose=null){
        listId=p?p.id:0
        trackIds=Array.isArray(track)?track:(track?[track.id]:[])
        chooseDestination=choose
        mode="playlist"
        input.text=p?p.name:""
        open()
    }
    function saved(id){
        close()
        if(chooseDestination)chooseDestination(id)
        else if(!trackIds.length)win.go("playlist",id)
        else {collection.endSelection();win.notice(qsTr("Added to playlist"))}
    }
    function preset(){
        mode="preset"
        input.text=compose.title||compose.prompt.slice(0,45)
        open()
    }
    property bool bulkGenre:false
    function genre(multiple=false){bulkGenre=multiple;mode="genre";input.text=multiple?"":compose.genre;open()}
    onOpened:{input.forceActiveFocus();input.selectAll()}
    onAccepted:{
        if(!canAccept)return
        if(mode==="playlist")backend.request({op:"playlist",id:listId||null,name:input.text.trim(),tracks:trackIds})
        if(mode==="preset")backend.request({op:"preset",name:input.text.trim(),recipe:compose.recipe})
        if(mode==="genre"){
            if(bulkGenre)collection.editGroup({genre:input.text.trim()})
            else compose.genre=input.text.trim()
            close()
        }
    }
    Field {
        id:input;objectName:"nameField"
        Layout.fillWidth:true
        maximumLength:dialog.mode==="genre"?80:90
        placeholderText:dialog.mode==="genre"?qsTr("Genre"):qsTr("Name")
        onAccepted: if(dialog.canAccept)dialog.accepted()
    }
}
