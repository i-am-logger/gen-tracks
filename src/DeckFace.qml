pragma ComponentBehavior: Bound
import QtQuick

// Design units belong to each deck. Real windows and theme pickers both run
// the same components, so a preview always includes the actual controls.
Item {
    id:deck
    required property var spec
    property bool preview:false
    readonly property bool animate:visible&&!preview&&win.motion&&player.playing
    readonly property var track:player.current
    readonly property var meta:track?.meta||null
    readonly property string title:meta?.title||(preview?qsTr("Track preview"):qsTr("Nothing playing"))
    readonly property string artist:meta?.artist||meta?.genre||ui.model(track?.recipe?.model)
    readonly property string elapsed:ui.time(preview?54:player.position)
    readonly property string duration:ui.time(Math.round(track?.duration||0))
    readonly property real progress:preview?.37:Math.min(1,Math.max(0,player.fraction))
    readonly property var levels:animate?backend.spectrum.levels:[]
    readonly property var bands:animate?backend.spectrum.bands:[]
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
