#include "runtime.h"
#include "ponieshell/src/config.cxxqt.h"
#include "ponieshell/src/appbar.cxxqt.h"
#include "ponieshell/src/active.cxxqt.h"
#include "ponieshell/src/wm.cxxqt.h"
#include "ponieshell/src/controls.cxxqt.h"
#include "ponieshell/src/focus.cxxqt.h"
#include "ponieshell/src/media.cxxqt.h"
#include "ponieshell/src/stats.cxxqt.h"
#include <QBuffer>
#include <QCursor>
#include "icons.h"
#include <QJsonArray>
#include "ponieshell/src/wallpapers.cxxqt.h"
#include <QDir>
#include <QFileSystemWatcher>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QLockFile>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QScreen>
#include <QTimer>
#include <QElapsedTimer>
#include <QSet>
#include <QEvent>
#include <QStandardPaths>
#include <QImageReader>
#include <QSaveFile>
#include <QClipboard>
#include <QMimeData>
#include <QJSValue>
#include <QKeyEvent>
#include <QKeySequence>
#include <QQuickItem>
#include <QPointer>
#include <QRegularExpression>
#include <qt_windows.h>
#ifdef PONIE_UI_TESTS
#include "../tests/ui.h"
#endif

QVariant bandList(const QByteArray &bytes) {
    QVariantList levels;
    levels.reserve(bytes.size());
    for (unsigned char b:bytes) levels.append(int(b));
    return levels;
}
QVariant mapFromJson(const QString &text) {
    return QJsonDocument::fromJson(text.toUtf8()).toVariant();
}
QString asJson(const QVariant &v) {
    auto raw=QJsonDocument(QJsonArray{QJsonValue::fromVariant(v)}).toJson(QJsonDocument::Compact);
    return QString::fromUtf8(raw.mid(1,raw.size()-2));
}

// Qt's application-wide UpdateRequest filter must run on the GUI thread.
class FrameFilter final : public QObject {
    rust::Box<FramePacer> pacer = new_pacer();
    QSet<QQuickWindow *> pending;
    QSet<QQuickWindow *> tracked;
    bool installed = false;
public:
    void configure(int fps) {
        pacer->configure(fps);
        if (installed == (fps != 0)) return;
        installed = fps != 0;
        if (installed) qApp->installEventFilter(this);
        else qApp->removeEventFilter(this);
    }
    bool eventFilter(QObject *object, QEvent *event) override {
        if (event->type()!=QEvent::UpdateRequest && event->type()!=QEvent::Hide) return false;
        auto *window = qobject_cast<QQuickWindow *>(object);
        if (!window) return false;
        const auto id = reinterpret_cast<quintptr>(window);
        if (event->type()==QEvent::Hide) {
            pacer->forget(id);
            return false;
        }
        if (!tracked.contains(window)) {
            tracked.insert(window);
            connect(window, &QObject::destroyed, this, [this, window, id]{
                tracked.remove(window);
                pending.remove(window);
                pacer->forget(id);
            });
        }
        if (pending.contains(window)) return true;
        int ms = pacer->delay(id);
        if (!ms) return false;
        pending.insert(window);
        QTimer::singleShot(ms, Qt::PreciseTimer, window, [this,window] {
            pending.remove(window);
            if (window->isExposed()) {
                QEvent update(QEvent::UpdateRequest);
                QCoreApplication::sendEvent(window,&update);
            }
        });
        return true;
    }
};

QVariant primaryDisplay() {
    return QVariant::fromValue(QGuiApplication::primaryScreen());
}

QString moviesFolder() {
    return QStandardPaths::writableLocation(QStandardPaths::MoviesLocation);
}
QVariant desktopCursor() {
    const auto pt = QCursor::pos();
    return QVariantMap{{"x", pt.x()}, {"y", pt.y()}};
}
QString picturesFolder() {
    return QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
}

QStringList stringArgs(const QVariant &args) {
    const auto list = args.metaType()==QMetaType::fromType<QJSValue>()
        ? args.value<QJSValue>().toVariant().toList() : args.toList();
    QStringList strings;
    for (const auto &v : list)
        strings.append(v.typeId()==QMetaType::QUrl ? v.toUrl().toLocalFile() : v.toString());
    return strings;
}

bool readableImage(const QString &path) { return QImageReader(path).canRead(); }

