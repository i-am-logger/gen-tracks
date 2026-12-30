pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts

Window {
    id:mini
    objectName:"miniPlayer"
    title:qsTr("Mini player")
    flags:Qt.Window|Qt.FramelessWindowHint|Qt.WindowStaysOnTopHint
    transientParent:null
    visible:false
    color:"transparent"
    Material.theme:theme.light?Material.Light:Material.Dark
    Material.accent:ui.accent
    Material.background:ui.modal
    Material.foreground:ui.ink
    property string page:"face"
    readonly property var track:player.current
    readonly property string skinKey:listening.skin
    readonly property var spec:listening.skins[listening.skinIndex]
    readonly property bool meters:win.motion&&(page==="equalizer"||(face&&skinKey!=="cassette"))
    readonly property bool free:visible&&!win.modalOpen
    readonly property bool face:page==="face"
    readonly property bool gallery:page==="themes"
    readonly property int designWidth:face?spec.w:gallery?584:460
    readonly property int designHeight:face?spec.h:gallery?384:page==="equalizer"?258:212
    readonly property real zoom:Math.min(ui.fontScale,(screen.width-16)/designWidth,(screen.height-28)/designHeight)
    readonly property int panelWidth:Math.round(designWidth*zoom)
    readonly property int panelHeight:Math.round(designHeight*zoom)
    // Fixed geometry keeps the player floating on tiling window managers.
    // Offscreen screens have no compositor to negotiate window size hints.
    readonly property bool floating:Qt.platform.pluginName!=="offscreen"
    width:panelWidth;minimumWidth:floating?panelWidth:0;maximumWidth:floating?panelWidth:16777215
    height:panelHeight;minimumHeight:floating?panelHeight:0;maximumHeight:floating?panelHeight:16777215
    onVisibleChanged:if(!visible)page="face"
    function toggle(){if(visible)hide();else if(track){show();requestActivate()}}
    function choose(key){listening.skin=key;page="face";body.forceActiveFocus()}
    function panel(target){page=page===target?"face":target;body.forceActiveFocus()}
    function returnToStudio(){
        hide()
        if(win.visibility===Window.Minimized)win.showNormal()
        win.raise()
        win.requestActivate()
    }
    Item {
        id:body
        focus:true
        anchors.fill:parent
        // Catch drags on the surface, leaving the timeline and knobs alone.
        MouseArea{
            anchors.fill:parent
            acceptedButtons:Qt.LeftButton
            cursorShape:Qt.OpenHandCursor
            onPressed:mini.startSystemMove()
        }
        TapHandler {
            acceptedButtons:Qt.RightButton
            onTapped:if(mini.free)mini.panel("controls")
        }
        Loader{
            anchors.fill:parent
            active:mini.visible&&mini.visibility!==Window.Minimized&&mini.face
            sourceComponent:DeckFace{spec:mini.spec}
        }
        Rectangle{
            anchors.fill:parent;radius:16;color:ui.modal
            border.color:ui.border
            visible:!mini.face
            LayoutMirroring.enabled:win.rtl;LayoutMirroring.childrenInherit:true
            ColumnLayout {
                anchors.fill:parent
                anchors.margins:ui.px(12);anchors.topMargin:ui.px(7)
                spacing:ui.px(6)
                RowLayout{
                    Layout.fillWidth:true
                    Btn {
                        objectName:"miniBack"
                        symbol:win.rtl?"chevron-right":"chevron-left"
                        hint:qsTr("Back");implicitHeight:ui.px(30)
                        onClicked:mini.panel("face")
                    }
                    Txt{
                        Layout.fillWidth:true
                        font.pixelSize:ui.px(15);font.weight:Font.Bold
                        text:mini.gallery?qsTr("Mini player themes"):
                            mini.page==="equalizer"?qsTr("Equalizer"):qsTr("Player controls")
                    }
                    Btn {
                        objectName:"miniEqPlay"
                        symbol:player.playing?"pause":"play";solid:true
                        implicitHeight:ui.px(30)
                        hint:player.playing?qsTr("Pause"):qsTr("Play")
                        enabled:!!mini.track&&mini.free
                        onClicked:player.toggleCurrent()
                    }
                    Btn{
                        objectName:"studioReturn";symbol:"panels-top-left"
                        implicitHeight:ui.px(30)
                        hint:qsTr("Return to Studio")
                        onClicked:mini.returnToStudio()
                    }
                    Btn{
                        objectName:"miniDone";symbol:"check";active:true
                        implicitHeight:ui.px(30)
                        hint:qsTr("Done");onClicked:mini.panel("face")
                    }
                }
                Loader{
                    Layout.fillWidth:true;Layout.fillHeight:true
                    active:mini.visible&&!mini.face
                    sourceComponent:mini.gallery?chooser:mini.page==="equalizer"?compactEq:menu
                    Component{id:chooser;DeckGallery{compact:true;onChosen:key=>mini.choose(key)}}
                    Component{id:compactEq;EqualizerPanel{compact:true}}
                    Component{
                        id:menu
                        GridLayout {
                            columns:3;rowSpacing:5;columnSpacing:5
                            Repeater{
                                model:["themes","eq","party","heart","shuffle","repeat"]
                                delegate:Btn{
                                    id:tile
                                    required property string modelData
                                    objectName:"miniControl"+modelData
                                    Layout.fillWidth:true;Layout.fillHeight:true;Layout.preferredWidth:1
                                    fill:active?ui.selected:hovered?ui.hover:ui.base
                                    symbol:iconKey.symbol;active:iconKey.lit
                                    text:iconKey.hint;pad:5
                                    contentItem:ColumnLayout {
                                        spacing:ui.px(5)
                                        Item{Layout.fillHeight:true}
                                        Glyph{
                                            name:tile.symbol;tint:tile.ink;solid:tile.modelData==="heart"&&tile.active
                                            Layout.alignment:Qt.AlignHCenter;edge:ui.px(19)
                                        }
                                        Txt{
                                            text:tile.text;font.pixelSize:ui.sm;color:tile.ink
                                            horizontalAlignment:Text.AlignHCenter
                                            fontSizeMode:Text.HorizontalFit;minimumPixelSize:ui.px(10)
                                            wrapMode:Text.WordWrap;maximumLineCount:2
                                            Layout.fillWidth:true
                                        }
                                        Item{Layout.fillHeight:true}
                                    }
                                    DeckKey{id:iconKey;visible:false;command:tile.modelData}
                                    onClicked:iconKey.click()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Shortcut{sequence:"Space";enabled:mini.free;onActivated:player.toggleCurrent()}
    Shortcut{sequence:"Left";enabled:mini.free;onActivated:player.jump(-10)}
    Shortcut{sequence:"Right";enabled:mini.free;onActivated:player.jump(10)}
    Shortcut{sequence:"Up";enabled:mini.free&&mini.face;onActivated:player.volume=Math.min(1,player.volume+.05)}
    Shortcut{sequence:"Down";enabled:mini.free&&mini.face;onActivated:player.volume=Math.max(0,player.volume-.05)}
    Shortcut{sequence:"Ctrl+Left";enabled:mini.free;onActivated:player.skip(-1,false)}
    Shortcut{sequence:"Ctrl+Right";enabled:mini.free;onActivated:player.skip(1,false)}
    Shortcut{sequence:"Ctrl+Shift+Space";enabled:mini.visible;onActivated:mini.hide()}
    Shortcut{sequence:"Ctrl+W";enabled:mini.visible;onActivated:mini.hide()}
    Shortcut{sequence:"Ctrl+Return";enabled:mini.visible;onActivated:mini.returnToStudio()}
    Shortcut{sequence:"Escape";enabled:mini.visible;onActivated:if(mini.face)mini.hide();else mini.page="face"}
    Shortcut{sequence:"F10";enabled:mini.free&&!!mini.track;onActivated:win.toggleParty()}
    Shortcut{sequence:"Ctrl+Alt+E";enabled:mini.free;onActivated:mini.panel("equalizer")}
    Shortcut{sequence:"T";enabled:mini.free;onActivated:{listening.nextSkin(1);mini.page="face"}}
    Shortcut{sequence:"M";enabled:mini.free;onActivated:mini.panel("controls")}
    Repeater{
        model:listening.skins
        delegate:Item {
            required property var modelData
            required property int index
            Shortcut{sequence:String(index+1);enabled:mini.free;onActivated:mini.choose(modelData.id)}
        }
    }
}
