#pragma once
#include <cmath>

// DWM can sample live windows but rejects transforms on a HostBackdropBrush.
// Put live, inward-remapped pieces of the visible window below that brush.
// DWM performs both the copies and the final low pass. No capture session,
// display-affinity changes, screen readback or dependency on private APIs.
namespace glass {
class Optics {
    struct Piece {
        HWND source;
        RECT input, output, origin;
        bool operator==(const Piece &p) const {
            return source == p.source && EqualRect(&origin,&p.origin) &&
                   EqualRect(&input,&p.input) && EqualRect(&output,&p.output);
        }
    };
    struct Scene {
        HWND host, optics;
        bool below = false;
        RECT frame;
        struct Window { HWND hwnd; RECT area; bool desktop; };
        std::vector<Window> stack;
        static BOOL CALLBACK visit(HWND w, LPARAM value) {
            auto &s = *reinterpret_cast<Scene *>(value);
            if (w == s.host) { s.below = true; return TRUE; }
            if (!s.below || w == s.optics || !IsWindowVisible(w) || IsIconic(w)) return TRUE;
            RECT area{}, cut{};
            if (!GetWindowRect(w,&area) || !IntersectRect(&cut,&area,&s.frame)) return TRUE;
            // A resizable HWND includes invisible sizing borders. DWM
            // normally starts its thumbnail at the visible frame instead.
            RECT visible{};
            if (SUCCEEDED(DwmGetWindowAttribute(w,DWMWA_EXTENDED_FRAME_BOUNDS,&visible,sizeof visible))
                && !IsRectEmpty(&visible)) {
                area = visible;
                if (!IntersectRect(&cut,&area,&s.frame)) return TRUE;
            }
            DWORD cloaked = 0;
            if (SUCCEEDED(DwmGetWindowAttribute(w,DWMWA_CLOAKED,&cloaked,sizeof cloaked)) && cloaked)
                return TRUE;
            wchar_t name[64]{};
            GetClassNameW(w,name,64);
            const bool desktop = w == GetShellWindow() || !wcscmp(name,L"WorkerW") || !wcscmp(name,L"Progman");
            // An unsupported or partially overlapping window blocks lookup.
            // Never look through it to a lower window.
            DWORD process = 0, affinity = 0;
            GetWindowThreadProcessId(w,&process);
            const auto style = GetWindowLongPtrW(w,GWL_EXSTYLE);
            const bool reject = desktop || !process || process == GetCurrentProcessId() ||
                (style & (WS_EX_LAYERED | WS_EX_TRANSPARENT)) ||
                (GetWindowDisplayAffinity(w,&affinity) && affinity != WDA_NONE);
            s.stack.push_back({reject ? nullptr : w,area,desktop});
            return !EqualRect(&cut,&s.frame);
        }
    };
    HWND proxy = nullptr;
    std::vector<Piece> active;
    std::vector<HTHUMBNAIL> links;
    RECT last{};
    bool create() {
        if (proxy) return true;
        WNDCLASSW wc{};
        wc.hInstance = GetModuleHandleW(nullptr);
        wc.lpfnWndProc = [](HWND w, UINT m, WPARAM a, LPARAM b) -> LRESULT {
            if (m == WM_NCHITTEST) return HTTRANSPARENT;
            if (m == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
            return DefWindowProcW(w,m,a,b);
        };
        wc.lpszClassName = L"PonieShell.GlassOptics";
        if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) return false;
        proxy = CreateWindowExW(WS_EX_NOREDIRECTIONBITMAP | WS_EX_NOACTIVATE |
            WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT,wc.lpszClassName,L"",WS_POPUP,
            0,0,1,1,nullptr,nullptr,wc.hInstance,nullptr);
        return proxy != nullptr;
    }
    // Inscribe the corner patches in the actual rounded rectangle. A DWM
    // thumbnail ignores SetWindowRgn, so clipping the parent is insufficient.
    static void map(const Tile &t, RECT box, const Scene::Window &w, const RECT &frame,
                    std::vector<Piece> &plan) {
        const int radius = int(std::floor(std::min({t.radius,t.w/2,t.h/2})));
        if (radius < 2 || t.alpha < 1 || t.left > 0 || t.right > 0 || t.top > 0 || t.bottom > 0) return;
        const int cap = int(std::floor(radius/std::sqrt(2.)));
        const int margin = radius-cap;
        // material.js uses W=0.6R. The measured rest map samples 0.876W
        // at depth 0.139W. Project its radial displacement onto both axes.
        const double band = .6*radius;
        const int delta = int(std::round((.876-.139)*band/std::sqrt(2.)));
        const int edge = int(std::round(.06*band)); // foldSource at rest
        const int l=box.left, r=box.right, u=box.top, b=box.bottom;
        auto piece = [&](RECT dest, RECT source) {
            if (IsRectEmpty(&dest) || IsRectEmpty(&source) || EqualRect(&dest,&source)) return;
            OffsetRect(&source,frame.left-w.area.left,frame.top-w.area.top);
            plan.push_back({w.hwnd,source,dest,w.area});
        };
        for (int x : {l+margin, r-radius}) {
            for (int y : {u+margin, b-radius}) {
                RECT dest{x,y,x+cap,y+cap}, src=dest;
                if (x == l+margin) src.left+=delta; else src.right-=delta;
                if (y == u+margin) src.top+=delta; else src.bottom-=delta;
                piece(dest,src);
            }
        }
        const int d = int(std::floor(band));
        piece({l+radius,u,r-radius,u+d},{l+radius,u+edge,r-radius,u+d});
        piece({l+radius,b-d,r-radius,b},{l+radius,b-d,r-radius,b-edge});
        piece({l,u+radius,l+d,b-radius},{l+edge,u+radius,l+d,b-radius});
        piece({r-d,u+radius,r,b-radius},{r-d,u+radius,r-edge,b-radius});
    }

public:
    Optics() = default;
    Optics(const Optics &) = delete;
    Optics &operator=(const Optics &) = delete;
    void clear() noexcept {
        if (proxy && IsWindowVisible(proxy)) ShowWindow(proxy,SW_HIDE);
        for (auto link : links) DwmUnregisterThumbnail(link);
        links.clear();
        active.clear();
    }
    ~Optics() { clear(); if (proxy) DestroyWindow(proxy); }

