//! Komorebi and DWM bridge. Only the initial overview snapshot crosses Qt as
//! a map. Animation samples use an integer handle and the final physical rect.
use crate::{
    ipc,
    komorebi::{self, State},
    win,
    worker::Worker,
};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QString, QVariant};
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    pin::Pin,
    ptr::{null, null_mut},
    time::Instant,
};
use windows_sys::Win32::{
    Foundation::*, Graphics::Dwm::*, System::Registry::*, UI::WindowsAndMessaging::*,
};

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
        include!("ponieshell/src/runtime.h");
        fn atCursor(x: i32, y: i32) -> bool;
        fn windowGeometry(w: &QVariant) -> QString;
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(QString, name)]
        #[qproperty(i32, focused_id, cxx_name = "focusedId")]
        #[qproperty(i32, total_workspaces, cxx_name = "totalWorkspaces")]
        #[qproperty(i32, tick)]
        #[qproperty(bool, tiled)]
        #[qproperty(i32, reserved_until, cxx_name = "reservedUntil")]
        type Wm = super::WmRust;
        #[qsignal]
        #[cxx_name = "stateChanged"]
        fn state_changed(self: Pin<&mut Wm>);
        #[qsignal]
        #[cxx_name = "previewSelected"]
        fn preview_selected(self: Pin<&mut Wm>, positions: QVariant);
        #[qsignal]
        #[cxx_name = "previewMoved"]
        fn preview_moved(self: Pin<&mut Wm>, ok: bool);
        #[qsignal]
        #[cxx_name = "overviewReady"]
        fn overview_ready(self: Pin<&mut Wm>, refresh: bool);
        #[qinvokable]
        fn start(self: Pin<&mut Wm>);
        #[qinvokable]
        fn stop(self: Pin<&mut Wm>);
        #[qinvokable]
        fn refresh(self: Pin<&mut Wm>);
        #[qinvokable]
        fn occupied(self: &Wm, n: i32) -> bool;
        #[qinvokable]
        #[cxx_name = "maxWs"]
        fn max_ws(self: &Wm, min: i32) -> i32;
        #[qinvokable]
        #[cxx_name = "goWs"]
        fn go_ws(self: Pin<&mut Wm>, target: &QVariant, min: i32);
        #[qinvokable]
        #[cxx_name = "atCorner"]
        fn at_corner(self: &Wm, x: i32, y: i32) -> bool;
        #[qinvokable]
        #[cxx_name = "overviewTimeMs"]
        fn time_ms(self: &Wm) -> f64;
        #[qinvokable]
        #[cxx_name = "requestOverview"]
        fn request_overview(self: Pin<&mut Wm>, refresh: bool);
        #[qinvokable]
        #[cxx_name = "overviewWallpaper"]
        fn overview_wallpaper(self: &Wm, x: i32, y: i32, width: i32, height: i32) -> QString;
        #[qinvokable]
        #[cxx_name = "beginOverview"]
        fn begin_overview(self: Pin<&mut Wm>, window: &QVariant) -> QVariant;
        #[qinvokable]
        #[cxx_name = "movePreview"]
        fn move_preview(self: Pin<&mut Wm>, src: i32, dest: i32, id: i32) -> bool;
        #[qinvokable]
        #[cxx_name = "closePreview"]
        fn close_preview(self: &Wm, id: i32);
        #[qinvokable]
        #[cxx_name = "placePreview"]
        fn place_preview(
            self: Pin<&mut Wm>,
            id: i32,
            x: i32,
            y: i32,
            w: i32,
            h: i32,
            visible: bool,
            opacity: f64,
        );
        #[qinvokable]
        #[cxx_name = "releaseOverview"]
        fn release_overview(self: Pin<&mut Wm>);
        #[qinvokable]
        #[cxx_name = "selectPreview"]
        fn select_preview(self: Pin<&mut Wm>, index: i32, id: i32);
        #[qinvokable]
        #[cxx_name = "focusPreview"]
        fn focus_preview(self: &Wm, id: i32) -> bool;
    }
    impl cxx_qt::Threading for Wm {}
}
type Rect = (i32, i32, i32, i32, u8);
struct Preview {
    handle: isize,
    pid: u32,
    last: Option<Rect>,
}
impl Drop for Preview {
    fn drop(&mut self) {
        if self.handle != 0 {
            unsafe {
                DwmUnregisterThumbnail(self.handle);
            }
        }
    }
}
impl Preview {
    fn attach(dest: usize, id: i32, exe: &Value) -> Option<Self> {
        let pid = win::pid(hwnd(id));
        if pid == 0 {
            return None;
        }
        let mut handle = 0;
        // Keep the selectable HWND and its PID, but never ask DWM for a
        // live Genshin surface (including a cloaked game on another workspace).
        if !komorebi::genshin(exe) {
            unsafe {
                DwmRegisterThumbnail(dest as _, hwnd(id) as _, &mut handle);
            }
            #[cfg(any(feature = "ui-tests", feature = "measure"))]
            eprintln!("DWM attached {}", handle != 0);
        }
        let p = Self {
            handle,
            pid,
            last: None,
        };
        (win::pid(hwnd(id)) == pid).then_some(p)
    }
    fn place(&mut self, rect: Option<Rect>) {
        if self.handle == 0 || self.last == rect {
            return;
        }
        let (x, y, w, h, a) = rect.unwrap_or_default();
        let props = DWM_THUMBNAIL_PROPERTIES {
            dwFlags: DWM_TNP_RECTDESTINATION | DWM_TNP_VISIBLE | DWM_TNP_OPACITY,
            rcDestination: RECT {
                left: x,
                top: y,
                right: x.saturating_add(w),
                bottom: y.saturating_add(h),
            },
            opacity: a,
            fVisible: rect.is_some().into(),
            ..Default::default()
        };
        if unsafe { DwmUpdateThumbnailProperties(self.handle, &props) } == 0 {
            #[cfg(any(feature = "ui-tests", feature = "measure"))]
            if self.last.is_none() && rect.is_some() {
                eprintln!("DWM visible");
            }
            self.last = rect
        }
    }
}
fn hwnd(id: i32) -> usize {
    id as u32 as usize
}

