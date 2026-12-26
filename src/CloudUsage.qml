pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id:dialog
    objectName:"cloudUsage"
    targetWidth:ui.px(708)
    heading:qsTr("API usage")
    confirmText:qsTr("Done")
    cancelText:""
    extraText:qsTr("Cloud API keys")
    extraIcon:"key-round"
    gap:ui.px(15)
    property int period:30
    property double since:0
    property string provider:""
    property var entries:[]
    readonly property var filtered:entries.filter(m=>!provider||m.provider===provider)
    readonly property var audio:filtered.filter(m=>m.provider!=="openrouter")
    readonly property var totals: {
        let result={}
        for (const field of ["requests","failed","canceled","active","requested","seconds","tokens","references",
                            "reportedCents","priced","estimatedCents","estimated","credits","creditCount"]) {
            result[field]=filtered.reduce((n,m)=>n+(m[field]||0),0)
        }
        result.tracks=audio.reduce((n,m)=>n+m.completed,0)
        return result
    }
    function show(){
        entries=[]
        provider=""
        open()
        refresh()
        accounts.check("elevenlabs")
        accounts.check("openrouter")
    }
    function refresh(){
        const midnight=new Date()
        midnight.setHours(0,0,0,0)
        midnight.setDate(midnight.getDate()-(period-1))
        since=period===0?0:midnight.getTime()
        backend.request({op:"cloudUsage",since:since})
    }
    function label(m){
        const costs=[]
        if(m.priced) costs.push(qsTr("%1 reported").arg(accounts.price(m.reportedCents)))
        if(m.estimated)costs.push(qsTr("%1 est.").arg(accounts.price(m.estimatedCents)))
        if(m.creditCount)costs.push(qsTr("%1 credits").arg(m.credits))
        return costs.join("  ·  ")||"—"
    }
    function counts(m) {
        const info=[qsTr("%Ln requests","",m.requests)]
        if(m.provider==="openrouter") {
            if(m.inputTokens!=null&&m.outputTokens!=null)info.push(qsTr("%1 input · %2 output tokens").arg(m.inputTokens).arg(m.outputTokens))
            else if(m.tokens!=null)info.push(qsTr("%1 tokens").arg(m.tokens))
        } else {
            info.push(qsTr("%Ln tracks","",m.completed)+"  ·  "+ui.time(m.seconds))
            if(m.references)info.push(qsTr("%1 with reference").arg(m.references))
        }
        if(m.active)info.push(qsTr("%1 active").arg(m.active))
        if(m.failed)info.push(qsTr("%1 failed").arg(m.failed))
        if(m.canceled)info.push(qsTr("%1 canceled").arg(m.canceled))
        return info.join("  ·  ")
    }
    function accountText(id,s) {
        if(s.busy)return qsTr("Checking…")
        if(s.error)return s.error
        const q=s.quota
        if(!q)return accounts.ready(id)?qsTr("Check your current account usage."):qsTr("Add a key to check usage.")
        if(id==="elevenlabs") {
            let text=qsTr("%1 of %2 credits used").arg(q.used).arg(q.limit)
            if(q.reset)text+="  ·  "+qsTr("Resets %1").arg(Qt.formatDate(new Date(q.reset*1000),"d MMM"))
            return text
        }
        const parts=[]
        if(q.daily!=null)parts.push(qsTr("%1 today").arg(accounts.price(q.daily*100)))
        if(q.monthly!=null)parts.push(qsTr("%1 this month").arg(accounts.price(q.monthly*100)))
        if(q.remaining!=null)parts.push(qsTr("%1 remaining").arg(accounts.price(q.remaining*100)))
        if(!parts.length && q.used!=null)parts.push(qsTr("%1 used").arg(accounts.price(q.used*100)))
        return parts.join("  ·  ")||qsTr("Check the provider dashboard.")
    }
    onAccepted:close()
    onExtra:{
        close()
        if(settingsDialog.visible)settingsDialog.pane=3
        else settingsDialog.show(3)
    }
    Connections {
        target:backend
        function onQueueChanged(){if(dialog.visible)dialog.refresh()}
        function onEventReceived(e){
            if(!dialog.visible)return
            if(e.event==="cloudUsage" && e.value.since===dialog.since)dialog.entries=e.value.models
            if(e.event==="localResult")dialog.refresh()
        }
    }
    RowLayout {
        Layout.fillWidth:true;spacing:ui.px(9)
        Pick {
            objectName:"usageProvider";Layout.fillWidth:true
            value:dialog.provider
            items:[{key:"",label:qsTr("All providers"),icon:"cloud"}].concat(accounts.services.map(s=>({key:s.id,label:s.name,icon:s.symbol,color:s.tint})))
            onSelected:k=>dialog.provider=k
        }
        Pick {
            objectName:"usagePeriod";menuWidth:ui.px(202);value:dialog.period
            items:[{key:1,label:qsTr("Today")},{key:7,label:qsTr("Last 7 days")},{key:30,label:qsTr("Last 30 days")},{key:0,label:qsTr("All time")}]
            onSelected:k=>{dialog.period=k;dialog.refresh()}
        }
        Btn {objectName:"refreshUsage";symbol:"refresh-cw";hint:qsTr("Refresh");kind:"outline";onClicked:dialog.refresh()}
    }
    Rectangle {
        Layout.fillWidth:true
        implicitHeight:ui.px(86);radius:ui.radius;color:ui.base
        RowLayout {
            anchors.fill:parent;anchors.leftMargin:ui.px(17);anchors.rightMargin:ui.px(17);spacing:ui.px(12)
            Repeater {
                model:[{label:qsTr("Requests"),value:dialog.totals.requests},{label:qsTr("Tracks"),value:dialog.totals.tracks},
                       {label:qsTr("Audio time"),value:ui.time(dialog.totals.seconds)},{label:qsTr("Tokens"),value:dialog.totals.tokens}]
                delegate:ColumnLayout {
                    id:stat
                    required property var modelData
                    required property int index
                    Layout.fillWidth:true;Layout.preferredWidth:1;spacing:ui.px(4)
                    Txt{Layout.fillWidth:true;text:stat.modelData.label;font.pixelSize:ui.sm;color:ui.muted}
                    Txt{
                        objectName:"usageMetric"+stat.index
                        Layout.fillWidth:true;text:stat.modelData.value;font.pixelSize:ui.px(23);font.weight:Font.DemiBold
                        color:stat.index===0?ui.active:ui.ink
                    }
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth:true
        visible:dialog.filtered.length>0
        Tagline {text:qsTr("By model")}
        Txt {
            Layout.fillWidth:true;horizontalAlignment:Text.AlignRight;font.pixelSize:ui.sm;wrapMode:Text.Wrap
            text:dialog.label(dialog.totals);color:ui.soft
        }
    }
    ColumnLayout {
        Layout.fillWidth:true;spacing:ui.px(11)
        visible:dialog.filtered.length>0
        Repeater {
            model:dialog.filtered
            delegate:RowLayout {
                id:record
                required property var modelData
                required property int index
                readonly property var service:accounts.service(modelData.provider)
                Layout.fillWidth:true
                spacing:ui.px(13)
                Glyph {name:record.service.symbol||"cloud";tint:record.service.tint||ui.active;edge:ui.px(19)}
                ColumnLayout {
                    Layout.fillWidth:true;spacing:ui.px(4)
                    RowLayout {
                        Layout.fillWidth:true
                        Txt {
                            Layout.fillWidth:true;font.weight:Font.DemiBold
                            text:accounts.lookup(record.modelData.model)?.name||record.modelData.model
                        }
                        Txt {
                            objectName:"usageCost"+record.index
                            Layout.maximumWidth:dialog.width*0.41
                            text:dialog.label(record.modelData)
                            font.weight:Font.Medium;font.pixelSize:ui.sm;color:ui.soft
                        }
                    }
                    Txt {Layout.fillWidth:true;font.pixelSize:ui.sm;color:ui.muted;wrapMode:Text.Wrap;text:dialog.counts(record.modelData)}
                    Rectangle {
                        Layout.fillWidth:true;implicitHeight:ui.px(3);radius:2;color:ui.line
                        Rectangle {
                            height:parent.height;radius:2;color:record.service.tint||ui.active
                            width:parent.width*record.modelData.requests/Math.max(1,dialog.totals.requests)
                            x:win.rtl?parent.width-width:0
                        }
                    }
                }
            }
        }
    }
    Txt {
        visible:!dialog.filtered.length
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.soft
        text:qsTr("No cloud generations in this period. Key tests and local renders are excluded.")
    }
    Txt {
        visible:dialog.filtered.length>0
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
        text:qsTr("This library only. USD estimates use list prices for returned audio. Missing charges, canceled requests and account discounts can change the final bill.")
    }
    Divider{Layout.fillWidth:true}
    RowLayout {
        Layout.fillWidth:true
        Tagline {Layout.fillWidth:true;text:qsTr("Provider accounts")}
        Btn {
            objectName:"billingMenu"
            text:qsTr("Dashboard");symbol:"external-link";arrow:true;pad:8;textSize:ui.sm
            onClicked:options.show(this,accounts.services.map(s=>({key:s.id,label:s.name,icon:s.symbol,color:s.tint})),
                id=>Qt.openUrlExternally(accounts.service(id).billing),ui.px(215),true)
        }
    }
    Repeater {
        model:accounts.services.filter(s=>(!dialog.provider||dialog.provider===s.id)&&(s.id==="elevenlabs"||s.id==="openrouter"))
        delegate:RowLayout {
            id:quota
            required property var modelData
            readonly property var connection:accounts.state(modelData.id)
            Layout.fillWidth:true;spacing:ui.px(13)
            Glyph {name:quota.modelData.symbol;tint:quota.modelData.tint;edge:ui.px(18)}
            ColumnLayout {
                Layout.fillWidth:true;spacing:2
                Txt {text:quota.modelData.name;font.weight:Font.Medium}
                Txt {
                    Layout.fillWidth:true;font.pixelSize:ui.sm;wrapMode:Text.Wrap;color:quota.connection.error?ui.orange:ui.muted
                    text:dialog.accountText(quota.modelData.id,quota.connection)
                }
            }
            Btn {
                objectName:"quota"+quota.modelData.id
                text:qsTr("Check usage");kind:"outline";textSize:ui.sm
                enabled:!!quota.connection.configured&&!quota.connection.busy
                onClicked:accounts.run(quota.modelData.id,"test")
            }
        }
    }
    Txt {
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted;font.pixelSize:ui.sm
        text:qsTr("Account totals can include other apps. Open the provider dashboard for invoices and remaining balances.")
    }
}
