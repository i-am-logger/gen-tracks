#pragma once
#include "airinputs.h"
#include <QElapsedTimer>
#include <QImage>
#include <QJsonObject>
#include <QPointer>
#include <QProcess>
#include <QTimer>

class AirEncoder;
class ProgramFeed;
class Equalizer;
class Spectrum;
class Broadcast;

class Destination final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString service READ service CONSTANT)
    Q_PROPERTY(QString endpoint READ endpoint NOTIFY changed)
    Q_PROPERTY(QString user READ user NOTIFY changed)
    Q_PROPERTY(bool remembered READ remembered NOTIFY changed)
    Q_PROPERTY(bool configured READ configured NOTIFY changed)
    Q_PROPERTY(bool selected READ selected WRITE setSelected NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(qint64 bytes READ bytes NOTIFY changed)
    Q_PROPERTY(int retries READ retries NOTIFY changed)
public:
    Destination(QString service,Broadcast *parent);
    QString service()const{return m_service;}
    QString endpoint()const{return m_address;}
    QString user()const{return m_user;}
    bool remembered()const{return m_stored && m_secret.isEmpty();}
    bool configured()const{return !m_address.isEmpty();}
    bool selected()const{return m_selected;}
    bool busy()const{return m_busy;}
    QString state()const{return m_state;}
    QString error()const{return m_error;}
    qint64 bytes()const{return m_total+m_sent;}
    int retries()const{return m_attempt;}
    void setSelected(bool value);
    Q_INVOKABLE void configure(const QString &address,const QString &user,const QString &secret,bool remember);
    Q_INVOKABLE void forget();
    Q_INVOKABLE void retry();
    Q_INVOKABLE void disconnectStream();
signals:
    void changed();
    void saved(bool removed);
private:
    friend class Broadcast;
    void edit(QJsonObject account,bool remember,bool remove);
    void launch();
    void readStatus();
    void failed(const QString &code);
    void end(bool clear);
    void packet(bool key,const QByteArray &packet);
    void discardProcess(bool graceful);
    void resetStats();
    QString m_service,m_address,m_user,m_secret,m_state="idle",m_error;
    Broadcast *m_owner;
    QProcess *m_process=nullptr;
    QTimer m_retry,m_timeout;
    bool m_selected=false,m_stored=false,m_busy=false,m_ready=false,m_needKey=true;
    int m_attempt=0;
    qint64 m_total=0,m_sent=0;
    QElapsedTimer m_connected;
};

class Broadcast final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QList<Destination*> channels READ channels CONSTANT)
    Q_PROPERTY(bool loading READ loading NOTIFY changed)
    Q_PROPERTY(bool keyringUnavailable READ keyringUnavailable NOTIFY changed)
    Q_PROPERTY(bool active READ active NOTIFY changed)
    Q_PROPERTY(bool video READ video NOTIFY changed)
    Q_PROPERTY(int liveCount READ liveCount NOTIFY changed)
    Q_PROPERTY(int elapsed READ elapsed NOTIFY tick)
    Q_PROPERTY(int drops READ drops NOTIFY tick)
    Q_PROPERTY(double left READ left NOTIFY meter)
    Q_PROPERTY(double right READ right NOTIFY meter)
    Q_PROPERTY(bool overloaded READ overloaded NOTIFY meter)
    Q_PROPERTY(bool silent READ silent NOTIFY meter)
    Q_PROPERTY(double reduction READ reduction NOTIFY meter)
    Q_PROPERTY(double adjustment READ adjustment NOTIFY meter)
    Q_PROPERTY(double musicPeak READ musicPeak NOTIFY meter)
    Q_PROPERTY(double micPeak READ micPeak NOTIFY meter)
    Q_PROPERTY(double desktopPeak READ desktopPeak NOTIFY meter)
    Q_PROPERTY(double ducking READ ducking NOTIFY meter)
    Q_PROPERTY(AirInputs *inputs READ inputs CONSTANT)
    Q_PROPERTY(Equalizer *deck READ deck CONSTANT)
    Q_MOC_INCLUDE("equalizer.h")
    Q_PROPERTY(Spectrum *spectrum READ spectrum CONSTANT)
    Q_MOC_INCLUDE("spectrum.h")
    Q_PROPERTY(double musicGain READ musicGain WRITE setMusicGain NOTIFY mixChanged)
    Q_PROPERTY(bool musicMuted READ musicMuted WRITE setMusicMuted NOTIFY mixChanged)
    Q_PROPERTY(bool lowerMusic READ lowerMusic WRITE setLowerMusic NOTIFY mixChanged)
    Q_PROPERTY(bool autoDuck READ autoDuck WRITE setAutoDuck NOTIFY mixChanged)
    Q_PROPERTY(bool duckDesktop READ duckDesktop WRITE setDuckDesktop NOTIFY mixChanged)
    Q_PROPERTY(double duckAmount READ duckAmount WRITE setDuckAmount NOTIFY mixChanged)
    Q_PROPERTY(int threshold READ threshold WRITE setThreshold NOTIFY mixChanged)
    Q_PROPERTY(int attack READ attack WRITE setAttack NOTIFY mixChanged)
    Q_PROPERTY(int release READ release WRITE setRelease NOTIFY mixChanged)
    Q_PROPERTY(double voiceGain READ voiceGain WRITE setVoiceGain NOTIFY mixChanged)
    Q_PROPERTY(double voicePeak READ voicePeak NOTIFY meter)
    Q_PROPERTY(double videoPeak READ videoPeak NOTIFY meter)
    Q_PROPERTY(int voiceId READ voiceId NOTIFY voiceChanged)
    Q_PROPERTY(bool privateVoice READ privateVoice NOTIFY voiceChanged)
    Q_PROPERTY(double voicePosition READ voicePosition NOTIFY voiceTime)
    Q_PROPERTY(double streamGain READ streamGain WRITE setStreamGain NOTIFY mixChanged)
    Q_PROPERTY(bool streamMuted READ streamMuted WRITE setStreamMuted NOTIFY mixChanged)
    Q_PROPERTY(bool autoLevel READ autoLevel WRITE setAutoLevel NOTIFY mixChanged)
    Q_PROPERTY(bool locked READ locked WRITE setLocked NOTIFY mixChanged)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(ProgramFeed *feed READ feed CONSTANT)
    Q_MOC_INCLUDE("programfeed.h")
