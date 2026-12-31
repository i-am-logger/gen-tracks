#include "partyart.h"
#include "spectrum.h"
#include <QPainter>
#include <QPainterPath>
#include <algorithm>
#include <cmath>

namespace {
constexpr double tau=6.283185307179586;
double noise(double n) {
    const double a=std::sin(n*121.712+97.54)*1456.217;
    return a-std::floor(a);
}

QColor alpha(QColor color,double opacity) {
    color.setAlphaF(qBound(0.,opacity,1.));
    return color;
}

void glow(QPainter &p,QPointF center,double radius,QColor color,double opacity) {
    QRadialGradient g(center,radius);
    g.setColorAt(0,alpha(color,opacity));
    g.setColorAt(.43,alpha(color,opacity*.46));
    g.setColorAt(1,alpha(color,0));
    p.setPen(Qt::NoPen);
    p.setBrush(g);
    p.drawEllipse(center,radius,radius);
}

void stars(QPainter &p,double w,double h,int count,double time) {
    p.setPen(Qt::NoPen);
    for (int i=0;i<count;++i) {
        const double phase=noise(i+115)*tau;
        const double x=noise(i+90)*w+std::cos(phase+time*.14)*7;
        const double y=noise(i+361)*h+std::sin(phase+time*.12)*10;
        const double r=.37+noise(i+53)*.95;
        p.setBrush(alpha(QColor(209,225,255),.36+.22*std::cos(time*.69+phase)));
        p.drawEllipse(QPointF(x,y),r,r);
    }
}
}

PartyArt::PartyArt(QQuickItem *host,Spectrum *analyzer)
    :QQuickPaintedItem(host),m_analyzer(analyzer) {
    setOpaquePainting(true);
    setTransformOrigin(TopLeft);
    connect(host,&QQuickItem::widthChanged,this,&PartyArt::resizeSurface);
    connect(host,&QQuickItem::heightChanged,this,&PartyArt::resizeSurface);
    resizeSurface();
}

void PartyArt::resizeSurface() {
    const auto size=parentItem()->size();
    const double ratio=std::max({1.,size.width()/(m_night?1920.:1440.),size.height()/(m_night?1080.:960.)});
    setSize(size/ratio);
    setScale(ratio);
    prepareBackdrop();
}

// On a software scene graph use a frame from the actual GPU scene, cropped
// only on resize. Moving lights, spray and reflections are painted live.
void PartyArt::prepareBackdrop() {
    m_backdrop={};
    if (width()<1 || height()<1 || (m_effect!="eclipse" && m_effect!="opal" &&
        m_effect!="warp" && m_effect!="aurora")) return;
    QImage frame(":/scenes/"+m_effect+".jpg");
    if (frame.isNull()) return;
    m_scale=std::max(width()/frame.width(),height()/frame.height());
    const QSize source=frame.size();
    const auto area=QSizeF(width()/m_scale,height()/m_scale).toSize();
    const QRect crop(QPoint((source.width()-area.width())/2,(source.height()-area.height())/2),area);
    m_backdrop=frame.copy(crop).scaled(size().toSize(),Qt::IgnoreAspectRatio,Qt::SmoothTransformation);
    m_scale*=source.height();
}

void PartyArt::advance(const QString &effect,double delta,bool live) {
    if(effect!=m_effect) {
        m_effect=effect;
        m_pending=0;
        m_night=NightLights::supports(effect)?std::make_unique<NightLights>(effect):nullptr;
        resizeSurface();
    }
    if (!live) {
        m_bars.fill(0.);
        m_pending=m_bass=0.;
    } else if (delta>0) {
        m_pending+=std::min(delta,.1);
        if (m_pending<1./31.) return;
        if(m_night) {
            m_night->advance(m_pending,m_analyzer->recentBands());
            m_pending=0;
            update();
            return;
        }
        const auto samples=m_analyzer->levels();
        double bass=0;
        for (int i=0;i<int(m_bars.size());++i) {
            const double v=samples.value(i).toDouble();
            // Keep quiet passages visible, with a slower release than attack.
            const double target=std::pow(v,1.32);
            const double smooth=1.-std::exp(-m_pending*(target>m_bars[i]?21.:5.8));
            m_bars[i]+=(target-m_bars[i])*smooth;
            if (i<11) bass+=m_bars[i]/11.;
        }
        m_bass=bass;
        m_time+=m_pending*(1.+m_bass*.7);
        m_pending=0;
    }
    update();
}

