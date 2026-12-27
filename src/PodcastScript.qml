pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Flickable {
    id:view
    required property var desk
    readonly property var p:desk.project
    readonly property bool stack:width<ui.px(606)
    readonly property bool compact:height<ui.px(540)
    readonly property bool tiny:height<ui.px(395)
    readonly property int space:ui.px(tiny?9:compact?12:18)
    clip:true
    boundsBehavior:Flickable.StopAtBounds
    contentHeight:content.implicitHeight
    flickableDirection:Flickable.VerticalFlick
    ScrollBar.vertical:ScrollBar{}
    ColumnLayout{
        id:content
        width:view.width-(view.contentHeight>view.height?ui.px(11):0)
        spacing:view.space
        Rectangle{
            Layout.fillWidth:true
            implicitHeight:view.compact?ui.px(view.tiny?70:84):Math.max(ui.px(98),Math.min(ui.px(136),view.height-ui.px(456)))
            radius:ui.panel;color:ui.raised;border.color:ui.line;clip:true
            PodcastArt {
                width:parent.width*.51;height:parent.height
                anchors.right:parent.right
                hosts:view.desk.speakers.length
            }
            ColumnLayout{
                anchors.left:parent.left;anchors.leftMargin:ui.px(22)
                anchors.verticalCenter:parent.verticalCenter
                width:parent.width*.64
                spacing:ui.px(view.compact?3:7)
                RowLayout{
                    spacing:ui.px(6)
                    Glyph{name:"mic";edge:ui.px(15);tint:ui.active}
                    Tagline{
                        font.capitalization:Font.AllUppercase;font.letterSpacing:1.1;color:ui.active
                        text:view.desk.musicList||view.desk.music.length?qsTr("Radio show"):qsTr("New recording")
                    }
                }
                Field{
                    id:titleField;objectName:"podcastTitle"
                    Layout.fillWidth:true
                    text:view.p.title
                    maximumLength:160
                    placeholderText:qsTr("Untitled episode")
                    leftPadding:0;rightPadding:0;topPadding:0;bottomPadding:0
                    font.pixelSize:ui.px(view.compact?24:30);font.weight:Font.Bold;font.letterSpacing:-.7
                    background:Item{
                        Txt{
                            visible:!titleField.text&&!titleField.preeditText
                            anchors.fill:parent;text:titleField.placeholderText;font:titleField.font;color:ui.ink
                        }
                        Glyph{
                            visible:!titleField.activeFocus
                            anchors.verticalCenter:parent.verticalCenter
                            x:Math.min(parent.width-20,titleField.text?titleField.contentWidth+12:titleMeasure.width+12)
                            name:"pencil";edge:ui.px(16);tint:ui.muted
                        }
                        TextMetrics{id:titleMeasure;font:titleField.font;text:titleField.placeholderText}
                        Divider{visible:titleField.activeFocus;anchors.bottom:parent.bottom;width:parent.width}
                    }
                    onTextEdited:view.desk.update({title:text})
                }
                Txt {
                    visible:!view.compact
                    Layout.fillWidth:true;color:ui.soft
                    text:qsTr("Write a conversation, cast the voices and mix in your music.")
                }
            }
        }
        GridLayout{
            Layout.fillWidth:true
            columns:view.stack?1:2
            columnSpacing:view.space;rowSpacing:view.space
            Rectangle{
                id:scriptPanel
                Layout.fillWidth:true
                Layout.minimumWidth:ui.px(305)
                Layout.fillHeight:true
                implicitHeight:story.implicitHeight+2*view.space
                color:ui.raised;border.color:ui.line;radius:ui.panel
                ColumnLayout{
                    id:story
                    anchors.fill:parent;anchors.margins:view.space
                    spacing:ui.px(view.compact?10:14)
                    RowLayout{
                        Layout.fillWidth:true
                        Btn{
                            objectName:"podcastPromptMode";text:qsTr("Describe a show");symbol:"sparkles"
                            textSize:ui.sm;active:!view.desk.direct;pad:ui.px(11);implicitHeight:ui.px(34)
                            onClicked:view.desk.update({direct:false})
                        }
                        Btn{
                            objectName:"podcastScriptMode";text:qsTr("Use my script");symbol:"text"
                            textSize:ui.sm;active:view.desk.direct;pad:ui.px(11);implicitHeight:ui.px(34)
                            onClicked:view.desk.update({direct:true})
                        }
                        Item {Layout.fillWidth:true}
                    }
                    Memo {
                        id:topic
                        objectName:"podcastTopic"
                        Layout.fillWidth:true;Layout.fillHeight:true
                        Layout.minimumHeight:ui.px(68)
                        implicitHeight:ui.px(view.compact?63:112)
                        framed:false;textSize:ui.px(17)
                        visible:!view.desk.direct
                        text:view.p.topic
                        placeholder:qsTr("A late-night show about the city after dark. Open with a station ID, then have the hosts trade stories…")
                        onTextChanged:if(editor.activeFocus&&text!==view.p.topic)view.desk.update({topic:text})
                    }
                    Divider {Layout.fillWidth:true;visible:!view.desk.direct}
                    Memo {
                        id:contentText
                        objectName:"podcastContent"
                        Layout.fillWidth:true;Layout.fillHeight:true
                        implicitHeight:ui.px(view.desk.direct?(view.compact?146:202):view.compact?42:78)
                        framed:false
                        text:view.p.content
                        placeholder:view.desk.direct?
                            qsTr("Paste the words to speak, one turn per line.\n\nHost 1: Welcome to our show.\nHost 2: Glad to be here.\nID: You’re listening to Night Radio."):
                            qsTr("Add optional notes, an outline or facts for the writer.")
                        onTextChanged:if(editor.activeFocus&&text!==view.p.content)view.desk.update({content:text})
                    }
                    Divider{Layout.fillWidth:true}
                    RowLayout{
                        Layout.fillWidth:true
                        Btn{
                            visible:!view.desk.direct
                            objectName:"podcastWriter"
                            Layout.maximumWidth:scriptPanel.width*.49
                            symbol:"settings-2";text:view.desk.writerName;textSize:ui.sm;pad:ui.px(8)
                            hint:qsTr("Choose a writer")
                            kind:"outline"
                            onClicked:view.desk.writer()
                        }
                        Txt{
                            visible:view.desk.direct
                            Layout.fillWidth:true;text:qsTr("Verbatim · no AI writer");font.pixelSize:ui.sm;color:ui.muted
                        }
                        Item{Layout.fillWidth:true;visible:!view.desk.direct}
                        Btn{
                            objectName:"podcastGenerate"
                            symbol:view.desk.direct?"arrow-right":"wand-sparkles"
                            kind:"primary";text:view.desk.direct?qsTr("Use script"):qsTr("Draft script")
                            textSize:ui.px(13)
                            enabled:view.desk.direct?!!view.p.content.trim():!!(view.p.topic.trim()||view.p.content.trim())
                            onClicked:view.desk.buildScript()
                        }
                    }
                }
            }
            Rectangle{
                id:config
                Layout.fillWidth:view.stack
                Layout.preferredWidth:view.stack?Math.max(1,view.width-ui.px(14)):Math.min(ui.px(373),Math.max(ui.px(246),Math.min(ui.px(306),view.width-ui.px(376)),view.width*.335))
                Layout.fillHeight:true;implicitHeight:setup.implicitHeight+2*view.space
                color:ui.raised;border.color:ui.line;radius:ui.panel
                ColumnLayout{
                    id:setup
                    anchors.fill:parent;anchors.margins:view.space
                    spacing:ui.px(view.compact?7:12)
                    RowLayout{
                        Layout.fillWidth:true
                        Txt{Layout.fillWidth:true;text:qsTr("Hosts");font.weight:Font.DemiBold}
                        RowLayout{
                            spacing:ui.px(4)
                            Repeater {
                                model:3
                                delegate:Btn {
                                    required property int index
                                    objectName:"podcastHosts"+(index+1);pad:0
                                    implicitWidth:ui.px(36);implicitHeight:ui.px(32)
                                    kind:active?"primary":"outline";active:view.desk.speakers.length===index+1
                                    text:String(index+1);hint:qsTr("%Ln hosts","",index+1)
                                    onClicked:view.desk.count(index+1)
                                }
                            }
                        }
                    }
                    RowLayout{
                        Layout.fillWidth:true;spacing:ui.px(6)
                        Row {
                            spacing:-ui.px(5)
                            Repeater{
                                model:view.desk.speakers.length
                                delegate:Rectangle{
                                    required property int index
                                    width:ui.px(29);height:width;radius:width/2
                                    color:view.desk.colorFor(index);border.color:ui.raised;border.width:2
                                    Txt {anchors.centerIn:parent;text:view.desk.speakers[parent.index]?.name.slice(0,1).toUpperCase()||"·";font.pixelSize:ui.sm;font.bold:true;color:ui.light?"white":"#181721"}
                                }
                            }
                        }
                        Txt {Layout.fillWidth:true;color:ui.soft;font.pixelSize:ui.sm;text:view.desk.speakers.map(h=>h.name).join(", ")}
                        Btn {objectName:"podcastEditVoices";symbol:"chevron-right";text:qsTr("Voices");pad:ui.px(5);textSize:ui.sm;onClicked:view.desk.step=1}
                    }
                    Divider{Layout.fillWidth:true}
                    RowLayout{
                        Layout.fillWidth:true;visible:!view.desk.direct
                        Txt{Layout.fillWidth:true;text:qsTr("Talk time");font.weight:Font.DemiBold}
                        StepBox{objectName:"podcastMinutes";low:1;high:30;value:view.p.minutes;label:qsTr("Minutes");onEdited:n=>view.desk.update({minutes:n})}
                        Txt{text:qsTr("min");color:ui.muted;font.pixelSize:ui.sm}
                    }
                    Tagline{text:qsTr("Music between breaks")}
                    Pick {
                        objectName:"podcastPlaylist"
                        Layout.fillWidth:true;menuWidth:ui.px(330)
                        value:view.desk.musicList
                        items:[{key:0,label:qsTr("No playlist"),icon:"music"}].concat(view.desk.lists)
                        placeholder:qsTr("Choose music")
                        onSelected:key=>view.desk.update({musicList:key||null})
                    }
                    Txt{
                        Layout.fillWidth:true
                        visible:!view.tiny
                        wrapMode:Text.Wrap;elide:Text.ElideNone;font.pixelSize:ui.sm;color:ui.muted
                        text:view.desk.musicList?qsTr("Songs are spaced between turns. Music adds to the total time."):
                            qsTr("You can add tracks, voice-overs and IDs later in Show order.")
                    }
                    Item{Layout.fillHeight:true}
                }
            }
        }
        Btn{
            objectName:"podcastManual"
            Layout.alignment:Qt.AlignHCenter
            implicitHeight:ui.px(view.tiny?28:36)
            text:view.desk.parts.length?qsTr("Return to show order"):qsTr("Start with music or a recording")
            textSize:ui.sm;symbol:"list-plus"
            onClicked:view.desk.step=2
        }
    }
}
