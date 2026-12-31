pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

RowLayout {
    id:talk
    required property var air
    Layout.fillWidth:true
    spacing:ui.px(10)
    readonly property bool lowered:air.lowerMusic||air.ducking>.05
    readonly property color tone:lowered?ui.orange:ui.active
    Btn {
        id:button
        objectName:"musicDip"
        Layout.preferredWidth:ui.px(123)
        implicitHeight:ui.px(36);pad:ui.px(6);textSize:ui.px(13)
        text:talk.air.lowerMusic?qsTr("Restore"):qsTr("Talk over")
        symbol:talk.air.lowerMusic?"arrow-up":"arrow-down"
        ink:talk.tone
        iconSize:ui.px(15)
        fill:ui.alpha(ink,talk.lowered?.20:.10)
        hint:qsTr("Tap to toggle or hold while speaking. The mic stays as set.")+"  ·  Ctrl+Shift+H"
        Accessible.description:hint
        property bool latched:false
        property bool engaged:false
        // Apply on press. A short tap latches, a hold restores on release.
        // Cancellation (including starting a scroll) restores the prior state.
        Timer { id:hold;interval:350 }
        onPressed:{
            latched=talk.air.lowerMusic
            engaged=true
            talk.air.lowerMusic=true
            hold.restart()
        }
        onReleased:{
            if(engaged)talk.air.lowerMusic=hold.running?!latched:latched
            engaged=false
            hold.stop()
        }
        onCanceled:{
            if(engaged)talk.air.lowerMusic=latched
            engaged=false
            hold.stop()
        }
        Rectangle {
            height:ui.px(2);color:talk.tone
            anchors.bottom:parent.bottom
            width:parent.width*Math.min(1,talk.air.ducking/Math.max(.5,talk.air.duckAmount))
        }
    }
    DuckFader {
        objectName:"talkDepth"
        stacked:true
        depth:talk.air.duckAmount
        tone:talk.tone
        onEdited:n=>talk.air.duckAmount=n
    }
}
