#include "equalizer.h"
#include "airmix.h"
#include "spectrum.h"

#include <QAudioBuffer>
#include <QAudioDevice>
#include <QAudioSink>
#include <QCoreApplication>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMediaDevices>
#include <QProcess>
#include <QSocketNotifier>
#include <cmath>
#include <cstring>
#include <fcntl.h>
#include <unistd.h>

namespace {
constexpr int frameSize=2*sizeof(float);
// Buffer at most half a second before filtering. Only the small sink buffer
// after the filters adds latency to a fader change.
constexpr int cacheBytes=ToneFilter::rate*frameSize/2;
constexpr int startup=ToneFilter::rate*frameSize/8;
constexpr int interval=48;
constexpr double limit=0.93;

double dbValue(double value) {
    return std::isfinite(value)?qBound(-12.,value,12.):0.;
}

float protect(double sample) {
    if (!std::isfinite(sample)) return 0;
    const double mag=std::abs(sample);
    if (mag<=limit) return float(sample);
    // Round off peaks gently when a boost would push past digital full scale.
    return float(std::copysign(limit+(1.-limit)*std::tanh((mag-limit)/(1.-limit)),sample));
}
}

void ToneFilter::Band::set(int i, double db) {
    constexpr double hz[]={31.25,62.5,125,250,500,1000,2000,4000,8000,16000};
    const double w=6.283185307179586*hz[i]/rate;
    const double a=std::pow(10.,db/40.);
    const double alpha=std::sin(w)/(2.*std::sqrt(2.));
    const double norm=1./(1.+alpha/a);
    b0=(1.+alpha*a)*norm;
    b1=a1=-2.*std::cos(w)*norm;
    b2=(1.-alpha*a)*norm;
    a2=(1.-alpha/a)*norm;
}

double ToneFilter::Band::apply(int channel, double x) {
    auto &h=history[channel];
    const double y=b0*x+b1*h.x1+b2*h.x2-a1*h.y1-a2*h.y2;
    h.x2=h.x1;
    h.x1=x;
    h.y2=h.y1;
    h.y1=std::abs(y)<1.e-24?0.:y;
    return h.y1;
}

void ToneFilter::configure(const Gains &gains, double preamp) {
    for (int i=0;i<bands;++i) m_goal[i]=dbValue(gains[i]);
    m_target=dbValue(preamp);
    // Retain input/output history across changes and ramp the gain in dB.
    m_transition=24;
    m_remaining=0;
}

void ToneFilter::update() {
    const double fraction=1./m_transition;
    m_db+=(m_target-m_db)*fraction;
    m_scale=std::pow(10.,m_db/20.);
    m_flat=m_db==0.;
    for (int i=0;i<bands;++i) {
        m_gains[i]+=(m_goal[i]-m_gains[i])*fraction;
        m_bank[i].set(i,m_gains[i]);
        m_flat=m_flat && m_gains[i]==0.;
    }
    if (m_flat) m_bank={};
    --m_transition;
}

void ToneFilter::reset() {
    m_bank={};
    m_transition=1;
    update();
    m_remaining=0;
}

void ToneFilter::process(float *samples, int frames) {
    while (frames>0) {
        if (m_remaining==0) {
            if (m_transition) update();
            m_remaining=interval;
        }
        if (m_flat && !m_transition) return;
        const int count=qMin(m_remaining,frames);
        for (int i=0;i<2*count;++i) {
            double x=std::isfinite(samples[i])?samples[i]:0.;
            for (auto &band:m_bank) x=band.apply(i%2,x);
            samples[i]=protect(x*m_scale);
        }
        samples+=count*2;
        m_remaining-=count;
        frames-=count;
    }
}

