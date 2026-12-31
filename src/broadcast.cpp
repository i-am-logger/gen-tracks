#include "broadcast.h"
#include "airencoder.h"
#include "equalizer.h"
#include "programfeed.h"
#include "spectrum.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QAudioBuffer>
#include <QJsonArray>
#include <QJsonDocument>
#include <cmath>
#include <utility>

namespace {
// Workers never return a URL, key, or server-provided error string.
QString reason(const QString &code) {
    using Q=Broadcast;
    if(code=="address")return Q::tr("Check the server URL, port and path. Keep the key in its own field.");
    if(code=="user")return Q::tr("Enter your Icecast source username.");
    if(code=="key")return Q::tr("Enter a valid stream key or source password.");
    if(code=="station")return Q::tr("Enter a station name on one line.");
    if(code=="keyring")return Q::tr("Could not access the desktop keyring. Check Secret Service or turn off saving for this session.");
    if(code=="auth")return Q::tr("The server rejected the credentials.");
    if(code=="mount")return Q::tr("The Icecast mount is in use.");
    if(code=="format")return Q::tr("The receiver could not open the stream format.");
    if(code=="disconnected")return Q::tr("The receiver disconnected.");
    if(code=="slow")return Q::tr("The connection is too slow for this bitrate.");
    if(code=="worker")return Q::tr("Could not start the broadcast worker.");
    return Q::tr("Could not connect. Check your network, server and key.");
}

void timeout(QProcess *job,int interval) {
    QTimer::singleShot(interval,job,[job]{
        if(job->state()!=QProcess::NotRunning)job->kill();
    });
}

QJsonObject result(QProcess *proc){
    return QJsonDocument::fromJson(proc->readAllStandardOutput()).object();
}
}

Destination::Destination(QString name,Broadcast *owner)
    :QObject(owner),m_service(std::move(name)),m_owner(owner) {
    m_timeout.setSingleShot(true);
    m_retry.setSingleShot(true);
    connect(&m_timeout,&QTimer::timeout,this,[this]{failed("disconnected");});
    connect(&m_retry,&QTimer::timeout,this,&Destination::launch);
}

void Destination::setSelected(bool value){
    if(m_selected==value || m_owner->active() || (value&&!configured()))return;
    m_selected=value;
    if(!value && m_state=="failed"){
        m_state="idle";m_error.clear();
        m_owner->clearError();
    }
    emit changed();
}

void Destination::configure(const QString &address,const QString &user,const QString &secret,bool remember){
    if(m_busy || m_owner->loading() || m_owner->active())return;
    const QString token=m_service=="icecast"?secret:secret.trimmed();
    edit({{"service",m_service},{"endpoint",address.trimmed()},{"user",user.trimmed()},{"secret",token}},remember,false);
}

void Destination::forget(){
    if(m_busy || m_owner->loading() || m_owner->active())return;
    if(!m_stored){
        m_address.clear();m_user.clear();m_secret.clear();m_error.clear();
        m_selected=false;m_state="idle";resetStats();
        emit changed();
        emit saved(true);
        return;
    }
    edit({{"service",m_service}},false,true);
}

void Destination::edit(QJsonObject account,bool remember,bool remove) {
    m_busy=true;
    m_error.clear();
    emit changed();
    auto *proc=m_owner->newWorker(this,{{"op",remove?"forget":"save"},{"remember",remember},{"account",account}});
    timeout(proc,23000);
    connect(proc,&QProcess::errorOccurred,this,[this,proc](QProcess::ProcessError what){
        if(what!=QProcess::FailedToStart)return;
        proc->deleteLater();
        m_error=reason("worker");
        m_busy=false;
        emit changed();
    });
    connect(proc,&QProcess::finished,this,[this,proc,account,remember,remove](int code,QProcess::ExitStatus status){
        const auto data=result(proc);
        proc->deleteLater();
        m_busy=false;
        if(code || status!=QProcess::NormalExit || !data[remove?"forgotten":"saved"].toBool()){
            m_error=reason(data["error"].toString("keyring"));
            emit changed();
            return;
        }
        m_address=account["endpoint"].toString();
        m_user=account["user"].toString();
        m_secret=remember?QString():account["secret"].toString();
        m_stored=!remove && (remember || m_stored);
        m_selected=!remove;
        m_state="idle";resetStats();
        m_owner->clearError();
        emit changed();
        emit saved(remove);
    });
}

