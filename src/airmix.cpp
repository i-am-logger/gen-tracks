#include "airmix.h"

#include <algorithm>
#include <cmath>

namespace {
constexpr double ceiling=0.8912509381337456; // −1 dBFS sample peak
constexpr int silenceBlocks=600;

double clean(float x) {
    return std::isfinite(x) && std::abs(x)<=1.e10f?x:0.;
}

double amplitude(double db) {
    return std::pow(10.,db/20.);
}

double ramp(double previous,double target,int frame) {
    return previous<0?target:previous+(target-previous)*(frame+1)/AirMix::frames;
}
}

double AirSettings::gainUnderSpeech(double depth){
    return depth>=silentDepth?0.:amplitude(-std::max(0.,depth));
}

AirMix::AirMix(double adjustment):m_adjustment(adjustment) {}

double AirMix::Weight::apply(double x) {
    // ITU-R BS.1770, Annex 1, Tables 1 and 2. K-weight each channel
    // independently, then sum their powers (a mono fold would cancel sides).
    const double y=1.53512485958697*x-2.69169618940638*x1+1.19839281085285*x2
        +1.69065929318241*y1-.73248077421585*y2;
    const double z=y-2*y1+y2+1.99004745483398*z1-.99007225036621*z2;
    x2=x1;x1=x;
    y2=y1;y1=std::abs(y)<1.e-24?0:y;
    z2=z1;z1=std::abs(z)<1.e-24?0:z;
    return z1;
}

void AirMix::measure(const float *stereo,bool enabled) {
    if(!enabled) {
        if(m_count) {
            m_count=m_index=0;
            m_weight={};
        }
        m_adjustment=0;
        return;
    }
    double power=0;
    for(int i=0;i<frames*2;++i) {
        const double sample=m_weight[i%2].apply(stereo[i]);
        power+=sample*sample;
    }
    m_energy[m_index]=power/frames;
    const int size=int(m_energy.size());
    m_index=(m_index+1)%size;
    m_count=std::min(size,m_count+1);
    if(m_count<40)return;

    // Follow three seconds of program loudness. A 400 ms window catches
    // louder entrances sooner. Don't chase fades or raise the noise floor.
    double sum=0,recent=0;
    for(int i=0;i<m_count;++i) {
        sum+=m_energy[(m_index+size-1-i)%size];
        if(i==39)recent=sum/40;
    }
    if(recent<1.e-5)return;
    const double loudness=-.691+10*std::log10(std::max(sum/m_count,recent*.5));
    const double desired=std::clamp(-16.-loudness,-12.,12.);
    m_adjustment+=std::clamp(desired-m_adjustment,-.25,.04);
}

void AirMix::limit(float *stereo,double gain) {
    // Delay one 5 ms half-block. At either end of the delayed block the
    // gain is safe for BOTH adjacent blocks. Linear interpolation therefore
    // catches even a single-sample transient without hard clipping or a
    // shift in the stereo image.
    double peak=0;
    for(int i=0;i<frames;i+=2) {
        const double scale=m_gain+(gain-m_gain)*(i+2)/frames;
        for(int c=0;c<2;++c) {
            stereo[i+c]=float(stereo[i+c]*scale);
            peak=std::max(peak,std::abs(double(stereo[i+c])));
        }
    }
    m_gain=gain;
    const double next=peak>ceiling?ceiling/peak:1.;
    const double guard=std::min({m_ceiling,next,m_guard+(1.-m_guard)/30});
    m_meter.overloaded|=peak>=1;
    const double reduction=-20*std::log10(std::min(m_guard,guard));
    m_meter.reduction=std::max(m_meter.reduction,reduction);
    for(int i=0;i<frames;i+=2) {
        const double scale=m_guard+(guard-m_guard)*(i+2)/frames;
        for(int c=0;c<2;++c) {
            const auto out=float(m_delay[i+c]*scale);
            m_delay[i+c]=stereo[i+c];
            stereo[i+c]=out;
        }
    }
    m_guard=guard;
    m_ceiling=next;
}

