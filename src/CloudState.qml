pragma ComponentBehavior: Bound
import QtQuick

QtObject {
    id: account
    // UI state holds presence and verification only. API keys never come back.
    readonly property var services: [
        {id:"ace",name:"ACE Cloud",symbol:"cloud",tint:ui.orange,
            keys:"https://acemusic.ai/developer/keys/",billing:"https://acemusic.ai/developer/"},
        {id:"lyria",name:"Google Lyria",symbol:"sparkles",tint:ui.blue,
            keys:"https://aistudio.google.com/apikey",billing:"https://aistudio.google.com/usage"},
        {id:"elevenlabs",name:"ElevenLabs",symbol:"audio-lines",tint:ui.active,
            keys:"https://elevenlabs.io/app/developers/api-keys",billing:"https://elevenlabs.io/app/subscription"},
        {id:"openrouter",name:"OpenRouter",symbol:"wand-sparkles",tint:ui.pink,
            keys:"https://openrouter.ai/settings/keys",billing:"https://openrouter.ai/activity"},
        {id:"hermes",name:"ACE · Agent DJ",symbol:"server",tint:ui.green,
            billing:"https://acemusic.ai/"}
    ]
    property var states: ({})
    function service(id) {return services.find(s=>s.id===id)||{}}
    function state(id) {return states[id]||{}}
    function ready(id) {return id==="hermes" || !!state(id).configured}
    function price(cents) {
        const amount=Number(cents)/100
        if(amount>0 && amount<0.000001)return "<$0.000001"
        return "$"+amount.toFixed(Math.abs(amount*100-Math.round(amount*100))>0.000001?6:2)
    }
    function lookup(id) {return win.cloudModels.find(m=>m.id===id)}
    function setState(id,value) {
        const copy=Object.assign({},states)
        copy[id]=value
        states=copy
    }
    function run(id,operation) {
        if(state(id).busy)return
        setState(id,Object.assign({},state(id),{busy:operation,error:""}))
        backend.request({op:"cloud",provider:id,operation:operation})
    }
    function saving(id) {setState(id,Object.assign({},state(id),{busy:"save",error:""}))}
    function check(id) {
        if(id && id!=="hermes" && !state(id).loaded && !state(id).busy)run(id,"status")
    }
    function refresh() {
        for (const s of services) {
            if(s.keys && !state(s.id).busy && !state(s.id).connected)run(s.id,"status")
        }
    }
    signal finished(string provider,string operation,bool success)
    function receive(e) {
        const prev=state(e.provider)
        const operation=prev.busy||""
        const next={loaded:true,busy:"",error:e.error||"",connected:!!e.connected,
            configured:e.error ? !!prev.configured : !!e.configured,quota:e.quota||null}
        setState(e.provider,next)
        finished(e.provider,operation,!e.error)
    }
}