void Destination::resetStats(){
    m_attempt=0;
    m_sent=m_total=0;
}

void Destination::launch() {
    if(!m_owner->active() || !m_selected || m_process)return;
    m_retry.stop();
    m_state="connecting";
    m_total+=m_sent;
    m_sent=0;
    m_needKey=m_service!="icecast";
    m_ready=false;
    m_error.clear();
    const QJsonObject account{{"service",m_service},{"endpoint",m_address},{"user",m_user},{"secret",m_secret}};
    auto *proc=m_process=m_owner->newWorker(this,{{"op","publish"},{"station",m_owner->m_station},{"account",account}});
    m_timeout.start(22000);
    connect(proc,&QProcess::readyReadStandardOutput,this,&Destination::readStatus);
    connect(proc,&QProcess::finished,this,[this,proc]{
        if(proc==m_process)readStatus();
        if(proc==m_process)failed("disconnected");
    });
    connect(proc,&QProcess::errorOccurred,this,[this,proc](QProcess::ProcessError err){
        if(proc==m_process && err==QProcess::FailedToStart)failed("worker");
    });
    emit changed();
}

void Destination::readStatus() {
    while(m_process && m_process->canReadLine()){
        auto data=QJsonDocument::fromJson(m_process->readLine()).object();
        const QString state=data["state"].toString();
        if(data.contains("error")) {failed(data["error"].toString());return;}
        if(state=="ready"){
            m_ready=true;
            if(m_needKey && m_owner->m_encoder)m_owner->m_encoder->keyFrame();
            m_timeout.start(10500);
        }else if(state=="live"){
            if(m_state!="live")m_connected.start();
            if(m_connected.elapsed()>15000)m_attempt=0;
            m_state=state;
            m_sent=data["bytes"].toInteger();
            m_timeout.start(10500);
            emit changed();
        }
    }
}

void Destination::packet(bool key,const QByteArray &bytes){
    if(!m_process || !m_ready || (m_needKey && !key))return;
    m_needKey=false;
    // Cap each pipe separately. Let a slow ingest drop and rejoin on a
    // fresh keyframe, without buffering a growing delay or blocking peers.
    if(m_process->bytesToWrite()>(m_service=="icecast"?72000:2400000)) {
        failed("slow");return;
    }
    if(m_process->write(bytes)!=bytes.size())failed("disconnected");
}

void Destination::discardProcess(bool graceful) {
    m_timeout.stop();
    m_retry.stop();
    m_ready=false;
    auto *p=m_process;
    m_process=nullptr;
    if(!p)return;
    p->disconnect(this);
    if(p->state()==QProcess::NotRunning){p->deleteLater();return;}
    connect(p,&QProcess::finished,p,&QObject::deleteLater);
    // Never flush an accumulated backlog after the user presses Stop.
    if(graceful && p->bytesToWrite()==0){
        p->closeWriteChannel();
        timeout(p,650);
    }else p->kill();
}

void Destination::failed(const QString &code){
    discardProcess(false);
    m_error=reason(code);
    const bool transient=code=="connect" || code=="disconnected" || code=="slow";
    if(transient && m_attempt<3 && m_owner->active()){
        const int delays[]={2000,5000,12000};
        m_state="reconnecting";
        m_retry.start(delays[m_attempt++]);
    }else m_state="failed";
    emit changed();
    m_owner->finishIfIdle();
}

void Destination::retry(){
    if(!m_owner->active() || (m_state!="failed" && m_state!="reconnecting"))return;
    m_attempt=0;
    launch();
}

void Destination::disconnectStream(){
    if(!m_owner->active() || !m_selected)return;
    m_selected=false;
    end(true);
    m_owner->finishIfIdle();
}

void Destination::end(bool clear){
    discardProcess(true);
    if(clear || m_state!="failed"){
        m_state="idle";m_error.clear();
    }
    emit changed();
}

