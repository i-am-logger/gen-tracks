#include "mediasession.h"

#include <QCoreApplication>
#include <QDBusAbstractAdaptor>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QStringList>

static constexpr auto playerInterface = "org.mpris.MediaPlayer2.Player";
static constexpr auto objectPath = "/org/mpris/MediaPlayer2";
static constexpr auto service = "org.mpris.MediaPlayer2.gen_tracks";

class DesktopPlayer final : public QDBusAbstractAdaptor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2")
    Q_PROPERTY(bool CanQuit READ no CONSTANT)
    Q_PROPERTY(bool CanRaise READ yes CONSTANT)
    Q_PROPERTY(bool HasTrackList READ no CONSTANT)
    Q_PROPERTY(QString Identity READ name CONSTANT)
    Q_PROPERTY(QString DesktopEntry READ entry CONSTANT)
    Q_PROPERTY(QStringList SupportedUriSchemes READ empty CONSTANT)
    Q_PROPERTY(QStringList SupportedMimeTypes READ empty CONSTANT)
public:
    explicit DesktopPlayer(MediaSession *host) : QDBusAbstractAdaptor(host), session(host) {}
    bool no() const { return false; }
    bool yes() const { return true; }
    QString name() const { return QStringLiteral("Gen Tracks"); }
    QString entry() const { return QStringLiteral("gen-tracks"); }
    QStringList empty() const { return {}; }
public slots:
    void Raise() { emit session->control("raise"); }
    void Quit() {}  // Closing the studio may need a decision about active jobs.
private:
    MediaSession *session;
};

class PlayerControls final : public QDBusAbstractAdaptor {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2.Player")
    Q_PROPERTY(QString PlaybackStatus READ status)
    Q_PROPERTY(QString LoopStatus READ loop WRITE setLoop)
    Q_PROPERTY(bool Shuffle READ shuffle WRITE setShuffle)
    Q_PROPERTY(double Rate READ normalRate WRITE setRate)
    Q_PROPERTY(double MinimumRate READ normalRate CONSTANT)
    Q_PROPERTY(double MaximumRate READ normalRate CONSTANT)
    Q_PROPERTY(QVariantMap Metadata READ metadata)
    Q_PROPERTY(double Volume READ volume WRITE setVolume)
    Q_PROPERTY(qlonglong Position READ position)
    Q_PROPERTY(bool CanGoNext READ available)
    Q_PROPERTY(bool CanGoPrevious READ available)
    Q_PROPERTY(bool CanPlay READ available)
    Q_PROPERTY(bool CanPause READ available)
    Q_PROPERTY(bool CanSeek READ seekable)
    Q_PROPERTY(bool CanControl READ canControl CONSTANT)
public:
    explicit PlayerControls(MediaSession *host) : QDBusAbstractAdaptor(host), session(host) {
        connect(host, &MediaSession::seeked, this, &PlayerControls::Seeked);
    }
    QString status() const { return session->properties.value("PlaybackStatus").toString(); }
    QString loop() const { return session->properties.value("LoopStatus").toString(); }
    bool shuffle() const { return session->properties.value("Shuffle").toBool(); }
    double normalRate() const { return 1.0; }
    QVariantMap metadata() const { return session->properties.value("Metadata").toMap(); }
    double volume() const { return session->properties.value("Volume").toDouble(); }
    qlonglong position() const { return session->position; }
    bool available() const { return session->properties.value("CanPlay").toBool(); }
    bool canControl() const { return true; }
    bool seekable() const { return session->properties.value("CanSeek").toBool(); }
    void setLoop(const QString &mode) {
        const int idx = QStringList{"None", "Playlist", "Track"}.indexOf(mode);
        if (idx >= 0) emit session->control("repeat", idx);
    }
    void setShuffle(bool state) { emit session->control("shuffle", state); }
    void setVolume(double value) { if (qIsFinite(value)) emit session->control("volume", qBound(0., value, 1.)); }
    void setRate(double value) { if (value == 0.) Pause(); }
public slots:
    void Next() { emit session->control("next"); }
    void Previous() { emit session->control("previous"); }
    void PlayPause() { emit session->control("toggle"); }
    void Play() { emit session->control("play"); }
    void Pause() { emit session->control("pause"); }
    void Stop() { emit session->control("stop"); }
    void Seek(qlonglong offset) { if (seekable()) emit session->control("seek", offset / 1e6); }
    void SetPosition(const QDBusObjectPath &id, qlonglong value) {
        if (id.path() == session->trackPath && value >= 0 && value <= metadata().value("mpris:length").toLongLong())
            emit session->control("position", value / 1e6);
    }
    void OpenUri(const QString &) {} // No supported URI schemes. Imports are explicit.
signals:
    void Seeked(qlonglong Position);
private:
    MediaSession *session;
};

