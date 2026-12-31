#include "airencoder.h"

#include <QElapsedTimer>
#include <QtEndian>
#include <cmath>
#include <cstring>
#include <memory>
#include <utility>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/channel_layout.h>
#include <libavutil/opt.h>
#include <libswscale/swscale.h>
}

namespace {
constexpr int rate=48000, fps=30, stride=2*sizeof(float);
constexpr int block=AirMix::frames;
constexpr int maxCache=rate*stride/2;

struct Codec {
    AVCodecContext *ctx=nullptr;
    AVFrame *frame=av_frame_alloc();
    AVPacket *packet=av_packet_alloc();
    SwsContext *scale=nullptr;
    int filled=0;
    int64_t pts=0;
    qint64 lastImage=0;
    ~Codec(){close();}

    void close(){
        sws_freeContext(scale);
        scale=nullptr;
        av_packet_free(&packet);
        av_frame_free(&frame);
        avcodec_free_context(&ctx);
    }

    bool init(const char *name) {
        const AVCodec *codec=avcodec_find_encoder_by_name(name);
        if(!codec || !frame || !packet)return false;
        ctx=avcodec_alloc_context3(codec);
        if(!ctx)return false;
        ctx->log_level_offset=AV_LOG_INFO;
        return true;
    }

    bool openAudio(bool mp3) {
        if(!init(mp3?"libmp3lame":"aac"))return false;
        ctx->sample_rate=rate;
        ctx->time_base={1,rate};
        ctx->sample_fmt=AV_SAMPLE_FMT_FLTP;
        ctx->bit_rate=mp3?192000:128000;
        if(!mp3)ctx->flags|=AV_CODEC_FLAG_GLOBAL_HEADER;
        av_channel_layout_default(&ctx->ch_layout,2);
        if(avcodec_open2(ctx,ctx->codec,nullptr)<0 || ctx->frame_size<1)return false;
        frame->format=ctx->sample_fmt;
        frame->nb_samples=ctx->frame_size;
        frame->sample_rate=rate;
        av_channel_layout_default(&frame->ch_layout,2);
        return av_frame_get_buffer(frame,0)>=0;
    }

    bool openVideo(int height,int kbps,int seconds) {
        if(!init("libx264"))return false;
        ctx->height=height;
        ctx->width=height*16/9;
        ctx->time_base={1,fps};
        ctx->framerate={fps,1};
        ctx->gop_size=fps*seconds;
        ctx->max_b_frames=0;
        ctx->pix_fmt=AV_PIX_FMT_YUV420P;
        ctx->color_range=AVCOL_RANGE_MPEG;
        ctx->color_primaries=AVCOL_PRI_BT709;
        ctx->color_trc=AVCOL_TRC_BT709;
        ctx->colorspace=AVCOL_SPC_BT709;
        ctx->thread_count=4;
        ctx->flags|=AV_CODEC_FLAG_GLOBAL_HEADER;
        ctx->bit_rate=ctx->rc_max_rate=ctx->rc_min_rate=kbps*1000;
        ctx->rc_buffer_size=kbps*2000;
        av_opt_set(ctx->priv_data,"preset","veryfast",0);
        av_opt_set(ctx->priv_data,"tune","zerolatency",0);
        av_opt_set(ctx->priv_data,"profile","high",0);
        av_opt_set(ctx->priv_data,"x264-params","scenecut=0:nal-hrd=cbr:force-cfr=1",0);
        av_opt_set(ctx->priv_data,"forced-idr","1",0);
        if(avcodec_open2(ctx,ctx->codec,nullptr)<0)return false;
        frame->format=ctx->pix_fmt;
        frame->width=ctx->width;
        frame->height=ctx->height;
        frame->colorspace=ctx->colorspace;
        frame->color_range=ctx->color_range;
        return av_frame_get_buffer(frame,32)>=0;
    }

    template<class Output>
    bool drain(Output &out) {
        if(avcodec_send_frame(ctx,frame)<0)return false;
        for(;;){
            int status=avcodec_receive_packet(ctx,packet);
            if(status==AVERROR(EAGAIN))return true;
            if(status<0)return false;
            out(*packet);
            av_packet_unref(packet);
        }
    }

