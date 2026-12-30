#pragma once
// Isolated functional test only. No OS keyboard input or desktop presentation.
#include <QJsonObject>
#include <QWheelEvent>
#include <QMouseEvent>
#include <QQuickItem>
#include <QJSEngine>
#include <QSaveFile>
#include "frames.h"

static int testOverview(const QString &qml,Config &config) {
    const auto out=qEnvironmentVariable("PONIE_TEST_OUTPUT");
    if (out.isEmpty() || !testPlatform() ||
        QDir(config.directory()).canonicalPath()!=QDir(out+"/rice").canonicalPath()) return 20;
    const auto src=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_NOACTIVATE,L"STATIC",L"Fixture",WS_POPUP,
        0,0,1280,720,nullptr,nullptr,nullptr,nullptr);
    if (!src) return 21;
    if (QGuiApplication::platformName()=="windows") ShowWindow(src,SW_SHOWNOACTIVATE);
    bool alive=true;
    const auto destroy=qScopeGuard([&]{if(alive) DestroyWindow(src);});
    const int id=int(reinterpret_cast<quintptr>(src));
    const QJsonObject rect{{"left",4200},{"top",0},{"right",1280},{"bottom",720}};
    const QJsonObject win{{"hwnd",id},{"title","Fixture"},{"exe","sample.exe"},{"rect",rect}};
    auto ring=[](const QJsonArray &a){return QJsonObject{{"elements",a},{"focused",0}};};
    const QJsonObject tile{{"windows",ring({win})}};
    const QJsonObject populated{{"containers",ring({tile})}};
    const QJsonObject empty{{"containers",ring({})}};
    const QJsonObject mon{{"size",QJsonObject{{"left",0},{"top",0},{"right",3840},{"bottom",2160}}},
                          {"workspaces",ring({populated,empty,empty,empty})}};
    const auto emptyClose=qEnvironmentVariable("PONIE_TEST_EMPTY_CLOSE");
    HWND other=nullptr;
    const auto destroyOther=qScopeGuard([&]{if (other) DestroyWindow(other);});
    QJsonObject fixture{{"monitors",ring({mon})}};
    if (!emptyClose.isEmpty()) {
        // Physical slot 2 is focused and empty. Slot 1 is a hidden gap.
        other=CreateWindowExW(WS_EX_TOOLWINDOW|WS_EX_NOACTIVATE,L"STATIC",L"Other",WS_POPUP,
            0,0,1280,720,nullptr,nullptr,nullptr,nullptr);
        if (!other) return 21;
        if (QGuiApplication::platformName()=="windows") ShowWindow(other,SW_SHOWNOACTIVATE);
        auto screen=mon;
        screen["id"]=17;
        QJsonArray spaces;
        for (int i=0;i<5;++i) {
            auto space=empty;
            if (i==0 || i==3) {
                auto window=win;
                window["hwnd"]=i==0 ? id : int(reinterpret_cast<quintptr>(other));
                window["rect"]=QJsonObject{{"left",540},{"top",250},{"right",1280},{"bottom",720}};
                space["containers"]=ring({QJsonObject{{"windows",ring({window})}}});
            }
            space["workspace_id"]=QString::number(i+1);
            space["reserved"]=i<3;
            spaces.append(space);
        }
        screen["workspaces"]=QJsonObject{{"elements",spaces},{"focused",2}};
        fixture={{"ponie_protocol",1},{"monitors",ring({screen})}};
    }
    QFile state(out+"/state.json");
    if (!state.open(QIODevice::NewOnly|QIODevice::WriteOnly)) return 22;
    state.write(QJsonDocument(fixture).toJson());
    state.close();

    Wm wm;
    wm.start();
    qmlRegisterSingletonInstance("PonieShell.Backend",1,0,"ConfigBackend",&config);
    qmlRegisterSingletonInstance("PonieShell.Backend",1,0,"WmBackend",&wm);
    Stats stats;
    stats.setup();
    Media media;
    media.setData(QVariantMap());
    Audio audio;
    qmlRegisterSingletonInstance("PonieShell.Backend",1,0,"StatsBackend",&stats);
    qmlRegisterSingletonInstance("PonieShell.Backend",1,0,"MediaBackend",&media);
    qmlRegisterSingletonInstance("PonieShell.Backend",1,0,"AudioBackend",&audio);
    QQmlApplicationEngine engine;
    engine.addImageProvider("frozen",new FrozenScreen);
    engine.addImportPath(qml);
    engine.load(QUrl::fromLocalFile(qml+"/Overview.qml"));
    auto *w=qobject_cast<QQuickWindow *>(engine.rootObjects().value(0));
    if (!w) return 23;
    qGuiApp->setQuitOnLastWindowClosed(false);
    QVariant host=QVariantMap{{"screenX",0},{"screenY",0},{"screenW",2560},{"screenH",1440}};
    QElapsedTimer timer;
    timer.start();
    auto swapConnection=recordSwaps(w,timer);
    auto present=[&]{
        fprintf(stderr,"present %lld\n",static_cast<long long>(timer.nsecsElapsed()));
        QMetaObject::invokeMethod(w,"present",Q_ARG(QVariant,host));
    };
    auto press=[&](int key,Qt::KeyboardModifiers mods,QString text={}){
        QKeyEvent ev(QEvent::KeyPress,key,mods,text);
        QCoreApplication::sendEvent(w,&ev);
        qInfo()<<"Key"<<key<<mods<<"focus"<<w->activeFocusItem()<<"accepted"<<ev.isAccepted()<<"selected"<<w->property("selected")<<wm.getTotalWorkspaces();
        QKeyEvent up(QEvent::KeyRelease,key,mods,text);
        QCoreApplication::sendEvent(w,&up);
    };
    const bool pointer=qEnvironmentVariableIsSet("PONIE_TEST_POINTER");
    auto tileRect=[&]{
        auto find=[](auto &&self,QQuickItem *p)->QRectF{
            if(p->metaObject()->indexOfProperty("dragging")>=0 &&
               p->metaObject()->indexOfProperty("screenX")>=0)
                return QRectF(p->mapToScene(QPointF()),p->size());
            for(auto *item:p->childItems()){
                const auto r=self(self,item);
                if(!r.isEmpty())return r;
            }
            return {};
        };
        return find(find,w->contentItem());
    };
    auto mouse=[&](QEvent::Type type,QPointF p,Qt::MouseButton button){
        const bool move=type==QEvent::MouseMove;
        QMouseEvent event(type,p,p,w->mapToGlobal(p),move?Qt::NoButton:button,
                          type==QEvent::MouseButtonRelease?Qt::NoButton:button,Qt::NoModifier);
        event.setTimestamp(timer.elapsed());
        QCoreApplication::sendEvent(w,&event);
    };
    int stage=0;
    qint64 closeStart=0;
    const bool changeRate=qEnvironmentVariableIsSet("PONIE_TEST_CHANGE_FPS");
    int changes=0;
    bool reject=qEnvironmentVariableIsSet("PONIE_TEST_REJECT_SELECTION");
    bool simultaneous=false,moved=false;
    const bool dropCloseSwap=qEnvironmentVariableIsSet("PONIE_TEST_DROP_CLOSE_SWAP");
    bool suppressed=false;
    const bool helpers=qEnvironmentVariableIsSet("PONIE_TEST_HELPERS");
    int searchFrames=0,hoverFrames=0;
    auto checkHelpers=[&]{
        const double progress=w->property("progress").toDouble();
        const bool opened=w->isVisible() && w->property("opened").toBool();
        const bool preparing=w->property("preparing").toBool();
        auto *tile=w->property("hoverTile").value<QQuickItem *>();
        for(auto *aux:qGuiApp->allWindows()){
            if(aux->transientParent()!=w || !aux->isVisible())continue;
            if(!opened)return false;
            double x=w->x(),y=w->y();
            if(aux->metaObject()->indexOfProperty("preflight")>=0){
                if((preparing || progress==0) && aux->opacity()!=0)return false;
                x+=(w->width()-aux->width())/2.;
                y+=(w->height()-w->property("wsHeight").toDouble())/2.-aux->height()-16+(1-progress)*-20;
                if(progress>0)++searchFrames;
            }else{
                if(!tile || tile->property("dragging").toBool() || tile->width()<=50)return false;
                x+=tile->property("screenX").toDouble()+tile->width()-26;
                y+=tile->property("screenY").toDouble()+4;
                ++hoverFrames;
            }
            // The native position is rounded to whole device pixels.
            if(qAbs(x-aux->x())>1 || qAbs(y-aux->y())>1){
                qWarning()<<"Auxiliary geometry"<<x<<y<<aux->position();return false;
            }
        }
        return true;
    };
    QObject::connect(&wm,&Wm::previewMoved,w,[&](bool ok){moved=ok;});
    QObject::connect(w,&QQuickWindow::afterAnimating,w,[&,first=true]() mutable {
        fprintf(stderr,"gui %lld\n",static_cast<long long>(timer.nsecsElapsed()));
        const auto p=w->property("progress").toDouble(),pan=w->property("pan").toDouble();
        // Suppress only the first close's acknowledgement, after QML has
        // submitted the final geometry. Leave the next open/close untouched.
        if(dropCloseSwap && stage==4 && w->property("closingFrame").toBool()){
            if(p!=0 || w->property("opened").toBool()){qApp->exit(120);return;}
            w->setProperty("readyFrame",false);
            if(!suppressed)fprintf(stderr,"Suppressing final swap acknowledgement %lld\n",timer.nsecsElapsed());
            suppressed=true;
        }
        if(helpers && !checkHelpers()){qApp->exit(117);return;}
        if (first && p>0) {
            first=false;
            fprintf(stderr,"first_motion %lld\n",timer.nsecsElapsed());
        }
        if (p>0 && p<1 && pan>0 && pan<1) simultaneous=true;
    });
    QTimer check;
    QObject::connect(&check,&QTimer::timeout,w,[&]{
        if (timer.elapsed()>15000) {qWarning()<<"Timeout"<<stage<<w->property("opened")<<w->property("progress");qApp->exit(24);return;}
        auto selected=[&]{return w->property("selected").toInt();};
        if (!emptyClose.isEmpty()) {
            if (stage%2==0) {
                if (!w->property("opened").toBool() || w->property("progress").toReal()!=1) return;
                if (!w->activeFocusItem()) { w->requestActivate(); return; }
                if (wm.getFocusedId()!=3 || selected()!=1 ||
                    w->property("wins").value<QJSValue>().property("length").toInt()!=2) { qApp->exit(122); return; }
                if (stage==0 && (emptyClose=="reply" || emptyClose=="both")) wm.blockSignals(true);
                closeStart=timer.elapsed();
                if (stage==0) {
                    const QPointF center(w->width()/2.,w->height()/2.);
                    mouse(QEvent::MouseButtonPress,center,Qt::LeftButton);
                    mouse(QEvent::MouseButtonRelease,center,Qt::LeftButton);
                    if (!w->property("selecting").toBool()) { qApp->exit(125); return; }
                    if (emptyClose=="frame" || emptyClose=="both") w->blockSignals(true);
                } else press(Qt::Key_Escape,Qt::NoModifier);
                ++stage;
                return;
            }
            if (w->isVisible()) {
                // Restore property notifications before dataSet is cleared.
                if (w->property("closingFrame").toBool()) w->blockSignals(false);
                if (timer.elapsed()-closeStart>4000) {
                    qWarning()<<"Stuck Overview"<<stage<<w->property("selecting")
                        <<w->property("progress")<<w->property("closingFrame");
                    qApp->exit(123);
                }
                return;
            }
            wm.blockSignals(false);
            w->blockSignals(false);
            if (w->property("progress").toReal()!=0 || w->property("selecting").toBool() || w->property("closingFrame").toBool()
                || w->property("wins").value<QJSValue>().property("length").toInt()!=0) {
                qApp->exit(124);return;
            }
            qInfo()<<"Empty workspace closed"<<stage<<timer.elapsed()-closeStart<<"ms";
            if (++stage==4) { qInfo()<<"Empty workspace close and reopen PASS"; qApp->quit(); }
            else present();
            return;
        }
        if(changeRate && stage>=1 && stage<=4 && stage!=changes){
            const auto progress=w->property(stage==4?"progress":"position").toDouble();
            if(progress>0. && progress<1.){
                const int rates[]={30,60,120,0};
                const auto fps=rates[stage-1];
                if(!config.setAnimationFps(fps) || config.getAnimationFps()!=fps){
                    qApp->exit(114);return;
                }
                fprintf(stderr,"fps %d %lld %.6f\n",fps,timer.nsecsElapsed(),progress);
                ++changes;
            }
        }
        switch (stage) {
        case 0:
        case 5:
            if (!w->property("opened").toBool() || w->property("progress").toReal()!=1) return;
            // Offscreen QPA gives focus to the visible search decoration
            // despite WindowDoesNotAcceptFocus. Activate the actual input window.
            if (!w->activeFocusItem()) { w->requestActivate(); return; }
            if (stage==5) {
                if (wm.movePreview(0,0,id) || wm.movePreview(0,4,id)) {qApp->exit(32);return;}
                auto wins=w->property("wins").value<QJSValue>();
                if (wins.property("length").toInt()!=1) {qApp->exit(33);return;}
                if(pointer){
                    const auto from=tileRect().center();
                    const QPointF to(w->width()/2.,w->property("top").toDouble()+w->property("step").toDouble()+125);
                    qInfo()<<"Pointer drag"<<from<<to;
                    if(!w->contentItem()->contains(from) || !w->contentItem()->contains(to)){qApp->exit(110);return;}
                    if(helpers){
                        mouse(QEvent::MouseMove,from,Qt::NoButton);
                        if(!checkHelpers() || !hoverFrames){qApp->exit(118);return;}
                    }
                    mouse(QEvent::MouseButtonPress,from,Qt::LeftButton);
                    for(int i=1;i<=20;++i)mouse(QEvent::MouseMove,from+(to-from)*i/20.,Qt::LeftButton);
                    if(tileRect().center().y()<=w->property("top").toDouble()+w->property("step").toDouble()){
                        qWarning()<<"Drag did not cross the boundary"<<tileRect();qApp->exit(111);return;
                    }
                    mouse(QEvent::MouseButtonRelease,to,Qt::LeftButton);
                    break;
                }
                QMetaObject::invokeMethod(w,"moveNow",Q_ARG(QVariant,QVariant::fromValue(wins.property(0))),
                                          Q_ARG(QVariant,1),Q_ARG(QVariant,w->property("dataSet")));
                break;
            }
            if (selected()!=0 || wm.getFocusedId()!=1 || w->property("zoom").toReal()!=0.5 ||
                (!qEnvironmentVariableIsSet("PONIE_TEST_PERF")&&!w->grabWindow().save(out+"/overview.png"))) {qApp->exit(25);return;}
            press(Qt::Key_Down,Qt::MetaModifier);
            if (selected()!=1 || wm.getFocusedId()!=1){qApp->exit(26);return;}
            press(Qt::Key_Down,Qt::MetaModifier|Qt::ControlModifier);
            if (selected()!=1){qApp->exit(27);return;}
            break;
        case 1:
            if (w->property("position").toReal()!=1) return;
            if (!w->activeFocusItem()) { w->requestActivate(); return; }
            press(Qt::Key_Up,Qt::MetaModifier);
            if (selected()!=0){qApp->exit(28);return;}
            break;
        case 2: {
            if (w->property("position").toReal()!=0) return;
            QWheelEvent wheel(QPointF(100,100),QPointF(100,100),QPoint(),QPoint(0,-120),
                Qt::NoButton,Qt::NoModifier,Qt::NoScrollPhase,false);
            QCoreApplication::sendEvent(w,&wheel);
            if (selected()!=1){qApp->exit(29);return;}
            break;
        }
        case 3: {
            if (w->property("position").toReal()!=1) return;
            if (!w->activeFocusItem()) { w->requestActivate(); return; }
            QWheelEvent wheel(QPointF(100,100),QPointF(100,100),QPoint(),QPoint(0,120),
                Qt::NoButton,Qt::NoModifier,Qt::NoScrollPhase,false);
            QCoreApplication::sendEvent(w,&wheel);
            if (selected()!=0 || wm.getFocusedId()!=1){qApp->exit(30);return;}
            press(Qt::Key_F,Qt::NoModifier,"f");
            if (w->property("query").toString()!="f"){qApp->exit(31);return;}
            press(Qt::Key_Return,Qt::NoModifier);
            break;
        }
        case 4:
            if (w->isVisible()) return;
            if(dropCloseSwap){
                if(!suppressed || w->property("closingFrame").toBool() ||
                   w->property("wins").value<QJSValue>().property("length").toInt()!=0){
                    qApp->exit(121);return;
                }
                fprintf(stderr,"Closed without final swap acknowledgement PASS\n");
            }
            if(reject){
                if(w->property("selecting").toBool() || simultaneous){qApp->exit(116);return;}
                fprintf(stderr,"Rejected selection closed without waiting for a lost callback PASS\n");
                reject=false;
                stage=0;
                changes=0;
                present();
                return;
            }
            if (!simultaneous) {qWarning()<<"No simultaneous pan/zoom";qApp->exit(34);return;}
            if(pointer){
                // Retain the first off-screen search/pan case. For the second
                // opening, put the same owned HWND inside the visible workspace.
                auto visible=win;
                visible["rect"]=QJsonObject{{"left",540},{"top",250},{"right",1280},{"bottom",720}};
                auto screen=mon;
                const QJsonObject container{{"windows",ring({visible})}};
                const QJsonObject space{{"containers",ring({container})}};
                screen["workspaces"]=ring({space,empty,empty,empty});
                QSaveFile next(out+"/state.json");
                auto bytes=QJsonDocument(QJsonObject{{"monitors",ring({screen})}}).toJson();
                if(!next.open(QIODevice::WriteOnly) || next.write(bytes)!=bytes.size() || !next.commit()){
                    qApp->exit(112);return;
                }
            }
            present();
            break;
        case 6:
            if (w->property("movingTile").toBool()) return;
            if (!moved || w->property("wins").value<QJSValue>().property(0).property("ws").toInt()!=1) {qApp->exit(35);return;}
            if(pointer){
                const auto area=tileRect().intersected(w->contentItem()->boundingRect());
                if(area.isEmpty() || !IsWindow(src)){qApp->exit(113);return;}
                mouse(QEvent::MouseButtonPress,area.center(),Qt::MiddleButton);
                mouse(QEvent::MouseButtonRelease,area.center(),Qt::MiddleButton);
                stage=8;
                return;
            }
            if (!DestroyWindow(src)) {qApp->exit(36);return;}
            [[fallthrough]];
        case 8:
            if(IsWindow(src))return;
            stage=8;
            if(!w->activeFocusItem()){w->requestActivate();return;}
            if(pointer)fprintf(stderr,"Pointer drag, drop, middle close on owned HWND PASS\n");
            stage=6;
            alive=false;
            if (wm.movePreview(0,1,id) || !wm.focusPreview(id)) {qApp->exit(37);return;}
            wm.closePreview(id);
            press(Qt::Key_Escape,Qt::NoModifier);
            break;
        case 7:
            if (w->isVisible()) return;
            if(changeRate && changes!=4){qApp->exit(115);return;}
            if(helpers){
                if(!searchFrames || !checkHelpers()){qApp->exit(119);return;}
                fprintf(stderr,"Helper geometry PASS search=%d hover=%d\n",searchFrames,hoverFrames);
            }
            fprintf(stderr,"Overview open, zoom, Meta arrows, Ctrl+Meta, wheel, search, pan+zoom, moveNow, stale HWND, close, reopen PASS\n");
            qApp->quit();
            return;
        }
        fprintf(stderr,"stage %d %lld\n",stage,static_cast<long long>(timer.nsecsElapsed()));
        ++stage;
    });
    check.start(30);
    present();
    auto result=qGuiApp->exec();
    QObject::disconnect(swapConnection);
    wm.stop();
    return result;
}
