//! Physical work area reservations matching backend/appbar.py and Bar.qml.
use cxx_qt::CxxQtType;
use cxx_qt_lib::{QString, QVariant};
use std::pin::Pin;
use windows_sys::Win32::{
    Foundation::RECT,
    Graphics::Gdi::*,
    UI::{Shell::*, WindowsAndMessaging::*},
};

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
        include!("ponieshell/src/runtime.h");
        fn windowHandle(w: &QVariant) -> usize;
        fn windowScale(w: &QVariant) -> f64;
        fn bindBar(w: &QVariant);
        fn mainBar() -> QVariant;
        fn spacer(w: &QVariant, n: i32) -> QVariant;
        fn resetSpacers(destroy: bool);
        fn setMask(w: &QVariant, x: i32, y: i32, width: i32, height: i32);
        fn maskBar(depth: i32, bottom: bool, overflow: bool);
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(f64, dock_inset, cxx_name = "dockInset")]
        type AppBar = super::AppBarRust;
        #[qinvokable]
        fn bind(self: Pin<&mut AppBar>, window: &QVariant);
        #[qinvokable]
        #[cxx_name = "setReservation"]
        fn set_reservation(self: Pin<&mut AppBar>, edge: &QString, depth: f64, on: bool);
        #[qinvokable]
        #[cxx_name = "reserveWindow"]
        fn reserve_window(
            self: Pin<&mut AppBar>,
            name: &QString,
            window: &QVariant,
            edge: &QString,
            depth: f64,
        );
        #[qinvokable]
        #[cxx_name = "releaseWindow"]
        fn release_window(self: Pin<&mut AppBar>, name: &QString);
        #[qinvokable]
        #[cxx_name = "dockMask"]
        fn dock_mask(self: &AppBar, w: &QVariant, x: f64, y: f64, width: f64, height: f64);
        #[qinvokable]
        #[cxx_name = "repaintDock"]
        fn repaint_dock(self: &AppBar, w: &QVariant);
        #[qinvokable]
        #[cxx_name = "frameEdges"]
        fn frame_edges(self: Pin<&mut AppBar>, window: &QVariant, bottom: bool, depth: f64);
        #[qinvokable]
        #[cxx_name = "setInputDepth"]
        fn set_input_depth(self: &AppBar, depth: f64, bottom: bool, overflow: bool);
        #[qinvokable]
        #[cxx_name = "configurePopupWindow"]
        fn configure_popup_window(self: &AppBar, id: i32, focus: bool);
        #[qinvokable]
        fn restore(self: Pin<&mut AppBar>, scale: f64);
        #[qinvokable]
        fn cleanup(self: Pin<&mut AppBar>);
    }
}

