//! bin/rice-walls @ f311fd2 and Windows backend/wallpapers.py.
use crate::{
    store::{atomic, merge, Store},
    worker::Worker,
};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QString, QUrl, QVariant};
use serde_json::{json, Value};
use std::{
    fs, io,
    path::{Path, PathBuf},
    pin::Pin,
    time::{SystemTime, UNIX_EPOCH},
};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    SystemParametersInfoW, SPI_GETDESKWALLPAPER, SPI_SETDESKWALLPAPER,
};

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
        include!("cxx-qt-lib/qstringlist.h");
        type QStringList = cxx_qt_lib::QStringList;
        include!("ponieshell/src/runtime.h");

        fn stringArgs(args: &QVariant) -> QStringList;
        fn readableImage(path: &QString) -> bool;

    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(bool, slideshow)]
        type Wallpapers = super::Walls;
        #[qsignal]
        fn changed(self: Pin<&mut Wallpapers>);
        #[qsignal]
        fn applied(self: Pin<&mut Wallpapers>, ok: bool);
        #[qsignal]
        fn listed(self: Pin<&mut Wallpapers>, data: QVariant);
        #[qinvokable]
        fn refresh(self: Pin<&mut Wallpapers>);
        #[qinvokable]
        #[cxx_name = "currentUrl"]
        fn current_url(self: &Wallpapers) -> QString;
        #[qinvokable]
        fn command(self: Pin<&mut Wallpapers>, args: &QVariant) -> bool;
        #[qinvokable]
        fn reload(self: Pin<&mut Wallpapers>) -> bool;
        #[qinvokable]
        fn tick(self: Pin<&mut Wallpapers>);
        #[qinvokable]
        fn restore(self: Pin<&mut Wallpapers>, path: &QString);
    }
    impl cxx_qt::Threading for Wallpapers {}
}

