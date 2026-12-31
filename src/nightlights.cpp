#include "nightlights.h"
#include <QPainter>
#include <QPainterPath>
#include <QPromise>
#include <QSemaphore>
#include <QThreadPool>
#include <algorithm>
#include <cmath>
#if defined(__SSE2__)
#include <emmintrin.h>
#endif

namespace {
using Place=NightShow::Place;
constexpr auto harbor=NightShow::Harbor, lake=NightShow::Lake, festival=NightShow::Festival;
constexpr double tau=6.283185307179586;
constexpr int horizon[]={798,788,846};
constexpr auto cream=0xffefce, gold=0xffa53d, aqua=0x44eaff, ice=0xd9ecff,
    blue=0x496bff, violet=0x9863ff, pink=0xff379e, mint=0x59ffce;
constexpr int inks[][4]={{gold,aqua,violet,0xff677a},{ice,mint,aqua,0xa895ff},{pink,aqua,0xffa446,violet}};

double clamp(double n) { return std::clamp(n,0.,1.); }
double fract(double n) { return n-std::floor(n); }
double sq(double n) { return n*n; }
double smooth(double n) { n=clamp(n);return n*n*(3.-2.*n); }
QRgb tint(QRgb a,QRgb b,double mix) {
    const auto lerp=[mix](int x,int y){return int(x+mix*(y-x));};
    return qRgb(lerp(qRed(a),qRed(b)),lerp(qGreen(a),qGreen(b)),lerp(qBlue(a),qBlue(b)));
}
QColor ink(QRgb rgb,double opacity=1.) {
    QColor c=QColor::fromRgb(rgb);
    c.setAlphaF(clamp(opacity));
    return c;
}

// Reproducible star fields and trajectories, independent of frame rate.
struct Noise {
    unsigned seed;
    double operator()() {
        seed=seed*1664525u+1013904223u;
        return double(seed>>8)/16777216.;
    }
};

void glow(QPainter &p,QPointF center,double radius,QRgb rgb,double light,double aspect=1.) {
    if(light<.005 || radius<1.)return;
    p.save();
    p.translate(center);
    p.scale(1.,aspect);
    QRadialGradient g(0,0,radius);
    g.setColorAt(0,ink(rgb,light));
    g.setColorAt(.21,ink(rgb,light*.57));
    g.setColorAt(.52,ink(rgb,light*.17));
    g.setColorAt(1,ink(rgb,0));
    p.fillRect(QRectF(-radius,-radius,2*radius,2*radius),g);
    p.restore();
}

void comet(QPainter &p,const NightShow::Shell &s,double age,double ground) {
    const double f=clamp(1+age/1.14), lean=(s.x-960)*.12+29*std::sin(s.seed);
    auto at=[&](double u) {
        return QPointF(s.x-lean*(1-u)+2*std::sin(9*u),ground-(ground-s.y)*u*(1.62-.62*u));
    };
    const auto top=at(f);
    QLinearGradient trail(top,top+QPointF(0,236));
    trail.setColorAt(0,ink(cream,.95));
    trail.setColorAt(.34,ink(gold,.55));
    trail.setColorAt(1,ink(gold,0.));
    p.setPen(QPen(trail,2));
    QPainterPath path(top);
    for(int i=1;i<=28;i++)path.lineTo(at(std::max(0.,f-i*.018)));
    p.drawPath(path);
    Noise noise{s.seed};
    for(int i=0;i<65;i++) {
        const double d=.51*sq(noise());
        if(d>f)continue;
        const QPointF a=at(f-d)+QPointF((noise()-.5)*d*23,d*12);
        p.fillRect(QRectF(a,QSizeF(1.8,2.6)),ink(i%2?gold:cream,(1.-1.95*d)*(.24+.51*noise())));
    }
    glow(p,top,27,gold,.82);
    glow(p,top,8,cream,1.);
}

// Rasterise light in premultiplied, opaque pixels. These narrow cones can
// cross a million-pixel bounding box while lighting only a few thousand
// pixels. Stepping down the longest axis keeps the work proportional to
// the lit area and retains subpixel coverage along both feathered edges.
inline QRgb dim(QRgb rgb,int gain) {
    return (((rgb&0xff00ffu)*gain>>8)&0xff00ffu) | (((rgb&0xff00u)*gain>>8)&0xff00u);
}
inline void addLight(QRgb &pixel,QRgb glow) {
#if defined(__SSE2__)
    pixel=_mm_cvtsi128_si32(_mm_adds_epu8(_mm_cvtsi32_si128(pixel),_mm_cvtsi32_si128(glow)));
#else
    pixel=qRgb(std::min(255,qRed(pixel)+qRed(glow)),
               std::min(255,qGreen(pixel)+qGreen(glow)),
               std::min(255,qBlue(pixel)+qBlue(glow)));
#endif
}

class LightField {
    QRgb *pixels;
    const int w,h;
    const double scale;
public:
    explicit LightField(QImage &image)
        :pixels(reinterpret_cast<QRgb *>(image.bits())),w(image.width()),h(image.height()),scale(w/1920.) {}

