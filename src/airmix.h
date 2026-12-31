#pragma once

#include <array>

struct AirSettings {
    static constexpr double minimum=-36., maximum=6.;
    // Finite end of the talk-over fade. Store it in the existing dB
    // preference and render actual silence at the endpoint.
    static constexpr double silentDepth=60.;
    static double gainUnderSpeech(double depth);
    double gain=0;
    bool muted=false, autoLevel=false;
    double musicGain=0, micGain=0, desktopGain=0;
    bool musicMuted=false, autoDuck=true, lowerMusic=false, duckDesktop=false;
    double duckAmount=12, voiceGain=0, videoGain=0;
    int threshold=-36, attack=40, release=600;
};

struct AirMeter {
    double left=0, right=0, reduction=0, adjustment=0;
    double music=0, mic=0, desktop=0, voice=0, video=0, ducking=0;
    bool overloaded=false, silent=false;
};

// Stereo float PCM at 48 kHz. The same processing runs for the preview
// and for all destinations, without modifying the local monitor samples.
class AirMix {
public:
    static constexpr int frames=480;
    explicit AirMix(double adjustment=0);
    void process(float *stereo,const AirSettings &settings,
                 const float *mic=nullptr,const float *desktop=nullptr,const float *voice=nullptr,
                 const float *cue=nullptr,const float *video=nullptr);
    AirMeter takeMeter();
private:
    struct Weight {
        double x1=0,x2=0,y1=0,y2=0,z1=0,z2=0;
        double apply(double sample);
    };
    void measure(const float *stereo,bool enabled);
    void combine(float *stereo,const AirSettings &settings,const float *mic,const float *desktop,
                 const float *voice,const float *cue,const float *video);
    void limit(float *stereo,double gain);
    std::array<Weight,2> m_weight{};
    std::array<double,300> m_energy{};
    int m_index=0,m_count=0,m_quiet=0;
    double m_adjustment=0,m_gain=-1;
    double m_music=-1,m_mic=-1,m_desktop=-1,m_voice=-1,m_video=-1,m_ducking=0,m_depth=0;
    int m_attack=0,m_hold=0,m_voiceHold=0;
    std::array<float,frames> m_delay{};
    double m_ceiling=1, m_guard=1;
    AirMeter m_meter;
};
