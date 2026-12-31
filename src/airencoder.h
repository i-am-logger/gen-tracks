#pragma once

#include "airinputs.h"
#include <QImage>
#include <QMutex>
#include <QQueue>
#include <QThread>
#include <QWaitCondition>
#include <atomic>

Q_DECLARE_METATYPE(AirMeter)

// The player and the scene renderer only enqueue. The encoder uses one
// sample clock for every sink, including the picture of a film with sound.
class AirEncoder final : public QThread {
    Q_OBJECT
public:
    AirEncoder(int height,int bitrate,int keySeconds,bool radio,QObject *parent=nullptr,double adjustment=0);
    ~AirEncoder() override;
    void pushAudio(const QByteArray &bytes);
    void pushLayers(const QByteArray &music,const QByteArray &cues);
    void pushVoice(const QByteArray &bytes);
    void endVoice(bool discard);
    void pushVideoAudio(const QByteArray &bytes);
    void flushVideoAudio();
    void pushImage(const QImage &image,qint64 audioAheadUs=0);
    void setMix(AirSettings settings,AirFeeds feeds);
    void visualize(bool enabled);
    QByteArray takeVisual();
    void keyFrame() { m_key=true; }
    void stopVideo() { m_video=false;pushImage({}); }
    void stopRadio() { m_radio=false; }
    void finish();
    void acknowledge() { --m_waiting; }
signals:
    void encoded(bool radio,bool key,QByteArray bytes);
    void problem(QString message);
    void meter(AirMeter levels,int drops);
protected:
    void run() override;
private:
    QMutex m_lock;
    QWaitCondition m_ready;
    QImage m_image;
    struct FilmFrame {qint64 sample;QImage image;};
    QQueue<FilmFrame> m_pictures;
    qint64 m_nextSample=0;
    QByteArray m_audio,m_cues;
    QByteArray m_voice;
    bool m_voiceReady=false;
    QByteArray m_soundtrack;
    bool m_soundtrackReady=false;
    QByteArray m_visual;
    AirSettings m_settings;
    AirFeeds m_feeds;
    const double m_adjustment;
    const int m_height,m_bitrate,m_keySeconds;
    std::atomic_bool m_radio,m_video;
    std::atomic_bool m_key{true};
    std::atomic_bool m_visualize{false};
    std::atomic_int m_waiting{0};
};
