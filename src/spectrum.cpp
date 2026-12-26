#include "spectrum.h"
#include <QAudioBuffer>
#include <QAudioBufferOutput>
#include <QMediaPlayer>
#include <cmath>
#include <complex>

void Spectrum::observe(QObject *playback) {
    auto *next=qobject_cast<QMediaPlayer*>(playback);
    if (next && m_player == next) return;
    if (m_player && m_player->audioBufferOutput() == m_output)
        m_player->setAudioBufferOutput(nullptr);
    if (m_output) {
        delete m_output;
        m_output=nullptr;
    }
    m_samples.fill(0);
    m_write=m_frames=0;
    m_levels.clear();
    emit changed();
    m_player=next;
    if (!next) return;
    m_output=new QAudioBufferOutput(this);
    connect(m_output,&QAudioBufferOutput::audioBufferReceived,this,&Spectrum::receive);
    next->setAudioBufferOutput(m_output);
}

void Spectrum::receive(const QAudioBuffer &buffer) {
    const auto format=buffer.format();
    if(!buffer.isValid() || !format.isValid()) return;
    const auto data=buffer.constData<char>();
    const int channels=format.channelCount();
    const int step=format.bytesPerSample();
    for(qsizetype i=qMax<qsizetype>(0,buffer.frameCount()-N);i<buffer.frameCount();++i) {
        const auto *frame=data+qsizetype(i)*format.bytesPerFrame();
        float value=0;
        for(int c=0;c<channels;++c)
            value+=format.normalizedSampleValue(frame+c*step);
        m_samples[m_write]=value/channels;
        m_write=(m_write+1)%N;
    }
    m_frames+=buffer.frameCount();
    if(m_frames<format.sampleRate()/30) return;
    m_frames=0;

    // A Hann window keeps strong tones from spilling into distant bars.
    using Bin=std::complex<float>;
    constexpr float tau=6.28318530718f;
    static const auto window=[]{
        std::array<float,N> w{};
        for(int i=0;i<N;++i) w[i]=.5f-.5f*std::cos(tau*i/(N-1));
        return w;
    }();
    std::array<Bin,N> bins;
    for(int i=0,j=0;i<N;++i) {
        bins[j]=m_samples[(m_write+i)%N]*window[i];
        int bit=N>>1;
        while(bit && (j&bit)){ j^=bit; bit>>=1; }
        j^=bit;
    }
    // Iterative radix-2 FFT, on one small display frame at a time.
    for(int size=2;size<=N;size*=2) {
        const Bin root=std::polar(1.f,-tau/size);
        for(int start=0;start<N;start+=size) {
            Bin phase{1,0};
            for(int i=0;i<size/2;++i){
                const auto first=bins[start+i];
                const auto second=bins[start+i+size/2]*phase;
                bins[start+i]=first+second;
                bins[start+i+size/2]=first-second;
                phase*=root;
            }
        }
    }

    constexpr int count=40;
    QVariantList levels;
    levels.reserve(count);
    const float limit=qMin(16000.f,format.sampleRate()*.5f);
    int lo=1;
    for(int i=1;i<=count;++i){
        const float hz=40.f*std::pow(limit/40.f,float(i)/count);
        const int hi=qMin(N/2,qMax(lo+1,qRound(N*hz/format.sampleRate())));
        float power=0;
        for(int k=lo;k<hi;++k) power=qMax(power,std::norm(bins[k]));
        const float db=10.f*std::log10(qMax(1e-10f,power*16.f/(N*N)));
        levels.append(qBound(0.f,(db+68.f)/68.f,1.f));
        lo=hi;
    }
    m_levels=std::move(levels);
    emit changed();
}