MediaSession::MediaSession(QObject *parent) : QObject(parent) {
    new DesktopPlayer(this);
    new PlayerControls(this);
}

void MediaSession::publish() {
    auto bus = QDBusConnection::sessionBus();
    if (!bus.isConnected() || !bus.registerObject(objectPath, this, QDBusConnection::ExportAdaptors))
        return;
    m_service = service;
    if (!bus.registerService(m_service)) {
        m_service += ".instance" + QString::number(QCoreApplication::applicationPid());
        if (!bus.registerService(m_service)) {
            m_service.clear();
            bus.unregisterObject(objectPath);
        }
    }
}

MediaSession::~MediaSession() {
    if (!m_service.isEmpty()) {
        auto bus = QDBusConnection::sessionBus();
        bus.unregisterService(m_service);
        bus.unregisterObject(objectPath);
    }
}

void MediaSession::clock(double seconds, bool seek) {
    position = qRound64(seconds * 1000000.);
    if (seek && !m_service.isEmpty())
        emit seeked(position);
}

void MediaSession::update(const QVariantMap &state) {
    if (!m_enabled) return;
    const auto id = state.value("id").toLongLong();
    const bool has = state.value("available").toBool();
    const bool playing = state.value("playing").toBool();
    const QString status = playing ? "Playing" : (id ? "Paused" : "Stopped");
    trackPath = id ? "/org/mpris/MediaPlayer2/track/t" + QString::number(id) : QString();
    QVariantMap tags;
    if (id) {
        tags.insert("mpris:trackid", QVariant::fromValue(QDBusObjectPath(trackPath)));
        tags.insert("mpris:length", qRound64(state.value("duration").toDouble() * 1000000.));
        tags.insert("xesam:title", state.value("title").toString());
        const auto album = state.value("album").toString();
        if (!album.isEmpty()) tags.insert("xesam:album", album);
        for (auto field : {"artist", "genre"}) {
            const auto text = state.value(field).toString();
            if (!text.isEmpty()) tags.insert(QString("xesam:") + field, QStringList{text});
        }
    }
    const auto mode = QStringList{"None", "Playlist", "Track"}.value(state.value("repeat").toInt());
    const QVariantMap values{{"PlaybackStatus",status}, {"LoopStatus",mode},
        {"Shuffle",state.value("shuffle").toBool()}, {"Metadata",tags},
        {"Volume",state.value("volume").toDouble()}, {"CanGoNext",has}, {"CanGoPrevious",has},
        {"CanPlay",has}, {"CanPause",has}, {"CanSeek",id > 0}};
    QVariantMap changes;
    for (auto it = values.constBegin(); it != values.constEnd(); ++it)
        if (properties.value(it.key()) != it.value()) changes.insert(it.key(), it.value());
    properties = values;

    // A studio that has never played anything should not claim media keys.
    if (m_service.isEmpty() && playing) publish();
    if (m_service.isEmpty() || changes.isEmpty()) return;
    auto signal = QDBusMessage::createSignal(objectPath, "org.freedesktop.DBus.Properties", "PropertiesChanged");
    signal << QString(playerInterface) << changes << QStringList();
    QDBusConnection::sessionBus().send(signal);
}

#include "mediasession.moc"