    // Spread the luminous tip across adjacent pixels so a moving ember
    // smaller than a screen pixel doesn't switch on and off as it falls.
    void dot(double x,double y,QRgb color) {
        if(x<0 || y<0 || x>=w-1 || y>=h-1)return;
        const int ix=int(x), iy=int(y);
        const int right=int((x-ix)*256), down=int((y-iy)*256);
        auto *dst=pixels+iy*w+ix;
        const auto a=dim(color,256-down), b=dim(color,down);
        addLight(dst[0],dim(a,256-right));
        addLight(dst[1],dim(a,right));
        addLight(dst[w],dim(b,256-right));
        addLight(dst[w+1],dim(b,right));
    }
    void spark(QPointF tip,QRgb color,double diameter,double light) {
        const double x=tip.x()*scale, y=tip.y()*scale;
        const double r=diameter*scale*.5;
        const auto rgb=dim(color,int(256*clamp(light*std::min(1.,r*1.65))));
        dot(x,y,rgb);
        if(r<.6)return;
        const auto halo=dim(rgb,int(256*clamp(.41*r)));
        dot(x+r,y,halo);
        dot(x-r,y,halo);
        dot(x,y+r,halo);
        dot(x,y-r,halo);
    }
    void stroke(QPointF a,QPointF b,QRgb color,double opacity,double width) {
        const double dx=(b.x()-a.x())*scale, dy=(b.y()-a.y())*scale;
        const double length=std::sqrt(dx*dx+dy*dy);
        const int n=int(length)+1;
        const double stepX=dx/n, stepY=dy/n;
        const int gain=int(256*clamp(opacity*width*scale*length/n));
        if(gain<2)return;
        const auto rgb=dim(color,gain);
        double x=a.x()*scale+stepX*.5, y=a.y()*scale+stepY*.5;
        for(int i=0;i<n;i++,x+=stepX,y+=stepY)dot(x,y,rgb);
    }

