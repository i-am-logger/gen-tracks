#pragma once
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
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(ProgramFeed *feed READ feed CONSTANT)
    Q_MOC_INCLUDE("programfeed.h")
public:
    Broadcast(Spectrum *spectrum,Equalizer *eq,QObject *parent=nullptr, const QString &program={});
    ~Broadcast() override;
    QList<Destination *> channels()const{return m_channels;}
    bool loading()const{return m_loading;}
    bool keyringUnavailable()const{return m_keyringUnavailable;}
    bool active()const{return m_encoder!=nullptr;}
    bool video()const{return active() && m_height;}
    int liveCount()const;
    int elapsed()const{return active()?int(m_clock.elapsed()/1000):0;}
    int drops()const{return m_drops;}
    double left()const{return m_left;}
    double right()const{return m_right;}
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
    void failed(QString text);
private:
    friend class Destination;
    QProcess *newWorker(QObject *owner,const QJsonObject &request);
    void finishIfIdle();
    void failure(const QString &reason);
    void finish(bool reset);
    void checkProfiles(const QJsonArray &profiles);
    QString m_program,m_station,m_error;
    QList<Destination*> m_channels;
    Spectrum *m_spectrum;
    Equalizer *m_eq;
    ProgramFeed *m_feed;
    AirEncoder *m_encoder=nullptr;
    QTimer m_timer;
    QElapsedTimer m_clock;
    int m_height=0,m_drops=0;
    double m_left=0,m_right=0;
    bool m_loading=false,m_loaded=false,m_keyringUnavailable=false;
};
