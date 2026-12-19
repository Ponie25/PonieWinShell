#pragma once
// Drive the original QML signals with the shell running on a private profile.
#include <QCryptographicHash>
#include <QTimer>
#include <QJSValue>
#include <QQuickItem>
#include <QPointer>
#include <QQmlExpression>
#include <QClipboard>
#include <QMouseEvent>
#include <QSaveFile>

class ControlTest final: public QObject {
    Config &config;
    Settings &settings;
    QStringList pages;
    QString page;
    QPointer<QQuickWindow> window;
    QList<QPointer<QQuickItem>> rows;
    int consumed=0;
    int failed=0;
    QHash<QString,QByteArray> files() const {
        QDir dir(config.directory());
        QHash<QString,QByteArray> result;
        for(const auto &name:dir.entryList({"*.json","color-mode"},QDir::Files)){
            QFile f(dir.filePath(name));
            if(f.open(QFile::ReadOnly)) result[name]=QCryptographicHash::hash(f.readAll(),QCryptographicHash::Sha256);
        }
        return result;
    }
    static void gather(QQuickItem *item,QList<QPointer<QQuickItem>> &result){
        if (!item || !item->isVisible()) return;
        auto *m=item->metaObject();
        // PageSlot keeps the outgoing page visible until its fade completes.
        if(QByteArray(m->className()).startsWith("PageSlot_") && !item->property("on").toBool())return;
        if(m->indexOfProperty("reserved")>=0 && m->indexOfProperty("label")>=0 &&
           (m->indexOfSignal("toggled(bool)")>=0 || m->indexOfSignal("chosen(QString)")>=0 ||
            m->indexOfSignal("committed(double)")>=0))
            result.append(item);
        for(auto *child:item->childItems()) gather(child,result);
    }
    void navigate(){
        if(pages.isEmpty()){
            fprintf(stderr,"end controls failed=%d\n",failed);
            qGuiApp->exit(failed?84:0);return;
        }
        page=pages.takeFirst();
        consumed=0;
        window=settings.show(page);
        if(!window){qGuiApp->exit(81);return;}
        QTimer::singleShot(590,this,[this]{
            gather(window->contentItem(),rows);
            fprintf(stderr,"rows %s %d\n",qPrintable(page),int(rows.size()));
            next();
        });
    }
    bool change(QQuickItem *row,QVariant v,const QString &property){
        if(property=="checked")return QMetaObject::invokeMethod(row,"toggled",Q_ARG(bool,v.toBool()));
        if(property=="value")return QMetaObject::invokeMethod(row,"committed",Q_ARG(double,v.toDouble()));
        return QMetaObject::invokeMethod(row,"chosen",Q_ARG(QString,v.toString()));
    }
    static QQuickItem *control(QQuickItem *row,const QString &prop,const QVariant &target){
        const auto name=QByteArray(row->metaObject()->className());
        if((prop=="checked" && name.startsWith("Tog_")) ||
           (prop=="value" && name.startsWith("Slide_")))return row;
        if(prop=="current" && name.startsWith("Seg_")){
            auto opts=row->property("options");
            if(opts.canConvert<QJSValue>())opts=opts.value<QJSValue>().toVariant();
            const auto items=opts.toList();
            int i=0;
            for(auto *child:row->childItems()){
                if(!child->property("first").isValid())continue;
                if(i<items.size() && items.at(i).toMap()["value"].toString()==target.toString())return child;
                ++i;
            }
            return nullptr;
        }
        for(auto *child:row->childItems())if(auto *found=control(child,prop,target))return found;
        return nullptr;
    }
    static void reveal(QQuickItem *row){
        for(auto *p=row->parentItem();p;p=p->parentItem()){
            if(!p->inherits("QQuickFlickable"))continue;
            const auto y=row->mapToItem(p,row->boundingRect().center()).y();
            if(y>row->height()/2 && y<p->height()-row->height()/2)continue;
            const auto current=p->property("contentY").toDouble();
            const auto origin=p->property("originY").toDouble();
            const auto maxY=origin+qMax(0.,p->property("contentHeight").toDouble()-p->height());
            p->setProperty("contentY",qBound(origin,current+y-p->height()/2,maxY));
        }
    }
    bool click(QQuickItem *row,const QVariant &target,const QString &prop){
        if(!window || !row)return false;
        auto *item=control(row,prop,target);
        if(!item || !item->isVisible() || !item->isEnabled()){
            qWarning()<<"Missing pointer target"<<row->metaObject()->className()<<row->property("label");return false;
        }
        auto local=item->boundingRect().center();
        if(prop=="value"){
            const double from=row->property("from").toDouble(),to=row->property("to").toDouble();
            if(!(to>from))return false;
            local.setX(qBound(0.,(target.toDouble()-from)*item->width()/(to-from),item->width()-.01));
        }
        const auto pos=item->mapToScene(local);
        for(auto *p=item;p;p=p->parentItem()){
            if((p->clip() || !p->parentItem()) && !p->contains(p->mapFromScene(pos))){
                qWarning()<<"Clipped pointer target"<<row->property("label")<<pos<<p;return false;
            }
        }
        auto send=[this,pos](QEvent::Type type){
            if(!window)return;
            QMouseEvent e(type,pos,pos,window->mapToGlobal(pos),type==QEvent::MouseMove?Qt::NoButton:Qt::LeftButton,
                          type==QEvent::MouseButtonPress?Qt::LeftButton:Qt::NoButton,Qt::NoModifier);
            e.setTimestamp(GetTickCount64());
            QCoreApplication::sendEvent(window,&e);
        };
        send(QEvent::MouseMove);
        send(QEvent::MouseButtonPress);
        QTimer::singleShot(34,this,[send]{send(QEvent::MouseButtonRelease);});
        fprintf(stderr,"mouse %s %.2f %.2f\n",qPrintable(prop),pos.x(),pos.y());
        return true;
    }
    // Reapply only the files changed by this control, without going through
    // Config.save. Watch for the new data in both independent QML engines.
    using Copies=QMap<QString,QByteArray>;
    Copies capture(const QStringList &names) const {
        Copies bytes;
        for(const auto &name:names){
            QFile f(config.directory()+"/"+name);
            if(!f.open(QIODevice::ReadOnly)){qWarning()<<name<<f.errorString();return {};}
            bytes.insert(name,f.readAll());
        }
        return bytes;
    }
    bool external(const Copies &bytes) const {
        if(bytes.isEmpty()){qWarning()<<"No external settings data";return false;}
        for(auto it=bytes.cbegin();it!=bytes.cend();++it){
            for(int attempt=0;;++attempt){
                QSaveFile file(config.directory()+"/"+it.key());
                if(file.open(QIODevice::WriteOnly) && file.write(it.value())==it.value().size() &&
                   file.commit())break;
                qWarning()<<"External write"<<it.key()<<attempt<<file.errorString();
                if(attempt>=4)return false;
                Sleep(1u<<attempt);
            }
        }
        return true;
    }
    QString live(const QStringList &names) {
        QStringList bindings;
        for(const auto &name:names){
            const auto key=name.section('.',0,0);
            if(key=="settings-app")bindings<<"ConfigBackend.settingsAppConfig";
            else if(key=="windows-overrides")bindings<<"ConfigBackend.animationFps"<<"Look.fps";
            else if(key=="hypr")bindings<<"ConfigBackend.panelMotion"<<"ConfigBackend.overviewConfig";
            else if(key=="wallpapers")bindings<<"ConfigBackend.wallpapers.slideshow";
            else if(key=="windows-tools")bindings<<"ConfigBackend.tools";
            else if(key=="cursor")bindings<<"ConfigBackend.cursorState()";
            else if(key=="update")bindings<<"ConfigBackend.updateWatch";
            else if(key=="lyrics" || key=="hotcorner")bindings<<"ConfigBackend.section('"+key+"')";
            else bindings<<"ConfigBackend."+key+"Config";
        }
        QQmlExpression expression(qmlContext(parent()),parent(),
            "JSON.stringify(["+bindings.join(',')+"])");
        const auto result=expression.evaluate();
        if(expression.hasError()){qWarning()<<expression.error();return {};}
        if(names.contains("wallpapers.json")){
            // Slideshow alone cannot distinguish folder, interval, order or
            // management changes. Observe the backend's listed payload too.
            for(auto *o:window->findChildren<QObject *>()){
                if(!QByteArray(o->metaObject()->className()).startsWith("WallpaperPage_"))continue;
                QQmlExpression list(qmlContext(o),o,
                    "JSON.stringify([st.picker,st.manage,st.slideshow.minutes,st.slideshow.order,st.slideshow.on])");
                const auto settings=list.evaluate();
                if(list.hasError()){qWarning()<<list.error();return {};}
                return result.toString()+settings.toString();
            }
            return {};
        }
        return result.toString();
    }
    static bool matches(const QVariant &actual,const QVariant &expected,const QString &property){
        if(actual==expected)return true;
        if(property!="value")return false;
        bool a=false,b=false;
        const double x=actual.toDouble(&a),y=expected.toDouble(&b);
        return a && b && qFuzzyCompare(x,y);
    }
    void resumeRows(){
        gather(window->contentItem(),rows);
        rows=rows.mid(consumed);
        next();
    }
    void next(){
        if(rows.isEmpty()){
            window->close();
            QTimer::singleShot(170,this,[this]{if(window)qGuiApp->exit(82);else navigate();});
            return;
        }
        auto row=rows.takeFirst();
        ++consumed;
        if (!row || !row->isEnabled() || !row->isVisible()){next();return;}
        QString prop;
        QVariant alt;
        if(row->property("checked").isValid()){
            prop="checked";alt=!row->property("checked").toBool();
        }else if(row->property("from").isValid()){
            prop="value";
            double a=row->property("from").toDouble(),b=row->property("to").toDouble();
            double step=row->property("step").toDouble(),v=row->property("value").toDouble();
            alt=v+step<=b?v+step:qMax(a,v-step);
            // Slide.qml snaps absolute values, even when the old file contains
            // a value between ticks. Keep the original value for restoration.
            if(qEnvironmentVariableIsSet("PONIE_TEST_MOUSE") && step>0)
                alt=qRound64(alt.toDouble()/step)*step;
        }else{
            prop="current";
            auto opts=row->property("options");
            if(opts.canConvert<QJSValue>())opts=opts.value<QJSValue>().toVariant();
            for(auto opt:opts.toList()){
                auto v=opt.toMap()["value"];
                if(v.isValid() && v.toString()!=row->property("current").toString()){alt=v;break;}
            }
        }
        const auto before=row->property(qPrintable(prop));
        const auto label=row->property("label").toString();
        if(!alt.isValid() || !before.isValid() || before==alt){fprintf(stderr,"skip %s %s\n",qPrintable(page),qPrintable(label));next();return;}
        const auto original=files();
        const bool mouse=qEnvironmentVariableIsSet("PONIE_TEST_MOUSE");
        if(mouse){
            reveal(row);
            QTimer::singleShot(215,this,[=]{
                if(!click(row,alt,prop)){qGuiApp->exit(86);return;}
            });
        }else if(!change(row,alt,prop)){qGuiApp->exit(83);return;}
        QTimer::singleShot(mouse?480:215,this,[=]{
            const auto after=files();
            QStringList diff;
            for(auto it=after.cbegin();it!=after.cend();++it)if(it.value()!=original[it.key()])diff<<it.key();
            const auto got=row?row->property(qPrintable(prop)):QVariant();
            const bool ok=matches(got,alt,prop)&&!diff.isEmpty();
            fprintf(stderr,"row %s %s %s %s %s -> %s got %s [%s]\n",ok?"PASS":"CHECK",
                    qPrintable(page),qPrintable(label),qPrintable(prop),qPrintable(before.toString()),
                    qPrintable(alt.toString()),qPrintable(got.toString()),qPrintable(diff.join(',')));
            if(!ok)++failed;
            if(ok && qEnvironmentVariableIsSet("PONIE_TEST_REOPEN")){
                const bool replay=qEnvironmentVariableIsSet("PONIE_TEST_HOT_RELOAD");
                const auto written=replay?capture(diff):Copies{};
                const auto state=replay?live(diff):QString{};
                const auto min=row->property("from");
                const auto max=row->property("to");
                rows.clear();
                window->close();
                QTimer::singleShot(160,this,[=]{
                    if(window){qGuiApp->exit(82);return;}
                    window=settings.show(page);
                    if(!window){qGuiApp->exit(81);return;}
                    QTimer::singleShot(480,this,[=]{
                        QList<QPointer<QQuickItem>> found;
                        gather(window->contentItem(),found);
                        QPointer<QQuickItem> current;
                        // Vibe contains two segmented rows labelled Size.
                        // Prefer the same row, then match by label and range.
                        auto candidates=found;
                        if(consumed<=candidates.size())candidates.move(consumed-1,0);
                        for(auto &item:candidates) {
                            if(item && item->property("label")==label && item->property("from")==min &&
                               item->property("to")==max && item->property(qPrintable(prop)).isValid()){
                                current=item;break;
                            }
                        }
                        const bool valid=current && matches(current->property(qPrintable(prop)),alt,prop);
                        fprintf(stderr,"reopen %s %s %s\n",valid?"PASS":"CHECK",qPrintable(page),qPrintable(label));
                        if(!valid)++failed;
                        if(!current||!change(current,before,prop)){qGuiApp->exit(85);return;}
                        QTimer::singleShot(250,this,[=]{
                            if(!current||!matches(current->property(qPrintable(prop)),before,prop)){
                                fprintf(stderr,"restore CHECK %s %s\n",qPrintable(page),qPrintable(label));
                                ++failed;
                            }
                            if(!replay){resumeRows();return;}
                            const auto restored=capture(diff);
                            const auto normal=live(diff);
                            if(!external(written)){qGuiApp->exit(88);return;}
                            QTimer::singleShot(330,this,[=]{
                                const bool observed=current && matches(current->property(qPrintable(prop)),alt,prop) &&
                                    !state.isEmpty() && live(diff)==state && state!=normal;
                                if(!external(restored)){qGuiApp->exit(88);return;}
                                QTimer::singleShot(330,this,[=]{
                                    const bool passed=observed && current && matches(current->property(qPrintable(prop)),before,prop) &&
                                        !normal.isEmpty() && live(diff)==normal;
                                    fprintf(stderr,"watch %s %s %s observed=%d delta=%d\n",
                                        passed?"PASS":"CHECK",qPrintable(page),qPrintable(label),observed,state!=normal);
                                    if(!passed)++failed;
                                    resumeRows();
                                });
                            });
                        });
                    });
                });
                return;
            }
            if(row)change(row,before,prop);
            QTimer::singleShot(180,this,[=]{
                if(row && row->property(qPrintable(prop))!=before){
                    fprintf(stderr,"restore CHECK %s %s\n",qPrintable(page),qPrintable(label));
                    ++failed;
                }
                next();
            });
        });
    }
    // Pages also expose cards, text fields and action buttons outside the
    // standard rows. Use their own handlers. No real key registration,
    // wallpaper changes, sound playback or power commands in this build.
    struct Choice {
        QString page,type,file,read,apply;
    };
    void choices(int index=0){
        static const QList<Choice> cases=[]{
            QList<Choice> result{
            {"bar","BarPage","bar","qb.logo","setv('logo', qb.logo==='moon'?'blackhole':'moon')"},
            {"bar","BarPage","bar","qb.logo_color","setv('logo_color', qb.logo_color==='white'?'default':'white')"},
            {"bar_styles","BarStylesPage","bar","qb.style","setv('style',styles.find(s=>s.k!==qb.style).k)"},
            {"bar_styles","BarStylesPage","bar","qb.ws_style","setv('ws_style',wsStyles.find(s=>s.k!==qb.ws_style).k)"},
            {"motion","MotionPage","hypr","ha.style","ctl.setAnimStyle(styles.find(s=>s.k!==style).k)"},
            {"notifications","NotificationsPage","notify","ns.colors","setv('colors',themes.find(s=>s.k!==ns.colors).k)"},
            {"notifications","NotificationsPage","notify","ns.sound","setv('sound',ns.sound==='off'?'glass':'off')"},
            {"sounds","SoundsPage","sfx","sx.pack","setv('pack',sx.pack==='tap'?'soft':'tap')"},
            {"sounds","SoundsPage","notify","nv('sound','')","setn('sound',nv('sound','')==='droplet'?'glass':'droplet')"},
            {"vibe","VibePage","vibe","vb.weather_mode","setv('weather_mode',vb.weather_mode==='rain'?'snow':'rain')"},
            {"region","RegionPage","weather","page.on.weather.place","runBin(['rice-weather','place','Ha Noi'],'')"},
            {"region","RegionPage","weather","page.on.weather.place","runBin(['rice-weather','off'],'')"},
            {"fonts","FontsPage","fonts","fonts.main","applyFont('main',fams.find(f=>f!==fonts.main && f==='Segoe UI') || 'Arial')"},
            {"shapes","ShapesPage","settings-app","Prefs.accentShape","Prefs.setAccentShape(Prefs.accentShape==='circle'?'heart':'circle')"},
            {"keybinds","KeybindsPage","windows-overrides","bindings.launcher","save(actions.find(a=>a.key==='launcher'),'Ctrl+Alt+F8')"},
            {"keybinds","KeybindsPage","windows-overrides","bindings.launcher","save(actions.find(a=>a.key==='launcher'),'')"},
            {"widgets","DesktopPage","desktop","cv('enabled',false)","dset('clock','enabled',cv('enabled',false)?'off':'on')"},
            {"dock","InterfacePage","desktop","dv('apps',[])","pin('ponie-test')"},
            {"dock","InterfacePage","desktop","dv('apps',[])","unpin('ponie-test')"}
            };
            // Clock has its own section. The remaining cards use the actual
            // definitions and ordering from DesktopPage.qml.
            for(int i=0;i<24;++i){
                const auto key=QString("widgets[%1].key").arg(i);
                result.append(Choice{"widgets","DesktopPage","desktop","wOn("+key+")",
                    "dset('widget',"+key+",wOn("+key+")?'off':'on')"});
            }
            return result;
        }();
        if(index==cases.size()){
            fprintf(stderr,"choices %d failed=%d\n",index,failed);
            qGuiApp->exit(failed?89:0);return;
        }
        if(window){qGuiApp->exit(82);return;}
        const auto c=cases.at(index);
        const auto name=c.file+".json";
        auto evaluate=[this,c](const QString &cmd)->QString{
            if(!window)return {};
            for(auto *o:window->findChildren<QObject *>()){
                if(!QString::fromLatin1(o->metaObject()->className()).startsWith(c.type+"_"))continue;
                QQmlExpression expr(qmlContext(o),o,cmd);
                const auto v=expr.evaluate();
                if(expr.hasError()){qWarning()<<expr.error();return {};}
                return v.toString();
            }
            qWarning()<<"Missing Settings page"<<c.page;
            return {};
        };
        const auto read="JSON.stringify(["+c.read+"])";
        auto shellValue=[this,c,name]{
            if(c.file=="windows-overrides" || c.file=="hypr"){
                return config.section(c.file=="hypr"?"hypr":"windows");
            }
            return live({name});
        };
        window=settings.show(c.page);
        QTimer::singleShot(550,this,[=]{
            const auto before=evaluate(read),initial=shellValue();
            const auto hash=files().value(name);
            const bool invoked=evaluate("(function(){"+c.apply+";return true})()")=="true";
            QTimer::singleShot(400,this,[=]{
                const auto value=evaluate(read),state=shellValue();
                const bool changed=invoked && !before.isEmpty() && !value.isEmpty() && before!=value;
                const bool shell=!state.isEmpty() && initial!=state;
                const bool disk=!files().value(name).isEmpty() && hash!=files().value(name);
                if(!window){qGuiApp->exit(81);return;}
                window->close();
                QTimer::singleShot(180,this,[=]{
                    if(window){qGuiApp->exit(82);return;}
                    window=settings.show(c.page);
                    QTimer::singleShot(550,this,[=]{
                        const bool reopen=evaluate(read)==value && shellValue()==state;
                        const bool ok=changed && shell && disk && reopen;
                        fprintf(stderr,"choice %s %s %s changed=%d shell=%d disk=%d reopen=%d\n",
                            ok?"PASS":"CHECK",qPrintable(c.page),qPrintable(c.read),changed,shell,disk,reopen);
                        if(!ok)++failed;
                        if(!window){qGuiApp->exit(81);return;}
                        window->close();
                        QTimer::singleShot(180,this,[=]{choices(index+1);});
                    });
                });
            });
        });
    }
public:
    ControlTest(QObject *root,Config &c,Settings &s):QObject(root),config(c),settings(s){
        if(qEnvironmentVariableIsSet("PONIE_TEST_CHOICES")){
            QTimer::singleShot(500,this,[this]{choices();});return;
        }
        pages=qEnvironmentVariable("PONIE_TEST_CONTROLS").split(',',Qt::SkipEmptyParts);
        if(qEnvironmentVariableIsSet("PONIE_TEST_VIBE_ENABLED")){
            if(!config.setVibe("edge","on") || !config.setVibe("lyrics","on")){
                qGuiApp->exit(87);return;
            }
        }
        QTimer::singleShot(500,this,[this]{navigate();});
    }
};

