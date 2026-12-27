pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: nav
    color: ui.side
    property int inset: win.rail ? 10 : ui.px(14)
    readonly property bool tight:win.height<ui.px(815)
    readonly property string installPercent:win.installProgress.total?
        Math.floor(100*win.installProgress.received/win.installProgress.total)+"%":""
    Divider { anchors.right: parent.right; height: parent.height }
    component Link:NavRow {
        // Keep the footer clear of the player and leave room for playlists.
        implicitHeight:Math.min(ui.px(nav.tight?32:38),Math.floor(nav.height/(nav.tight?19.5:24)))
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: nav.inset
        anchors.rightMargin: nav.inset
        anchors.bottomMargin: nav.tight ? 6 : 13
        spacing: nav.tight ? 1 : 3
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: win.headerHeight
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: win.rail ? 0 : 8
                spacing: ui.px(11)
                Item { Layout.fillWidth: true; visible: win.rail }
                Row {
                    LayoutMirroring.enabled: false
                    rotation: 12
                    spacing: ui.px(2)
                    Repeater {
                        model: [11,23,33,23,11]
                        delegate: Rectangle {
                            required property int modelData
                            required property int index
                            width: ui.px(5)
                            height: ui.px(modelData)
                            y: (ui.px(33)-height)/2
                            radius: width/2
                            color: [ui.orange, "#fa9ab3", "#ee98dd", "#bf9cf9",ui.active][index]
                        }
                    }
                }
                Txt { text: "Gen Tracks"; font.pixelSize: ui.px(21); font.letterSpacing: -0.6; font.weight: Font.Bold; visible: !win.rail }
                Item { Layout.fillWidth: true }
            }
        }
        Link {
            objectName: "navStudio"; Layout.fillWidth: true; text: qsTr("Studio")
            symbol: "audio-lines"; current: win.page==="studio"; onClicked: win.go("studio")
        }
        Link {
            objectName: "navQueue"; Layout.fillWidth: true; text: qsTr("Queue")
            symbol: "layers"; current: win.page==="queue"
            badge: win.pending.length>0 ? String(win.pending.length) : ""
            onClicked: win.go("queue")
        }
        Link {
            objectName:"navBroadcast"; Layout.fillWidth:true; text:qsTr("Broadcast")
            symbol:"radio";current:win.page==="broadcast"
            iconColor:backend.broadcast.active?ui.danger:current?ui.active:ui.muted
            badge:backend.broadcast.liveCount?qsTr("Live"):backend.broadcast.active?"…":""
            onClicked:win.go("broadcast")
        }
        Item { Layout.preferredHeight: nav.tight ? 5 : 16 }
        Tagline {
            visible: !win.rail
            Layout.leftMargin: 12
            Layout.bottomMargin: 6
            text: qsTr("Library")
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.15
            font.pixelSize: ui.px(11)
            color: ui.faint
        }
        Divider { visible: win.rail; Layout.fillWidth:true; Layout.bottomMargin: 8 }
        Link {
            objectName: "navTracks"; Layout.fillWidth: true; text: qsTr("All tracks"); symbol: "library"
            current: win.page==="all"; badge: String(win.activeTracks.length)
            onClicked: win.go("all")
        }
        Link {
            objectName: "navMedia"; Layout.fillWidth: true; text: qsTr("Media manager"); symbol: "files"
            current: win.page==="media"; onClicked: win.go("media")
        }
        Link {
            objectName: "navReview"; Layout.fillWidth: true; text: qsTr("Review"); symbol: "star"
            current: win.page==="review"; onClicked: win.go("review")
        }
        Link {
            objectName: "navFavorites"; Layout.fillWidth: true; text: qsTr("Favorites"); symbol: "heart"
            current: win.page==="favorites"
            badge: win.favoriteCount ? String(win.favoriteCount) : ""
            onClicked: win.go("favorites")
        }
        Link {
            objectName: "navAlbums"; Layout.fillWidth: true; text: qsTr("Albums"); symbol: "disc-album"
            current: win.page==="albums"||win.page==="album"; onClicked: win.go("albums")
        }
        Link {
            Layout.fillWidth: true; text: qsTr("Recently played"); symbol: "history"
            current: win.page==="history"; onClicked: win.go("history")
        }
        Link {
            objectName: "navPrompts"; Layout.fillWidth: true; text: qsTr("Saved prompts"); symbol: "bookmark"
            current: win.page==="prompts"; onClicked: win.go("prompts")
        }
        Link {
            Layout.fillWidth: true; text: qsTr("Trash"); symbol: "trash-2"
            current: win.page==="trash"; onClicked: win.go("trash")
        }
        Divider { Layout.fillWidth: true; Layout.margins: nav.tight ? 5 : 11 }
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
            readonly property int count:win.modelCount+win.artModels.filter(m=>m.enabled).length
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
        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            NavRow {
                objectName: "navSettings"; Layout.fillWidth: true; text: qsTr("Settings"); symbol: "settings"
                badge:nav.tight?nav.installPercent:""
                onClicked: settingsDialog.show(win.installingId?1:0)
            }
            Btn { visible: !win.rail; symbol: "keyboard"; iconSize: 18; ink: ui.muted; hint: qsTr("Keyboard shortcuts"); onClicked: help.open() }
        }
    }
}