fn revision() -> u64 {
    unsafe {
        let mut k = null_mut();
        if RegOpenKeyExW(
            HKEY_CURRENT_USER,
            windows_sys::w!(r"Control Panel\Desktop"),
            0,
            KEY_READ,
            &mut k,
        ) != 0
        {
            return 0;
        }
        let mut t = FILETIME::default();
        RegQueryInfoKeyW(
            k,
            null_mut(),
            null_mut(),
            null(),
            null_mut(),
            null_mut(),
            null_mut(),
            null_mut(),
            null_mut(),
            null_mut(),
            null_mut(),
            &mut t,
        );
        RegCloseKey(k);
        (t.dwHighDateTime as u64) << 32 | t.dwLowDateTime as u64
    }
}
fn variant(v: Value) -> QVariant {
    crate::config::ffi::mapFromJson(&QString::from(v.to_string()))
}
/// Frozen with the DWM thumbnails. Subscription updates may already describe
/// a different monitor or different physical slots than the ones on screen.
struct OverviewTargets {
    count: usize,
    guard: Option<Value>,
}
impl OverviewTargets {
    fn from(monitor: &Value, protocol: u64, count: usize) -> Option<Self> {
        let guard = match protocol {
            0 => None,
            1 => {
                let monitor_id = monitor["id"].as_i64()?;
                // Keep even hidden gaps and the unprojected tail. The WM
                // compares this exact sequence under the command lock.
                let ids = monitor["workspaces"]["elements"].as_array()?.iter()
                    .map(|ws| ws["workspace_id"].as_str().filter(|s| !s.is_empty()))
                    .collect::<Option<Vec<_>>>()?;
                if ids.len() < count || ids.iter().collect::<std::collections::HashSet<_>>().len() != ids.len() {
                    return None;
                }
                Some(json!({"monitor_id":monitor_id,"workspace_ids":ids}))
            }
            _ => return None,
        };
        Some(Self { count, guard })
    }

