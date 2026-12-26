import QtQuick

Btn {
    id: button
    required property int jobId
    property bool compact: false
    visible:!!win.liveClip && win.liveClip.id===jobId
    active:win.monitoring
    kind:"outline"
    symbol:active?"square":"headphones"
    iconSize:ui.px(15)
    text:compact?"":active?ui.time(win.monitor.position):qsTr("Preview")
    implicitHeight:ui.px(32)
    textSize:ui.sm
    hint:active?qsTr("Stop preview"):qsTr("Listen to the first %1 as Flash renders").arg(ui.time(win.liveClip?win.liveClip.duration:0))
    onClicked:win.toggleMonitor()
}