Equalizer::Equalizer(Spectrum *spectrum, QObject *parent)
    :QIODevice(parent), m_spectrum(spectrum) {
    m_format.setSampleRate(ToneFilter::rate);
    m_format.setChannelCount(2);
    m_format.setSampleFormat(QAudioFormat::Float);
    m_pace.setTimerType(Qt::PreciseTimer);
    m_pace.setInterval(10);
    connect(&m_pace,&QTimer::timeout,this,&Equalizer::advance);
    m_retry.setSingleShot(true);
    m_retry.setInterval(1500);
    connect(&m_retry,&QTimer::timeout,this,&Equalizer::refreshMonitor);
}

Equalizer::~Equalizer() {
    halt();
    // The window has closed and its event loop may already be gone. Reap
    // any just-terminated child before Qt destroys the process object.
    // Pausing, seeking and changing tracks always release it asynchronously.
    for (auto *job:findChildren<QProcess *>(QString(),Qt::FindDirectChildrenOnly)) {
        if (job->state()!=QProcess::NotRunning) {
            job->kill();
            job->waitForFinished(500);
        }
    }
}

void Equalizer::configure(const QVariantList &values, double preamp, bool enabled) {
    ToneFilter::Gains gains{};
    if (enabled && values.size()==ToneFilter::bands)
        for (int i=0;i<ToneFilter::bands;++i) gains[i]=values[i].toDouble();
    m_filter.configure(gains,enabled?preamp:0.);
}

void Equalizer::setLevel(double volume) {
    m_volume=qBound(0.,volume,1.);
    if (m_sink) m_sink->setVolume(m_volume*m_volume);
}

// A live pad has its own decoder and monitor. Make room for it on the
// local music copy only, after sending the clean stems to the encoder.
void Equalizer::lowerForVoice(double depth,int milliseconds) {
    const auto target=AirSettings::gainUnderSpeech(depth);
    if(target==m_localTarget)return;
    m_localTarget=target;
    m_localRamp=std::max(1,milliseconds*(ToneFilter::rate/1000));
    m_localStep=(target-m_localMusic)/m_localRamp;
    if(!m_running){m_localMusic=target;m_localRamp=0;}
}

QAudioDevice Equalizer::selectedDevice() const {
    if(m_monitorId.isEmpty())return QMediaDevices::defaultAudioOutput();
    for(const auto &output:QMediaDevices::audioOutputs())
        if(output.id().toBase64()==m_monitorId.toLatin1())return output;
    // A pinned pair of headphones must not silently become the speakers.
    return {};
}

bool Equalizer::supported() const {
    if(m_onAir)return true;
    const auto device=selectedDevice();
    return !device.isNull() && device.isFormatSupported(m_format);
}

void Equalizer::watchMonitors() {
    if(m_devices)return;
    m_devices=new QMediaDevices(this);
    connect(m_devices,&QMediaDevices::audioOutputsChanged,this,&Equalizer::refreshMonitor);
    refreshMonitor();
}

void Equalizer::setMonitorId(const QString &id) {
    if(id==m_monitorId || id.size()>4096)return;
    m_monitorId=id;
    if(m_devices)refreshMonitor();
    emit monitorIdChanged();
}

void Equalizer::closeMonitor() {
    m_retry.stop();
    if(m_sink) {
        m_sink->disconnect(this);
        m_sink->reset();
        m_sink->deleteLater();
        m_sink=nullptr;
    }
    m_connectedId.clear();
    m_monitorPcm.clear();
}

void Equalizer::monitorError() {
    closeMonitor();
    m_available=false;
    emit monitorsChanged();
    if(m_onAir)m_retry.start();
    else fail(tr("The audio output stopped. Check your playback device."));
}

