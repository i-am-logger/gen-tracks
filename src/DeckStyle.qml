import QtQuick

QtObject {
    property string key:"studio"
    readonly property bool amp:key==="amp"
    readonly property bool tape:key==="cassette"
    readonly property bool orbit:key==="orbit"
    readonly property bool horizon:key==="horizon"
    readonly property bool vinyl:key==="vinyl"
    readonly property bool studio:key==="studio"
    readonly property color base:amp?"#383b4c":tape?"#ebe4d3":orbit?"#07161e":horizon?"#190e31":vinyl?"#e9dad1":ui.modal
    readonly property color text:amp?"#f5f5ff":tape?"#262325":orbit?"#ddf8ff":horizon?"#fff4fd":vinyl?"#241917":ui.ink
    readonly property color soft:amp?"#d3d4e1":tape?"#574f43":orbit?"#89b1bf":horizon?"#d3b7ff":vinyl?"#674e45":ui.muted
    readonly property color accent:amp?"#9fff56":tape?"#b13718":orbit?"#55f6ed":horizon?"#ff86c4":vinyl?"#912e39":ui.active
    readonly property color contrast:amp?"#171a26":tape||vinyl?"#fffaf6":orbit?"#032023":horizon?"#280735":ui.accentText
    readonly property color line:ui.mix(base,text,.19)
    readonly property color love:tape||vinyl?"#a51f3c":studio?ui.pink:"#ff91ad"
    readonly property string mono:"Adwaita Mono"
    readonly property int radius:amp?0:ui.radius
}
