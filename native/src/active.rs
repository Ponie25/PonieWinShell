//! WinEvent hooks are installed on the GUI thread. Process and icon lookups
//! run on one worker, with at most one follow-up refresh pending.
use crate::{win, worker::Worker};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QString, QVariant};
use serde_json::{json, Value};
use sha1::{Digest, Sha1};
use std::{cell::Cell, collections::HashMap, path::Path, pin::Pin, ptr::null_mut};
use windows_sys::Win32::{
    Foundation::*,
    Graphics::Gdi::*,
    Storage::Packaging::Appx::GetApplicationUserModelId,
    System::Threading::*,
    UI::{Accessibility::*, Shell::ExtractIconExW, WindowsAndMessaging::*},
};

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
        include!("ponieshell/src/runtime.h");
        fn hasIcon(key: &QString) -> bool;
        fn putIcon(key: &QString, handle: usize) -> bool;
        fn debounceWindow(restart: bool);
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(QString, title)]
        #[qproperty(QString, app_id, cxx_name = "appId")]
        #[qproperty(QString, icon_url, cxx_name = "iconUrl")]
        #[qproperty(bool, full_screen, cxx_name = "fullScreen")]
        #[qproperty(QVariant, windows)]
        type ActiveWindow = super::ActiveRust;
        #[qsignal]
        fn changed(self: Pin<&mut ActiveWindow>);
        #[qinvokable]
        fn start(self: Pin<&mut ActiveWindow>);
        #[qinvokable]
        fn stop(self: Pin<&mut ActiveWindow>);
        #[qinvokable]
        fn refresh(self: Pin<&mut ActiveWindow>);
        #[qinvokable]
        #[cxx_name = "watchDock"]
        fn watch_dock(self: Pin<&mut ActiveWindow>, on: bool);
        #[qinvokable]
        #[cxx_name = "dockAction"]
        fn dock_action(self: &ActiveWindow, hwnd: i32, close: bool);
    }
    impl cxx_qt::Threading for ActiveWindow {}
}
thread_local! {
    static CURRENT:Cell<usize>=const{Cell::new(0)};
    static FULL:Cell<bool>=const{Cell::new(false)};
}
unsafe extern "system" fn event(
    _: HWINEVENTHOOK,
    kind: u32,
    hwnd: HWND,
    obj: i32,
    _: i32,
    _: u32,
    _: u32,
) {
    match kind {
        EVENT_SYSTEM_FOREGROUND => ffi::debounceWindow(true),
        EVENT_OBJECT_DESTROY..=EVENT_OBJECT_HIDE if obj == 0 => ffi::debounceWindow(true),
        EVENT_OBJECT_NAMECHANGE if obj == 0 && CURRENT.get() == hwnd as usize => {
            ffi::debounceWindow(false)
        }
        // F11 can change only the client bounds, without any focus/title event.
        EVENT_OBJECT_LOCATIONCHANGE
            if obj == 0
                && CURRENT.get() == hwnd as usize
                && !hwnd.is_null()
                && full(hwnd as usize) != FULL.get() =>
        {
            ffi::debounceWindow(false)
        }
        _ => (),
    }
}
fn hook(start: u32, end: u32) -> usize {
    let handle = unsafe {
        SetWinEventHook(
            start,
            end,
            null_mut(),
            Some(event),
            0,
            0,
            WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS,
        )
    };
    if handle.is_null() {
        eprintln!("SetWinEventHook: {}", std::io::Error::last_os_error())
    }
    handle as usize
}
fn unhook(id: &mut usize) {
    if *id != 0 {
        unsafe {
            UnhookWinEvent(std::mem::take(id) as _);
        }
    }
}
pub fn title(id: usize) -> String {
    unsafe {
        let n = GetWindowTextLengthW(id as _);
        if n <= 0 {
            return String::new();
        }
        let mut s = vec![0; n as usize + 1];
        GetWindowTextW(id as _, s.as_mut_ptr(), n + 1);
        win::from_buf(&s).trim().into()
    }
}
pub fn class(id: usize) -> String {
    let mut buf = [0; 256];
    unsafe {
        GetClassNameW(id as _, buf.as_mut_ptr(), 256);
    }
    win::from_buf(&buf)
}
fn ignore(class: &str) -> bool {
    matches!(
        class,
        "Progman"
            | "WorkerW"
            | "Shell_TrayWnd"
            | "Shell_SecondaryTrayWnd"
            | "NotifyIconOverflowWindow"
            | "TopLevelWindowForOverflowXamlIsland"
            | "Windows.UI.Core.CoreWindow"
    )
}
pub fn identity(pid: u32, dock: bool) -> (String, String) {
    unsafe {
        let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if handle.is_null() {
            return Default::default();
        }
        let mut buf = [0; 1024];
        let mut size = 1024;
        let mut result = (String::new(), String::new());
        if QueryFullProcessImageNameW(handle, 0, buf.as_mut_ptr(), &mut size) != 0 {
            result.0 = win::from_buf(&buf);
            if dock {
                size = 1024;
                result.1 = if GetApplicationUserModelId(handle, &mut size, buf.as_mut_ptr()) == 0
                    && buf[0] != 0
                {
                    win::from_buf(&buf).to_lowercase()
                } else {
                    result.0.to_lowercase()
                }
            }
        }
        CloseHandle(handle);
        result
    }
}
pub fn icon(id: usize, path: &str) -> Option<String> {
    let src = if path.is_empty() {
        format!("hwnd:{id}")
    } else {
        path.to_lowercase()
    };
    let name = win::hex(&Sha1::digest(src.as_bytes())[..6]);
    let key = QString::from(&name);
    if ffi::hasIcon(&key) {
        return Some(name);
    }
    unsafe {
        if Path::new(path).is_file() {
            let mut big = null_mut();
            let mut small = null_mut();
            ExtractIconExW(win::wide(path).as_ptr(), 0, &mut big, &mut small, 1);
            let h = if big.is_null() { small } else { big };
            let ok = !h.is_null() && ffi::putIcon(&key, h as usize);
            for h in [big, small] {
                if !h.is_null() {
                    DestroyIcon(h);
                }
            }
            if ok {
                return Some(name);
            }
        }
        if id == 0 {
            return None;
        }
        for k in [ICON_BIG, ICON_SMALL2, ICON_SMALL] {
            let mut h = 0;
            if SendMessageTimeoutW(id as _, WM_GETICON, k as _, 0, SMTO_ABORTIFHUNG, 80, &mut h)
                == 0
            {
                break;
            }
            if h != 0 && ffi::putIcon(&key, h) {
                return Some(name);
            }
        }
        for idx in [GCLP_HICON, GCLP_HICONSM] {
            let h = GetClassLongPtrW(id as _, idx);
            if h != 0 && ffi::putIcon(&key, h) {
                return Some(name);
            }
        }
    }
    None
}
pub(crate) fn full(id: usize) -> bool {
    unsafe {
        let h = MonitorFromWindow(id as _, MONITOR_DEFAULTTONULL);
        let mut info = MONITORINFO {
            cbSize: size_of::<MONITORINFO>() as _,
            ..Default::default()
        };
        let mut b = RECT::default();
        let mut p = POINT::default();
        if h.is_null()
            || GetMonitorInfoW(h, &mut info) == 0
            || GetClientRect(id as _, &mut b) == 0
            || ClientToScreen(id as _, &mut p) == 0
        {
            return false;
        }
        let m = info.rcMonitor;
        p.x <= m.left && p.y <= m.top && p.x + b.right >= m.right && p.y + b.bottom >= m.bottom
    }
}
#[derive(Default, PartialEq)]
struct Focus {
    id: usize,
    title: String,
    app: String,
    url: String,
    full: bool,
}
fn focus() -> Option<Focus> {
    let (id, pid) = win::foreground()?;
    let cls = class(id);
    if ignore(&cls) {
        return Some(Focus::default());
    }
    let path = identity(pid, false).0;
    let app = Path::new(&path)
        .file_stem()
        .map_or(cls, |s| s.to_string_lossy().into_owned());
    let url = icon(id, &path).map_or_else(String::new, |key| format!("image://winicon/{key}"));
    let result = Focus {
        id,
        title: title(id),
        app,
        url,
        full: full(id),
    };
    (win::foreground() == Some((id, pid))).then_some(result)
}
type Owners = HashMap<usize, u32>;
fn list() -> (Owners, Value) {
    unsafe extern "system" fn collect(hwnd: HWND, ctx: isize) -> i32 {
        let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE) as u32;
        if IsWindowVisible(hwnd) != 0
            && ex & WS_EX_TOOLWINDOW == 0
            && (GetWindow(hwnd, GW_OWNER).is_null() || ex & WS_EX_APPWINDOW != 0)
        {
            (*(ctx as *mut Vec<usize>)).push(hwnd as usize)
        }
        1
    }
    let mut ids: Vec<usize> = vec![];
    unsafe {
        EnumWindows(Some(collect), (&mut ids as *mut Vec<usize>) as isize);
    }
    let foreground = unsafe { GetForegroundWindow() } as usize;
    let mut owners = HashMap::new();
    let mut rows = vec![];
    let mut paths = HashMap::new();
    for id in ids {
        let pid = win::pid(id);
        if pid == 0 || pid == std::process::id() || ignore(&class(id)) {
            continue;
        }
        let title = title(id);
        if title.is_empty() {
            continue;
        }
        let (path, app) = paths.entry(pid).or_insert_with(|| identity(pid, true));
        if path.is_empty() {
            continue;
        }
        let icon = icon(id, path).unwrap_or_else(|| "application-x-executable".into());
        if win::pid(id) != pid {
            continue;
        }
        owners.insert(id, pid);
        rows.push(
            json!({"hwnd":id,"title":title,"appId":app,"activated":id==foreground,"icon":icon}),
        );
    }
    (owners, Value::Array(rows))
}
#[derive(Default)]
pub struct ActiveRust {
    title: QString,
    app_id: QString,
    icon_url: QString,
    full_screen: bool,
    windows: QVariant,
    last: Focus,
    fullscreen_owners: HashMap<usize, (u32, Option<crate::wm::RestoreTiling>)>,
    owners: Owners,
    fg: usize,
    names: usize,
    bounds: usize,
    dock: usize,
    running: bool,
    busy: bool,
    dirty: bool,
    worker: Worker,
}
impl Drop for ActiveRust {
    fn drop(&mut self) {
        unhook(&mut self.dock);
        unhook(&mut self.names);
        unhook(&mut self.bounds);
        unhook(&mut self.fg)
    }
}
impl ffi::ActiveWindow {
    fn start(mut self: Pin<&mut Self>) {
        if self.running {
            return;
        }
        {
            let mut s = self.as_mut().rust_mut();
            s.running = true;
            s.fg = hook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND);
            s.names = hook(EVENT_OBJECT_NAMECHANGE, EVENT_OBJECT_NAMECHANGE);
            s.bounds = hook(EVENT_OBJECT_LOCATIONCHANGE, EVENT_OBJECT_LOCATIONCHANGE);
        }
        self.as_mut()
            .set_windows(crate::config::ffi::mapFromJson(&QString::from("[]")));
        self.refresh()
    }
    fn watch_dock(mut self: Pin<&mut Self>, on: bool) {
        if cfg!(feature = "ui-tests") {
            return;
        }
        if on == (self.dock != 0) {
            return;
        }
        if on {
            self.as_mut().rust_mut().dock = hook(EVENT_OBJECT_DESTROY, EVENT_OBJECT_HIDE);
            self.refresh()
        } else {
            unhook(&mut self.as_mut().rust_mut().dock);
            self.as_mut().rust_mut().owners.clear();
            self.set_windows(crate::config::ffi::mapFromJson(&QString::from("[]")))
        }
    }
    fn refresh(mut self: Pin<&mut Self>) {
        if !self.running {
            return;
        }
        if self.busy {
            self.rust_mut().dirty = true;
            return;
        }
        let thread = self.qt_thread();
        let dock = self.dock != 0;
        let mut fullscreen = std::mem::take(&mut self.as_mut().rust_mut().fullscreen_owners);
        self.as_mut().rust_mut().busy = true;
        if !self.as_mut().rust_mut().worker.submit(move || {
            let windows = dock.then(list);
            let next = focus();
            fullscreen.retain(|&w, (owner, _)| win::pid(w) == *owner);
            if let Some(f) = &next {
                if !f.full {
                    fullscreen.remove(&f.id);
                } else if !f.app.eq_ignore_ascii_case("GenshinImpact") {
                    fullscreen.entry(f.id).or_insert_with(|| {
                        let pid = win::pid(f.id);
                        (pid, crate::wm::separate(f.id, pid, false))
                    });
                }
            }
            let _ = thread.queue(move |mut s| {
                s.as_mut().rust_mut().busy = false;
                if !s.running {
                    return;
                }
                s.as_mut().rust_mut().fullscreen_owners = fullscreen;
                if let Some((owners, data)) = windows.filter(|_| s.dock != 0) {
                    s.as_mut().rust_mut().owners = owners;
                    s.as_mut()
                        .set_windows(crate::config::ffi::mapFromJson(&QString::from(
                            data.to_string(),
                        )));
                }
                if let Some(f) = next.filter(|v| *v != s.last) {
                    CURRENT.set(f.id);
                    FULL.set(f.full);
                    s.as_mut().set_title(QString::from(&f.title));
                    s.as_mut().set_app_id(QString::from(&f.app));
                    s.as_mut().set_icon_url(QString::from(&f.url));
                    s.as_mut().set_full_screen(f.full);
                    s.as_mut().rust_mut().last = f;
                    s.as_mut().changed();
                }
                if s.dirty {
                    s.as_mut().rust_mut().dirty = false;
                    s.refresh()
                }
            });
        }) {
            self.rust_mut().busy = false
        }
    }
    fn stop(mut self: Pin<&mut Self>) {
        self.as_mut().watch_dock(false);
        let mut s = self.rust_mut();
        s.running = false;
        s.fullscreen_owners.clear();
        unhook(&mut s.fg);
        unhook(&mut s.names);
        unhook(&mut s.bounds);
        FULL.set(false);
        CURRENT.set(0)
    }
    fn dock_action(&self, hwnd: i32, close: bool) {
        let id = hwnd as u32 as usize;
        if !self
            .owners
            .get(&id)
            .is_some_and(|&p| p != 0 && p == win::pid(id))
        {
            return;
        }
        unsafe {
            let hwnd = id as HWND;
            if close {
                PostMessageW(hwnd, WM_CLOSE, 0, 0);
            } else {
                if IsIconic(hwnd) != 0 {
                    ShowWindowAsync(hwnd, SW_RESTORE);
                }
                SetForegroundWindow(hwnd);
            }
        }
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn disposed_window_and_own_identity() {
        assert_eq!(win::pid(0), 0);
        assert!(identity(0, true).0.is_empty());
        let (path, id) = identity(std::process::id(), true);
        assert!(!path.is_empty());
        assert_eq!(path.to_lowercase(), id);
        assert!(!full(0));
        assert!(ignore("Shell_TrayWnd"));
        assert!(!ignore("PonieShell"));
    }
}