// rice-walls @ f311fd2, 480x300^, centered crop, JPEG quality 82.
bool wallThumbnail(const QString &path, const QString &dest) {
    QImageReader reader(path);
    const QSize box(480,300);
    if (reader.size().isValid())
        reader.setScaledSize(reader.size().scaled(box, Qt::KeepAspectRatioByExpanding));
    const auto im = reader.read();
    if (im.isNull()) return false;
    const auto crop = im.copy((im.width()-box.width())/2, (im.height()-box.height())/2,
                              box.width(),box.height());
    QSaveFile out(dest);
    return out.open(QIODevice::WriteOnly) && crop.save(&out,"JPEG",82) && out.commit();
}

quint32 parseKey(const QString &text) {
    const auto seq = QKeySequence::fromString(text);
    return seq.count()==1 ? seq[0].toCombined() : 0;
}
static QPointer<QQuickItem> editor;
bool setEditor(const QVariant &item) {
    editor = qobject_cast<QQuickItem *>(item.value<QObject *>());
    return !editor.isNull();
}
bool editorFocused() {
    return editor && editor->hasActiveFocus() && editor->isVisible() && editor->isEnabled()
        && editor->window() && GetForegroundWindow()==reinterpret_cast<HWND>(editor->window()->winId());
}
void postEditorKey(quint32 key, quint32 mods) {
    Qt::KeyboardModifiers flags;
    if (mods & 1) flags |= Qt::AltModifier;
    if (mods & 2) flags |= Qt::ControlModifier;
    if (mods & 4) flags |= Qt::ShiftModifier;
    if (mods & 8) flags |= Qt::MetaModifier;
    if (editor) QCoreApplication::postEvent(editor,new QKeyEvent(QEvent::KeyPress,key,flags));
}

QString osName() {
    const auto build = QSysInfo::kernelVersion().section('.', -1);
    return QStringLiteral("Windows %1 (%2)").arg(build.toInt()>=22000 ? "11" : QSysInfo::productVersion(),build);
}

static QPointer<QWindow> bar;
static QPointer<QTimer> focusTimer;
void debounceWindow(bool restart) {
    if (focusTimer && (restart || !focusTimer->isActive())) focusTimer->start(60);
}
static QPointer<QWindow> spacers[3];
static QWindow *asWindow(const QVariant &v) { return qobject_cast<QWindow *>(v.value<QObject *>()); }
QString windowGeometry(const QVariant &w) {
    auto *win=asWindow(w);
    return win ? QStringLiteral("%1/%2/%3x%4").arg(win->x()).arg(win->y()).arg(win->width()).arg(win->height()) : QString();
}
bool atCursor(int x,int y) {return QCursor::pos()==QPoint(x,y);}
quintptr windowHandle(const QVariant &v) { auto w=asWindow(v); return w ? w->winId() : 0; }
double windowScale(const QVariant &v) { auto w=asWindow(v); return w ? w->devicePixelRatio() : 1; }
void bindBar(const QVariant &w) { bar=asWindow(w); }
QVariant mainBar() { return QVariant::fromValue(bar.data()); }
QVariant spacer(const QVariant &w,int n) {
    if (n<0 || n>=3 || !asWindow(w)) return {};
    if (!spacers[n]) spacers[n]=new QWindow(asWindow(w)->screen());
    return QVariant::fromValue(spacers[n].data());
}
void resetSpacers(bool destroy) {
    for (auto &s:spacers) {
        if (!s) continue;
        if (destroy) { s->destroy(); s->deleteLater(); s.clear(); }
        else if (bar && bar->screen()) {
            s->setScreen(bar->screen());
            s->setPosition(bar->screen()->geometry().topLeft());
        }
    }
}
void setMask(const QVariant &w,int x,int y,int width,int height) {
    QRegion mask(x,y,width,height);
    if (auto win=asWindow(w); win && win->mask()!=mask) win->setMask(mask);
}
void maskBar(int depth,bool bottom,bool overflow) {
    if (!bar) return;
    QRegion mask;
    if (depth<=0) mask=QRegion(-1,-1,1,1);
    else if (!overflow) mask=QRegion(0,bottom ? bar->height()-depth : 0,bar->width(),depth);
    if (bar->mask()!=mask) bar->setMask(mask);
}