pub fn style(id: usize, no_activate: bool) {
    if id == 0 || cfg!(feature = "ui-tests") {
        return;
    }
    unsafe {
        let hwnd = id as _;
        let mut ex = (GetWindowLongPtrW(hwnd, GWL_EXSTYLE) | WS_EX_TOOLWINDOW as isize)
            & !(WS_EX_APPWINDOW as isize);
        if no_activate {
            ex |= WS_EX_NOACTIVATE as isize
        } else {
            ex &= !(WS_EX_NOACTIVATE as isize)
        }
        SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex);
        SetWindowPos(
            hwnd,
            HWND_TOPMOST,
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_FRAMECHANGED,
        );
    }
}
pub fn monitor(id: usize) -> RECT {
    unsafe {
        let mut info = MONITORINFO {
            cbSize: size_of::<MONITORINFO>() as _,
            ..Default::default()
        };
        if GetMonitorInfoW(
            MonitorFromWindow(id as _, MONITOR_DEFAULTTOPRIMARY),
            &mut info,
        ) != 0
        {
            info.rcMonitor
        } else {
            RECT {
                left: 0,
                top: 0,
                right: GetSystemMetrics(SM_CXSCREEN),
                bottom: GetSystemMetrics(SM_CYSCREEN),
            }
        }
    }
}
fn edge(key: &QString) -> u32 {
    match key.to_string().as_str() {
        "left" => ABE_LEFT,
        "right" => ABE_RIGHT,
        "bottom" => ABE_BOTTOM,
        _ => ABE_TOP,
    }
}
fn sized(mut r: RECT, edge: u32, px: i32) -> RECT {
    match edge {
        ABE_LEFT => r.right = r.left + px,
        ABE_RIGHT => r.left = r.right - px,
        ABE_BOTTOM => r.top = r.bottom - px,
        _ => r.bottom = r.top + px,
    };
    r
}
#[derive(Clone, Copy, PartialEq)]
struct Request {
    edge: u32,
    depth: f64,
    dpr: f64,
}
#[derive(Default)]
struct Reservation {
    name: String,
    id: usize,
    request: Option<Request>,
    registered: Option<(u32, i32)>,
    inset: f64,
}
trait Explorer {
    fn message(&mut self, kind: u32, d: &mut APPBARDATA) -> bool;
    fn screen(&self, id: usize) -> RECT;
    fn callback(&self) -> u32;
    fn attach(&self, id: usize);
}
struct Shell;
impl Explorer for Shell {
    fn message(&mut self, kind: u32, d: &mut APPBARDATA) -> bool {
        if cfg!(feature = "ui-tests") {
            return true;
        }
        unsafe { SHAppBarMessage(kind, d) != 0 }
    }
    fn screen(&self, id: usize) -> RECT {
        monitor(id)
    }
    fn callback(&self) -> u32 {
        unsafe { RegisterWindowMessageW(windows_sys::w!("PonieShellAppBarMsg")) }
    }
    fn attach(&self, id: usize) {
        style(id, true)
    }
}
impl Reservation {
    fn data(&self) -> APPBARDATA {
        APPBARDATA {
            cbSize: size_of::<APPBARDATA>() as _,
            hWnd: self.id as _,
            ..Default::default()
        }
    }
    fn clear(&mut self, s: &mut impl Explorer) {
        self.request = None;
        self.inset = 0.;
        if self.registered.take().is_some() {
            s.message(ABM_REMOVE, &mut self.data());
        }
    }
    fn update(&mut self, s: &mut impl Explorer, request: Option<Request>) {
        if self.id == 0 {
            return;
        }
        self.request = request;
        let Some(Request { edge, depth, dpr }) = request else {
            return self.clear(s);
        };
        let px = ((depth * dpr).round_ties_even() as i32).max(1);
        if self.registered == Some((edge, px)) {
            return;
        }
        if self.registered.is_none() {
            let mut reg = self.data();
            reg.uCallbackMessage = s.callback();
            if !s.message(ABM_NEW, &mut reg) {
                eprintln!("AppBar registration failed for {}", self.name);
                return;
            }
        }
        let m = s.screen(self.id);
        let mut d = self.data();
        d.uEdge = edge;
        d.rc = sized(m, edge, px);
        s.message(ABM_QUERYPOS, &mut d);
        d.rc = sized(d.rc, edge, px);
        s.message(ABM_SETPOS, &mut d);
        self.registered = Some((edge, px));
        self.inset = match edge {
            ABE_LEFT => d.rc.left - m.left,
            ABE_RIGHT => m.right - d.rc.right,
            ABE_BOTTOM => m.bottom - d.rc.bottom,
            _ => d.rc.top - m.top,
        } as f64
            / dpr;
    }
}
#[derive(Default)]
pub struct AppBarRust {
    dock_inset: f64,
    bars: Vec<Reservation>,
}
impl AppBarRust {
    fn attach(&mut self, s: &mut impl Explorer, name: &str, id: usize) -> usize {
        let i = self
            .bars
            .iter()
            .position(|b| b.name == name)
            .unwrap_or_else(|| {
                self.bars.push(Reservation {
                    name: name.into(),
                    ..Default::default()
                });
                self.bars.len() - 1
            });
        let b = &mut self.bars[i];
        if id != 0 && id != b.id {
            b.clear(s);
            b.id = id;
            s.attach(id)
        }
        i
    }
    fn reserve(&mut self, s: &mut impl Explorer, name: &str, id: usize, r: Request) {
        let i = self.attach(s, name, id);
        let req = (r.depth > 0.).then_some(r);
        let old = self.bars[i].request;
        let pending = self
            .bars
            .iter_mut()
            .find(|b| b.name == "dock")
            .and_then(|b| {
                let d = b.request?;
                if name != "dock"
                    && old != req
                    && (d.edge == r.edge || old.is_some_and(|o| d.edge == o.edge))
                {
                    b.clear(s);
                    Some(d)
                } else {
                    None
                }
            });
        self.bars[i].update(s, req);
        if let Some(d) = pending {
            self.bars
                .iter_mut()
                .find(|b| b.name == "dock")
                .unwrap()
                .update(s, Some(d))
        }
    }
    // Three spacer HWNDs cover the edges not occupied by the actual bar.
    fn frame_sides(&self, bottom: bool) -> [&'static str; 3] {
        let side = self
            .bars
            .iter()
            .find(|bar| bar.name == "vertical")
            .and_then(|bar| bar.request)
            .map(|request| request.edge);
        match side {
            Some(ABE_LEFT) => ["top", "bottom", "right"],
            Some(ABE_RIGHT) => ["top", "bottom", "left"],
            _ => ["left", "right", if bottom { "top" } else { "bottom" }],
        }
    }
    fn restore_all(&mut self, s: &mut impl Explorer, dpr: f64) {
        let mut pending: Vec<_> = self
            .bars
            .iter()
            .enumerate()
            .filter_map(|(i, b)| Some((i, b.request?)))
            .collect();
        pending.sort_by_key(|(i, _)| match self.bars[*i].name.as_str() {
            "main" => 0,
            "dock" => 2,
            _ => 1,
        });
        for (i, _) in pending.iter().rev() {
            self.bars[*i].clear(s)
        }
        for (i, mut r) in pending {
            if dpr > 0. {
                r.dpr = dpr
            }
            self.bars[i].update(s, Some(r))
        }
    }
}
impl ffi::AppBar {
    fn sync(self: Pin<&mut Self>) {
        let v = self
            .bars
            .iter()
            .find(|b| b.name == "dock")
            .map_or(0., |b| b.inset);
        self.set_dock_inset(v)
    }
    fn bind(self: Pin<&mut Self>, w: &QVariant) {
        ffi::bindBar(w);
        self.rust_mut()
            .attach(&mut Shell, "main", ffi::windowHandle(w));
    }
    fn set_reservation(self: Pin<&mut Self>, edge: &QString, depth: f64, on: bool) {
        self.reserve_window(
            &QString::from("main"),
            &ffi::mainBar(),
            edge,
            if on { depth } else { 0. },
        );
    }
    fn reserve_window(
        mut self: Pin<&mut Self>,
        name: &QString,
        w: &QVariant,
        e: &QString,
        depth: f64,
    ) {
        let id = ffi::windowHandle(w);
        if id == 0 {
            return;
        }
        self.as_mut().rust_mut().reserve(
            &mut Shell,
            &name.to_string(),
            id,
            Request {
                edge: edge(e),
                depth,
                dpr: ffi::windowScale(w),
            },
        );
        self.sync()
    }
    fn release_window(mut self: Pin<&mut Self>, name: &QString) {
        let name = name.to_string();
        if let Some(mut req) = self
            .bars
            .iter()
            .find(|b| b.name == name)
            .and_then(|b| b.request)
        {
            req.depth = 0.;
            self.as_mut().rust_mut().reserve(&mut Shell, &name, 0, req);
            self.sync()
        }
    }
    fn dock_mask(&self, w: &QVariant, x: f64, y: f64, width: f64, height: f64) {
        let [x, y, width, height] = [x, y, width, height].map(|v| v.round_ties_even() as i32);
        ffi::setMask(w, x, y, width, height)
    }
    fn repaint_dock(&self, w: &QVariant) {
        // Queue WM_PAINT without erasing, activating or synchronously reentering Qt.
        // A null HWND would invalidate every window on the desktop.
        let id = ffi::windowHandle(w);
        if id != 0 && self.bars.iter().any(|b| b.name == "dock" && b.id == id) {
            unsafe { InvalidateRect(id as _, std::ptr::null(), 0) };
        }
    }
    fn frame_edges(mut self: Pin<&mut Self>, w: &QVariant, bottom: bool, depth: f64) {
        let edges = self.frame_sides(bottom);
        for (i, e) in edges.iter().enumerate() {
            let name = QString::from(format!("frame{i}"));
            if depth == 0. {
                self.as_mut().release_window(&name)
            } else {
                self.as_mut().reserve_window(
                    &name,
                    &ffi::spacer(w, i as i32),
                    &QString::from(*e),
                    depth,
                )
            }
        }
        if depth == 0. {
            ffi::resetSpacers(true)
        }
    }
    fn set_input_depth(&self, depth: f64, bottom: bool, overflow: bool) {
        ffi::maskBar(depth.round_ties_even() as i32, bottom, overflow)
    }
    fn configure_popup_window(&self, id: i32, focus: bool) {
        style(id as u32 as usize, !focus)
    }
    fn restore(mut self: Pin<&mut Self>, scale: f64) {
        if scale > 0. {
            ffi::resetSpacers(false)
        }
        self.as_mut().rust_mut().restore_all(&mut Shell, scale);
        self.sync()
    }
    fn cleanup(mut self: Pin<&mut Self>) {
        for bar in self.as_mut().rust_mut().bars.iter_mut().rev() {
            bar.clear(&mut Shell)
        }
        ffi::resetSpacers(true);
        self.sync()
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[derive(Default)]
    struct Sim {
        log: Vec<(u32, usize)>,
        fail: bool,
    }
    impl Explorer for Sim {
        fn message(&mut self, kind: u32, d: &mut APPBARDATA) -> bool {
            self.log.push((kind, d.hWnd as usize));
            if kind == ABM_QUERYPOS {
                d.rc.top += 24
            }
            !(kind == ABM_NEW && self.fail)
        }
        fn screen(&self, _: usize) -> RECT {
            RECT {
                left: -3840,
                top: 0,
                right: 0,
                bottom: 2160,
            }
        }
        fn callback(&self) -> u32 {
            10
        }
        fn attach(&self, _: usize) {}
    }
    #[test]
    fn frame_tracks_the_reserved_side_and_releases_it() {
        let mut a = AppBarRust::default();
        let mut s = Sim::default();
        let mut req = Request {
            edge: ABE_LEFT,
            depth: 36.,
            dpr: 1.5,
        };
        assert_eq!(a.frame_sides(false), ["left", "right", "bottom"]);
        a.reserve(&mut s, "vertical", 2, req);
        assert_eq!(a.frame_sides(false), ["top", "bottom", "right"]);
        req.edge = ABE_RIGHT;
        a.reserve(&mut s, "vertical", 2, req);
        assert_eq!(a.frame_sides(false), ["top", "bottom", "left"]);
        req.depth = 0.;
        a.reserve(&mut s, "vertical", 2, req);
        assert_eq!(a.frame_sides(true), ["left", "right", "top"]);
    }
    #[test]
    fn explorer_restart_and_dpi() {
        let mut a = AppBarRust::default();
        let mut s = Sim {
            fail: true,
            ..Default::default()
        };
        let r = Request {
            edge: ABE_TOP,
            depth: 35.,
            dpr: 1.5,
        };
        a.reserve(&mut s, "main", 1, r);
        assert!(a.bars[0].registered.is_none());
        s.fail = false;
        a.restore_all(&mut s, 0.);
        assert_eq!(a.bars[0].registered, Some((ABE_TOP, 52)));
        a.reserve(&mut s, "dock", 2, r);
        assert_eq!(a.bars[1].inset, 16.);
        s.log.clear();
        a.reserve(&mut s, "main", 1, r);
        assert!(s.log.is_empty());
        a.reserve(&mut s, "main", 1, Request { depth: 36., ..r });
        assert_eq!(s.log[0], (ABM_REMOVE, 2));
        assert_eq!(s.log.last(), Some(&(ABM_SETPOS, 2)));
        s.log.clear();
        a.restore_all(&mut s, 2.);
        assert_eq!(s.log[..3], [(ABM_REMOVE, 2), (ABM_REMOVE, 1), (ABM_NEW, 1)]);
        assert_eq!(a.bars[0].registered, Some((ABE_TOP, 72)));
        assert_eq!(a.bars[1].inset, 12.);
        for b in &mut a.bars {
            b.clear(&mut s);
            b.clear(&mut s)
        }
        assert!(a
            .bars
            .iter()
            .all(|b| b.request.is_none() && b.registered.is_none()));
    }
}