    void beam(QPointF from,double angle,double length,double spread,QRgb color,double opacity){
        if(opacity<.003)return;
        const double dx=std::cos(angle), dy=std::sin(angle);
        const bool vertical=std::abs(dy)>=std::abs(dx);
        const double major=vertical?dy:dx, minor=vertical?dx:dy;
        const int sign=major>0?1:-1, n=vertical?w:h, count=vertical?h:w;
        const int stride=vertical?1:w;
        const int first=int((vertical?from.y():from.x())*scale);
        const double distance=std::abs(major)*scale*length;
        const double axis=(vertical?from.x():from.y())*scale;
        const double slope=minor/std::abs(major);
        const double end=length*scale*spread/std::abs(major);
        const int steps=std::min(int(distance),sign>0?count-first:first+1);
        for(int i=0;i<steps;i++){
            const int row=first+sign*i;
            if(row<0||row>=count)continue;
            const double f=i/distance;
            const double center=axis+slope*i;
            const double half=scale*(1.-f)+end*f;
            const double lo=center-half, hi=center+half;
            if(hi<0||lo>=n)continue;
            const int start=std::max(0,int(lo)), stop=std::min(int(hi),n-1);
            const int level=int(256*opacity*(1.-f)*(1.-.46*f));
            if(level<=0)break;
            QRgb *base=pixels+(vertical?row*w:row);
            if(start==stop){
                addLight(base[start*stride],dim(color,int(level*std::min(1.,2*half))));
                continue;
            }
            addLight(base[start*stride],dim(color,int(level*clamp(start+1.-lo))));
            const QRgb shade=dim(color,level);
            for(int j=start+1;j<stop;j++)addLight(base[j*stride],shade);
            addLight(base[stop*stride],dim(color,int(level*clamp(hi-stop))));
        }
    }
};

// Project a sphere of burning stars through air drag and gravity. Sampling
// the same flight at earlier times gives curved, tapered trails even if a
// render frame is skipped. Each segment receives less light as the embers cool.
void burst(LightField &field,const NightShow::Shell &s,double age,Place place,double treble) {
    if(age<0)return;
    const bool ring=s.pattern==NightShow::Ring;
    const bool palm=s.pattern==NightShow::Palm;
    const bool falls=palm || s.pattern==NightShow::Willow;
    const double life=falls?3.86:ring?1.82:2.19;
    if(age>life*1.09+.2)return;
    const QRgb color=inks[place][s.color];
    const QRgb head=tint(color,cream,falls?.36:.22);
    const QRgb tail=tint(color,color==gold?0xff6212:violet,color==gold?.66:.21);
    const double decay=clamp(1.-age/(life+.34));
    const QPointF origin(s.x,s.y);
    constexpr int maxStars=180;
    const int count=palm?44:ring?104:maxStars, segments=falls?8:5;
    const double gravity=falls?30:17;
    const double open=smooth(age/.36);
    std::array<QRgb,8> shades;
    std::array<double,8> luminosity;
    for(int j=0;j<segments;j++){
        const double u=(j+.5)/segments;
        shades[j]=tint(head,tail,clamp(u*1.49));
        luminosity[j]=std::pow(1.-u,1.16)*(.23+.77*decay)*s.strength*(.16+.84*open);
    }
    Noise random{s.seed};
    const double rotation=random()*tau;
    for(int i=0;i<count;i++){
        const double depth=ring?0.:1.-2.*i/count;
        const double angle=ring?i*tau/count:rotation+i*2.399963+random()*.104;
        const double speed=ring?.986+.028*random():.84+.21*random();
        const double velocity=s.radius*speed*std::sqrt(1.-depth*depth);
        const QPointF direction(velocity*std::cos(angle),velocity*std::sin(angle)*(ring?.79:1.));
        const double drag=(falls?1.21:1.77)*(.89+.26*random());
        const double duration=life*(.65+.44*random());
        const double power=.4+.83*random(), phase=random()*tau, freq=10+15*random();
        const double drift=random()*6-3;
        if(age>duration+.16)continue;
        const double fade=clamp((duration+.16-age)*1.5);
        const double flicker=.71+.29*std::sin(freq*age+phase);
        const double end=std::min(age,duration);
        const double trail=std::min(end*.98,(falls?1.26:.56)*(.86+.23*power));
        const auto at=[&](double t){
            const double d=1.05*(1.-std::exp(-drag*t));
            return origin+direction*(d/(1.+depth*.085*d))+QPointF(4*t+drift*t*t,gravity*t*t);
        };
        const auto tip=at(end);
        auto last=tip;
        for(int j=0;j<segments;j++){
            if(fade*flicker<.064+.21*j/segments || power<.55*j/segments)break;
            const auto pos=at(end-trail*(j+1)/segments);
            field.stroke(last,pos,shades[j],luminosity[j],palm?2.55:1.85);
            last=pos;
        }
        const double light=fade*flicker*power*s.strength*(.81+.42*treble)*(.23+.77*open);
        const double r=(falls?1.:1.25)*(.74+.52*decay)*(.68+.72*power);
        field.spark(tip,head,2.7*r,light);
        if(power>1.01)field.spark(tip,cream,5*r,.47*light);
        Noise dust{s.seed+unsigned(i)*9317u};
        const int sparks=palm?32:falls?9:3;
        for(int j=0;j<sparks;j++){
            const double u=dust(), spread=(palm?39:14)*u*open;
            const double x=(dust()-.5)*spread, y=u*u*(18+14*dust())+(dust()-.5)*spread;
            const double twinkle=sq(sq(.5+.5*std::sin(freq*age+dust()*tau)));
            const double brightness=light*(.13+(.65+.6*treble)*twinkle)*(1.-.67*u);
            if(brightness<.075)continue;
            const double size=.98+twinkle*1.8;
            field.spark(at(end-u*trail)+QPointF(x,y),twinkle>.31?cream:color,size,brightness);
        }
    }
    if(!ring && age<1.22){
        Noise heart{s.seed+61};

        for(int i=0;i<74;i++){
            const double radius=(1.-std::exp(-age*1.75))*s.radius*(.12+.36*heart());
            const QPointF ray(radius*std::cos(i*2.399),radius*std::sin(i*2.399));
            const auto hub=origin+QPointF(0,age*age*21.);
            field.stroke(hub+ray,hub+ray*.73,ice,(1.-age/1.22)*.72,1.75);
        }
    }
}

void aurora(QImage &veil,const NightShow &show) {
    const double time=show.sweep()*.19;
    const int w=veil.width(), h=veil.height();
    veil.fill(Qt::black);
    auto *pixels=reinterpret_cast<QRgb *>(veil.bits());
    // Precompute the vertical falloff for the three overlapping curtains.
    static const auto gradients=[]{
        std::array<std::array<QRgb,256>,3> colors;
        for(int j=0;j<3;++j)for(int i=0;i<256;i++){
            const double f=i/255.;
            const QRgb bright=dim(j==1?mint:aqua,208);
            const QRgb mid=dim(j==0?aqua:mint,79);
            const QRgb faint=dim(j==1?blue:violet,27);
            colors[j][i]=f<.07?tint(0,bright,f/.07):f<.27?tint(bright,mid,(f-.07)/.2):
                            f<.68?tint(mid,faint,(f-.27)/.41):tint(faint,0,(f-.68)/.32);
        }
        return colors;
    }();
    for(int row=0;row<3;row++){
        for(int x=0;x<w;++x) {
            const double u=1920.*x/w;
            const double wave=std::sin(u*.005+time+row*1.5);
            const double curl=std::sin(u*.011-time+.58*row+1.1*wave);
            const double base=287+90*row+122*wave+52*curl+13*std::sin(u*.021+time+curl*1.1);
            const double thread=.5+.26*std::cos(.091*u+time*1.67)+.21*std::sin(.037*u-time*2.);
            const double light=thread*(.51+.33*std::cos(.016*u+row+time));
            const int gain=int(256*(.053+(.18+.86*light)*(.53+.47*curl*curl)*(.73+.24*show.energy())));
            const double length=(.58+.36*light+.26*curl)*400*w/1920.;
            const double edge=base*w/1920., increment=255/length;
            for(int y=std::max(0,int(edge-length)+1);y<=int(edge)&&y<h;y++){
                const int idx=int((edge-y)*increment);
                addLight(pixels[y*w+x],dim(gradients[row][idx],gain));
            }
        }
    }
}
void lasers(QImage &frame,Place place,const NightShow &show) {
    LightField field(frame);
    const bool stage=place==festival;
    const double t=show.sweep()*.196, drive=show.intensity(), kick=show.bass();
    const double ratio=stage?1.:place==harbor?.75:.42;
    const double reach=stage?1150:place==lake?790:1040;
    constexpr int towerX[]={272,578,845}, towerY[]={739,724,731};
    for(int side:{-1,1}){
        for(int j=0;j<(stage?3:2);j++){
            const QPointF start(960+side*(stage?towerX[j]:354+370*j),stage?towerY[j]:horizon[place]-9);
            const double sweep=stage?.73-.29*j+.47*std::sin(t*4+.85*j)+.13*std::sin(t*7+j):
                                     .87+.19*std::sin(t*2+j)+.34*j;
            const double angle=-tau*.25-side*sweep;
            const QRgb rgb=j==0?(place==lake?mint:aqua):(stage && j==1?pink:blue);
            const double power=ratio*(.18+.53*drive+.29*kick)*(.36+.64*smooth(1.+std::cos(t*3-j)));
            const double spread=(stage?.23:.14)*(.82+.68*drive+.24*kick+.34*std::sin(t*4+j));
            field.beam(start,angle,reach,spread,rgb,.15*power);
            const int n=stage?12:7;
            for(int i=0;i<n;i++){
                const double f=double(i)/(n-1), theta=angle+side*spread*(f*2.-1.);
                const double light=(.43+.55*sq(.5+.5*std::sin(7*f-t*10)))*power;
                field.beam(start,theta,reach,.014,rgb,.088*light);
                field.beam(start,theta,reach,.00192,rgb,.96*light);
                if(i%3==0)field.beam(start,theta,reach*.89,.00082,ice,.46*light);
            }
            if(stage)field.beam(start,-tau*.25+side*(.4+.41*std::sin(t*3+j)),1010,.054,
                          tint(ice,rgb,.66),.18*power);
            QPainter p(&frame);
            p.scale(frame.width()/1920.,frame.width()/1920.);
            p.setCompositionMode(QPainter::CompositionMode_Plus);
            glow(p,start,92,rgb,power*.82);
            glow(p,start,17,ice,power*.96);
            glow(p,start,162,rgb,power*.58,.045);
        }
    }
}

void portal(QImage &frame,const NightShow &show) {
    const double t=show.sweep()*.196;
    const QRgb a=tint(pink,blue,.3+.29*std::cos(t*2)), b=tint(aqua,mint,.27+.24*std::sin(t*3));
    QPainter p(&frame);
    p.scale(frame.width()/1920.,frame.width()/1920.);
    p.setRenderHint(QPainter::Antialiasing);
    p.setCompositionMode(QPainter::CompositionMode_Plus);
    p.translate(960,610);
    glow(p,{},431,a,.26+.19*show.bass());
    p.setBrush(Qt::NoBrush);
    for(int i=0;i<84;++i) {
        const double u=tau*i/84;
        p.setPen(QPen(ink(i%3?a:cream,.59+.29*std::cos(8*u-t*9)),6.4,Qt::SolidLine,Qt::FlatCap));
        p.drawArc(QRectF(-274,-274,548,548),-i*5760/84,-41);
        if(i%4==0)glow(p,{274*std::cos(u),274*std::sin(u)},23,i%3?a:ice,.68);
    }
    p.setPen(QPen(ink(b,.85),2.6));
    p.drawEllipse(QPointF(),259,259);
    p.setPen(QPen(ink(blue,.84),4.8));
    p.drawEllipse(QPointF(),251,251);

    glow(p,{},95,a,.78);
    glow(p,{},28,ice,.53+.41*show.bass());
    p.translate(0,-610);
    for(int side:{-1,1}){
        for(int j=0;j<3;j++){
            const double base=359+j*230, top=566+j*48;
            for(int i=0;i<22;i++){
                const double f=i/21., x=side*(base+13+159*f), y=top+18-f*116;
                const double wave=std::sin(t*4-j*1.1+f*1.6);
                const double h=(846-y)*(.49+.29*wave+.18*show.bass());
                const auto rgb=tint(b,a,f*.7+j*.15);
                p.setPen(QPen(ink(rgb,.13+show.energy()*.12),2.2));
                p.drawLine(QPointF(x,y),QPointF(x,844));
                p.setPen(QPen(ink(rgb,.49+.37*show.treble()),4.3));
                p.drawLine(QPointF(x,840),QPointF(x,840-h));
                p.fillRect(QRectF(x-2,838-h,4,5),ink(cream,.85));
            }
            p.setPen(QPen(ink(aqua,.82),3.2));
            p.drawLine(QPointF(side*(base+7),top+1),QPointF(side*(base+189),top-129));
            p.setPen(QPen(ink(pink,.74),2.8));
            p.drawLine(QPointF(side*(base+198),top-121),QPointF(side*(base+198),840));
        }
    }
    p.end();
    LightField field(frame);
    // Rotating harmonics on each concentric wave give the stage depth.
    constexpr int steps=168;
    static const auto circle=[]{
        std::array<QPointF,steps> points;
        for(int i=0;i<steps;i++)points[i]={std::cos(i*tau/steps),std::sin(i*tau/steps)};
        return points;
    }();
    for(int j=0;j<21;j++){
        const double u=fract(j/21.+show.sweep()*.128), radius=19+216*u;
        const double turn=6*t-4.8*u, intensity=std::sin(u*tau*.5);
        const double pulse=.13*(.63+.37*show.bass())*intensity, swirl=.05*std::sin(u*tau);
        std::array<QPointF,steps+1> points;
        for(int n=0;n<steps;n++){
            const double angle=6.*tau*n/steps;
            const double r=radius*(1.+pulse*std::cos(2*angle+turn)+swirl*std::cos(angle-turn));
            points[n]=QPointF(960,610)+circle[n]*r;
        }
        points[steps]=points[0];
        const double gain=(.24+.6*std::sqrt(intensity))*(1.-.73*smooth((u-.89)/.11));
        const QRgb color=tint(b,a,.5+.5*std::sin(u*5+t*4));
        for(int i=0;i<steps;i++)field.stroke(points[i],points[i+1],color,gain,1.46+.61*std::sin(t*4+u*9));
    }
}

void fountains(QPainter &p,Place place,const NightShow &show) {
    Noise noise{751};
    const int n=place==festival?10:7;
    const QRgb color=place==lake?ice:gold;
    for(int i=0;i<n;i++){
        const double x=1920*(.097+.806*i/(n-1)), y=horizon[place]-(place==festival?26:5);
        const double f=fract(.25*(show.sweep()-.13*std::abs(i-(n-1)*.5)))*4;
        const double rise=smooth(f/.39)*(1.-smooth((f-.56)/2.09));
        const double power=(place==festival?.29:place==harbor?.13:.08)+
            .69*rise*show.energy()+.22*show.treble()+.1*show.bass();
        for(int j=0;j<58;j++){
            const double t=fract(show.time()*(1+int(noise()*3))*.25+noise());
            const double height=4*t*(1-t)*(.3+noise()*.8)*power*167;
            const double dx=(noise()-.5)*t*159*power;
            const double alpha=(1.-t)*(.51+.48*noise());
            p.setPen(QPen(ink(j%3?color:cream,alpha),1.17+noise()));
            p.drawLine(QPointF(x+dx,y-height),QPointF(x+dx*.97,y-height+(1.-2*t)*13*power));
        }
        glow(p,{x,y-10},84*power,color,.65);
        glow(p,{x,y},128,color,.36+.21*show.bass(),.044);
        glow(p,{x,y},12,cream,.92);
    }
}

void boats(QPainter &p,double time) {
    constexpr double xs[]={1421,306,1760}, ys[]={858,911,826}, sizes[]={.54,.85,.32};
    for(int i=0;i<3;i++){
        const double a=time*.196+i*1.4;
        p.save();
        p.translate(xs[i]+3.7*std::cos(a),ys[i]+1.2*std::sin(5*a));
        p.scale(sizes[i],.72);
        p.setPen(Qt::NoPen);
        p.setBrush(ink(0x030512));
        const QPointF hull[]={{-61,-9},{71,-9},{48,2},{-40,3}};
        p.drawConvexPolygon(hull,4);
        p.drawRect(-35,-19,76,10);
        p.drawRect(-15,-25,33,9);
        p.setCompositionMode(QPainter::CompositionMode_Plus);
        p.fillRect(QRectF(0,-36,1,12),ink(ice,.51));
        glow(p,{0,-36},6,0xff3049,.97);
        for(int j=0;j<9;j++)p.fillRect(QRectF(j*8-31,-16,3,2.4),ink(cream,.91));
        glow(p,{0,8},93,gold,.21,.17);
        for(int j=0;j<39;j++){
            p.fillRect(QRectF(-3+16*std::sin(j*2.8+3*a),1+j*1.67,7+6*std::sin(a+j),1.2),
                       ink(j%3?gold:cream,.32*(1.-j/39.)));
        }
        p.restore();
    }
}

// Reflect the actual sky, shoreline, lasers and bursts. Two moving noise
// fields stretch toward the viewer. Work below the waterline at reduced
// resolution, where the distortion naturally softens the reflected image.
void reflect(const QImage &scene,QImage &water,Place place,double time) {
    static const auto noise=[]{
        std::array<float,256*256> n;
        Noise value{6238};
        for(auto &sample:n)sample=float(value()-.5);
        return n;
    }();
    const auto at=[](int x,int y){return noise[(x&255)+((y&255)<<8)];};
    const auto ripple=[at](double x,double y){
        const int ix=int(x), iy=int(y);
        const double a=x-ix,b=y-iy;
        return (1.-b)*((1.-a)*at(ix,iy)+a*at(ix+1,iy))+b*((1.-a)*at(ix,iy+1)+a*at(ix+1,iy+1));
    };
    const int w=water.width(), h=water.height(), ground=scene.height()*horizon[place]/1080;
    const auto *sky=reinterpret_cast<const QRgb *>(scene.constBits());
    const int width=scene.width();
    const double t=time*.196, drift=2.3*std::sin(t), cross=3.3*std::cos(t*3);
    const double offset=2.3*std::cos(t), turn=4.1*std::sin(t*3);
    for(int y=0;y<h;y++){
        auto *line=reinterpret_cast<QRgb *>(water.scanLine(y));
        const double d=(y+.5)/h, widen=1./(2.3*(1.+3.8*d));
        const double v=345+263*std::log(1+2.7*d)+offset, u=302+d*221+turn;
        for(int x=0;x<w;x++) {
            const double ax=(x-w*.5)*widen+320;
            const double a=ripple(ax*.74+drift,v), b=ripple(268+1.84*ax-cross,u);
            const double grain=at(int(x*widen*4+181),y*9);
            const double wave=.91*a+.51*b+.22*grain;
            const int sy=std::clamp(int(ground*(1.-.95*d-(.012+.64*d)*wave)),0,ground-1);
            const int sx=std::clamp(int((x+(2+15*d)*(b+grain*.45))*width/w),0,width-1);
            const QRgb px=sky[sy*width+sx];
            const double light=(.78-.39*d)*(.84+.52*wave+.26*grain+.21*b);
            const double glint=16*sq(std::max(0.,b-a+grain*.2-.14));
            const int blueTint=place==lake?10:1;
            line[x]=qRgb(std::clamp(int(qRed(px)*light+glint+1),0,255),
                         std::clamp(int(qGreen(px)*light+1.5*glint+blueTint*.41+3),0,255),
                         std::clamp(int(qBlue(px)*(light+.05)+2.5*glint+blueTint*.66+8),0,255));
        }
    }
}

QImage scaled(const QString &path,QSize size) {
    QImage image(":/scenes/"+path);
    if(image.isNull())return {};
    return image.scaled(size,Qt::IgnoreAspectRatio,Qt::SmoothTransformation)
        .convertToFormat(QImage::Format_ARGB32_Premultiplied);
}
}

