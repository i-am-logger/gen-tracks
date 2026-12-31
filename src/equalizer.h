#pragma once

#include <array>
#include <QIODevice>
#include <QAudioDevice>
#include <QAudioFormat>
#include <QElapsedTimer>
#include <QPointer>
#include <QTimer>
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

// FFmpeg writes to a bounded OS pipe. Off air the sound card pulls from
// the decoder. On air a monotonic clock drives the program and the sound
// card pulls from a separate bounded monitor queue.
class Equalizer final : public QIODevice {
    Q_OBJECT
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(QVariantMap dj READ dj NOTIFY djChanged)
    Q_PROPERTY(QVariantList monitors READ monitors NOTIFY monitorsChanged)
    Q_PROPERTY(QString monitorId READ monitorId WRITE setMonitorId NOTIFY monitorIdChanged)
    Q_PROPERTY(bool monitorAvailable READ monitorAvailable NOTIFY monitorsChanged)
public:
    explicit Equalizer(Spectrum *spectrum, QObject *parent=nullptr);
    ~Equalizer() override;
    Q_INVOKABLE void configure(const QVariantList &gains, double preamp, bool enabled);
    Q_INVOKABLE bool supported() const;
    Q_INVOKABLE void watchMonitors();
    QVariantList monitors() const {return m_monitors;}
    QString monitorId() const {return m_monitorId;}
    bool monitorAvailable() const {return m_available;}
    QAudioDevice selectedDevice() const;
    void setMonitorId(const QString &id);
    void setOnAir(bool active);
    void lowerForVoice(double depth,int milliseconds);
    Q_INVOKABLE void setLevel(double volume);
    Q_INVOKABLE bool playFile(const QString &path, double seconds, bool speech=false);
    Q_INVOKABLE bool playDj(const QString &path, double seconds, const QVariantMap &request);
    Q_INVOKABLE void djCommand(const QVariantMap &command);
    Q_INVOKABLE bool holdBlend(bool interruption=false);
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
    void programLayers(QByteArray music,QByteArray cues);
    void positionChanged();
    void monitorsChanged();
    void monitorIdChanged();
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
    qint64 inputBytes() const;
    qint64 render(char *data,qint64 size);
    void startClock();
    void advance();
    void refreshMonitor();
    void startMonitor();
    void closeMonitor();
    void monitorError();
    void readEvents();
    void deliverEvents(qint64 played);
    void releasePipe();
    void fail(const QString &message);
    void complete();
    Spectrum *m_spectrum;
    QMediaDevices *m_devices=nullptr;
    QAudioSink *m_sink=nullptr;
    QVariantList m_monitors;
    QString m_monitorId;
    QByteArray m_monitorPcm,m_connectedId;
    QElapsedTimer m_clock;
    QTimer m_pace,m_retry;
    qint64 m_origin=0;
    bool m_onAir=false,m_available=false,m_held=false;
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
    double m_localMusic=1.,m_localTarget=1.,m_localStep=0.;
    int m_localRamp=0;
    QString m_program;
    bool m_mixing=false,m_radio=false,m_speech=false;
    double m_speed=1;
    QVariantMap m_dj;
    QList<QVariantMap> m_events;
};
