#include <QAudioBuffer>
#include <cmath>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QPainter>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "airmix.h"
#include "theme.h"
#include "artwork.h"
#include "nightlights.h"
#include "translator.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, R"sh(#!/bin/bash
cd "$(dirname "$0")" || exit 1
if [[ $1 == eval ]]; then
    printf '%s' "$2" > mini.lua
    echo >> mini.calls
else
    echo >> calls
    cat response.json
fi
)sh");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class GenTracksTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { Q_INIT_RESOURCE(studio); QQuickStyle::setStyle("Material"); }

    void streamMixIsIndependentAndLockable() {
        Spectrum spectrum;
        Equalizer eq(&spectrum);
        Broadcast desk(&eq);
        QVERIFY(desk.deck() && desk.deck()!=&eq);
        QCOMPARE(desk.streamGain(),0.);
        QVERIFY(!desk.locked() && !desk.streamMuted() && !desk.autoLevel());
        desk.setStreamGain(-9.6);
        QCOMPARE(desk.streamGain(),-9.5);
        desk.setLocked(true);
        desk.setStreamGain(2);
        desk.setStreamMuted(true);
        desk.setAutoLevel(true);
        eq.setLevel(0.);
        QCOMPARE(desk.streamGain(),-9.5);
        QVERIFY(!desk.streamMuted() && !desk.autoLevel());
        desk.setLocked(false);
        desk.setStreamGain(200);
        QCOMPARE(desk.streamGain(),AirSettings::maximum);
        desk.setStreamGain(-200);
        desk.setStreamGain(NAN);
        QCOMPARE(desk.streamGain(),AirSettings::minimum);
    }

    void airFaderRampsAndWarnsOnSilence() {
        AirMix mix;
        AirSettings settings;
        std::array<float,AirMix::frames*2> pcm;
        const auto block=[&](float value) {
            pcm.fill(value);
            mix.process(pcm.data(),settings);
            return mix.takeMeter();
        };
        block(.5f);
        QCOMPARE(block(.5f).left,.5);
        settings.gain=-6;
        block(.5f);
        // The meter includes the last 5 ms of the fader ramp held by
        // the limiter's lookahead, even after the fader reaches its target.
        block(.5f);
        const double target=.5*std::pow(10.,-.3);
        QVERIFY(std::abs(block(.5f).right-target)<1.e-6);
        settings.muted=true;
        block(.5f);
        for(int i=2;i<int(pcm.size());i+=2) {
            QVERIFY(pcm[i]<=pcm[i-2]);
            QVERIFY(pcm[i-2]-pcm[i]<.001);
        }
        block(.5f);
        for(int i=0;i<605;++i) {
            auto m=block(.5f);
            QVERIFY(m.left==0 && m.right==0 && !m.silent);
        }
        settings.muted=false;
        for(int i=0;i<599;++i)QVERIFY(!block(0).silent);
        QVERIFY(block(0).silent);
        QVERIFY(!block(.5f).silent);
        QVERIFY(std::abs(block(.5f).left-target)<1.e-6);
    }

    void limiterCatchesPeaksAcrossBlocksWithoutMovingStereo() {
        AirMix mix;
        AirSettings settings;
        settings.gain=6;
        std::array<float,AirMix::frames*2> pcm;
        for(int n=0;n<4;++n) {
            for(int i=0;i<AirMix::frames;++i) {
                pcm[2*i]=(n==1 && (i==0 || i==239 || i==479))?-1.f:.15f;
                pcm[2*i+1]=-.25f*pcm[2*i];
            }
            mix.process(pcm.data(),settings);
            const auto meter=mix.takeMeter();
            QCOMPARE(meter.overloaded,n==1);
            if(n==1) {
                QVERIFY(meter.reduction>6.9);
                QVERIFY(meter.left>.891 && meter.left<.892);
            }
            for(int i=0;i<AirMix::frames;++i) {
                QVERIFY(std::abs(pcm[2*i])<.891252);
                QCOMPARE(pcm[2*i+1],-.25f*pcm[2*i]);
            }
        }
        pcm.fill(NAN);
        mix.process(pcm.data(),settings);
        for(float value:pcm)QVERIFY(std::isfinite(value));
    }

    void autoLevelFollowsLoudnessAndPreservesManualTrim() {
        AirMix mix;
        AirSettings settings;
        settings.autoLevel=true;
        const auto tone=[&](double level,int blocks) {
            std::array<float,AirMix::frames*2> pcm;
            AirMeter meter;
            for(int n=0;n<blocks;++n) {
                for(int i=0;i<AirMix::frames;++i)
                    pcm[2*i]=pcm[2*i+1]=float(level*std::sin(i*6.283185307179586/48));
                mix.process(pcm.data(),settings);
                meter=mix.takeMeter();
            }
            return meter;
        };
        const auto quiet=tone(.055,600);
        const auto loud=tone(.5,600);
        QVERIFY(quiet.adjustment>8 && loud.adjustment<-9);
        QVERIFY(std::abs(quiet.left-loud.left)<.002);
        QVERIFY(std::abs(20*std::log10(loud.left)+16.)<.1);
        settings.gain=-6;
        const auto trimmed=tone(.5,100);
        QVERIFY(std::abs(20*std::log10(trimmed.left/loud.left)+6.)<.01);
        const auto silence=tone(0,800);
        QVERIFY(silence.silent && silence.adjustment<0);
        settings.autoLevel=false;
        const auto manual=tone(.5,5);
        QVERIFY(manual.adjustment==0 && manual.left>.25 && manual.left<.251);
    }

    void voiceDucksMusicWithoutAttenuatingTheHost() {
        AirMix mix;
        AirSettings s;
        std::array<float,AirMix::frames*2> song{},mic{},desktop{};
        // Put the voice and music on opposite sides to measure each path.
        const auto block=[&](float host,float app=0.f) {
            for(int i=0;i<AirMix::frames;++i) {
                song[2*i]=.4f;song[2*i+1]=0;
                mic[2*i+1]=host;
                desktop[2*i+1]=app;
            }
            mix.process(song.data(),s,mic.data(),desktop.data());
            return mix.takeMeter();
        };
        for(int i=0;i<60;++i)QCOMPARE(block(.002f).ducking,0.);
        QCOMPARE(block(.25f).ducking,0.);
        QCOMPARE(block(0).ducking,0.);
        for(int i=0;i<8;++i)block(.25f);
        auto meter=block(.25f);
        QCOMPARE(meter.ducking,12.);
        QVERIFY(std::abs(meter.left-.4*std::pow(10.,-.6))<1.e-6);
        QCOMPARE(meter.right,.25);
        QCOMPARE(meter.mic,.25);
        for(int i=0;i<30;++i)QCOMPARE(block(0).ducking,12.);
        for(int i=0;i<12;++i)block(0);
        const auto returning=block(0);
        QVERIFY(returning.ducking>8 && returning.ducking<12);
        for(int i=0;i<65;++i)block(0);
        QVERIFY(std::abs(block(0).left-.4)<1.e-6);
        s.autoDuck=false;
        for(int i=0;i<10;++i)QCOMPARE(block(.25f).ducking,0.);
        s.lowerMusic=true;
        s.duckAmount=18;
        for(int i=0;i<10;++i)block(.25f,.125f);
        meter=block(.25f,.125f);
        QCOMPARE(meter.ducking,18.);
        QCOMPARE(meter.right,.375);
        s.autoDuck=true;
        s.duckDesktop=true;
        for(int i=0;i<10;++i)block(.25f,.125f);
        meter=block(.25f,.125f);
        QCOMPARE(meter.ducking,18.);
        QVERIFY(std::abs(meter.right-(.25+.125*std::pow(10.,-.9)))<1.e-6);
        s.musicMuted=true;
        s.micGain=-6;
        for(int i=0;i<3;++i)meter=block(.25f);
        QCOMPARE(meter.left,0.);
        QVERIFY(std::abs(meter.right-.25*std::pow(10.,-.3))<1.e-6);
        s.muted=true;
        for(int i=0;i<3;++i)meter=block(.25f,.25f);
        QVERIFY(meter.right==0 && meter.left==0 && meter.mic>0 && meter.desktop>0);
    }

    void talkOverAndVoiceDropsShareOneCut() {
        AirMix mix;
        AirSettings s;
        s.duckAmount=14.5;s.attack=100;s.release=200;s.voiceGain=-6;
        std::array<float,AirMix::frames*2> song{},mic{},clip{};
        std::array<float,AirMix::frames*3> cue{};
        const auto block=[&](bool dropping,bool speaking,double cut=0.) {
            for(int i=0;i<AirMix::frames;++i) {
                song[2*i]=.4f;song[2*i+1]=0;
                mic[2*i+1]=speaking?.125f:0.f;
                clip[2*i+1]=.125f;
                cue[3*i+1]=.08f;
                cue[3*i+2]=float(1.-std::pow(10.,-cut/20));
            }
            mix.process(song.data(),s,mic.data(),nullptr,dropping?clip.data():nullptr,cut>0?cue.data():nullptr);
            return mix.takeMeter();
        };
        block(false,false);
        s.lowerMusic=true;
        for(int i=1;i<=10;++i)QVERIFY(std::abs(block(true,true).ducking-i*1.45)<1.e-6);
        for(int i=0;i<3;++i)block(true,true,9.);
        auto levels=block(true,true,9.);
        QVERIFY(std::abs(levels.music-.4*std::pow(10.,-14.5/20))<1.e-6);
        QVERIFY(std::abs(levels.voice-(.08+.125*std::pow(10.,-.3)))<1.e-6);
        QVERIFY(std::abs(levels.right-(.125+levels.voice))<1.e-6);
        // The deeper scheduled reduction wins, without multiplying cuts.
        for(int i=0;i<3;++i)levels=block(true,true,22.);
        QVERIFY(std::abs(levels.left-.4*std::pow(10.,-1.1))<1.e-6);
        s.musicMuted=true;
        for(int i=0;i<3;++i)levels=block(true,true,22.);
        QCOMPARE(levels.left,0.);
        QVERIFY(levels.right>.26);
        // A zero depth is valid, even with all triggers still engaged.
        s.musicMuted=false;s.duckAmount=0;
        for(int i=0;i<20;++i)levels=block(true,true);
        QCOMPARE(levels.ducking,0.);
        QVERIFY(std::abs(block(true,true).left-.4)<1.e-6);
        // At 0% only the backing music is silent. The microphone and
        // recorded voice remain at the same level through the fade.
        s.duckAmount=AirSettings::silentDepth;
        for(int i=0;i<12;++i)levels=block(true,true);
        QCOMPARE(levels.music,0.);
        QVERIFY(levels.mic>.12&&levels.voice>.06);
        s.duckAmount=-20.*std::log10(.5);
        for(int i=0;i<24;++i)levels=block(true,true);
        QVERIFY(std::abs(levels.music-.2)<1.e-6);
        s.lowerMusic=false;s.autoDuck=false;s.duckAmount=7.5;
        for(int i=0;i<11;++i)levels=block(true,false);
        QCOMPARE(levels.ducking,7.5);
        for(int i=0;i<26;++i)levels=block(false,false);
        QCOMPARE(levels.ducking,0.);
    }

    void inputMixProtectsPeaksAndBoundsStaleAudio() {
        AirMix mix;
        AirSettings s;
        std::array<float,AirMix::frames*2> signal,extra;
        signal.fill(.7f);extra.fill(.7f);
        extra[0]=NAN;extra[1]=INFINITY;
        mix.process(signal.data(),s,extra.data(),extra.data());
        auto levels=mix.takeMeter();
        QVERIFY(levels.overloaded && levels.reduction>7);
        for(const auto x:signal)QVERIFY(std::isfinite(x) && std::abs(x)<.891252);
        AirBuffer buffer;
        signal.fill(.5f);
        for(int i=0;i<5;++i)buffer.push(signal.data(),sizeof(signal));
        extra.fill(0);
        buffer.add(extra.data());
        QCOMPARE(extra[0],0.f);
        signal.fill(.2f);
        for(int i=0;i<21;++i)buffer.push(signal.data(),sizeof(signal));
        buffer.add(extra.data());
        QCOMPARE(extra[0],.2f);
        buffer.add(extra.data());
        QCOMPARE(extra[0],.4f);
        buffer.clear();
        buffer.add(extra.data());
        QCOMPARE(extra[0],.4f);
    }

    void everyBandAdjustsOnlyItsRange() {
        ToneFilter filter;
        const auto measure=[&](double hz, const ToneFilter::Gains &gains,double gain=0.){
            constexpr int frames=48000;
            std::vector<float> samples(frames*2);
            for (int i=0;i<frames;++i)
                samples[i*2]=float(.07*std::sin(6.283185307179586*hz*i/48000.));
            const auto before=samples;
            filter.configure(gains,gain);
            filter.reset();
            filter.process(samples.data(),frames);
            double in=0.,out=0.;
            for (int i=frames/2;i<frames;++i) {
                if (samples[2*i+1]!=0.) return 1.e6;
                in+=before[2*i]*before[2*i];
                out+=samples[2*i]*samples[2*i];
            }
            return 10.*std::log10(out/in);
        };
        QCOMPARE(measure(1000,{}),0.);
        QVERIFY(std::abs(measure(1000,{},-6)+6)<.01);
        for (int band=0;band<ToneFilter::bands;++band) {
            ToneFilter::Gains gains{};
            gains[band]=(band%2?8:-8);
            QVERIFY(std::abs(measure(31.25*(1<<band),gains)-gains[band])<.05);
            QVERIFY(std::abs(measure(band>4?63:8000,gains))<.1);
        }
    }

    void liveFilterProtectsPeaksAndBypasses() {
        ToneFilter filter;
        ToneFilter::Gains gains{};
        std::array<float,258> input{};
        for (int i=0;i<int(input.size());++i) input[i]=float(.95*std::cos(i*.071));
        for (int n=0;n<80;++n) {
            gains.fill(n%3?-12:12);
            filter.configure(gains,12);
            auto samples=input;
            filter.process(samples.data(),int(samples.size())/2);
            for (float x:samples) QVERIFY(std::isfinite(x) && std::abs(x)<=1.);
        }
        filter.configure({},0.);
        for (int i=0;i<12;++i) {
            auto samples=input;
            filter.process(samples.data(),int(samples.size())/2);
            if (i==11) QVERIFY(samples==input);
        }
    }

    void spectrumTracksDecodedFrequencies() {
        QAudioFormat format;
        format.setChannelCount(2);
        format.setSampleFormat(QAudioFormat::Float);
        format.setSampleRate(48000);
        Spectrum spectrum;
        auto sine=[&](float hz) {
            QAudioBuffer samples(4096,format);
            auto *pcm=samples.data<float>();
            for(int i=0;i<samples.frameCount();i++)
                pcm[2*i]=pcm[2*i+1]=.5f*std::sin(6.2831853f*i*hz/48000);
            spectrum.receive(samples);
            return spectrum.levels();
        };
        auto peak=[](const QVariantList &values){
            int index=0;
            for(int j=1;j<values.size();j++)
                if(values[j].toReal()>values[index].toReal())index=j;
            return index;
        };
        auto low=sine(250);
        auto high=sine(5000);
        QCOMPARE(low.size(),40);
        QVERIFY(peak(low)<peak(high)-8);
        QCOMPARE(spectrum.recentBands().size(),10);
        QTRY_VERIFY(spectrum.recentBands().isEmpty());
        QVERIFY(low[peak(low)].toReal()>.7);
        for(const auto &value:sine(0))QCOMPARE(value.toReal(),0.);
        spectrum.observe(nullptr);
        QVERIFY(spectrum.levels().isEmpty());
    }

    void nightLightsFollowTheSignal() {
        NightShow bass(u"harbor"), hats(u"harbor");
        for(int i=0;i<180;i++){
            bass.step(1./30,{});
            hats.step(1./30,{});
        }
        QVERIFY(bass.shells().empty() && hats.shells().empty());
        const QVariantList kick{.96,.9,.82,0,0,0,0,0,0,0};
        const QVariantList shimmer{0,0,0,0,0,0,0,.82,.9,.96};
        bass.step(1./30,kick);
        hats.step(1./30,shimmer);
        QVERIFY(bass.bass()>.8 && hats.bass()==0.);
        QVERIFY(hats.treble()>.5 && bass.treble()==0.);
        QVERIFY(!bass.shells().empty() && hats.shells().empty());
        QCOMPARE(bass.shells().front().when,bass.time());
        const auto first=bass.shells().size();
        for(int i=0;i<10;i++)bass.step(1./30,kick);
        QCOMPARE(bass.shells().size(),first);
        const auto drive=bass.intensity();
        for(int i=0;i<190;i++)bass.step(1./30,{});
        QVERIFY(bass.intensity()<drive*.1 && bass.shells().empty());
        QCOMPARE(hats.time(),6.+1./30);
    }

    void nightLightsMixAndHold() {
        const QVariantList full{.91,.88,.85,.82,.77,.72,.62,.57,.55,.6};
        const QVariantList soft{.22,.24,.22,.34,.34,.39,.34,.34,.33,.34};
        NightShow show(u"nightlights"), pinned(u"lake");
        auto play=[&](int ticks,const QVariantList &bands){
            for(int i=0;i<ticks;i++){
                show.step(.05,bands);
                pinned.step(.05,bands);
            }
        };
        play(240,{}); // Silence must not advance the automatic cuts.
        play(25,soft);
        play(40,full);
        QCOMPARE(show.place(),NightShow::Harbor);
        play(200,full);
        play(31,soft);
        play(1,full);
        QCOMPARE(show.place(),NightShow::Festival);
        QCOMPARE(show.previous(),NightShow::Harbor);
        QCOMPARE(show.blend(),0.);
        play(16,full);
        QVERIFY(show.blend()>.25 && show.blend()<.65);
        play(25,full);
        QCOMPARE(show.blend(),1.);
        play(260,soft);
        QCOMPARE(show.place(),NightShow::Lake);
        play(820,full);
        QCOMPARE(show.place(),NightShow::Festival);
        play(820,full);
        QCOMPARE(show.place(),NightShow::Harbor);
        QCOMPARE(pinned.place(),NightShow::Lake);
        QCOMPARE(pinned.blend(),1.);
        for(int i=0;i<3500;i++){
            play(1,i%10==0?full:soft);
            QVERIFY(show.shells().size()<=16);
        }
    }

    void nightLightsDissolveBetweenLiveScenes() {
        const QVariantList full{.91,.88,.85,.82,.77,.72,.62,.57,.55,.6};
        const QVariantList soft{.22,.24,.22,.34,.34,.39,.34,.34,.33,.34};
        NightLights show(u"nightlights"), harbor(u"harbor"), festival(u"festival");
        auto play=[&](int ticks,const QVariantList &bands){
            for(int i=0;i<ticks;i++)
                for(auto *view:{&show,&harbor,&festival})view->advance(.025,bands);
        };
        auto picture=[](NightLights &view) {
            QImage frame(640,360,QImage::Format_ARGB32_Premultiplied);
            frame.fill(Qt::transparent);
            QPainter p(&frame);
            view.paint(p,frame.size());
            p.end();
            return frame;
        };
        play(520,full);
        QCOMPARE(picture(show),picture(harbor));
        play(60,soft);
        play(1,full);
        QCOMPARE(picture(show),picture(harbor));
        play(35,full);
        const auto midpoint=picture(show);
        const auto a=picture(harbor), b=picture(festival);
        QVERIFY(midpoint!=a && midpoint!=b);
        for(int y=0;y<360;y+=11)for(int x=0;x<640;x+=11){
            const auto color=midpoint.pixel(x,y);
            QCOMPARE(qAlpha(color),255);
            const int expected=(qGray(a.pixel(x,y))+qGray(b.pixel(x,y)))/2;
            QVERIFY(qAbs(qGray(color)-expected)<=3);
        }
        play(36,full);
        QCOMPARE(picture(show),picture(festival));
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start, and once more when the event socket connects.
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void omarchyRemovesTheFrameOnlyForTheMiniPlayer() {
        QTemporaryDir dir, hypr;
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, fakeHyprctl(hypr.path()), events.fullServerName());
        QWindow mini;
        theme.watchMiniPlayer(&mini);
        QTRY_VERIFY(events.hasPendingConnections());
        auto *server = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        const auto requests = hypr.filePath("mini.calls");
        QCOMPARE(lines(requests), 0);
        mini.show();
        QTRY_COMPARE(lines(requests), 1);
        QFile script(hypr.filePath("mini.lua"));
        QVERIFY(script.open(QIODevice::ReadOnly));
        const auto rule = QString::fromUtf8(script.readAll());
        QVERIFY(rule.contains("hl.plugin.hyprbars"));
        QVERIFY(rule.contains("not gen_tracks_mini_frameless"));
        QVERIFY(rule.contains("border_size = 0"));
        QVERIFY(rule.contains("decorate = false"));
        QVERIFY(rule.contains("rounding = 0"));
        QVERIFY(rule.contains("no_blur = true"));
        QVERIFY(rule.contains("no_shadow = true"));
        QVERIFY(rule.contains("no_glow = true"));
        QVERIFY(rule.contains("[\"hyprbars:no_bar\"] = true"));
        QVERIFY(rule.contains("class = \"^gen-tracks$\""));
        const auto pattern = QRegularExpression("initial_title = \"([^\"]+)\"").match(rule);
        QVERIFY(pattern.hasMatch());
        const QRegularExpression title(pattern.captured(1));
        QVERIFY(!title.match("Gen Tracks").hasMatch());
        QVERIFY(!title.match("Mini player themes").hasMatch());
        const auto catalogs = QDir(":/i18n").entryInfoList({"*.json"}, QDir::Files);
        QVERIFY(!catalogs.isEmpty());
        for (const auto &file : catalogs) {
            const auto name = readCatalog(file.filePath()).value("Mini player").toString("Mini player");
            QVERIFY2(title.match(name).hasMatch(), qPrintable(name));
        }
        server->write("configreloaded>>\n");
        QTRY_COMPARE(lines(requests), 2);
        mini.hide();
        server->write("configreloaded>>\n");
        QTRY_COMPARE(lines(hypr.filePath("calls")), 4);
        QCOMPARE(lines(requests), 2);
        mini.show();
        QTRY_COMPARE(lines(requests), 3);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp language and theme, so the test never depends on the desktop's.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend;

        QQmlApplicationEngine engine;
        installArtwork(engine);
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QVERIFY(item(window->contentItem(), "studio"));
        QTest::keyClick(window, Qt::Key_F1);
        auto *help = window->findChild<QObject *>("help");
        QVERIFY(help);
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(GenTracksTests)
#include "gen-tracks_tests.moc"