void NightLights::Frame::resize(QSize size) {
    const int w=size.width();
    image=QImage(size,QImage::Format_ARGB32_Premultiplied);
    ripples=QImage(w*2/5,size.height()/6,QImage::Format_RGB32);
    veil=QImage(w/2,w*3/16,QImage::Format_RGB32);
    bloom=QImage(w/8,size.height()/8,QImage::Format_RGB32);
}

NightLights::Scenery NightLights::load(Place place,QSize size) {
    const QString key=place==harbor?"harbor":place==lake?"lake":"festival";
    Scenery layers;
    layers.sky=scaled(key+"-sky.jpg",size);
    layers.land=scaled(key+"-land.png",size);
    if(place==festival)layers.crowd=scaled("festival-crowd.png",size);
    return layers;
}

void NightLights::prepare(QSize size) {
    if(size!=m_current.image.size()){
        m_scenes={};
        m_loading={};
        m_current.resize(size);
        m_outgoing={};
    }
    for(const auto place:{harbor,lake,festival}){
        if(!m_scenes[place].sky.isNull())continue;
        auto &pending=m_loading[place];
        if(pending.isValid() && pending.isFinished()){
            m_scenes[place]=pending.takeResult();
        }else if(place==m_show.place() || (m_show.blend()<1. && place==m_show.previous())){
            m_scenes[place]=load(place,size);
        }else if(m_show.automatic() && !pending.isValid() && m_show.time()>.7){
            // Decode ahead of a cut. Never retain the view in a worker or queue
            // up work during rapid scene changes, resizing or Reduce motion.
            QPromise<Scenery> promise;
            auto future=promise.future();
            if(QThreadPool::globalInstance()->tryStart([promise=std::move(promise),place,size]() mutable {
                promise.start();
                promise.addResult(load(place,size));
                promise.finish();
            }))pending=std::move(future);
        }
    }
}