    fn move_command(&self, src: i32, dst: i32, hwnd: i32, pid: u32) -> Option<Value> {
        if src == dst || src as usize >= self.count || dst as usize >= self.count || hwnd == 0 || pid == 0 {
            return None;
        }
        Some(match &self.guard {
            Some(guard) => json!({"type":"MoveWorkspacePreviewChecked","content":[src,dst,hwnd,pid,guard]}),
            None => json!({"type":"MoveWorkspacePreview","content":[src,dst,hwnd,pid]}),
        })
    }

    fn select_command(&self, index: i32, hwnd: i32, pid: Option<u32>) -> Option<Value> {
        if index as usize >= self.count {
            return None;
        }
        // A vanished thumbnail is not a request to focus an empty workspace.
        let pid = if hwnd == 0 { 0 } else { pid.filter(|&p| p != 0)? };
        Some(match &self.guard {
            Some(guard) => json!({"type":"FocusWorkspacePreviewChecked","content":[index,hwnd,pid,guard]}),
            None => json!({"type":"FocusWorkspacePreview","content":[index,hwnd]}),
        })
    }
}
struct Snapshot {
    state: State,
    targets: OverviewTargets,
    spaces: Vec<Vec<Value>>,
    width: i64,
    height: i64,
    active: usize,
    revision: u64,
}
impl Snapshot {
    fn from(data: &Value) -> Option<Self> {
        let ring = &data["monitors"];
        let m = ring["elements"].get(ring["focused"].as_u64()? as usize)?;
        let state = komorebi::parse(data);
        let mut spaces = komorebi::overview_layout(m)?;
        spaces.truncate(state.reachable() as usize);
        Some(Self {
            targets: OverviewTargets::from(m, state.protocol, spaces.len())?,
            state,
            spaces,
            width: m["size"]["right"].as_i64()?,
            height: m["size"]["bottom"].as_i64()?,
            active: m["workspaces"]["focused"].as_u64()? as usize,
            revision: revision(),
        })
    }
}

// Older Komorebi versions can still append a spare without compaction.
pub(crate) fn ensure_spare(data: &Value) -> Option<()> {
    let (monitor, m) = komorebi::focused_monitor(data)?;
    let state = komorebi::parse(data);
    if state.spare() <= state.total {
        return Some(());
    }
    let last = state.total as usize - 1;
    let layout = &m["workspaces"]["elements"][last]["layout"]["Default"];
    ipc::request(
        &json!({"type":"EnsureWorkspaces","content":[monitor,state.spare()]}),
        false,
        1000,
    )?;
    if layout.is_string() {
        ipc::request(
            &json!({"type":"WorkspaceLayout","content":[monitor,last+1,layout]}),
            false,
            1000,
        )?;
    }
    Some(())
}

// Komorebi would resize an F11 window to a scrolling column on activation.
// Own only the tiling override we actually applied to the empty destination.
pub(crate) struct RestoreTiling(usize, usize, Option<(usize, u32)>);
impl Drop for RestoreTiling {
    fn drop(&mut self) {
        let msg = if let Some((hwnd, pid)) = self.2 {
            json!({"type":"FullscreenTiling","content":[self.0,hwnd,pid,true]})
        } else {
            json!({"type":"WorkspaceTiling","content":[self.0,self.1,true]})
        };
        ipc::request(&msg, false, 1000);
    }
}