    std::vector<bool> update(HWND host, RECT frame, const std::vector<Tile> &tiles) {
        Scene scene{host,proxy,false,frame,{}};
        EnumWindows(Scene::visit,reinterpret_cast<LPARAM>(&scene));
        std::vector<bool> over(tiles.size());
        std::vector<Piece> plan;
        for (size_t i=0; i<tiles.size(); ++i) {
            const auto &t = tiles[i];
            RECT box{LONG(std::ceil(t.x)),LONG(std::ceil(t.y)),
                     LONG(std::floor(t.x+t.w)),LONG(std::floor(t.y+t.h))};
            RECT bounds=box, cut{};
            OffsetRect(&bounds,frame.left,frame.top);
            for (const auto &w : scene.stack) {
                if (!IntersectRect(&cut,&bounds,&w.area)) continue;
                over[i]=!w.desktop;
                if (w.hwnd && EqualRect(&bounds,&cut)) map(t,box,w,frame,plan);
                break;
            }
        }
        if (plan.empty()) { clear(); return over; }
        if (active == plan && EqualRect(&last,&frame) && GetWindow(proxy,GW_HWNDPREV)==host) return over;
        clear();
        if (!create()) return over;
        for (const auto &p : plan) {
            HTHUMBNAIL link{};
            if (FAILED(DwmRegisterThumbnail(proxy,p.source,&link))) continue;
            SIZE size{};
            RECT input = p.input;
            if (FAILED(DwmQueryThumbnailSourceSize(link,&size))) {
                DwmUnregisterThumbnail(link);
                continue;
            }
            if (size.cx != p.origin.right-p.origin.left || size.cy != p.origin.bottom-p.origin.top) {
                RECT full{};
                if (!GetWindowRect(p.source,&full) || size.cx != full.right-full.left ||
                    size.cy != full.bottom-full.top || full.left > p.origin.left ||
                    full.top > p.origin.top || full.right < p.origin.right || full.bottom < p.origin.bottom) {
                    DwmUnregisterThumbnail(link);
                    continue;
                }
                OffsetRect(&input,p.origin.left-full.left,p.origin.top-full.top);
            }
            DWM_THUMBNAIL_PROPERTIES props{};
            props.dwFlags = DWM_TNP_RECTDESTINATION | DWM_TNP_RECTSOURCE | DWM_TNP_VISIBLE | DWM_TNP_OPACITY;
            props.rcDestination=p.output;
            props.rcSource=input;
            props.fVisible=TRUE;
            props.opacity=255;
            if (FAILED(DwmUpdateThumbnailProperties(link,&props))) { DwmUnregisterThumbnail(link); continue; }
            links.push_back(link);
        }
        if (links.empty() || !SetWindowPos(proxy,host,frame.left,frame.top,frame.right-frame.left,
                frame.bottom-frame.top,SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_SHOWWINDOW)) {
            clear();
            return over;
        }
        active.swap(plan);
        last=frame;
        return over;
    }
};
}
