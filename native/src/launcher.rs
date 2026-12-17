//! Start Menu, AppsFolder and bin/rice-find @ f311fd2.
use crate::{
    store::{atomic, Store},
    win,
    worker::Worker,
};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    fs,
    os::windows::fs::MetadataExt,
    path::{Component, Path, PathBuf},
    pin::Pin,
    sync::{LazyLock, RwLock},
    time::{Instant, SystemTime, UNIX_EPOCH},
};
use unicode_casefold::UnicodeCaseFold;
use windows::{
    core::{Interface, HSTRING, PWSTR},
    Win32::{Foundation::SIZE, System::Com::*, UI::Shell::*},
};
use windows_sys::Win32::{
    System::Environment::ExpandEnvironmentStringsW, UI::Input::KeyboardAndMouse::*,
};
const APPS: &str = "shell:AppsFolder\\";
type Rows = Vec<(String, String)>;
type Paths = HashMap<String, String>;
static PATHS: LazyLock<RwLock<Paths>> = LazyLock::new(Default::default);
fn home() -> PathBuf {
    PathBuf::from(std::env::var_os("USERPROFILE").unwrap_or_default())
}
fn cache() -> PathBuf {
    home().join(".cache/rice")
}
fn key(path: &str) -> String {
    let folded: String = path.case_fold().collect();
    win::hex(&Sha256::digest(folded.as_bytes()))
}
fn take(s: PWSTR) -> String {
    unsafe {
        let text = s.to_string().unwrap_or_default();
        CoTaskMemFree(Some(s.0.cast()));
        text
    }
}
fn roots() -> Vec<PathBuf> {
    [FOLDERID_Programs, FOLDERID_CommonPrograms]
        .iter()
        .filter_map(|id| unsafe {
            SHGetKnownFolderPath(id, KF_FLAG_DEFAULT, None)
                .ok()
                .map(take)
                .filter(|p| !p.is_empty())
                .map(PathBuf::from)
        })
        .collect()
}
fn packaged(rows: &mut Rows) -> windows::core::Result<()> {
    unsafe {
        let folder: IShellItem =
            SHCreateItemFromParsingName(windows::core::w!("shell:AppsFolder"), None)?;
        let iter: IEnumShellItems = folder.BindToHandler(None, &BHID_EnumItems)?;
        loop {
            let mut items = [None];
            iter.Next(&mut items, None)?;
            let Some(item) = items[0].take() else { break };
            let Ok(id) = item.GetDisplayName(SIGDN_PARENTRELATIVEPARSING).map(take) else {
                continue;
            };
            if id.contains('!') && !id.contains(['\\', '/']) {
                if let Ok(name) = item.GetDisplayName(SIGDN_NORMALDISPLAY) {
                    rows.push((take(name), format!("{APPS}{id}")))
                }
            }
        }
        Ok(())
    }
}
fn target(path: &str) -> String {
    if let Some(s) = path.strip_prefix(APPS) {
        return s.to_lowercase();
    }
    if path.to_lowercase().ends_with(".exe") {
        return path.to_lowercase();
    }
    unsafe fn read(path: &str) -> windows::core::Result<String> {
        let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
        let file: IPersistFile = link.cast()?;
        file.Load(&HSTRING::from(path), STGM_READ)?;
        let mut buf = vec![0; 32768];
        link.GetPath(&mut buf, std::ptr::null_mut(), 4)?;
        let mut expanded = vec![0; 32768];
        let n = ExpandEnvironmentStringsW(buf.as_ptr(), expanded.as_mut_ptr(), 32768);
        Ok(win::from_buf(if (1..=32768).contains(&n) {
            &expanded
        } else {
            &buf
        })
        .to_lowercase())
    }
    unsafe { read(path).unwrap_or_default() }
}
fn extension(p: &Path) -> bool {
    p.extension()
        .and_then(|s| s.to_str())
        .is_some_and(|s| s.eq_ignore_ascii_case("exe") || s.eq_ignore_ascii_case("lnk"))
}
fn valid(path: &str, roots: &[PathBuf]) -> bool {
    if let Some(s) = path.strip_prefix(APPS) {
        return s.contains('!') && !s.contains(['\\', '/']);
    }
    let p = Path::new(path);
    p.is_absolute()
        && extension(p)
        && !p.components().any(|c| c == Component::ParentDir)
        && roots.iter().any(|r| {
            Path::new(&path.to_lowercase()).starts_with(r.to_string_lossy().to_lowercase())
        })
}
fn walk(root: &Path, rows: &mut Rows, watch: &mut Vec<String>) {
    let Ok(entries) = fs::read_dir(root) else {
        return;
    };
    watch.push(root.to_string_lossy().into_owned());
    let mut dirs = Vec::new();
    for e in entries.flatten() {
        let p = e.path();
        if let Ok(m) = e.metadata() {
            if m.is_dir() {
                if m.file_attributes() & 0x400 == 0 {
                    dirs.push(p)
                }
            } else if extension(&p) {
                rows.push((
                    p.file_stem().unwrap().to_string_lossy().into_owned(),
                    p.to_string_lossy().into_owned(),
                ))
            }
        }
    }
    for d in dirs {
        walk(&d, rows, watch)
    }
}
fn index(rows: Rows, dock: bool) -> (String, Paths) {
    let mut paths = Paths::new();
    let mut entries = vec![];
    for (name, path) in rows {
        let id = key(&path);
        if paths.contains_key(&id) {
            continue;
        }
        let mut item = json!({"id":id,"name":name,"icon":format!("app/{id}")});
        if dock {
            let class = target(&path);
            if !class.is_empty() {
                item["startupClass"] = json!(class)
            }
        }
        entries.push(item);
        paths.insert(id, path);
    }
    (Value::Array(entries).to_string(), paths)
}
fn read(path: &Path, default: Value) -> Value {
    fs::read(path)
        .ok()
        .and_then(|s| serde_json::from_slice::<Value>(&s).ok())
        .filter(|v| v.is_object() == default.is_object() && v.is_array() == default.is_array())
        .unwrap_or(default)
}
fn files(root: &Path, query: &str) -> Value {
    let q = query.trim().to_lowercase();
    if !(2..=100).contains(&query.trim().chars().count()) {
        return json!([]);
    }
    let start = Instant::now();
    let mut stack = vec![(root.to_path_buf(), 0)];
    let mut found = Vec::new();
    while let Some((dir, depth)) = stack.pop() {
        let Ok(list) = fs::read_dir(&dir) else {
            continue;
        };
        let mut dirs = Vec::new();
        for e in list.flatten() {
            let name = e.file_name().to_string_lossy().into_owned();
            let Ok(m) = e.metadata() else { continue };
            if m.is_dir() {
                if depth >= 6
                    || m.file_attributes() & 0x400 != 0
                    || name.starts_with('.')
                    || matches!(name.as_str(), "node_modules" | "__pycache__" | "Steam")
                {
                    continue;
                }
                dirs.push((e.path(), depth + 1));
            }
            let n = name.to_lowercase();
            if n.contains(&q) {
                let rank = if n == q {
                    0
                } else if n.starts_with(&q) {
                    1
                } else {
                    2
                };
                found.push(((rank,depth,n.chars().count()),json!({"path":e.path(),"name":name,"dir":m.is_dir(),"where":dir.to_string_lossy().replacen(root.to_string_lossy().as_ref(),"~",1)})));
            }
        }
        stack.extend(dirs.into_iter().rev());
        if found.len() >= 40 || start.elapsed().as_secs_f64() > 0.7 {
            break;
        }
    }
    found.sort_by_key(|p| p.0);
    Value::Array(found.into_iter().take(8).map(|p| p.1).collect())
}
fn now() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs_f64()
}
fn rates() -> Value {
    let path = cache().join("rates.json");
    let cached = read(&path, json!({}));
    if now() - cached["time"].as_f64().unwrap_or_default() < 43200.
        && cached["rates"].as_object().is_some_and(|v| !v.is_empty())
    {
        return cached;
    }
    for (host, url) in [
        ("api.frankfurter.dev", "/v1/latest?base=EUR"),
        ("api.frankfurter.app", "/latest?from=EUR"),
    ] {
        let Some(v) = win::https(host, url, "DarkShadowShell", 8000)
            .and_then(|s| serde_json::from_slice::<Value>(&s).ok())
        else {
            continue;
        };
        let Some(obj) = v["rates"].as_object().filter(|r| !r.is_empty()) else {
            continue;
        };
        let mut prices = json!({});
        for (k, p) in obj {
            if let Some(n) = p.as_f64().or_else(|| p.as_str()?.parse().ok()) {
                prices[k.to_uppercase()] = json!(n)
            }
        }
        if prices.as_object().unwrap().len() != obj.len() {
            continue;
        }
        prices["EUR"] = json!(1.0);
        let new = json!({"rates":prices,"time":now(),"date":v["date"].as_str().unwrap_or("")});
        if atomic(&path, new.to_string().as_bytes(), false).is_ok() {
            return new;
        }
    }
    if cached == json!({}) {
        json!({"time":0,"date":"","rates":{}})
    } else {
        cached
    }
}
fn type_emoji(target: (usize, u32), text: &str) {
    if win::foreground() != Some(target)
        || [16, 17, 18, 91, 92]
            .iter()
            .any(|&vk| unsafe { GetAsyncKeyState(vk) < 0 })
    {
        return;
    }
    let mut keys = Vec::new();
    for unit in text.encode_utf16() {
        for flags in [KEYEVENTF_UNICODE, KEYEVENTF_UNICODE | KEYEVENTF_KEYUP] {
            keys.push(INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wScan: unit,
                        dwFlags: flags,
                        ..Default::default()
                    },
                },
            });
        }
    }
    if !keys.is_empty() && win::foreground() == Some(target) {
        unsafe {
            SendInput(keys.len() as _, keys.as_ptr(), size_of::<INPUT>() as _);
        }
    }
}

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }
    extern "Rust" {
        fn icon_path(key: &QString) -> QString;
        fn icon_bitmap(path: &QString) -> usize;
        fn file_icon(key: &QString) -> usize;
        fn png_cache(key: &QString) -> QString;
        fn png_stamp(path: &QString) -> QString;
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(QString, apps)]
        type Launcher = super::LauncherRust;
        #[qsignal]
        fn changed(self: Pin<&mut Launcher>);
        #[qsignal]
        fn watched(self: Pin<&mut Launcher>, dirs: QString);
        #[qsignal]
        #[cxx_name = "filesReady"]
        fn files_ready(self: Pin<&mut Launcher>, query: QString, rows: QString);
        #[qsignal]
        #[cxx_name = "ratesReady"]
        fn rates_ready(self: Pin<&mut Launcher>, data: QString);
        #[qsignal]
        fn deferred(self: Pin<&mut Launcher>, id: u64, pid: u32, text: QString);
        #[qinvokable]
        fn setup(self: Pin<&mut Launcher>, qml: &QString);
        #[qinvokable]
        fn start(self: Pin<&mut Launcher>);
        #[qinvokable]
        #[cxx_name = "startDock"]
        fn start_dock(self: Pin<&mut Launcher>);
        #[qinvokable]
        fn refresh(self: Pin<&mut Launcher>);
        #[qinvokable]
        fn launch(self: &Launcher, id: &QString) -> bool;
        #[qinvokable]
        fn read(self: &Launcher, name: &QString) -> QString;
        #[qinvokable]
        fn save(self: &Launcher, name: &QString, raw: &QString);
        #[qinvokable]
        fn copy(self: &Launcher, text: &QString);
        #[qinvokable]
        #[cxx_name = "rememberTarget"]
        fn remember_target(self: Pin<&mut Launcher>);
        #[qinvokable]
        fn emoji(self: Pin<&mut Launcher>, text: &QString);
        #[qinvokable]
        fn deliver(self: &Launcher, id: u64, pid: u32, text: &QString);
        #[qinvokable]
        #[cxx_name = "openFile"]
        fn open_file(self: &Launcher, path: &QString, folder: bool);
        #[qinvokable]
        fn find(self: Pin<&mut Launcher>, query: &QString);
        #[qinvokable]
        fn rates(self: Pin<&mut Launcher>);
    }
    impl cxx_qt::Threading for Launcher {}
}
#[derive(Default)]
pub struct LauncherRust {
    apps: QString,
    qml: PathBuf,
    store: Store,
    started: bool,
    dock: bool,
    busy: bool,
    dirty: bool,
    scan: Worker,
    search: Worker,
    network: Worker,
    emoji_target: Option<(usize, u32)>,
}
impl ffi::Launcher {
    fn setup(mut self: Pin<&mut Self>, qml: &QString) {
        self.as_mut().rust_mut().qml = PathBuf::from(qml.to_string());
        self.set_apps(QString::from("[]"));
    }
    fn publish(mut self: Pin<&mut Self>, (json, paths): (String, Paths)) {
        *PATHS.write().unwrap() = paths;
        if self.apps.to_string() != json {
            self.as_mut().set_apps(QString::from(json));
            self.changed()
        }
    }
    fn start(mut self: Pin<&mut Self>) {
        if self.started {
            return;
        }
        self.as_mut().rust_mut().started = true;
        let thread = self.qt_thread();
        self.as_mut().rust_mut().scan.submit(move || {
            let _apt = win::Apartment::sta();
            let roots = roots();
            if let Some(rows) = fs::read(cache().join("launcher-index.json"))
                .ok()
                .and_then(|s| serde_json::from_slice::<Rows>(&s).ok())
                .filter(|r| !r.is_empty() && r.iter().all(|(_, p)| valid(p, &roots)))
            {
                let result = index(rows, false);
                let _ = thread.queue(move |s| s.publish(result));
            }
        });
        self.refresh()
    }
    fn start_dock(mut self: Pin<&mut Self>) {
        if self.dock {
            return;
        }
        self.as_mut().rust_mut().dock = true;
        if self.started {
            self.refresh()
        } else {
            self.start()
        }
    }
    fn refresh(mut self: Pin<&mut Self>) {
        if self.busy {
            self.rust_mut().dirty = true;
            return;
        }
        let thread = self.qt_thread();
        let dock = self.dock;
        self.as_mut().rust_mut().busy = true;
        if !self.as_mut().rust_mut().scan.submit(move || {
            let _apt = win::Apartment::sta();
            let mut rows = vec![];
            let mut watch = vec![];
            for root in roots() {
                walk(&root, &mut rows, &mut watch)
            }
            if let Err(e) = packaged(&mut rows) {
                eprintln!("AppsFolder unavailable: {e}")
            }
            if let Err(e) = atomic(
                &cache().join("launcher-index.json"),
                &serde_json::to_vec(&rows).unwrap(),
                false,
            ) {
                eprintln!("Launcher cache: {e}")
            }
            let result = index(rows, dock);
            let old = PATHS.read().unwrap().clone();
            for (id, p) in old {
                if !result.1.contains_key(&id) && !p.starts_with(APPS) && !Path::new(&p).exists() {
                    let _ = fs::remove_file(cache().join(format!("launcher-icons/{id}.png")));
                }
            }
            let _ = thread.queue(move |mut s| {
                s.as_mut().rust_mut().busy = false;
                s.as_mut().publish(result);
                s.as_mut().watched(QString::from(json!(watch).to_string()));
                if s.dirty {
                    s.as_mut().rust_mut().dirty = false;
                    s.refresh()
                }
            });
        }) {
            self.rust_mut().busy = false
        }
    }
    fn launch(&self, id: &QString) -> bool {
        let path = PATHS.read().unwrap().get(&id.to_string()).cloned();
        path.is_some_and(|p| win::open(&p))
    }
    fn path(&self, name: &str) -> PathBuf {
        match name {
            "usage" => cache().join("launcher-usage.json"),
            "favorites" => self.store.root.join("launcher-favs.json"),
            _ => self.store.root.join("desktop.json"),
        }
    }
    fn read(&self, name: &QString) -> QString {
        let n = name.to_string();
        if n == "emoji" {
            return QString::from(
                fs::read_to_string(self.qml.join("emoji.json")).unwrap_or_else(|_| "[]".into()),
            );
        }
        QString::from(
            read(
                &self.path(&n),
                if n == "favorites" {
                    json!([])
                } else {
                    json!({})
                },
            )
            .to_string(),
        )
    }
    fn save(&self, name: &QString, raw: &QString) {
        let n = name.to_string();
        if !matches!(n.as_str(), "usage" | "favorites") {
            return;
        }
        if let Ok(v) = serde_json::from_str::<Value>(&raw.to_string()) {
            if let Err(e) = atomic(&self.path(&n), v.to_string().as_bytes(), false) {
                eprintln!("Launcher settings: {e}")
            }
        }
    }
    fn copy(&self, text: &QString) {
        crate::config::ffi::copyText(text)
    }
    fn remember_target(self: Pin<&mut Self>) {
        self.rust_mut().emoji_target = win::foreground()
    }
    fn emoji(self: Pin<&mut Self>, text: &QString) {
        self.copy(text);
        if let Some((id, pid)) = self.emoji_target {
            self.deferred(id as _, pid, text.clone())
        }
    }
    fn deliver(&self, id: u64, pid: u32, text: &QString) {
        let t = (id as usize, pid);
        if self.emoji_target == Some(t) {
            type_emoji(t, &text.to_string())
        }
    }
    fn open_file(&self, path: &QString, folder: bool) {
        let p = path.to_string();
        if folder {
            if let Some(parent) = Path::new(&p).parent() {
                win::open(&parent.to_string_lossy());
            }
        } else {
            win::open(&p);
        }
    }
    fn find(self: Pin<&mut Self>, query: &QString) {
        let thread = self.qt_thread();
        let q = query.to_string();
        self.rust_mut().search.submit(move || {
            let data = files(&home(), &q).to_string();
            let _ = thread.queue(move |s| s.files_ready(QString::from(q), QString::from(data)));
        });
    }
    fn rates(self: Pin<&mut Self>) {
        let thread = self.qt_thread();
        self.rust_mut().network.submit(move || {
            let data = rates().to_string();
            let _ = thread.queue(move |s| s.rates_ready(QString::from(data)));
        });
    }
}
fn icon_path(key: &QString) -> QString {
    QString::from(
        PATHS
            .read()
            .unwrap()
            .get(&key.to_string())
            .cloned()
            .unwrap_or_default(),
    )
}
fn png_cache(key: &QString) -> QString {
    let dir = cache().join("launcher-icons");
    let _ = fs::create_dir_all(&dir);
    QString::from(dir.join(format!("{key}.png")).to_string_lossy().as_ref())
}
fn png_stamp(path: &QString) -> QString {
    fs::metadata(path.to_string())
        .ok()
        .and_then(|m| m.modified().ok())
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| QString::from(d.as_nanos().to_string()))
        .unwrap_or_default()
}
// Ownership of returned HBITMAP/HICON passes to the Qt image provider.
fn icon_bitmap(path: &QString) -> usize {
    let _apt = win::Apartment::sta();
    unsafe {
        let Ok(factory): windows::core::Result<IShellItemImageFactory> =
            SHCreateItemFromParsingName(&HSTRING::from(path.to_string()), None)
        else {
            return 0;
        };
        factory
            .GetImage(SIZE { cx: 96, cy: 96 }, SIIGBF_ICONONLY)
            .map_or(0, |h| h.0 as usize)
    }
}
fn file_icon(key: &QString) -> usize {
    use windows_sys::Win32::UI::Shell::*;
    let ext = match key.to_string().as_str() {
        "web-browser" => ".html",
        "folder" => "",
        "image-x-generic" => ".png",
        "video-x-generic" => ".mp4",
        "audio-x-generic" => ".mp3",
        "application-pdf" => ".pdf",
        "package-x-generic" => ".zip",
        "text-x-script" => ".py",
        "text-x-generic" => ".txt",
        "application-x-executable" => ".exe",
        _ => return 0,
    };
    let _apt = win::Apartment::sta();
    let mut info = SHFILEINFOW::default();
    unsafe {
        SHGetFileInfoW(
            win::wide(&format!("file{ext}")).as_ptr(),
            if ext.is_empty() { 16 } else { 128 },
            &mut info,
            size_of::<SHFILEINFOW>() as _,
            SHGFI_ICON | SHGFI_USEFILEATTRIBUTES,
        );
    }
    info.hIcon as usize
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cache_and_casefold() {
        let roots = vec![PathBuf::from(r"C:\Menu")];
        for (s, b) in [
            (r"C:\Menu\Tools\APP.LNK", true),
            (r"C:\Menu\..\a.exe", false),
            (r"C:\Menu2\foo.exe", false),
            (r"shell:AppsFolder\pkg!app", true),
            (r"shell:AppsFolder\pkg!app/a", false),
        ] {
            assert_eq!(valid(s, &roots), b)
        }
        assert_eq!(key("Straße"), key("STRASSE"));
        let (data, paths) = index(
            vec![
                ("A".into(), "Abc.exe".into()),
                ("B".into(), "ABC.exe".into()),
            ],
            true,
        );
        assert_eq!(paths.len(), 1);
        assert_eq!(
            serde_json::from_str::<Value>(&data).unwrap()[0]["startupClass"],
            "abc.exe"
        );
    }
    #[test]
    fn bounded_find() {
        let dir = tempfile::tempdir().unwrap();
        for p in ["Steam", "node_modules", ".git", "one", "abc"] {
            fs::create_dir(dir.path().join(p)).unwrap();
            fs::write(dir.path().join(p).join("abc.txt"), "").unwrap()
        }
        let data = files(dir.path(), "abc");
        assert_eq!(data[0]["where"], "~");
        assert_eq!(data.as_array().unwrap().len(), 3);
        assert_eq!(files(dir.path(), "a"), json!([]));
    }
}