pub(crate) fn separate(id: usize, pid: u32, game: bool) -> Option<RestoreTiling> {
    if pid == 0 || cfg!(feature = "ui-tests") {
        return None;
    }
    let read = || ipc::request(&json!({"type":"State"}), true, 1000);
    let mut data = read()?;
    let state = komorebi::parse(&data);
    if state.spare() > state.total {
        ensure_spare(&data)?;
        data = read()?;
    }
    let (src, dst) = komorebi::isolation(&data, id)?;
    let (monitor, m) = komorebi::focused_monitor(&data)?;
    let follow = win::foreground() == Some((id, pid));
    let eligible = if game {
        komorebi::game(&data) == Some(id)
    } else {
        follow && crate::active::full(id)
    };
    if !eligible || win::pid(id) != pid {
        return None;
    }
    if ipc::request(
        &json!({"type":"MoveWorkspacePreview","content":[src,dst,id,pid]}),
        true,
        1200,
    ) != Some(json!(true))
        || !follow
        || win::pid(id) != pid
    {
        return None;
    }
    let target = &m["workspaces"]["elements"][dst];
    let restore = if game || target["tile"] != true {
        None
    } else if target.get("fullscreen_owner").is_some() {
        ipc::request(
            &json!({"type":"FullscreenTiling","content":[monitor,id,pid,false]}),
            true,
            1000,
        )
        .filter(|v| *v == true)
        .map(|_| RestoreTiling(monitor, dst, Some((id, pid))))
    } else {
        ipc::request(
            &json!({"type":"WorkspaceTiling","content":[monitor,dst,false]}),
            false,
            1000,
        )
        .map(|_| RestoreTiling(monitor, dst, None))
    };
    ipc::request(
        &json!({"type":"FocusWorkspacePreview","content":[dst,id]}),
        true,
        1200,
    );
    restore
}
pub struct WmRust {
    name: QString,
    focused_id: i32,
    total_workspaces: i32,
    tick: i32,
    tiled: bool,
    reserved_until: i32,
    state: State,
    last_go: Option<Instant>,
    clock: Instant,
    pipe: Option<ipc::Subscriber>,
    worker: Worker,
    pending_cleanup: Option<usize>,
    previews: HashMap<i32, Preview>,
    preview_targets: Option<OverviewTargets>,
    snapshot: Option<Snapshot>,
    serial: u64,
    running: bool,
    #[cfg(feature = "ui-tests")]
    reject_selection: bool,
}
impl Default for WmRust {
    fn default() -> Self {
        Self {
            name: QString::from("komorebi"),
            focused_id: 1,
            total_workspaces: 4,
            tick: 0,
            tiled: false,
            reserved_until: 0,
            state: State {
                protocol: 0,
                reserved: 0,
                focused: 1,
                total: 4,
                tiled: false,
                occupied: vec![],
                monitors: 0,
            },
            last_go: None,
            clock: Instant::now(),
            pipe: None,
            worker: Worker::default(),
            pending_cleanup: None,
            previews: HashMap::new(),
            preview_targets: None,
            snapshot: None,
            serial: 0,
            running: false,
            #[cfg(feature = "ui-tests")]
            reject_selection: std::env::var_os("PONIE_TEST_REJECT_SELECTION").is_some(),
        }
    }
}
fn clean_up_workspaces(worker: &mut Worker, monitor: usize) {
    worker.submit(move || {
        ipc::request(
            &json!({"type":"CleanUpWorkspaces","content":monitor}),
            false,
            1000,
        );
    });
}

impl ffi::Wm {
    fn apply(mut self: Pin<&mut Self>, state: State) {
        if self.tick > 0 && self.state == state {
            return;
        }
        let tick = self.tick.wrapping_add(1);
        crate::config::diagnostic(&format!(
            "workspace focus={} total={} has_tiled_windows={} monitors={}",
            state.focused, state.total, state.tiled, state.monitors
        ));
        self.as_mut().rust_mut().state = state.clone();
        self.as_mut().set_reserved_until(state.reserved);
        self.as_mut().set_total_workspaces(state.total);
        self.as_mut().set_tiled(state.tiled);
        // WsStrip.place() checks fi < count on the focusedId change.
        // Publish maxWs and occupancy first, even when a spare just became active.
        self.as_mut().set_tick(tick);
        self.as_mut().set_focused_id(state.focused);
        self.state_changed();
    }
    fn overview_wallpaper(&self, x: i32, y: i32, width: i32, height: i32) -> QString {
        QString::from(format!(
            "image://frozen/wallpaper/{x}/{y}/{width}x{height}-{}",
            revision()
        ))
    }

