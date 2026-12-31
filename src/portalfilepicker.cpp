// Adapted from Omacut, copyright David Heinemeier Hansson, MIT.
#include "portalfilepicker.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusArgument>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDir>
#include <QFileInfo>
#include <QRandomGenerator>
#include <QStandardPaths>

namespace {
struct PortalFilterRule {
    uint type;
    QString pattern;
};

using PortalFilterRules = QList<PortalFilterRule>;

struct PortalFileFilter {
    QString name;
    PortalFilterRules rules;
};

using PortalFileFilters = QList<PortalFileFilter>;

QDBusArgument &operator<<(QDBusArgument &argument, const PortalFilterRule &rule) {
    argument.beginStructure();
    argument << rule.type << rule.pattern;
    argument.endStructure();
    return argument;
}

const QDBusArgument &operator>>(const QDBusArgument &argument, PortalFilterRule &rule) {
    argument.beginStructure();
    argument >> rule.type >> rule.pattern;
    argument.endStructure();
    return argument;
}

QDBusArgument &operator<<(QDBusArgument &argument, const PortalFileFilter &filter) {
    argument.beginStructure();
    argument << filter.name << filter.rules;
    argument.endStructure();
    return argument;
}

const QDBusArgument &operator>>(const QDBusArgument &argument, PortalFileFilter &filter) {
    argument.beginStructure();
    argument >> filter.name >> filter.rules;
    argument.endStructure();
    return argument;
}

void registerPortalFilterTypes() {
    static const bool registered = [] {
        qDBusRegisterMetaType<PortalFilterRule>();
        qDBusRegisterMetaType<PortalFilterRules>();
        qDBusRegisterMetaType<PortalFileFilter>();
        qDBusRegisterMetaType<PortalFileFilters>();
        return true;
    }();
    Q_UNUSED(registered);
}

QString portalToken() {
    return QStringLiteral("gentracks_%1").arg(QRandomGenerator::global()->generate());
}

QByteArray portalPathBytes(const QString &path) {
    QByteArray bytes = path.toUtf8();
    bytes.append('\0');
    return bytes;
}

QString openFolder() {
    const QString music = QStandardPaths::writableLocation(QStandardPaths::MusicLocation);
    return QDir(music).exists() ? music : QDir::homePath();
}
}

PortalFilePicker::PortalFilePicker(QObject *parent) : FilePicker(parent) {
    registerPortalFilterTypes();
}

PortalFilePicker::~PortalFilePicker() {
    closePendingRequest();
}

void PortalFilePicker::openAudio(bool multiple) {
    PortalFileFilters filters{
        {tr("Audio files"), {{1, "audio/*"}, {0, "*.flac"}, {0, "*.mp3"}, {0, "*.m4a"}, {0, "*.wav"}, {0, "*.opus"}}},
        {tr("All files"), {{0, "*"}}}
    };
    requestFile("OpenFile", multiple ? tr("Import audio") : tr("Reference audio"), {
        {"modal", true}, {"multiple", multiple}, {"current_folder", portalPathBytes(openFolder())},
        {"filters", QVariant::fromValue(filters)}, {"accept_label", multiple ? tr("Import") : tr("Choose")}
    }, Action::Open);
}

void PortalFilePicker::openLyrics() {
    const PortalFileFilters filters{
        {tr("Lyrics"), {{0,"*.lrc"}, {0,"*.LRC"}, {0,"*.txt"}}},
        {tr("All files"), {{0,"*"}}}
    };
    requestFile("OpenFile", tr("Open LRC or text"), {
        {"modal",true}, {"multiple",false}, {"current_folder",portalPathBytes(openFolder())},
        {"filters",QVariant::fromValue(filters)}, {"accept_label",tr("Choose")}
    },Action::Open);
}

void PortalFilePicker::openArtwork() {
    const PortalFileFilters filters{
        {tr("Cover art"), {{1, "image/jpeg"}, {1, "image/png"}, {1, "image/webp"}}},
        {tr("All files"), {{0, "*"}}}
    };
    requestFile("OpenFile", tr("Choose image"), {
        {"modal", true}, {"multiple", false},
        {"current_folder", portalPathBytes(QStandardPaths::writableLocation(QStandardPaths::PicturesLocation))},
        {"filters", QVariant::fromValue(filters)}, {"accept_label", tr("Choose")}
    }, Action::Open);
}

void PortalFilePicker::openVideo() {
    const PortalFileFilters filters{
        {tr("MP4 video"), {{1, "video/mp4"}, {0, "*.mp4"}, {0, "*.MP4"}}}
    };
    requestFile("OpenFile", tr("Choose video"), {
        {"modal",true},{"multiple",false},
        {"current_folder",portalPathBytes(QStandardPaths::writableLocation(QStandardPaths::MoviesLocation))},
        {"filters",QVariant::fromValue(filters)},{"accept_label",tr("Choose")}
    },Action::Open);
}

void PortalFilePicker::folder(const QString &where) {
    requestFile("OpenFile", tr("Choose folder"), {
        {"modal", true}, {"directory", true},
        {"current_folder", portalPathBytes(QFileInfo(where).isDir() ? where : openFolder())}
    }, Action::Folder);
}

