// Runs only inside a dedicated broadcast worker. Neither the URL nor the
// stream key crosses a shell, appears in argv, or enters a diagnostic.
#include <QByteArray>
#include <QtEndian>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <memory>
extern "C" {
#include <libavcodec/packet.h>
#include <libavformat/avformat.h>
#include <libavutil/channel_layout.h>
#include <libavutil/log.h>
#include <libavutil/mem.h>
}

namespace {
using Clock=std::chrono::steady_clock;
struct Publish {
    AVFormatContext *out=nullptr;
    AVPacket *packet=av_packet_alloc();
    Clock::time_point deadline;
    ~Publish(){
        av_packet_free(&packet);
        if(out){
            deadline=Clock::now()+std::chrono::milliseconds(500);
            avio_closep(&out->pb);
            avformat_free_context(out);
        }
    }
    static int interrupted(void *opaque){
        return Clock::now()>static_cast<Publish *>(opaque)->deadline;
    }

    bool open(const char *base,const char *secret) {
        const QByteArray url=QByteArray(base)+"/"+secret;
        if(!packet || avformat_alloc_output_context2(&out,nullptr,"flv",url.constData())<0)return false;
        out->interrupt_callback={interrupted,this};
        AVIOInterruptCB timeout=out->interrupt_callback;
        AVDictionary *options=nullptr;
        av_dict_set(&options,"rw_timeout","8000000",0);
        av_dict_set(&options,"tcp_nodelay","1",0);
        av_dict_set(&options,"protocol_whitelist","rtmp,rtmps,tls,tcp",0);
        av_dict_set(&options,"rtmp_playpath",secret,0);
        av_dict_set(&options,"rtmp_tcurl",base,0);
        if(url.startsWith("rtmps://")){
            av_dict_set(&options,"tls_verify","1",0);
            av_dict_set(&options,"ca_file","/etc/ssl/certs/ca-certificates.crt",0);
        }
        deadline=Clock::now()+std::chrono::seconds(10);
        int result=avio_open2(&out->pb,url.constData(),AVIO_FLAG_WRITE,&timeout,&options);
        av_dict_free(&options);
        return result>=0;
    }

    bool header(int height,const QByteArray &video,const QByteArray &audio) {
        for(int i=0;i<2;++i){
            auto *stream=avformat_new_stream(out,nullptr);
            if(!stream)return false;
            stream->time_base={1,1000};
            auto *codec=stream->codecpar;
            if(i==0){
                codec->codec_type=AVMEDIA_TYPE_VIDEO;
                codec->codec_id=AV_CODEC_ID_H264;
                codec->width=height*16/9;
                codec->height=height;
                codec->format=AV_PIX_FMT_YUV420P;
                stream->avg_frame_rate={30,1};
            }else{
                codec->codec_type=AVMEDIA_TYPE_AUDIO;
                codec->codec_id=AV_CODEC_ID_AAC;
                codec->bit_rate=128000;
                codec->sample_rate=48000;
                codec->frame_size=1024;
                av_channel_layout_default(&codec->ch_layout,2);
            }
            const auto &data=i?audio:video;
            codec->extradata_size=int(data.size());
            codec->extradata=static_cast<uint8_t *>(av_mallocz(data.size()+AV_INPUT_BUFFER_PADDING_SIZE));
            if(!codec->extradata)return false;
            std::memcpy(codec->extradata,data.constData(),data.size());
        }
        AVDictionary *options=nullptr;
        av_dict_set(&options,"flvflags","no_duration_filesize",0);
        out->flags|=AVFMT_FLAG_FLUSH_PACKETS;
        out->max_interleave_delta=150000;
        const int status=avformat_write_header(out,&options);
        av_dict_free(&options);
        return status>=0;
    }

    int run(){
        std::puts("{\"state\":\"ready\"}");
        std::fflush(stdout);
        auto last=Clock::now();
        qint64 base=-1;
        bool live=false;
        for(;;){
            char h[24];
            auto count=std::fread(h,1,sizeof(h),stdin);
            if(count==0 && std::feof(stdin))break;
            if(count!=sizeof(h))return 2;
            int size=qFromLittleEndian<quint32>(h);
            int track=qFromLittleEndian<quint16>(h+4)-1;
            int height=qFromLittleEndian<quint16>(h+6);
            auto time=qFromLittleEndian<qint64>(h+8);
            int v=qFromLittleEndian<quint32>(h+16);
            int a=qFromLittleEndian<quint32>(h+20);
            if(track<0 || track>1 || (height!=720 && height!=1080) || size<1 || size>4*1024*1024 ||
                v<0 || a<0 || v>65536 || a>65536 || time>INT64_C(8640000000000))return 2;
            QByteArray video(v,Qt::Uninitialized),audio(a,Qt::Uninitialized);
            if(std::fread(video.data(),1,v,stdin)!=size_t(v) || std::fread(audio.data(),1,a,stdin)!=size_t(a))return 2;
            av_packet_unref(packet);
            if(av_new_packet(packet,size)<0 || std::fread(packet->data,1,size,stdin)!=size_t(size))return 2;
            deadline=Clock::now()+std::chrono::seconds(8);
            if(base<0){
                if(track || !v || !a || time<0)continue;
                if(!header(height,video,audio))return 2;
                base=time;
            }
            if(time<base)continue;
            packet->stream_index=track;
            packet->pts=packet->dts=av_rescale_q(time-base,{1,1000000},out->streams[track]->time_base);
            if(v || track)packet->flags|=AV_PKT_FLAG_KEY;
            if(av_interleaved_write_frame(out,packet)<0 || out->pb->error<0)return 3;
            if((!live || Clock::now()-last>=std::chrono::milliseconds(500)) && out->pb->bytes_written>0){
                std::printf("{\"state\":\"live\",\"bytes\":%lld}\n",static_cast<long long>(out->pb->bytes_written));
                std::fflush(stdout);
                last=Clock::now();
                live=true;
            }
        }
        if(base>=0){
            deadline=Clock::now()+std::chrono::milliseconds(500);
            av_write_trailer(out);
        }
        return 0;
    }
};
}

extern "C" int gen_tracks_rtmp(const char *server,const char *secret){
    av_log_set_level(AV_LOG_QUIET);
    avformat_network_init();
    Publish publish;
    if(!publish.open(server,secret))return 1;
    return publish.run();
}
