#include "programfeed.h"
#include <QFileInfo>
#include <QGuiApplication>
#include <QImageReader>
#include <QMediaCaptureSession>
#include <QPainter>
#include <QQuickPaintedItem>
#include <QQuickRenderControl>
#include <QQuickRenderTarget>
#include <QScreen>
#include <QScreenCapture>
#include <QVideoFrame>
#include <QVideoSink>
#include <rhi/qrhi.h>
#include <cmath>

namespace {
// This is the only surface displayed inside the editor. The outgoing picture
// never includes the app's controls, settings or pointer.
class Monitor final : public QQuickPaintedItem {
public:
    explicit Monitor(QQuickItem *host):QQuickPaintedItem(host){
        setParent(host);
        auto fit=[this,host]{setSize(host->size());};
        connect(host,&QQuickItem::widthChanged,this,fit);
        connect(host,&QQuickItem::heightChanged,this,fit);
        fit();
        setOpaquePainting(true);
    }
    void frame(const QImage &value) { m_picture=value;update(); }
    void paint(QPainter *p) override{
        p->fillRect(boundingRect(),QColor("#08090d"));
        if(m_picture.isNull())return;
        const QSizeF fit=QSizeF(m_picture.size()).scaled(size(),Qt::KeepAspectRatio);
        QRectF area(QPointF(0,0),fit);
        area.moveCenter(boundingRect().center());
        p->setRenderHint(QPainter::SmoothPixmapTransform);
        p->drawImage(area,m_picture);
    }
private:
    QImage m_picture;
};
}

// Redirect the actual Qt Quick scene to an offscreen render target. Rendering
// stays independent of the studio's geometry, workspace and visibility.
class ProgramScene {
    QQuickRenderControl control;
    QQuickWindow window{&control};
    std::unique_ptr<QRhiTexture> texture;
    std::unique_ptr<QRhiRenderBuffer> depth;
    std::unique_ptr<QRhiRenderPassDescriptor> pass;
    std::unique_ptr<QRhiTextureRenderTarget> target;
    QImage surface;
    QQuickItem *root=nullptr;
    QSize dimensions;
    bool software=false;
public:
    ~ProgramScene(){
        window.setRenderTarget({});
        control.invalidate();
    }
    bool init(ProgramFeed *feed,QQmlComponent *component,QQuickWindow *host,QSize size){
        dimensions=size;
        QObject::connect(&control,&QQuickRenderControl::sceneChanged,feed,&ProgramFeed::refresh);
        QObject::connect(&control,&QQuickRenderControl::renderRequested,feed,&ProgramFeed::refresh);
        software=window.rendererInterface()->graphicsApi()==QSGRendererInterface::Software;
        window.setGeometry(0,0,size.width(),size.height());
        window.setColor(Qt::black);
#if QT_CONFIG(vulkan)
        if(host && host->vulkanInstance())window.setVulkanInstance(host->vulkanInstance());
#endif
        if(software){
            surface=QImage(size,QImage::Format_ARGB32_Premultiplied);
            surface.fill(Qt::black);
            window.setRenderTarget(QQuickRenderTarget::fromPaintDevice(&surface));
        }else{
            if(!control.initialize() || !control.rhi())return false;
            auto *rhi=control.rhi();
            texture.reset(rhi->newTexture(QRhiTexture::RGBA8,size,1,
                QRhiTexture::RenderTarget|QRhiTexture::UsedAsTransferSource));
            depth.reset(rhi->newRenderBuffer(QRhiRenderBuffer::DepthStencil,size));
            if(!texture->create() || !depth->create())return false;
            QRhiTextureRenderTargetDescription desc(QRhiColorAttachment(texture.get()),depth.get());
            target.reset(rhi->newTextureRenderTarget(desc));
            pass.reset(target->newCompatibleRenderPassDescriptor());
            target->setRenderPassDescriptor(pass.get());
            if(!target->create())return false;
            window.setRenderTarget(QQuickRenderTarget::fromRhiRenderTarget(target.get()));
        }
        if(!component || !component->isReady())return false;
        root=qobject_cast<QQuickItem *>(component->create(component->creationContext()));
        if(!root)return false;
        root->setParent(window.contentItem());
        root->setSize(size);
        root->setParentItem(window.contentItem());
        return true;
    }

