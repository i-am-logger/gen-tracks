pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id: quickPalette
    objectName:"commandPalette"
    heading:qsTr("Quick actions")
    targetWidth:ui.px(630)
    property var pending:null
    readonly property var results:{
        if(!visible)return []
        const term=query.text.trim().toLowerCase()
        const words=term.split(/\s+/)
        const items=[]
        function add(icon,label,key,run,description="") {
            const value=label.toLowerCase()
            const haystack=value+" "+description.toLowerCase()+" "+key.toLowerCase()
            if(words.every(word=>haystack.includes(word)))
                items.push({order:items.length,icon:icon,label:label,key:key,run:run,sub:description,rank:value.startsWith(term)?0:1})
        }
        add("audio-lines",qsTr("Studio"),"Ctrl 1",()=>win.go("studio"))
        add("disc-3",qsTr("Create DJ set"),"Ctrl Alt D",()=>win.createSet(),qsTr("One playlist and a continuous mix"))
        add("auto-dj",qsTr("Auto DJ"),"Ctrl Shift D",()=>autoDjDialog.show(win.page==="playlist"?win.playlistId:0),qsTr("Mix songs during playback"))
        add("mic",qsTr("Podcast"),"Ctrl 0",()=>win.go("podcast"),qsTr("Radio show, speech and station IDs"))
        add("activity",qsTr("Model controls"),"",()=>modelControls.show(),qsTr("Start, stop or restart local models"))
        add("trash-2",qsTr("Clear queues and logs"),"",()=>cleanupDialog.show())
        add("library",qsTr("All tracks"),"Ctrl 2",()=>win.go("all"))
        add("files",qsTr("Media manager"),"Ctrl 8",()=>win.go("media"),qsTr("Bulk edit, playlists and files"))
        add("layers",qsTr("Queue"),"Ctrl 3",()=>win.go("queue"))
        add("radio",qsTr("Broadcast"),"Ctrl 9",()=>win.go("broadcast"),"Icecast · YouTube · X")
        add("star",qsTr("Review"),"Ctrl 6",()=>win.go("review"))
        add("heart",qsTr("Favorites"),"Ctrl 4",()=>win.go("favorites"))
        add("disc-album",qsTr("Albums"),"Ctrl 7",()=>win.go("albums"))
        add("bookmark",qsTr("Saved prompts"),"Ctrl 5",()=>win.go("prompts"))
        add("database-backup",qsTr("Back up now"),"",()=>backend.request({op:"backup"}))
        if(player.current)add("maximize-2",qsTr("Full-screen player"),"F11",()=>win.showStage())
        if(player.current)add("sparkles",qsTr("Party mode"),"F10",()=>win.toggleParty())
        if(player.current)add("picture-in-picture-2",qsTr("Mini player"),"Ctrl Shift Space",()=>miniPlayer.toggle())
        add("sliders-horizontal",qsTr("Equalizer"),"Ctrl Alt E",()=>equalizerDialog.open())
        add("palette",qsTr("Appearance"),"Ctrl .",()=>appearanceDialog.show(),qsTr("Accent color, spacing, corners and motion"))
        add("settings",qsTr("Settings"),"Ctrl ,",()=>settingsDialog.show())
        add("download",qsTr("Software updates"),"",()=>win.showUpdates(),win.hasUpdate?win.updateTitle+" · "+win.updateVersion:qsTr("Check for updates"))
        add("info",qsTr("About Gen Tracks"),"",()=>settingsDialog.show(4),[qsTr("Contributors"),qsTr("Automatic updates")].join(" · "))
        add("sparkles",qsTr("Setup and tour"),"Ctrl Shift F1",()=>welcome.show())
        add("layers",qsTr("Local models"),"Ctrl Alt M",()=>settingsDialog.show(1),"MiniMax Music 3 · ACE Music Flash · ACE-Step")
        add("cloud",qsTr("Cloud API keys"),"Ctrl Alt K",()=>settingsDialog.show(3),"ACE Cloud · Google Lyria · ElevenLabs · OpenRouter · Hermes")
        add("chart-column",qsTr("API usage"),"Ctrl Alt U",()=>usageDialog.show(),qsTr("Requests, audio and costs"))
        add("audio-waveform",qsTr("Reference audio"),"Ctrl R",()=>referenceDialog.show(null))
        add("sliders-horizontal",qsTr("Model settings"),"Ctrl M",()=>tuningDialog.show())
        add("wand-sparkles",qsTr("Enhance prompt"),"Ctrl J",()=>{win.createTrack();assistDialog.show("prompt")},"ACE-Step 5Hz · OpenRouter")
        add("columns-2",qsTr("Compare models"),"Ctrl Shift G",()=>{win.createTrack();compose.generate(true)})
        add("mic-2",qsTr("Vocals & lyrics"),"Ctrl L",()=>lyricsDialog.show())
        add("settings-2",qsTr("Track details"),"Ctrl D",()=>detailsDialog.show())
        add("import",qsTr("Import audio files"),"Ctrl O",()=>backend.importFiles())
        add("folder-input",qsTr("Import folder"),"Ctrl Shift O",()=>backend.pickFolder("import",""))
        add("list-plus",qsTr("New playlist"),"Ctrl Shift N",()=>nameDialog.playlist(null,null))
        add("list-filter",qsTr("New smart playlist"),"Ctrl Shift M",()=>smartDialog.show())
        add("history",qsTr("Recently played"),"",()=>win.go("history"))
        add("trash-2",qsTr("Trash"),"",()=>win.go("trash"))
        add("info",qsTr("Help"),"F1",()=>help.show(),qsTr("Feature guide"))
        add("keyboard",qsTr("Keyboard shortcuts"),"?",()=>help.show(true))
        if(win.reviewTarget) {
            const ids=win.reviewTarget
            const t=win.trackMap[ids[0]]
            const name=ids.length>1?qsTr("%Ln tracks selected","",ids.length):t.meta.title
            if(ids.some(id=>trackTitles.eligible(win.trackMap[id])))
                add("wand-sparkles",qsTr("Suggest titles"),"",()=>trackTitles.saved(ids),name)
            add("star",qsTr("Rate & review"),"R",()=>reviewDialog.show(ids),name)
            add("columns-2",qsTr("Compare takes"),"Ctrl B",()=>compareDialog.show(ids),name)
            add("files",qsTr("Export tracks"),"Ctrl Shift E",()=>exportSet.show(collection.choosing?ids:collection.ids),collection.choosing?name:win.heading)
            add("disc-album",qsTr("Create album"),"Ctrl Shift A",()=>albumDialog.show(ids),name)
            add("image",qsTr("Generate cover"),"Ctrl Alt G",()=>coverDialog.showSelection(ids),name)
            add("list-plus",qsTr("Add to playlist"),"Ctrl P",()=>addDialog.showMany(ids),name)
            if(ids.length>1)add("pencil",qsTr("Edit selected tracks"),"F2",()=>mediaEditor.show(ids),name)
            if(ids.length===1) {
                if(t.dj)add("list-music",qsTr("Cue points"),"",()=>cueDialog.show(t),name)
                add("git-branch",qsTr("Create variation"),"V",()=>win.variation(t),name)
                add("git-fork",qsTr("Versions"),"Ctrl H",()=>versionsDialog.show(t),name)
                add("pencil",qsTr("Edit details"),"F2",()=>editor.show(t),name)
                add("download",qsTr("Export"),"Ctrl E",()=>exportDialog.show(t),name)
                add("file-music",qsTr("Time lyrics"),"Ctrl Shift L",()=>timingDialog.show(t),name)
                add("tags",qsTr("Suggest tags"),"Ctrl Shift J",()=>win.suggest(t),name)
                add("blend",qsTr("Separate stems"),"Ctrl Shift S",()=>stemsDialog.show(t),name)
                add("replace",qsTr("Extend or replace"),"Ctrl Shift T",()=>changeDialog.show(t),name)
                add("scissors",qsTr("Edit audio"),"Ctrl T",()=>audioEditor.show(t),name)
                add("scan-line",qsTr("Audio analysis"),"Ctrl Shift I",()=>analysisDialog.show(t),name)
                add("search-check",qsTr("Find similar tracks"),"",()=>analysisDialog.show(t,true),name)
                add("info",qsTr("Track info"),"Ctrl I",()=>win.inspect(t),name)
                if(t.recipe.reference)add("arrow-left-right",qsTr("Compare with reference"),"",()=>compareDialog.show(ids,true),name)
            }
        }
        for(const p of win.playlists) add(p.mix?"disc-3":p.rule?"list-filter":"list-music",p.name,"",
            ()=>win.go("playlist",p.id),p.mix?qsTr("DJ set"):qsTr("Playlist"))
        for(const album of Object.keys(win.albums))add("disc-album",album,"",()=>win.openAlbum(album),qsTr("Album"))
        if(term)for(const t of win.activeTracks) {
            if(items.length>120)break
            add("play",t.meta.title,qsTr("Play"),()=>player.play(t,0,t.dj?[t]:win.activeTracks),
                [t.meta.artist,t.meta.genre,ui.model(t.recipe.model)].filter(Boolean).join(" · "))
        }
        return items.sort((a,b)=>a.rank-b.rank||a.order-b.order)
    }
    function launch(i) {
        if(i<0||i>=results.length)return
        pending=results[i].run
        close()
    }
    function move(d) {
        if(list.count) {
            list.currentIndex=(list.currentIndex+d+list.count)%list.count
            list.positionViewAtIndex(list.currentIndex,ListView.Contain)
        }
    }
    onAboutToShow:{pending=null;query.clear()}
    onOpened:{query.forceActiveFocus();list.currentIndex=0;list.positionViewAtBeginning()}
    onClosed: {
        const run=pending
        pending=null
        if(run)run()
    }
    Field {
        id:query
        objectName:"commandSearch"
        symbol:"search"
        Layout.fillWidth:true
        placeholderText:qsTr("Search actions, playlists, albums or tracks")
        onTextChanged:if(list){list.currentIndex=0;list.positionViewAtBeginning()}
        Keys.onDownPressed:quickPalette.move(1)
        Keys.onUpPressed:quickPalette.move(-1)
        Keys.onEscapePressed:quickPalette.close()
        onAccepted:quickPalette.launch(Math.max(0,list.currentIndex))
    }
    ListView {
        id:list
        objectName:"commands"
        Layout.fillWidth:true
        Layout.preferredHeight:Math.min(ui.px(415),Math.max(ui.px(144),win.height-ui.px(226)))
        model:quickPalette.results
        clip:true
        ScrollBar.vertical:ScrollBar{}
        delegate:AbstractButton {
            id:result
            required property int index
            required property var modelData
            objectName:"command"+index
            width:list.width-9
            height:ui.px(modelData.sub?54:43)
            padding:10
            hoverEnabled:true
            focusPolicy:Qt.NoFocus
            Accessible.name:modelData.label
            onClicked:quickPalette.launch(index)
            HoverHandler{cursorShape:Qt.PointingHandCursor}
            background:Rectangle{radius:ui.radius;color:result.ListView.isCurrentItem?ui.selected:result.hovered?ui.hover:"transparent"}
            contentItem:RowLayout{
                spacing:ui.px(12)
                Glyph{edge:ui.px(18);name:result.modelData.icon;tint:result.ListView.isCurrentItem?ui.active:ui.muted}
                ColumnLayout{
                    Layout.fillWidth:true;spacing:3
                    Txt{Layout.fillWidth:true;text:result.modelData.label;font.weight:Font.DemiBold}
                    Txt{Layout.fillWidth:true;visible:!!text;text:result.modelData.sub;font.pixelSize:ui.sm;color:ui.muted}
                }
                Txt{visible:!!text;text:result.modelData.key;color:ui.muted;font.pixelSize:ui.sm}
            }
        }
        Txt{visible:!list.count;anchors.centerIn:parent;text:qsTr("No matches");color:ui.muted}
    }
}
