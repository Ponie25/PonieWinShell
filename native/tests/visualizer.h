#pragma once
#include <atomic>
// Replay previously verified 48 kHz reference bands without sound or loopback.
// Pace inputs independently from the render thread, log each publication, and
// check that a quiet canvas stops requesting frames once the bars have decayed.
class VisualizerTest final : public QObject {
    Config &config;
    Audio &audio;
    QElapsedTimer clock;
    QPointer<QQuickWindow> window;
    const QStringList styles={"mirror","wave","dots","liquid","orb","bars"};
    QList<QVariantList> frames;
    int phase=0,sent=0;
    qint64 start=0;
    std::atomic<int> swaps{0};
    int initial=0;
    void fail(const char *message){
        qWarning()<<"Visualizer"<<phase<<sent<<message;
        qGuiApp->exit(117);
    }
    void begin(){
        if(!config.desktopCommand(QVariantList{"wset","visualizer","style",styles[phase]})){
            fail("style");return;
        }
        QTimer::singleShot(450,this,[this]{
            if(!window || window->property("sty")!=styles[phase] || !window->isVisible()){
                fail("window state");return;
            }
            sent=0;
            initial=swaps.load();
            start=clock.nsecsElapsed();
            fprintf(stderr,"viz begin %s %lld\n",qPrintable(styles[phase]),start);
            send();
        });
    }
    void send(){
        constexpr int count=720;
        if(sent==count){
            const auto drawn=swaps.load()-initial;
            fprintf(stderr,"viz end %s %lld %d %d\n",qPrintable(styles[phase]),clock.nsecsElapsed(),sent,drawn);
            if(drawn<30){fail("too few swaps");return;}
            // Capture a settled frame outside the timed interval. The waveform
            // must be identical regardless of the canvas render strategy.
            QTimer::singleShot(180,this,[this]{
                const auto name=qEnvironmentVariable("PONIE_TEST_OUTPUT")+"/viz-"+styles[phase]+".png";
                if(!window || !window->grabWindow().save(name)){fail("snapshot");return;}
                if(++phase<styles.size()){begin();return;}
                sent=0;
                silence();
            });
            return;
        }
        fprintf(stderr,"viz input %lld\n",clock.nsecsElapsed());
        audio.spectrumFrame(frames[sent%frames.size()]);
        ++sent;
        const auto delay=start+sent*1000000000LL/240-clock.nsecsElapsed();
        QTimer::singleShot(qMax(1,int((delay+999999)/1000000)),Qt::PreciseTimer,this,[this]{send();});
    }
    void silence(){
        if(sent++<64){
            audio.spectrumFrame(QVariantList(64,QVariant(0)));
            QTimer::singleShot(10,this,[this]{silence();});
            return;
        }
        QTimer::singleShot(550,this,[this]{
            initial=swaps.load();
            QTimer::singleShot(1500,this,[this]{
                const auto extra=swaps.load()-initial;
                fprintf(stderr,"viz idle %d\n",extra);
                if(extra!=0){fail("redraw during silence");return;}
                if(!config.desktopCommand(QVariantList{"widget","visualizer","off"})){fail("off");return;}
                QTimer::singleShot(600,this,[this]{
                    if(window){fail("retained window");return;}
                    fprintf(stderr,"Visualizer PASS\n");
                    qGuiApp->quit();
                });
            });
        });
    }
public:
    VisualizerTest(QObject *root,Config &c,Audio &a,QElapsedTimer time)
        :QObject(root),config(c),audio(a),clock(time){
        QFile input(qEnvironmentVariable("PONIE_TEST_VIZ"));
        if(!input.open(QIODevice::ReadOnly)){fail("fixture");return;}
        for(const auto stream:QJsonDocument::fromJson(input.readAll()).array()){
            const auto pair=stream.toArray();
            if(pair.at(0).toInt()!=48000)continue;
            for(const auto packet:pair.at(1).toArray()){
                auto bands=packet.toArray().at(1).toArray().toVariantList();
                if(bands.size()!=64){fail("band count");return;}
                frames.append(bands);
            }
        }
        if(frames.size()!=240 || !config.desktopCommand(QVariantList{"widget","visualizer","on"})){
            fail("enable");return;
        }
        QTimer::singleShot(1400,this,[this]{
            for(auto *w:qGuiApp->allWindows()){
                if(w->property("wid")=="visualizer")window=qobject_cast<QQuickWindow *>(w);
            }
            if(!window){fail("missing visualizer");return;}
            connect(window,&QQuickWindow::frameSwapped,this,[this]{++swaps;},Qt::DirectConnection);
            begin();
        });
    }
};