    QImage render(){
        if(!root)return {};
        control.polishItems();
        if(software){
            control.sync();
            control.render();
            return surface.copy();
        }
        control.beginFrame();
        if(!control.commandBuffer())return {};
        control.sync();
        control.render();
        auto *rhi=control.rhi();
        QRhiReadbackResult result;
        auto *batch=rhi->nextResourceUpdateBatch();
        batch->readBackTexture(texture.get(),&result);
        control.commandBuffer()->resourceUpdate(batch);
        control.endFrame();
        if(result.data.size()<dimensions.width()*dimensions.height()*4)return {};
        QImage img(reinterpret_cast<const uchar *>(result.data.constData()),dimensions.width(),
                   dimensions.height(),QImage::Format_RGBA8888_Premultiplied);
#if QT_VERSION >= QT_VERSION_CHECK(6,9,0)
        if(rhi->isYUpInFramebuffer())return img.flipped(Qt::Vertical);
#else
        if(rhi->isYUpInFramebuffer())return img.mirrored(false,true);
#endif
        return img.copy();
    }
};

ProgramFeed::ProgramFeed(QObject *parent):QObject(parent),m_movie(new StationVideo(this)){
    connect(m_movie,&StationVideo::frame,this,[this]{if(m_mode=="video")refresh();});
    connect(m_movie,&StationVideo::prepared,this,[this]{
        if(m_mode!="video")choose("video");
        else updateRendering();
        if(!m_visible&&!onAir())m_movie->standby();
    });
    m_timer.setTimerType(Qt::PreciseTimer);
    m_timer.setSingleShot(true);
    connect(&m_timer,&QTimer::timeout,this,&ProgramFeed::render);
    m_pending.setSingleShot(true);
    connect(&m_pending,&QTimer::timeout,this,[this]{
        resetScreen(tr("No picture received. Try sharing a screen again."));
    });
}

ProgramFeed::~ProgramFeed(){
    m_height=0;m_visible=false;
    release();
    m_movie->reset();
    m_scene.reset();
}

void ProgramFeed::prepare(QQmlComponent *component,QQuickWindow *host){
    m_component=component;
    m_host=host;
    connect(host,&QObject::destroyed,this,[this]{
        m_timer.stop();m_visible=false;m_height=0;
        m_movie->reset();
        m_scene.reset();
        release();
    });
}

void ProgramFeed::display(QQuickItem *host,bool original){
    if(!host)return;
    auto *monitor=new Monitor(host);
    monitor->frame(original?m_raw:m_image);
    connect(this,original?&ProgramFeed::desktopFrame:&ProgramFeed::programFrame,monitor,&Monitor::frame);
}

bool ProgramFeed::ready() const{
    return m_error.isEmpty() && !m_image.isNull() &&
        (!screenMode() || (hasScreen() && (m_mode=="screen" || m_crop.isValid())));
}

void ProgramFeed::view(bool visible){
    if(m_visible==visible)return;
    m_visible=visible;
    if(!visible && !onAir() && sharing())release();
    if(!visible && !onAir())m_movie->standby();
    updateRendering();
}

void ProgramFeed::choose(const QString &mode){
    if(mode==m_mode)return;
    if(onAir() && (screenMode() || mode=="screen" || mode=="area"))return;
    if(mode!="party" && mode!="radio" && mode!="cover" && mode!="screen" && mode!="area" && mode!="video")return;
    if(mode=="video" && onAir() && !m_movie->loaded())return;
    if(mode!="video")m_movie->standby();
    if(sharing())release();
    m_mode=mode;
    m_error.clear();
    m_image={};
    m_scene.reset();
    if(mode=="video" && m_movie->loaded() && !m_movie->playing())m_movie->restart();
    emit changed();
    updateRendering();
}