Broadcast::Broadcast(Equalizer *monitor,QObject *parent,const QString &program)
    :QObject(parent),m_program(program.isEmpty()?QCoreApplication::applicationFilePath():program),
      m_visual(new Spectrum(this)),m_monitor(monitor),m_deck(new Equalizer(nullptr,this)),
      m_voice(new Equalizer(nullptr,this)),m_feed(new ProgramFeed(this)){
    // The library player shares a physical output device with the show.
    // Only the show deck can send music to an encoder.
    m_deck->setProgram(m_program);
    if(m_monitor)m_deck->setMonitorId(m_monitor->monitorId());
    if(m_monitor)connect(m_monitor,&Equalizer::monitorIdChanged,this,[this]{
        m_deck->setMonitorId(m_monitor->monitorId());
        m_voice->setMonitorId(m_monitor->monitorId());
        m_feed->movie()->setMonitor(m_monitor->selectedDevice(),m_monitorVolume);
    });
    if(m_monitor)connect(m_monitor,&Equalizer::monitorsChanged,this,[this]{
        m_feed->movie()->setMonitor(m_monitor->selectedDevice(),m_monitorVolume);
    });
    connect(m_feed->movie(),&StationVideo::prepared,this,[this]{
        if(m_monitor)m_feed->movie()->setMonitor(m_monitor->selectedDevice(),m_monitorVolume);
    });
    connect(m_feed->movie(),&StationVideo::gainChanged,this,[this]{
        m_settings.videoGain=m_feed->movie()->gain();
        updateMix();
    });
    connect(m_voice,&Equalizer::positionChanged,this,&Broadcast::voiceTime);
    connect(m_voice,&Equalizer::started,this,[this]{
        if(m_voiceId>0 && !m_privateVoice){
            m_deck->lowerForVoice(m_settings.duckAmount,m_settings.attack);
            if(m_monitor && !active() && !m_deck->isOpen())
                m_monitor->lowerForVoice(m_settings.duckAmount,m_settings.attack);
        }
    });
    connect(m_voice,&Equalizer::programAudio,this,[this](const QByteArray &audio) {
        if(!m_voiceId || m_privateVoice)return;
        if(auto *target=m_encoder?m_encoder:m_preview)target->pushVoice(audio);
    });
    connect(m_voice,&Equalizer::ended,this,[this]{endVoice(false);});
    connect(m_voice,&Equalizer::failure,this,[this](const QString &message) {
        endVoice(true);
        emit failed(message);
    });
    for(const auto &name:{"icecast","youtube","x"}){
        auto *channel=new Destination(name,this);
        m_channels<<channel;
        connect(channel,&Destination::changed,this,&Broadcast::changed);
    }
    m_timer.setInterval(500);
    connect(&m_inputs,&AirInputs::changed,this,&Broadcast::updateMix);
    connect(&m_inputs,&AirInputs::failed,this,&Broadcast::failed);
    connect(&m_timer,&QTimer::timeout,this,&Broadcast::tick);
    connect(m_feed,&ProgramFeed::programFrame,this,[this](const QImage &image){
        if(video())m_encoder->pushImage(image,m_feed->movie()->audioAheadUs());
    });
    connect(m_feed,&ProgramFeed::lost,this,[this](const QString &message){
        if(!video())return;
        // Never substitute another screen or show an uncropped desktop.
        for(auto *c:m_channels)if(c->service()!="icecast")c->disconnectStream();
        m_error=message;
        emit changed();
        emit failed(message);
    });
}

Broadcast::~Broadcast(){
    m_deck->halt();
    m_voice->halt();
    previewAudio(false);
    if(active())finish(true);
    for(auto *proc:findChildren<QProcess *>()){
        proc->disconnect();
        if(proc->state()!=QProcess::NotRunning){
            proc->kill();proc->waitForFinished(1000);
        }
    }
}

QProcess *Broadcast::newWorker(QObject *owner,const QJsonObject &request){
    auto *job=new QProcess(owner);
    job->setStandardErrorFile(QProcess::nullDevice());
    job->start(m_program,{"--broadcast-worker"});
    job->write(QJsonDocument(request).toJson(QJsonDocument::Compact)+"\n");
    if(request["op"]!="publish")job->closeWriteChannel();
    return job;
}

void Broadcast::loadProfiles(bool retry){
    if((m_loaded && !(retry && m_keyringUnavailable)) || m_loading || active())return;
    m_loading=true;
    emit changed();
    auto *proc=newWorker(this,{{"op","profiles"}});
    timeout(proc,23000);
    connect(proc,&QProcess::errorOccurred,this,[this,proc](QProcess::ProcessError err){
        if(err!=QProcess::FailedToStart)return;
        proc->deleteLater();m_loading=false;m_loaded=true;m_keyringUnavailable=true;
        emit changed();
    });
    connect(proc,&QProcess::finished,this,[this,proc]{
        auto data=result(proc);
        proc->deleteLater();
        m_loading=false;m_loaded=true;
        const auto profiles=data["profiles"].toArray();
        // A later lookup can fail after an earlier destination was loaded.
        // Keep retry available, without replacing session-only credentials.
        m_keyringUnavailable=data["unavailable"].toBool(true);
        checkProfiles(profiles);
        emit changed();
    });
}

