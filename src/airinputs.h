#pragma once

#include "airmix.h"

#include <QMutex>
#include <QObject>
#include <QVariantList>
#include <memory>

// PipeWire sends independent buffers for each playback stream. Queue each
// separately so a stalled app never blocks the mic, music or radio clock.
class AirBuffer final {
public:
    void push(const void *data,int bytes);
    void add(float *stereo);
    void clear();
private:
    QMutex m_lock;
    QByteArray m_audio;
    bool m_buffered=false;
};

struct AirFeeds {
    std::shared_ptr<AirBuffer> mic;
    QList<std::shared_ptr<AirBuffer>> desktop;
    void clear() const;
};

class AirSource final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList choices READ choices NOTIFY changed)
    Q_PROPERTY(QString target READ target WRITE setTarget NOTIFY changed)
    Q_PROPERTY(QString label READ label NOTIFY changed)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed)
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY changed)
    Q_PROPERTY(double gain READ gain WRITE setGain NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
public:
    QVariantList choices() const{return m_choices;}
    QString target() const{return m_target;}
    QString label() const;
    bool enabled() const{return m_enabled;}
    bool muted() const{return m_muted;}
    bool open() const{return m_enabled && !m_muted;}
    double gain() const{return m_gain;}
    QString error() const{return m_error;}
    void setTarget(const QString &key);
    void setEnabled(bool value);
    void setMuted(bool value);
    void setGain(double value);
signals:
    void changed();
    void failed(QString message);
private:
    friend class AirInputs;
    void populate(QVariantList choices);
    void fail(const QString &message);
    QVariantList m_choices;
    QString m_target,m_error;
    bool m_enabled=false,m_muted=false;
    double m_gain=0;
};

class AirInputs final : public QObject {
    Q_OBJECT
    Q_PROPERTY(AirSource *mic READ mic CONSTANT)
    Q_PROPERTY(AirSource *desktop READ desktop CONSTANT)
    Q_PROPERTY(QString error READ error NOTIFY changed)
public:
    explicit AirInputs(QObject *parent=nullptr);
    ~AirInputs() override;
    AirSource *mic(){return &m_mic;}
    AirSource *desktop(){return &m_desktop;}
    QString error() const{return m_error;}
    AirFeeds feeds() const;
    Q_INVOKABLE void watch(bool visible);
    void reset();
signals:
    void changed();
    void failed(QString message);
private:
    class Graph;
    void update();
    void lost();
    AirSource m_mic,m_desktop;
    std::unique_ptr<Graph> m_graph;
    QString m_error;
    bool m_watching=false,m_updating=false;
};
