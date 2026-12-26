#include "artwork.h"
#include <QFile>
#include <QImage>
#include <QPainter>
#include <QPainterPath>
#include <QQuickImageProvider>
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
        painter.drawImage(QRect(0, 0, edge, edge), cover);
        *size = image.size();
        return image;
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
}