double PartyArt::level(double x) const {
    const double position=qBound(0.,x,1.)*39;
    const int before=int(position);
    return m_bars[before]+(m_bars[std::min(before+1,39)]-m_bars[before])*(position-before);
}

void PartyArt::paint(QPainter *p) {
    const double w=width(),h=height();
    if (w<1 || h<1) return;
    if(m_night){
        m_night->paint(*p,size());
        return;
    }
    p->setRenderHint(QPainter::Antialiasing);
    if (!m_backdrop.isNull()) {
        p->drawImage(QRectF(0,0,w,h),m_backdrop);
        accents(*p,w,h);
        return;
    }
    p->fillRect(QRectF(0,0,w,h),QColor("#070819"));
    if (m_effect=="silk") silk(*p,w,h);
    else if (m_effect=="prism") prism(*p,w,h);
    else if (m_effect=="terrain") terrain(*p,w,h);
    else halo(*p,w,h);
}

void PartyArt::accents(QPainter &p,double w,double h) const {
    p.save();
    p.translate(w*.5,h*.5);
    p.scale(m_scale*.5,-m_scale*.5);
    p.setCompositionMode(QPainter::CompositionMode_Screen);
    p.setPen(Qt::NoPen);
    const auto air=(level(.75)+level(.85)+level(.95))/3.;
    if (m_effect=="eclipse") {
        p.translate(0,.036);
        p.rotate(10.31);
        const QColor amber("#ff9b3d"),white("#fff2ce");
        for (int i=0;i<265;++i) {
            const double radius=.52+1.74*noise(i+119);
            const double phase=noise(i+83)*tau+m_time*.61/std::pow(radius,1.5);
            const double x=radius*std::cos(phase),z=std::sin(phase);
            const double y=-z*radius*.118+(noise(i+7)-.5)*(.26+.09*level(i/265.));
            if (z<0 && std::hypot(x,y)<.43) continue;
            const double power=noise(i+43)*(.68+.25*std::cos(2*phase)+.49*air);
            p.setBrush(alpha(white,power));
            p.drawEllipse(QPointF(x,y),.002+.012*power,.001+.003*power);
        }
        for (int i=0;i<4;++i) {
            const double phase=m_time*.33+tau*i*.25;
            glow(p,QPointF(.423*std::cos(phase),.423*std::sin(phase)),.091+.12*level(i*.25),
                 amber,.23+.35*m_bass);
        }
        glow(p,QPointF(-.56,-.11),.42,amber,.1+.39*m_bass);
    } else if (m_effect=="opal") {
        for (int i=0;i<16;++i) {
            const double phase=tau*noise(i+52)+m_time*(.071+.06*noise(i+147));
            const double radius=.79+.57*noise(i+6)+.13*level(i/16.);
            const QPointF pos(radius*std::cos(phase),radius*.73*std::sin(phase));
            const double size=.012+.039*noise(i+13);
            const QColor tint=QColor::fromHsvF(.53+.4*noise(i+78),.64,1.);
            QRadialGradient bubble(pos,size);
            bubble.setColorAt(0,alpha(tint,.03));
            bubble.setColorAt(.73,alpha(tint,.25));
            bubble.setColorAt(.96,alpha(tint,.92));
            bubble.setColorAt(1.,alpha(tint,0));
            p.setBrush(bubble);
            p.drawEllipse(pos,size,size);
            glow(p,pos+QPointF(-.39,.54)*size,.49*size,Qt::white,.83+.17*air);
        }
        const double drift=std::cos(.62*m_time);
        glow(p,QPointF(.59*drift,.34),.33,QColor("#68ddff"),.15+.27*m_bass);
        glow(p,QPointF(-.57*drift,-.4),.32,QColor("#ef83ff"),.1+.28*air);
    } else if (m_effect=="warp") {
        p.translate(0,.12);
        p.rotate(-3.66);
        for (int i=0;i<170;++i) {
            const double t=std::fmod(noise(i+42)+m_time*(.22+.43*noise(i+17)),1.);
            const double phase=noise(i+785)*tau;
            const double radius=.09+2.2*t*t;
            const double length=radius*(.046+.19*level(i/170.));
            const QPointF dir(std::cos(phase),std::sin(phase));
            const QColor color=dir.x()<0?QColor("#86ebff"):QColor("#ff79cb");
            const double power=std::sin(t*3.14159);
            p.setPen(QPen(alpha(color,.23*power),.013*radius));
            p.drawLine(dir*radius,dir*(radius+length));
            p.setPen(QPen(alpha(color.lighter(143),.81*power),.004*radius));
            p.drawLine(dir*radius,dir*(radius+length));
        }
        glow(p,QPointF(),.24+.44*m_bass,QColor("#8ddcff"),.41+.49*air);
    } else {
        for (int i=0;i<172;++i) {
            const double x=3.6*(noise(i+9)-.5);
            double t=m_time*.48+tau*noise(i+852);
            const double y=.13+.89*noise(i+178);
            const double light=std::pow(.5+.5*std::sin(t*1.93),4.);
            glow(p,QPointF(x,y),.003+.012*light,Qt::white,light*(.64+.6*air));
            const double sy=.25+.73*noise(i+81);
            const auto tint=x>.73&&x<1.03?QColor("#ecf6ff"):QColor("#61ffd7");
            p.setBrush(alpha(tint,light*(.16+.25*air)));
            p.drawEllipse(QPointF(x+.031*std::sin(t),-sy+.008*std::cos(t)),.029*sy,.003*sy);
        }
        for (int i=0;i<6;++i) {
            const double x=-1.34+.52*i+.16*std::sin(m_time*.3+i);
            const double y=.31+.109*std::sin(2.65*x-m_time*.47);
            glow(p,QPointF(x,y),.36+.18*m_bass,QColor("#36ffbb"),.16+.25*level(i/6.));
            glow(p,QPointF(x,-y-.44),.36,QColor("#02e8c0"),.06+.14*level(i/6.));
        }
    }
    p.restore();
}

