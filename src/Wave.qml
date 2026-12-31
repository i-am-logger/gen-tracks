import QtQuick

Item {
    id: wave
    property string samples: ""
    property real progress: 0
    property color resting: ui.mix(ui.base,ui.ink,0.35)
    property color played: ui.active
    property int pitch: 4
    property bool rail:false
    property bool seekable: true
    property bool commitOnRelease:false
    property real hoverAt: mouse.containsMouse ? Math.max(0, Math.min(1,mouse.mouseX/width)) : -1
    signal seek(real at)
    implicitHeight: 34
    implicitWidth: 150
    LayoutMirroring.enabled: false
    LayoutMirroring.childrenInherit: true
    onSamplesChanged: graph.requestPaint()
    onRailChanged: graph.requestPaint()
    onProgressChanged: graph.requestPaint()
    onRestingChanged: graph.requestPaint()
    onPlayedChanged: graph.requestPaint()
    onHoverAtChanged: graph.requestPaint()
    Canvas {
        id: graph
        anchors.fill: parent
        onPaint: {
            const ctx=getContext("2d")
            ctx.clearRect(0,0,width,height)
            if(wave.rail){
                const pos=Math.round(Math.min(1,Math.max(0,wave.progress))*width)
                const y=Math.round(height/2)
                ctx.fillStyle=wave.resting
                ctx.fillRect(0,y-2,width,4)
                if(wave.hoverAt>0) {
                    ctx.fillStyle=ui.alpha(wave.played,.4)
                    ctx.fillRect(0,y-2,width*wave.hoverAt,4)
                }
                ctx.fillStyle=wave.played
                ctx.fillRect(0,y-2,pos,4)
                ctx.fillRect(Math.min(width-7,Math.max(0,pos-4)),y-6,8,12)
                return
            }
            const samples=wave.samples
            const columns=Math.max(1,Math.floor(width/wave.pitch))
            const gap=width/columns
            for (let i=0;i<columns;i++) {
                const slot=Math.floor(i*samples.length/columns)
                const a=samples ? (samples.charCodeAt(slot)-48)/74 : 0
                const h=Math.max(1.7,a*height*0.94)
                const at=(i+0.5)/columns
                ctx.fillStyle=at<wave.progress ? wave.played : at<wave.hoverAt ? ui.alpha(wave.played,0.61) : wave.resting
                ctx.beginPath()
                ctx.roundedRect(i*gap,(height-h)/2,Math.max(1,gap*0.57),h,1.1,1.1)
                ctx.fill()
            }
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: wave.seekable
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        preventStealing: true
        onClicked: e=>{if(!wave.commitOnRelease)wave.seek(Math.max(0,Math.min(1,e.x/width)))}
        onReleased: e=>{if(wave.commitOnRelease)wave.seek(Math.max(0,Math.min(1,e.x/width)))}
        onPositionChanged: e=>{if(pressed&&!wave.commitOnRelease) wave.seek(Math.max(0,Math.min(1,e.x/width)))}
    }
}