QString kernelVersion() { return QSysInfo::kernelVersion(); }
QString qtVersion() { return QString::fromLatin1(qVersion()); }
void copyText(const QString &text) { QGuiApplication::clipboard()->setText(text); }
void copyRecording(const QString &file) {
    auto *mime = new QMimeData;
    mime->setUrls({QUrl::fromLocalFile(file)});
    QGuiApplication::clipboard()->setMimeData(mime);
}
bool trashRecording(const QString &file) { return QFile::moveToTrash(file); }

#include "shell_windows.h"
#include "frozen.h"

// Qt messages may contain URLs, notifications or user-entered text. Only
// persist source coordinates, diagnostic categories and recognized errors.
static QtMessageHandler previousHandler = nullptr;
static void diagnosticMessage(QtMsgType type, const QMessageLogContext &context, const QString &message) {
    if (type == QtWarningMsg || type == QtCriticalMsg || type == QtFatalMsg) {
        static const QRegularExpression source(
            R"(([A-Za-z_][A-Za-z0-9_]*\.qml)(?::\d+){0,2})");
        static const QRegularExpression reason(
            R"(\b(ReferenceError|TypeError|SyntaxError|RangeError|Binding loop detected|Cannot assign|Unable to assign|Cannot read property|Cannot load|Cannot open|Failed to load component|Failed to create|No such file or directory|is not a type|is not installed|is not a function|is not defined|Cannot find font directory|device lost|DXGI_ERROR_[A-Z_]+|0x[0-9a-fA-F]{8})\b)");
        const auto origin = source.match(QString::fromUtf8(context.file)).captured();
        const auto file = origin.isEmpty() ? source.match(message).captured() : origin;
        const QString level = type == QtFatalMsg ? "fatal" : type == QtCriticalMsg ? "critical" : "warning";
        const auto entry = QStringLiteral("qt %1 category=%2 source=%3 line=%4 reason=%5")
            .arg(level, QString::fromUtf8(context.category).left(64), file)
            .arg(context.line).arg(reason.match(message).captured());
        // A single broken binding can warn on every frame.
        static thread_local QString lastWarning;
        static thread_local QElapsedTimer lastWrite;
        if (type != QtWarningMsg || lastWarning != entry || !lastWrite.isValid() || lastWrite.hasExpired(10000)) {
            qt_diagnostic(entry);
            lastWarning = entry;
            lastWrite.start();
        }
    }
    if (previousHandler) previousHandler(type, context, message);
}
namespace {
QMutex artMutex;
QImage art;
class MediaArt final:public QQuickImageProvider {
public:
    MediaArt(): QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &,QSize *size,const QSize &requested) override {
        QImage im;
        {QMutexLocker guard(&artMutex);im=art;}
        if (size) *size=im.size();
        if (requested.width()>0 && requested.width()<im.width())
            im=im.scaledToWidth(requested.width(),Qt::SmoothTransformation);
        return im;
    }
};
}
void setCover(const QImage &image) { QMutexLocker guard(&artMutex);art=image; }
QImage decodeCover(const QByteArray &bytes) {
    QBuffer data;
    data.setData(bytes);
    data.open(QIODevice::ReadOnly);
    QImageReader reader(&data);
    const auto size=reader.size();
    if (size.isValid() && qMax(size.width(),size.height())>256)
        reader.setScaledSize(size.scaled(256,256,Qt::KeepAspectRatio));
    return reader.read();
}
#ifdef PONIE_UI_TESTS
static bool testPlatform() {
    if (QGuiApplication::platformName()=="offscreen") return true;
    wchar_t desktop[256]={};
    const auto expected=qEnvironmentVariable("PONIE_TEST_DESKTOP");
    return expected.startsWith("PonieShell-Test-") && GetUserObjectInformationW(
        GetThreadDesktop(GetCurrentThreadId()),UOI_NAME,desktop,sizeof desktop,nullptr)
        && QString::fromWCharArray(desktop)==expected;
}
#include "../tests/overview.h"
#include "../tests/shell.h"
#endif
#ifdef PONIE_MEASURE
#include "../tests/live.h"
#include "../tests/shell.h"
#endif

#ifndef PONIE_UI_TESTS
// Keep toast delivery and history enabled for UserNotificationListener.
// IQuietHoursSettings is optional and undocumented. Only use its first two
// methods (https://gist.github.com/riverar/085d98ffb1343e92225a10817109b2e3).
namespace {
struct QuietHours : IUnknown {
    virtual HRESULT STDMETHODCALLTYPE get_UserSelectedProfile(LPWSTR *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_UserSelectedProfile(LPCWSTR) = 0;
};

class WindowsBanners final : public QObject {
    bool active = false;
    bool ownsProfile = false;