    fn start(mut self: Pin<&mut Self>) {
        #[cfg(feature = "ui-tests")]
        if std::env::var_os("PONIE_TEST_OUTPUT").is_some() {
            self.rust_mut().running = true;
            return;
        }
        if self.running {
            return;
        }
        let thread = self.qt_thread();
        let mut previous = None;
        let mut rules = crate::workspace_tools::Observer::default();
        let mut timers = crate::worker::Timers::default();
        let pipe = ipc::Subscriber::start(move |data, connected| {
            let state = komorebi::parse(&data);
            rules.observe(&data, connected).schedule(&mut timers);
            let cleanup = komorebi::focused_monitor(&data)
                .filter(|(_, m)| {
                    m["workspaces"]["elements"][0].get("fullscreen_owner").is_some()
                        && state.needs_cleanup()
                })
                .map(|(monitor, _)| monitor);
            if connected { previous = None; }
            if previous.as_ref() == Some(&state) {
                return;
            }
            let extend = state.spare() > state.total
                && previous
                    .as_ref()
                    .is_none_or(|p: &State| p.spare() <= p.total || p.total != state.total);
            previous = Some(state.clone());
            let _ = thread.queue(move |mut s| {
                if s.running {
                    if extend {
                        s.as_mut().rust_mut().worker.submit(move || {
                            ensure_spare(&data);
                        });
                    }
                    if let Some(monitor) = cleanup {
                        if s.previews.is_empty() && s.snapshot.is_none() {
                            clean_up_workspaces(&mut s.as_mut().rust_mut().worker, monitor);
                        } else {
                            // A drag still refers to the indices in this snapshot.
                            s.as_mut().rust_mut().pending_cleanup = Some(monitor);
                        }
                    }
                    s.apply(state)
                }
            });
        });
        if pipe.is_none() {
            crate::config::diagnostic("komorebi subscriber start failed");
            eprintln!("Cannot start KomorebiPipe");
        }
        // Direct requests still work if the subscription could not start.
        self.as_mut().rust_mut().pipe = pipe;
        self.rust_mut().running = true
    }
    fn stop(mut self: Pin<&mut Self>) {
        self.as_mut().release_overview();
        let mut s = self.rust_mut();
        s.running = false;
        s.pipe.take();
    }
    fn refresh(self: Pin<&mut Self>) {
        let thread = self.qt_thread();
        let tick = self.tick;
        self.rust_mut().worker.submit(move || {
            if let Some(data) = ipc::request(&json!({"type":"State","content":null}), true, 1000) {
                let next = komorebi::parse(&data);
                let _ = thread.queue(move |s| {
                    if s.running && s.tick == tick {
                        s.apply(next)
                    }
                });
            }
        });
    }
    fn occupied(&self, n: i32) -> bool {
        self.state
            .occupied
            .get((n as usize).wrapping_sub(1))
            .copied()
            .unwrap_or(false)
    }
    fn max_ws(&self, min: i32) -> i32 {
        // Wm.qml @ f311fd2: the bar's minimum is independent of Overview.
        self.state.max_ws(min)
    }
    fn go_ws(mut self: Pin<&mut Self>, target: &QVariant, min: i32) {
        let raw = crate::config::ffi::asJson(target).to_string();
        let mut last = self.last_go;
        if let Some(v) = self
            .state
            .go(raw.trim_matches('"'), min, &mut last, Instant::now())
        {
            self.as_mut().rust_mut().last_go = last;
            self.rust_mut().worker.submit(move || {
                ipc::request(&v, false, 1200);
            });
        }
    }
    fn at_corner(&self, x: i32, y: i32) -> bool {
        ffi::atCursor(x, y)
    }
    fn time_ms(&self) -> f64 {
        self.clock.elapsed().as_secs_f64() * 1000.
    }
    fn request_overview(mut self: Pin<&mut Self>, refresh: bool) {
        if !refresh {
            crate::config::diagnostic("overview requested");
        }
        let serial = self.serial.wrapping_add(1);
        let tick = self.tick;
        self.as_mut().rust_mut().serial = serial;
        let thread = self.qt_thread();
        if !self.as_mut().rust_mut().worker.submit(move || {
            let read = || ipc::request(&json!({"type":"State"}), true, 1200);
            let next = read().and_then(|data| {
                // The first window on the spare can arrive just before the
                // subscriber creates its successor. Only expose real targets.
                let state = komorebi::parse(&data);
                if state.spare() > state.total && ensure_spare(&data).is_some() {
                    if let Some(updated) = read().and_then(|v| Snapshot::from(&v)) {
                        return Some(updated);
                    }
                }
                Snapshot::from(&data)
            });
            let _ = thread.queue(move |mut s| {
                if s.serial != serial {
                    return;
                }
                // A subscription update can overtake this worker's State reply.
                // Never roll the bar back to the earlier focus.
                if let Some(snapshot) = &next {
                    if s.tick == tick {
                        s.as_mut().apply(snapshot.state.clone());
                    }
                } else {
                    crate::config::diagnostic("overview snapshot unavailable");
                }
                s.as_mut().rust_mut().snapshot = next;
                s.overview_ready(refresh)
            });
        }) {
            self.overview_ready(refresh)
        }
    }
    fn begin_overview(mut self: Pin<&mut Self>, window: &QVariant) -> QVariant {
        let Some(mut next) = self.as_mut().rust_mut().snapshot.take() else {
            return variant(json!({}));
        };
        let dest = crate::appbar::ffi::windowHandle(window);
        if dest == 0 {
            return variant(json!({}));
        }
        self.as_mut().rust_mut().previews.clear();
        self.as_mut().rust_mut().serial = self.serial.wrapping_add(1);
        let wallpaper = format!(
            "image://frozen/wallpaper/{}-{}",
            ffi::windowGeometry(window),
            next.revision
        );
        let mut s = self.rust_mut();
        let ids = next.targets.guard.as_ref().map(|v| v["workspace_ids"].clone());
        s.preview_targets = Some(next.targets);
        for space in &mut next.spaces {
            space.retain(|tile| {
                let Some(id) = tile["hwnd"].as_i64().map(|id| id as i32) else {
                    return false;
                };
                if let Some(p) = Preview::attach(dest, id, &tile["cls"]) {
                    s.previews.insert(id, p);
                    true
                } else {
                    false
                }
            })
        }
        variant(
            json!({"active":next.active,"spaces":next.spaces,"width":next.width,"height":next.height,
                "wallpaper":wallpaper,"workspaceIds":ids,"occupied":next.state.occupied,
                "reservedUntil":next.state.reserved}),
        )
    }
    fn owner(&self, id: i32) -> Option<u32> {
        self.previews
            .get(&id)
            .map(|p| p.pid)
            .filter(|p| *p != 0 && *p == win::pid(hwnd(id)))
    }
    fn move_preview(self: Pin<&mut Self>, src: i32, dest: i32, id: i32) -> bool {
        let Some(pid) = self.owner(id) else {
            return false;
        };
        let Some(command) = self.preview_targets.as_ref()
            .and_then(|targets| targets.move_command(src, dest, id, pid)) else {
            return false;
        };
        let thread = self.qt_thread();
        self.rust_mut().worker.submit(move || {
            let ok = ipc::request(&command, true, 1200) == Some(json!(true));
            let _ = thread.queue(move |s| {
                if s.running {
                    s.preview_moved(ok)
                }
            });
        })
    }
    fn close_preview(&self, id: i32) {
        if self.owner(id).is_some() {
            unsafe {
                PostMessageW(hwnd(id) as _, WM_CLOSE, 0, 0);
            }
        }
    }
    #[allow(clippy::too_many_arguments)]
    fn place_preview(
        self: Pin<&mut Self>,
        id: i32,
        x: i32,
        y: i32,
        w: i32,
        h: i32,
        visible: bool,
        opacity: f64,
    ) {
        if let Some(p) = self.rust_mut().previews.get_mut(&id) {
            let alpha = (255. * opacity.clamp(0., 1.)).round_ties_even() as u8;
            p.place(visible.then_some((x, y, w, h, alpha)));
        }
    }
    fn release_overview(self: Pin<&mut Self>) {
        let mut s = self.rust_mut();
        if !s.previews.is_empty() || s.snapshot.is_some() {
            crate::config::diagnostic("overview released");
        }
        s.previews.clear();
        s.preview_targets = None;
        s.snapshot = None;
        if let Some(monitor) = s.pending_cleanup.take() {
            clean_up_workspaces(&mut s.worker, monitor);
        }
        s.serial = s.serial.wrapping_add(1)
    }
    fn select_preview(mut self: Pin<&mut Self>, index: i32, id: i32) {
        let Some(command) = self.preview_targets.as_ref()
            .and_then(|targets| targets.select_command(index, id, self.owner(id))) else {
            self.preview_selected(variant(json!({"stale":true})));
            return;
        };
        let thread = self.qt_thread();
        #[cfg(feature = "ui-tests")]
        if std::mem::take(&mut self.as_mut().rust_mut().reject_selection) {
            self.as_mut().rust_mut().worker = Worker::disconnected();
        }
        #[cfg(feature = "measure")]
        let posted = Instant::now();
        if !self.as_mut().rust_mut().worker.submit(move || {
            #[cfg(feature = "measure")]
            let queued = posted.elapsed().as_nanos();
            // Never retry a stale index through FocusWorkspaceNumber. On
            // timeout the original command could already have been applied.
            let targets = match ipc::request(&command, true, 1200) {
                Some(v) if v.is_object() => v,
                Some(Value::Bool(false)) => json!({"stale":true}),
                _ => json!({"unavailable":true}),
            };
            #[cfg(feature = "measure")]
            let reply = posted.elapsed().as_nanos();
            let _ = thread.queue(move |s| {
                #[cfg(feature = "measure")]
                eprintln!(
                    "focus_timing {queued} {reply} {}",
                    posted.elapsed().as_nanos()
                );
                if s.running {
                    s.preview_selected(variant(targets))
                }
            });
            #[cfg(feature = "measure")]
            eprintln!("focus_queued {}", posted.elapsed().as_nanos());
        }) {
            // Same completion as an unavailable IPC endpoint. Overview has
            // already stopped the frame clock and is waiting for this signal.
            self.preview_selected(variant(json!({"unavailable":true})));
        }
    }
    fn focus_preview(&self, id: i32) -> bool {
        if self.owner(id).is_none() {
            return true;
        }
        let handle = hwnd(id) as HWND;
        unsafe {
            let mut cloaked = 0u32;
            DwmGetWindowAttribute(
                handle,
                DWMWA_CLOAKED as _,
                (&mut cloaked as *mut u32).cast(),
                4,
            );
            if cloaked != 0 || IsWindowVisible(handle) == 0 {
                return false;
            }
            if GetForegroundWindow() != handle {
                SetForegroundWindow(handle);
            }
        }
        true
    }
}

