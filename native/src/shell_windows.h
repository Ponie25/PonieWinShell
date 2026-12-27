#pragma once
#include <QAbstractNativeEventFilter>
#include <QQmlComponent>

// Keep the engine's compiled QML cache warm. The temporary component is never
// used to create an item and only needs to live until compilation completes.
static void warmQml(QQmlEngine *engine,const QString &path) {
    auto *component=new QQmlComponent(engine,engine);
    QObject::connect(component,&QQmlComponent::statusChanged,component,[component](QQmlComponent::Status status){
        if (status==QQmlComponent::Ready || status==QQmlComponent::Error)
            component->deleteLater();
    });
    component->loadUrl(QUrl::fromLocalFile(path),QQmlComponent::Asynchronous);
}

// QML engines own their component trees and image providers.
class Settings final: public QObject {
    const QString qml;
    Config &config;
    Launcher &launcher;
    ActiveWindow *active;
    QPointer<QQuickWindow> window;
public:
    Settings(QString path,Config &config,Launcher &launcher,ActiveWindow *active):
        qml(std::move(path)),config(config),launcher(launcher),active(active) {
        connect(&config,&Config::settingsRequested,this,[this](const QString &page) {
            if (!show(page)) qWarning()<<"Could not open Settings";
        },Qt::QueuedConnection);
    }
    QQuickWindow *show(const QString &page) {
        qt_diagnostic(QStringLiteral("settings open"));
        if (!window) {
            auto engine=new QQmlApplicationEngine(this);
            engine->addImageProvider("winicon",new WinIcons);
            engine->addImportPath(qml);
            auto *ctx=engine->rootContext();
            ctx->setContextProperty("ShellConfig",&config);
            ctx->setContextProperty("SettingsBackend",&config);
            ctx->setContextProperty("DockLauncher",&launcher);
            ctx->setContextProperty("DockWindows",active);
            ctx->setContextProperty("inShell",active!=nullptr);
            ctx->setContextProperty("initialSettingsPage",page);
            engine->load(QUrl::fromLocalFile(qml+"/settings/Settings.qml"));
            window=qobject_cast<QQuickWindow *>(engine->rootObjects().value(0));
            if (!window) {engine->deleteLater(); return nullptr;}
            window->setPersistentGraphics(false);
            window->setPersistentSceneGraph(false);
            connect(window,&QWindow::visibleChanged,engine,[this,engine,w=window](bool visible) {
                if (visible || !w || w!=window) return;
                qt_diagnostic(QStringLiteral("settings close"));
                config.captureShortcut(QVariant());
                window.clear();
                w->releaseResources();
                engine->deleteLater();
            });
            // Let the requested page submit a frame before warming other tabs.
            connect(window,&QQuickWindow::frameSwapped,engine,[engine,dir=QDir(qml+"/settings")] {
                for (const auto &file:dir.entryList({"*Page.qml"},QDir::Files))
                    warmQml(engine,dir.filePath(file));
            },Qt::ConnectionType(Qt::QueuedConnection | Qt::SingleShotConnection));
        }
        QMetaObject::invokeMethod(window,"navigate",Q_ARG(QVariant,page));
        if (window->visibility()==QWindow::Minimized) window->showNormal();
        if (QGuiApplication::platformName()!="offscreen") {
            window->raise();
            window->requestActivate();
        }
#ifdef PONIE_UI_TESTS
        fprintf(stderr,"Settings page %s\n",qPrintable(page));
#endif
        return window;
    }
};

