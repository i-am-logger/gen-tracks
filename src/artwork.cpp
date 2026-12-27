#include "artwork.h"
#include <QFile>
#include <array>
#include <cmath>
#include <QImage>
#include <QImageReader>
#include <QPainter>
#include <QPainterPath>
#include <QQuickImageProvider>
#include <QRandomGenerator>
#include <QQmlEngine>
#include <QSvgRenderer>
#include <QUrl>

namespace {
class Icons : public QQuickImageProvider {
public:
    Icons() : QQuickImageProvider(Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override {
        const auto parts = id.split('/');
        const int edge = qBound(8, requested.width() > 0 ? requested.width() : 48, 512);
        QImage image(edge, edge, QImage::Format_ARGB32_Premultiplied);
        image.fill(Qt::transparent);
        *size = image.size();
        if (parts.size() < 2 || parts[0].contains('.'))
            return image;
        QFile file(":/icons/" + parts[0] + ".svg");
        if (!file.open(QIODevice::ReadOnly)) {
            qWarning() << "Missing icon" << parts[0];
            return image;
        }
        const auto color = QColor("#" + parts[1]).name().toLatin1();
        auto data = file.readAll().replace("currentColor", color).replace("stroke-width=\"2\"", "stroke-width=\"1.85\"");
        if (parts.value(2) == "fill")
            data.replace("fill=\"none\"", "fill=\"" + color + "\"");
        QSvgRenderer renderer(data);
        QPainter painter(&image);
        renderer.render(&painter);
        return image;
    }
};

QImage builtinCover(int index) {
    static const QImage atlas(":/covers.png");
    const int side = atlas.width() / 4;
    return atlas.copy((index % 4) * side + 2, (index / 4) * side + 2, side - 4, side - 4);
}

// Build a smooth color field from the cover, including on the software
// renderer. This runs in the asynchronous image provider once per cover.
QImage coverColors(const QImage &cover) {
    constexpr int n=9, side=128;
    auto small=cover.scaled(n,n,Qt::IgnoreAspectRatio,Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB32);
    std::array<std::array<float,n>,side> weights{};
    for(int i=0;i<side;++i) {
        float sum=0;
        for(int j=0;j<n;++j){
            const float d=(i+.5f)*n/side-.5f-j;
            weights[i][j]=std::exp(-d*d*.72f);
            sum+=weights[i][j];
        }
        for(auto &w:weights[i])w/=sum;
    }
    QImage out(side,side,QImage::Format_RGB32);
    for(int y=0;y<side;++y){
        auto *row=reinterpret_cast<QRgb*>(out.scanLine(y));
        for(int x=0;x<side;++x){
            float r=0,g=0,b=0;
            for(int j=0;j<n;++j){
                const auto *pixel=reinterpret_cast<const QRgb*>(small.constScanLine(j));
                for(int i=0;i<n;++i){
                    const float k=weights[x][i]*weights[y][j];
                    r+=k*qRed(pixel[i]);
                    g+=k*qGreen(pixel[i]);
                    b+=k*qBlue(pixel[i]);
                }
            }
            row[x]=qRgb(qRound(r),qRound(g),qRound(b));
        }
    }
    return out;
}

class Covers : public QQuickImageProvider {
public:
    Covers() : QQuickImageProvider(Image, ForceAsynchronousImageLoading) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override {
        const auto parts = id.split('/');
        const int index = qBound(0, parts[0].toInt(), 15);
        const int edge = qBound(16, requested.width() > 0 ? requested.width() : 310, 800);
        const double r = qBound(0.0, parts.value(1).toDouble() / 1000.0, 0.5) * edge;
        QImage image(edge,edge,QImage::Format_ARGB32_Premultiplied);
        image.fill(Qt::transparent);
        QPainter painter(&image);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.setRenderHint(QPainter::SmoothPixmapTransform);
        QPainterPath mask;
        mask.addRoundedRect(QRectF(0, 0, edge, edge), r, r);
        painter.setClipPath(mask);
        QImage cover;
        if (parts.size() >= 3) {
            const auto path = QUrl::fromPercentEncoding(parts.mid(2).join('/').toUtf8());
            cover.load(path, "JPEG");
        }
        if (cover.isNull())
            cover = builtinCover(index);
        if (parts.value(1)=="wash") {
            auto wash=coverColors(cover);
            *size=wash.size();
            return wash;
        }
        painter.drawImage(QRect(0, 0, edge, edge), cover);
        *size = image.size();
        return image;
    }
};

// Clip materials in the provider, once at the target resolution. In particular
// Orbit needs true transparent corners even with Qt's software scene graph.
class DeckMaterials final : public QQuickImageProvider {
public:
    DeckMaterials(): QQuickImageProvider(Image, ForceAsynchronousImageLoading) {}
    QImage requestImage(const QString &key, QSize *size, const QSize &requested) override {
        struct Shell { QString name; QRect crop; int radius; };
        static const Shell shells[] = {
            {"orbit", {8,7,1236,1236},618}, {"tape", {21,21,1543,951},46},
            {"vinyl",{0,0,1727,910},47}, {"horizon",{0,0,1672,941},58}
        };
        for (const auto &shell : shells) {
            if (key!=shell.name) continue;
            const QImage material(":/decks/"+key+".jpg");
            if (material.isNull()) return {};
            const int w=qBound(100,requested.width(),shell.crop.width());
            const double scale=double(w)/shell.crop.width();
            *size=QSize(w,qRound(shell.crop.height()*scale));
            QImage image(*size,QImage::Format_ARGB32_Premultiplied);
            image.fill(Qt::transparent);
            QPainter p(&image);
            p.setRenderHints(QPainter::Antialiasing|QPainter::SmoothPixmapTransform);
            QPainterPath outline;
            outline.addRoundedRect(image.rect(),shell.radius*scale,shell.radius*scale);
            p.setClipPath(outline);
            p.drawImage(image.rect(),material,shell.crop);
            return image;
        }
        return {};
    }
};

class ScenePreviews final : public QQuickImageProvider {
public:
    ScenePreviews():QQuickImageProvider(Image,ForceAsynchronousImageLoading) {}
    QImage requestImage(const QString &key,QSize *size,const QSize &requested) override {
        if (key.contains('/') || key.contains('.')) return {};
        QImageReader reader(":/scenes/"+key+".jpg");
        const int w=qBound(80,requested.width(),640);
        *size=QSize(w,qRound(w*9./16));
        reader.setScaledSize(*size);
        QImage image(*size,QImage::Format_ARGB32_Premultiplied);
        image.fill(Qt::transparent);
        QPainter painter(&image);
        painter.setRenderHint(QPainter::Antialiasing);
        QPainterPath outline;
        outline.addRoundedRect(image.rect(),w*.047,w*.047);
        painter.setClipPath(outline);
        painter.drawImage(0,0,reader.read());
        return image;
    }
};

// The radio gallery and the stream share these scalable backgrounds. Only
// the sleeve, track text and live instruments above them need to move.
class RadioArt final : public QQuickImageProvider {
public:
    RadioArt():QQuickImageProvider(Image) {}
    QImage requestImage(const QString &id,QSize *size,const QSize &requested) override {
        const int w=qBound(240,requested.width(),1920);
        *size=QSize(w,qRound(w*9./16));
        QImage art(*size,QImage::Format_RGB32);
        QPainter p(&art);
        p.setRenderHint(QPainter::Antialiasing);
        p.scale(w/1280.,w/1280.);
        QRandomGenerator noise(144);
        if(id=="sleeve"){
            p.fillRect(0,0,1280,724,QColor("#f2ebd8"));
            // Paper stock, a pressed record with four reflecting bands and
            // a shadow at the open edge of the sleeve.
            const QPointF center(434,368);
            QRadialGradient shadow(center+QPointF(2,15),252);
            shadow.setColorAt(.84,QColor("#990c0711"));
            shadow.setColorAt(1,Qt::transparent);
            p.fillRect(0,0,800,724,shadow);
            p.setPen(Qt::NoPen);
            QConicalGradient disc(center,8);
            for(int i=0;i<4;++i){
                disc.setColorAt(i*.25,QColor("#0e1012"));
                disc.setColorAt(i*.25+.045,QColor("#18181a"));
                disc.setColorAt(i*.25+.112,i%2?QColor("#2c3034"):QColor("#50555a"));
                disc.setColorAt(i*.25+.169,QColor("#1c1b1d"));
            }
            disc.setColorAt(1,QColor("#0e1012"));
            p.setBrush(disc);
            p.drawEllipse(center,232,232);
            p.setBrush(Qt::NoBrush);
            for(int i=0;i<64;++i){
                const double radius=228-i*2.2;
                p.setPen(QPen(QColor(0,0,0,noise.bounded(60,155)),i%15==0?2.2:.8));
                p.drawEllipse(center,radius,radius);
            }
            p.setPen(QPen(QColor("#92635742"),1));
            p.setBrush(QColor("#e75529"));p.drawEllipse(center,78,78);
            QLinearGradient shade(536,0,587,0);
            shade.setColorAt(0,QColor("#ad0e0b0b"));shade.setColorAt(1,Qt::transparent);
            p.fillRect(536,139,51,466,shade);
            p.fillRect(63,139,478,482,QColor("#38221809"));
            p.end();
            for(int y=0;y<art.height();++y){
                auto *line=reinterpret_cast<QRgb *>(art.scanLine(y));
                for(int x=0;x<w;++x){
                    const auto c=line[x];
                    const int n=noise.bounded(-5,6);
                    line[x]=qRgb(qBound(0,qRed(c)+n,255),qBound(0,qGreen(c)+n,255),qBound(0,qBlue(c)+n,255));
                }
            }
        }else if(id=="dusk"){
            QLinearGradient sky(0,0,0,720);
            sky.setColorAt(0,QColor("#110e35"));sky.setColorAt(.29,QColor("#52327f"));
            sky.setColorAt(.63,QColor("#ec5f7b"));sky.setColorAt(.82,QColor("#ffb55d"));
            sky.setColorAt(1,QColor("#0a061a"));
            p.fillRect(0,0,1280,724,sky);
            p.setPen(Qt::NoPen);
            for(int i=0;i<460;++i){
                p.setBrush(QColor(255,225,206,noise.bounded(60,215)));
                const auto r=noise.generateDouble()*1.1+.3;
                p.drawEllipse(QPointF(noise.bounded(1280),noise.bounded(355)),r,r);
            }
            QRadialGradient glow(936,372,370);
            glow.setColorAt(.4,QColor("#9fff954f"));glow.setColorAt(1,Qt::transparent);
            p.fillRect(0,0,1280,720,glow);
            QPainterPath sun;
            sun.addEllipse(QPointF(936,366),206,206);
            p.save();p.setClipPath(sun);
            QLinearGradient light(0,160,0,566);
            light.setColorAt(0,QColor("#fff299"));light.setColorAt(.6,QColor("#ff995c"));
            light.setColorAt(1,QColor("#fc3676"));
            p.fillRect(700,150,475,174,light);
            for(int j=0;j<12;++j)p.fillRect(700,326+22*j,475,20-j,light);
            p.restore();
            for(int j=0;j<6;++j){
                QPainterPath peak;
                peak.moveTo(0,724);
                for(int i=0;i<=1280;i+=4){
                    const double y=446+33*j+49*std::sin(i*.008+j*14)+14*std::cos(i*.031-j)
                        +6*std::sin(i*.067+j)+noise.bounded(7);
                    peak.lineTo(i,y);
                }
                peak.lineTo(1280,724);peak.closeSubpath();
                p.fillPath(peak,QColor(87-j*15,30-j*4,108-j*16,162+j*18));
            }
            QLinearGradient shade(0,0,940,0);
            shade.setColorAt(0,QColor("#ed100c2c"));shade.setColorAt(1,Qt::transparent);
            p.fillRect(0,0,1280,724,shade);
        }else{
            QRadialGradient glow(390,376,870);
            glow.setColorAt(0,QColor("#153531"));glow.setColorAt(1,QColor("#070c0f"));
            p.fillRect(0,0,1280,724,glow);
            p.setPen(QColor("#3275b993"));
            for(int i=0;i<=40;++i)p.drawLine(60+29*i,186,60+29*i,455);
            for(int i=0;i<9;++i)p.drawLine(60,186+33*i,1220,186+33*i);
        }
        return art;
    }
};
}
static void initCoverResource() {
    static const bool ready = [] { Q_INIT_RESOURCE(studio); return true; }();
    Q_UNUSED(ready)
}

// Rust owns the scratch file and embeds this same tile in tagged copies.
// QImage encoding works without a display or a QGuiApplication in CLI mode.
extern "C" bool gen_tracks_write_cover(unsigned char index, int fd) {
    initCoverResource();
    QFile output;
    if (index > 15 || !output.open(fd, QIODevice::WriteOnly, QFile::DontCloseHandle))
        return false;
    return builtinCover(index).save(&output, "PNG") && output.flush();
}

void installArtwork(QQmlEngine &engine) {
    engine.addImageProvider("mark", new Icons);
    engine.addImageProvider("cover", new Covers);
    engine.addImageProvider("deck", new DeckMaterials);
    engine.addImageProvider("scene", new ScenePreviews);
    engine.addImageProvider("radio", new RadioArt);
}
