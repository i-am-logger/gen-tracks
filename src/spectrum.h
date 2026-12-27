#pragma once
#include <QObject>
#include <QPointer>
#include <QQuickItem>
#include <QVariantList>
#include <array>

class QMediaPlayer;
class QAudioBuffer;
class QAudioBufferOutput;

// All playback surfaces share one analyzer. Subscribe to the decoded PCM
// only while an active view wants it. Attaching a new output to a playing
// QMediaPlayer would make the FFmpeg backend seek again.
class Spectrum final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList levels READ levels NOTIFY changed)
    Q_PROPERTY(QVariantList bands READ bands NOTIFY changed)
public:
    using QObject::QObject;
    QVariantList levels() const { return m_levels; }
    QVariantList bands() const { return m_bands; }
    Q_INVOKABLE void observe(QObject *playback);
    Q_INVOKABLE void listen(bool active);
    Q_INVOKABLE QObject *createScene(QQuickItem *host);
    void receive(const QAudioBuffer &buffer);
signals:
    void changed();
    void programAudio(QByteArray samples);
private:
    void subscribe();
    bool m_active=false;
    QMetaObject::Connection m_connection;
    static constexpr int N=2048;
    std::array<float,N> m_samples{};
    QPointer<QMediaPlayer> m_player;
    QAudioBufferOutput *m_output=nullptr;
    QVariantList m_levels, m_bands;
    int m_write=0, m_frames=0;
};
