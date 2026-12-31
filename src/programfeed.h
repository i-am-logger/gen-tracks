#pragma once
#include "stationvideo.h"
#include <QElapsedTimer>
#include <QImage>
#include <QPointer>
#include <QQmlComponent>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>
#include <memory>

class QMediaCaptureSession;
class QScreenCapture;
class QVideoFrame;
class QVideoSink;
class ProgramScene;

// A clean 16:9 program feed shared by the preview and the encoder. Desktop
// pixels only enter through the explicit, permission-gated capture path.
class ProgramFeed final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(bool sharing READ sharing NOTIFY changed)
    Q_PROPERTY(bool selecting READ selecting NOTIFY changed)
    Q_PROPERTY(bool onAir READ onAir NOTIFY changed)
    Q_PROPERTY(bool hasScreen READ hasScreen NOTIFY changed)
    Q_PROPERTY(int screenWidth READ screenWidth NOTIFY changed)
    Q_PROPERTY(int screenHeight READ screenHeight NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(QStringList monitors READ monitors NOTIFY changed)
    Q_PROPERTY(QString mode READ mode NOTIFY changed)
    Q_PROPERTY(QRectF crop READ crop NOTIFY changed)
    Q_PROPERTY(QUrl cover READ cover NOTIFY changed)
    Q_PROPERTY(StationVideo *movie READ movie CONSTANT)
public:
    explicit ProgramFeed(QObject *parent=nullptr);
    ~ProgramFeed() override;
    bool ready() const;
    bool sharing() const { return m_capture!=nullptr; }
    bool selecting() const { return sharing() && m_raw.isNull(); }
    bool onAir() const { return m_height>0; }
    bool hasScreen() const { return !m_raw.isNull(); }
    int screenWidth() const { return m_raw.width(); }
    int screenHeight() const { return m_raw.height(); }
    QString error() const { return m_error; }
    QStringList monitors() const;
    QString mode() const { return m_mode; }
    QRectF crop() const { return m_crop; }
    QUrl cover() const { return m_cover; }
    StationVideo *movie() const { return m_movie; }
    QImage image() const { return m_image; }
    bool setOnAir(int height);
    Q_INVOKABLE void prepare(QQmlComponent *component,QQuickWindow *host);
    Q_INVOKABLE void display(QQuickItem *host,bool original=false);
    Q_INVOKABLE void view(bool visible);
    Q_INVOKABLE void choose(const QString &mode);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void share(int index=-1);
    Q_INVOKABLE void release();
    Q_INVOKABLE bool setCrop(QRectF area);
    Q_INVOKABLE void previewArea(bool show);
    Q_INVOKABLE void chooseCover(const QUrl &path);
    Q_INVOKABLE void chooseVideo(const QUrl &path);
    static QImage fitScreen(const QImage &frame,const QRectF &crop,const QSize &output);
signals:
    void changed();
    void programFrame(const QImage &image);
    void desktopFrame(const QImage &image);
    void lost(const QString &message);
    void coverError(const QString &message);
private:
    bool screenMode() const { return m_mode=="screen" || m_mode=="area"; }
    void updateRendering();
    void render();
    void newScreen(const QVideoFrame &frame);
    void resetScreen(const QString &error);
    QPointer<QQmlComponent> m_component;
    QPointer<QQuickWindow> m_host;
    std::unique_ptr<ProgramScene> m_scene;
    StationVideo *m_movie;
    QTimer m_timer,m_pending;
    QElapsedTimer m_lastFrame;
    QImage m_image,m_raw;
    QMediaCaptureSession *m_session=nullptr;
    QScreenCapture *m_capture=nullptr;
    QVideoSink *m_sink=nullptr;
    QUrl m_cover;
    int m_height=0;
    bool m_visible=false,m_rendering=false;
    QString m_mode="party",m_error;
    QRectF m_crop;
};
