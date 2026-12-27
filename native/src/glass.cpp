#ifndef NOMINMAX
#define NOMINMAX
#endif
#include "glass_host.h"
#include "glass_anchor.h"
#include "glass_optics.h"
#include <QTimer>
#include <QScreen>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QPointer>
#include <QtQml/qqml.h>
#include <memory>

namespace {
std::shared_ptr<glass::Device> device;
bool supported = false;

// DWM refreshes live content by itself. Only a change to window bounds,
// visibility or ordering requires a new mapping. No screen polling.
QTimer *sceneChanged = nullptr;
std::vector<HWINEVENTHOOK> sceneHooks;
void CALLBACK changed(HWINEVENTHOOK, DWORD event, HWND w, LONG object,
                      LONG child, DWORD, DWORD) {
    if (!sceneChanged || !w || child != CHILDID_SELF || object != OBJID_WINDOW) return;
    if (event != EVENT_OBJECT_DESTROY && (GetWindowLongPtrW(w,GWL_STYLE) & WS_CHILD)) return;
    if (!sceneChanged->isActive()) sceneChanged->start();
}
void stopScene() {
    sceneChanged = nullptr;
    for (auto h : sceneHooks) UnhookWinEvent(h);
    sceneHooks.clear();
}
void watchScene() {
    sceneChanged = new QTimer(qGuiApp);
    sceneChanged->setSingleShot(true);
    auto watch = [](DWORD first, DWORD last) {
        auto h = SetWinEventHook(first,last,nullptr,changed,0,0,WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
        if (h) sceneHooks.push_back(h);
        return h != nullptr;
    };
    if (!watch(EVENT_OBJECT_DESTROY,EVENT_OBJECT_REORDER) ||
        !watch(EVENT_OBJECT_LOCATIONCHANGE,EVENT_OBJECT_LOCATIONCHANGE) ||
        !watch(EVENT_SYSTEM_FOREGROUND,EVENT_SYSTEM_FOREGROUND) ||
        !watch(EVENT_OBJECT_CLOAKED,EVENT_OBJECT_UNCLOAKED) ||
        !watch(EVENT_SYSTEM_MINIMIZESTART,EVENT_SYSTEM_MINIMIZEEND)) stopScene();
}

// Visit registered lenses and their ancestors only. A dock clock or audio
// meter can redraw often without rebuilding a composition tree.
class Surface final : public QObject {
    QQuickWindow *owner;
    std::shared_ptr<glass::Device> shared = device;
    std::unique_ptr<glass::Host> host;
    glass::Optics optics;
    QTimer settle;
    QList<QPointer<GlassAnchor>> lenses, mapped;
    void refreshOptics() {
        if (!sceneChanged || current.empty() || !host || !IsWindowVisible(host->handle())) return;
        RECT rect{};
        if (!GetWindowRect(host->handle(),&rect) || !host->aligned(reinterpret_cast<HWND>(owner->winId()))) {
            optics.clear();
            return;
        }
        const auto over = optics.update(host->handle(),rect,current);
        for (qsizetype i=0; i<mapped.size() && size_t(i)<over.size(); ++i)
            if (mapped[i]) mapped[i]->setOverWindow(over[size_t(i)]);
    }
    std::vector<glass::Tile> current, next;
    QRect previous;
    bool failed = false;

    void collect(GlassAnchor *anchor, qreal scale) {
        auto *item = anchor->parentItem();
        if (!item || !anchor->isVisible() || item->opacity() <= 0 || item->width() <= 0) return;
        const auto bounds = item->mapRectToScene(item->boundingRect());
        QRectF cut = bounds.intersected(owner->contentItem()->boundingRect());
        qreal opacity = owner->opacity();
        for (auto *p = item->parentItem(); p && !cut.isEmpty(); p = p->parentItem()) {
            opacity *= p->opacity();
            if (p->clip()) cut = cut.intersected(p->mapRectToScene(p->boundingRect()));
        }
        if (cut.isEmpty() || opacity <= 0) return;
        const auto px = [scale](qreal n) { return float(scale*n); };
        const auto radius = item->property("corner").toReal() * bounds.width() / item->width();
        next.push_back({px(bounds.x()),px(bounds.y()),px(bounds.width()),px(bounds.height()),
            px(radius),float(std::clamp(opacity,0.,1.)),px(cut.left()-bounds.left()),
            px(cut.top()-bounds.top()),px(bounds.right()-cut.right()),px(bounds.bottom()-cut.bottom())});
    }

public:
    explicit Surface(QQuickWindow *window) : QObject(window), owner(window) {
        settle.setSingleShot(true);
        connect(&settle, &QTimer::timeout, this, &Surface::refreshOptics);
        if (sceneChanged) connect(sceneChanged,&QTimer::timeout,this,[this]{
            if (!settle.isActive()) refreshOptics();
        });
        connect(owner, &QQuickWindow::afterAnimating, this, &Surface::sync);
        connect(owner, &QWindow::visibilityChanged, this, [this](QWindow::Visibility v) {
            if (v == QWindow::Hidden || v == QWindow::Minimized) hide();
            else owner->update();
        });
        connect(owner, &QWindow::xChanged, this, &Surface::sync);
        connect(owner, &QWindow::yChanged, this, &Surface::sync);
        connect(owner, &QWindow::opacityChanged, this, &Surface::sync);
        connect(owner, &QWindow::activeChanged, this, [this] { owner->update(); });
        connect(qGuiApp, &QCoreApplication::aboutToQuit, this, &Surface::hide);
    }
    void add(GlassAnchor *lens) {
        if (!lenses.contains(lens)) lenses.push_back(lens);
        // Material selection must precede the first frame. Thumbnail mapping
        // happens later and can be absent even with a working host brush.
        lens->setBackdropAvailable(shared && !failed);
        owner->update();
    }
    void hide() {
        settle.stop();
        optics.clear();
        if (!current.empty() && host) host->hide();
        current.clear();
    }
    void sync() {
        if (failed || !shared) return;
        if (!owner->isVisible() || !owner->isExposed() || owner->visibility() == QWindow::Minimized) {
            hide();
            return;
        }
        mapped.clear();
        next.clear();
        lenses.removeIf([this](const auto &a){ return !a || a->window() != owner; });
        for (const auto &a : lenses) {
            const auto count = next.size();
            collect(a,owner->devicePixelRatio());
            if (next.size() != count) mapped.push_back(a);
        }
        if (next.empty()) { hide(); return; }
        auto hwnd = reinterpret_cast<HWND>(owner->winId());
        RECT rect{};
        POINT origin{};
        if (!GetClientRect(hwnd, &rect) || !ClientToScreen(hwnd, &origin) || IsIconic(hwnd)) {
            hide();
            return;
        }
        const QRect geometry(origin.x, origin.y, rect.right, rect.bottom);
        const bool position = previous != geometry || current.empty() || !host || !host->aligned(hwnd);
        if (!position && next == current) return;
        optics.clear();
        try {
            if (!host) {
                host = std::make_unique<glass::Host>();
                host->initialize(*shared);
            }
            host->show(*shared, hwnd, origin.x, origin.y, rect.right, rect.bottom, next, position);
            previous = geometry;
            current.swap(next);
            // Keep the normal brush during motion. Install thumbnails only
            // after two stable display intervals, never once per animation tick.
            if (sceneChanged) {
                const auto hz = owner->screen() ? owner->screen()->refreshRate() : 60.;
                settle.start(qCeil(2000. / std::max(1.,hz)));
            }
        } catch (const winrt::hresult_error &e) {
            host.reset();
            failed = true;
            const auto registered = lenses;
            for (const auto &lens : registered)
                if (lens && lens->window() == owner) lens->setBackdropAvailable(false);
            qWarning() << "Glass: native backdrop unavailable" << Qt::hex << int(e.code());
        }
    }
};
}

// Read one desktop point at the panel's resting centre when it opens.
// No desktop image, per-frame readback or persistent screen DC. Keep the
// luminance convention of WallLum.qml and let the QML palette choose ink.
qreal GlassAnchor::sampleLuminance() const {
    auto *w = window();
    auto *item = parentItem();
    if (!w || !w->isVisible() || !item || !available) return -1;
    QPointF center = item->boundingRect().center();
    for (auto *p = item; p && p != w->contentItem(); p = p->parentItem())
        center += p->position();
    const auto at = (center * w->devicePixelRatio()).toPoint();
    POINT pt{at.x(), at.y()};
    if (!ClientToScreen(reinterpret_cast<HWND>(w->winId()), &pt)) return -1;
    auto dc = GetDC(nullptr);
    if (!dc) return -1;
    const auto pixel = GetPixel(dc, pt.x, pt.y);
    ReleaseDC(nullptr, dc);
    if (pixel == CLR_INVALID) return -1;
    return (0.2126 * GetRValue(pixel) + 0.7152 * GetGValue(pixel) +
            0.0722 * GetBValue(pixel)) / 255.;
}

GlassAnchor::GlassAnchor(QQuickItem *parent) : QQuickItem(parent) {
    if (!supported) return;
    connect(this, &QQuickItem::windowChanged, this, [this](QQuickWindow *w) {
        if (!w) { setBackdropAvailable(false); return; }
        const char key[] = "_ponieBackdrop";
        auto *surface = static_cast<Surface *>(w->property(key).value<QObject *>());
        if (!surface) {
            surface = new Surface(w);
            w->setProperty(key, QVariant::fromValue<QObject *>(surface));
        }
        surface->add(this);
    });
    connect(this, &QQuickItem::visibleChanged, this, [this] { if (window()) window()->update(); });
}

void installGlassHosts() {
    qmlRegisterType<GlassAnchor>("PonieShell.Glass", 1, 0, "GlassAnchor");
    supported = QGuiApplication::platformName() == QStringLiteral("windows") &&
        QSysInfo::kernelVersion().section('.',-1).toInt() >= 22000;
    if (supported) {
        device = std::make_shared<glass::Device>();
        watchScene();
        QObject::connect(qGuiApp, &QCoreApplication::aboutToQuit, [] { stopScene(); device.reset(); });
    }
}