// Qt delivers both thread hotkeys and HWND messages through this filter.
class ShellWindows final: public QObject, public QAbstractNativeEventFilter {
    Config &config;
    Wallpapers &walls;
    AppBar &appbar;
    ActiveWindow &active;
    QTimer debounce,display;
    const UINT taskbar=RegisterWindowMessageW(L"TaskbarCreated");
    const UINT desktop=RegisterWindowMessageW(L"PonieShell.Desktop.v1");
    bool started=false;
    void sync() {
        auto screen=qGuiApp->primaryScreen();
        if (!screen || !bar) return;
        const auto geo=screen->geometry();
        bar->setProperty("screenX",geo.x());
        bar->setProperty("screenY",geo.y());
        bar->setProperty("screenW",geo.width());
        bar->setProperty("screenH",geo.height());
        QMetaObject::invokeMethod(bar,"syncAppBar");
    }
    void watch(QScreen *screen) {
        connect(screen,&QScreen::geometryChanged,this,[this]{display.start(0);});
        connect(screen,&QScreen::logicalDotsPerInchChanged,this,[this]{display.start(0);});
    }
public:
    ShellWindows(Config &c,Wallpapers &w,AppBar &b,ActiveWindow &a):
        config(c),walls(w),appbar(b),active(a) {}
    void start() {
        if (started) return;
        started=true;
        focusTimer=&debounce;
        debounce.setSingleShot(true);
        display.setSingleShot(true);
        connect(&debounce,&QTimer::timeout,&active,&ActiveWindow::refresh);
        connect(&display,&QTimer::timeout,this,[this]{
            if (auto s=qGuiApp->primaryScreen()) {
                sync();
                appbar.restore(s->devicePixelRatio());
            }
        });
        for (auto s:qGuiApp->screens()) watch(s);
        connect(qGuiApp,&QGuiApplication::screenAdded,this,&ShellWindows::watch);
        connect(qGuiApp,&QGuiApplication::primaryScreenChanged,this,[this]{display.start(0);});
        connect(qGuiApp,&QCoreApplication::aboutToQuit,this,&ShellWindows::stop);
        qGuiApp->installNativeEventFilter(this);
        active.start();
    }
    void bind(QObject *root) {
        appbar.bind(root->property("barWindow"));
        sync();
        // Load Shell.qml before installing the low-level keyboard hook.
        // Startup I/O can block this thread beyond LowLevelHooksTimeout.
        if (started) config.bind_keys();
#ifdef PONIE_UI_TESTS
        // Exercise the desktop messages without registering system hotkeys
        // or starting WinEvent hooks on the private test desktop.
        if (qEnvironmentVariableIsSet("PONIE_TEST_SERVICES")) {
            started=true;
            qGuiApp->installNativeEventFilter(this);
        }
#endif
    }
    void stop() {
        if (!started) return;
        started=false;
        qGuiApp->removeNativeEventFilter(this);
        display.stop();
        debounce.stop();
        focusTimer.clear();
        config.stop_keys();
        appbar.cleanup();
        active.stop();
    }
    ~ShellWindows() override {stop();}
    bool nativeEventFilter(const QByteArray &type,void *msg,qintptr *result) override {
        if (type!="windows_generic_MSG" && type!="windows_dispatcher_MSG") return false;
        const auto &m=*static_cast<const MSG *>(msg);
        // The resident hotkey script probes the live Qt event loop. A process
        // name alone cannot distinguish Settings, a hung shell or a failed bar.
        if (desktop && m.message==desktop && started && bar && bar->handle()
            && m.hwnd==reinterpret_cast<HWND>(bar->winId())) {
            // Bar.qml intentionally hides its window while the foreground
            // client covers the monitor. Keep desktop ownership through F11.
            if (!bar->isVisible() && !(bar->property("fullscreenActive").toBool()
                && (bar->property("on").toBool() || bar->property("ghostOnly").toBool())))
                return false;
            const bool history=bar->property("desktopHistory").toBool();
            if (m.wParam>7 || (m.wParam==3 && !history)) return false;
            if (m.wParam) {
                qt_diagnostic(QStringLiteral("desktop command=%1").arg(quint64(m.wParam)));
                QTimer::singleShot(0,this,[command=int(m.wParam)]{
                    if (bar) QMetaObject::invokeMethod(bar,"desktopCommand",Q_ARG(QVariant,command));
                });
            }
            if (result) *result=history ? 3 : 1;
            return true;
        }
        if (m.message==WM_HOTKEY && !m.hwnd) {
            const auto action=config.hotkey(quint32(m.wParam));
            if (!action.isEmpty()) {
                QTimer::singleShot(0,this,[this,action]{config.runAction(action);});
                // Qt passes a null result when filtering queued windows_generic_MSG.
                if (result) *result=0;
                return true;
            }
        }
        // winId() creates a platform window when none exists. Never call it
        // during WM_DESTROY or messages sent recursively by CreateWindowEx.
        if (m.message!=taskbar && m.message!=WM_SETTINGCHANGE) return false;
        if (bar && bar->handle() && m.hwnd && m.hwnd==reinterpret_cast<HWND>(bar->winId())) {
            if (taskbar && m.message==taskbar)
                QTimer::singleShot(0,this,[this]{appbar.restore(0);});
            if (m.message==WM_SETTINGCHANGE && m.wParam==SPI_SETDESKWALLPAPER)
                walls.changed();
        }
        return false;
    }
};
