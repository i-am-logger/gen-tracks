#pragma once
#include "nightlights.h"
#include <QQuickPaintedItem>
#include <QImage>
#include <array>
#include <memory>
class Spectrum;

// A single bounded, software-compatible surface below the player controls.
// Qt Quick's frame clock calls advance only while the view is actually live.
class PartyArt final : public QQuickPaintedItem {
    Q_OBJECT
public:
    PartyArt(QQuickItem *host, Spectrum *analyzer);
    Q_INVOKABLE void advance(const QString &effect, double delta, bool live);
    void paint(QPainter *p) override;
private:
    void resizeSurface();
    void prepareBackdrop();
    void accents(QPainter &p,double w,double h) const;
    void halo(QPainter &p, double w,double h) const;
    void silk(QPainter &p, double w,double h) const;
    void prism(QPainter &p, double w,double h) const;
    void terrain(QPainter &p, double w,double h) const;
    double level(double x) const;
    Spectrum *m_analyzer;
    QString m_effect;
    std::unique_ptr<NightLights> m_night;
    QImage m_backdrop;
    double m_scale=1;
    double m_time=0,m_pending=0,m_bass=0;
    std::array<double,40> m_bars{};
};
