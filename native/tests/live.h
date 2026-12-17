#pragma once
#include "frames.h"
#include <QWheelEvent>
#include <QKeyEvent>
#include <QElapsedTimer>
#include <QProcess>
// Opt-in for a supervised test only. All input goes to this one QML window.
// Default probe returns to the original selection without WM commands.
static void runMeasurement(QObject *root,Config &config,Wm &wm){
    const auto dir=qEnvironmentVariable("PONIE_MEASURE");
    if(dir.isEmpty() || QDir(config.directory()).canonicalPath()!=QDir(dir+"/rice").canonicalPath()) return;
    auto *loader=root->property("overview").value<QObject *>();
    const QString ahk=qEnvironmentVariable("PONIE_TEST_AHK");
    const QString helper=qEnvironmentVariable("PONIE_TEST_WHEEL");
    if(!loader){qWarning()<<"Missing Overview loader";return;}
    int runs=qBound(1,qEnvironmentVariableIntValue("PONIE_CYCLES"),100);
    // An optional run supervised by a fixture process in an otherwise empty
    // scrolling workspace. No keyboard events are sent outside Overview.
    const int fixture=qEnvironmentVariableIntValue("PONIE_COLUMN_PID");
    if(fixture>0 && !ahk.isEmpty()){qGuiApp->exit(120);return;}
    auto *tick=new QTimer(root);
    auto *tracker=new QObject(root);
    QElapsedTimer clock;
    clock.start();
    if(fixture>0)QObject::connect(&wm,&Wm::previewSelected,tracker,[clock]{
        fprintf(stderr,"preview_selected %lld\n",clock.nsecsElapsed());
    });
    auto mark=[clock](const char *name,int cycle) {
        fprintf(stderr,"phase %d %s %lld\n",cycle,name,clock.nsecsElapsed());
    };
    QObject::connect(tick,&QTimer::timeout,tracker,[=,&wm,step=0,cycle=0,initial=0,sign=1,deadline=qint64(0),last=qint64(0),w=QPointer<QQuickWindow>()]() mutable {
        auto fail=[&](int code) {
            qWarning()<<"Probe stopped"<<code<<"step"<<step<<"cycle"<<cycle;
            tick->stop();qGuiApp->exit(code);
        };
        auto key=[&](int k,Qt::KeyboardModifiers mods=Qt::NoModifier){
            QKeyEvent ev(QEvent::KeyPress,k,mods);
            QCoreApplication::sendEvent(w,&ev);
            QKeyEvent up(QEvent::KeyRelease,k,mods);
            QCoreApplication::sendEvent(w,&up);
        };
        const auto now=clock.elapsed();
        if(now<deadline)return;
        if(step && now-last>5000)return fail(71);
        if(step && !w)return fail(72);
        if(step==0){
            initial=wm.getFocusedId()-1;
            sign=initial+1<wm.getTotalWorkspaces()?1:-1;
            if(initial<0 || initial+sign<0)return fail(73);
            mark(cycle?"reopen":"first",cycle);
            if(!w){
                loader->setProperty("active",true);
                w=qobject_cast<QQuickWindow *>(loader->property("item").value<QObject *>());
                if(!w)return fail(74);
                fprintf(stderr,"desktop %dx%d %.3f %.4f Hz\n",w->screen()->size().width(),w->screen()->size().height(),w->devicePixelRatio(),w->screen()->refreshRate());
                recordSwaps(w,clock);
                if(fixture>0)QObject::connect(w,&QQuickWindow::afterAnimating,tracker,[tracker,w]{
                    const auto p=w->property("progress").toDouble(),pan=w->property("pan").toDouble();
                    if(p>0 && p<1 && pan>0 && pan<1)tracker->setProperty("both",true);
                });
                QObject::connect(w,&QQuickWindow::afterAnimating,tracker,[clock,w,first=true]() mutable {
                    fprintf(stderr,"gui %lld\n",clock.nsecsElapsed());
                    if(first && w->property("progress").toDouble()>0){
                        first=false;
                        fprintf(stderr,"first_motion %lld\n",clock.nsecsElapsed());
                    }
                });
            }else QMetaObject::invokeMethod(loader,"present");
        }else if(step==6){
            if(w->isVisible())return;
            if(fixture>0){
                if(!tracker->property("both").toBool() || wm.getFocusedId()!=2)return fail(126);
                const auto hwnd=reinterpret_cast<HWND>(quintptr(tracker->property("testHwnd").toInt()));
                DWORD id=0;
                GetWindowThreadProcessId(hwnd,&id);
                if(id!=DWORD(fixture))return fail(127);
                if(GetForegroundWindow()!=hwnd){
                    if(now-last>1900)return fail(128);
                    return;
                }
                fprintf(stderr,"column focus and simultaneous pan zoom PASS %d\n",cycle);
            }
            mark("idle",cycle);
            fprintf(stderr,"cycle %d done windows %d objects %d\n",cycle,int(qGuiApp->allWindows().size()),int(root->findChildren<QObject *>().size()));
            if(++cycle==runs){
                tick->stop();
                fprintf(stderr,"Live PASS\n");
                QTimer::singleShot(900,root,[]{qGuiApp->exit(0);});
                return;
            }
            deadline=now+220;step=0;return;
        }else{
            if(!w->isVisible()||!w->property("opened").toBool()||w->property("progress").toDouble()!=1)return;
            const int expected=initial+((step%2)?0:sign);
            if(w->property("position").toDouble()!=expected)return;
            if(wm.getFocusedId()!=initial+1 || w->property("selected").toInt()!=expected)return fail(75);
            if(!w->activeFocusItem()){w->requestActivate();return;}
            if(step==1 && !cycle){
                fprintf(stderr,"Overview zoom %.2f windows %d\n",w->property("zoom").toDouble(),w->property("wins").value<QJSValue>().property("length").toInt());
            }
            if(fixture>0){
                const auto entries=w->property("wins").value<QJSValue>();
                const int count=entries.property("length").toInt();
                const int width=qRound(w->width()*w->devicePixelRatio());
                int min=0,max=0,owned=0;
                QJSValue left,right;
                for(int i=0;i<count;++i){
                    auto tile=entries.property(i);
                    if(tile.property("ws").toInt()!=initial)continue;
                    const auto id=tile.property("hwnd").toInt();
                    DWORD pid=0;
                    GetWindowThreadProcessId(reinterpret_cast<HWND>(quintptr(id)),&pid);
                    if(pid!=DWORD(fixture) || !tile.property("title").toString().startsWith("PonieColumnTest"))
                        return fail(121);
                    ++owned;
                    const int x=tile.property("x").toInt();
                    // Komorebi can leave a sliver of an offscreen column
                    // visible at either edge. Require its centre to be outside.
                    const int span=tile.property("w").toInt();
                    if(span<=0)continue;
                    const int center=x+span/2;
                    if(center<min){left=tile;min=center;}
                    if(center>max && center>=width){right=tile;max=center;}
                }
                if(owned<4 || (left.isUndefined() && right.isUndefined()))return fail(122);
                const bool toLeft=!left.isUndefined() && (right.isUndefined() || -min>max-width);
                const auto target=toLeft?left:right;
                const auto term=target.property("title").toString();
                const int id=target.property("hwnd").toInt();
                if(term.size()!=16 || !term.back().isDigit() || initial!=1)return fail(123);
                for(const auto ch:term){
                    QKeyEvent down(QEvent::KeyPress,ch.toUpper().unicode(),Qt::NoModifier,QString(ch));
                    QCoreApplication::sendEvent(w,&down);
                    QKeyEvent up(QEvent::KeyRelease,ch.toUpper().unicode(),Qt::NoModifier,QString(ch));
                    QCoreApplication::sendEvent(w,&up);
                }
                const auto found=w->property("found").value<QJSValue>();
                if(found.property("length").toInt()!=1 || found.property(0).property("hwnd").toInt()!=id)
                    return fail(124);
                tracker->setProperty("both",false);
                tracker->setProperty("testHwnd",id);
                fprintf(stderr,"column %d %d %d %d %d %d\n",cycle,id,owned,target.property("x").toInt(),width,target.property("w").toInt());
                mark(toLeft?"column_left":"column_right",cycle);
                key(Qt::Key_Return);
                fprintf(stderr,"return_handled %lld\n",clock.nsecsElapsed());
                if(w->property("targetWindow").toInt()!=id)return fail(125);
                step=6;last=now;return;
            }
            if(step==5){
                mark("escape_close",cycle);
                key(Qt::Key_Escape);
            }else{
                const auto direction=(step%2)?sign:-sign;
                if(!ahk.isEmpty()){
                    // Test the staged WheelWorkspace function without installing
                    // hotkeys. Validate selection and focus on the next tick.
                    mark(direction==1?"ahk_down":"ahk_up",cycle);
                    const QStringList args{"/ErrorStdOut",helper,QString::number(qGuiApp->applicationPid()),
                        direction==1?"next":"previous",step<=2?"0":"1"};
                    if(!QProcess::startDetached(ahk,args))return fail(77);
                }else if(step<=2){
                    mark(direction==1?"meta_down":"meta_up",cycle);
                    key(direction==1?Qt::Key_Down:Qt::Key_Up,Qt::MetaModifier);
                }else{
                    mark(direction==1?"wheel_down":"wheel_up",cycle);
                    QWheelEvent ev(QPointF(100,100),w->mapToGlobal(QPoint(100,100)),QPoint(),QPoint(0,-120*direction),
                        Qt::NoButton,Qt::NoModifier,Qt::NoScrollPhase,false);
                    QCoreApplication::sendEvent(w,&ev);
                }
                if(ahk.isEmpty() && w->property("selected").toInt()!=expected+direction)return fail(76);
            }
        }
        last=now;
        ++step;
    });
    QTimer::singleShot(3500,root,[tick]{tick->start(24);});
}
