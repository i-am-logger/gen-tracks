pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"albumDialog"
    targetWidth:ui.px(510)
    property var ids:[]
    property string picture:""
    property string pending:""
    property bool editing:false
    heading:editing?qsTr("Edit album"):qsTr("Create album")
    confirmText:qsTr("Apply")
    canAccept:!!title.text.trim()&&!pending&&ids.length>0
    function show(selection,existing=""){
        ids=selection.slice()
        editing=!!existing
        title.text=existing
        artist.text=""
        picture=""
        pending=""
        open()
    }
    onOpened:{title.forceActiveFocus();title.selectAll()}
    onAccepted:{
        const fields={album:title.text.trim()}
        if(artist.text.trim())fields.artist=artist.text.trim()
        if(picture)fields.artwork=picture
        backend.request({op:"edit",ids:ids,fields:fields})
    }
    Connections {
        target:backend
        function onSent(action) {
            if(dialog.visible && action.op==="artwork")dialog.pending=action.path
        }
        function onEventReceived(e) {
            if(!dialog.visible)return
            if(e.event==="artwork" && e.path===dialog.pending) {
                dialog.picture=e.id
                dialog.pending=""
            }
            if(e.event==="batchEdited" && e.fields.album) {
                dialog.close()
                win.openAlbum(e.fields.album)
            }
        }
        function onFailed(message){dialog.pending=""}
    }
    RowLayout {
        Layout.fillWidth:true;spacing:14
        Cover {
            visible:dialog.ids.length>0
            edge:ui.px(91)
            meta:dialog.ids.length && win.trackMap[dialog.ids[0]]?win.trackMap[dialog.ids[0]].meta:null
            custom:dialog.picture||(meta?meta.artwork||"":"")
        }
        ColumnLayout {
            Layout.fillWidth:true
            Tagline{text:qsTr("%Ln tracks selected","",dialog.ids.length)}
            Btn{objectName:"albumImage";kind:"outline";text:qsTr("Choose image");symbol:"image";enabled:!dialog.pending;onClicked:backend.pickArtwork()}
            Btn{visible:!!dialog.picture;text:qsTr("Keep individual covers");onClicked:dialog.picture=""}
        }
    }
    Tagline{text:qsTr("Album")}
    Field{id:title;objectName:"albumName";Layout.fillWidth:true;placeholderText:qsTr("Album name");maximumLength:180}
    Tagline{text:qsTr("Artist")}
    Field{id:artist;objectName:"albumArtist";Layout.fillWidth:true;placeholderText:qsTr("Keep individual artists");maximumLength:240}
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
        text:qsTr("These album details apply to the selected tracks. Existing albums with the same name are combined.")
    }
}
