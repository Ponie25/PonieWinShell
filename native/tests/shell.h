#pragma once
#include "controls.h"
#ifdef PONIE_UI_TESTS
#include <QMetaMethod>
#include <QMetaProperty>
#include <QQmlContext>

// Inspect the live QQmlEngine bindings, including context aliases in Settings.
static bool exportSurface(QObject *root,Settings &settings,const QString &out){
    QJsonObject report;
    auto describe=[&](const char *name,QObject *instance){
        if(!instance)return false;
        const auto *meta=instance->metaObject();
        QJsonObject properties;
        QJsonArray methods;
        for(int i=0;i<meta->propertyCount();++i){
            const auto prop=meta->property(i);
            properties[prop.name()]=prop.typeName();
        }
        for(int i=0;i<meta->methodCount();++i){
            const auto method=meta->method(i);
            if(method.access()==QMetaMethod::Public || method.methodType()==QMetaMethod::Signal)
                methods.append(QString::fromLatin1(method.methodSignature()));
        }
        report[name]=QJsonObject{{"class",meta->className()},{"properties",properties},{"methods",methods}};
        return true;
    };
    auto *engine=qmlEngine(root);
    if(!engine)return false;
    for(const auto name:{"ConfigBackend","LauncherBackend","AppBarBackend","WmBackend","ActiveWindowBackend",
                         "PowerBackend","StatsBackend","AudioBackend","MediaBackend","NotificationBackend","CaptureBackend"}){
        const auto id=qmlTypeId("PonieShell.Backend",1,0,name);
        auto *instance=engine->singletonInstance<QObject *>(id);
        if(!describe(name,instance))return false;
        if(QByteArray(name)=="ConfigBackend")
            for(const char *key:{"wallpapers","profiles","focusTimer"})
                if(!describe(key,instance->property(key).value<QObject *>()))return false;
    }
    auto *window=settings.show("home");
    if(!window)return false;
    auto *ctx=qmlContext(window);
    if(!ctx)return false;
    for(const auto name:{"SettingsBackend","ShellConfig","DockWindows","DockLauncher"})
        if(!describe(name,ctx->contextProperty(name).value<QObject *>()))return false;
    QSaveFile file(out+"/native-api.json");
    const auto data=QJsonDocument(report).toJson();
    return file.open(QIODevice::WriteOnly)&&file.write(data)==data.size()&&file.commit();
}
#endif
// Record each window separately. Count intervals only within its action.
class PanelProbe final : public QObject {
    QElapsedTimer clock;
    QSet<QObject*> tracked;
public:
    PanelProbe(QObject *parent,QElapsedTimer timer):QObject(parent),clock(timer){
        qGuiApp->installEventFilter(this);
        for(auto *w:qGuiApp->allWindows()) if(w->isVisible()) watch(w);
    }
    void watch(QObject *obj){
        auto *w=qobject_cast<QQuickWindow *>(obj);
        if(!w||tracked.contains(w))return;
        tracked.insert(w);
        QObject::connect(w,&QObject::destroyed,this,[this,w]{tracked.remove(w);});
        const auto name=QString::fromLatin1(w->metaObject()->className())+"-"+w->property("wid").toString();
        QObject::connect(w,&QQuickWindow::frameSwapped,w,[timer=clock,name]{
            fprintf(stderr,"panel %s %lld\n",qPrintable(name),timer.nsecsElapsed());
        },Qt::DirectConnection);
    }
    bool eventFilter(QObject *obj,QEvent *event) override {
        if(event->type()==QEvent::Show)watch(obj);
        return false;
    }
};

// Trigger only the original QML handlers. Do not shorten the real intervals.
static bool checkPanelTimers(){
    int count=0;
    for(auto *loader:bar->findChildren<QObject *>()){
        if(loader->metaObject()->indexOfProperty("item")<0)continue;
        auto *item=loader->property("item").value<QObject *>();
        if(!item)continue;
        const QString type=item->metaObject()->className();
        if(!type.startsWith("Launcher_")&&!type.startsWith("PowerMenu_")&&
           !type.startsWith("VolumeMenu_")&&!type.startsWith("ControlCenter_"))continue;
        int interval=type.startsWith("Launcher_")?600000:120000;
        for(auto *timer:loader->children()){
            if(timer->property("interval").toInt()!=interval || !timer->property("running").toBool())continue;
            fprintf(stderr,"timer %s %d\n",qPrintable(type),interval);
            if(item->property("open").toBool()||item->property("visible").toBool())return false;
            if(!QMetaObject::invokeMethod(timer,"triggered")||loader->property("active").toBool())return false;
            ++count;
            break;
        }
    }
    fprintf(stderr,"released %d panels\n",count);
    return count==4;
}

