pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"appearanceDialog"
    heading:qsTr("Appearance")
    readonly property bool compact:win.height<ui.px(665)
    inset:compact?ui.px(17):ui.px(23)
    targetWidth:ui.px(952)
    confirmText:qsTr("Save")
    extraText:qsTr("Reset")
    extraIcon:"rotate-ccw"
    readonly property var sample:win.selected || win.activeTracks[0] || null
    property string pendingSkin:"studio"

    function show(){
        win.previewAppearance=win.savedAppearance
        pendingSkin=listening.skin
        open()
    }
    function revise(fields){
        win.previewAppearance=Object.assign({},win.appearance,fields)
    }
    onExtra:{win.previewAppearance=win.defaultAppearance;pendingSkin="studio"}
    onClosed:win.previewAppearance=null
    onAccepted:{
        win.savedAppearance=win.appearance
        listening.skin=pendingSkin
        win.saveDraft()
        close()
    }

    GridLayout {
        Layout.fillWidth:true
        columns:dialog.width<ui.px(680)?1:3
        columnSpacing:ui.px(dialog.width<ui.px(860)?14:22)
        rowSpacing:ui.px(18)
        ColumnLayout {
            Layout.fillWidth:true;Layout.preferredWidth:47
            Layout.alignment:Qt.AlignTop
            spacing:ui.px(dialog.compact?12:18)
            RowLayout {
                Layout.fillWidth:true
                Tagline {Layout.fillWidth:true;text:qsTr("Studio layout")}
                Pick {
                    objectName:"studioLayout"
                    Accessible.name:qsTr("Studio layout")
                    value:win.layoutMode
                    items:[{key:"classic",label:qsTr("Classic")},
                           {key:"compact",label:qsTr("Compact")},
                           {key:"adaptive",label:qsTr("Adaptive")}]
                    implicitHeight:ui.px(34)
                    onSelected:mode=>dialog.revise({layout:mode})
                }
            }
            RowLayout {
                Layout.fillWidth:true
                Tagline {Layout.fillWidth:true;text:qsTr("Interface size")}
                Pick {
                    objectName:"interfaceSize"
                    value:win.appearance.zoom
                    items:[{key:0,label:qsTr("Automatic")+" · "+ui.fitPercent+"%"}]
                        .concat(win.zoomLevels.map(n=>({key:n,label:n+"%"})))
                    implicitHeight:ui.px(34)
                    onSelected:n=>dialog.revise({zoom:n})
                }
            }
            Txt {
                Layout.fillWidth:true;Layout.topMargin:-ui.px(6)
                font.pixelSize:ui.sm;color:ui.muted
                wrapMode:Text.Wrap;elide:Text.ElideNone
                text:win.layoutMode==="adaptive"?qsTr("Scale the controls as the window changes."):
                    win.compactLayout?qsTr("Use a slim sidebar and smaller controls to show more tracks."):
                    qsTr("Keep the original spacing and scale in Studio.")
            }
            Rectangle {
                id: preview
                Layout.fillWidth:true
                implicitHeight:ui.rowHeight
                radius:ui.radius
                color:ui.selected
                Behavior on implicitHeight {NumberAnimation {duration:ui.ms(170);easing.type:Easing.OutCubic}}
                RowLayout {
                    anchors.fill:parent;anchors.leftMargin:ui.px(12);anchors.rightMargin:ui.px(16)
                    spacing:ui.px(13)
                    Cover {meta:dialog.sample?dialog.sample.meta:null;edge:ui.rowArt}
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:ui.px(2)
                        Txt {
                            Layout.fillWidth:true;font.weight:Font.DemiBold;color:ui.active
                            text:dialog.sample?dialog.sample.meta.title:qsTr("Track preview")
                        }
                        Txt {
                            Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.soft
                            text:dialog.sample?(dialog.sample.meta.artist||dialog.sample.meta.genre||ui.model(dialog.sample.recipe.model)):qsTr("Your library")
                        }
                    }
                    Wave {
                        Layout.preferredWidth:preview.width*0.29;Layout.preferredHeight:ui.px(28)
                        seekable:false;progress:0.57
                        samples:(dialog.sample&&dialog.sample.wave)||"49CQL>LZMZTKJNFaMBbDScMTPLOUYWRZVJjJHCGbFZXUSNUZJoPHKOTVCPBA613"
                    }
                    Glyph {name:"heart";solid:true;edge:ui.px(18);tint:ui.active}
                }
            }
            Tagline {text:qsTr("Accent color")}
            RowLayout {
                Layout.fillWidth:true;spacing:ui.px(2)
                Repeater {
                    model:ui.accents
                    delegate:AbstractButton {
                        id:swatch
                        required property var modelData
                        objectName:"swatch-"+modelData.key
                        readonly property bool selected:win.accentStyle===modelData.key
                        text:modelData.label
                        Layout.fillWidth:true;Layout.preferredWidth:1
                        implicitHeight:ui.px(dialog.compact?58:65)
                        padding:0
                        hoverEnabled:true
                        Accessible.role:Accessible.RadioButton
                        Accessible.name:text
                        Accessible.checked:selected
                        focusPolicy:Qt.StrongFocus
                        Keys.onReturnPressed:click()
                        Keys.onEnterPressed:click()
                        HoverHandler {cursorShape:Qt.PointingHandCursor}
                        onClicked:dialog.revise({accentStyle:modelData.key})
                        background:Rectangle {
                            color:swatch.down?ui.down:swatch.hovered?ui.hover:"transparent"
                            radius:ui.radius
                            border.width:swatch.visualFocus?2:0
                            border.color:ui.active
                        }
                        contentItem:ColumnLayout {
                            spacing:0
                            Rectangle {
                                Layout.alignment:Qt.AlignHCenter
                                implicitWidth:ui.px(38);implicitHeight:implicitWidth;radius:width/2
                                color:"transparent";border.width:swatch.selected?2:0;border.color:circle.color
                                Rectangle {
                                    id:circle
                                    width:ui.px(swatch.selected?33:swatch.hovered?37:33)
                                    height:width;radius:width/2;anchors.centerIn:parent
                                    color:swatch.modelData.tone
                                    Behavior on width {NumberAnimation {duration:ui.ms(100)}}
                                    Glyph {
                                        anchors.centerIn:parent;visible:swatch.selected
                                        name:"check";edge:ui.px(18);tint:ui.lum(circle.color)>0.53?"#191426":"#ffffff"
                                    }
                                }
                            }
                            Txt {
                                Layout.fillWidth:true;horizontalAlignment:Text.AlignHCenter
                                text:swatch.text;font.pixelSize:ui.px(11)
                                fontSizeMode:Text.HorizontalFit;minimumPixelSize:ui.px(9)
                                color:swatch.selected?ui.active:ui.soft;font.weight:swatch.selected?Font.Bold:Font.Medium
                            }
                        }
                    }
                }
            }
            Tagline {text:qsTr("Library spacing")}
            Rectangle {
                Layout.fillWidth:true
                implicitHeight:ui.px(44)
                color:ui.base;radius:ui.radius
                RowLayout {
                    anchors.fill:parent;anchors.margins:ui.px(4);spacing:ui.px(3)
                    Repeater {
                        model:[qsTr("Compact"),qsTr("Balanced"),qsTr("Spacious")]
                        delegate:Btn {
                            required property int index
                            required property string modelData
                            objectName:"density"+index
                            Layout.fillWidth:true;Layout.preferredWidth:1;Layout.fillHeight:true
                            pad:4;textSize:ui.px(13);text:modelData;active:win.density===index-1
                            Accessible.role:Accessible.RadioButton
                            Accessible.checked:active
                            onClicked:dialog.revise({density:index-1})
                        }
                    }
                }
            }
            Flip {
                Layout.fillWidth:true;objectName:"roundControls"
                text:qsTr("Use rounded studio controls")
                on:win.rounded;onToggledTo:b=>dialog.revise({rounded:b})
            }
            Flip {
                Layout.fillWidth:true;objectName:"reduceMotion"
                text:qsTr("Reduce motion")
                on:!win.motion;onToggledTo:b=>dialog.revise({motion:!b})
            }
        }
        Rectangle{visible:parent.columns>1;Layout.fillHeight:true;implicitWidth:1;color:ui.line}
        ColumnLayout {
            Layout.fillWidth:true;Layout.preferredWidth:53
            spacing:ui.px(10)
            Tagline{text:qsTr("Mini player themes")}
            DeckGallery{
                Layout.fillWidth:true;Layout.fillHeight:true
                Layout.preferredHeight:dialog.compact?Math.max(ui.px(308),Math.min(ui.px(390),win.height-ui.px(216))):ui.px(408)
                selected:dialog.pendingSkin
                onChosen:key=>dialog.pendingSkin=key
            }
        }
    }
}
