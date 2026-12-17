#pragma once
#include <QSaveFile>

// Only built into the isolated UI runner. Exercise production widget bindings,
// the editor's commands, service properties, file watchers and loader lifetime.
class WidgetTest final : public QObject {
    Config &config;
    Audio &audio;
    QStringList ids;
    QMap<QString,QPointer<QQuickWindow>> before;
    QString path(const QString &name) const {return config.directory()+"/"+name;}
    QByteArray read(const QString &name) const {
        QFile file(path(name));
        return file.open(QIODevice::ReadOnly)?file.readAll():QByteArray{};
    }
    bool replace(const QString &name,const QByteArray &data){
        QSaveFile file(path(name));
        return file.open(QIODevice::WriteOnly) && file.write(data)==data.size() && file.commit();
    }
    QObject *desktop(){
        auto *loader=parent()->property("desktop").value<QObject *>();
        return loader?loader->property("item").value<QObject *>():nullptr;
    }
    static QQuickWindow *window(const QString &id){
        for(auto *w:qGuiApp->allWindows())
            if(w->property("wid").toString()==id)return qobject_cast<QQuickWindow *>(w);
        return nullptr;
    }
    static QQuickItem *content(QQuickItem *p){
        const QByteArray type=p->metaObject()->className();
        if(type.contains("Widget_QML") || type.startsWith("UserCard_"))return p;
        for(auto *child:p->childItems())if(auto *obj=content(child))return obj;
        return nullptr;
    }
    static bool check(const QString &id,const QString &script){
        auto *w=window(id);
        auto *obj=w?content(w->contentItem()):nullptr;
        if(!obj){qWarning()<<"No widget content"<<id;return false;}
        auto *context=qmlContext(obj);
        if(id=="notes"){
            for(auto *child:obj->findChildren<QObject*>()){
                if(child->inherits("QQuickTextEdit")){context=qmlContext(child);break;}
            }
        }
        QQmlExpression e(context,obj,script);
        auto result=e.evaluate();
        if(e.hasError() || !result.toBool()){
            qWarning()<<"Widget assertion failed"<<id<<obj->metaObject()->className()<<script<<e.error();
            return false;
        }
        fprintf(stderr,"widget ok %s\n",qPrintable(id));
        return true;
    }
    bool invoke(const QString &method,const QString &id){
        auto *d=desktop();
        return d && QMetaObject::invokeMethod(d,qPrintable(method),Q_ARG(QVariant,id),Q_ARG(QVariant,true));
    }
    bool set(const QString &id,const QString &key,const QVariant &value){
        auto *d=desktop();
        return d && QMetaObject::invokeMethod(d,"setOpt",Q_ARG(QVariant,id),Q_ARG(QVariant,key),Q_ARG(QVariant,value));
    }
    QObject *service(const char *name){
        return qmlEngine(parent())->singletonInstance<QObject *>(qmlTypeId("PonieShell.Backend",1,0,name));
    }
    static bool hasText(QQuickItem *p,const QString &text){
        if(p->property("text").toString().contains(text))return true;
        for(auto *child:p->childItems())if(hasText(child,text))return true;
        return false;
    }
    bool playback(){
        auto *media=service("MediaBackend");
        if(!media)return false;
        const auto old=media->property("data"),pos=media->property("position");
        const QVariantMap track{{"identity","Test"},{"playing",false},{"artist","A"},{"title","TestTrack42"},{"length",160}};
        // Restore before the delayed lookup can send a request.
        bool ok=media->setProperty("data",track) && media->setProperty("position",40.0)
              && check("media","player && player.title === 'TestTrack42' && player.frac === 0.25")
              && check("lyrics","(Lyrics.songKey = 'A|TestTrack42', true)")
              && QMetaObject::invokeMethod(media,"lyricsReady",Q_ARG(QString,QString("A|TestTrack42")),
                      Q_ARG(QString,QString(R"({"synced":[[0,"One"],[40,"Two"]]})")))
              && check("lyrics","lines.length === 2 && lines[1][1] === 'Two'")
              && check("music","(open=true, lines.length === 2 && lines[0][1] === 'One' && open)");
        for(const auto id:{"player","nowring","playpill"}){
            auto *w=window(id);
            if(!w || !hasText(w->contentItem(),"TestTrack42")){
                qWarning()<<"Missing track text"<<id;
                ok=false;
            }
        }
        ok=ok && media->setProperty("data",QVariantMap{}) && check("media","player === null")
              && check("lyrics","lines.length === 0") && check("music","(open=false, lines.length === 0)");
        media->setProperty("data",old);
        media->setProperty("position",pos);
        return ok;
    }
    bool services(){
        auto *power=service("PowerBackend"),*stats=service("StatsBackend");
        if(!power || !stats)return false;
        auto present=power->property("hasBatt"),level=power->property("battPct"),ac=power->property("charging");
        bool ok=power->setProperty("hasBatt",false) && check("battery","!hasMain && pct === -1")
             && power->setProperty("battPct",15) && power->setProperty("charging",false)
             && power->setProperty("hasBatt",true) && check("battery","hasMain && pct === 15 && low")
             && power->setProperty("charging",true) && check("battery","charging && !low");
        power->setProperty("hasBatt",present);
        power->setProperty("battPct",level);
        power->setProperty("charging",ac);
        auto weather=stats->property("weather"),original=stats->property("stats");
        auto forecast=QVariantMap{{"cond","Clear"},{"temp",27},{"place","Test"},{"unit","C"},
                                  {"hum",71},{"hi",29},{"lo",23},{"wind",8},{"feels",26}};
        auto sample=original.toMap();
        auto cpu=sample["cpu"].toMap(),mem=sample["mem"].toMap(),gpu=sample["gpu"].toMap();
        cpu["usage"]=42.1; mem["pct"]=62.8; gpu["usage"]=37;
        sample["cpu"]=cpu;sample["mem"]=mem;sample["gpu"]=gpu;
        sample["disks"]=QVariantList{QVariantMap{{"used",1024},{"total",4096},{"name","Test"}}};
        ok=ok && stats->setProperty("weather",QVariantMap{{"short","Clear|+27|Test"},{"forecast",forecast}})
              && check("weather","temp === '27' && place === 'Test' && !error")
              && check("sky","temp === '27' && cond === 'Clear'")
              && check("wpills","w && w.hum === 71 && w.wind === 8")
              && check("forecast","w && w.temp === 27 && w.lo === 23")
              && stats->setProperty("weather",QVariantMap{}) && check("weather","error !== ''")
              && stats->setProperty("stats",sample)
              && check("resources","cpu === 42 && ram === 63 && gpu === 37")
              && check("trio","haveGpu && st.gpu === 37 && st.cpu === 42")
              && check("storage","used === 1 && free === 3 && frac === 0.25")
              && check("gauge","metric === 'ram' && big === '63'");
        stats->setProperty("weather",weather);
        stats->setProperty("stats",original);
        return ok;
    }
    bool personal(){
        if(!check("calendar","(off=1, monthStart().getMonth()===(now.getMonth()+1)%12 && cells().length===42)")
        || !check("calendar","(off=0, cells().filter(c=>c.today).length === 1)")
        || !check("datepill","date.length === 5 && time.indexOf(':')>0")
        || !check("date","now.getDate()===new Date().getDate() && shape.length>0")
        || !check("clock","hh === pad(now.getHours()) && mm === pad(now.getMinutes()) && dateText.length>0")
        || !check("usercard","user.length>0 && greeting().length>0")
        || !check("progress","rows.length===4 && rows.every(r=>r.v>=0 && r.v<=1)")
        || !check("focus","(reset(),start(),going && mode==='focus')")
        || !check("focus","(pause(),!going && session.paused)")
        || !check("focus","(reset(),!going && session.phase==='idle')"))return false;
        if(!check("todo","(add('   test-42  '), items[items.length-1].t==='test-42')")
        || !check("todo","(toggle(items.length-1),items[items.length-1].done)"))return false;
        auto entries=QJsonDocument::fromJson(read("todo.json")).array();
        if(entries.isEmpty() || !entries.last().toObject()["done"].toBool() ||
           entries.last().toObject()["t"]!="test-42" || !check("todo","(remove(items.length-1),true)"))return false;
        return QJsonDocument::fromJson(read("todo.json")).array().size()==entries.size()-1
            && check("notes",R"((edit.text = 'Ghi ch\u00fa 42',save.running))");
    }
    bool validate(double opacity){
        const auto data=QJsonDocument::fromJson(read("desktop.json")).object();
        for(const auto &id:ids){
            const auto item=(id=="clock"?data["clock"]:data["widgets"].toObject()[id]).toObject();
            auto *w=window(id);
            if(!w || !item["enabled"].toBool() || item["opacity"].toDouble()!=opacity
               || w->property("op").toDouble()!=opacity || w->property("bgv").toDouble()!=0
               || item["bg"].toDouble(-1)!=0){
                qWarning()<<"Widget state mismatch"<<id<<opacity<<item["opacity"]<<item["bg"];
                return false;
            }
        }
        return true;
    }
    bool editFile(){
        auto data=QJsonDocument::fromJson(read("desktop.json")).object();
        auto widgets=data["widgets"].toObject();
        for(const auto &id:ids){
            auto item=(id=="clock"?data["clock"]:widgets[id]).toObject();
            item["opacity"]=0.81;
            if(id=="clock")data[id]=item;else widgets[id]=item;
        }
        data["widgets"]=widgets;
        return replace("desktop.json",QJsonDocument(data).toJson()) && replace("note.txt","Reload42");
    }
    void verify(){
        if(!validate(0.65) || !services() || !playback() || !personal()){qGuiApp->exit(101);return;}
        audio.spectrumFrame(QVariantList(64,QVariant(100)));
        if(!check("visualizer","listening && bars.length===64 && bars[32]===100")){qGuiApp->exit(102);return;}
        audio.spectrumFrame(QVariantList(64,QVariant(0)));
        if(!check("visualizer","bars[32]===80")){qGuiApp->exit(103);return;}
        QTimer::singleShot(1350,this,[this]{
            if(read("note.txt")!="Ghi ch\xc3\xba 42\n" || !editFile()){qGuiApp->exit(104);return;}
            QTimer::singleShot(1200,this,[this]{
                if(!validate(0.81) || !check("notes","edit.text==='Reload42'")){qGuiApp->exit(105);return;}
                // Keep at least one widget enabled, so the enclosing desktop
                // loader is never unloaded along with the window under test.
                unload(false);
            });
        });
    }
    void unload(bool last){
        for(const auto &id:ids)if((id==ids.last())==last){
            before[id]=window(id);
            if(!before[id] || !invoke("removeWidget",id)){qGuiApp->exit(106);return;}
        }
        QTimer::singleShot(750,this,[this,last]{
            for(const auto &id:ids)if((id==ids.last())==last){
                if(before[id] || window(id) || !invoke("addWidget",id)){
                    qWarning()<<"Widget unload failed"<<id;qGuiApp->exit(107);return;
                }
            }
            QTimer::singleShot(950,this,[this,last]{
                if(!validate(0.81)){qGuiApp->exit(108);return;}
                if(!last){unload(true);return;}
                if(!check("notes","edit.text==='Reload42'")){qGuiApp->exit(109);return;}
                fprintf(stderr,"Widgets PASS 25 content, state, external reload and window recreation\n");
                qGuiApp->exit(checkPanelTimers()?0:51);
            });
        });
    }
public:
    WidgetTest(QObject *root,Config &c,Audio &a):QObject(root),config(c),audio(a){
        for(auto *win:qGuiApp->allWindows()){
            const auto id=win->property("wid").toString();
            if(!id.isEmpty())ids.append(id);
        }
        ids.sort();
        if(ids.size()!=25){qGuiApp->exit(100);return;}
        for(const auto &id:ids)if(!set(id,"opacity",0.65) || !set(id,"bg",0)){qGuiApp->exit(100);return;}
        if(!set("gauge","metric","ram") || !set("visualizer","style","bars")){qGuiApp->exit(100);return;}
        QTimer::singleShot(1100,this,[this]{verify();});
    }
};
