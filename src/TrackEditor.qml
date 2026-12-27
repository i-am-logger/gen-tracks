pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"editor"
    heading:qsTr("Edit track")
    targetWidth:ui.px(600)
    property int trackId:0
    property int chosen:0
    property string imageId:""
    property string original:""
    readonly property var fields:({title:titleField.text,artist:artist.text,album:album.text,genre:genre.text,cover:chosen,artwork:imageId,
                                   bpm:Number(bpm.text)||0,key:musicKey.text,tags:tags.text,notes:notes.text})
    protect:original!=="" && JSON.stringify(fields)!==original
    confirmText:qsTr("Save changes")
    canAccept:!picker.pending&&!!titleField.text.trim() && (!bpm.text || bpm.acceptableInput)
    gap:ui.px(9)
    function show(t){
        trackId=t.id
        const m=t.meta
        titleField.text=m.title
        artist.text=m.artist
        album.text=m.album
        genre.text=m.genre
        bpm.text=m.bpm?String(m.bpm):""
        musicKey.text=m.key
        notes.text=m.notes
        tags.text=m.tags
        chosen=m.cover
        imageId=m.artwork||""
        picker.reset()
        original=JSON.stringify(fields)
        open()
    }
    onOpened:{titleField.forceActiveFocus();titleField.selectAll()}
    onAccepted:{
        if(!canAccept)return
        // A background cover may have finished while the user edited the title.
        const old=JSON.parse(original)
        const values=Object.assign({},fields)
        if(old.artwork===imageId&&old.cover===chosen){delete values.artwork;delete values.cover}
        backend.request({op:"edit",id:trackId,fields:values})
    }
    onDismiss:win.ask(qsTr("Discard edits?"),qsTr("Your unsaved changes will be lost."),qsTr("Discard"),()=>dialog.close())
    Tagline{text:qsTr("Title")}
    Field {
        id:titleField;objectName:"editTitle"
        Layout.fillWidth:true;maximumLength:240
        placeholderText:qsTr("Track title")
        onAccepted:if(dialog.canAccept)dialog.accepted()
    }
    GridLayout {
        columns:2
        Layout.fillWidth:true
        columnSpacing:12;rowSpacing:8
        Tagline{text:qsTr("Artist")}
        Tagline{text:qsTr("Album")}
        Field{id:artist;objectName:"editArtist";Layout.fillWidth:true;placeholderText:qsTr("Artist name")}
        Field{id:album;Layout.fillWidth:true;placeholderText:qsTr("Album name")}
        Tagline{text:qsTr("Genre")}
        RowLayout {
            Layout.fillWidth:true;spacing:10
            Tagline{Layout.fillWidth:true;text:qsTr("Tempo")}
            Tagline{Layout.fillWidth:true;text:qsTr("Key")}
        }
        Field{id:genre;objectName:"editGenre";Layout.fillWidth:true;placeholderText:qsTr("Genre");maximumLength:80}
        RowLayout {
            Layout.fillWidth:true;spacing:10
            Field{id:bpm;Layout.fillWidth:true;implicitWidth:96;validator:IntValidator{bottom:0;top:999}
              placeholderText:"BPM"}
            Field{id:musicKey;Layout.fillWidth:true;implicitWidth:96;placeholderText:qsTr("Key")}
        }
    }
    function addSuggestions(suggestedGenre,values) {
        if(suggestedGenre)genre.text=suggestedGenre
        if(!values.trim())return
        const unique=[]
        for(const word of (tags.text+","+values).split(",")){
            const clean=word.trim()
            if(clean&&!unique.some(v=>v.toLowerCase()===clean.toLowerCase()))unique.push(clean)
        }
        tags.text=unique.join(", ")
    }
    RowLayout{
        Layout.fillWidth:true
        Tagline{Layout.fillWidth:true;text:qsTr("Tags")}
        Btn{
            objectName:"tagAssistant";symbol:"tags";text:qsTr("Suggest tags");iconColor:ui.active
            implicitHeight:ui.px(28);textSize:ui.px(13)
            onClicked:assistDialog.show("tags")
        }
    }
    Field{id:tags;objectName:"editTags";Layout.fillWidth:true;placeholderText:qsTr("Separate tags with commas")}
    Tagline{text:qsTr("Notes")}
    Memo{id:notes;Layout.fillWidth:true;Layout.preferredHeight:ui.px(68);placeholder:qsTr("Production notes, ideas or credits")}
    RowLayout {
        Layout.fillWidth:true
        Tagline{Layout.fillWidth:true;text:qsTr("Cover art")}
        Cover {
            objectName:"customArt"
            visible:!!dialog.imageId
            edge:ui.px(46);custom:dialog.imageId;cover:dialog.chosen
        }
        ImageChooser {
            id:picker;objectName:"pickArtwork"
            onChosen:(id,path)=>dialog.imageId=id
        }
        Btn {
            objectName:"editGenerateCover"
            symbol:"wand-sparkles";kind:"outline";text:qsTr("Generate cover")
            iconColor:ui.active;enabled:!picker.pending
            onClicked:coverDialog.show(win.findTrack(dialog.trackId),"editor",dialog.fields)
        }
    }
    GridLayout {
        id:covers
        columns:8
        rowSpacing:7;columnSpacing:7
        Layout.fillWidth:true
        Repeater {
            model:16
            delegate:Btn {
                id:tile
                required property int index
                Layout.fillWidth:true
                Layout.preferredHeight:width
                Layout.preferredWidth:40
                hint:qsTr("Cover %1").arg(index+1)
                onClicked:{dialog.chosen=index;dialog.imageId="";picker.reset()}
                background:Rectangle {
                    radius:ui.radius
                    color:"transparent"
                    border.width:2
                    border.color:!dialog.imageId && dialog.chosen===tile.index?ui.accent:tile.hovered||tile.visualFocus?ui.muted:"transparent"
                }
                contentItem: Item {
                    Cover{anchors.centerIn:parent;edge:Math.max(1,Math.round(parent.width-7));cover:tile.index;rounding:6}
                    Rectangle {
                        anchors.right:parent.right;anchors.bottom:parent.bottom
                        visible:!dialog.imageId && dialog.chosen===tile.index
                        width:18;height:18;radius:9;color:ui.accent
                        Glyph {anchors.centerIn:parent;name:"check";edge:13;tint:ui.accentText}
                    }
                }
            }
        }
    }
}