void NightLights::render(Place place,Frame &target) const {
    auto &[image,ripples,bloom,veil]=target;
    const auto size=image.size();
    const auto &scene=m_scenes[place];
    const int h=horizon[place];
    const double scale=size.width()/1920.;
    {
        QPainter p(&image);
        p.setRenderHint(QPainter::Antialiasing);
        if(scene.sky.isNull())p.fillRect(image.rect(),Qt::black);
        else p.drawImage(0,0,scene.sky);
        p.scale(scale,scale);
        p.setCompositionMode(QPainter::CompositionMode_Plus);
        if(place==lake){
            aurora(veil,m_show);
            p.setRenderHint(QPainter::SmoothPixmapTransform);
            p.drawImage(QRectF(0,0,1920,720),veil);
        }
        for(const auto &s:m_show.shells()){
            const double age=m_show.time()-s.when;
            if(age<0)comet(p,s,age,h-5);
            else{
                const double flash=std::exp(-age*6.7);
                const QPointF center(s.x+age*7,s.y+age*age*15.);
                glow(p,center,s.radius*(1.7+.63*(1-flash)),inks[place][s.color],
                     s.strength*(.46*flash+.2*std::exp(-age*.57)));
                glow(p,center,s.radius*.64,cream,.51*flash);
                glow(p,center,44,cream,.82*flash);
            }
        }
    }
    {
        LightField field(image);
        for(const auto &s:m_show.shells())burst(field,s,m_show.time()-s.when,place,m_show.treble());
    }
    {
        QPainter p(&image);
        p.setRenderHint(QPainter::Antialiasing);
        p.setCompositionMode(QPainter::CompositionMode_SourceOver);
        p.drawImage(0,0,scene.land);
    }
    if(place==festival)portal(image,m_show);
    lasers(image,place,m_show);
    {
        QPainter p(&image);
        p.scale(scale,scale);
        p.setRenderHint(QPainter::Antialiasing);
        p.setCompositionMode(QPainter::CompositionMode_Plus);
        fountains(p,place,m_show);
        if(place==festival){
            for(int j=0;j<10;j++)glow(p,{120.+j*188,823},205,j%2?blue:pink,.25+.24*m_show.bass(),.42);
            p.resetTransform();
            p.setCompositionMode(QPainter::CompositionMode_SourceOver);
            p.drawImage(0,0,scene.crowd);
        }
    }
    if(place!=festival){
        reflect(image,ripples,place,m_show.time());
        QPainter p(&image);
        p.scale(scale,scale);
        p.setRenderHint(QPainter::SmoothPixmapTransform);
        p.drawImage(QRectF(0,h,1920,1080-h),ripples);
        if(place==harbor)boats(p,m_show.time());
    }
    {
        QPainter p(&bloom);
        p.setRenderHint(QPainter::SmoothPixmapTransform);
        p.drawImage(bloom.rect(),image);
    }
    QPainter p(&image);
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    p.setCompositionMode(QPainter::CompositionMode_Plus);
    p.setOpacity(.38);
    p.drawImage(image.rect(),bloom);
    p.setCompositionMode(QPainter::CompositionMode_SourceOver);
    p.setOpacity(1);
    QRadialGradient edge(size.width()*.5,size.height()*.46,size.width()*.6);
    edge.setColorAt(.34,ink(0x010109,0));
    edge.setColorAt(.74,ink(0x010109,.14));
    edge.setColorAt(1.,ink(0x010109,.54));
    p.fillRect(image.rect(),edge);
}

