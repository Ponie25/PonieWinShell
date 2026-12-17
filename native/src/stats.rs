//! backend/system_stats.py, bin/rice-dashboard and bin/rice-todo.
use crate::{
    store::{atomic, Store},
    win,
    worker::Worker,
};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QString, QVariant};
use serde_json::{json, Value};
use std::{
    ffi::c_void,
    fs,
    path::{Path, PathBuf},
    pin::Pin,
    ptr::null_mut,
};
use windows_sys::{
    core::{s, w},
    Win32::{
        Foundation::*,
        Storage::FileSystem::GetDiskFreeSpaceExW,
        System::{
            LibraryLoader::*, ProcessStatus::*, SystemInformation::*, Threading::GetSystemTimes,
        },
    },
};
#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(QVariant, stats)]
        #[qproperty(QVariant, weather)]
        #[qproperty(bool, active)]
        type Stats = super::StatsRust;
        #[qsignal]
        fn changed(self: Pin<&mut Stats>);
        #[qinvokable]
        fn setup(self: Pin<&mut Stats>);
        #[qinvokable]
        fn sample(self: Pin<&mut Stats>);
        #[qinvokable]
        fn inactive(self: Pin<&mut Stats>);
        #[qinvokable]
        #[cxx_name = "sampleGpu"]
        fn sample_gpu(self: Pin<&mut Stats>);
        #[qinvokable]
        fn uptime(self: &Stats) -> i32;
        #[qinvokable]
        fn todos(self: &Stats) -> QVariant;
        #[qinvokable]
        #[cxx_name = "todoCommand"]
        fn todo_command(self: &Stats, args: &QVariant) -> bool;
        #[qinvokable]
        #[cxx_name = "refreshWx"]
        fn refresh_wx(self: Pin<&mut Stats>, forecast: bool);
    }
    impl cxx_qt::Threading for Stats {}
}
fn gpu() -> Value {
    let mut v = json!({"usage":null,"temp":null});
    unsafe {
        let lib = LoadLibraryExW(w!("nvml.dll"), null_mut(), LOAD_LIBRARY_SEARCH_SYSTEM32);
        if lib.is_null() {
            return v;
        }
        type Simple = unsafe extern "C" fn() -> i32;
        type Get = unsafe extern "C" fn(u32, *mut *mut c_void) -> i32;
        type Read = unsafe extern "C" fn(*mut c_void, *mut u32) -> i32;
        type Temp = unsafe extern "C" fn(*mut c_void, u32, *mut u32) -> i32;
        macro_rules! sym {
            ($name:literal,$ty:ty) => {
                GetProcAddress(lib, s!($name))
                    .map(|p| std::mem::transmute::<unsafe extern "system" fn() -> isize, $ty>(p))
            };
        }
        if let (Some(init), Some(shutdown), Some(device)) = (
            sym!("nvmlInit_v2", Simple),
            sym!("nvmlShutdown", Simple),
            sym!("nvmlDeviceGetHandleByIndex_v2", Get),
        ) {
            if init() == 0 {
                let mut d = null_mut();
                if device(0, &mut d) == 0 {
                    let mut u = [0; 2];
                    if sym!("nvmlDeviceGetUtilizationRates", Read)
                        .is_some_and(|read| read(d, u.as_mut_ptr()) == 0)
                    {
                        v["usage"] = json!(u[0])
                    }
                    let mut t = 0;
                    if sym!("nvmlDeviceGetTemperature", Temp)
                        .is_some_and(|read| read(d, 0, &mut t) == 0)
                    {
                        v["temp"] = json!(t)
                    }
                }
                shutdown();
            }
        }
        FreeLibrary(lib);
    }
    v
}
fn pagefiles() -> (u64, u64) {
    unsafe extern "system" fn add(
        ctx: *mut c_void,
        info: *mut ENUM_PAGE_FILE_INFORMATION,
        _: *const u16,
    ) -> i32 {
        let sum = &mut *(ctx as *mut (u64, u64));
        sum.0 += (*info).TotalInUse as u64;
        sum.1 += (*info).TotalSize as u64;
        1
    }
    let mut sum = (0u64, 0u64);
    let mut info = SYSTEM_INFO::default();
    unsafe {
        GetSystemInfo(&mut info);
        K32EnumPageFilesW(Some(add), (&mut sum as *mut (u64, u64)).cast());
    }
    (
        sum.0 * info.dwPageSize as u64,
        sum.1 * info.dwPageSize as u64,
    )
}
fn count(t: FILETIME) -> u64 {
    (t.dwHighDateTime as u64) << 32 | t.dwLowDateTime as u64
}
type Times = [u64; 3];
fn usage(prev: Times, cur: Times) -> i32 {
    let total = cur[1].saturating_sub(prev[1]) + cur[2].saturating_sub(prev[2]);
    if total == 0 {
        return 0;
    }
    ((1. - cur[0].saturating_sub(prev[0]) as f64 / total as f64) * 100.)
        .clamp(0., 100.)
        .round_ties_even() as i32
}
fn sample(prev: &mut Option<Times>, hist: &mut Value, gpu: &Value) -> Value {
    let (mut idle, mut kernel, mut user) = (
        FILETIME::default(),
        FILETIME::default(),
        FILETIME::default(),
    );
    let mut cpu = 0;
    if unsafe { GetSystemTimes(&mut idle, &mut kernel, &mut user) } != 0 {
        let cur = [idle, kernel, user].map(count);
        if let Some(old) = prev.replace(cur) {
            cpu = usage(old, cur)
        }
    }
    let mut mem = MEMORYSTATUSEX {
        dwLength: size_of::<MEMORYSTATUSEX>() as _,
        ..Default::default()
    };
    let (used, total, ram) = if unsafe { GlobalMemoryStatusEx(&mut mem) } != 0 {
        (
            mem.ullTotalPhys.saturating_sub(mem.ullAvailPhys),
            mem.ullTotalPhys,
            mem.dwMemoryLoad,
        )
    } else {
        (0, 1, 0)
    };
    let drive = std::env::var("SystemDrive").unwrap_or_else(|_| "C:".into());
    let (mut tb, mut free, mut ub, mut pct) = (0, 0, 0, 0);
    let mut disks = vec![];
    if unsafe {
        GetDiskFreeSpaceExW(
            win::wide(&format!("{drive}\\")).as_ptr(),
            &mut 0,
            &mut tb,
            &mut free,
        )
    } != 0
    {
        ub = tb.saturating_sub(free);
        if tb > 0 {
            pct = (ub as f64 / tb as f64 * 100.).round_ties_even() as i32
        }
        disks.push(json!({"mount":drive,"used":ub,"total":tb,"pct":pct}));
    }
    let (swap, cap) = pagefiles();
    for (k, v) in [("cpu", cpu), ("ram", ram as i32)] {
        let a = hist[k].as_array_mut().unwrap();
        a.push(json!(v));
        if a.len() > 60 {
            a.remove(0);
        }
    }
    let gib = |v: u64| {
        format!("{:.1}", v as f64 / 1073741824.)
            .parse::<f64>()
            .unwrap()
    };
    json!({"cpu":{"usage":cpu,"temp":null},"gpu":gpu,"mem":{"used":used,"total":total,"pct":ram},"disks":disks,
 "uptime":unsafe{GetTickCount64()}/1000,"hist":hist,"bar":{"cpu":cpu,"ram":ram,"disk":pct,"ramu":gib(used),"ramt":gib(total),
 "disku":(ub as f64/1e9).round_ties_even() as u64,"diskt":(tb as f64/1e9).round_ties_even() as u64,
 "swap":if cap==0{0}else{(100.*swap as f64/cap as f64).round_ties_even() as i32},"swapu":gib(swap),"swapt":gib(cap)}})
}
fn todos(path: &Path) -> Vec<Value> {
    let raw = fs::read(path)
        .ok()
        .and_then(|s| serde_json::from_slice::<Vec<Value>>(&s).ok())
        .unwrap_or_default();
    raw.iter()
        .filter_map(|v| {
            let t = v["t"].as_str()?.trim();
            (!t.is_empty()).then(
                || json!({"t":t.chars().take(200).collect::<String>(),"done":v["done"]==true}),
            )
        })
        .take(60)
        .collect()
}
fn modify(path: &Path, args: &[String]) -> bool {
    let mut items = todos(path);
    let arg = args.get(1).map(|v| v.trim()).unwrap_or_default();
    match args.first().map(String::as_str) {
        Some("add") if !arg.is_empty() => {
            items.push(json!({"t":arg.chars().take(200).collect::<String>(),"done":false}))
        }
        Some(cmd @ ("toggle" | "remove")) => {
            let Some(idx) = arg.parse::<usize>().ok().filter(|i| *i < items.len()) else {
                return false;
            };
            if cmd == "toggle" {
                items[idx]["done"] = json!(items[idx]["done"] != true)
            } else {
                items.remove(idx);
            }
        }
        Some("clear") => items.retain(|v| v["done"] != true),
        _ => return false,
    }
    items.truncate(60);
    atomic(path, &serde_json::to_vec_pretty(&items).unwrap(), false).is_ok()
}
fn map(v: &Value) -> QVariant {
    crate::config::ffi::mapFromJson(&QString::from(v.to_string()))
}
#[derive(Default)]
pub struct StatsRust {
    store: Store,
    active: bool,
    stats: QVariant,
    weather: QVariant,
    data: Value,
    wx: Value,
    history: Value,
    previous: Option<Times>,
    jobs: [Worker; 3],
    busy: [bool; 3],
}
impl ffi::Stats {
    fn setup(mut self: Pin<&mut Self>) {
        self.as_mut().rust_mut().history = json!({"cpu":[],"ram":[]});
        self.as_mut().rust_mut().data = json!({"cpu":{"usage":0,"temp":null},"gpu":{"usage":null,"temp":null},"mem":{"used":0,"total":1,"pct":0},"disks":[],"uptime":0,"bar":{"cpu":0,"ram":0,"disk":0}});
        self.as_mut().set_weather(map(&json!({})));
        self.publish()
    }
    fn publish(mut self: Pin<&mut Self>) {
        let stats = map(&self.data);
        self.as_mut().set_stats(stats);
        self.changed()
    }
    fn inactive(self: Pin<&mut Self>) {
        self.rust_mut().previous = None
    }
    fn sample(mut self: Pin<&mut Self>) {
        let gpu = self.data["gpu"].clone();
        let s = &mut *self.as_mut().rust_mut();
        s.data = sample(&mut s.previous, &mut s.history, &gpu);
        self.publish()
    }
    fn sample_gpu(mut self: Pin<&mut Self>) {
        if self.busy[2] {
            return;
        }
        let thread = self.qt_thread();
        let ok = self.as_mut().rust_mut().jobs[2].submit(move || {
            let result = gpu();
            let _ = thread.queue(move |mut s| {
                s.as_mut().rust_mut().busy[2] = false;
                if result != s.data["gpu"] {
                    s.as_mut().rust_mut().data["gpu"] = result;
                    s.publish()
                }
            });
        });
        self.rust_mut().busy[2] = ok;
    }
    fn refresh_wx(mut self: Pin<&mut Self>, forecast: bool) {
        if cfg!(feature = "ui-tests") {
            return;
        }
        let i = forecast as usize;
        if self.busy[i] {
            return;
        }
        let root = self.store.root.clone();
        let dir =
            PathBuf::from(std::env::var_os("USERPROFILE").unwrap_or_default()).join(".cache/rice");
        let thread = self.qt_thread();
        let ok = self.as_mut().rust_mut().jobs[i].submit(move || {
            let value = crate::weather::load(&root, &dir, forecast);
            let _ = thread.queue(move |mut s| {
                s.as_mut().rust_mut().busy[i] = false;
                if let Some(v) = value {
                    s.as_mut().rust_mut().wx[if forecast { "forecast" } else { "short" }] = v;
                    let wx = map(&s.wx);
                    s.set_weather(wx)
                }
            });
        });
        self.rust_mut().busy[i] = ok;
    }
    fn uptime(&self) -> i32 {
        (unsafe { GetTickCount64() } / 1000) as i32
    }
    fn todos(&self) -> QVariant {
        map(&Value::Array(todos(&self.store.root.join("todo.json"))))
    }
    fn todo_command(&self, args: &QVariant) -> bool {
        let args: Vec<_> = crate::wallpapers::ffi::stringArgs(args)
            .iter()
            .map(ToString::to_string)
            .collect();
        modify(&self.store.root.join("todo.json"), &args)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn counter_and_todos() {
        assert_eq!(usage([0, 0, 0], [20, 60, 40]), 80);
        assert_eq!(usage([1, 2, 3], [1, 2, 3]), 0);
        let d = tempfile::tempdir().unwrap();
        let p = d.path().join("todo.json");
        assert!(modify(&p, &["add".into(), "   Mở   ".into()]));
        assert_eq!(todos(&p)[0]["t"], "Mở");
        assert!(modify(&p, &["toggle".into(), "0".into()]));
        assert!(modify(&p, &["clear".into()]));
        assert!(todos(&p).is_empty());
    }
    #[test]
    fn read_local_counters() {
        let mut h = json!({"cpu":[],"ram":[]});
        let mut prev = None;
        let gpu = gpu();
        let sample = sample(&mut prev, &mut h, &gpu);
        assert!(sample["mem"]["total"].as_u64().unwrap() > 1);
        eprintln!(
            "GPU {gpu}, memory load {}%, disks {}",
            sample["bar"]["ram"],
            sample["disks"].as_array().unwrap().len()
        );
    }
}