#[cfg(test)]
mod dwm_tests {
    use super::*;
    #[test]
    fn overview_frozen_guard_keeps_hidden_and_truncated_physical_slots() {
        let mut data = json!({"ponie_protocol":1,"monitors":{"focused":0,"elements":[{
            "id":17,"size":{"left":0,"top":0,"right":1920,"bottom":1080},
            "workspaces":{"focused":0,"elements":[
                {"workspace_id":"a","reserved":true},{"workspace_id":"b","reserved":true},
                {"workspace_id":"c","reserved":true,"pinned":true},
                {"workspace_id":"d"},{"workspace_id":"e"}
            ]}
        }]}});
        let snapshot = Snapshot::from(&data).unwrap();
        assert_eq!(snapshot.spaces.len(), 4);
        data["monitors"]["elements"][0]["workspaces"]["elements"][2]["workspace_id"] = json!("z");
        let guard = json!({"monitor_id":17,"workspace_ids":["a","b","c","d","e"]});
        let targets = snapshot.targets;
        assert_eq!(targets.move_command(0, 2, 42, 123).unwrap(),
            json!({"type":"MoveWorkspacePreviewChecked","content":[0,2,42,123,guard]}));
        assert_eq!(targets.select_command(2, 42, Some(123)).unwrap(),
            json!({"type":"FocusWorkspacePreviewChecked","content":[2,42,123,guard]}));
        assert_eq!(targets.select_command(2, 0, None).unwrap()["content"], json!([2,0,0,guard]));
        assert!(targets.select_command(4, 0, None).is_none());
        assert!(targets.select_command(-1, 0, None).is_none());
        assert!(targets.select_command(2, 42, None).is_none());
        assert!(targets.move_command(0, 4, 42, 123).is_none());
        assert!(targets.move_command(0, 1, 42, 0).is_none());
    }