    template<class Output>
    bool audio(const float *stereo,int count,Output &out) {
        while(count>0){
            if(filled==0 && av_frame_make_writable(frame)<0)return false;
            int take=qMin(count,ctx->frame_size-filled);
            for(int i=0;i<take;++i)
                for(int c=0;c<2;++c)
                    reinterpret_cast<float *>(frame->data[c])[filled+i]=stereo[i*2+c];
            filled+=take;
            stereo+=take*2;
            count-=take;
            if(filled==ctx->frame_size){
                frame->pts=pts;
                pts+=filled;
                filled=0;
                if(!drain(out))return false;
            }
        }
        return true;
    }

    bool convert(const QImage &input) {
        if(input.isNull() || av_frame_make_writable(frame)<0)return false;
        const auto src=input.convertToFormat(QImage::Format_ARGB32_Premultiplied);
        scale=sws_getCachedContext(scale,src.width(),src.height(),AV_PIX_FMT_BGRA,
            ctx->width,ctx->height,ctx->pix_fmt,SWS_BILINEAR,nullptr,nullptr,nullptr);
        if(!scale)return false;
        const auto *matrix=sws_getCoefficients(SWS_CS_ITU709);
        sws_setColorspaceDetails(scale,matrix,1,matrix,0,0,1<<16,1<<16);
        const uint8_t *pixels[4]={src.constBits()};
        int steps[4]={int(src.bytesPerLine())};
        return sws_scale(scale,pixels,steps,0,src.height(),frame->data,frame->linesize)>0;
    }

    template<class Output>
    bool video(const QImage &input,int64_t index,bool key,Output &out) {
        // A static cover or idle desktop still needs a regular stream of
        // packets and keyframes. Reuse the converted pixels until they change.
        if(!lastImage || lastImage!=input.cacheKey()){
            if(!convert(input))return false;
            lastImage=input.cacheKey();
        }
        frame->pts=index;
        frame->pict_type=key?AV_PICTURE_TYPE_I:AV_PICTURE_TYPE_NONE;
        return drain(out);
    }
};

// Private packet format. Each keyframe carries both codec headers, allowing
// a single target to rejoin at any time without resetting the other streams.
QByteArray record(const AVPacket &p, bool video, bool key, const Codec &h264, const Codec &aac) {
    const int v=key?h264.ctx->extradata_size:0;
    const int a=key?aac.ctx->extradata_size:0;
    QByteArray frame(24,Qt::Uninitialized);
    auto d=frame.data();
    qToLittleEndian<quint32>(p.size,d);
    qToLittleEndian<quint16>(video?1:2,d+4);
    qToLittleEndian<quint16>(h264.ctx->height,d+6);
    qToLittleEndian<qint64>(av_rescale_q(p.pts,video?h264.ctx->time_base:aac.ctx->time_base,{1,1000000}),d+8);
    qToLittleEndian<quint32>(v,d+16);
    qToLittleEndian<quint32>(a,d+20);
    if(key) {
        frame.append(reinterpret_cast<const char *>(h264.ctx->extradata),v);
        frame.append(reinterpret_cast<const char *>(aac.ctx->extradata),a);
    }
    frame.append(reinterpret_cast<const char *>(p.data),p.size);
    return frame;
}
}

AirEncoder::AirEncoder(int height,int bitrate,int keySeconds,bool radio,QObject *parent,double adjustment)
    : QThread(parent),m_adjustment(adjustment),m_height(height),m_bitrate(bitrate),m_keySeconds(keySeconds),m_radio(radio),m_video(height>0) {}

AirEncoder::~AirEncoder(){finish();wait();}

void AirEncoder::finish(){
    requestInterruption();
    QMutexLocker guard(&m_lock);
    m_ready.wakeAll();
}

void AirEncoder::pushImage(const QImage &image,qint64 audioAheadUs) {
    QMutexLocker guard(&m_lock);
    // Keep the desk preview immediate, but put a film frame on the air
    // when the matching samples leave the soundtrack's jitter buffer.
    // Unscored video, graphics and screen shares retain just one image.
    const auto delay=m_soundtrack.size()/stride-audioAheadUs*rate/1000000;
    if(!image.isNull()&&!m_image.isNull()&&!m_soundtrack.isEmpty()&&delay>0){
        // Bound the extra storage even when a decoder delivers a burst.
        if(m_pictures.size()>=6)m_pictures.dequeue();
        m_pictures.enqueue({m_nextSample+qMin<qint64>(delay,rate/5),image});
    }else{
        m_pictures.clear();
        m_image=image;
    }
    m_ready.wakeAll();
}

