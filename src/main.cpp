// Native Qt Quick shell for the Rust studio.

#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QSet>
#include <QTemporaryFile>
#include <QTimer>
#include <QUrl>

#include "backend.h"
#include "artwork.h"
#include "theme.h"
#include "translator.h"

static void initAssets() { Q_INIT_RESOURCE(studio); }

extern "C" int gen_tracks_open(int argc, char *argv[], Hooks hooks, const char *version) {
    initAssets();
    // Include the virtual display in the requested screenshot size. Otherwise
    // entering full screen resets the offscreen plugin to its 800x800 default.
    QTemporaryFile screen;
    if (qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT") && qgetenv("QT_QPA_PLATFORM")=="offscreen") {
        const auto size=qgetenv("OMARCHY_LOOK_SIZE").split('x');
        const int w=size.value(0).toInt(), h=size.value(1).toInt();
        if (w>=600 && h>=440 && screen.open()) {
            screen.write(QByteArray(R"({"screens":[{"name":"preview","x":0,"y":0,"width":)")+
                QByteArray::number(w)+",\"height\":"+QByteArray::number(h)+"}]}");
            screen.flush();
            qputenv("QT_QPA_PLATFORM","offscreen:configfile="+screen.fileName().toUtf8());
        }
    }
    QGuiApplication app(argc, argv);
    app.setApplicationName("gen-tracks");
    app.setApplicationVersion(QString::fromLatin1(version));

    // Matches the window to gen-tracks.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon. The compiled-in copy covers
    // a run from build/, and needs qt6-svg's icon engine.
    app.setDesktopFileName("gen-tracks");
    app.setWindowIcon(QIcon::fromTheme("gen-tracks", QIcon(":/gen-tracks.svg")));

    QQuickStyle::setStyle("Material");

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend(hooks);

    QQmlApplicationEngine engine;
    installArtwork(engine);
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    if (app.platformName() == "wayland")
        theme.watchMiniPlayer(engine.rootObjects().constFirst()->findChild<QQuickWindow *>("miniPlayer"));

    backend.start();

    // `omarchy agent look app` runs the app offscreen with these set, to see
    // the window without a display: size it to OMARCHY_LOOK_SIZE when given,
    // press the keys in OMARCHY_LOOK_KEYS through the window's Shortcuts,
    // save it once it has settled, and quit.
    if (const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        auto activeWindow = [&engine]() -> QQuickWindow * {
            auto *root = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
            auto *mini = root ? root->findChild<QQuickWindow *>("miniPlayer") : nullptr;
            return mini && mini->isVisible() ? mini : root;
        };
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [activeWindow, key = QKeySequence(keys[i])] {
                auto *view=activeWindow();
                if (!view) return;
                // A Repeater's visual delegates may not be QObject children
                // of the window. Include their number-key shortcuts too.
                QList<QObject *> queue{view};
                QSet<QObject *> seen;
                while (!queue.isEmpty()) {
                    auto *object=queue.takeLast();
                    if (seen.contains(object)) continue;
                    seen.insert(object);
                    if (object->inherits("QQuickShortcut") && object->property("enabled").toBool()
                        && QKeySequence(object->property("sequence").toString())==key) {
                        QMetaObject::invokeMethod(object,"activated");
                        return;
                    }
                    if (auto *child=qobject_cast<QQuickWindow *>(object); child && child!=view) continue;
                    queue.append(object->children());
                    if (auto *item=qobject_cast<QQuickItem *>(object)) {
                        for (auto *node:item->childItems()) queue.append(node);
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OMARCHY_LOOK_DELAY_MS") ? qEnvironmentVariableIntValue("OMARCHY_LOOK_DELAY_MS") : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [activeWindow, shot, &app] {
            auto *window = activeWindow();
            if (!window) return QCoreApplication::exit(1);
            // GLX offscreen surfaces can retain the first window's pixel
            // dimensions after a theme switch. Render the current item tree
            // to a target of its own size, including the translucent edges.
            auto frame=window->contentItem()->grabToImage();
            if (!frame) return QCoreApplication::exit(window->grabWindow().save(shot)?0:1);
            QObject::connect(frame.get(), &QQuickItemGrabResult::ready, &app, [frame, shot] {
                QCoreApplication::exit(frame->image().save(shot)?0:1);
            }, Qt::SingleShotConnection);
            QTimer::singleShot(4500, &app, [] { QCoreApplication::exit(1); });
        });
    }

    return app.exec();
}