    #[test]
    fn overview_invalid_identity_never_downgrades_to_index_only() {
        let mut m = json!({"id":1,"workspaces":{"elements":[{"workspace_id":"a"},{}]}});
        assert!(OverviewTargets::from(&m, 1, 2).is_none());
        m["workspaces"]["elements"][1]["workspace_id"] = json!("a");
        assert!(OverviewTargets::from(&m, 1, 2).is_none());
        assert!(OverviewTargets::from(&m, 2, 2).is_none());
        let legacy = OverviewTargets::from(&m, 0, 2).unwrap();
        assert_eq!(legacy.select_command(1, 0, None).unwrap(),
            json!({"type":"FocusWorkspacePreview","content":[1,0]}));
    }

    #[test]
    fn bar_minimum_is_independent_of_the_overview_spare() {
        let mut data = json!({"monitors":{"focused":0,"elements":[{
            "size":{"left":0,"top":0,"right":3840,"bottom":2160},
            "workspaces":{"focused":0,"elements":[{"containers":{"elements":[{}]}},{},{},{}]}
        }]}});
        let min = crate::bar::normalize(json!({}))["workspaces"].as_i64().unwrap() as i32;
        assert_eq!(min, 4);
        for (focus, used, expected) in [(0, false, 2), (1, false, 2), (1, true, 3), (0, false, 2)] {
            let ws = &mut data["monitors"]["elements"][0]["workspaces"];
            ws["focused"] = json!(focus);
            ws["elements"][1] = if used { json!({"floating_windows":[{"hwnd":42}]}) } else { json!({}) };
            let snapshot = Snapshot::from(&data).unwrap();
            assert_eq!(snapshot.state.max_ws(min), 4);
            assert_eq!(snapshot.spaces.len(), expected);
            assert_eq!(snapshot.active, focus);
        }
    }