void AirEncoder::pushAudio(const QByteArray &bytes) {
    pushLayers(bytes,{});
}

void AirEncoder::pushLayers(const QByteArray &bytes,const QByteArray &cues) {
    QMutexLocker guard(&m_lock);
    // No extra allocation on the normal stereo path. On a change of
    // decoder, pad the other lane for exactly the queued frame count.
    if(!cues.isEmpty() && m_cues.isEmpty())m_cues.resize(m_audio.size()/stride*12,0);
    if(cues.size()==bytes.size()/stride*12)m_cues.append(cues);
    else if(!m_cues.isEmpty())m_cues.append(QByteArray(bytes.size()/stride*12,0));
    m_audio.append(bytes);
    if(m_audio.size()>maxCache){
        const auto trim=m_audio.size()-maxCache;
        m_audio.remove(0,trim);
        if(!m_cues.isEmpty())m_cues.remove(0,trim/stride*12);
    }
}

void AirEncoder::pushVideoAudio(const QByteArray &bytes) {
    QMutexLocker guard(&m_lock);
    m_soundtrack.append(bytes);
    if(m_soundtrack.size()>maxCache)m_soundtrack.remove(0,m_soundtrack.size()-maxCache);
    if(m_soundtrack.size()>=block*stride*4)m_soundtrackReady=true;
}

void AirEncoder::flushVideoAudio() {
    QMutexLocker guard(&m_lock);
    m_soundtrack.clear();
    m_soundtrackReady=false;
    if(!m_pictures.isEmpty())m_image=m_pictures.last().image;
    m_pictures.clear();
}

void AirEncoder::pushVoice(const QByteArray &bytes) {
    QMutexLocker guard(&m_lock);
    m_voice.append(bytes);
    if(m_voice.size()>maxCache)m_voice.remove(0,m_voice.size()-maxCache);
    if(m_voice.size()>=block*stride*4)m_voiceReady=true;
}

void AirEncoder::endVoice(bool discard) {
    QMutexLocker guard(&m_lock);
    if(discard)m_voice.clear();
    // Drain even the final partial block on a natural ending.
    m_voiceReady=!m_voice.isEmpty();
}

void AirEncoder::setMix(AirSettings settings,AirFeeds feeds) {
    QMutexLocker guard(&m_lock);
    if(m_settings.muted!=settings.muted)feeds.clear();
    m_feeds=std::move(feeds);
    m_settings=settings;
}

void AirEncoder::visualize(bool enabled) {
    QMutexLocker guard(&m_lock);
    m_visualize=enabled;
    if(!enabled)m_visual.clear();
}

QByteArray AirEncoder::takeVisual() {
    QMutexLocker guard(&m_lock);
    return std::exchange(m_visual,{});
}