void Equalizer::refreshMonitor() {
    m_monitors.clear();
    for(const auto &output:QMediaDevices::audioOutputs()) {
        if(output.isFormatSupported(m_format))
            m_monitors.append(QVariantMap{{"key",QString::fromLatin1(output.id().toBase64())},
                                         {"label",output.description()}});
    }
    const auto device=selectedDevice();
    m_available=!device.isNull() && device.isFormatSupported(m_format);
    if(m_sink && (!m_available || m_connectedId!=device.id()))closeMonitor();
    emit monitorsChanged();
    if(!isOpen() || m_sink)return;
    if(!m_available) {
        if(!m_onAir)fail(m_monitorId.isEmpty()?tr("No audio output is available."):
            tr("Reconnect your monitor or choose another output in Broadcast."));
        return;
    }
    m_retry.stop();
    m_connectedId=device.id();
    m_sink=new QAudioSink(device,m_format,this);
    m_sink->setBufferSize(ToneFilter::rate*frameSize/12);
    setLevel(m_volume);
    connect(m_sink,&QAudioSink::stateChanged,this,[this](QAudio::State state) {
        if (!m_sink || sender()!=m_sink) return;
        if (state==QAudio::StoppedState && m_sink->error()!=QAudio::NoError)
            monitorError();
        else if (state==QAudio::IdleState) complete();
    }, Qt::QueuedConnection);
    if(m_running && !m_held)startMonitor();
}

void Equalizer::startMonitor() {
    if(!m_sink)return;
    m_sink->start(this);
    // An open failure can leave a new sink stopped without a transition.
    // As with stateChanged, handle this outside the audio backend's stack.
    if(m_sink->state()==QAudio::StoppedState && m_sink->error()!=QAudio::NoError) {
        QTimer::singleShot(0,m_sink,[this,sink=m_sink]{
            if(sink==m_sink && sink->state()==QAudio::StoppedState)monitorError();
        });
    }
}

void Equalizer::setOnAir(bool active) {
    if(active==m_onAir)return;
    m_onAir=active;
    if(active) {
        if(m_running && !m_held)startClock();
    }else{
        m_pace.stop();
        m_retry.stop();
        if(!isOpen())return;
        if(!m_sink)monitorError();
        else if(m_running && !m_held) {
            emit readyRead();
            complete();
        }
    }
}

bool Equalizer::playFile(const QString &path, double seconds, bool speech) {
    const auto ok=playDj(path,seconds,{});
    m_speech=ok&&speech;
    return ok;
}

bool Equalizer::playDj(const QString &path, double seconds, const QVariantMap &request) {
    halt();
    if (request.isEmpty() && !QFileInfo(path).isFile()) {
        fail(tr("The audio file is unavailable."));
        return false;
    }
    watchMonitors();
    if (!supported()) {
        fail(m_monitorId.isEmpty()?tr("The equalizer needs a stereo audio output at 48 kHz. Check your output or turn off the equalizer."):
            tr("Reconnect your monitor or choose another output in Broadcast."));
        return false;
    }
    int files[2];
    if (::pipe2(files,O_CLOEXEC)!=0) {
        fail(tr("Could not open an audio stream."));
        return false;
    }
    m_fd=files[0];
    const int writer=files[1];
    if (::fcntl(m_fd,F_SETFL,O_NONBLOCK)<0) {
        ::close(writer);
        fail(tr("Could not open an audio stream."));
        return false;
    }
    m_start=m_position=std::max(0.,seconds);
    m_speech=false;
    m_mixing=!request.isEmpty();
    m_radio=m_mixing&&request.value("radio").toBool();
    m_filter.reset();
    emit positionChanged();
    open(QIODevice::ReadOnly|QIODevice::Unbuffered);
    refreshMonitor();
    if(!isOpen()){::close(writer);return false;}
    m_notifier=new QSocketNotifier(m_fd,QSocketNotifier::Read,this);
    connect(m_notifier,&QSocketNotifier::activated,this,&Equalizer::fill);
    auto *job=m_process=new QProcess(this);
    job->setProcessChannelMode(QProcess::ForwardedOutputChannel);
    // Use the pipe directly so a stalled reader backpressures the decoder, even
    // if the Qt event loop is busy. Keep all allocations in the parent.
    job->setChildProcessModifier([writer,job]{
        if (::dup2(writer,STDOUT_FILENO)<0) job->failChildProcessModifier("audio pipe",errno);
    });
    connect(job,&QProcess::readyReadStandardError,this,[this,job]{
        if (m_process==job) readEvents();
    });
    connect(job,&QProcess::errorOccurred,this,[this,job](QProcess::ProcessError){
        if (m_process==job) fail(job->errorString());
    },Qt::QueuedConnection);
    connect(job,&QProcess::finished,this,[this,job](int code,QProcess::ExitStatus status){
        if (m_process!=job) return;
        if (code || status!=QProcess::NormalExit) {
            fail(m_mixing?tr("Auto DJ could not play this recording. Check the audio file or try another track."):
                 m_log.trimmed().isEmpty()?tr("Could not decode this recording."):QString::fromUtf8(m_log.trimmed()));
            return;
        }
        readEvents();
        m_decoded=true;
        fill();
        complete();
    });
    if(m_mixing){
        job->start(m_program.isEmpty()?QCoreApplication::applicationFilePath():m_program,{"--auto-dj-worker"});
        auto config=request;
        config["offset"]=m_start;
        djCommand(config);
    }else{
        job->start("ffmpeg",{"-nostdin","-hide_banner","-loglevel","error",
            "-threads","1","-filter_threads","1","-protocol_whitelist","file,pipe",
            "-ss",QString::number(m_start,'f',6),"-i",QFileInfo(path).absoluteFilePath(),
            "-vn","-sn","-dn","-map","0:a:0","-ac","2","-ar",QString::number(ToneFilter::rate),
            "-f","f32le","pipe:1"}, QIODevice::ReadOnly);
    }
    ::close(writer);
    return true;
}

