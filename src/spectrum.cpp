#include "spectrum.h"
#include "partyart.h"
#include <QAudioBuffer>
#include <QAudioBufferOutput>
#include <QMediaPlayer>
#include <cmath>
#include <complex>

QObject *Spectrum::createScene(QQuickItem *host) {
    return host?new PartyArt(host,this):nullptr;
}

void Spectrum::observe(QObject *playback) {
    auto *next=qobject_cast<QMediaPlayer*>(playback);
    if (next && m_player == next) return;
    if (m_player && m_player->audioBufferOutput() == m_output)
        m_player->setAudioBufferOutput(nullptr);
    if (m_output) {
        delete m_output;
        m_output=nullptr;
    }
    m_player=next;
    if (next) {
        // Keep the fallback decoder on the same program format as the EQ
        // path. Only the library player is observed. Editor and reference
        // previews must never enter a broadcast.
        QAudioFormat program;
        program.setSampleRate(48000);
        program.setChannelCount(2);
        program.setSampleFormat(QAudioFormat::Float);
        m_output=new QAudioBufferOutput(program,this);
        next->setAudioBufferOutput(m_output);
        connect(m_output,&QAudioBufferOutput::audioBufferReceived,this,[this,program](const QAudioBuffer &buffer){
            if (sender()==m_output && buffer.isValid() && buffer.format()==program &&
                receivers(SIGNAL(programAudio(QByteArray))))
                emit programAudio(QByteArray(buffer.constData<char>(),buffer.byteCount()));
        });
    }
    subscribe();
}

void Spectrum::listen(bool active) {
    if (active==m_active) return;
    m_active=active;
    subscribe();
}

void Spectrum::subscribe() {
    disconnect(m_connection);
    m_samples.fill(0);
    m_write=m_frames=0;
    m_levels.clear();
    m_bands.clear();
    emit changed();
    if (m_active && m_output)
        m_connection=connect(m_output,&QAudioBufferOutput::audioBufferReceived,this,[this](const QAudioBuffer &buffer) {
            if (m_active && sender()==m_output) receive(buffer);
        });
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

    // Each group of four visualizer columns spans one octave of the EQ.
    // Adjacent low columns may share a bin at this FFT resolution.
    QVariantList levels, bands;
    levels.reserve(40);
    bands.reserve(10);
    float peak=0;
    for(int i=0;i<40;++i) {
        const double left=31.25*std::exp2(.25*i-.5)*N/format.sampleRate();
        const int lo=qMax(1,qRound(left));
        const int hi=qMin(N/2,qMax(lo+1,qRound(left*std::exp2(.25))));
        float power=0;
        for(int k=lo;k<hi;++k) power=qMax(power,std::norm(bins[k]));
        const float db=10.f*std::log10(qMax(1e-10f,power*16.f/(N*N)));
        const float level=qBound(0.f,(db+68.f)/68.f,1.f);
        levels.append(level);
        peak=qMax(peak,level);
        if (i%4==3) { bands.append(peak); peak=0; }
    }
    m_levels=std::move(levels);
    m_bands=std::move(bands);
    emit changed();
}