void AirEncoder::run() {
    Codec mp3,aac,h264;
    if((m_radio && !mp3.openAudio(true)) ||
       (m_height && (!aac.openAudio(false) || !h264.openVideo(m_height,m_bitrate,m_keySeconds)))) {
        emit problem(tr("The broadcast encoder is unavailable. Install FFmpeg with x264, AAC and LAME."));
        return;
    }
    int drops=0;
    auto send=[&](bool radio,bool key,QByteArray packet){
        if(m_waiting.load()>120){
            // Stop rather than growing the UI event queue during a long GUI stall.
            ++drops;
            m_key=true;
            return;
        }
        ++m_waiting;
        emit encoded(radio,key,std::move(packet));
    };
    auto radioPacket=[&](const AVPacket &p){
        send(true,false,QByteArray(reinterpret_cast<const char *>(p.data),p.size));
    };
    auto videoPacket=[&](const AVPacket &p){
        const bool key=p.flags&AV_PKT_FLAG_KEY;
        send(false,key,record(p,true,key,h264,aac));
    };
    auto audioPacket=[&](const AVPacket &p){send(false,false,record(p,false,false,h264,aac));};
    QElapsedTimer clock;
    clock.start();
    qint64 played=0,nextVideo=0;
    AirMix mix(m_adjustment);
    QByteArray visual;
    bool buffered=false;
    while(!isInterruptionRequested()) {
        // Destinations can be removed during a long set. Release the
        // corresponding codec on its owning thread as soon as it goes idle.
        if(!m_video && h264.ctx){h264.close();aac.close();}
        if(!m_radio && mp3.ctx)mp3.close();
        QImage image;
        AirSettings settings;
        AirFeeds feeds;
        float pcm[block*2]={},mic[block*2]={},desktop[block*2]={},voice[block*2]={};
        float cue[block*3]={},soundtrack[block*2]={};
        bool speaking=false,cued=false,film=false;
        {
            QMutexLocker guard(&m_lock);
            if(m_video && m_image.isNull()){
                m_ready.wait(&m_lock,60);
                clock.restart();
                continue;
            }
            // About 100ms of jitter tolerance absorbs device callbacks in bursts.
            const auto until=played*1000/rate+100-clock.elapsed();
            if(until>0){m_ready.wait(&m_lock,static_cast<unsigned long>(until));continue;}
            if(!buffered && m_audio.size()>=rate*stride/15)buffered=true;
            if(buffered){
                const int take=std::min<qsizetype>(sizeof(pcm),m_audio.size());
                std::memcpy(pcm,m_audio.constData(),take);
                m_audio.remove(0,take);
                if(!m_cues.isEmpty()) {
                    const int count=take/stride*12;
                    std::memcpy(cue,m_cues.constData(),count);
                    m_cues.remove(0,count);
                    cued=true;
                }
                if(take<int(sizeof(pcm)))buffered=false;
            }
            if(m_voiceReady) {
                const auto take=std::min<qsizetype>(sizeof(voice),m_voice.size());
                std::memcpy(voice,m_voice.constData(),take);
                m_voice.remove(0,take);
                speaking=take>0;
                if(m_voice.isEmpty())m_voiceReady=false;
            }
            if(m_soundtrackReady){
                const auto take=std::min<qsizetype>(sizeof(soundtrack),m_soundtrack.size());
                std::memcpy(soundtrack,m_soundtrack.constData(),take);
                m_soundtrack.remove(0,take);
                film=take>0;
                if(m_soundtrack.isEmpty())m_soundtrackReady=false;
            }
            while(!m_pictures.isEmpty()&&m_pictures.head().sample<=played+block/2)
                m_image=m_pictures.dequeue().image;
            m_nextSample=played+block;
            image=m_image;
            settings=m_settings;
            feeds=m_feeds;
        }
        if(feeds.mic)feeds.mic->add(mic);
        for(const auto &app:feeds.desktop)app->add(desktop);
        mix.process(pcm,settings,feeds.mic?mic:nullptr,feeds.desktop.isEmpty()?nullptr:desktop,
                    speaking?voice:nullptr,cued?cue:nullptr,film?soundtrack:nullptr);
        if(m_visualize)visual.append(reinterpret_cast<const char *>(pcm),sizeof(pcm));
        bool ok=true;
        const qint64 videoIndex=played*fps/rate;
        if(m_video && videoIndex>=nextVideo){
            // Never let expensive video frames slow the audio clock down.
            if(clock.elapsed()-100-played*1000/rate>70 && nextVideo){
                ++drops;
            } else {
                ok=h264.video(image,videoIndex,m_key.exchange(false),videoPacket);
            }
            nextVideo=videoIndex+1;
        }
        if(m_video)ok=ok && aac.audio(pcm,block,audioPacket);
        if(m_radio)ok=ok && mp3.audio(pcm,block,radioPacket);
        if(!ok){emit problem(tr("The encoder could not process the live signal."));break;}
        played+=block;
        if(played%(block*5)==0) {
            // Publish only the latest 50 ms window. A slow visualizer must
            // never build a second audio queue on the GUI thread.
            if(!visual.isEmpty()) {
                QMutexLocker guard(&m_lock);
                if(m_visualize)m_visual=std::move(visual);
                visual.clear();
            }
            emit meter(mix.takeMeter(),drops);
        }
    }
}
