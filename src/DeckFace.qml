pragma ComponentBehavior: Bound
import QtQuick

// Design units belong to each deck. Real windows and theme pickers both run
// the same components, so a preview always includes the actual controls.
Item {
    id:deck
    required property var spec
    property bool preview:false
    property var program:null
    readonly property bool hosting:!!program?.inputsOnly
    readonly property var analyzer:program?program.air.spectrum:backend.spectrum
    readonly property bool animate:visible&&!preview&&(program?program.animate:win.motion&&player.playing)
    readonly property var track:program?program.programTrack:player.current
    readonly property var meta:track?.meta||null
    readonly property string title:program?program.programTitle:meta?.title||(preview?qsTr("Track preview"):qsTr("Nothing playing"))
    readonly property string artist:hosting?program.stationName:meta?.artist||meta?.genre||ui.model(track?.recipe?.model)
    readonly property string elapsed:ui.time(preview?54:hosting?program.air.elapsed:player.position)
    readonly property string duration:ui.time(Math.round(track?.duration||0))
    readonly property real progress:preview?.37:hosting?0:Math.min(1,Math.max(0,player.fraction))
    readonly property var levels:animate?analyzer.levels:[]
    readonly property var bands:animate?analyzer.bands:[]
    readonly property string mono:"Adwaita Mono"
    LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
    enabled:!preview
    Loader{
        anchors.centerIn:parent
        width:deck.spec.w;height:deck.spec.h
        scale:Math.min(parent.width/width,parent.height/height)
        layer.enabled:deck.preview
        layer.smooth:true
        layer.mipmap:true
        sourceComponent:({studio:studio,amp:amp,cassette:tape,orbit:orbit,horizon:horizon,vinyl:vinyl})[deck.spec.id]
        Component{id:studio;DeckStudio{face:deck}}
        Component{id:amp;DeckAmp{face:deck}}
        Component{id:tape;DeckCassette{face:deck}}
        Component{id:orbit;DeckOrbit{face:deck}}
        Component{id:horizon;DeckHorizon{face:deck}}
        Component{id:vinyl;DeckVinyl{face:deck}}
    }
}