void PortalFilePicker::saveAudio(const QUrl &suggestedUrl) {
    const QFileInfo target(suggestedUrl.toLocalFile());
    const PortalFileFilters filters{{target.suffix().toUpper(), {{0, "*." + target.suffix()}}}};
    requestFile("SaveFile", tr("Export"), {
        {"modal", true}, {"current_folder", portalPathBytes(target.absolutePath())},
        {"current_name", target.fileName()}, {"filters", QVariant::fromValue(filters)}
    }, Action::Export);
}

bool PortalFilePicker::connectToRequestPath(const QString &path) {
    m_pendingPath = path;
    return QDBusConnection::sessionBus().connect(
        QStringLiteral("org.freedesktop.portal.Desktop"), m_pendingPath,
        QStringLiteral("org.freedesktop.portal.Request"), QStringLiteral("Response"),
        this, SLOT(handleResponse(uint,QVariantMap)));
}

void PortalFilePicker::closePendingRequest() {
    if (m_pendingPath.isEmpty())
        return;
    // Send directly rather than through QDBusInterface, whose constructor
    // blocks on synchronous Introspect and could stall shutdown if the portal hung.
    QDBusConnection::sessionBus().send(QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.portal.Desktop"), m_pendingPath,
        QStringLiteral("org.freedesktop.portal.Request"), QStringLiteral("Close")));
}

void PortalFilePicker::requestFile(const QString &method, const QString &title,
                                   QVariantMap options, Action action) {
    // A request whose Response never arrives (the portal crashed or was
    // killed with the dialog up) must not wedge every later dialog behind
    // it: close the stuck one best-effort and replace it.
    if (m_pendingAction != Action::None) {
        closePendingRequest();
        clearPending();
    }

    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        emit failed(tr("The desktop file chooser is unavailable."));
        return;
    }
    auto portal = QDBusMessage::createMethodCall("org.freedesktop.portal.Desktop",
        "/org/freedesktop/portal/desktop", "org.freedesktop.portal.FileChooser", method);

    // Subscribe to the Response signal at the request path the portal will
    // derive from our handle_token *before* making the call, so a response
    // can't slip past while our match rule is still being installed.
    const QString token = portalToken();
    options.insert(QStringLiteral("handle_token"), token);
    QString sender = bus.baseService().mid(1);
    sender.replace(QLatin1Char('.'), QLatin1Char('_'));
    const QString predictedPath =
        QStringLiteral("/org/freedesktop/portal/desktop/request/%1/%2").arg(sender, token);

    m_pendingAction = action;
    if (!connectToRequestPath(predictedPath)) {
        clearPending();
        emit failed(tr("Could not listen for the portal file picker response."));
        return;
    }

    const int generation = ++m_pendingGeneration;
    portal << QString() << title << options;
    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(portal, 6000), this);
    m_pendingWatcher = watcher;

    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, generation]() {
        QDBusPendingReply<QDBusObjectPath> reply = *watcher;
        watcher->deleteLater();
        if (m_pendingWatcher == watcher)
            m_pendingWatcher = nullptr;

        // Superseded by a newer request, or a response may already have
        // been handled while the reply was in flight.
        if (generation != m_pendingGeneration || m_pendingAction == Action::None)
            return;

        if (reply.isError()) {
            clearPending();
            emit failed(tr("Could not open the file chooser. %1")
                            .arg(reply.error().message()));
            return;
        }

        // Old portal versions can hand back a different request path than the
        // handle_token predicts; move our subscription over if so.
        const QString actualPath = reply.value().path();
        if (actualPath != m_pendingPath) {
            QDBusConnection::sessionBus().disconnect(
                QStringLiteral("org.freedesktop.portal.Desktop"), m_pendingPath,
                QStringLiteral("org.freedesktop.portal.Request"), QStringLiteral("Response"),
                this, SLOT(handleResponse(uint,QVariantMap)));
            if (!connectToRequestPath(actualPath)) {
                clearPending();
                emit failed(tr("Could not listen for the portal file picker response."));
            }
        }
    });
}

void PortalFilePicker::handleResponse(uint response, const QVariantMap &results) {
    const Action action = m_pendingAction;
    clearPending();

    if (response != 0)
        return;

    const QStringList uris = results.value(QStringLiteral("uris")).toStringList();
    if (uris.isEmpty())
        return;

    QList<QUrl> urls;
    for (const QString &uri : uris)
        urls << QUrl(uri);
    if (action == Action::Open)
        emit openSelected(urls);
    else if (action == Action::Folder)
        emit folderSelected(urls.first());
    else if (action == Action::Export)
        emit exportSelected(urls.first());
}

void PortalFilePicker::clearPending() {
    // A caller that never gets its reply must not outlive the request it
    // belonged to (repeated stuck requests would otherwise pile them up).
    if (m_pendingWatcher) {
        m_pendingWatcher->deleteLater();
        m_pendingWatcher = nullptr;
    }
    if (!m_pendingPath.isEmpty()) {
        QDBusConnection::sessionBus().disconnect(
            QStringLiteral("org.freedesktop.portal.Desktop"), m_pendingPath,
            QStringLiteral("org.freedesktop.portal.Request"), QStringLiteral("Response"),
            this, SLOT(handleResponse(uint,QVariantMap)));
    }

    m_pendingPath.clear();
    m_pendingAction = Action::None;
}
