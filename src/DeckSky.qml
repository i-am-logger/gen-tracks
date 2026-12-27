import QtQuick

Canvas {
    onPaint:{
        const c=getContext("2d"),w=width,h=height,x=.78*w,y=.45*h,r=.365*h
        if(!w||!h)return
        c.reset()
        const dark=c.createLinearGradient(0,0,0,h)
        dark.addColorStop(0,"#190e31");dark.addColorStop(.6,"#572067");dark.addColorStop(1,"#170c31")
        c.fillStyle=dark;c.fillRect(0,0,w,h)
        const glow=c.createRadialGradient(x,y,r*.58,x,y,r*2.9)
        glow.addColorStop(0,"#b7ff3066");glow.addColorStop(1,"#00ee30a5")
        c.fillStyle=glow;c.fillRect(0,0,w,h)
        c.fillStyle="#cbbaec"
        for(let i=0;i<113;i++){
            const size=i%9===0?1.7:.8
            c.fillRect(w*((i*83)%157)/157,h*.58*((i*53)%111)/111,size,size)
        }
        const sun=c.createLinearGradient(0,y-r,0,y+r)
        sun.addColorStop(0,"#ffe487");sun.addColorStop(.54,"#ff7b5b");sun.addColorStop(1,"#ff308c")
        c.save();c.beginPath();c.arc(x,y,r,0,2*Math.PI);c.clip()
        c.fillStyle=sun;c.fillRect(x-r,y-r,2*r,.83*r)
        for(let j=0;j<10;j++)c.fillRect(x-r,y-r*.15+j*r*.12,2*r,r*(.102-.008*j))
        c.restore()
        for(let k=0;k<2;k++){
            c.fillStyle=k?"#1f103d":"#4c195a";c.strokeStyle=k?"#df5af7":"#ff8b97"
            c.lineWidth=1;c.beginPath();c.moveTo(0,h)
            for(let i=0;i<=80;i++){
                const t=i/80,env=Math.min(1,Math.abs(t-.78)*6)
                const ridge=.75-(.28-k*.11)*env*(.65+.28*Math.sin(i*.67+k)+.21*Math.cos(i*1.17)+.06*Math.sin(i*5))
                c.lineTo(t*w,h*ridge)
            }
            c.lineTo(w,h);c.closePath();c.fill();c.stroke()
        }
        const floor=h*.76
        c.fillStyle="#200d37";c.fillRect(0,floor,w,h-floor)
        c.strokeStyle="#9c4adb";c.lineWidth=.8;c.beginPath()
        for(let i=-17;i<9;i++){
            c.moveTo(x+i*.017*w,floor);c.lineTo(x+i*.088*w,h)
        }
        for(let i=0;i<7;i++){
            const z=floor+(h-floor)*Math.pow(i/6,2)
            c.moveTo(0,z);c.lineTo(w,z)
        }
        c.stroke()
        const fade=c.createLinearGradient(0,0,w*.78,0)
        fade.addColorStop(0,"#190e31");fade.addColorStop(.58,"#d6190e31");fade.addColorStop(1,"#00190e31")
        c.fillStyle=fade;c.fillRect(0,0,w,h)
    }
}