// A separate run in the isolated shell. Exercise real QML methods, window
// lifetime and language bindings across destruction of the Settings engine.
class SettingsJourney final : public QObject {
    Settings &settings;
    Config &config;
    QString out,original;
    QPointer<QQuickWindow> window;
    QPointer<QObject> tour;
    QStringList languages;
    int action=0,index=0,total=0,lang=0;
    static QVariantList list(QVariant v) {
        if (v.canConvert<QJSValue>()) v=v.value<QJSValue>().toVariant();
        return v.toList();
    }
    QObject *languagePage() const {
        for(auto *o:window->findChildren<QObject *>())
            if(QString::fromLatin1(o->metaObject()->className()).startsWith("LanguagesPage_")) return o;
        return nullptr;
    }
    QString selected(QObject *page) const {
        // Repeater delegates belong to the visual tree of the Flow.
        auto *item=qobject_cast<QQuickItem *>(page);
        if(!item)return {};
        if(item->property("on").toBool()){
            const auto row=list(item->property("modelData"));
            if(row.size()==3)return row.first().toString();
        }
        for(auto *child:item->childItems()) {
            const auto code=selected(child);
            if(!code.isEmpty())return code;
        }
        return {};
    }
    void fail(const char *reason){
        qWarning()<<"Journey FAILED"<<action<<index<<lang<<reason;
        qGuiApp->exit(90);
    }
    QObject *pageItem(const QString &prefix) const {
        for(auto *o:window->findChildren<QObject *>())
            if(QString::fromLatin1(o->metaObject()->className()).startsWith(prefix+"_"))return o;
        return nullptr;
    }
    static bool check(QObject *obj,const QString &script){
        if(!obj)return false;
        QQmlExpression expression(qmlContext(obj),obj,script);
        const auto result=expression.evaluate();
        if(expression.hasError())qWarning()<<expression.error();
        return !expression.hasError() && result.toBool();
    }
    void key(int code) {
        for(auto type:{QEvent::KeyPress,QEvent::KeyRelease}){
            QKeyEvent event(type,code,Qt::NoModifier);
            QCoreApplication::sendEvent(window,&event);
        }
    }
    void next(){
        int delay=560;
        if(action==0){
            window=settings.show("home");
            if(!window)return fail("home");
            window->requestActivate();
            ++action;
        } else if(action==1){
            tour=window->findChild<QObject *>("tour");
            if(!tour || !QMetaObject::invokeMethod(window,"startTour"))return fail("startTour");
            total=tour->property("steps").value<QJSValue>().property("length").toInt();
            if(total<2)return fail("steps");
            ++action;
        } else if(action==2){
            if(!tour || !tour->property("active").toBool() || tour->property("index").toInt()!=index)
                return fail("tour step");
            if(!index){
                if(!window->grabWindow().save(out+"/tour.png"))return fail("tour screenshot");
                key(Qt::Key_Right);
                if(tour->property("index").toInt()!=1)return fail("next");
                key(Qt::Key_Left);
                if(tour->property("index").toInt()!=0)return fail("back");
            }
            key(index%2?Qt::Key_Right:Qt::Key_Return);
            if(++index==total)++action;
        } else if(action==3){
            if(tour->property("active").toBool())return fail("finish");
            QMetaObject::invokeMethod(window,"startTour");
            key(Qt::Key_Escape);
            if(tour->property("active").toBool())return fail("escape");
            fprintf(stderr,"Tour PASS %d steps, back and Esc\n",total);
            settings.show("languages");
            ++action;
        } else if(action==4){
            auto *page=languagePage();
            if(!page)return fail("language page");
            if(!lang){
                original=selected(page);
                for(auto v:list(page->property("all"))){
                    const auto row=v.toList();
                    if(row.size()==3 && row[0].toString()!=original)languages.append(row[0].toString());
                }
                fprintf(stderr,"Languages original %s others %d\n",qPrintable(original),int(languages.size()));
                if(original.isEmpty()||languages.size()<2)return fail("language model");
                languages.removeAll("vi");
                languages<<"vi"<<original;
            }
            const QString code=languages[lang];
            if(!QMetaObject::invokeMethod(page,"pick",Q_ARG(QVariant,code)))return fail("pick");
            ++action;
            delay=250;
        } else if(action==5 || action==7){
            auto *page=languagePage();
            const auto code=languages[lang];
            QFile f(config.directory()+"/settings-app.json");
            if(!page || !f.open(QIODevice::ReadOnly) || QJsonDocument::fromJson(f.readAll()).object()["lang"]!=code ||
                selected(page)!=code)return fail("saved language or card selection");
            if(action==5 && code=="vi"){
                window->close();
                ++action;
            }else{
                if(action==7 && !window->grabWindow().save(out+"/languages-vi.png"))return fail("vi screenshot");
                fprintf(stderr,"Language PASS %s\n",qPrintable(code));
                if(++lang==languages.size()){window->close();action=8;}
                else action=4;
                delay=100;
            }
        } else if(action==6){
            if(window)return fail("old Settings engine");
            window=settings.show("languages");
            if(!window)return fail("reopen");
            ++action;
        } else if(action==8){
            if(window)return fail("Settings not released");
            window=settings.show("bar_layout");
            ++action;
        } else if(action==9){
            if(!check(pageItem("BarLayoutPage"),"(function(){ usePreset(presets.find(p => p.k === 'minimal')); return true })()"))
                return fail("choose layout");
            ++action;
        } else if(action==10 || action==12){
            QFile f(config.directory()+"/bar.json");
            if(!f.open(QIODevice::ReadOnly))return fail("bar json");
            const auto layout=QJsonDocument::fromJson(f.readAll()).object()["layout"].toObject();
            if(layout["right"].toArray()!=QJsonArray{"volume","power"} ||
               !check(bar.data(),"lay.right.join(',') === 'volume,power'") ||
               !check(pageItem("BarLayoutPage"),"lay.right.join(',') === 'volume,power'"))
                return fail("layout on disk, bar and Settings");
            if(action==10)window->close();
            else{
                fprintf(stderr,"Layout PASS\n");
                settings.show("colors");
            }
            ++action;
        } else if(action==11){
            if(window)return fail("layout engine retained");
            window=settings.show("bar_layout");
            ++action;
        } else if(action==13){
            if(QGuiApplication::platformName()=="offscreen"){
                if(!check(pageItem("ColorsPage"),"(function(){ copy('test','#123abc');return true })()") ||
                   qGuiApp->clipboard()->text()!="#123ABC")return fail("offscreen color copy");
                fprintf(stderr,"Colors PASS\n");
            }
            settings.show("about");
            ++action;
        } else if(action==14){
            if(!check(pageItem("AboutPage"),"!!info.rust && !!info.os && !!info.qs"))return fail("About info");
            fprintf(stderr,"About PASS\n");
            settings.show("profiles");
            ++action;
        } else if(action==15){
            if(!check(pageItem("ProfilesPage"),"(function(){saveNew('Journey');return busy !== ''})()"))
                return fail("save profile");
            ++action;
            delay=1500;
        } else if(action==16 || action==18){
            if(!check(pageItem("ProfilesPage"),"busy === '' && pd.profiles.some(p => p.name === 'Journey')"))
                return fail("profile list");
            window->close();
            if(action==18)fprintf(stderr,"Profiles PASS\n");
            ++action;
        } else if(action==17){
            if(window)return fail("profiles engine retained");
            window=settings.show("profiles");
            ++action;
        } else {
            if(window)return fail("Settings not released");
            fprintf(stderr,"Journey PASS\n");
            qGuiApp->exit(0);
            return;
        }
        QTimer::singleShot(delay,this,[this]{next();});
    }
public:
    SettingsJourney(QObject *root,Config &c,Settings &s,QString path)
        :QObject(root),settings(s),config(c),out(path) {
        QTimer::singleShot(500,this,[this]{next();});
    }
};
