import QtQuick

// Listening preferences are part of the local desktop draft. No setting here
// changes a track, a generation recipe or an exported recording.
QtObject {
    id:listen
    readonly property var skins:[
        {id:"studio",name:qsTr("Studio"),w:326,h:386},
        {id:"amp",name:"Amp 98",w:460,h:196},
        {id:"cassette",name:qsTr("Cassette"),w:434,h:268},
        {id:"orbit",name:qsTr("Orbit"),w:356,h:356},
        {id:"horizon",name:qsTr("Horizon"),w:472,h:266},
        {id:"vinyl",name:qsTr("Vinyl"),w:496,h:262}
    ]
    readonly property var scenes:[
        {id:"eclipse",name:qsTr("Eclipse"),color:"#ffb47a",cinematic:true},
        {id:"opal",name:qsTr("Opal"),color:"#e3bfff",cinematic:true},
        {id:"warp",name:qsTr("Warp"),color:"#86edff",cinematic:true},
        {id:"aurora",name:qsTr("Aurora"),color:"#81f9c9",cinematic:true},
        {id:"halo",name:qsTr("Halo"),color:"#82f3ec"},
        {id:"silk",name:qsTr("Silk"),color:"#ffc1ab"},
        {id:"prism",name:qsTr("Prism"),color:"#ff9dce"},
        {id:"terrain",name:qsTr("Terrain"),color:"#ffcf81"},
        {id:"nightlights",name:qsTr("Night Lights"),color:"#ffcd86",fireworks:true,show:true},
        {id:"harbor",name:qsTr("Harbor Gold"),color:"#ffc494",fireworks:true},
        {id:"lake",name:qsTr("Aurora Lake"),color:"#7ceee8",fireworks:true},
        {id:"festival",name:qsTr("Laser Festival"),color:"#ff95e5",fireworks:true}
    ]
    readonly property string showHint:qsTr("Night Lights blends the three fireworks scenes as the music changes.")
    function sceneKey(index) {
        return index<9?String(index+1):["0","-","="][index-9]
    }
    readonly property var curves:[
        {id:"flat",name:qsTr("Flat"),db:[0,0,0,0,0,0,0,0,0,0],trim:0},
        {id:"bass",name:qsTr("Bass boost"),db:[5,5,3,1,0,0,0,0,0,0],trim:-3},
        {id:"club",name:qsTr("Club"),db:[4,5,2,0,-2,-1,1,3,3,2],trim:-3},
        {id:"vocal",name:qsTr("Vocals"),db:[-4,-3,-2,0,1,3,4,2,0,-1],trim:-2},
        {id:"rock",name:qsTr("Rock"),db:[3,3,1,-1,-2,0,2,3,3,1],trim:-2},
        {id:"acoustic",name:qsTr("Acoustic"),db:[1,1,2,1,0,1,2,1,2,2],trim:-2},
        {id:"night",name:qsTr("Late night"),db:[-5,-4,-2,0,1,2,1,0,-2,-4],trim:-1},
        {id:"custom",name:qsTr("Custom"),db:custom,trim:customTrim}
    ]
    property string skin:"studio"
    property string scene:scenes[0].id
    property bool autoScenes:false
    property bool enabled:false
    property string preset:"flat"
    property var custom:[0,0,0,0,0,0,0,0,0,0]
    property int customTrim:0
    readonly property int skinIndex:skins.findIndex(s=>s.id===skin)
    readonly property var curve:curves.find(c=>c.id===preset)||curves[0]
    readonly property var saved:({skin:skin,scene:scene,autoScenes:autoScenes,enabled:enabled,preset:preset,custom:custom,trim:customTrim})
    signal edited()
    onSavedChanged:if(win.ready)edited()

    function restore(settings) {
        const p=settings||{}
        skin=skins.some(s=>s.id===p.skin)?p.skin:"studio"
        scene=scenes.some(s=>s.id===p.scene)?p.scene:scenes[0].id
        autoScenes=p.autoScenes===true
        // Qt delivers a saved JSON array as a sequence backed by QVariantList.
        const bands=p.custom
        const valid=bands&&typeof bands==="object"&&bands.length===10
        custom=curves[0].db.map((_,i)=>valid?decibels(bands[i]):0)
        customTrim=decibels(p.trim)
        preset=curves.some(c=>c.id===p.preset)?p.preset:"flat"
        enabled=p.enabled===true
        apply()
    }
    function decibels(n){return Number.isFinite(n)?Math.round(Math.min(12,Math.max(-12,n))):0}
    function nextSkin(delta) {skin=skins[(skinIndex+delta+skins.length)%skins.length].id}
    function toggle() {enabled=!enabled;apply()}
    function apply() {backend.equalizer.configure(curve.db,curve.trim,enabled)}
    function select(id) {
        preset=id
        enabled=true
        apply()
    }
    function adjust(index,value) {
        const db=curve.db.slice()
        let trim=curve.trim
        if(index<0)trim=decibels(value)
        else db[index]=decibels(value)
        custom=db;customTrim=trim
        select("custom")
    }
}
