pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"podcastPicker"
    required property var desk
    property int at:0
    property bool editing:false
    property bool voice:false
    property string category:""
    property string placement:"after"
    readonly property var song:desk.parts[at-1]?.kind==="music"?win.findTrack(desk.parts[at-1].track):null
    readonly property var rows:{
        if(!visible)return []
        const q=searchField.text.trim().toLowerCase()
        return win.activeTracks.filter(t=>(!category||(t.meta.kind||"music")===category)&&
            [t.meta.title,t.meta.artist,t.meta.album,t.meta.genre].join(" ").toLowerCase().includes(q))
    }
    function show(at,kind,editing){
        this.at=at
        this.editing=editing
        voice=kind==="recording"
        category=voice?(win.activeTracks.some(t=>t.meta.kind==="speech")?"speech":""):"music"
        placement=editing?desk.parts[at]?.placement||"after":"after"
        searchField.clear()
        open()
    }
    function choose(track){
        const value={kind:voice?"recording":"music",track:track.id,placement:voice&&song?placement:"after",
            offsetMs:editing&&voice?(desk.parts[at]?.offsetMs||0):0}
        desk.insert(at,[value],editing)
        close()
    }
    heading:voice?qsTr("Choose a voice recording"):qsTr("Choose a track")
    targetWidth:ui.px(644)
    extraText:qsTr("Import audio");extraIcon:"import"
    onExtra:{category="";searchField.clear();backend.importFiles()}
    onAboutToHide:desk.stopSample()
    RowLayout{
        Layout.fillWidth:true
        Field{
            id:searchField;objectName:"pickRecording"
            Layout.fillWidth:true;placeholderText:qsTr("Search your library");symbol:"search"
        }
        Pick{
            objectName:"pickRecordingKind"
            value:dialog.category
            items:[{key:"",label:qsTr("All types")},{key:"music",label:qsTr("Music"),icon:"music"},
                {key:"speech",label:qsTr("Speech"),icon:"mic"},{key:"show",label:qsTr("Shows"),icon:"radio"}]
            onSelected:k=>dialog.category=k
        }
    }
    RowLayout{
        Layout.fillWidth:true;visible:dialog.voice&&!!dialog.song
        Txt {Layout.fillWidth:true;text:dialog.song?.meta.title||"";color:ui.muted}
        Pick{
            objectName:"recordingPlacement"
            items:[{key:"after",label:qsTr("After track")},{key:"intro",label:qsTr("Over intro")},{key:"outro",label:qsTr("Over outro")}]
            value:dialog.placement;onSelected:k=>dialog.placement=k
        }
    }
    ListView{
        id:recordings
        objectName:"recordingList"
        Layout.fillWidth:true;implicitHeight:Math.max(ui.px(152),Math.min(ui.px(388),win.height-ui.px(329)))
        model:dialog.rows;clip:true;spacing:ui.px(3)
        boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ScrollBar{}
        delegate:Rectangle{
            id:row
            required property var modelData
            required property int index
            readonly property string source:"pick"+modelData.id
            width:recordings.width-10;height:ui.px(57);color:hot.hovered?ui.hover:"transparent";radius:ui.radius
            HoverHandler{id:hot}
            RowLayout{
                anchors.fill:parent;anchors.margins:ui.px(7);spacing:ui.px(10)
                Cover{edge:ui.px(40);meta:row.modelData.meta}
                ColumnLayout{
                    Layout.fillWidth:true
                    Txt{Layout.fillWidth:true;text:row.modelData.meta.title;font.weight:Font.DemiBold}
                    Txt{Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted;text:[row.modelData.meta.artist,row.modelData.meta.genre,ui.time(row.modelData.duration)].filter(Boolean).join("  ·  ")}
                    TapHandler{onTapped:dialog.choose(row.modelData)}
                    HoverHandler{cursorShape:Qt.PointingHandCursor}
                }
                Btn{
                    enabled:!backend.broadcast.active;hint:qsTr("Preview")
                    symbol:row.source===dialog.desk.previewing?"square":"play";solid:true
                    onClicked:{
                        if(row.source===dialog.desk.previewing){dialog.desk.stopSample();return}
                        dialog.desk.stopSample();dialog.desk.listen(row.modelData,row.source)
                    }
                }
                Btn{
                    objectName:"chooseRecording"+row.index;kind:"outline";symbol:"plus"
                    hint:qsTr("Add to show");onClicked:dialog.choose(row.modelData)
                }
            }
        }
        Empty{
            anchors.fill:parent;visible:!recordings.count;symbol:"file-audio"
            heading:qsTr("No matching recordings")
            explanation:qsTr("Import audio or change the type filter.")
            action:qsTr("Import audio")
            onClicked:dialog.extra()
        }
    }
    Txt{
        visible:dialog.voice;Layout.fillWidth:true
        color:ui.muted;font.pixelSize:ui.sm;wrapMode:Text.Wrap;elide:Text.ElideNone
        text:qsTr("Use your own station ID or voice-over. This adds the audio as recorded. To change its library type, use Media manager.")
    }
}