void Broadcast::checkProfiles(const QJsonArray &profiles){
    for(auto value:profiles){
        auto a=value.toObject();
        for(auto *c:m_channels)if(a["service"]==c->service() && !c->configured()){
            c->m_address=a["endpoint"].toString();
            c->m_user=a["user"].toString();
            c->m_stored=true;
            emit c->changed();
        }
    }
}

int Broadcast::liveCount()const{
    int count=0;
    for(auto *c:m_channels)if(c->state()=="live")++count;
    return count;
}

void Broadcast::setStreamGain(double value) {
    if(m_locked || !std::isfinite(value))return;
    value=std::round(qBound(AirSettings::minimum,value,AirSettings::maximum)*2.)/2.;
    if(value==m_settings.gain)return;
    m_settings.gain=value;
    updateMix();
}

void Broadcast::setStreamMuted(bool muted) {
    if(m_locked || muted==m_settings.muted)return;
    m_settings.muted=muted;
    m_levels.silent=false;
    updateMix();
    emit meter();
}

void Broadcast::setAutoLevel(bool enabled) {
    if(m_locked || enabled==m_settings.autoLevel)return;
    m_settings.autoLevel=enabled;
    updateMix();
}

void Broadcast::setLocked(bool locked) {
    if(m_locked==locked)return;
    m_locked=locked;
    emit mixChanged();
}

void Broadcast::setMusicGain(double value) {
    if(!std::isfinite(value))return;
    value=std::round(qBound(AirSettings::minimum,value,AirSettings::maximum)*2.)/2.;
    if(value==m_settings.musicGain)return;
    m_settings.musicGain=value;
    updateMix();
}

void Broadcast::setMusicMuted(bool muted) {
    if(muted==m_settings.musicMuted)return;
    m_settings.musicMuted=muted;
    updateMix();
}

void Broadcast::setLowerMusic(bool lower) {
    if(lower==m_settings.lowerMusic)return;
    m_settings.lowerMusic=lower;
    updateMix();
}

void Broadcast::setAutoDuck(bool enabled) {
    if(enabled==m_settings.autoDuck)return;
    m_settings.autoDuck=enabled;
    updateMix();
}

void Broadcast::setDuckDesktop(bool enabled) {
    if(enabled==m_settings.duckDesktop)return;
    m_settings.duckDesktop=enabled;
    updateMix();
}

double Broadcast::musicPercent(double depth)const{
    return 100.*AirSettings::gainUnderSpeech(depth);
}

double Broadcast::musicReduction(double percent)const{
    if(!std::isfinite(percent))return m_settings.duckAmount;
    if(percent<=0)return AirSettings::silentDepth;
    return qBound(0.,-20.*std::log10(percent/100.),AirSettings::silentDepth);
}

void Broadcast::setDuckAmount(double value) {
    if(!std::isfinite(value))return;
    // Preserve the precise gain selected by a 1% step, including 99%.
    value=qBound(0.,value,AirSettings::silentDepth);
    if(value==m_settings.duckAmount)return;
    if(m_voiceId>0 && !m_privateVoice){
        const auto duration=value>m_settings.duckAmount?m_settings.attack:m_settings.release;
        m_deck->lowerForVoice(value,duration);
        if(m_monitor && !active() && !m_deck->isOpen())m_monitor->lowerForVoice(value,duration);
    }
    m_settings.duckAmount=value;
    updateMix();
}

void Broadcast::setThreshold(int value) {
    value=qBound(-54,value,-18);
    if(value==m_settings.threshold)return;
    m_settings.threshold=value;
    updateMix();
}

void Broadcast::setAttack(int value) {
    value=qBound(10,value,500);
    if(value==m_settings.attack)return;
    m_settings.attack=value;
    updateMix();
}

void Broadcast::setRelease(int value) {
    value=qBound(100,value,3000);
    if(value==m_settings.release)return;
    m_settings.release=value;
    updateMix();
}

void Broadcast::setVoiceGain(double value) {
    if(!std::isfinite(value))return;
    value=std::round(qBound(-36.,value,6.)*2.)/2.;
    if(value==m_settings.voiceGain)return;
    m_settings.voiceGain=value;
    monitorVolume(m_monitorVolume);
    updateMix();
}

