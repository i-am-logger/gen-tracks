pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window

// Only the active scene has a renderer. Never instantiate a ShaderEffect on
// Qt's software scene graph, which has no programmable fragment stage.
Item {
    id:canvas
    objectName:"partyCanvas"
    required property var scene
    required property bool live
    property var analyzer:backend.spectrum
    readonly property bool gpu:GraphicsInfo.api===GraphicsInfo.OpenGL||GraphicsInfo.api===GraphicsInfo.Vulkan
    readonly property bool cinematic:!!scene.cinematic
    readonly property bool accelerated:gpu&&cinematic&&!failed
    property bool failed:false
    onSceneChanged:failed=false

    LayoutMirroring.enabled:false
    LayoutMirroring.childrenInherit:true

    Loader {
        anchors.fill:parent
        sourceComponent:canvas.accelerated?film:painted
    }
    Component {
        id:painted
        Item {
            id:art
            property var surface:null
            function paint(delta=0){
                if(surface)surface.advance(canvas.scene.id,delta,canvas.live)
            }
            Component.onCompleted:{surface=canvas.analyzer.createScene(art);paint()}
            Connections{
                target:canvas
                function onSceneChanged(){art.paint()}
                function onLiveChanged(){art.paint()}
            }
            FrameAnimation {
                running:canvas.live
                onTriggered:art.paint(frameTime)
            }
        }
    }
    Component {
        id:film
        ShaderEffect {
            id:screen
            objectName:"partyFilm"
            property real seconds:0
            property real travel:0
            property vector4d music:Qt.vector4d(0,0,0,0)
            // Bound fragment work even on a HiDPI 4K monitor. At native
            // size the scene can draw straight to the window.
            readonly property real density:Screen.devicePixelRatio
            readonly property real factor:Math.min(density,1920/Math.max(1,width),1080/Math.max(1,height))
            readonly property real pixel:1/Math.max(1,height*factor)
            property vector4d view:Qt.vector4d(seconds,width/Math.max(1,height),pixel,travel)
            layer.enabled:factor<density
            layer.textureSize:Qt.size(Math.max(1,Math.round(width*factor)),Math.max(1,Math.round(height*factor)))
            layer.smooth:true
            blending:false
            fragmentShader:"qrc:/scenes/"+canvas.scene.id+".qsb"
            onStatusChanged:if(status===ShaderEffect.Error)canvas.failed=true

            FrameAnimation {
                running:canvas.live
                property real pending:0
                function smooth(old,target,dt){
                    return old+(target-old)*(1-Math.exp(-dt*(target>old?17:5)))
                }
                onTriggered:{
                    pending+=Math.min(0.08,frameTime)
                    if(pending<1/61)return
                    const dt=pending
                    pending=0
                    const bins=canvas.analyzer.bands
                    const last=screen.music
                    const bass=Math.max(bins[0]||0,bins[1]||0,bins[2]||0)
                    const mid=Math.max(bins[3]||0,bins[4]||0,bins[5]||0,bins[6]||0)
                    const air=Math.max(bins[7]||0,bins[8]||0,bins[9]||0)
                    const onset=Math.min(1,Math.max(0,bass-last.x)*2.2)
                    screen.music=Qt.vector4d(smooth(last.x,bass,dt),smooth(last.y,mid,dt),
                        smooth(last.z,air,dt),Math.max(onset,last.w*Math.exp(-dt*7)))
                    screen.seconds+=dt
                    screen.travel+=dt*(0.83+0.68*last.x+0.34*last.w)
                }
            }
        }
    }
}