    struct Hidden(HWND);
    impl Hidden {
        fn new() -> Self {
            // No show, focus, input, AppBar or user window involved.
            let w = unsafe {
                CreateWindowExW(
                    WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
                    windows_sys::w!("STATIC"),
                    null(),
                    WS_POPUP,
                    0,
                    0,
                    640,
                    480,
                    null_mut(),
                    null_mut(),
                    null_mut(),
                    null(),
                )
            };
            assert!(!w.is_null());
            Self(w)
        }
    }
    impl Drop for Hidden {
        fn drop(&mut self) {
            unsafe {
                DestroyWindow(self.0);
            }
        }
    }
    #[test]
    #[ignore = "requires desktop composition"]
    fn hidden_windows_only() {
        let dest = Hidden::new();
        let src = Hidden::new();
        let id = src.0 as usize as i32;
        for _ in 0..100 {
            let mut thumb = Preview::attach(dest.0 as usize, id, &Value::Null).unwrap();
            assert_ne!(thumb.handle, 0);
            assert_eq!(thumb.pid, std::process::id());
            let rect = Some((-80, 25, 320, 240, 128));
            thumb.place(rect);
            assert_eq!(thumb.last, rect);
            thumb.place(rect);
            thumb.place(None);
            assert_eq!(thumb.last, None);
            let old = thumb.handle;
            drop(thumb);
            assert_ne!(
                unsafe { DwmQueryThumbnailSourceSize(old, &mut SIZE::default()) },
                0
            );
        }
        drop(src);
        assert!(Preview::attach(dest.0 as usize, id, &Value::Null).is_none());
    }
    #[test]
    fn game_keeps_selection_without_registering_a_thumbnail() {
        let dest = Hidden::new();
        let src = Hidden::new();
        let id = src.0 as usize as i32;
        let mut p = Preview::attach(dest.0 as usize, id, &json!("GENSHINIMPACT.EXE")).unwrap();
        assert_eq!(p.pid, std::process::id());
        assert_eq!(p.handle, 0);
        p.place(Some((0, 0, 640, 480, 255)));
        assert_eq!(p.last, None);
    }
}
