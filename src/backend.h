#pragma once
#include "mediasession.h"
#include "equalizer.h"
#include "spectrum.h"
#include "broadcast.h"
#include <QObject>
#include <QUrl>
#include <QVariantMap>
#include <cstddef>

class FilePicker;
using EventFn = void (*)(void *, const unsigned char *, size_t);
struct Hooks {
    void *user = nullptr;
    void (*start)(void *, void *, EventFn) = nullptr;
    void (*send)(void *, const unsigned char *, size_t) = nullptr;
    void (*stop)(void *) = nullptr;
    bool (*restart)(void *) = nullptr;
};

// Qt handles desktop services and publishes Rust's event-driven state.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(MediaSession *media READ media CONSTANT)
    Q_PROPERTY(Spectrum *spectrum READ spectrum CONSTANT)
    Q_PROPERTY(Equalizer *equalizer READ equalizer CONSTANT)
    Q_PROPERTY(Broadcast *broadcast READ broadcast CONSTANT)
    Q_PROPERTY(QVariantMap library READ library NOTIFY libraryChanged)
    Q_PROPERTY(QVariantMap status READ status NOTIFY statusChanged)
    Q_PROPERTY(QVariantMap queue READ queue NOTIFY queueChanged)
    Q_PROPERTY(QVariantMap progress READ progress NOTIFY progressChanged)
    Q_PROPERTY(int mediaJobs READ mediaJobs NOTIFY mediaChanged)
public:
    explicit Backend(Hooks hooks = {}, FilePicker *picker = nullptr, QObject *parent = nullptr,
                     const QString &broadcastWorker = {});
    ~Backend() override;

    MediaSession *media() { return &m_session; }
    Spectrum *spectrum() { return &m_spectrum; }
    Equalizer *equalizer() { return &m_equalizer; }
    Broadcast *broadcast() { return &m_broadcast; }
    QVariantMap library() const { return m_library; }
    QVariantMap status() const { return m_status; }
    QVariantMap queue() const { return m_queue; }
    QVariantMap progress() const { return m_progress; }
    int mediaJobs() const { return m_mediaJobs; }

    void start();
    void receive(const QVariantMap &event);
    Q_INVOKABLE bool prepareUpdateRestart();
    Q_INVOKABLE void request(const QVariantMap &action);
    Q_INVOKABLE void importFiles();
    Q_INVOKABLE void pickReference();
    Q_INVOKABLE void pickArtwork(quint64 token);
    Q_INVOKABLE void pickStationCover();
    Q_INVOKABLE void pickStationVideo();
    Q_INVOKABLE void artworkUrl(const QUrl &url, quint64 token);
    Q_INVOKABLE void pickLyrics();
    Q_INVOKABLE void referenceUrl(const QUrl &url);
    Q_INVOKABLE void importUrls(const QList<QUrl> &urls);
    Q_INVOKABLE void exportFile(qint64 id, const QString &title, const QString &extension);
    Q_INVOKABLE void pickFolder(const QString &kind, const QString &where);
    Q_INVOKABLE void showFile(const QString &path);
    Q_INVOKABLE QUrl localUrl(const QString &path) const;
    Q_INVOKABLE void copy(const QString &text);
    Q_INVOKABLE void openFolder(const QString &path);

signals:
    void stationVideoPicked(QUrl url);
    void libraryChanged();
    void statusChanged();
    void queueChanged();
    void progressChanged();
    void mediaChanged();
    void sent(QVariantMap action);
    void eventReceived(QVariantMap data);
    void failed(QString message);
    void folderSelected(QString kind, QString path);

private:
    MediaSession m_session;
    Spectrum m_spectrum;
    Equalizer m_equalizer{&m_spectrum};
    Broadcast m_broadcast;
    Hooks m_hooks;
    FilePicker *m_picker;
    QVariantMap m_library, m_status, m_queue, m_progress;
    QString m_extension, m_kind;
    qint64 m_track = 0;
    quint64 m_artworkToken = 0;
    int m_mediaJobs = 0;
};
