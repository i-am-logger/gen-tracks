#include "backend.h"
#include "portalfilepicker.h"
#include "programfeed.h"

#include <QClipboard>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QUrl>

static void postEvent(void *context, const unsigned char *bytes, size_t length) {
    auto *target = static_cast<Backend *>(context);
    auto data = QJsonDocument::fromJson(QByteArray::fromRawData(reinterpret_cast<const char *>(bytes),
                                                               qsizetype(length))).object().toVariantMap();
    QMetaObject::invokeMethod(target, [target, data = std::move(data)] { target->receive(data); }, Qt::QueuedConnection);
}

Backend::Backend(Hooks hooks, FilePicker *picker, QObject *parent, const QString &broadcastWorker)
    : QObject(parent), m_broadcast(&m_equalizer,nullptr,broadcastWorker),
      m_hooks(hooks), m_picker(picker ? picker : new PortalFilePicker(this)) {
    m_equalizer.setProgram(broadcastWorker);
    connect(m_picker, &FilePicker::failed, this, &Backend::failed);
    connect(m_picker, &FilePicker::openSelected, this, [this](const QList<QUrl> &urls) {
        if (m_kind == "stationVideo" && !urls.isEmpty()) {
            emit stationVideoPicked(urls.first());
        } else if (m_kind == "station" && !urls.isEmpty()) {
            m_broadcast.feed()->chooseCover(urls.first());
        } else if (m_kind == "artwork" && !urls.isEmpty()) {
            artworkUrl(urls.first(), m_artworkToken);
        } else if (m_kind == "lyrics") {
            if (!urls.isEmpty() && urls.first().isLocalFile())
                request({{"op", "readLyrics"}, {"path", urls.first().toLocalFile()}});
            else
                emit failed(tr("Choose a local file."));
        } else if (m_kind == "reference" && !urls.isEmpty())
            referenceUrl(urls.first());
        else
            importUrls(urls);
    });
    connect(m_picker, &FilePicker::folderSelected, this, [this](const QUrl &url) {
        if (!url.isLocalFile()) {
            emit failed(tr("Choose a local folder."));
            return;
        }
        if (m_kind == "import")
            importUrls({url});
        else
            emit folderSelected(m_kind, url.toLocalFile());
    });
    connect(m_picker, &FilePicker::exportSelected, this, [this](const QUrl &url) {
        if (!url.isLocalFile()) {
            emit failed(tr("Choose a local file."));
            return;
        }
        QString path = url.toLocalFile();
        if (!path.endsWith("." + m_extension, Qt::CaseInsensitive))
            path += "." + m_extension;
        request({{"op", m_extension == "m3u8" ? "exportList" : "export"}, {"id", m_track}, {"path", path}});
    });
}
Backend::~Backend() {
    m_broadcast.stop();
    if (m_hooks.stop)
        m_hooks.stop(m_hooks.user);
}
void Backend::start() {
    m_session.enable();
    if (m_hooks.start)
        m_hooks.start(m_hooks.user, this, postEvent);
}
void Backend::receive(const QVariantMap &data) {
    const auto event = data.value("event").toString();
    if (event == "library") {
        m_library = data.value("value").toMap();
        emit libraryChanged();
    } else if (event == "status") {
        m_status = data.value("value").toMap();
        emit statusChanged();
    } else if (event == "queue") {
        m_queue = data.value("value").toMap();
        m_progress.clear();
        emit queueChanged();
        emit progressChanged();
    } else if (event == "progress") {
        m_progress = data;
        emit progressChanged();
    } else if (event == "mediaStarted" || event == "mediaFinished") {
        m_mediaJobs = qMax(0, m_mediaJobs + (event == "mediaStarted" ? 1 : -1));
        emit mediaChanged();
        emit eventReceived(data);
    } else if (event == "error") {
        emit failed(data.value("message").toString());
    } else {
        emit eventReceived(data);
    }
}
bool Backend::prepareUpdateRestart() {
    return !m_broadcast.active() && !m_mediaJobs && m_hooks.restart && m_hooks.restart(m_hooks.user);
}
void Backend::request(const QVariantMap &action) {
    // Never expose a key to action observers, tests or ordinary UI state.
    if (!(action.value("op").toString() == "cloud" && action.contains("key"))
        && !action.value("task").toMap().value("request").toMap().contains("key"))
        emit sent(action);
    if (m_hooks.send) {
        const QByteArray data = QJsonDocument::fromVariant(action).toJson(QJsonDocument::Compact);
        m_hooks.send(m_hooks.user, reinterpret_cast<const unsigned char *>(data.constData()), size_t(data.size()));
    }
}
void Backend::copy(const QString &text) { QGuiApplication::clipboard()->setText(text); }
QUrl Backend::localUrl(const QString &path) const { return QUrl::fromLocalFile(path); }
void Backend::importFiles() { m_kind="audio"; m_picker->openAudio(); }
void Backend::pickLyrics() { m_kind="lyrics"; m_picker->openLyrics(); }
void Backend::pickStationCover() {
    m_kind="station";
    m_picker->openArtwork();
}
void Backend::pickStationVideo() {
    m_kind="stationVideo";
    m_picker->openVideo();
}
void Backend::pickArtwork(quint64 token) {
    m_kind="artwork";
    m_artworkToken=token;
    m_picker->openArtwork();
}
void Backend::artworkUrl(const QUrl &url, quint64 token) {
    if (url.isLocalFile() && url.host().isEmpty())
        request({{"op","artwork"},{"path",url.toLocalFile()},{"token",token}});
    else
        emit failed(tr("Choose a local file."));
}
void Backend::pickReference() { m_kind="reference"; m_picker->openAudio(false); }
void Backend::referenceUrl(const QUrl &url) {
    if (url.isLocalFile())
        request({{"op", "analyze"}, {"path", url.toLocalFile()}});
    else
        emit failed(tr("Choose a local reference track."));
}
void Backend::importUrls(const QList<QUrl> &urls) {
    QStringList paths;
    for (const auto &url : urls)
        if (url.isLocalFile())
            paths.append(url.toLocalFile());
    if (paths.isEmpty())
        emit failed(tr("Drop local audio files or folders here."));
    else
        request({{"op", "import"}, {"paths", paths}});
}
void Backend::exportFile(qint64 id, const QString &title, const QString &extension) {
    m_extension = extension;
    m_track = id;
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::MusicLocation);
    const QString name = QString(title).replace(QRegularExpression("[/\\\\\\x00-\\x1f]"), "_").left(60);
    m_picker->saveAudio(QUrl::fromLocalFile(QDir(QDir(folder).exists() ? folder : QDir::homePath())
                              .filePath(name + "." + extension)));
}
void Backend::pickFolder(const QString &kind, const QString &where) {
    m_kind = kind;
    m_picker->folder(where);
}
void Backend::openFolder(const QString &path) {
    if (!QFileInfo(path).isDir() || !QDesktopServices::openUrl(localUrl(path)))
        emit failed(tr("This folder is unavailable."));
}
void Backend::showFile(const QString &path) {
    auto message = QDBusMessage::createMethodCall("org.freedesktop.FileManager1", "/org/freedesktop/FileManager1",
                                                 "org.freedesktop.FileManager1", "ShowItems");
    message << QStringList{localUrl(path).toString()} << QString();
    auto *call = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message, 2500), this);
    connect(call, &QDBusPendingCallWatcher::finished, this, [this, call, path] {
        const QDBusPendingReply<> reply = *call;
        call->deleteLater();
        if (reply.isError())
            openFolder(QFileInfo(path).absolutePath());
    });
}