#ifdef PONIE_UI_TESTS
#include "lifetime.h"
#include "widgets.h"
#include "visualizer.h"
#include "services.h"
#endif
// Exercise the actual root and loaders; no system-wide input is injected.
static void testShell(QObject *root,Config &config,Settings &settings,Audio &audio,const QString &out) {
#ifdef PONIE_UI_TESTS
    if(qEnvironmentVariableIsSet("PONIE_TEST_SERVICES")){
        new ServiceTest(root,config);
        return;
    }
    if (qEnvironmentVariableIsSet("PONIE_TEST_LIFETIME")) {
        new LifetimeTest(root,config,settings,qEnvironmentVariable("PONIE_TEST_LIFETIME"));
        return;
    }
    if (qEnvironmentVariableIsSet("PONIE_TEST_API")) {
        QTimer::singleShot(500,root,[=,&settings]{qGuiApp->exit(exportSurface(root,settings,out)?0:91);});
        return;
    }
    if (qEnvironmentVariableIsSet("PONIE_TEST_JOURNEY")) {
        new SettingsJourney(root,config,settings,out);
        return;
    }
    if (qEnvironmentVariableIsSet("PONIE_TEST_CONTROLS")) {
        new ControlTest(root,config,settings);
        return;
    }
#endif
    auto *timer=new QTimer(root);
    auto *clock=new QElapsedTimer;
    clock->start();
    QObject::connect(root,&QObject::destroyed,[clock]{delete clock;});
    new PanelProbe(root,*clock);
#ifdef PONIE_UI_TESTS
    if(qEnvironmentVariableIsSet("PONIE_TEST_VIZ")){
        new VisualizerTest(root,config,audio,*clock);
        return;
    }
#endif
    QStringList actions={"bar","island","launcher","notifications","power","volume","calendar","dock","settings","reopen","widgets","editor"};
#ifdef PONIE_UI_TESTS
    actions<<"geometry";
#endif
#ifdef PONIE_MEASURE
    // Avoid configuration edits, test data or opening the editor on a live desktop.
    actions.removeAll("widgets");
    actions.removeAll("editor");
    const auto cycle=actions;
    for(int i=1;i<qBound(1,qEnvironmentVariableIntValue("PONIE_CYCLES"),30);++i)actions+=cycle;
#endif
    QObject::connect(timer,&QTimer::timeout,root,[=,&config,&settings,&audio,step=0,old=QPointer<QQuickWindow>()]() mutable {
        if (step>=actions.size()*2) {
            if (old) {qWarning()<<"settings still alive";qGuiApp->exit(42);return;}
#ifdef PONIE_UI_TESTS
            if(qEnvironmentVariableIsSet("PONIE_TEST_WIDGETS")){
                timer->stop();
                new WidgetTest(root,config,audio);
                return;
            }
#endif
            qGuiApp->exit(checkPanelTimers()?0:51);return;
        }
        const auto action=actions.at(step/2);
        const bool close=step++%2;
        fprintf(stderr,"phase %s %s %lld\n",qPrintable(action),close?"close":"open",clock->nsecsElapsed());
#ifdef PONIE_UI_TESTS
        if(action=="geometry") {
            auto *loader=root->property("desktop").value<QObject *>();
            auto *desktop=loader?loader->property("item").value<QObject *>():nullptr;
            if(!desktop){qGuiApp->exit(52);return;}
            QFile f(config.directory()+"/desktop.json");
            if(!f.open(QIODevice::ReadOnly)){qGuiApp->exit(53);return;}
            const auto data=QJsonDocument::fromJson(f.readAll()).object();
            f.close();
            QSet<QString> ids;
            for(auto *w:qGuiApp->allWindows()){
                const auto id=w->property("wid").toString();
                if(id.isEmpty())continue;
                ids.insert(id);
                if(!close){
                    w->setProperty("px",0);
                    w->setProperty("py",1);
                    if(!QMetaObject::invokeMethod(desktop,"saveGeom",Q_ARG(QVariant,id))){qGuiApp->exit(54);return;}
                }else{
                    const auto doc=(id=="clock"?data["clock"]:data["widgets"].toObject()[id]).toObject();
                    if(doc["x"].toInt(-1)!=0 || doc["y"].toInt(-1)!=1 ||
                       w->property("px").toDouble()!=0 || w->property("py").toDouble()!=1) {
                        qWarning()<<"geometry failed"<<id<<doc["x"]<<doc["y"]<<w->property("px")<<w->property("py");
                        qGuiApp->exit(55);return;
                    }
                }
            }
            if(ids.size()!=25){qGuiApp->exit(56);return;}
            if(close)fprintf(stderr,"Geometry PASS 25 widgets on disk and in QML\n");
            return;
        }
#endif
        if (close) {
            int n=0,widgets=0;
            for(auto *win:QGuiApplication::allWindows()){
                auto *w=qobject_cast<QQuickWindow *>(win);
                if(!w) continue;
                const auto wid=w->property("wid").toString();
                if(!wid.isEmpty()) ++widgets;
                if(!w->isVisible() || w->width()<4 || w->height()<4) continue;
                auto key=wid.isEmpty()?QString::number(n++):wid;
                fprintf(stderr,"surface %s %s %dx%d\n",qPrintable(key),w->metaObject()->className(),w->width(),w->height());
                if (action=="editor"&&!wid.isEmpty()) continue;
                if(qEnvironmentVariableIsSet("PONIE_TEST_PERF"))continue;
                if(!w->grabWindow().save(out+"/"+action+"-"+key+".png")){qGuiApp->exit(43);return;}
            }
            if(action=="widgets"&&widgets!=25){qWarning()<<"widget count"<<widgets;qGuiApp->exit(44);return;}
        }
        if(close && (action=="launcher" || action=="notifications" || action=="power" || action=="volume")){
            // Focus loss can close a popup before the next tick. Never reopen it.
            for (auto *win:QGuiApplication::allWindows()) {
                if(win->property("open").toBool()) win->setProperty("open",false);
            }
            return;
        }
        auto *island=bar->findChild<QObject *>("isl");
        if(action=="island"&&island){
            if(close) QMetaObject::invokeMethod(island,"closeCards");
            else QMetaObject::invokeMethod(island,"openInfo",Q_ARG(QVariant,QString("system")),Q_ARG(QVariant,false));
        } else if(action=="launcher"||action=="notifications"||action=="power") config.runAction(action);
        else if(action=="volume") QMetaObject::invokeMethod(bar,"showVolume",Q_ARG(QVariant,1000),Q_ARG(QVariant,-1),Q_ARG(QVariant,-1));
        else if(action=="calendar") config.barPopup("test calendar 200");
        else if(action=="dock"){
            auto *loader=root->property("dockLoader").value<QObject *>();
            auto *dock=loader?loader->property("item").value<QObject *>():nullptr;
            if(dock)dock->setProperty("hovering",!close);
        }
        else if(action=="settings"||action=="reopen"){
            if(close){if(!old||!old->close()){qGuiApp->exit(45);return;}}
            else{
                if(old){qGuiApp->exit(46);return;}
                old=settings.show(action=="settings"?"motion":"desktop");
                if(!old){qGuiApp->exit(47);return;}
            }
        } else if(action=="widgets"&&!close){
            QStringList names=QString("visualizer media weather calendar usercard resources battery todo focus notes gauge sky nowring player playpill lyrics storage trio forecast wpills progress music datepill date").split(' ');
            for(const auto &id:names)
                if(!config.desktopCommand(QVariantList{"widget",id,"on"})){qGuiApp->exit(48);return;}
            if(!config.desktopCommand(QVariantList{"clock","enabled","on"})){qGuiApp->exit(49);return;}
            QTimer::singleShot(300,root,[&audio]{
                QVariantList bins;
                for(int i=0;i<64;++i) bins.append((i*17)%100);
                audio.spectrumFrame(bins);
            });
        } else if(action=="editor"){
            if(!config.desktopCommand(QVariantList{"edit",close?"off":"on"})){qGuiApp->exit(50);return;}
        }
    });
    timer->start(780);
}
