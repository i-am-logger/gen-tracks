pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

Item {
    id:deskRoot
    readonly property Design ui: Design { followZoom: deskRoot.visible }
    objectName:"broadcastPage"
    readonly property var air:backend.broadcast
    readonly property var feed:air.feed
    readonly property var channels:Array.from(air.channels)
    readonly property var enabledChannels:channels.filter(c=>c.selected)
    readonly property bool sendsVideo:enabledChannels.some(c=>c.service!=="icecast")
    readonly property bool insecure:enabledChannels.some(c=>c.endpoint.startsWith("http:")||c.endpoint.startsWith("rtmp:"))
    readonly property bool viewing:visible&&win.visibility!==Window.Minimized&&!win.fullView
    readonly property bool desktop:feed.mode==="screen"||feed.mode==="area"
    readonly property bool audioOnly:air.active&&!air.video
    readonly property bool stacked:panels.columns===1
    readonly property bool atTargets:viewport.contentY>targets.y*.60
    readonly property bool hasCover:!!String(feed.cover)
    readonly property bool canDrop:viewing&&!win.modalOpen&&!(air.active&&desktop)
    readonly property bool canStart:!air.active&&!air.loading&&enabledChannels.length>0&&player.hasSong&&
        !channels.some(c=>c.busy||c.selected&&!c.configured)&&(!sendsVideo||feed.ready)
    readonly property var sources:[
        {key:"party",label:qsTr("Party mode"),icon:"sparkles"},
        {key:"radio",label:qsTr("Radio"),icon:"radio"},
        {key:"cover",label:qsTr("Cover"),icon:"image"},
        {key:"screen",label:qsTr("Screen"),icon:"monitor"},
        {key:"area",label:qsTr("Area"),icon:"area"}
    ]
    readonly property var qualities:[
        {key:0,label:"720p  ·  4 Mbps",height:720,kbps:4000},
        {key:1,label:"1080p  ·  9 Mbps",height:1080,kbps:9000},
        {key:2,label:"720p  ·  2.5 Mbps",height:720,kbps:2500},
        {key:3,label:"720p  ·  6 Mbps",height:720,kbps:6000}
    ]
    readonly property var skins:[
        {id:"sleeve",name:qsTr("Sleeve"),poster:true},
        {id:"pulse",name:qsTr("Pulse"),poster:true},
        {id:"dusk",name:qsTr("Dusk"),poster:true}
    ].concat(listening.skins)
    readonly property var colors:({
        studio:["#333d67","#bcceff"],amp:["#384817","#d2ff57"],cassette:["#77321e","#ffb473"],
        orbit:["#124054","#7ae9f9"],horizon:["#502353","#ff9cec"],vinyl:["#204038","#aff1c2"]
    })
    property bool prepared:false
    property string effect:listening.scene
    property string skin:"sleeve"
    property int quality:0
    property bool titles:true
    property bool fillCover:false
    property bool loop:true
    property string name:"Gen Tracks Radio"
    readonly property string stationName:name.trim()||"Gen Tracks Radio"
    readonly property var scene:listening.scenes.find(s=>s.id===effect)||listening.scenes[0]
    readonly property var skinSpec:skins.find(s=>s.id===skin)||skins[0]
    readonly property var radioColors:colors[skinSpec.id]||colors.studio
    readonly property var preset:qualities[quality]
    readonly property string sourceName:feed.mode==="party"?scene.name:feed.mode==="radio"?skinSpec.name:
        sources.find(s=>s.key===feed.mode)?.label||""
    readonly property var saved:({
        effect:effect,skin:skin,quality:quality,titles:titles,fillCover:fillCover,
        loop:loop,name:name,mode:desktop?"party":feed.mode
    })
    onSavedChanged:if(win.ready&&prepared)draftTimer.restart()
    function restore(p) {
        if(!p||air.active)return
        if(listening.scenes.some(s=>s.id===p.effect))effect=p.effect
        if(skins.some(s=>s.id===p.skin))skin=p.skin
        if(Number.isInteger(p.quality)&&qualities[p.quality])quality=p.quality
        titles=p.titles!==false
        loop=p.loop!==false
        fillCover=!!p.fillCover
        if(typeof p.name==="string")name=p.name.slice(0,80)
        if(["party","radio","cover"].includes(p.mode))feed.choose(p.mode)
    }
    function serviceName(service) {
        return ({"icecast":"Icecast","youtube":"YouTube","x":"X"})[service]
    }
    function setup(channel){editor.edit(channel)}
    function jumpPanels(){
        viewport.cancelFlick()
        viewport.contentY=atTargets?0:Math.max(0,Math.min(targets.y,viewport.contentHeight-viewport.height))
    }
    function dropCover(path){
        feed.chooseCover(path)
        if(String(feed.cover)===String(path))feed.choose("cover")
    }
    function playList(id){
        const list=win.playlists.find(p=>p.id===id)
        const pool=list?list.members.map(n=>win.trackMap[n]).filter(t=>t&&!t.meta.trashed&&t.meta.review!=="archive"):win.activeTracks
        const songs=autoDj.active?pool.filter(autoDj.song):pool
        if(!songs.length){win.notice(qsTr("This playlist has no playable tracks."));return}
        player.play(songs[0],0,songs)
        player.sourcePlaylist=id
    }
    function review(){
        if(!enabledChannels.length){viewport.contentY=0;return}
        if(canStart)check.open()
    }
    function start(){
        if(!canStart)return
        win.stopMonitor()
        if(!sendsVideo&&feed.sharing)feed.release()
        if(air.start(preset.height,preset.kbps,stationName)){
            check.close()
            if(!player.playing)player.toggleCurrent()
        }else check.close()
    }
    function showFeed(){
        if(!prepared)return
        if(viewing)air.loadProfiles()
        feed.view(viewing&&!audioOnly)
    }
    onViewingChanged:showFeed()
    onAudioOnlyChanged:showFeed()
    Component { id:program;BroadcastScene {desk:deskRoot} }
    Component.onCompleted:{
        feed.prepare(program,win)
        prepared=true
        showFeed()
    }
    Connections {
        target:deskRoot.air
        function onFailed(text){win.notice(text,qsTr("Broadcast"),()=>win.go("broadcast"))}
    }
    Connections {
        target:deskRoot.feed
        function onCoverError(message){win.notice(message)}
    }

    Flickable {
        id:viewport
        anchors.fill:parent
        boundsBehavior:Flickable.StopAtBounds
        clip:true
        contentWidth:width
        contentHeight:panels.implicitHeight+ui.px(24)
        ScrollBar.vertical:ScrollBar {policy:ScrollBar.AsNeeded}
        GridLayout {
            id:panels
            columns:viewport.width>=ui.px(780)?2:1
            width:Math.min(viewport.width-ui.px(10),ui.px(1630))
            rowSpacing:ui.px(18)
            columnSpacing:ui.px(22)
            BroadcastSources {
                desk:deskRoot
                visible:!deskRoot.audioOnly
                Layout.fillWidth:true
                Layout.preferredWidth:1
                Layout.alignment:Qt.AlignTop
            }
            Loader {
                visible:deskRoot.audioOnly
                active:visible
                Layout.fillWidth:true
                Layout.preferredWidth:1
                Layout.preferredHeight:Math.min(ui.px(545),width*.64,deskRoot.height)
                Layout.alignment:Qt.AlignTop
                sourceComponent:BroadcastRadio {desk:deskRoot}
            }
            BroadcastTargets {
                id:targets
                desk:deskRoot
                Layout.alignment:Qt.AlignTop
                Layout.preferredWidth:panels.columns===1?1:Math.max(ui.px(298),Math.min(ui.px(376),panels.width*.31))
                Layout.fillWidth:panels.columns===1
            }
        }
    }

    BroadcastSetup { id:editor;desk:deskRoot }
    Modal {
        id:check
        objectName:"broadcastConfirm"
        heading:qsTr("Start broadcasting?")
        confirmText:qsTr("Go live")
        confirmIcon:"radio"
        targetWidth:ui.px(505)
        canAccept:deskRoot.canStart
        onAccepted:deskRoot.start()
        RowLayout {
            Layout.fillWidth:true
            Cover {meta:player.current?.meta||null;edge:ui.px(46)}
            ColumnLayout {
                Layout.fillWidth:true;spacing:ui.px(3)
                Txt {
                    Layout.fillWidth:true
                    text:player.current?.meta?.title||qsTr("Nothing playing")
                    font.weight:Font.DemiBold
                }
                Tagline {
                    Layout.fillWidth:true
                    text:win.playlists.find(p=>p.id===player.sourcePlaylist)?.name||(!player.order.length?qsTr("All tracks"):qsTr("Current queue"))
                }
            }
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            text:qsTr("The main player will start or continue playing. Everyone listening will hear track changes, even when your speakers are muted.")
            color:ui.soft
        }
        Repeater {
            model:check.visible?deskRoot.enabledChannels:[]
            delegate:RowLayout {
                required property var modelData
                Layout.fillWidth:true
                Glyph {name:modelData.service==="icecast"?"headphones":"monitor";tint:ui.active}
                Txt { text:deskRoot.serviceName(modelData.service);font.weight:Font.Bold }
                Txt {
                    Layout.fillWidth:true
                    horizontalAlignment:Text.AlignRight
                    text:modelData.service==="icecast"?qsTr("Audio only")+"  ·  MP3":deskRoot.sourceName+"  ·  "+deskRoot.preset.label
                    color:ui.soft
                }
            }
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            visible:deskRoot.desktop&&deskRoot.sendsVideo
            color:ui.orange
            text:qsTr("Everything in the preview, including notifications, will be shared. Check your screen before starting.")
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            visible:deskRoot.insecure
            color:ui.orange
            text:qsTr("An unencrypted connection can expose your key and stream. Use HTTPS or RTMPS when available.")
        }
        Txt {
            Layout.fillWidth:true;wrapMode:Text.Wrap
            visible:deskRoot.sendsVideo
            text:qsTr("Check visibility and start the event on YouTube or X if required. A connected encoder can still be in preview.")
            color:ui.muted;font.pixelSize:ui.sm
        }
    }
}