void ProgramFeed::refresh(){
    // Coalesce changes to one picture per frame period. The encoder can
    // repeat a still indefinitely without waking the render loop.
    if((!m_visible && !onAir()) || m_timer.isActive())return;
    const int period=onAir()?33:50;
    const auto elapsed=m_lastFrame.isValid()?m_lastFrame.elapsed():period;
    m_timer.start(int(qMax<qint64>(0,period-elapsed)));
}

bool ProgramFeed::setOnAir(int height){
    if(m_height==height)return !height || ready();
    m_height=height;
    m_movie->cancel();
    if(m_mode=="video"){
        if(height)m_movie->restart();
        else m_movie->standby();
    }
    if(!height && sharing())release();
    m_scene.reset();
    updateRendering();
    if(height && !ready()){
        m_height=0;
        updateRendering();
        emit changed();
        return false;
    }
    emit changed();
    return true;
}

void ProgramFeed::updateRendering(){
    m_timer.stop();
    if(!onAir() && !m_visible){
        m_scene.reset();m_image={};
        emit programFrame({});emit changed();
        return;
    }
    if((screenMode() && !sharing()) || (m_mode=="video" && !m_movie->loaded())){
        m_image={};
        emit programFrame({});
        emit changed();
        return;
    }
    render();
}

void ProgramFeed::render(){
    if(m_rendering || (!m_visible && !onAir()))return;
    if(m_mode=="video"&&!m_movie->loaded())return;
    if(screenMode() && (m_raw.isNull() || (m_mode=="area" && !m_crop.isValid())))return;
    m_lastFrame.start();
    m_rendering=true;
    const bool wasReady=ready();
    const int h=m_height?m_height:540;
    const QSize size(h*16/9,h);
    QImage frame;
    if(m_mode=="video"){
        frame=m_movie->picture(size);
    }else if(screenMode()){
        frame=fitScreen(m_raw,m_mode=="area"?m_crop:QRectF(0,0,1,1),size);
    }else if(m_component && m_host){
        if(!m_scene){
            m_scene=std::make_unique<ProgramScene>();
            if(!m_scene->init(this,m_component,m_host,size))m_scene.reset();
        }
        if(m_scene)frame=m_scene->render();
    }
    m_rendering=false;
    if(frame.isNull()){
        m_image={};
        m_timer.stop();
        m_error=tr("Could not render the broadcast preview.");
        emit programFrame({});
        emit changed();
        if(onAir())emit lost(m_error);
        return;
    }
    m_image=std::move(frame);
    emit programFrame(m_image);
    if(ready()!=wasReady)emit changed();
}

void ProgramFeed::chooseVideo(const QUrl &url){
    if(onAir()&&screenMode())return;
    if(url.isEmpty()){
        if(onAir()&&m_mode=="video")return;
        m_movie->reset();
        if(m_mode=="video")updateRendering();
    }else m_movie->stage(url);
}

void ProgramFeed::chooseCover(const QUrl &url){
    if(!url.isEmpty()){
        const auto path=url.toLocalFile();
        QImageReader reader(path);
        const auto size=url.isLocalFile() && url.host().isEmpty() && QFileInfo(path).isFile()
            ?reader.size():QSize();
        if(size.isEmpty() || qint64(size.width())*size.height()>64000000 ||
           !QList<QByteArray>{"jpeg","png","webp"}.contains(reader.format()) || !reader.canRead()){
            emit coverError(tr("Choose a local PNG, JPEG or WebP up to 64 megapixels."));
            return;
        }
    }
    m_cover=url;
    emit changed();
    refresh();
}

QStringList ProgramFeed::monitors() const{
    QStringList names;
    if(!QGuiApplication::platformName().startsWith("wayland")){
        for(auto *screen:QGuiApplication::screens())names.append(screen->name());
    }
    return names;
}