void NightLights::paint(QPainter &p,QSizeF viewport) {
    if(viewport.isEmpty())return;
    // Bucket the canvas resolution, so resizing or a HiDPI display cannot
    // trigger a decode per pixel of window movement or unbounded allocation.
    const double desired=std::max(viewport.width(),viewport.height()*16/9);
    const int w=desired<=960?960:desired<=1280?1280:desired<=1440?1440:1920;
    const QSize size(w,w*9/16);
    prepare(size);
    p.save();
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    const double zoom=1.+.014*(1.-std::cos(m_show.time()*.18));
    QSizeF fit=QSizeF(size).scaled(viewport,Qt::KeepAspectRatioByExpanding);
    // Preserve the bridge, stage and lower reflections on ultra-wide screens.
    fit.setHeight(std::min(fit.height(),viewport.height()*1.12));
    QRectF area(QPointF(),fit*zoom);
    area.moveCenter(QPointF(viewport.width()*.5,viewport.height()*.5));
    if(m_show.blend()<1.){
        // The two halves of a dissolve have independent raster surfaces.
        // Synchronize both before the next tick can change the show state.
        if(m_outgoing.image.size()!=size)m_outgoing.resize(size);
        QSemaphore done;
        const bool parallel=QThreadPool::globalInstance()->tryStart([this,&done]{
            render(m_show.previous(),m_outgoing);
            done.release();
        });
        render(m_show.place(),m_current);
        if(parallel)done.acquire();
        else render(m_show.previous(),m_outgoing);
        p.drawImage(area,m_outgoing.image);
        p.setOpacity(m_show.blend());
    }else{
        render(m_show.place(),m_current);
    }
    p.drawImage(area,m_current.image);
    p.restore();
}