pub fn current() -> Option<PathBuf> {
    let mut buf = vec![0u16; 32768];
    // SPI_GETDESKWALLPAPER takes the buffer size in UTF-16 units.
    let ok = unsafe {
        SystemParametersInfoW(
            SPI_GETDESKWALLPAPER,
            buf.len() as u32,
            buf.as_mut_ptr().cast(),
            0,
        )
    };
    if ok == 0 || buf[0] == 0 {
        return None;
    }
    let end = buf.iter().position(|c| *c == 0)?;
    Some(PathBuf::from(String::from_utf16_lossy(&buf[..end])))
}
fn posix(path: &Path) -> String {
    path.to_string_lossy().replace('\\', "/")
}
fn url(path: &Path) -> String {
    if path.as_os_str().is_empty() {
        return String::new();
    }
    QUrl::from_local_file(&QString::from(posix(path))).to_string()
}
fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}
fn home() -> PathBuf {
    PathBuf::from(std::env::var_os("USERPROFILE").unwrap_or_default())
}
fn expand(value: &str) -> PathBuf {
    if value == "~" {
        return home();
    }
    if let Some(rest) = value
        .strip_prefix("~/")
        .or_else(|| value.strip_prefix("~\\"))
    {
        return home().join(rest);
    }
    PathBuf::from(value)
}
fn settings(data: &Value) -> (Vec<String>, Value) {
    let folders = data["folders"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .map(str::to_owned)
        .collect();
    (
        folders,
        merge(
            json!({"on":false,"minutes":30,"order":"shuffle","folder":""}),
            &data["slideshow"],
        ),
    )
}
fn directories(folders: &[String]) -> Vec<(PathBuf, bool)> {
    let pics = PathBuf::from(crate::config::ffi::picturesFolder().to_string());
    let main = std::env::var_os("WALLPAPER_DIR")
        .map(PathBuf::from)
        .into_iter()
        .chain([
            home().join("Pictures/Wallpapers"),
            home().join("Wallpapers"),
            pics.join("Wallpapers"),
            pics,
        ])
        .find(|d| d.is_dir());
    let mut seen = std::collections::HashSet::new();
    main.into_iter()
        .map(|p| (p, true))
        .chain(folders.iter().map(|s| (expand(s), false)))
        .filter(|(p, _)| p.is_dir() && p.canonicalize().is_ok_and(|abs| seen.insert(abs)))
        .collect()
}
fn pictures(dirs: &[(PathBuf, bool)], only: &str) -> Vec<PathBuf> {
    let mut files = std::collections::BTreeSet::new();
    for (root, _) in dirs {
        if !only.is_empty() && root.canonicalize().ok() != Path::new(only).canonicalize().ok() {
            continue;
        }
        let sub = fs::read_dir(root)
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| e.path())
            .filter(|p| p.is_dir());
        for dir in std::iter::once(root.to_owned()).chain(sub) {
            for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
                let p = entry.path();
                if p.extension().is_some_and(|s| {
                    matches!(
                        s.to_string_lossy().to_lowercase().as_str(),
                        "jpg" | "jpeg" | "png" | "bmp"
                    )
                }) && p.is_file()
                {
                    files.insert(p);
                }
            }
        }
    }
    let mut files: Vec<_> = files.into_iter().collect();
    files.sort_by_cached_key(|p| p.file_name().unwrap().to_string_lossy().to_lowercase());
    files
}
fn pick(files: &[PathBuf], order: &str, cur: &Path) -> Option<PathBuf> {
    if files.is_empty() {
        return None;
    }
    if order == "name" {
        let idx = files
            .iter()
            .position(|p| p == cur)
            .map_or(0, |i| (i + 1) % files.len());
        return Some(files[idx].clone());
    }
    let mut items: Vec<_> = files.iter().filter(|p| p.as_path() != cur).collect();
    if items.is_empty() {
        return Some(files[0].clone());
    }
    let index = fastrand::usize(..items.len());
    Some(items.swap_remove(index).clone())
}
fn read(path: &Path) -> io::Result<Value> {
    match fs::read(path) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(json!({})),
        bytes => {
            let v: Value = serde_json::from_slice(&bytes?)?;
            if !v.is_object() {
                return Err(io::Error::other("Invalid wallpapers file"));
            }
            Ok(v)
        }
    }
}
fn change(mut data: Value, args: &[String]) -> Option<Value> {
    let (mut folders, mut slides) = settings(&data);
    let key = args.get(1)?.as_str();
    match args.first()?.as_str() {
        "folder" => {
            let path = expand(args.get(2)?);
            match key {
                "add" if path.is_absolute() && path.is_dir() => {
                    if !folders.contains(&posix(&path)) {
                        folders.push(posix(&path))
                    }
                }
                "remove" => {
                    folders.retain(|f| expand(f) != path);
                    if slides["folder"] == posix(&path) {
                        slides["folder"] = json!("");
                        data["slideshow"] = slides;
                    }
                }
                _ => return None,
            }
            data["folders"] = json!(folders);
        }
        "manage" => data["manage"] = json!(key == "on"),
        "slideshow" => {
            match key {
                "on" | "off" => slides["on"] = json!(key == "on"),
                "minutes" => slides[key] = json!(args.get(2)?.parse::<i64>().ok()?.clamp(1, 1440)),
                "order" | "folder" => slides[key] = json!(args.get(2)?),
                _ => return None,
            }
            data["slideshow"] = slides;
        }
        _ => return None,
    }
    Some(data)
}
#[derive(Default)]
pub struct Walls {
    store: Store,
    data: Value,
    generation: u64,
    busy: bool,
    slideshow: bool,
    worker: Worker,
}
impl ffi::Wallpapers {
    fn live(&self) -> bool {
        self.store.root == home().join(".config/rice")
    }
    fn path(&self) -> PathBuf {
        self.store.root.join("wallpapers.json")
    }
    fn last(&self) -> PathBuf {
        (if self.live() {
            home()
        } else {
            self.store.root.clone()
        })
        .join(".cache/rice/slideshow-last")
    }
    fn current_url(&self) -> QString {
        QString::from(url(&current().unwrap_or_default()))
    }
    fn reload(mut self: Pin<&mut Self>) -> bool {
        let Ok(data) = read(&self.path()) else {
            return false;
        };
        if self.data != data {
            let enabled = data["manage"] != false && data["slideshow"]["on"] == true;
            self.as_mut().rust_mut().data = data;
            self.as_mut().set_slideshow(enabled);
            self.changed();
        }
        true
    }
    fn refresh(mut self: Pin<&mut Self>) {
        self.as_mut().rust_mut().generation += 1;
        let serial = self.generation;
        let data = self.data.clone();
        let thread = self.qt_thread();
        self.as_mut().rust_mut().worker.submit(move||{
            let (folders,slides)=settings(&data);
            let dirs=directories(&folders);
            let cur=current().unwrap_or_default();
            let files=pictures(&dirs,"");
            let walls:Vec<_>=files.iter().map(|p|json!({"path":posix(p),"name":p.file_name().unwrap().to_string_lossy(),"url":url(p)})).collect();
            let dirs:Vec<_>=dirs.iter().map(|(p,main)|json!({"path":posix(p),"from":if *main{"default"}else{"yours"},"url":url(p)})).collect();
            let result=json!({"dir":dirs.first().map(|d|&d["path"]).unwrap_or(&json!("")),"dirs":dirs,"current":posix(&cur),"currentUrl":url(&cur),"manage":data["manage"]!=false,"walls":walls,"slideshow":slides,"home":posix(&home())});
            let _=thread.queue(move|s|if s.generation==serial{s.listed(crate::config::ffi::mapFromJson(&QString::from(result.to_string())))});
        });
    }
    fn command(mut self: Pin<&mut Self>, args: &QVariant) -> bool {
        if !self.as_mut().reload() {
            return false;
        }
        let args: Vec<_> = ffi::stringArgs(args)
            .iter()
            .map(ToString::to_string)
            .collect();
        match args.first().map(String::as_str) {
            Some("set") if args.len() > 1 => return self.apply(&args[1], false),
            Some("next") => return self.apply("", false),
            _ => {}
        }
        let Some(next) = change(self.data.clone(), &args) else {
            return false;
        };
        atomic(&self.path(), format!("{next:#}\n").as_bytes(), false).is_ok() && self.reload()
    }
    fn tick(self: Pin<&mut Self>) {
        if self.busy || !*self.slideshow() {
            return;
        }
        let last = fs::read_to_string(self.last())
            .ok()
            .and_then(|s| s.trim().parse().ok())
            .unwrap_or(0);
        let minutes = self.data["slideshow"]["minutes"]
            .as_u64()
            .filter(|n| *n > 0)
            .unwrap_or(30)
            .clamp(1, 1440);
        if now().saturating_sub(last) >= minutes * 60 {
            self.apply("", true);
        }
    }
    fn restore(mut self: Pin<&mut Self>, path: &QString) {
        if self.live() && self.as_mut().reload() {
            self.apply(&path.to_string(), false);
        }
    }
    fn apply(mut self: Pin<&mut Self>, path: &str, automatic: bool) -> bool {
        if !self.live() || self.busy || self.data["manage"] == false {
            return false;
        }
        let (folders, slides) = settings(&self.data);
        let desired = path.to_owned();
        let thread = self.qt_thread();
        let last = self.last();
        let config = self.path();
        self.as_mut().rust_mut().busy = true;
        let queued = self.as_mut().rust_mut().worker.submit(move || {
            let only = if desired.is_empty() {
                slides["folder"].as_str().unwrap_or("")
            } else {
                ""
            };
            let files = pictures(&directories(&folders), only);
            let choice = if desired.is_empty() {
                pick(
                    &files,
                    slides["order"].as_str().unwrap_or(""),
                    &current().unwrap_or_default(),
                )
            } else {
                Some(PathBuf::from(desired))
            };
            let ok = choice.is_some_and(|p| {
                if !files.contains(&p) || !ffi::readableImage(&QString::from(posix(&p))) {
                    return false;
                }
                let Ok(latest) = read(&config) else {
                    return false;
                };
                if latest["manage"] == false || (automatic && latest["slideshow"]["on"] != true) {
                    return false;
                }
                let mut wide: Vec<_> = p.to_string_lossy().encode_utf16().chain([0]).collect();
                // UTF-16 buffer remains live during the synchronous system call.
                unsafe {
                    SystemParametersInfoW(SPI_SETDESKWALLPAPER, 0, wide.as_mut_ptr().cast(), 3) != 0
                }
            });
            if ok || (automatic && files.is_empty()) {
                let _ = atomic(&last, now().to_string().as_bytes(), false);
            }
            let _ = thread.queue(move |mut s| {
                s.as_mut().rust_mut().busy = false;
                if ok {
                    s.as_mut().changed()
                }
                s.applied(ok)
            });
        });
        if !queued {
            self.as_mut().rust_mut().busy = false
        }
        queued
    }
}
