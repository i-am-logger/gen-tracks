pragma ComponentBehavior: Bound
import QtQuick

// Several editors can be stacked. Only the one that requested an image
// may display it, even if another file was picked while decoding it.
Btn {
    id:chooser
    property int token:0
    property bool pending:false
    property bool blocked:false
    signal chosen(string imageId, string path)
    text:qsTr("Choose image")
    symbol:"image"
    kind:"outline"
    hint:"PNG · JPEG · WebP · 32 MB"
    enabled:!blocked&&!pending
    function reset() {token=0;pending=false}
    function load(url) {
        if(blocked||pending)return
        token=++win.operation
        backend.artworkUrl(url,token)
    }
    onClicked:{
        token=++win.operation
        backend.pickArtwork(token)
    }
    onVisibleChanged:if(!visible)reset()
    Connections {
        target:backend
        function onSent(action) {
            if(action.op==="artwork"&&action.token===chooser.token)chooser.pending=true
        }
        function onEventReceived(e) {
            if(e.event!=="artwork"||!chooser.pending||e.token!==chooser.token)return
            chooser.reset()
            chooser.chosen(e.id,e.path)
        }
        function onFailed(message){if(chooser.pending)chooser.reset()}
    }
}
