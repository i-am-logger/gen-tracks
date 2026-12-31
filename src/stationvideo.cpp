#include "stationvideo.h"
#include <QAudioBuffer>
#include <QAudioBufferOutput>
#include <QAudioOutput>
#include <QFile>
#include <QFileInfo>
#include <QMediaPlayer>
#include <QPainter>
#include <QVideoSink>
#include <cmath>
#include <utility>

namespace {
void retire(QMediaPlayer *player) {
    if(!player)return;
    player->audioOutput()->setMuted(true);
    player->stop();
    player->deleteLater();
}
}

StationVideo::StationVideo(QObject *parent):QObject(parent){
    m_deadline.setSingleShot(true);
    connect(&m_deadline,&QTimer::timeout,this,[this]{if(m_next)reject(m_next);});
}

QString StationVideo::name()const{return m_player?m_player->source().fileName():QString();}
bool StationVideo::playing()const{return m_player&&m_player->isPlaying();}
bool StationVideo::hasAudio()const{return m_player&&m_player->hasAudio();}
bool StationVideo::seekable()const{return m_player&&m_player->isSeekable();}
double StationVideo::position()const{return m_player?m_player->position()*.001:0.;}
double StationVideo::duration()const{return m_player?m_player->duration()*.001:0.;}

void StationVideo::stage(const QUrl &url){
    cancel();
    const QFileInfo info(url.toLocalFile());
    QFile file(info.absoluteFilePath());
    // Check the local container before giving the decoded filename to Qt.
    // A renamed playlist or an external stream is not a station video.
    if(!url.isLocalFile()||!url.host().isEmpty()||url.hasQuery()||url.hasFragment()||
       !info.isAbsolute()||!info.isFile()||info.suffix().compare("mp4",Qt::CaseInsensitive)||
       !file.open(QIODevice::ReadOnly)||file.read(12).mid(4,4)!="ftyp"){
        emit failed(tr("Choose a local MP4 video file."));
        return;
    }
    auto *player=m_next=new QMediaPlayer(this);
    auto *sink=new QVideoSink(player);
    auto *output=new QAudioOutput(player);
    output->setMuted(true);
    output->setVolume(0);
    QAudioFormat pcm;
    pcm.setSampleRate(48000);
    pcm.setChannelCount(2);
    pcm.setSampleFormat(QAudioFormat::Float);
    auto *buffers=new QAudioBufferOutput(pcm,player);
    player->setVideoSink(sink);
    player->setAudioOutput(output);
    player->setAudioBufferOutput(buffers);
    player->setLoops(m_loop?QMediaPlayer::Infinite:1);
    connect(sink,&QVideoSink::videoFrameChanged,this,[this,player](const QVideoFrame &picture){
        if(!picture.isValid()||(player!=m_next&&player!=m_player))return;
        if(player==m_player&&beforeJump(picture.startTime(),picture.endTime(),m_waitPicture))return;
        receive(player,picture);
    });
    connect(buffers,&QAudioBufferOutput::audioBufferReceived,this,[this,player,pcm](const QAudioBuffer &buffer){
        if(player!=m_player||!m_sound||!playing()||!buffer.isValid()||buffer.format()!=pcm)return;
        const auto start=buffer.startTime();
        if(beforeJump(start,start+buffer.duration(),m_waitAudio))return;
        m_audioEnd=start<0?-1:start+buffer.duration();
        emit samples(QByteArray(buffer.constData<char>(),buffer.byteCount()));
    });
    connect(player,&QMediaPlayer::errorOccurred,this,[this,player]{reject(player);});
    connect(player,&QMediaPlayer::mediaStatusChanged,this,[this,player](QMediaPlayer::MediaStatus status){
        if(player==m_next&&(status==QMediaPlayer::InvalidMedia||
           (status==QMediaPlayer::LoadedMedia&&!player->hasVideo())||status==QMediaPlayer::EndOfMedia)){
            reject(player);
        }else if(player==m_player&&status==QMediaPlayer::EndOfMedia){
            // A one-shot clip holds the last frame. Keep the station running.
            emit changed();
        }
    });
    connect(player,&QMediaPlayer::positionChanged,this,[this,player]{if(player==m_player)emit timeChanged();});
    connect(player,&QMediaPlayer::durationChanged,this,&StationVideo::changed);
    connect(player,&QMediaPlayer::seekableChanged,this,&StationVideo::changed);
    connect(player,&QMediaPlayer::hasAudioChanged,this,&StationVideo::changed);
    connect(player,&QMediaPlayer::playbackStateChanged,this,&StationVideo::changed);
    m_deadline.start(15000);
    emit changed();
    player->setSource(QUrl::fromLocalFile(info.absoluteFilePath()));
    if(player==m_next)player->play();
}