    static bool switchProfile(bool quiet) {
        static constexpr GUID clsid = {0xf53321fa,0x34f8,0x4b7f,{0xb9,0xa3,0x36,0x18,0x77,0xcb,0x94,0xcf}};
        static constexpr GUID iid = {0x6bff4732,0x81ec,0x4ffb,{0xae,0x67,0xb6,0xc1,0xbc,0x29,0x63,0x1f}};
        constexpr auto normal = L"Microsoft.QuietHoursProfile.Unrestricted";
        constexpr auto priority = L"Microsoft.QuietHoursProfile.PriorityOnly";
        QuietHours *settings = nullptr;
        if (FAILED(CoCreateInstance(clsid,nullptr,CLSCTX_ALL,iid,reinterpret_cast<void **>(&settings)))) {
            qt_diagnostic(QStringLiteral("Windows quiet hours unavailable"));
            return false;
        }
        LPWSTR current = nullptr;
        const auto cleanup = qScopeGuard([&]{ CoTaskMemFree(current); settings->Release(); });
        if (FAILED(settings->get_UserSelectedProfile(&current)) || !current) return false;
        // Never change an existing quiet profile or undo a manual change.
        if (wcscmp(current,quiet ? normal : priority) != 0) return false;
        if (FAILED(settings->put_UserSelectedProfile(quiet ? priority : normal))) {
            qt_diagnostic(QStringLiteral("Windows quiet hours change failed"));
            return false;
        }
        qt_diagnostic(quiet ? QStringLiteral("Windows banners quiet") : QStringLiteral("Windows banners restored"));
        return true;
    }
public:
    void sync(bool enabled) {
        if (enabled == active) return;
        active = enabled;
        if (active) ownsProfile = switchProfile(true);
        else if (ownsProfile) {
            switchProfile(false);
            ownsProfile = false;
        }
    }
    ~WindowsBanners() override { sync(false); }
};
}
#endif

void installGlassHosts();

static int shell(const QString &qml,Config &config,Launcher &launcher,Wallpapers &walls,const QJsonObject &options) {
    qt_diagnostic(QStringLiteral("shell initializing services"));
    qGuiApp->setQuitOnLastWindowClosed(false);
    AppBar appbar;
    ActiveWindow active;
    Wm wm;
    Stats stats;
    Power power;
    Audio audio;
    Media media;
    Notifications notifications;
    Capture capture;
    ShellWindows windows(config,walls,appbar,active);
    Settings settings(qml,config,launcher,&active);
    QTimer powerTimer,statTimer,firstSample,wallTimer,fallback;
    firstSample.setSingleShot(true);
    QObject::connect(&firstSample,&QTimer::timeout,&stats,&Stats::sample);
    QObject::connect(&statTimer,&QTimer::timeout,&stats,&Stats::sample);
    QObject::connect(&stats,&Stats::activeChanged,&statTimer,[&]{
        if (stats.getActive()) {
            stats.sample();
            firstSample.start(300);
            statTimer.start(2000);
        } else {
            firstSample.stop();
            statTimer.stop();
            stats.inactive();
        }
    });
    QObject::connect(&powerTimer,&QTimer::timeout,&power,&Power::refresh);
    QObject::connect(&power,&Power::delayed,&power,[&](QString action,int ms){
        QTimer::singleShot(ms,&power,[&,action]{power.dispatch(action);});
    });
    QObject::connect(&wallTimer,&QTimer::timeout,&walls,&Wallpapers::tick);
    QObject::connect(&fallback,&QTimer::timeout,&notifications,&Notifications::refresh);
    QObject::connect(&notifications,&Notifications::pollingChanged,&fallback,[&]{
        if (notifications.getPolling()) fallback.start(2000);
        else fallback.stop();
    });
    auto reg=[](const char *name,auto *object) {
        qmlRegisterSingletonInstance("PonieShell.Backend",1,0,name,object);
    };
    reg("ConfigBackend",&config);
    reg("LauncherBackend",&launcher);
    reg("AppBarBackend",&appbar);
    reg("WmBackend",&wm);
    reg("ActiveWindowBackend",&active);
    reg("PowerBackend",&power);
    reg("StatsBackend",&stats);
    reg("AudioBackend",&audio);
    reg("MediaBackend",&media);
    reg("NotificationBackend",&notifications);
    reg("CaptureBackend",&capture);
    QQmlApplicationEngine engine;
    engine.addImageProvider("winicon",new WinIcons);
    engine.addImageProvider("mediaart",new MediaArt);
    engine.addImageProvider("frozen",new FrozenScreen);
    engine.addImportPath(qml);
    const auto cleanup=qScopeGuard([&]{
        windows.stop();
        audio.stop();
        media.stop();
        notifications.stop();
        appbar.cleanup();
        wm.stop();
        power.stop();
    });
    stats.setup();
    power.start();
    powerTimer.start(15000);
#ifdef PONIE_UI_TESTS
    const auto out=qEnvironmentVariable("PONIE_TEST_OUTPUT");
    if (out.isEmpty() || !testPlatform() ||
        QDir(config.directory()).canonicalPath()!=QDir(out+"/rice").canonicalPath()) return 20;
    media.setData(QVariantMap());
    notifications.setItems(QVariantList());
    active.setWindows(QVariantList());
#else
    if (QGuiApplication::platformName()!="windows") return 20;
    QObject::connect(&config,&Config::captureRequested,&capture,[&](bool full){
        capture.setCopyShots(config.copy_shots());
        capture.capture(full);
    });
    windows.start();
    media.start();
    notifications.start();
#endif
    audio.start();
    wm.start();
    qt_diagnostic(QStringLiteral("shell loading Shell.qml"));
    engine.load(QUrl::fromLocalFile(qml+"/Shell.qml"));
    auto *root=engine.rootObjects().value(0);
    if (!root) return 1;
    windows.bind(root);
#ifndef PONIE_UI_TESTS
    WindowsBanners banners;
    auto syncBanners = [&] {
        banners.sync(notifications.getAvailable()
            && config.getCcConfig().toMap().value("engine").toString() == "shell"
            && config.getNotifyConfig().toMap().value("quiet_windows",true).toBool());
    };
    QObject::connect(&notifications,&Notifications::availableChanged,&banners,syncBanners);
    QObject::connect(&config,&Config::ccChanged,&banners,syncBanners);
    QObject::connect(&config,&Config::notifyChanged,&banners,syncBanners);
    syncBanners();
#endif
    qt_diagnostic(QStringLiteral("shell ready"));
#ifdef PONIE_MEASURE
    if (qEnvironmentVariableIsSet("PONIE_MEASURE_PANELS")) {
        const auto dir=qEnvironmentVariable("PONIE_MEASURE");
        if(dir.isEmpty() || QDir(config.directory()).canonicalPath()!=QDir(dir+"/rice").canonicalPath()) return 20;
        testShell(root,config,settings,audio,dir);
    } else runMeasurement(root,config,wm);
#endif
#ifdef PONIE_UI_TESTS
    if (qEnvironmentVariableIsSet("PONIE_TEST_SHELL")) testShell(root,config,settings,audio,out);
#endif
#ifndef PONIE_UI_TESTS
    wallTimer.start(15000);
#endif
    QTimer::singleShot(0,&engine,[&]{
        for (auto name:{"Overview","Launcher","ControlCenter","IslandCardWindow","PowerMenu","BarPop","VolumeMenu","Snip",
                        "settings/Settings","settings/HomePage","settings/MotionPage"})
            warmQml(&engine,qml+"/"+name+".qml");
    });
    if (options.value("autostart").toBool() && !SetPriorityClass(GetCurrentProcess(),NORMAL_PRIORITY_CLASS))
        qWarning()<<"Could not restore process priority";
    const auto tab=options.value("island").toString();
    const auto delay=options.value("delay").toInt(1200);
    if (!tab.isEmpty()) QTimer::singleShot(qMax(300,delay/2),root,[tab]{
        if (bar) if (auto *isl=bar->findChild<QObject *>("isl"))
            QMetaObject::invokeMethod(isl,"openInfo",Q_ARG(QVariant,tab),Q_ARG(QVariant,false));
    });
    const auto shot=options.value("shot").toString();
    if (options.contains("exit")) QTimer::singleShot(qMax(100,options.value("exit").toInt()),qGuiApp,&QCoreApplication::quit);
    if (!shot.isEmpty()) QTimer::singleShot(qMax(200,delay),root,[&]{
        QDir().mkpath(QFileInfo(shot).absolutePath());
#ifdef PONIE_UI_TESTS
        auto *quick=qobject_cast<QQuickWindow *>(bar.data());
        bool ok=quick && quick->grabWindow().save(shot,"PNG");
#else
        const int h=bar && tab.isEmpty()?qMax(90,bar->height()+20):440;
        bool ok=bar && qGuiApp->primaryScreen()->grabWindow(0,0,0,bar->width(),h).save(shot,"PNG");
#endif
        if (!options.contains("exit")) qGuiApp->exit(ok?0:1);
    });
    return qGuiApp->exec();
}

int run(const QString &qml, const QString &page,const QString &args) {
    const auto options=QJsonDocument::fromJson(args.toUtf8()).object();
    QElapsedTimer elapsed;
    elapsed.start();
    int argc = 1;
    char name[] = "PonieShell";
    char *argv[] = {name, nullptr};
    QLockFile lock(QDir::temp().filePath("PonieShell.AppBar.lock"));
    lock.setStaleLockTime(0);
    if (!lock.tryLock(0)) {
        if (!page.isEmpty() && lock.error()==QLockFile::LockFailedError)
            return request_settings(page) ? 0 : 1;
        fprintf(stderr, "PonieShell lock error %d\n", int(lock.error()));
        return 1;
    }
    start_diagnostics(page.isEmpty());
    previousHandler = qInstallMessageHandler(diagnosticMessage);
    const auto restoreHandler = qScopeGuard([] { qInstallMessageHandler(previousHandler); });
    qt_diagnostic(QStringLiteral("qt=%1 windows=%2 autostart=%3")
        .arg(qtVersion(), kernelVersion()).arg(options.value("autostart").toBool()));
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);
    // A separate short Win32 timer for every widget can exhaust the pool of
    // precise timers. Coalesce queued requests and leave pacing to vsync/Look.
    if (!qEnvironmentVariableIsSet("QT_QPA_UPDATE_IDLE_TIME"))
        qputenv("QT_QPA_UPDATE_IDLE_TIME","0");
    QGuiApplication app(argc, argv);
    QObject::connect(&app, &QCoreApplication::aboutToQuit, [] {
        qt_diagnostic(QStringLiteral("qt quitting"));
    });
    QObject::connect(&app, &QGuiApplication::focusWindowChanged, [](QWindow *window) {
        if (window) qt_diagnostic(QStringLiteral("focus ") + window->metaObject()->className());
    });
    app.setOrganizationName(name);
    app.setApplicationName(name);
    for (const auto &[family, file] : std::initializer_list<std::pair<QString, QString>>{
             {"JetBrainsMono Nerd Font", "JetBrainsMonoNerdFont-Regular.ttf"},
             {"Material Symbols Rounded", "MaterialSymbolsRounded.ttf"}}) {
        if (!QFontDatabase::families().contains(family) &&
            QFontDatabase::addApplicationFont(qml + "/fonts/" + file) < 0)
            qWarning() << "Missing font" << family;
    }
    FrameFilter filter;
    Config config;
    QObject::connect(&config, &Config::updateReady, &app, &QCoreApplication::quit, Qt::QueuedConnection);
    QObject::connect(&config,&Config::delayed_capture,&config,[&]{
        QTimer::singleShot(450,&config,[&]{config.captureRequested(false);});
    });
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &config, &Config::stop_keys);
    const auto keyCleanup = qScopeGuard([&]{ config.stop_keys(); });
    ProfileService profiles;
    Focus focus;
    focus.load();
    config.setFocusTimer(QVariant::fromValue(static_cast<QObject *>(&focus)));
    QObject::connect(&focus,&Focus::dnd,&config,&Config::setDnd);
    Launcher launcher;
    launcher.setup(qml);
    QFileSystemWatcher programs;
    QObject::connect(&programs,&QFileSystemWatcher::directoryChanged,&launcher,&Launcher::refresh);
    QObject::connect(&launcher,&Launcher::watched,&programs,[&](const QString &dirs){
        QSet<QString> next;
        for (const auto &dir:QJsonDocument::fromJson(dirs.toUtf8()).array()) next.insert(dir.toString());
        const auto current=programs.directories();
        const QSet<QString> prev(current.cbegin(),current.cend());
        if (!(next-prev).isEmpty()) programs.addPaths((next-prev).values());
        if (!(prev-next).isEmpty()) programs.removePaths((prev-next).values());
    });
    QObject::connect(&launcher,&Launcher::deferred,&launcher,[&](quint64 id,quint32 pid,QString text){
        QTimer::singleShot(250,&launcher,[&,id,pid,text]{launcher.deliver(id,pid,text);});
    });
    Wallpapers walls;
    config.setWallpapers(QVariant::fromValue(static_cast<QObject *>(&walls)));
    walls.reload();
    QObject::connect(&profiles, &ProfileService::wallRestored, &walls, &Wallpapers::restore);
    config.setProfiles(QVariant::fromValue(static_cast<QObject *>(&profiles)));
    QObject::connect(&profiles, &ProfileService::switchingChanged, &config, [&]{
        if (!profiles.getSwitching()) { walls.reload(); config.reload(); }
    });
    QObject::connect(&config, &Config::animationFpsChanged, &filter, [&]{
        filter.configure(config.getAnimationFps());
    });
    if (!config.reload()) {
        qt_diagnostic(QStringLiteral("profile load failed"));
        return 1;
    }
    QFileSystemWatcher watcher;
    QDir cache(command_path());
    QFileSystemWatcher commands;
    auto armCommands = [&] {
        if (!commands.directories().contains(cache.path())) commands.addPath(cache.path());
        const auto watched=commands.files();
        for (const auto &name:cache.entryList({"barpop-open","launcher-open","power-open","cc-open","settings-show","weather.json"},QDir::Files)) {
            auto path=cache.filePath(name);
            if (!watched.contains(path)) commands.addPath(path);
        }
    };
    config.commands({},true);
    armCommands();
    QObject::connect(&commands,&QFileSystemWatcher::fileChanged,&config,[&](const QString &path){
        armCommands();
        config.commands(QFileInfo(path).fileName(),false);
    });
    QObject::connect(&commands,&QFileSystemWatcher::directoryChanged,&config,[&]{
        armCommands();
        config.commands({},false);
    });
    QTimer debounce;
    debounce.setSingleShot(true);
    debounce.setInterval(80);
    auto watch = [&] {
        QDir profile(config.directory());
        if (!watcher.directories().contains(profile.path())) watcher.addPath(profile.path());
        const auto files = watcher.files();
        for (const auto &file : profile.entryList({"*.json", "color-mode", "note.txt", "walls-view"}, QDir::Files)) {
            auto path = profile.filePath(file);
            if (!files.contains(path)) watcher.addPath(path);
        }
    };
    watch();
    QObject::connect(&watcher, &QFileSystemWatcher::fileChanged, &debounce, [&] { debounce.start(); });
    QObject::connect(&watcher, &QFileSystemWatcher::directoryChanged, &debounce, [&] { debounce.start(); });
    QObject::connect(&debounce, &QTimer::timeout, &config, [&] {
        watch();
        if (!profiles.getSwitching()) {
            walls.reload();
            qt_diagnostic(config.reload() ? QStringLiteral("profile reloaded") : QStringLiteral("profile reload failed"));
        }
    });
    QObject::connect(&app, &QGuiApplication::primaryScreenChanged, &config, [&] { config.reload(); });
    qmlRegisterModule("PonieShell.Backend", 1, 0);
    installGlassHosts();
#ifdef PONIE_UI_TESTS
    if (qEnvironmentVariableIsSet("PONIE_TEST_OVERVIEW")) return testOverview(qml,config);
#endif
    if (page.isEmpty()) {
        config.restore_cursor();
        return shell(qml,config,launcher,walls,options);
    }
    const auto loadStart = elapsed.nsecsElapsed();
    Settings settings(qml,config,launcher,nullptr);
    auto *window=settings.show(page);
    if (!window) return 1;
    const auto shot=options.value("shot").toString();
    if (!shot.isEmpty()) QTimer::singleShot(1200,window,[&]{
        QDir().mkpath(QFileInfo(shot).absolutePath());
        app.exit(window->grabWindow().save(shot,"PNG")?0:1);
    });
#ifdef PONIE_UI_TESTS
    testSettings(window, config, elapsed, loadStart);
#endif
    return app.exec();
}
