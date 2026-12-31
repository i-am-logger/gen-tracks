pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Modal {
    id:helpPanel
    objectName:"help"
    heading:qsTr("Help")
    targetWidth:ui.px(754)
    property bool keys:false
    property bool navigating:false
    readonly property var matches:{
        if(!visible)return []
        const query=filter.text.toLowerCase().trim().replace(/\s*\+\s*/g,"+").split(/\s+/)
        const rows=[]
        function add(topic,label,binding,icon="",detail="") {
            const names=binding.replace(/←/g,"Left").replace(/→/g,"Right").replace(/↑/g,"Up").replace(/↓/g,"Down")
                               .replace(/Esc/g,"Escape").replace(/Enter/g,"Return")
                               .replace(/((?:[a-z]+\+)*)1–(\d)/gi,(_,prefix,end)=>
                                   Array.from({length:Number(end)},(_,i)=>prefix+(i+1)).join(" "))
            const text=[topic,label,binding,names,detail].join(" ").toLowerCase()
            if(query.every(word=>text.includes(word)))rows.push({topic,label,binding,icon,detail})
        }
        if(keys) {
            for(const group of content.groups)
                for(const action of group[1])add(group[0],action[0],action[1])
        }else{
            for(const article of content.guides)add("",article[1],article[3],article[0],article[2])
        }
        return rows
    }
    function show(shortcuts=false) {
        keys=shortcuts
        open()
    }
    onOpened:filter.forceActiveFocus()
    onClosed:{filter.clear();keys=false}
    onMatchesChanged:{
        navigating=false
        results.positionViewAtBeginning()
    }
    function move(direction){
        if(!results.count)return
        results.currentIndex=navigating?Math.max(0,Math.min(results.count-1,results.currentIndex+direction)):0
        navigating=true
        results.positionViewAtIndex(results.currentIndex,ListView.Contain)
    }
    HelpContent {id:content}
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(8)
        Repeater {
            model:[qsTr("Feature guide"),qsTr("Keyboard shortcuts")]
            delegate:Btn {
                required property int index
                required property string modelData
                objectName:index?"helpKeys":"helpGuide"
                text:modelData
                active:helpPanel.keys===(index===1)
                kind:"outline";pad:ui.px(10)
                symbol:helpPanel.width<ui.px(700)?"":index?"keyboard":"library"
                Accessible.role:Accessible.PageTab
                Accessible.checked:active
                onClicked:{helpPanel.keys=index===1;filter.forceActiveFocus()}
            }
        }
        Item {Layout.fillWidth:true}
        Btn {
            objectName:"helpAbout";text:qsTr("About")
            visible:!settingsDialog.visible
            symbol:"info";ink:ui.muted
            onClicked:settingsDialog.show(4)
        }
    }
    Field {
        id:filter
        objectName:"helpSearch";symbol:"search";Layout.fillWidth:true
        placeholderText:helpPanel.keys?qsTr("Search actions or keys"):qsTr("Search feature guides")
        Keys.onDownPressed:helpPanel.move(1)
        Keys.onUpPressed:helpPanel.move(-1)
        Keys.onEscapePressed:event=>{if(text)clear();else event.accepted=false}
    }
    ListView {
        id:results
        objectName:"helpResults";Layout.fillWidth:true
        Layout.preferredHeight:Math.max(ui.px(165),Math.min(ui.px(492),win.height-ui.px(270)))
        clip:true;spacing:ui.px(2)
        boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ScrollBar {policy:ScrollBar.AsNeeded}
        model:helpPanel.matches
        Txt {
            visible:!results.count
            anchors.centerIn:parent
            text:qsTr("No matches. Try a different search.")
            color:ui.muted
        }
        delegate:ColumnLayout {
            id:entry
            required property int index
            required property var modelData
            width:results.width-ui.px(13)
            spacing:ui.px(6)
            Tagline {
                Layout.topMargin:entry.index?ui.px(13):ui.px(3)
                visible:!!text
                text:entry.modelData.topic && entry.modelData.topic!==helpPanel.matches[entry.index-1]?.topic?entry.modelData.topic:""
            }
            Rectangle {
                Layout.fillWidth:true
                implicitHeight:summary.implicitHeight+ui.px(entry.modelData.detail?26:12)
                color:helpPanel.navigating&&entry.index===results.currentIndex?ui.alpha(ui.active,0.14):
                      entry.modelData.detail?ui.raised:entry.index%2?ui.alpha(ui.ink,0.025):"transparent"
                radius:ui.radius
                RowLayout {
                    id:summary
                    anchors.centerIn:parent
                    width:parent.width-ui.px(24)
                    spacing:ui.px(13)
                    Glyph {
                        visible:!!entry.modelData.icon
                        name:entry.modelData.icon;tint:ui.active;edge:ui.px(18)
                        Layout.alignment:Qt.AlignTop;Layout.topMargin:ui.px(2)
                    }
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:ui.px(6)
                        RowLayout {
                            Layout.fillWidth:true;spacing:ui.px(10)
                            Txt {
                                Layout.fillWidth:true;wrapMode:Text.Wrap
                                font.weight:entry.modelData.detail?Font.DemiBold:Font.Normal
                                font.pixelSize:ui.px(entry.modelData.detail?15:14)
                                text:entry.modelData.label
                            }
                            Txt {
                                LayoutMirroring.enabled:false
                                text:entry.modelData.binding
                                font.family:"Adwaita Mono";color:ui.active
                                font.pixelSize:ui.sm;font.weight:Font.DemiBold
                            }
                        }
                        Txt {
                            visible:!!text
                            Layout.fillWidth:true;wrapMode:Text.Wrap
                            text:entry.modelData.detail
                            color:ui.soft;font.pixelSize:ui.px(13);lineHeight:1.14
                        }
                    }
                }
            }
        }
    }
}