void StationVideo::receive(QMediaPlayer *player,const QVideoFrame &picture){
    if(qint64(picture.width())*picture.height()>4096LL*2304){
        if(player==m_next){
            cancel();
            emit failed(tr("Choose an MP4 with a resolution up to 4K."));
        }else reject(player);
        return;
    }
    if(player==m_next){
        m_deadline.stop();
        m_next=nullptr;
        m_sound=false;
        m_waitAudio=m_waitPicture=false;
        m_audioEnd=-1;
        emit flushAudio();
        auto *old=std::exchange(m_player,player);
        m_first=m_picture=picture;
        retire(old);
        monitor();
        emit prepared();
        emit changed();
        emit timeChanged();
    }else{
        m_picture=picture;
        emit frame();
    }
}

void StationVideo::reject(QMediaPlayer *player){
    if(player==m_next)cancel();
    else if(player==m_player)standby();
    else return;
    emit failed(tr("Could not play this video. Choose an MP4 with a playable video track, such as H.264."));
}

void StationVideo::cancel(){
    m_deadline.stop();
    if(!m_next)return;
    retire(std::exchange(m_next,nullptr));
    emit changed();
}

void StationVideo::reset(){
    cancel();
    m_sound=false;
    emit flushAudio();
    m_picture={};m_first={};
    retire(std::exchange(m_player,nullptr));
    emit changed();
    emit timeChanged();
}

void StationVideo::standby(){
    cancel();
    if(!m_player)return;
    setSound(false);
    if(playing())m_player->pause();
    emit flushAudio();
}

QImage StationVideo::picture(QSize size){
    if(!m_picture.isValid()||size.isEmpty())return {};
    QImage image(size,QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::black);
    QPainter p(&image);
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    QVideoFrame::PaintOptions options;
    options.aspectRatioMode=m_fill?Qt::KeepAspectRatioByExpanding:Qt::KeepAspectRatio;
    options.paintFlags=QVideoFrame::PaintOptions::DontDrawSubtitles;
    m_picture.paint(&p,QRectF(QPointF(),size),options);
    return image;
}

void StationVideo::setMonitor(const QAudioDevice &device,double volume){
    m_device=device;
    m_volume=qBound(0.,volume,1.);
    monitor();
}

void StationVideo::monitor(){
    if(!m_player)return;
    auto *out=m_player->audioOutput();
    const bool audible=m_sound&&!m_device.isNull()&&m_volume>0;
    if(!audible)out->setMuted(true);
    if(!m_device.isNull()&&out->device()!=m_device)out->setDevice(m_device);
    out->setVolume(std::min(1.,m_volume*m_volume*std::pow(10.,m_gain/20.)));
    if(audible)out->setMuted(false);
}

void StationVideo::setSound(bool value){
    if(value==m_sound||(value&&!hasAudio()))return;
    m_sound=value;
    m_audioEnd=-1;
    monitor();
    emit flushAudio();
    emit changed();
}

void StationVideo::setLoop(bool value){
    if(value==m_loop)return;
    m_loop=value;
    for(auto *p:{m_player,m_next})if(p)p->setLoops(value?QMediaPlayer::Infinite:1);
    emit changed();
}

void StationVideo::setFill(bool value){
    if(value==m_fill)return;
    m_fill=value;
    emit changed();
    emit frame();
}

void StationVideo::setGain(double db){
    if(!std::isfinite(db))return;
    db=std::round(qBound(-36.,db,6.)*2.)/2.;
    if(m_gain==db)return;
    m_gain=db;
    monitor();
    emit gainChanged();
}

void StationVideo::toggle(){
    if(!m_player)return;
    if(playing()){
        m_player->pause();
        emit flushAudio();
    }else if(m_player->mediaStatus()==QMediaPlayer::EndOfMedia)restart();
    else m_player->play();
}

void StationVideo::restart(){
    if(!m_player)return;
    m_picture=m_first;
    jump(0);
    m_player->play();
    emit frame();
}

void StationVideo::seek(double seconds){
    if(!seekable()||!std::isfinite(seconds))return;
    jump(qRound64(1000*qBound(0.,seconds,duration())));
}

void StationVideo::jump(qint64 ms){
    // Qt can still deliver decoded preview buffers after setPosition returns.
    // Wait for each track to reach the requested position independently.
    m_target=ms*1000;
    m_audioEnd=-1;
    m_waitAudio=m_waitPicture=true;
    m_jump.start();
    emit flushAudio();
    m_player->setPosition(ms);
}

bool StationVideo::beforeJump(qint64 start,qint64 end,bool &waiting){
    if(!waiting)return false;
    // A file may have a delayed first track or sparse frames. Don't wait
    // indefinitely when the seek lands in such a gap.
    if(start>=0&&m_jump.elapsed()<250&&
       (start>m_target+1000||(end>=0&&end<m_target-1000)))return true;
    waiting=false;
    return false;
}

qint64 StationVideo::audioAheadUs()const{
    if(!m_sound||!playing()||m_audioEnd<0||m_picture.startTime()<0)return 0;
    // QAudioBuffer timestamps can continue across loops while QVideoFrame
    // timestamps return to zero. Compare the nearest turn of the clip.
    auto lead=m_audioEnd-m_picture.startTime();
    const auto span=m_player->duration()*1000;
    if(span>0){
        lead%=span;
        if(lead>span/2)lead-=span;
        if(lead<-span/2)lead+=span;
    }
    return qAbs(lead)<250000?lead:0;
}