void Equalizer::djCommand(const QVariantMap &command){
    if(!m_mixing || !m_process || m_process->state()==QProcess::NotRunning)return;
    m_process->write(QJsonDocument::fromVariant(command).toJson(QJsonDocument::Compact)+"\n");
}

// A single track can be reopened at its cursor after pausing. During a
// blend, hold both decoder pipes at the exact same sample instead.
bool Equalizer::holdBlend(bool interruption){
    if(!m_mixing || (!interruption && !m_dj.value("fading").toBool() && !m_dj.value("voice").toLongLong()))return false;
    m_held=true;
    m_pace.stop();
    if(m_sink)m_sink->suspend();
    return true;
}

bool Equalizer::resumeBlend(){
    if(!m_mixing || !m_held)return false;
    m_held=false;
    if(m_onAir)startClock();
    if(m_sink) {
        if(m_sink->state()==QAudio::StoppedState)startMonitor();
        else m_sink->resume();
    }
    return true;
}

void Equalizer::readEvents(){
    m_log+=m_process->readAllStandardError();
    if(!m_mixing){m_log=m_log.right(2048);return;}
    for(auto end=m_log.indexOf('\n');end>=0;end=m_log.indexOf('\n')){
        const auto event=QJsonDocument::fromJson(m_log.first(end)).object();
        m_log.remove(0,end+1);
        if(event["id"].toInteger()>0 && event["at"].toInteger(-1)>=0)
            m_events.append(event.toVariantMap());
    }
    if(m_log.size()>8192)m_log.clear();
}

// The second deck may be prepared well ahead of the audio device. Apply
// metadata changes only when the corresponding samples reach the listener.
void Equalizer::deliverEvents(qint64 played){
    while(!m_events.isEmpty() && m_events.first().value("at").toLongLong()<=played){
        const auto prior=m_dj.value("id").toLongLong();
        m_dj=m_events.takeFirst();
        m_speed=m_dj.value("speed").toDouble();
        m_start=m_dj.value("offset").toDouble()-m_speed*m_dj.value("at").toLongLong()/ToneFilter::rate;
        const auto id=m_dj.value("id").toLongLong();
        const bool pass=m_dj.value("pass").toBool();
        m_position=m_start+double(played)*m_speed/ToneFilter::rate;
        emit djChanged();
        if(id!=prior||pass)emit handoff(id,pass,!prior);
        emit positionChanged();
    }
}

void Equalizer::releasePipe() {
    if (m_notifier) {
        m_notifier->setEnabled(false);
        m_notifier->deleteLater();
        m_notifier=nullptr;
    }
    if (m_fd>=0) ::close(m_fd);
    m_fd=-1;
}

