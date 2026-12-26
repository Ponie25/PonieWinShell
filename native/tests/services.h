#pragma once
#include <QDateTime>
// Isolated UI build only. NotificationListener is not started, OS wireless
// requests are disabled and sound playback is suppressed in this build.
class ServiceTest final : public QObject {
    Config &config;
    Power *power=nullptr;
    Notifications *notices=nullptr;
    QPointer<QObject> nf;
    QVariant original;
    int step=0;
    ActiveWindow *active=nullptr;
    HWND desktopBar=nullptr;
    LRESULT desktopReply=0;

    LRESULT desktopRequest(WPARAM command=0) const {
        return SendMessageW(desktopBar,RegisterWindowMessageW(L"PonieShell.Desktop.v1"),command,0);
    }

    static QObject *surface(const QByteArray &name){
        for(auto *w:qGuiApp->allWindows())
            if(QByteArray(w->metaObject()->className()).startsWith(name))return w;
        return nullptr;
    }
    static bool check(QObject *obj,const QString &script){
        if(!obj){qWarning()<<"Missing surface"<<script;return false;}
        QQmlExpression e(qmlContext(obj),obj,script);
        bool ok=e.evaluate().toBool();
        if(e.hasError() || !ok){
            qWarning()<<"Service assertion failed"<<script<<e.error();
            return false;
        }
        return true;
    }
    void radio(int state){
        auto data=original.toMap();
        data.remove("wifi");data.remove("bluetooth");data.remove("ssid");
        if(state>=0){
            data["wifi"]=data["bluetooth"]=bool(state);
            data["ssid"]=state?"Fixture":"";
        }
        power->setControls(data);
    }
    bool menu(bool wifi){
        auto kind=wifi?QString("wifi"):QString("bluetooth");
        radio(1);
        if(!QMetaObject::invokeMethod(bar,"showWireless",Q_ARG(QVariant,kind),Q_ARG(QVariant,850),
                                     Q_ARG(QVariant,-1),Q_ARG(QVariant,-1)))return false;
        auto *w=surface(wifi?"WifiMenu_":"BluetoothMenu_");
        if(!check(w,"open && radio"))return false;
        QVariantList rows;
        if(wifi){
            for(auto signal:{25,90,80}){
                rows.append(QVariantMap{{"ssid",signal==90?"Alt":"Fixture"},{"active",signal==25},
                           {"known",true},{"secure",true},{"signal",signal},{"key","sample"}});
            }
        }else{
            for(auto n:{0,1,2}){
                rows.append(QVariantMap{{"name",QString::number(n)},{"active",n==2},
                            {"paired",n>0},{"icon",n==2?"audio":""},{"mac",QString("00:00:00:00:00:0%1").arg(n)}});
            }
        }
        power->wirelessReady(kind,"",rows,"");
        if(!check(w,wifi?"nets.length===2 && nets[0].active && nets[0].signal===25 && nets[1].ssid==='Alt'"
                        :"nets.length===3 && nets[0].active && nets[1].paired && !nets[2].paired && iconOf(nets[0])[0]==='speaker' && iconOf(nets[2])[0]==='bluetooth'"))return false;
        if(wifi){
            for(int i=0;i<3;++i)power->wirelessReady(kind,"",QVariantList{},"");
            if(!check(w,"nets.length===2 && emptyN===3"))return false;
            power->wirelessReady(kind,"",QVariantList{},"");
            if(!check(w,"nets.length===0 && emptyN===0"))return false;
        }
        power->wirelessReady(kind,"",QVariantList{},"Access denied");
        if(!check(w,"nets.length===0 && msg==='Access denied'"))return false;
        radio(-1);
        power->wirelessReady(kind,"",rows,"");
        if(!check(w,"!radio && nets.length===0 && msg===''"))return false;
        radio(1);
        power->wirelessReady(kind,"",rows,"");
        if(!check(w,"radio && nets.length>0 && nets[0].active"))return false;
        w->setProperty("open",false);
        power->wirelessReady(kind,"",QVariantList{},"stale");
        return check(w,"!open && msg===''");
    }
    bool advance(){
        const QVariantMap item{{"id",42},{"appName","Test"},{"appIcon",""},{"body","Fixture"},
                               {"summary","First"},{"created",QDateTime::currentMSecsSinceEpoch()}};
        switch(step){
        case 0:{
            auto *engine=qmlEngine(parent());
            power=engine->singletonInstance<Power *>(qmlTypeId("PonieShell.Backend",1,0,"PowerBackend"));
            notices=engine->singletonInstance<Notifications *>(qmlTypeId("PonieShell.Backend",1,0,"NotificationBackend"));
            nf=bar->property("notifications").value<QObject *>();
            if(!nf || !notices || !power)return false;
            original=power->getControls();
            config.useShellNotifications();
            config.setDnd(true);
            if(!config.save("notify","pos_x","\"right\""))return false;
            notices->setItems(QVariantList{item});
            notices->changed();
            notices->arrived(item);
            config.settingsRequested("notifications");
            return check(nf,"shellMode && dnd && count===1 && pops.length===0 && !watch");
        }
        case 1:{
            auto *settings=surface("Settings_");
            auto *button=settings ? settings->findChild<QQuickItem *>("testNotification") : nullptr;
            if(!button || !button->isVisible() || !QMetaObject::invokeMethod(button,"clicked")
                || !check(nf,"dnd && pops.length===0 && count===1"))return false;
            config.setDnd(false);
            if(!QMetaObject::invokeMethod(button,"clicked")
                || !check(nf,"pops.length===1 && pops[0].n.appName==='PonieShell' && pops[0].n.summary.length>0"
                             " && pops[0].n.body.length>0 && pops[0].n.id===undefined && count===1"))return false;
            if(!check(nf,"(dismissPop(pops[0].key),drops.length===0)"))return false;
            qobject_cast<QQuickWindow *>(settings)->close();
            return true;
        }
        case 2:{
            if(!check(nf,"pops.length===0 && count===1"))return false;
            if(!check(nf,"watch && posX==='right' && !islandTakes"))return false;
            notices->arrived(item);
            auto replacement=item;
            replacement["summary"]="Second";
            replacement["replaced"]=true;
            notices->setItems(QVariantList{replacement});
            notices->changed();
            notices->arrived(replacement);
            return check(nf,"count===1 && list[0].summary==='Second' && pops.length===2 && pops[0].n.replaced");
        }
        case 3:
            // The replaced item has one history entry but two popup keys.
            // clearAll dismisses the newest. Retire the older popup independently.
            return check(nf,"(clearAll(),drops.length===1 && leaving.length===1 && drops[0]===pops[0].key)")
                && check(nf,"(unpop(pops[1].key),drops.length===1 && leaving.length===2)");
        case 4:{
            if(!check(nf,"pops.length===0 && drops.length===0 && leaving.length===0"))return false;
            notices->setItems(QVariantList{});
            notices->changed();
            notices->setPolling(false);
            config.runAction("notifications");
            auto *cc=surface("ControlCenter_");
            if(!check(nf,"count===0") || !cc)return false;
            radio(1);
            if(!check(cc,"controlStates.wifi.on && controlStates.wifi.label==='Fixture' && controlStates.bluetooth.on"))return false;
            radio(0);
            if(!check(cc,"controlStates.wifi.available && !controlStates.wifi.on && !controlStates.bluetooth.on"))return false;
            radio(-1);
            if(!check(cc,"!controlStates.wifi.available && !controlStates.bluetooth.available"))return false;
            cc->setProperty("open",false);
            return true;
        }
        case 5:return menu(true);
        case 6:return menu(false);
        case 7:{
            active=qmlEngine(parent())->singletonInstance<ActiveWindow *>(
                qmlTypeId("PonieShell.Backend",1,0,"ActiveWindowBackend"));
            if(!active || !bar || !bar->isVisible())return false;
            desktopBar=reinterpret_cast<HWND>(bar->winId());
            desktopReply=desktopRequest();
            if(!(desktopReply & 1) || desktopRequest(8))return false;
            active->setFullScreen(true);
            return !bar->isVisible() && desktopRequest()==desktopReply && desktopRequest(4)==desktopReply;
        }
        case 8:{
            auto *game=surface("GamePanel_");
            return !bar->isVisible() && check(game,"open && visible") && desktopRequest(4)==desktopReply;
        }
        case 9:{
            if(!check(surface("GamePanel_"),"!open && !visible"))return false;
            active->setFullScreen(false);
            if(!bar->isVisible() || desktopRequest()!=desktopReply)return false;
            fprintf(stderr,"Fullscreen PASS desktop probe, game panel open/close and return\n");
            return true;
        }
        default:
            power->setControls(original);
            fprintf(stderr,"Services PASS test button, notification, DND, replacement, dismissal, wifi, bluetooth, stale responses\n");
            qGuiApp->quit();
            return true;
        }
    }
    void next(){
        if(step==7 && QGuiApplication::platformName()!="windows")step=10;
        if(!advance()){qWarning()<<"Service test failed at step"<<step;qGuiApp->exit(118);return;}
        ++step;
        if(step<=10)QTimer::singleShot(850,this,[this]{next();});
    }
public:
    ServiceTest(QObject *root,Config &c):QObject(root),config(c){
        QTimer::singleShot(1000,this,[this]{next();});
    }
};
