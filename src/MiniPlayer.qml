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
    width:minimumWidth;height:minimumHeight
    minimumWidth:ui.px(448);maximumWidth:minimumWidth
    minimumHeight:ui.px(246);maximumHeight:minimumHeight
    color:finish.base
    visible:false
    Material.theme:theme.light?Material.Light:Material.Dark
    Material.accent:ui.accent
    Material.background:ui.modal
    Material.foreground:ui.ink
    property string page:"face"
    readonly property var track:player.current
    readonly property string skinKey:listening.skin
    readonly property bool meters:win.motion&&(page==="equalizer"||(page==="face"&&!finish.tape&&!finish.vinyl))
    readonly property bool free:visible&&!win.modalOpen
    readonly property bool face:page==="face"
    onVisibleChanged:if(!visible)page="face"
    DeckStyle{id:finish;key:mini.face?mini.skinKey:"studio"}

    function toggle(){if(visible)hide();else if(track){show();requestActivate()}}
    function choose(key){listening.skin=key;page="face";body.forceActiveFocus()}
    function panel(target){page=page===target?"face":target;body.forceActiveFocus()}
    function returnToStudio(){
        hide()
        if(win.visibility===Window.Minimized)win.showNormal()
        win.requestActivate()
    }
    component Tool:Btn{
        implicitHeight:ui.px(30)
        iconSize:ui.px(16)
        ink:active?finish.accent:hovered?finish.text:finish.soft
        fill:active?ui.alpha(finish.accent,.12):hovered?ui.alpha(finish.text,.12):"transparent"
        corners:finish.radius
        focusPolicy:Qt.TabFocus
    }
    component Transport:Tool{
        property bool main:false
        implicitHeight:ui.px(finish.amp?34:main?43:34)
        iconSize:ui.px(main?20:17)
        corners:finish.amp?1:main?width/2:finish.radius
        fill:main?finish.accent:active?ui.alpha(finish.accent,.12):hovered?ui.alpha(finish.text,.09):"transparent"
        ink:finish.amp?(active?"#226a25":"#1f2332"):main?finish.contrast:active?finish.accent:finish.text
        Loader{
            z:-.5;anchors.fill:parent
            active:finish.amp
            sourceComponent:Rectangle{
                color:"#c8cbd8"
                border.width:1;border.color:"#111421"
                Rectangle{anchors.fill:parent;anchors.margins:1;color:"#62687c"}
                Rectangle{anchors.fill:parent;anchors.margins:3;anchors.leftMargin:1;anchors.topMargin:1
                    gradient:Gradient{
                        GradientStop{position:0;color:"#eef0fa"}
                        GradientStop{position:1;color:"#a7afbe"}
                    }
                    Rectangle{anchors.top:parent.top;width:parent.width;height:1;color:"#ffffff"}
                }
            }
        }
    }
    Rectangle {
        id:body
        focus:true
        anchors.fill:parent
        color:finish.base
        border.color:finish.line
        LayoutMirroring.enabled:win.rtl
        LayoutMirroring.childrenInherit:true
        Rectangle{
            anchors.fill:parent;anchors.margins:2
            visible:finish.amp;color:"transparent";border.color:"#737889";border.width:1
        }
        Image{
            visible:!!source.toString()
            anchors.fill:parent;anchors.margins:1
            sourceSize:Qt.size(128,128)
            source:finish.studio&&mini.face&&mini.track&&mini.visible?"image://cover/"+mini.track.meta.cover+"/wash"+
                (mini.track.meta.artwork&&backend.status.storage?"/"+encodeURIComponent(backend.status.storage+"/artwork/"+mini.track.meta.artwork+".jpg"):""):""
            fillMode:Image.PreserveAspectCrop
            opacity:ui.light?.12:.22
        }
        Item{
            id:header
            anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top
            anchors.margins:ui.px(5);height:ui.px(31)
            DragHandler{target:null;onActiveChanged:if(active)mini.startSystemMove()}
            RowLayout{
                anchors.fill:parent;anchors.leftMargin:ui.px(4);anchors.rightMargin:ui.px(4)
                spacing:ui.px(4)
                Tool{
                    objectName:"miniThemes";symbol:mini.page==="themes"?"chevron-left":"palette"
                    text:mini.page==="themes"?qsTr("Mini player themes"):listening.skins[listening.skinIndex].name
                    active:mini.page==="themes";arrow:!active;pad:ui.px(8);textSize:ui.sm
                    Layout.maximumWidth:ui.px(172)
                    Accessible.name:qsTr("Mini player themes")
                    enabled:mini.free
                    ink:finish.amp||finish.orbit?finish.accent:finish.text
                    onClicked:mini.panel("themes")
                }
                Item {
                    Layout.fillWidth:true
                    implicitHeight:ui.px(24)
                    Column {
                        anchors.verticalCenter:parent.verticalCenter;width:parent.width
                        visible:finish.amp;spacing:2
                        Repeater{model:4;Rectangle{width:parent.width;height:1;color:"#868da3"}}
                    }
                    Glyph{visible:!finish.amp;anchors.centerIn:parent;name:"grip-vertical";edge:ui.px(14);rotation:90;tint:finish.soft;opacity:.68}
                    HoverHandler{cursorShape:Qt.OpenHandCursor}
                }
                Tool{
                    objectName:"miniHeart"
                    symbol:"heart";solid:!!mini.track?.meta.favorite
                    hint:qsTr("Toggle favorite");ink:solid?finish.love:finish.soft
                    visible:mini.face;enabled:!!mini.track;onClicked:win.favorite(mini.track)
                }
                Tool{
                    objectName:"miniEqPlay"
                    visible:mini.page==="equalizer"
                    symbol:player.playing?"pause":"play";solid:true
                    hint:player.playing?qsTr("Pause"):qsTr("Play");enabled:!!mini.track&&mini.free
                    onClicked:player.toggleCurrent()
                }
                Tool{
                    objectName:"miniEq";symbol:"sliders-horizontal"
                    enabled:mini.free
                    hint:qsTr("Equalizer");text:"EQ";pad:ui.px(7);textSize:ui.sm
                    active:listening.enabled||mini.page==="equalizer"
                    onClicked:mini.panel("equalizer")
                }
                Tool{
                    objectName:"miniParty";symbol:"sparkles";hint:qsTr("Party mode")
                    enabled:mini.free&&!!mini.track;onClicked:win.toggleParty()
                }
                Tool{
                    objectName:"studioReturn";symbol:"panels-top-left"
                    hint:qsTr("Return to Studio");onClicked:mini.returnToStudio()
                }
                Tool{
                    objectName:"hideMini";symbol:mini.face?"x":"check"
                    hint:mini.face?qsTr("Close"):qsTr("Done")
                    onClicked:if(mini.face)mini.hide();else mini.page="face"
                }
            }
        }
        Loader{
            anchors.left:parent.left;anchors.right:parent.right
            anchors.top:header.bottom;anchors.bottom:controls.top
            anchors.margins:1
            active:mini.visible&&mini.visibility!==Window.Minimized&&mini.face
            DragHandler{target:null;onActiveChanged:if(active)mini.startSystemMove()}
            sourceComponent:DeckFace{skin:finish}
        }
        RowLayout {
            id:controls
            visible:mini.face
            anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom
            anchors.leftMargin:ui.px(14);anchors.rightMargin:ui.px(14)
            anchors.bottomMargin:ui.px(10);height:ui.px(45)
            spacing:ui.px(finish.amp?1:6)
            enabled:!!mini.track&&mini.free
            LayoutMirroring.enabled:false;LayoutMirroring.childrenInherit:true
            Tool {
                symbol:"shuffle";iconSize:ui.px(16);hint:qsTr("Shuffle");active:player.shuffle
                onClicked:player.shuffle=!player.shuffle
            }
            Transport{symbol:"skip-back";solid:true;hint:qsTr("Previous track");onClicked:player.skip(-1,false)}
            Transport{
                objectName:"miniPlay";symbol:player.playing?"pause":"play";solid:true;main:true
                hint:player.playing?qsTr("Pause"):qsTr("Play");onClicked:player.toggleCurrent()
            }
            Transport{objectName:"miniNext";symbol:"skip-forward";solid:true;hint:qsTr("Next track");onClicked:player.skip(1,false)}
            Tool{
                symbol:player.repeatMode===2?"repeat-1":"repeat";active:!!player.repeatMode
                hint:[qsTr("Repeat off"),qsTr("Repeat all"),qsTr("Repeat one")][player.repeatMode]
                onClicked:player.repeatMode=(player.repeatMode+1)%3
            }
            Item{Layout.fillWidth:true}
            Tool{
                symbol:player.volume?"volume-2":"volume-x";hint:player.volume?qsTr("Mute"):qsTr("Unmute")
                onClicked:player.mute()
            }
            VolumeControl{
                value:player.volume;implicitWidth:ui.px(105);onMoved:player.volume=value
                rail:finish.line;grip:finish.text;tone:finish.accent;highlight:finish.accent
            }
        }
        Loader{
            anchors.left:parent.left;anchors.right:parent.right
            anchors.leftMargin:ui.px(11);anchors.rightMargin:ui.px(11)
            anchors.top:header.bottom;anchors.topMargin:ui.px(6)
            anchors.bottom:parent.bottom;anchors.bottomMargin:ui.px(11)
            active:mini.visible&&!mini.face
            sourceComponent:mini.page==="themes"?chooser:compactEq
            Component{id:chooser;DeckGallery{compact:true;onChosen:key=>mini.choose(key)}}
            Component{id:compactEq;EqualizerPanel{compact:true}}
        }
    }
    Shortcut{sequence:"Space";enabled:mini.free;onActivated:player.toggleCurrent()}
    Shortcut{sequence:"Left";enabled:mini.free;onActivated:player.jump(-10)}
    Shortcut{sequence:"Right";enabled:mini.free;onActivated:player.jump(10)}
    Shortcut{sequence:"Ctrl+Left";enabled:mini.free;onActivated:player.skip(-1,false)}
    Shortcut{sequence:"Ctrl+Right";enabled:mini.free;onActivated:player.skip(1,false)}
    Shortcut{sequence:"Ctrl+Shift+Space";enabled:mini.visible;onActivated:mini.hide()}
    Shortcut{sequence:"Ctrl+W";enabled:mini.visible;onActivated:mini.hide()}
    Shortcut{sequence:"Escape";enabled:mini.visible;onActivated:if(mini.face)mini.hide();else mini.page="face"}
    Shortcut{sequence:"F10";enabled:mini.free&&!!mini.track;onActivated:win.toggleParty()}
    Shortcut{sequence:"Ctrl+Alt+E";enabled:mini.free;onActivated:mini.panel("equalizer")}
    Shortcut{sequence:"T";enabled:mini.free;onActivated:{listening.nextSkin(1);mini.page="face"}}
    Repeater{
        model:listening.skins
        delegate:Item {
            required property var modelData
            required property int index
            Shortcut{sequence:String(index+1);enabled:mini.free;onActivated:mini.choose(modelData.id)}
        }
    }
}
