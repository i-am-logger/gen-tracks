pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"exportSet"
    heading:mixId?qsTr("Export DJ set"):qsTr("Export tracks")
    property int mixId:0
    targetWidth:ui.px(552)
    property var ids:[]
    property string format:"flac"
    property string parentFolder:""
    property bool writing:false
    property int done:0
    readonly property var track:ids.length?win.findTrack(ids[0]):null
    readonly property string name:folder.text.trim()
    readonly property string pattern:templateField.text.trim()
    readonly property bool validName:!!name && name!=="."&&name!==".."&&!/[\/\\]/.test(name)
    readonly property bool validPattern:!!pattern&&!/[{}\/\\]/.test(pattern.replace(/\{(title|artist|album|genre|model|seed|number|id|key|bpm)\}/g,""))
    readonly property string example:{
        const t=track
        if(!t||!validPattern)return ""
        const keys={title:t.meta.title,artist:t.meta.artist,genre:t.meta.genre,album:t.meta.album,
            key:t.meta.key,bpm:t.meta.bpm||"",seed:t.recipe.seed??"",number:"01",model:(win.allModels.find(m=>m.id===t.recipe.model)||{}).name||"Imported",id:t.id}
        const stem=pattern.replace(/\{(\w+)\}/g,(_,key)=>String(keys[key]??""))
            .replace(/[\/\\:?*\x22<>|\x00-\x1f]/g,"_").slice(0,90).replace(/^[ .]+|[ .]+$/g,"")
        return (stem||"Track")+"."+format
    }
    function showMix(mix) {
        if(!mix?.dj)return
        show([mix.id,...mix.dj.cues.map(c=>c.track)],mix.dj.brief.title,mix.id)
    }
    function show(selection,title="",master=0){
        if(!selection.length||writing)return
        mixId=master
        if(master)format="flac"
        ids=selection.slice()
        folder.text=(title||track?.meta.album||"Gen Tracks").replace(/[\/\\]/g,"_")
        if(!templateField.text)templateField.text="{number} - {title}"
        parentFolder=""
        done=0
        open()
    }
    onOpened:{folder.forceActiveFocus();folder.selectAll()}
    confirmIcon:"download"
    confirmText:writing?qsTr("Exporting %1 of %2").arg(done).arg(ids.length):parentFolder?qsTr("Export"):qsTr("Choose location")
    canAccept:!writing&&!!track&&(!!mixId||validPattern)&&validName
    function write(){
        if(!canAccept||!parentFolder)return
        writing=true
        if(mixId)backend.request({op:"exportDjSet",id:mixId,path:parentFolder+"/"+name,format:format})
        else backend.request({op:"exportMany",ids:ids,path:parentFolder+"/"+name,pattern:pattern,format:format})
    }
    cancelText:writing?qsTr("Hide"):qsTr("Cancel")
    onAccepted:if(parentFolder)write();else backend.pickFolder("copies","")
    Connections {
        target:backend
        function onFolderSelected(kind,path){
            if(kind==="copies"&&dialog.visible) {
                dialog.parentFolder=path
                dialog.write()
            }
        }
        function onFailed(message){dialog.writing=false}
        function onEventReceived(e){
            if(e.event==="exportProgress")dialog.done=e.number
            if(e.event==="copies"){dialog.writing=false;dialog.close()}
        }
    }
    RowLayout {
        Layout.fillWidth:true
        Txt{Layout.fillWidth:true;font.weight:Font.DemiBold;text:qsTr("%Ln tracks selected","",dialog.ids.length)}
        Pick {
            objectName:"exportType"
            items:(dialog.mixId?["flac","wav","mp3"]:["flac","wav","mp3","json"]).map(f=>({key:f,label:f.toUpperCase()}))
            value:dialog.format;enabled:!dialog.writing
            onSelected:k=>dialog.format=k
        }
    }
    Tagline{text:qsTr("New folder name")}
    Field{id:folder;objectName:"exportFolder";Layout.fillWidth:true;enabled:!dialog.writing;maximumLength:110;symbol:"folder-open"}
    Tagline{visible:!dialog.mixId;text:qsTr("Filename pattern")}
    Field{id:templateField;objectName:"exportPattern";visible:!dialog.mixId;Layout.fillWidth:true;enabled:!dialog.writing;maximumLength:128}
    Flow {
        visible:!dialog.mixId
        Layout.fillWidth:true
        spacing:4;enabled:!dialog.writing
        Repeater{
            model:["number","title","artist","album","genre","model","key","bpm","seed","id"]
            delegate:Btn {
                required property string modelData
                text:"{"+modelData+"}";kind:"subtle"
                textSize:ui.sm;implicitHeight:ui.px(27);pad:8
                onClicked:{
                    templateField.insert(templateField.cursorPosition,text)
                    templateField.forceActiveFocus()
                }
            }
        }
    }
    Txt {
        visible:!dialog.mixId
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.weight:Font.DemiBold
        color:dialog.validName&&dialog.validPattern?ui.active:ui.orange
        text:dialog.validName&&dialog.validPattern?dialog.name+"/"+dialog.example:qsTr("Use the listed fields and leave out path separators.")
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:ui.sm;color:ui.muted
        text:dialog.mixId?qsTr("Includes the continuous mix, individual tracks, a portable M3U8 playlist, a CUE sheet and a timestamped tracklist."):
             dialog.format==="json"?qsTr("Includes the prompt, lyrics, model settings and reference path, if used."):
             qsTr("Choose where to create this folder. Files use library tags. Duplicate names get a number.")
    }
    Btn{
        text:dialog.parentFolder;hint:qsTr("Choose folder")
        Layout.maximumWidth:dialog.width-2*dialog.inset
        symbol:"folder-open";visible:!!dialog.parentFolder;enabled:!dialog.writing
        onClicked:backend.pickFolder("copies",dialog.parentFolder)
    }
}
