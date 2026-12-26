#pragma once
#include <QObject>
#include <QPointer>
#include <QVariantList>
#include <array>

class QMediaPlayer;
class QAudioBuffer;
class QAudioBufferOutput;

// Qt's playback decoder hands over already decoded audio. An output is only
// attached while the listener has the visualizer on screen.
class Spectrum final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList levels READ levels NOTIFY changed)
public:
    using QObject::QObject;
    QVariantList levels() const { return m_levels; }
    Q_INVOKABLE void observe(QObject *playback);
    void receive(const QAudioBuffer &buffer);
signals:
    void changed();
private:
    static constexpr int N=2048;
    std::array<float,N> m_samples{};
    QPointer<QMediaPlayer> m_player;
    QAudioBufferOutput *m_output=nullptr;
    QVariantList m_levels;
    int m_write=0, m_frames=0;
};
