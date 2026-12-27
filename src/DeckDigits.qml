import QtQuick

Canvas {
    id:display
    property string text:"00:00"
    property color tint:"#afff51"
    onTextChanged:requestPaint()
    onTintChanged:requestPaint()
    onPaint:{
        const c=getContext("2d")
        c.reset()
        const masks=[63,6,91,79,102,109,125,7,127,111]
        const segments=[[1,0,9,0],[10,1,10,9],[10,11,10,19],[9,20,1,20],[0,19,0,11],[0,9,0,1],[1,10,9,10]]
        const n=text.split(":").length-1
        const w=(text.length-n)*15+n*6
        const s=Math.min(width/w,height/23)
        c.translate((width-w*s)/2+1.6*s,(height-20*s)/2)
        c.scale(s,s)
        c.fillStyle=tint;c.strokeStyle=tint;c.lineWidth=2.2
        for(let i=0;i<text.length;i++) {
            if(text[i]===":"){
                c.fillRect(.5,5,2.3,2.3);c.fillRect(.5,13,2.3,2.3)
                c.translate(6,0)
                continue
            }
            const digit=masks[Number(text[i])]
            for(let j=0;j<7;j++) {
                const p=segments[j]
                c.globalAlpha=(digit&(1<<j))?1:.095
                c.beginPath()
                c.moveTo(p[0],p[1]);c.lineTo(p[2],p[3]);c.stroke()
            }
            c.globalAlpha=1
            c.translate(15,0)
        }
    }
}
