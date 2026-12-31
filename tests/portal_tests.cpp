// Exercise the production file chooser over a private session bus. The
// responder intentionally runs on a different bus connection from the app.
#include "portalfilepicker.h"
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QSignalSpy>
#include <QtTest>

class TestChooser final : public QObject {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.portal.FileChooser")
public:
    QDBusConnection peer = QDBusConnection::connectToBus(QDBusConnection::SessionBus, "test-portal");
    QVariantMap options;
    QString path;
    bool legacy = false;

    bool answer(const QString &handle, const QList<QUrl> &files, uint status = 0) {
        QStringList uris;
        for (const auto &file : files) uris << file.toString(QUrl::FullyEncoded);
        auto msg = QDBusMessage::createSignal(handle, "org.freedesktop.portal.Request", "Response");
        msg << status << QVariantMap{{"uris", uris}};
        return peer.send(msg);
    }

public slots:
    QDBusObjectPath OpenFile(const QString &, const QString &, const QVariantMap &opts, const QDBusMessage &msg) {
        options = opts;
        QString sender = msg.service().mid(1);
        sender.replace('.', '_');
        path = "/org/freedesktop/portal/desktop/request/" + sender + "/"
             + (legacy ? "old_" : "") + opts.value("handle_token").toString();
        return QDBusObjectPath(path);
    }
    QDBusObjectPath SaveFile(const QString &parent, const QString &title,
                             const QVariantMap &opts, const QDBusMessage &msg) {
        return OpenFile(parent, title, opts, msg);
    }
};

class PortalTests : public QObject {
    Q_OBJECT
private slots:
    void fileSelectionAndReplacement() {
        QVERIFY2(qEnvironmentVariableIsSet("GEN_TRACKS_PORTAL_TEST"), "Run on the private bus via bin/test.");
        TestChooser service;
        QVERIFY(service.peer.registerService("org.freedesktop.portal.Desktop"));
        QVERIFY(service.peer.registerObject("/org/freedesktop/portal/desktop", &service,
                                             QDBusConnection::ExportAllSlots));
        PortalFilePicker picker;
        QSignalSpy opened(&picker, &PortalFilePicker::openSelected);
        QSignalSpy folder(&picker, &PortalFilePicker::folderSelected);
        QSignalSpy saved(&picker, &PortalFilePicker::exportSelected);
        QSignalSpy errors(&picker, &PortalFilePicker::failed);
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        const QUrl audio = QUrl::fromLocalFile(dir.filePath("my café #2.flac"));
        const QUrl art = QUrl::fromLocalFile(dir.filePath("cover image.jpg"));

        picker.openLyrics();
        QTRY_VERIFY(!service.path.isEmpty());
        QVERIFY(!service.options.value("multiple").toBool());
        QVERIFY(service.options.contains("filters"));
        const QUrl words=QUrl::fromLocalFile(dir.filePath("lyrics.lrc"));
        QVERIFY(service.answer(service.path,{words}));
        QTRY_COMPARE(opened.count(),1);
        QCOMPARE(opened.takeFirst().first().value<QList<QUrl>>(),QList<QUrl>{words});
        service.path.clear();
        picker.openAudio(false);
        QTRY_VERIFY(!service.path.isEmpty());
        QVERIFY(!service.options.value("multiple").toBool());
        QVERIFY(service.options.contains("filters"));
        QVERIFY(service.answer(service.path, {audio}));
        QTRY_COMPARE(opened.count(), 1);
        QCOMPARE(opened.takeFirst().first().value<QList<QUrl>>(), QList<QUrl>{audio});

        service.path.clear();
        picker.openAudio();
        QTRY_VERIFY(!service.path.isEmpty());
        QVERIFY(service.options.value("multiple").toBool());
        const QString first = service.path;
        // Replacing a pending picker must ignore its late success.
        picker.openArtwork();
        QTRY_VERIFY(service.path != first);
        QVERIFY(!service.options.value("multiple").toBool());
        QVERIFY(service.answer(first, {audio}));
        QVERIFY(service.answer(service.path, {art}));
        QTRY_COMPARE(opened.count(), 1);
        QCOMPARE(opened.takeFirst().first().value<QList<QUrl>>(), QList<QUrl>{art});

        service.path.clear();
        picker.openVideo();
        QTRY_VERIFY(!service.path.isEmpty());
        QVERIFY(!service.options.value("multiple").toBool());
        const auto video=QUrl::fromLocalFile(dir.filePath("station.mp4"));
        QVERIFY(service.answer(service.path,{video}));
        QTRY_COMPARE(opened.count(),1);
        QCOMPARE(opened.takeFirst().first().value<QList<QUrl>>(),QList<QUrl>{video});

        service.path.clear();
        picker.folder(dir.path());
        QTRY_VERIFY(!service.path.isEmpty());
        QVERIFY(service.options.value("directory").toBool());
        const QUrl destination = QUrl::fromLocalFile(dir.path());
        QVERIFY(service.answer(service.path, {destination}));
        QTRY_COMPARE(folder.count(), 1);
        QCOMPARE(folder.takeFirst().first().toUrl(), destination);

        service.path.clear();
        picker.saveAudio(audio);
        QTRY_VERIFY(!service.path.isEmpty());
        QCOMPARE(service.options.value("current_name").toString(), audio.fileName());
        QVERIFY(service.answer(service.path, {}, 1));
        QTest::qWait(50);
        QVERIFY(saved.isEmpty());
        QVERIFY(errors.isEmpty());

        service.legacy = true;
        service.path.clear();
        picker.saveAudio(audio);
        QTRY_VERIFY(!service.path.isEmpty());
        // A portal with a different handle waits for the caller to receive it.
        QTest::qWait(80);
        QVERIFY(service.answer(service.path, {audio}));
        QTRY_COMPARE(saved.count(), 1);
        QCOMPARE(saved.takeFirst().first().toUrl(), audio);
        QVERIFY(errors.isEmpty());

        QVERIFY(service.peer.unregisterService("org.freedesktop.portal.Desktop"));
        picker.openAudio(false);
        QTRY_COMPARE(errors.count(), 1);
        QVERIFY(opened.isEmpty());
    }
};
QTEST_GUILESS_MAIN(PortalTests)
#include "portal_tests.moc"