void Broadcast::monitorVolume(double volume) {
    m_monitorVolume=qBound(0.,volume,1.);
    m_deck->setLevel(m_monitorVolume);
    if(m_monitor)m_feed->movie()->setMonitor(m_monitor->selectedDevice(),m_monitorVolume);
    // Equalizer squares the knob before passing it to the audio sink.
    m_voice->setLevel((m_privateVoice?m_previewVolume:m_monitorVolume)*std::pow(10.,voiceGain()/40.));
}

void Broadcast::previewVolume(double volume) {
    m_previewVolume=qBound(0.,volume,1.);
    if(m_privateVoice)m_voice->setLevel(m_previewVolume*std::pow(10.,voiceGain()/40.));
}

double Broadcast::voicePosition()const {
    return m_voiceId?m_voice->position():0.;
}

bool Broadcast::playVoice(int id,const QString &file,bool headphones) {
    if(!id || (id<0 && !headphones) || !QFileInfo(file).isFile()) {
        emit failed(tr("Voice clip unavailable. Choose an existing recording."));
        return false;
    }
    if(headphones && (m_previewVolume==0 || (m_monitor && !m_monitor->monitorAvailable()))) {
        emit failed(tr("Turn up the preview volume and connect headphones."));
        return false;
    }
    stopVoice();
    m_voiceId=id;
    m_privateVoice=headphones;
    if(m_monitor)m_voice->setMonitorId(m_monitor->monitorId());
    m_voice->setOnAir(active() && !headphones);
    monitorVolume(m_monitorVolume);
    emit voiceChanged();
    return m_voice->playFile(file,0.);
}

void Broadcast::stopVoice() {
    endVoice(true);
}

void Broadcast::endVoice(bool discard) {
    if(!m_voiceId)return;
    const int id=m_voiceId;
    if(discard)m_voice->halt();
    if(!m_privateVoice) {
        m_deck->lowerForVoice(0,m_settings.release);
        if(m_monitor && !active())m_monitor->lowerForVoice(0,m_settings.release);
        if(auto *target=m_encoder?m_encoder:m_preview)target->endVoice(discard);
    }
    m_privateVoice=false;
    m_voiceId=0;
    emit voiceChanged();
    emit voiceTime();
    emit voiceEnded(id);
}

void Broadcast::closeInputs() {
    stopVoice();
    m_inputs.reset();
    setLowerMusic(false);
    setMusicMuted(false);
}

void Broadcast::updateMix() {
    m_settings.micGain=m_inputs.mic()->gain();
    m_settings.desktopGain=m_inputs.desktop()->gain();
    if(m_encoder)m_encoder->setMix(m_settings,m_inputs.feeds());
    if(m_preview)m_preview->setMix(m_settings,m_inputs.feeds());
    emit mixChanged();
}

void Broadcast::visualize(bool enabled) {
    m_visualize=enabled;
    m_visual->listen(enabled);
    if(m_encoder)m_encoder->visualize(enabled);
    if(m_preview)m_preview->visualize(enabled);
}

void Broadcast::attachAudio(AirEncoder *encoder) {
    const auto feeds=m_inputs.feeds();
    feeds.clear(); // Nothing spoken in preview belongs on air.
    encoder->setMix(m_settings,feeds);
    encoder->visualize(m_visualize);
    m_visual->listen(m_visualize);
    connect(m_deck,&Equalizer::programLayers,encoder,&AirEncoder::pushLayers);
    connect(m_feed->movie(),&StationVideo::samples,encoder,&AirEncoder::pushVideoAudio);
    connect(m_feed->movie(),&StationVideo::flushAudio,encoder,&AirEncoder::flushVideoAudio);
    connect(encoder,&AirEncoder::meter,this,[this,encoder](AirMeter levels,int drops){
        if(encoder!=m_encoder && encoder!=m_preview)return;
        if(m_visualize) {
            const auto samples=encoder->takeVisual();
            if(!samples.isEmpty()) {
                QAudioFormat format;
                format.setSampleRate(48000);
                format.setChannelCount(2);
                format.setSampleFormat(QAudioFormat::Float);
                m_visual->receive(QAudioBuffer(samples,format));
            }
        }
        // Hold a brief overload for 1.5 seconds so a one-sample transient
        // remains visible. The bars themselves show the protected signal.
        m_peakHold=levels.overloaded?30:qMax(0,m_peakHold-1);
        m_levels=levels;
        if(encoder==m_encoder)m_drops=drops;
        emit meter();
    });
}