void PartyArt::halo(QPainter &p,double w,double h) const {
    const double d=std::min(w,h);
    const QPointF center(w*.5,h*.445);
    glow(p,center+QPointF(-.20*d,.07*d),d*.71,QColor("#084cc3"),.54);
    glow(p,center+QPointF(.21*d,-.06*d),d*.66,QColor("#7620d9"),.53);
    stars(p,w,h,420,m_time);
    p.translate(center);
    QConicalGradient sheen(QPointF(),m_time*7);
    sheen.setColorAt(0,QColor("#67fff3"));
    sheen.setColorAt(.24,QColor("#6fbaff"));
    sheen.setColorAt(.51,QColor("#d09dff"));
    sheen.setColorAt(.68,QColor("#ff64c3"));
    sheen.setColorAt(.85,QColor("#7e92ff"));
    sheen.setColorAt(1,QColor("#67fff3"));
    for (int i=0;i<3;++i) {
        const double r=d*(.238+i*.059+m_bass*.01);
        p.setPen(QPen(QColor(128,189,255,35),1));
        p.setBrush(Qt::NoBrush);
        p.drawEllipse(QPointF(),r,r);
    }
    for (int j=0;j<16;++j) {
        QPolygonF line;
        const double phase=tau*j/16;
        for (int i=0;i<=240;++i) {
            const double a=tau*i/240.;
            const double x=.5+.5*std::cos(a+m_time*.22);
            const double r=d*(.26+.018*std::cos(phase+a*4-m_time*.43)
                +.027*std::sin(a*3+phase*.5+m_time*.65)+level(x)*.075);
            line<<QPointF(std::cos(a)*r,std::sin(a)*r);
        }
        p.setBrush(Qt::NoBrush);
        p.setOpacity(.15);
        p.setPen(QPen(sheen,1));
        p.drawPolyline(line);
    }
    p.setOpacity(1);
    for (int i=0;i<192;++i) {
        const double t=i/192.;
        const double a=tau*t;
        const auto unit=QPointF(std::sin(a),-std::cos(a));
        const double freq=std::abs(t*2-1.);
        const double bar=level(freq);
        const double start=d*.187;
        const double end=d*(.201+.122*bar+.008*(1+std::cos(a*6-m_time*1.3)));
        p.setPen(QPen(sheen,std::max(1.4,d*.0035),Qt::SolidLine,Qt::RoundCap));
        p.drawLine(unit*start,unit*end);
        const double orbit=d*(.31+.19*noise(20+i)+.046*bar);
        const double r=.8+1.6*noise(i+63);
        p.setPen(Qt::NoPen);
        p.setBrush(sheen);
        p.setOpacity(.23+.61*bar);
        p.drawEllipse(QPointF(std::sin(a+m_time*.067)*orbit,-std::cos(a+m_time*.067)*orbit),r,r);
        p.setOpacity(1);
    }
    p.setBrush(QColor("#08091d"));p.setPen(QPen(sheen,1.6));
    p.drawEllipse(QPointF(),d*.174,d*.174);
}