void ProgramFeed::share(int index){
    if(onAir() || !screenMode() || !m_visible || m_capture)return;
    m_error.clear();
    m_session=new QMediaCaptureSession(this);
    m_capture=new QScreenCapture(m_session);
    m_sink=new QVideoSink(m_session);
    if(index>=0 && !QGuiApplication::platformName().startsWith("wayland")){
        auto screens=QGuiApplication::screens();
        if(index>=screens.size()){
            resetScreen(tr("The selected display is unavailable."));
            return;
        }
        m_capture->setScreen(screens[index]);
    }
#if QT_VERSION >= QT_VERSION_CHECK(6,12,0)
    m_capture->setMaximumFrameRate(30.);
#endif
    m_session->setVideoSink(m_sink);
    m_session->setScreenCapture(m_capture);
    connect(m_sink,&QVideoSink::videoFrameChanged,this,&ProgramFeed::newScreen);
    connect(m_capture,&QScreenCapture::activeChanged,this,[this](bool active){
        if(!active && sender()==m_capture)resetScreen(tr("Screen sharing ended."));
    });
    connect(m_capture,&QScreenCapture::errorOccurred,this,[this]{
        if(sender()==m_capture)resetScreen(tr("Screen sharing was canceled or unavailable. Check the desktop portal and PipeWire."));
    });
    m_pending.start(60000);
    updateRendering();
    emit changed();
    m_capture->start();
}

void ProgramFeed::newScreen(const QVideoFrame &frame){
    if(!m_capture || sender()!=m_sink || !frame.isValid())return;
    if(!m_raw.isNull() && m_mode=="area" && frame.size()!=m_raw.size()){
        resetScreen(tr("The shared display changed size. Select the area again."));
        return;
    }
    const auto image=frame.toImage();
    if(image.isNull())return;
    const bool resized=m_raw.size()!=image.size();
    m_pending.stop();
    m_raw=image;
    if(resized){
        render();
        emit changed();
    }else if(m_mode=="screen" || m_crop.isValid())refresh();
}

void ProgramFeed::previewArea(bool show){
    // Freeze the frame from before the selector appeared. Capturing a
    // monitor that contains the selector would otherwise mirror it forever.
    emit desktopFrame(show && !onAir() && m_mode=="area"?m_raw:QImage());
}

bool ProgramFeed::setCrop(QRectF area){
    if(onAir() || m_mode!="area" || !hasScreen() || !area.isValid() ||
        !QRectF(0,0,1,1).contains(area) || area.width()*m_raw.width()<16 || area.height()*m_raw.height()<16)return false;
    m_crop=area;
    render();
    emit changed();
    return true;
}

QImage ProgramFeed::fitScreen(const QImage &src,const QRectF &area,const QSize &out){
    if(src.isNull() || !area.isValid() || !QRectF(0,0,1,1).contains(area) || out.isEmpty())return {};
    // Round inward, then copy before resampling so a filter cannot sample
    // even one pixel from outside a private selection.
    const int x=qCeil(area.left()*src.width()),y=qCeil(area.top()*src.height());
    QRect rect(x,y,qFloor(area.right()*src.width())-x,qFloor(area.bottom()*src.height())-y);
    if(rect.isEmpty())return {};
    auto region=rect==src.rect()?src:src.copy(rect);
    auto size=region.size().scaled(out,Qt::KeepAspectRatio);
    QImage image(out,QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::black);
    QPainter p(&image);
    p.setRenderHint(QPainter::SmoothPixmapTransform);
    p.drawImage(QRect((out.width()-size.width())/2,(out.height()-size.height())/2,size.width(),size.height()),region);
    return image;
}

void ProgramFeed::resetScreen(const QString &error){
    if(!m_capture)return;
    const bool wasLive=onAir();
    m_pending.stop();
    auto *session=m_session;
    auto *source=m_capture;
    source->disconnect(this);
    m_sink->disconnect(this);
    m_capture=nullptr;m_sink=nullptr;m_session=nullptr;
    source->stop();
    session->deleteLater();
    m_raw={};m_image={};m_crop={};
    m_timer.stop();
    m_error=error;
    emit desktopFrame({});emit programFrame({});
    emit changed();
    if(wasLive)emit lost(error.isEmpty()?tr("Screen sharing ended. Video streaming stopped."):error);
}

void ProgramFeed::release(){
    resetScreen({});
}
