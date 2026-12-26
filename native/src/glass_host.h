#pragma once

// Windows 11 compositor-backed glass. Qt 6 already owns the lower
// DirectComposition target of its transparent HWND. Use a nonactivating
// visual host directly below it for the system backdrop, never screen capture.
#include <windows.h>
#include <dwmapi.h>
#include <DispatcherQueue.h>
#include <windows.ui.composition.interop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.System.h>
#include <winrt/Windows.UI.Composition.h>
#include <winrt/Windows.UI.Composition.Desktop.h>
#include <algorithm>
#include <vector>

namespace glass {
namespace comp = winrt::Windows::UI::Composition;
namespace sys = winrt::Windows::System;
struct Tile {
    float x, y, w, h, radius, alpha = 1;
    float left = 0, top = 0, right = 0, bottom = 0;
    bool operator==(const Tile &t) const {
        return x == t.x && y == t.y && w == t.w && h == t.h && radius == t.radius &&
               alpha == t.alpha && left == t.left && top == t.top && right == t.right && bottom == t.bottom;
    }
};

// One queue and compositor per GUI thread. Closing one popup must not
// invalidate the backdrop of a sibling window.
struct Device {
    sys::DispatcherQueueController queue{nullptr};
    comp::Compositor compositor{nullptr};
    comp::CompositionBackdropBrush brush{nullptr};

    void ensure() {
        if (brush) return;
        if (!sys::DispatcherQueue::GetForCurrentThread()) {
            DispatcherQueueOptions options{sizeof(options), DQTYPE_THREAD_CURRENT, DQTAT_COM_NONE};
            winrt::check_hresult(CreateDispatcherQueueController(options,
                reinterpret_cast<PDISPATCHERQUEUECONTROLLER*>(winrt::put_abi(queue))));
        }
        compositor = comp::Compositor();
        brush = compositor.CreateHostBackdropBrush();
    }
};

class Host {
    struct Layer {
        comp::ContainerVisual holder;
        comp::SpriteVisual sprite;
        comp::CompositionRoundedRectangleGeometry shape;
        comp::InsetClip clip;
    };
    HWND window = nullptr;
    comp::Desktop::DesktopWindowTarget target{nullptr};
    comp::ContainerVisual group{nullptr};
    std::vector<Layer> layers;
    static LRESULT CALLBACK proc(HWND hwnd, UINT message, WPARAM wp, LPARAM lp) {
        if (message == WM_NCHITTEST) return HTTRANSPARENT;
        if (message == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
        if (message == WM_ERASEBKGND) return 1;
        return DefWindowProcW(hwnd, message, wp, lp);
    }

public:
    Host() = default;
    Host(const Host&) = delete;
    Host& operator=(const Host&) = delete;

    void initialize(Device &device) {
        WNDCLASSW wc{};
        wc.hInstance = GetModuleHandleW(nullptr);
        wc.lpfnWndProc = proc;
        wc.lpszClassName = L"PonieShell.GlassHost";
        if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS)
            winrt::throw_last_error();
        window = CreateWindowExW(WS_EX_NOREDIRECTIONBITMAP | WS_EX_NOACTIVATE |
            WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT, wc.lpszClassName, L"", WS_POPUP,
            0, 0, 1, 1, nullptr, nullptr, wc.hInstance, nullptr);
        if (!window) winrt::throw_last_error();
        const BOOL enabled = TRUE;
        winrt::check_hresult(DwmSetWindowAttribute(window, DWMWA_USE_HOSTBACKDROPBRUSH,
            &enabled, sizeof(enabled)));
        device.ensure();
        auto &compositor = device.compositor;
        using Interop = ABI::Windows::UI::Composition::Desktop::ICompositorDesktopInterop;
        winrt::check_hresult(compositor.as<Interop>()->CreateDesktopWindowTarget(window, FALSE,
            reinterpret_cast<ABI::Windows::UI::Composition::Desktop::IDesktopWindowTarget**>(
                winrt::put_abi(target))));
        group = compositor.CreateContainerVisual();
        target.Root(group);
    }

    void hide() noexcept {
        if (window && IsWindowVisible(window)) ShowWindow(window, SW_HIDE);
    }
    HWND handle() const { return window; }
    bool aligned(HWND above) const {
        return IsWindowVisible(window) && GetWindow(window, GW_HWNDPREV) == above;
    }

    void show(Device &device, HWND above, int x, int y, int width, int height,
              const std::vector<Tile> &tiles, bool position) {
        auto &compositor = device.compositor;
        group.Size({float(width),float(height)});
        while (layers.size() > tiles.size()) {
            group.Children().Remove(layers.back().holder);
            layers.pop_back();
        }
        while (layers.size() < tiles.size()) {
            auto shape = compositor.CreateRoundedRectangleGeometry();
            auto sprite = compositor.CreateSpriteVisual();
            sprite.Brush(device.brush);
            sprite.Clip(compositor.CreateGeometricClip(shape));
            auto holder = compositor.CreateContainerVisual();
            auto clip = compositor.CreateInsetClip();
            holder.Clip(clip);
            holder.Children().InsertAtTop(sprite);
            group.Children().InsertAtTop(holder);
            layers.push_back({holder, sprite, shape, clip});
        }
        for (size_t i = 0; i < tiles.size(); ++i) {
            auto &l = layers[i];
            const auto &t = tiles[i];
            l.shape.Size({t.w,t.h});
            l.shape.CornerRadius({t.radius,t.radius});
            l.sprite.Size({t.w,t.h});
            l.holder.Offset({t.x,t.y,0});
            l.holder.Size({t.w,t.h});
            l.holder.Opacity(t.alpha);
            l.clip.LeftInset(t.left);
            l.clip.TopInset(t.top);
            l.clip.RightInset(t.right);
            l.clip.BottomInset(t.bottom);
        }
        if (position && !SetWindowPos(window, above, x, y, width, height,
            SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_SHOWWINDOW))
            winrt::throw_last_error();
    }

    ~Host() {
        hide();
        target = nullptr;
        layers.clear();
        group = nullptr;
        if (window) DestroyWindow(window);
    }
};
}