void Broadcast::releaseEncoder(AirEncoder *encoder) {
    disconnect(m_deck,nullptr,encoder,nullptr);
    disconnect(m_feed->movie(),nullptr,encoder,nullptr);
    connect(encoder,&QThread::finished,encoder,&QObject::deleteLater);
    encoder->finish();
    if(encoder->isFinished())encoder->deleteLater();
    m_visual->listen(false);
    m_levels={};
    m_peakHold=0;
    emit meter();
}

void Broadcast::previewAudio(bool enabled) {
    if(enabled && !active() && !m_preview) {
        // No codecs, sockets or credentials. Meter the same PCM path only
        // while the desk is visible and a source is running.
        m_preview=new AirEncoder(0,0,0,false,this);
        attachAudio(m_preview);
        m_preview->start();
    }else if(!enabled && m_preview) {
        releaseEncoder(std::exchange(m_preview,nullptr));
    }
}

bool Broadcast::start(int height,int bitrate,const QString &station) {
    if(active() || m_loading)return false;
    bool radio=false,video=false,x=false;
    for(auto *c:m_channels){
        if(c->busy())return false;
        if(!c->selected())continue;
        if(!c->configured())return false;
        if(c->service()=="icecast")radio=true;
        else{video=true;x|=c->service()=="x";}
    }
    if(!radio && !video)return false;
    // A video being auditioned at the desk is never an implicit source
    // when starting an Icecast-only show.
    if(!video)m_feed->movie()->standby();
    if(video && ((height!=720 && height!=1080) || bitrate<1500 || bitrate>10000 || !m_feed->ready()))return false;
    m_station=station.trimmed().left(80);
    m_height=video?height:0;
    m_drops=0;
    m_error.clear();
    if(video && !m_feed->setOnAir(m_height)){
        m_error=tr("Video preview unavailable. Check the selected source.");
        emit changed();
        return false;
    }
    const auto adjustment=m_levels.adjustment;
    stopVoice();
    previewAudio(false);
    // X uses a three-second GOP, also within YouTube's four-second limit.
    auto *encoder=m_encoder=new AirEncoder(m_height,bitrate,x?3:2,radio,this,adjustment);
    attachAudio(encoder);
    setLocked(true);
    m_deck->setOnAir(true);
    connect(encoder,&AirEncoder::encoded,this,[this,encoder](bool radio,bool key,const QByteArray &packet){
        if(encoder!=m_encoder)return;
        encoder->acknowledge();
        for(auto *c:m_channels)if((c->service()=="icecast")==radio)c->packet(key,packet);
    });
    connect(encoder,&AirEncoder::problem,this,[this,encoder](const QString &message){
        if(encoder==m_encoder)failure(message);
    });
    if(video)encoder->pushImage(m_feed->image());
    encoder->start();
    m_clock.start();m_timer.start();
    for(auto *c:m_channels){
        c->resetStats();
        if(c->selected())c->launch();
        else c->end(true);
    }
    emit changed();
    emit tick();
    return true;
}

void Broadcast::clearError(){
    if(m_error.isEmpty())return;
    m_error.clear();
    emit changed();
}

void Broadcast::finishIfIdle(){
    if(!active())return;
    bool radio=false,video=false,ok=false;
    for(auto *c:m_channels)if(c->selected()){
        if(c->service()=="icecast")radio=true;
        else video=true;
        if(c->state()!="failed")ok=true;
    }
    if(!radio && !video)stop();
    else if(!ok)failure(tr("All destinations disconnected. Check the connection details and try again."));
    else if(!video && m_height){
        m_height=0;
        m_encoder->stopVideo();
        m_feed->setOnAir(0);
        emit changed();
    }else if(!radio)m_encoder->stopRadio();
}

void Broadcast::failure(const QString &message){
    m_error=message;
    finish(false);
    emit failed(message);
}

void Broadcast::stop(){
    if(active())finish(true);
}

void Broadcast::finish(bool reset) {
    auto *encoder=m_encoder;
    m_encoder=nullptr;
    closeInputs();
    m_timer.stop();
    for(auto *c:m_channels)c->end(reset);
    if(encoder){
        releaseEncoder(encoder);
        m_deck->setOnAir(false);
    }
    m_feed->setOnAir(0);
    setLocked(false);
    emit tick();emit changed();
}
