pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: nav
    color: ui.side
    property int inset: win.narrowWindow ? 7 : win.rail ? 10 : ui.px(14)
    readonly property bool tight:win.compactLayout||win.height<ui.px(815)
    // Reserve space for playlists and the footer before adding library shortcuts.
    readonly property int listSpace:height-(win.hasUpdate?ui.barHeight(win.rail?36:56):0)
    readonly property int direct:listSpace>=ui.px(680)?7:listSpace>=ui.px(600)?5:
                                listSpace>=ui.px(530)?3:listSpace>=ui.px(470)?1:0
    readonly property bool separateHelp:listSpace>=ui.px(428)
    readonly property bool snug:win.hasUpdate&&listSpace<ui.px(365)
    readonly property var libraryLinks:[
        {key:"media",name:"navMedia",icon:"files",label:qsTr("Media manager")},
        {key:"review",name:"navReview",icon:"star",label:qsTr("Review")},
        {key:"favorites",name:"navFavorites",icon:"heart",label:qsTr("Favorites")},
        {key:"albums",name:"navAlbums",icon:"disc-album",label:qsTr("Albums")},
        {key:"history",name:"navHistory",icon:"history",label:qsTr("Recently played")},
        {key:"prompts",name:"navPrompts",icon:"bookmark",label:qsTr("Saved prompts")},
        {key:"trash",name:"navTrash",icon:"trash-2",label:qsTr("Trash")}
    ]
    readonly property string currentPage:win.page==="album"?"albums":win.page
    readonly property string installPercent:win.installProgress.total?
        Math.floor(100*win.installProgress.received/win.installProgress.total)+"%":""
    Divider { anchors.right: parent.right; height: parent.height }
    component Link:NavRow {
        implicitHeight:Math.max(ui.barHeight(30),Math.min(ui.px(nav.tight?32:38),Math.floor(nav.height/(nav.tight?18:25))))
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: nav.inset
        anchors.rightMargin: nav.inset
        anchors.bottomMargin: nav.tight ? 6 : 13
        spacing: win.height<ui.px(645) ? 0 : nav.tight ? 1 : 2
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: win.headerHeight
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: win.rail ? 0 : 8
                spacing: ui.px(11)
                Item { Layout.fillWidth: true; visible: win.rail }
                Brand { compact: win.rail }
                Item { Layout.fillWidth: true }
            }
        }
        Link {
            objectName: "navStudio"; Layout.fillWidth: true; text: qsTr("Studio")
            symbol: "audio-lines"; current: win.page==="studio"; onClicked: win.go("studio")
        }
        Link {
            objectName:"navPodcast"; Layout.fillWidth:true; text:qsTr("Podcast")
            symbol:"mic";current:win.page==="podcast"
            badge:podcast.busy?"…":""
            onClicked:win.go("podcast")
        }
        Link {
            objectName: "navQueue"; Layout.fillWidth: true; text: qsTr("Queue")
            symbol: "layers"; current: win.page==="queue"
            badge: win.pending.length>0 ? String(win.pending.length) : ""
            onClicked: win.go("queue")
        }
        Link {
            objectName:"navBroadcast"; Layout.fillWidth:true; text:qsTr("Broadcast")
            symbol:station.audioWarning?"volume-x":station.micOpen?"mic":station.appsOpen?"monitor":"radio";current:win.page==="broadcast"
            iconColor:station.audioWarning?ui.orange:backend.broadcast.active?ui.danger:current?ui.active:ui.muted
            badge:station.audioWarning?(backend.broadcast.streamMuted?qsTr("Muted"):qsTr("Silent")):
                backend.broadcast.liveCount?qsTr("Live"):backend.broadcast.active?"…":""
            onClicked:win.go("broadcast")
        }
        Item { Layout.preferredHeight: nav.snug ? 0 : nav.tight ? 5 : 16 }
        Tagline {
            visible: !win.rail&&nav.direct===nav.libraryLinks.length
            Layout.leftMargin: 12
            Layout.bottomMargin: 6
            text: qsTr("Library")
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.15
            font.pixelSize: ui.px(11)
            color: ui.faint
        }
        Divider { visible: win.rail; Layout.fillWidth:true; Layout.bottomMargin: nav.snug ? 0 : 8 }
        Link {
            objectName: "navTracks"; Layout.fillWidth: true; text: qsTr("All tracks"); symbol: "library"
            current: win.page==="all"; badge: String(win.activeTracks.length)
            onClicked: win.go("all")
        }
        Repeater {
            model:nav.libraryLinks
            delegate:Link {
                required property var modelData
                required property int index
                visible:index<nav.direct
                objectName:modelData.name
                Layout.fillWidth:true
                text:modelData.label;symbol:modelData.icon
                current:nav.currentPage===modelData.key
                badge:modelData.key==="favorites"&&win.favoriteCount?String(win.favoriteCount):""
                onClicked:win.go(modelData.key)
            }
        }
        Link {
            objectName:"navMore"
            Layout.fillWidth:true
            visible:nav.direct<nav.libraryLinks.length
            text:qsTr("Library")
            symbol:"ellipsis"
            current:nav.libraryLinks.slice(nav.direct).some(row=>nav.currentPage===row.key)
            onClicked:{
                const rows=nav.libraryLinks.slice(nav.direct).map(row=>Object.assign({},row,{selected:nav.currentPage===row.key}))
                if(!nav.separateHelp)rows.push({line:true},{key:"help",icon:"info",label:qsTr("Help")})
                options.show(this,rows,k=>{if(k==="help")help.show();else win.go(k)},ui.px(225))
            }
        }
        Divider { Layout.fillWidth: true; Layout.margins: nav.snug ? 1 : nav.tight ? 4 : 8 }
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: win.rail ? 0 : 12
            Layout.rightMargin: win.rail ? 0 : 3
            spacing: 0
            Item { Layout.fillWidth: true; visible: win.rail }
            Tagline {
                visible: !win.rail
                Layout.fillWidth: true
                text: qsTr("Playlists")
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 1.15
                font.pixelSize: ui.px(11)
                color: ui.faint
            }
            Btn {
                objectName: "newSmart"
                visible:!win.rail
                symbol:"list-filter";iconSize:ui.px(16);implicitHeight:29
                hint:qsTr("New smart playlist")
                onClicked:smartDialog.show()
            }
            Btn {
                objectName: "newPlaylist"
                symbol: win.rail ? "list-plus" : "plus"
                iconSize: 17
                hint: qsTr("New playlist")
                implicitHeight: 31
                onClicked: nameDialog.playlist(null,null)
            }
            Item { Layout.fillWidth: true; visible: win.rail }
        }
        ListView {
            id: lists
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: win.playlists
            currentIndex:win.playlists.findIndex(p=>p.id===(win.page==="playlist"?win.playlistId:compose.destination))
            onCurrentIndexChanged:if(currentIndex>=0)positionViewAtIndex(currentIndex,ListView.Contain)
            spacing: 1
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            delegate: NavRow {
                id: playlistRow
                objectName:"playlist"+index
                required property var modelData
                required property int index
                width: lists.width
                small: true
                symbol: modelData.mix?"disc-3":modelData.rule?"list-filter":"list-music"
                iconColor: [ui.active,ui.pink,ui.green,ui.blue,ui.orange][index%5]
                text: modelData.name
                current: win.page==="playlist" && win.playlistId===modelData.id
                destination: !modelData.rule&&compose.destination===modelData.id
                onClicked: win.go("playlist",modelData.id)
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: win.playlistMenu(playlistRow,playlistRow.modelData)
                }
            }
            NavRow {
                visible: !win.playlists.length && !win.rail
                small: true
                tint: ui.muted
                width: parent.width
                symbol: "list-plus"; text: qsTr("New playlist")
                onClicked: nameDialog.playlist(null,null)
            }
        }
        RowLayout {
            id:localSummary
            readonly property int count:win.modelCount+win.artModels.filter(m=>ui.usableLocal(m)).length
                +(backend.status.podcast?.engines||[]).filter(m=>ui.usableLocal(m)).length
            visible: !nav.tight && !win.rail
            Layout.fillWidth: true
            spacing: 0
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: ui.px(13)
                spacing: ui.px(9)
                Rectangle {
                    implicitHeight: 7; implicitWidth: 7; radius: 4
                    color: win.installingId?ui.active:localSummary.count ? ui.green : ui.orange
                }
                Txt {
                    Layout.fillWidth: true
                    color: ui.muted
                    font.pixelSize: ui.sm
                    text: nav.installPercent ? ui.model(win.installingId)
                        : win.installingId ? qsTr("Setting up %1").arg(ui.model(win.installingId))
                        : qsTr("%Ln local models","",localSummary.count)
                }
                Txt {
                    visible:!!win.installProgress.total
                    font.pixelSize:ui.sm;color:ui.active
                    text:nav.installPercent
                }
                TapHandler { onTapped: settingsDialog.show(1,win.artModels.some(m=>m.id===win.installingId)) }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
            Btn {
                objectName: "navCloud"
                readonly property bool verified: accounts.services.some(s=>accounts.state(s.id).connected)
                symbol: verified ? "cloud-check" : "cloud"
                iconSize: 18
                ink: verified ? ui.green : ui.muted
                hint: qsTr("Cloud API keys") + " · Ctrl + Alt + K"
                onClicked: settingsDialog.show(3)
            }
        }
        UpdateNotice {
            visible:win.hasUpdate
            Layout.fillWidth:true
            Layout.topMargin:nav.tight?0:ui.px(4)
            Layout.bottomMargin:nav.tight?0:ui.px(4)
        }
        Link {
            objectName:"navHelp";Layout.fillWidth:true
            visible:nav.separateHelp
            text:qsTr("Help");symbol:"info";badge:"F1"
            onClicked:help.show()
        }
        Link {
            objectName:"navSettings";Layout.fillWidth:true;text:qsTr("Settings");symbol:"settings"
            badge:nav.tight?nav.installPercent:""
            onClicked:settingsDialog.show(win.installingId?1:0)
        }
    }
}