void Equalizer::halt() {
    m_pace.stop();
    m_held=false;
    m_localMusic=m_localTarget;
    m_localRamp=0;
    closeMonitor();
    releasePipe();
    if (m_process) {
        m_process->disconnect(this);
        if (m_process->state()==QProcess::NotRunning) m_process->deleteLater();
        else {
            connect(m_process,&QProcess::finished,m_process,&QObject::deleteLater);
            m_process->kill();
        }
        m_process=nullptr;
    }
    if (isOpen()) close();
    m_frames=0;
    m_data.clear();
    m_log.clear();
    m_decoded=m_pending=m_running=false;
    m_speed=1;
    m_mixing=false;
    m_events.clear();
    if(!m_dj.isEmpty()){m_dj.clear();emit djChanged();}
}

void Equalizer::fill() {
    if (m_fd<0) return;
    char data[16384];
    while (inputBytes()<cacheBytes) {
        const auto n=::read(m_fd,data,sizeof(data));
        if (n>0) m_data.append(data,n);
        else if (!n) { releasePipe(); break; }
        else if (errno==EAGAIN) break;
        else if (errno!=EINTR) { fail(tr("Could not decode this recording.")); return; }
    }
    if (m_notifier) m_notifier->setEnabled(inputBytes()<cacheBytes);
    if (!m_running && (inputBytes()>=startup || (m_fd<0 && inputBytes()))) {
        m_running=true;
        if(m_onAir)startClock();
        startMonitor();
        emit started();
    } else if (!m_onAir && m_running && bytesAvailable()) emit readyRead();
}

qint64 Equalizer::inputBytes() const {
    return m_data.size()/(m_radio?5*int(sizeof(float)):frameSize)*frameSize;
}

qint64 Equalizer::bytesAvailable() const {
    return m_monitorPcm.size()+(m_onAir?0:inputBytes());
}

qint64 Equalizer::render(char *data,qint64 size) {
    const qint64 bytes=qMin(size,inputBytes())/frameSize*frameSize;
    if (!bytes) return 0;
    const int frames=int(bytes/frameSize);
    auto *pcm=reinterpret_cast<float *>(data);
    QByteArray cues;
    if(m_radio){
        // The radio worker sends stereo music, stereo voice and a per-frame
        // reduction. Keep them aligned through arbitrary pipe read sizes.
        cues.resize(frames*3*sizeof(float));
        const char *raw=m_data.constData();
        for(int i=0;i<frames;++i){
            std::memcpy(pcm+2*i,raw+5*i*sizeof(float),frameSize);
            std::memcpy(cues.data()+3*i*sizeof(float),raw+(5*i+2)*sizeof(float),3*sizeof(float));
        }
        m_data.remove(0,frames*5*sizeof(float));
    }else{
        std::memcpy(data,m_data.constData(),bytes);
        m_data.remove(0,bytes);
    }
    m_filter.process(pcm,frames);
    if(receivers(SIGNAL(programLayers(QByteArray,QByteArray)))) {
        if(m_speech){
            // An ordinary spoken queue item owns its full time slot. Give
            // it the same voice meter and clean level as a scheduled break.
            cues.resize(frames*3*sizeof(float));
            auto *lane=reinterpret_cast<float *>(cues.data());
            for(int i=0;i<frames;++i){
                lane[3*i]=pcm[2*i];lane[3*i+1]=pcm[2*i+1];lane[3*i+2]=0;
            }
            emit programLayers(QByteArray(bytes,0),cues);
        }else emit programLayers(QByteArray(data,bytes),cues);
    }
    if(!m_speech&&(m_radio||m_localMusic!=1.||m_localRamp)){
        const auto *lane=m_radio?reinterpret_cast<const float *>(cues.constData()):nullptr;
        for(int i=0;i<frames;++i){
            if(m_localRamp)m_localMusic=--m_localRamp?m_localMusic+m_localStep:m_localTarget;
            const auto scale=lane?std::min(m_localMusic,1.-lane[i*3+2]):m_localMusic;
            if(scale==1. && (!lane||(!lane[i*3] && !lane[i*3+1])))continue;
            for(int c=0;c<2;++c)pcm[i*2+c]=protect(pcm[i*2+c]*scale+(lane?lane[i*3+c]:0.));
        }
    }
    // The broadcast tap is post-EQ and independent of speaker volume.
    if (receivers(SIGNAL(programAudio(QByteArray)))) emit programAudio(QByteArray(data,bytes));
    m_frames+=bytes/frameSize;
    if (m_visualize && m_spectrum) m_spectrum->receive(QAudioBuffer(QByteArray(data,bytes),m_format));
    return bytes;
}

