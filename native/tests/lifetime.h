#pragma once

#include <psapi.h>
#include <QtQml/qqml.h>

// Run on the private test desktop only. Count QObject owners and native
// resources at a fixed point after closing, including cycles with no work.
class LifetimeTest final : public QObject {
    Settings &settings;
    Config &config;
    const QString mode;
    const int cycles;
    int done=0;
    QPointer<QQuickWindow> window;
    QPointer<QQmlEngine> engine;
    QElapsedTimer time;
    int baselineWindows=0;
    int baselineObjects=0;

    QMap<QString,int> objects() const {
        QMap<QString,int> counts;
        for(auto *item:parent()->findChildren<QObject*>())
            ++counts[QString::fromLatin1(item->metaObject()->className())];
        return counts;
    }
    QMap<QString,int> initial;
    void reclaim(){
        HEAP_OPTIMIZE_RESOURCES_INFORMATION info{HEAP_OPTIMIZE_RESOURCES_CURRENT_VERSION,0};
        const auto ns=time.nsecsElapsed();
        if(!HeapSetInformation(nullptr,HeapOptimizeResources,&info,sizeof(info))){
            qWarning()<<"HeapSetInformation failed"<<GetLastError();qGuiApp->exit(95);return;
        }
        fprintf(stderr,"decommit %lld ns\n",time.nsecsElapsed()-ns);
    }
    void sample(const char *phase){
        PROCESS_MEMORY_COUNTERS_EX usage{};
        usage.cb=sizeof(usage);
        DWORD handles=0;
        const auto proc=GetCurrentProcess();
        if (!GetProcessHandleCount(proc,&handles) ||
            !GetProcessMemoryInfo(proc,reinterpret_cast<PROCESS_MEMORY_COUNTERS *>(&usage),sizeof(usage))){
            qGuiApp->exit(96);
            return;
        }
        const auto objects=parent()->findChildren<QObject*>().size();
        fprintf(stderr,"lifetime %s %d %lld %llu %llu %lu %lu %lu %d %d %d\n",
                phase,done,time.elapsed(),qulonglong(usage.WorkingSetSize),qulonglong(usage.PrivateUsage),
                handles,GetGuiResources(proc,GR_GDIOBJECTS),GetGuiResources(proc,GR_USEROBJECTS),
                int(qGuiApp->allWindows().size()),int(objects),int(settings.children().size()));
    }
    QSet<QObject *> animations;
    void track(){
        for(auto *obj:parent()->findChildren<QObject*>()){
            if(!obj->inherits("QQuickNumberAnimation") || animations.contains(obj))continue;
            animations.insert(obj);
            connect(obj,&QObject::destroyed,this,[this,obj]{animations.remove(obj);});
            if(!done)continue;
            QStringList path;
            for(auto *p=obj;p;p=p->parent())path.append(p->metaObject()->className());
            qInfo()<<"deferred animation"<<done<<path;
        }
    }
    void check(){
        if(!done){
            // A minute boundary can create DynIsland's width animation and
            // ClockWidget's two hand animations, even in a digital style.
            // Materialize those behaviors before taking the strict baseline.
            for(auto *b:parent()->findChildren<QObject*>()){
                auto *owner=b->parent();
                if(!owner || !b->inherits("QQuickBehavior"))continue;
                if(QByteArray(owner->metaObject()->className()).startsWith("DynIsland_") ||
                   owner->inherits("QQuickRotation"))qmlExecuteDeferred(b);
            }
        }
        track();
        if(window || engine || !settings.children().isEmpty()){
            qWarning()<<"Settings object retained after cycle"<<done;
            qGuiApp->exit(92);
            return;
        }
        if(!done){
            initial=objects();
            baselineWindows=qGuiApp->allWindows().size();
            baselineObjects=parent()->findChildren<QObject*>().size();
        }
        sample("closed");
        const int every=qEnvironmentVariableIntValue("PONIE_TEST_RECLAIM");
        if(done && every>0 && done%every==0 && done<cycles) reclaim();
        if(mode=="panels" && done && done%4==0 && done<cycles && (done==4 || qEnvironmentVariableIsSet("PONIE_TEST_UNLOAD"))){
            if(!checkPanelTimers()){qGuiApp->exit(93);return;}
            // The four lazy loaders instantiate their source components once.
            // Compare like-for-like after the first complete unload.
            QTimer::singleShot(2500,this,[this]{
                track();
                sample("unload");
                if(done==4){
                    initial=objects();
                    baselineObjects=parent()->findChildren<QObject*>().size();
                }
                if(qGuiApp->allWindows().size()!=baselineWindows || objects()!=initial){
                    qWarning()<<"Panel owners changed after unload"<<done;
                    qGuiApp->exit(94);return;
                }
                next();
            });
            return;
        }
        if(done==cycles){
            if(mode=="panels" && !checkPanelTimers()){qGuiApp->exit(93);return;}
            QTimer::singleShot(2500,this,[this]{
                track();
                sample("idle");
                if(qGuiApp->allWindows().size()!=baselineWindows ||
                   objects()!=initial){
                    qWarning()<<"Root object count changed from"<<baselineWindows<<baselineObjects;
                    auto delta=objects();
                    for(auto it=initial.cbegin();it!=initial.cend();++it)delta[it.key()]-=it.value();
                    for(auto it=delta.cbegin();it!=delta.cend();++it)
                        if(it.value())qWarning()<<"retained"<<it.key()<<it.value();
                    qGuiApp->exit(94);return;
                }
                if(qEnvironmentVariableIsSet("PONIE_TEST_HEAP")){
                    reclaim();
                }
                QTimer::singleShot(2500,this,[this]{sample("end");qGuiApp->quit();});
            });
            return;
        }
        const int interval=qEnvironmentVariableIntValue("PONIE_TEST_INTERVAL_MS");
        if(interval>0){
            fflush(stderr);
            QTimer::singleShot(interval,Qt::PreciseTimer,this,[this]{sample("rest");next();});
        }else next();
    }
    void next(){
        if(mode=="settings"){
            const auto ns=time.nsecsElapsed();
            window=settings.show("motion");
            if(!window || !(engine=qmlEngine(window))){qGuiApp->exit(97);return;}
            QObject::connect(window,&QQuickWindow::frameSwapped,window,[clock=time,ns]{
                fprintf(stderr,"latency %lld\n",clock.nsecsElapsed()-ns);
            },Qt::ConnectionType(Qt::SingleShotConnection | Qt::DirectConnection));
        }else if(mode=="panels"){
            switch(done%4){
            case 0: config.runAction("launcher");break;
            case 1: config.runAction("notifications");break;
            case 2: config.runAction("power");break;
            case 3: QMetaObject::invokeMethod(bar,"showVolume",Q_ARG(QVariant,1000),
                        Q_ARG(QVariant,-1),Q_ARG(QVariant,-1));break;
            }
        }
        QTimer::singleShot(580,this,[this]{
            if(mode=="settings" && (!window || !window->isVisible() || !window->close())){
                qGuiApp->exit(98);return;
            }
            if(mode=="panels"){
                for(auto *win:qGuiApp->allWindows())
                    if(win->property("open").toBool())win->setProperty("open",false);
            }
            ++done;
            // A panel may stay visible until PanelCloseTimer's 600 ms fallback.
            // Use the shell journey's tick before testing the closed + hidden gate.
            QTimer::singleShot(mode=="panels" ? 780 : 340,this,[this]{check();});
        });
    }
public:
    LifetimeTest(QObject *root,Config &c,Settings &s,QString scenario)
        :QObject(root),settings(s),config(c),mode(scenario),
         cycles(qBound(4,qEnvironmentVariableIntValue("PONIE_CYCLES"),1000)){
        time.start();
        QTimer::singleShot(2000,this,[this]{
            if(mode!="settings" && mode!="panels" && mode!="idle"){qGuiApp->exit(99);return;}
            check();
        });
    }
};
