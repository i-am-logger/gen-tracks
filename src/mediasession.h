#pragma once

#include <QObject>
#include <QVariantMap>

// The desktop sees the active library player only. A prompt, lyrics, the
// reference file, private paths and temporary previews never go on the bus.
class MediaSession final : public QObject {
    Q_OBJECT
public:
    explicit MediaSession(QObject *parent = nullptr);
    ~MediaSession() override;
    void enable() { m_enabled = true; }
    Q_INVOKABLE void update(const QVariantMap &state);
    Q_INVOKABLE void clock(double seconds, bool seek = false);
    QVariantMap properties;
    qlonglong position = 0;
    QString trackPath;
signals:
    void control(QString action, QVariant value = {});
    void seeked(qlonglong position);
private:
    void publish();
    bool m_enabled = false;
    QString m_service;
};
