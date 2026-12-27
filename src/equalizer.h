#pragma once

#include <array>
#include <QIODevice>
#include <QAudioFormat>
#include <QPointer>
#include <QVariantList>
#include <QVariantMap>

class QAudioSink;
class QMediaDevices;
class QProcess;
class QSocketNotifier;
class Spectrum;

// Ten octave-spaced peaking filters per channel. The flat path is bit exact.
class ToneFilter {
public:
    static constexpr int bands = 10;
    static constexpr int rate = 48000;
    using Gains = std::array<double,bands>;
    void configure(const Gains &gains, double preamp);
    void reset();
    void process(float *stereo, int frames);
private:
    struct Band {
        double b0=1, b1=0, b2=0, a1=0, a2=0;
        struct History { double x1=0,x2=0,y1=0,y2=0; };
        std::array<History,2> history{};
        void set(int i, double db);
        double apply(int channel, double input);
    };
    void update();
    std::array<Band,bands> m_bank{};
    Gains m_gains{}, m_goal{};
    double m_db=0, m_target=0, m_scale=1;
    int m_transition=0, m_remaining=0;
    bool m_flat=true;
};

// FFmpeg writes to a bounded OS pipe. The sound card pulls PCM through
// readData, so scrolling the library cannot let an hour-long mix accumulate
// in a QProcess buffer. Only the library player may open this device.
class Equalizer final : public QIODevice {
    Q_OBJECT
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(QVariantMap dj READ dj NOTIFY djChanged)
public:
    explicit Equalizer(Spectrum *spectrum, QObject *parent=nullptr);
    ~Equalizer() override;
    Q_INVOKABLE void configure(const QVariantList &gains, double preamp, bool enabled);
    Q_INVOKABLE bool supported() const;
    Q_INVOKABLE void setLevel(double volume);
    Q_INVOKABLE bool playFile(const QString &path, double seconds);
    Q_INVOKABLE bool playDj(const QString &path, double seconds, const QVariantMap &request);
    Q_INVOKABLE void djCommand(const QVariantMap &command);
    Q_INVOKABLE bool holdBlend();
    Q_INVOKABLE bool resumeBlend();
    QVariantMap dj() const { return m_dj; }
    void setProgram(const QString &program) { m_program=program; }
    Q_INVOKABLE void halt();
    Q_INVOKABLE void visualize(bool active) { m_visualize=active; }
    double position() const { return m_position; }
    bool isSequential() const override { return true; }
    qint64 bytesAvailable() const override;
signals:
    void programAudio(QByteArray samples);
    void positionChanged();
    void djChanged();
    void handoff(qint64 id, bool newPass, bool initial);
    void started();
    void ended();
    void failure(QString message);
protected:
    qint64 readData(char *data, qint64 maxSize) override;
    qint64 writeData(const char *, qint64) override { return -1; }
private:
    void fill();
    void pump();
    void readEvents();
    void deliverEvents(qint64 played);
    void releasePipe();
    void fail(const QString &message);
    void complete();
    Spectrum *m_spectrum;
    QMediaDevices *m_devices=nullptr;
    QAudioSink *m_sink=nullptr;
    QProcess *m_process=nullptr;
    QSocketNotifier *m_notifier=nullptr;
    int m_fd=-1;
    QAudioFormat m_format;
    ToneFilter m_filter;
    QByteArray m_data, m_log;
    bool m_visualize=false, m_running=false, m_decoded=false;
    bool m_pending=false;
    qint64 m_frames=0;
    double m_volume=.72, m_position=0, m_start=0;
    QString m_program;
    bool m_mixing=false;
    double m_speed=1;
    QVariantMap m_dj;
    QList<QVariantMap> m_events;
};
