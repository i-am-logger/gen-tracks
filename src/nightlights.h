#pragma once

#include <QFuture>
#include <QImage>
#include <QStringView>
#include <QVariantList>
#include <array>
#include <vector>

class QPainter;

// Each surface owns its clock, onset detector and fireworks. Only the
// spectrum belonging to that surface ever enters this sequencer.
class NightShow {
public:
    enum Place { Harbor, Lake, Festival };
    enum Pattern { Willow, Peony, Ring, Palm };
    struct Shell {
        double when, x, y, radius, strength;
        Pattern pattern;
        unsigned seed;
        int color;
    };

    explicit NightShow(QStringView id);
    void step(double seconds, const QVariantList &bands);
    bool automatic() const { return m_auto; }
    Place place() const { return m_place; }
    Place previous() const { return m_previous; }
    double blend() const;
    double time() const { return m_time; }
    double sweep() const { return m_sweep; }
    double bass() const { return m_bass; }
    double treble() const { return m_air; }
    double energy() const { return m_energy; }
    double intensity() const { return m_intensity; }
    const std::vector<Shell> &shells() const { return m_shells; }

private:
    void change(Place next);
    void fire(bool drop, bool beat);
    void launch(double delay, double x, double y, double radius, Pattern pattern, int color);

    const bool m_auto;
    Place m_place, m_previous;
    double m_time=0, m_sweep=0, m_sinceChange=0, m_fade=1;
    double m_bass=0, m_air=0, m_energy=.54, m_intensity=.45;
    double m_lastLow=0, m_floor=0, m_dip=0, m_rise=0, m_quiet=0;
    double m_lastBeat=-1, m_lastVolley=0, m_beatPeriod=.5;
    unsigned m_sequence=0, m_seed=7347;
    std::vector<Shell> m_shells;
};

class NightLights {
public:
    static bool supports(QStringView id);
    explicit NightLights(QStringView id) : m_show(id) {}
    void advance(double seconds, const QVariantList &bands) { m_show.step(seconds,bands); }
    void paint(QPainter &p, QSizeF viewport);
private:
    struct Scenery {
        QImage sky, land, crowd;
    };
    struct Frame {
        QImage image, ripples, bloom, veil;
        void resize(QSize size);
    };
    static Scenery load(NightShow::Place place, QSize size);
    void prepare(QSize size);
    void render(NightShow::Place place, Frame &target) const;
    NightShow m_show;
    std::array<Scenery,3> m_scenes;
    std::array<QFuture<Scenery>,3> m_loading;
    Frame m_current, m_outgoing;
};