public:
    explicit Broadcast(Equalizer *monitor,QObject *parent=nullptr, const QString &program={});
    ~Broadcast() override;
    QList<Destination *> channels()const{return m_channels;}
    bool loading()const{return m_loading;}
    bool keyringUnavailable()const{return m_keyringUnavailable;}
    bool active()const{return m_encoder!=nullptr;}
    bool video()const{return active() && m_height;}
    int liveCount()const;
    int elapsed()const{return active()?int(m_clock.elapsed()/1000):0;}
    int drops()const{return m_drops;}
    double left()const{return m_levels.left;}
    double right()const{return m_levels.right;}
    bool overloaded()const{return m_peakHold>0;}
    bool silent()const{return active() && !streamMuted() && m_levels.silent;}
    double reduction()const{return m_levels.reduction;}
    double adjustment()const{return m_levels.adjustment;}
    double musicPeak()const{return m_levels.music;}
    double micPeak()const{return m_levels.mic;}
    double desktopPeak()const{return m_levels.desktop;}
    double ducking()const{return m_levels.ducking;}
    AirInputs *inputs(){return &m_inputs;}
    Spectrum *spectrum()const{return m_visual;}
    Equalizer *deck()const{return m_deck;}
    Q_INVOKABLE void visualize(bool enabled);
    double musicGain()const{return m_settings.musicGain;}
    bool musicMuted()const{return m_settings.musicMuted;}
    bool lowerMusic()const{return m_settings.lowerMusic;}
    bool autoDuck()const{return m_settings.autoDuck;}
    bool duckDesktop()const{return m_settings.duckDesktop;}
    double duckAmount()const{return m_settings.duckAmount;}
    Q_INVOKABLE double musicPercent(double depth)const;
    Q_INVOKABLE double musicReduction(double percent)const;
    int threshold()const{return m_settings.threshold;}
    int attack()const{return m_settings.attack;}
    int release()const{return m_settings.release;}
    double voiceGain()const{return m_settings.voiceGain;}
    double voicePeak()const{return m_levels.voice;}
    double videoPeak()const{return m_levels.video;}
    int voiceId()const{return m_voiceId;}
    bool privateVoice()const{return m_privateVoice;}
    double voicePosition()const;
    void setAttack(int value);
    void setRelease(int value);
    void setVoiceGain(double value);
    Q_INVOKABLE void monitorVolume(double volume);
    Q_INVOKABLE void previewVolume(double volume);
    Q_INVOKABLE bool playVoice(int id,const QString &file,bool headphones);
    Q_INVOKABLE void stopVoice();
    void setMusicGain(double value);
    void setMusicMuted(bool muted);
    void setLowerMusic(bool lower);
    void setAutoDuck(bool enabled);
    void setDuckDesktop(bool enabled);
    void setDuckAmount(double value);
    void setThreshold(int value);
    Q_INVOKABLE void closeInputs();
    double streamGain()const{return m_settings.gain;}
    bool streamMuted()const{return m_settings.muted;}
    bool autoLevel()const{return m_settings.autoLevel;}
    bool locked()const{return m_locked;}
    void setStreamGain(double value);
    void setStreamMuted(bool muted);
    void setAutoLevel(bool enabled);
    void setLocked(bool locked);
    Q_INVOKABLE void previewAudio(bool enabled);
    QString error()const{return m_error;}
    ProgramFeed *feed()const{return m_feed;}
    Q_INVOKABLE void loadProfiles(bool retry=false);
    Q_INVOKABLE bool start(int height,int bitrate,const QString &station);
    Q_INVOKABLE void stop();
    Q_INVOKABLE void clearError();
signals:
    void changed();
    void tick();
    void meter();
    void mixChanged();
    void voiceChanged();
    void voiceTime();
    void voiceEnded(int id);
    void failed(QString text);
private:
    friend class Destination;
    QProcess *newWorker(QObject *owner,const QJsonObject &request);
    void finishIfIdle();
    void failure(const QString &reason);
    void finish(bool reset);
    void checkProfiles(const QJsonArray &profiles);
    void updateMix();
    void endVoice(bool discard);
    void attachAudio(AirEncoder *encoder);
    void releaseEncoder(AirEncoder *encoder);
    QString m_program,m_station,m_error;
    QList<Destination*> m_channels;
    Spectrum *m_visual;
    Equalizer *m_monitor,*m_deck;
    Equalizer *m_voice;
    int m_voiceId=0;
    double m_monitorVolume=.72,m_previewVolume=.72;
    bool m_privateVoice=false;
    ProgramFeed *m_feed;
    AirEncoder *m_encoder=nullptr,*m_preview=nullptr;
    QTimer m_timer;
    QElapsedTimer m_clock;
    int m_height=0,m_drops=0;
    AirSettings m_settings;
    AirInputs m_inputs;
    AirMeter m_levels;
    int m_peakHold=0;
    bool m_locked=false;
    bool m_visualize=false;
    bool m_loading=false,m_loaded=false,m_keyringUnavailable=false;
};
