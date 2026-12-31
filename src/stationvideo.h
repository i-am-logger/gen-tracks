#pragma once
#include <QAudioDevice>
#include <QElapsedTimer>
#include <QImage>
#include <QObject>
#include <QTimer>
#include <QUrl>
#include <QVideoFrame>

class QMediaPlayer;

// A video source for the broadcast desk. A replacement decodes privately
// until it has a real picture. No URLs, audio or playback state are saved.
class StationVideo final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool loaded READ loaded NOTIFY changed)
    Q_PROPERTY(bool loading READ loading NOTIFY changed)
    Q_PROPERTY(QString name READ name NOTIFY changed)
    Q_PROPERTY(bool playing READ playing NOTIFY changed)
    Q_PROPERTY(bool hasAudio READ hasAudio NOTIFY changed)
    Q_PROPERTY(bool sound READ sound WRITE setSound NOTIFY changed)
    Q_PROPERTY(bool loop READ loop WRITE setLoop NOTIFY changed)
    Q_PROPERTY(bool fill READ fill WRITE setFill NOTIFY changed)
    Q_PROPERTY(double gain READ gain WRITE setGain NOTIFY gainChanged)
    Q_PROPERTY(double position READ position NOTIFY timeChanged)
    Q_PROPERTY(double duration READ duration NOTIFY changed)
    Q_PROPERTY(bool seekable READ seekable NOTIFY changed)
public:
    explicit StationVideo(QObject *parent=nullptr);
    bool loaded()const{return m_player!=nullptr;}
    bool loading()const{return m_next!=nullptr;}
    QString name()const;
    bool playing()const;
    bool hasAudio()const;
    bool sound()const{return m_sound;}
    bool loop()const{return m_loop;}
    bool fill()const{return m_fill;}
    double gain()const{return m_gain;}
    double position()const;
    double duration()const;
    bool seekable()const;
    void setSound(bool value);
    void setLoop(bool value);
    void setFill(bool value);
    void setGain(double db);
    void setMonitor(const QAudioDevice &device,double volume);
    void stage(const QUrl &url);
    void cancel();
    void reset();
    void standby();
    QImage picture(QSize size);
    qint64 audioAheadUs()const;
    Q_INVOKABLE void toggle();
    Q_INVOKABLE void restart();
    Q_INVOKABLE void seek(double seconds);
signals:
    void changed();
    void timeChanged();
    void gainChanged();
    void prepared();
    void frame();
    void failed(const QString &message);
    void samples(const QByteArray &bytes);
    void flushAudio();
private:
    void reject(QMediaPlayer *player);
    void receive(QMediaPlayer *player,const QVideoFrame &frame);
    void monitor();
    void jump(qint64 ms);
    bool beforeJump(qint64 start,qint64 end,bool &waiting);
    QMediaPlayer *m_next=nullptr,*m_player=nullptr;
    QVideoFrame m_picture,m_first;
    QElapsedTimer m_jump;
    qint64 m_target=0,m_audioEnd=-1;
    bool m_waitAudio=false,m_waitPicture=false;
    QTimer m_deadline;
    QAudioDevice m_device;
    bool m_loop=true,m_fill=false,m_sound=false;
    double m_gain=0,m_volume=0;
};