void Equalizer::startClock() {
    m_origin=m_frames;
    m_clock.start();
    m_pace.start();
}

void Equalizer::advance() {
    if(!m_onAir || !m_running || m_held)return;
    // Count elapsed samples, not timer callbacks. A slow or disconnected
    // monitor may only discard its own copy, never pace the program.
    const auto elapsed=m_clock.elapsed()*(ToneFilter::rate/1000);
    auto due=m_origin+elapsed-m_frames;
    constexpr int maximum=ToneFilter::rate/5;
    if(due>maximum) {
        m_origin-=due-maximum;
        due=maximum;
    }
    if(due>0 && inputBytes()) {
        QByteArray block(qMin(due*frameSize,inputBytes()),Qt::Uninitialized);
        render(block.data(),block.size());
        if(m_sink) {
            constexpr int cap=ToneFilter::rate*frameSize/8;
            m_monitorPcm.append(block);
            if(m_monitorPcm.size()>cap)m_monitorPcm.remove(0,m_monitorPcm.size()-cap);
            emit readyRead();
        }
    }
    pump();
}

qint64 Equalizer::readData(char *data,qint64 size) {
    // Drain any queued monitor samples before returning to normal playback.
    qint64 bytes=qMin(size,qint64(m_monitorPcm.size()))/frameSize*frameSize;
    if(bytes) {
        std::memcpy(data,m_monitorPcm.constData(),bytes);
        m_monitorPcm.remove(0,bytes);
    }
    if(m_onAir)return bytes;
    bytes+=render(data+bytes,size-bytes);
    if(!bytes)return 0;
    // An audio backend can call readData while pumping its ring buffer.
    // Notify QML after that stack unwinds so a track change is safe.
    if (!m_pending) {
        m_pending=true;
        QMetaObject::invokeMethod(this,&Equalizer::pump,Qt::QueuedConnection);
    }
    return bytes;
}

void Equalizer::pump() {
    m_pending=false;
    if (!m_running || m_held || (!m_sink && !m_onAir)) return;
    if (m_notifier && !m_notifier->isEnabled() && inputBytes()<cacheBytes/2)
        m_notifier->setEnabled(true);
    const qint64 pending=m_onAir?0:qMax<qint64>(0,m_sink->bufferSize()-m_sink->bytesFree()+m_monitorPcm.size())/frameSize;
    const auto played=qMax<qint64>(0,m_frames-pending);
    if(m_mixing) deliverEvents(played);
    const double pos=m_start+double(played)*m_speed/ToneFilter::rate;
    if (pos>=m_position+.025) {
        m_position=pos;
        emit positionChanged();
    }
    complete();
}

void Equalizer::complete() {
    if (!m_decoded || m_fd>=0 || inputBytes() || m_held) return;
    if (!m_onAir && (!m_sink || bytesAvailable() || (m_running && m_sink->state()!=QAudio::IdleState))) return;
    if (!m_frames) { fail(tr("Could not decode this recording.")); return; }
    if(m_mixing) deliverEvents(m_frames);
    m_position=m_start+double(m_frames)*m_speed/ToneFilter::rate;
    halt();
    emit positionChanged();
    emit ended();
}

void Equalizer::fail(const QString &message) {
    halt();
    emit failure(message);
}