void PartyArt::silk(QPainter &p,double w,double h) const {
    const double t=m_time*.46;
    glow(p,{w*(.32+.13*std::sin(t)),h*.39},h*.68,QColor("#082778"),.72);
    glow(p,{w*.73,h*.54},h*.58,QColor("#7f1047"),.46);
    stars(p,w,h,147,t);
    p.setBrush(Qt::NoBrush);
    p.setCompositionMode(QPainter::CompositionMode_Plus);
    for (int j=0;j<3;++j) {
        QLinearGradient g(0,0,w,0);
        g.setColorAt(0,QColor("#205ccf"));
        g.setColorAt(.27,j==1?QColor("#16eaff"):QColor("#437aec"));
        g.setColorAt(.50,j==2?QColor("#af76ff"):QColor("#7259ee"));
        g.setColorAt(.74,j==0?QColor("#ff6076"):QColor("#da3f99"));
        g.setColorAt(1,QColor("#ffaf65"));
        const int n=38;
        for (int i=0;i<n;i++) {
            const double f=double(i)/(n-1)-.5;
            QPainterPath line;
            const double phase=t*(j==1?-.85:1.)+j*2.23;
            auto point=[&](double x) {
                const double fine=.022*std::cos(27*x+phase*.76+2*f);
                const double wave=.115*std::sin(7.2*x+phase+1.3*f)+.089*std::cos(13.5*x-1.2*phase-f);
                const double spread=(.058+.17*level(x))*std::sin(8.7*x+t+f*2.4);
                return QPointF(w*x,h*(.45+(wave+fine+spread*f*1.64)*(1.+.42*m_bass)+f*.07));
            };
            // Quadratic segments keep a fine luminous edge at low CPU cost.
            constexpr int segments=80;
            line.moveTo(point(-1./segments));
            for (int n=0;n<=segments;++n) {
                const auto a=point(double(n)/segments), b=point(double(n+1)/segments);
                line.quadTo(a,(a+b)*.5);
            }
            p.setOpacity(.045+.24*std::pow(std::abs(f*2.),5.));
            p.setPen(QPen(g,i==0||i==n-1?2.2:1));
            p.drawPath(line);
        }
    }
    p.setOpacity(1);
    p.setCompositionMode(QPainter::CompositionMode_SourceOver);
}

void PartyArt::prism(QPainter &p,double w,double h) const {
    const double y=h*.60;
    const double step=w*.89/80;
    QLinearGradient g(0,0,w,0);
    g.setColorAt(0,QColor("#2af0ff"));
    g.setColorAt(.24,QColor("#747aff"));
    g.setColorAt(.49,QColor("#df67ff"));
    g.setColorAt(.75,QColor("#ff5085"));
    g.setColorAt(1,QColor("#ffcf7e"));
    glow(p,{w*.24,y},w*.40,QColor("#3914c8"),.55);
    glow(p,{w*.75,y},w*.38,QColor("#b70e56"),.45);
    stars(p,w,y,140,m_time*.8);
    p.setPen(QPen(QColor(174,162,255,35),1));
    for (int i=0;i<10;++i) {
        const double row=y+h*.48*std::pow(i*.11,2);
        p.drawLine(QPointF(0,row),QPointF(w,row));
    }
    for(int i=-18;i<=18;++i)
        p.drawLine(QPointF(w*.5+i*step*2.8,y),QPointF(w*.5+i*step*7,h));
    p.setBrush(g);
    p.setPen(Qt::NoPen);
    for (int i=0;i<80;++i) {
        const double t=double(i)/79;
        const double x=w*.055+step*i;
        const double amplitude=level(t);
        const double z=h*(.033+.024*std::cos(7.*t+.83*m_time)+.026*std::cos(14*t-.4*m_time)
                          +.017*std::sin(t*46+m_time)+amplitude*.42);
        const double bar=std::max(z,h*.016);
        const double r=step*.20;
        p.setOpacity(.22);
        p.drawRoundedRect(QRectF(x-step*.14,y-bar,step*1.04,bar),r,r);
        p.setOpacity(1.);
        p.drawRoundedRect(QRectF(x,y-bar,step*.74,bar),r,r);
        p.setOpacity(.55);
        p.drawRoundedRect(QRectF(x,y-bar-step*.48,step*.74,step*.15),r,r);
        p.setOpacity(.33);
        p.drawRoundedRect(QRectF(x,y+step*.4,step*.74,bar*.85),r,r);
    }
    p.setOpacity(1.);
    p.setPen(QPen(QColor(8,6,29,116),1));
    for (int i=-52;i<50;++i)
        p.drawLine(QPointF(0,y+h*.0096*i),QPointF(w,y+h*.0096*i));
    p.fillRect(QRectF(0,y,w,1.5),g);
    QLinearGradient shade(0,y,0,h);
    shade.setColorAt(0,QColor(5,5,22,40));
    shade.setColorAt(.67,QColor(5,5,22,219));
    shade.setColorAt(1,QColor("#060616"));
    p.fillRect(QRectF(0,y,w,h-y),shade);
}