void AirMix::combine(float *stereo,const AirSettings &s,const float *mic,const float *desktop,
                     const float *voice,const float *cue,const float *video) {
    const double voiceGain=mic?amplitude(s.micGain):0;
    // Use a short RMS gate after microphone trim. A single impulse should
    // not duck a song. Hysteresis and a hold bridge pauses between words.
    if(mic && s.autoDuck) {
        double power=0;
        for(int i=0;i<frames*2;++i) {
            const double x=clean(mic[i])*voiceGain;
            power+=x*x;
        }
        const double level=amplitude(s.threshold-(m_hold?5:0));
        if(power/(2*frames)>=level*level) {
            if(++m_attack>=2 || m_hold) {
                m_hold=35;
                m_attack=0;
            }
        }else{
            m_attack=0;
            if(m_hold)--m_hold;
        }
    }else m_attack=m_hold=0;

    // A pad, a manual press and the mic share one envelope. A brief hold
    // bridges decoder jitter. Retain the old range while turning down the
    // depth so dragging all the way to zero can never leave a stuck cut.
    if(voice)m_voiceHold=6;
    else if(m_voiceHold)--m_voiceHold;
    const double target=s.lowerMusic || m_hold || m_voiceHold?s.duckAmount:0.;
    m_depth=std::max(m_depth,target);
    const double step=std::max(.5,m_depth)*10;
    m_ducking+=std::clamp(target-m_ducking,-step/std::max(10,s.release),step/std::max(10,s.attack));
    if(std::abs(m_ducking-target)<1.e-8)m_depth=m_ducking=target;
    const double dropGain=amplitude(s.voiceGain);
    const double underSpeech=AirSettings::gainUnderSpeech(m_ducking);
    const double baseline=s.musicMuted?0:amplitude(s.musicGain+m_adjustment);
    const double musicGain=baseline*underSpeech;
    const double appBase=desktop?amplitude(s.desktopGain):0;
    const double appGain=s.duckDesktop?appBase*underSpeech:appBase;
    const double filmBase=video?amplitude(s.videoGain):0;
    const double filmGain=filmBase*underSpeech;
    double scheduled=1.;
    for(int frame=0;frame<frames;++frame) {
        auto music=ramp(m_music,musicGain,frame);
        const auto trim=ramp(m_mic,voiceGain,frame);
        auto app=ramp(m_desktop,appGain,frame);
        auto film=ramp(m_video,filmGain,frame);
        if(cue&&cue[frame*3+2]>0) {
            const auto gain=1.-std::clamp(clean(cue[frame*3+2]),0.,1.);
            music=std::min(music,baseline*gain);
            film=std::min(film,filmBase*gain);
            if(s.duckDesktop)app=std::min(app,appBase*gain);
            scheduled=std::min(scheduled,gain);
        }
        const auto drop=ramp(m_voice,dropGain,frame);
        for(int i=frame*2;i<frame*2+2;++i) {
            const double song=stereo[i]*music;
            const double speech=mic?clean(mic[i])*trim:0.;
            const double other=desktop?clean(desktop[i])*app:0.;
            const double soundtrack=video?clean(video[i])*film:0.;
            const double clip=(voice?clean(voice[i])*drop:0.)+(cue?clean(cue[frame*3+i%2]):0.);
            m_meter.music=std::max(m_meter.music,std::abs(song));
            m_meter.mic=std::max(m_meter.mic,std::abs(speech));
            m_meter.desktop=std::max(m_meter.desktop,std::abs(other));
            m_meter.voice=std::max(m_meter.voice,std::abs(clip));
            m_meter.video=std::max(m_meter.video,std::abs(soundtrack));
            stereo[i]=float(song+speech+other+clip+soundtrack);
        }
    }
    m_music=musicGain;
    m_mic=voiceGain;
    m_desktop=appGain;
    m_voice=dropGain;
    m_video=filmGain;
    m_meter.ducking=scheduled<1.?-20.*std::log10(std::max(.001,scheduled)):0.;
}

void AirMix::process(float *stereo,const AirSettings &settings,const float *mic,const float *desktop,
                     const float *voice,const float *cue,const float *video) {
    // Malformed float files can contain infinities or enormous samples.
    // Keep them out of the filter state and leave room for gain in float.
    for(int i=0;i<frames*2;++i)stereo[i]=float(clean(stereo[i]));
    measure(stereo,settings.autoLevel);
    combine(stereo,settings,mic,desktop,voice,cue,video);
    const auto gain=settings.muted?0.:amplitude(settings.gain);
    if(m_gain<0)m_gain=gain;
    limit(stereo,(m_gain+gain)/2);
    limit(stereo+frames,gain);
    double left=0,right=0;
    for(int i=0;i<frames*2;i+=2) {
        left=std::max(left,std::abs(double(stereo[i])));
        right=std::max(right,std::abs(double(stereo[i+1])));
    }
    m_meter.left=std::max(m_meter.left,left);
    m_meter.right=std::max(m_meter.right,right);
    m_quiet=settings.muted || std::max(left,right)>=.001?0:std::min(m_quiet+1,silenceBlocks);
}

AirMeter AirMix::takeMeter() {
    auto result=m_meter;
    result.adjustment=m_adjustment;
    result.ducking=std::max(result.ducking,m_ducking);
    result.silent=m_quiet>=silenceBlocks;
    m_meter={};
    return result;
}
