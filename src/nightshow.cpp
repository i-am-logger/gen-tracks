#include "nightlights.h"
#include <algorithm>
#include <cmath>

namespace {
double clamp(double value) { return std::clamp(value,0.,1.); }
double band(const QVariantList &bins,int first,int last) {
    double peak=0, sum=0;
    for(int i=first;i<=last;++i){
        const double v=bins.value(i).toDouble();
        peak=std::max(peak,v);
        sum+=v;
    }
    // The analyzer is logarithmic. Keep narrow kick transients while
    // discounting nearly inaudible energy at the bottom of its range.
    return clamp((.78*peak+.22*sum/(last-first+1)-.16)/.78);
}
}

bool NightLights::supports(QStringView id) {
    return id==u"nightlights" || id==u"harbor" || id==u"lake" || id==u"festival";
}

NightShow::NightShow(QStringView id)
    :m_auto(id==u"nightlights"),m_place(id==u"lake"?Lake:id==u"festival"?Festival:Harbor),
     m_previous(m_place) {
    // A composed still for idle previews and Reduce motion. It becomes
    // the opening salvo when playback begins, with no separate demo clock.
    m_shells.reserve(16);
    launch(-1.32,960,253,245,Willow,0);
    launch(-.89,503,339,134,Peony,1);
    launch(-.87,1394,307,139,Peony,1);
    launch(.38,325,232,132,Ring,2);
}

double NightShow::blend() const {
    return m_fade*m_fade*(3.-2.*m_fade);
}

void NightShow::change(Place next) {
    m_previous=m_place;
    m_place=next;
    m_fade=m_sinceChange=0;
}

void NightShow::launch(double delay,double x,double y,double radius,Pattern pattern,int color) {
    m_seed=m_seed*1664525u+1013904223u;
    m_shells.push_back({m_time+delay,x,y,radius,.64+.4*m_energy,pattern,m_seed,color});
}

void NightShow::fire(bool drop,bool beat) {
    // A bass accent opens a shell immediately. Time the answering comets
    // to the recent pulse, allowing for tracks with no regular kick.
    const unsigned cue=m_sequence++;
    const double jitter=std::sin(cue*12.732+1.95);
    const double x=cue%2?1410.+jitter*237.:510.+jitter*237.;
    const double y=294.+std::cos(cue*2.389)*77.;
    const auto pattern=Pattern((cue+cue/3)%4);
    const double size=108.+61.*m_energy+19.*jitter;
    if(drop || (cue%6==3 && m_energy>.52)){
        launch(0,960+jitter*62.,244,215+32*m_energy,Willow,0);
        const double echo=std::clamp(2*m_beatPeriod,.57,1.06);
        launch(echo,412,293,151,Peony,1);
        launch(echo,1508,293,151,Peony,1);
    }else if(cue%5==2){
        launch(beat?0:.89,960+jitter*128.,287,193,Peony,2);
        launch(beat?.06:.95,960+jitter*128.,287,246,Ring,0);
    }else{
        launch(beat?0:.94,x,y,size,pattern,cue%4);
        if(m_intensity>.62 && cue%3==0)
            launch(std::clamp(2*m_beatPeriod,.61,1.09),1920.-x,y+26,size*.97,pattern,cue%4);
    }
    m_lastVolley=m_time;
}

void NightShow::step(double seconds,const QVariantList &bands) {
    // Never catch up a long pause with a burst of queued flashes.
    const double dt=std::clamp(seconds,0.,.1);
    if(dt<=0)return;
    m_time+=dt;
    m_fade=std::min(1.,m_fade+dt/1.75);
    m_shells.erase(std::remove_if(m_shells.begin(),m_shells.end(),
        [this](const Shell &s){return m_time-s.when>4.7;}),m_shells.end());
    const double low=band(bands,0,2), mid=band(bands,3,6), high=band(bands,7,9);
    const double level=.46*low+.34*mid+.2*high;
    const bool active=std::max({low,mid,high})>.115;
    auto follow=[dt](double old,double target,double attack,double release){
        return old+(target-old)*(1.-std::exp(-dt/(target>old?attack:release)));
    };
    const double interval=m_time-m_lastBeat;
    const double attack=low-m_lastLow;
    const bool beat=low>.26 && attack>.054 && low>m_floor+.035 && interval>.23;
    const bool drop=beat && low>.65 && m_dip>.64 && m_energy<level*.86;
    if(beat){
        if(interval>.31 && interval<.86)
            m_beatPeriod=.64*m_beatPeriod+.36*interval;
        m_lastBeat=m_time;
    }
    m_lastLow=low;
    m_floor=follow(m_floor,low,.74,.37);
    m_bass=follow(m_bass,low*.69,.056,.16);
    if(beat)m_bass=clamp(m_bass+.32+attack*1.5);
    m_air=follow(m_air,high,.036,.15);
    m_energy=follow(m_energy,active?level:0.,.24,.52);
    m_rise=follow(m_rise,m_energy,3.3,1.7);
    const double drive=clamp(.74*m_energy+.35*m_bass+.22*m_air+1.6*std::max(0.,m_energy-m_rise));
    m_intensity=follow(m_intensity,active?drive:0.,.45,.86);
    m_sweep+=dt*(.51+.63*m_energy+.37*m_bass);
    m_dip=low<.36?m_dip+dt:0;
    m_quiet=m_energy<.37?m_quiet+dt:0;
    if(!active)return;

    // Reserve long enough shots for an uninterrupted set. Musical cues
    // can take the next cut early. Even a steady mix visits every scene.
    m_sinceChange+=dt;
    if(m_auto && m_sinceChange>12.){
        if(drop && m_place!=Festival)change(Festival);
        else if(m_quiet>2.5 && m_quiet<m_sinceChange && m_place!=Lake)change(Lake);
        else if((m_sinceChange>31. && beat) || m_sinceChange>40.)
            change(m_place==Harbor?Lake:m_place==Lake?Festival:Harbor);
    }
    const double gap=m_time-m_lastVolley;
    if((beat && gap>(drop?.65:1.72-.84*m_intensity)) ||
       (gap>3.25-.88*m_energy && std::max(low,mid)>.2))
        fire(drop,beat);
}