void PartyArt::terrain(QPainter &p,double w,double h) const {
    const double horizon=h*.525;
    QLinearGradient sky(0,0,0,horizon);
    sky.setColorAt(0,QColor("#0c0825"));
    sky.setColorAt(.52,QColor("#391257"));
    sky.setColorAt(1,QColor("#c93581"));
    p.fillRect(QRectF(0,0,w,horizon),sky);
    stars(p,w,horizon,360,m_time);
    const double r=std::min(w,h)*(.179+.018*m_bass);
    const QPointF sun(w*.5,horizon-.78*r);
    glow(p,sun,r*2.3,QColor("#ff4a66"),.62);
    QLinearGradient warmth(0,sun.y()-r,0,sun.y()+r);
    warmth.setColorAt(0,QColor("#fff087"));
    warmth.setColorAt(.53,QColor("#ff7955"));
    warmth.setColorAt(1,QColor("#ff2178"));
    QPainterPath solar;
    solar.addEllipse(sun,r,r);
    p.save();
    p.setClipPath(solar);
    p.fillRect(QRectF(sun.x()-r,sun.y()-r,r*2,r*.87),warmth);
    for (int i=0;i<12;++i)
        p.fillRect(QRectF(sun.x()-r,sun.y()+r*(i*.096-.116),r*2,r*(.083-i*.004)),warmth);
    p.restore();
    p.fillRect(QRectF(0,horizon,w,h-horizon),QColor("#090822"));
    const double clock=m_time*2.6;
    constexpr int across=66,depth=29;
    std::array<QPointF,across+1> last{};
    for (int row=0;row<=depth;++row) {
        const double z=(row+std::fmod(clock,1.))/depth;
        const double near=z*z;
        const double distance=clock-row;
        QPolygonF path;
        for(int x=0;x<=across;++x) {
            const double a=2.*x/across-1.;
            const double l=std::abs(a);
            const double ridges=(.5+.5*std::sin(a*15+distance*.43))*.3+
                                (.5+.5*std::sin(a*28-distance*.14))*.33+
                                (.5+.5*std::cos(a*41+distance*.56))*.15;
            const double mountain=std::clamp((l-.107)*6.,0.,1.)*(1.-near)*
                (.062+ridges*.26+level((a+1.)*.5)*.101);
            const double y=horizon+h*(near*.74-mountain);
            path<<QPointF(w*(.5+a*(.56+near*.84)),y);
        }
        QPainterPath ground;
        ground.addPolygon(path);
        ground.lineTo(path.last().x(),h*1.36);ground.lineTo(path.first().x(),h*1.36);
        ground.closeSubpath();
        const QColor ink=QColor::fromRgbF(.068-.045*z,.026+.018*z,.163-.043*z);
        p.fillPath(ground,ink);
        const auto tint=QColor::fromRgbF(.94-.67*z,.18+.28*z,.81+.16*z,.48+.21*z);
        p.setPen(QPen(tint,1.2));
        p.drawPolyline(path);
        if (row) {
            p.setPen(QPen(alpha(tint,.40),.93));
            for(int x=0;x<=across;x++)
                p.drawLine(last[x],path[x]);
        }
        for(int x=0;x<=across;x++) last[x]=path[x];
    }
}
