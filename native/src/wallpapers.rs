//! bin/rice-walls @ f311fd2 and Windows backend/wallpapers.py.
use crate::{
    store::{atomic, merge, Store},
    worker::Worker,
};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QString, QUrl, QVariant};
use serde_json::{json, Value};
use sha1::{Digest, Sha1};
use std::{
    fs, io,
    path::{Path, PathBuf},
    pin::Pin,
    sync::mpsc::{sync_channel, SyncSender},
    time::{Duration, SystemTime, UNIX_EPOCH},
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
        fn wallThumbnail(path: &QString, dest: &QString) -> bool;

    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(bool, slideshow)]
        #[qproperty(bool, picker_enabled, cxx_name = "pickerEnabled")]
        #[qproperty(QString, wallpaper_accent, cxx_name = "wallpaperAccent")]
        type Wallpapers = super::Walls;
        #[qinvokable]
        #[cxx_name = "refreshAccent"]
        fn refresh_accent(self: Pin<&mut Wallpapers>);
        #[qsignal]
        fn changed(self: Pin<&mut Wallpapers>);
        #[qsignal]
        fn applied(self: Pin<&mut Wallpapers>, ok: bool);
        #[qsignal]
        #[cxx_name = "transitionRequested"]
        fn transition_requested(
            self: Pin<&mut Wallpapers>,
            previous: QString,
            next: QString,
            duration: i32,
        );
        #[qinvokable]
        #[cxx_name = "transitionReady"]
        fn transition_ready(self: Pin<&mut Wallpapers>);
        #[qsignal]
        fn listed(self: Pin<&mut Wallpapers>, data: QVariant);
        #[qinvokable]
        fn refresh(self: Pin<&mut Wallpapers>);
        #[qinvokable]
        #[cxx_name = "pickerPrefs"]
        fn picker_prefs(self: &Wallpapers) -> QVariant;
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
// bin/rice-walls::awww_args @ f311fd2, niri's default grow from center.
fn ripple_ms(data: &Value) -> Option<i32> {
    let t = &data["transition"];
    if matches!(
        t["style"].as_str(),
        Some("none" | "portal" | "wave" | "wipe" | "slide" | "pixel" | "fade" | "random")
    ) {
        return None;
    }
    let k = t["speed"].as_f64().filter(|v| *v != 0.).unwrap_or(1.);
    Some((150. * k.clamp(0.4, 2.5)).round() as i32 * 10)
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
        "picker" => data["picker"] = json!(key == "on"),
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
    picker_enabled: bool,
    making_previews: bool,
    wallpaper_accent: QString,
    accent_pending: bool,
    accent_dirty: bool,
    accent_file: Option<(PathBuf, SystemTime)>,
    ready: Option<SyncSender<()>>,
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
    // The shell and Settings share this worker. A Windows broadcast and
    // the picker can both signal the same change. Cache only a file stamp
    // and the color, and coalesce notifications during a decode.
    fn refresh_accent(mut self: Pin<&mut Self>) {
        if self.accent_pending {
            self.as_mut().rust_mut().accent_dirty = true;
            return;
        }
        let previous = self.accent_file.clone();
        let thread = self.qt_thread();
        let queued = self.as_mut().rust_mut().worker.submit(move || {
            let stamp = current().and_then(|path| {
                let modified = fs::metadata(&path).ok()?.modified().ok()?;
                Some((path, modified))
            });
            let changed = previous != stamp;
            let color = if changed {
                stamp
                    .as_ref()
                    .and_then(|(path, _)| crate::colors::wallpaper_accent(path))
            } else {
                None
            };
            let _ = thread.queue(move |mut s| {
                s.as_mut().rust_mut().accent_pending = false;
                if changed {
                    s.as_mut().rust_mut().accent_file = color.as_ref().and(stamp);
                    s.as_mut()
                        .set_wallpaper_accent(QString::from(color.as_deref().unwrap_or("")));
                }
                if std::mem::take(&mut s.as_mut().rust_mut().accent_dirty) {
                    s.as_mut().refresh_accent();
                }
            });
        });
        self.as_mut().rust_mut().accent_pending = queued;
    }
    fn current_url(&self) -> QString {
        QString::from(url(&current().unwrap_or_default()))
    }
    fn picker_prefs(&self) -> QVariant {
        let view = fs::read_to_string(self.store.root.join("walls-view")).unwrap_or_default();
        let favs = fs::read(self.store.root.join("walls-favs.json"))
            .ok()
            .and_then(|bytes| serde_json::from_slice::<Vec<Value>>(&bytes).ok())
            .unwrap_or_default();
        crate::config::ffi::mapFromJson(&QString::from(
            json!({"view":view.trim(),"favs":favs}).to_string(),
        ))
    }
    fn reload(mut self: Pin<&mut Self>) -> bool {
        let Ok(data) = read(&self.path()) else {
            return false;
        };
        if self.data != data {
            let enabled = data["manage"] != false && data["slideshow"]["on"] == true;
            let picker = data["manage"] != false && data["picker"] != false;
            self.as_mut().rust_mut().data = data;
            self.as_mut().set_picker_enabled(picker);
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
        let cache = self.last().with_file_name("thumbs");
        self.as_mut().rust_mut().worker.submit(move || {
            let (folders, slides) = settings(&data);
            let dirs = directories(&folders);
            let cur = current().unwrap_or_default();
            let mut missing = Vec::new();
            let walls: Vec<_> = pictures(&dirs, "").into_iter().map(|p| {
                let path = posix(&p);
                let digest = Sha1::digest(path.as_bytes());
                let key = u64::from_be_bytes(digest[..8].try_into().unwrap());
                let preview = cache.join(format!("{key:016x}.jpg"));
                let thumb = if preview.is_file() {
                    url(&preview)
                } else {
                    missing.push((p.clone(), preview));
                    url(&p)
                };
                json!({"path":path,"name":p.file_stem().unwrap_or_default().to_string_lossy(),
                    "url":url(&p),"thumb":thumb})
            }).collect();
            let dirs: Vec<_> = dirs.iter().map(|(p,main)|json!({
                "path":posix(p),"from":if *main{"default"}else{"yours"},"url":url(p)
            })).collect();
            let result = json!({
                "dir":dirs.first().map(|d|&d["path"]).unwrap_or(&json!("")), "dirs":dirs,
                "current":posix(&cur), "currentUrl":url(&cur), "manage":data["manage"]!=false,
                "picker":data["picker"]!=false, "walls":walls, "slideshow":slides, "home":posix(&home())
            });
            let _ = thread.queue(move |mut s| if s.generation == serial {
                s.as_mut().listed(crate::config::ffi::mapFromJson(&QString::from(result.to_string())));
                if !s.making_previews && !missing.is_empty() {
                    s.preview(missing.into_iter());
                }
            });
        });
    }
    // Yield between files so setting a wallpaper and shutdown never wait for the whole folder.
    fn preview(mut self: Pin<&mut Self>, mut files: std::vec::IntoIter<(PathBuf, PathBuf)>) {
        let Some((source, dest)) = files.next() else {
            self.rust_mut().making_previews = false;
            return;
        };
        let thread = self.qt_thread();
        let queued = self.as_mut().rust_mut().worker.submit(move || {
            if let Some(folder) = dest.parent() {
                if fs::create_dir_all(folder).is_ok() {
                    ffi::wallThumbnail(
                        &QString::from(posix(&source)),
                        &QString::from(posix(&dest)),
                    );
                }
            }
            let _ = thread.queue(move |s| s.preview(files));
        });
        self.rust_mut().making_previews = queued;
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
            Some("walls-view")
                if matches!(
                    args.get(1).map(String::as_str),
                    Some("carousel" | "coverflow")
                ) =>
            {
                return atomic(
                    &self.store.root.join("walls-view"),
                    format!("{}\n", args[1]).as_bytes(),
                    false,
                )
                .is_ok();
            }
            Some("walls-favs.json") if args.len() == 2 => {
                let Ok(paths) = serde_json::from_str::<Vec<String>>(&args[1]) else {
                    return false;
                };
                return atomic(
                    &self.store.root.join("walls-favs.json"),
                    format!("{}\n", json!(paths)).as_bytes(),
                    false,
                )
                .is_ok();
            }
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
    fn transition_ready(mut self: Pin<&mut Self>) {
        if let Some(ready) = self.as_mut().rust_mut().ready.take() {
            let _ = ready.try_send(());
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
                if let (Some(ms), Some(old)) = (ripple_ms(&latest), current()) {
                    if old != p && old.is_file() {
                        let (tx, rx) = sync_channel(1);
                        let next = url(&p);
                        // Wait only on the worker. A hidden desktop or a failed
                        // render must never prevent Windows applying the image.
                        if thread
                            .queue(move |mut s| {
                                s.as_mut().rust_mut().ready = Some(tx);
                                s.transition_requested(
                                    QString::from(url(&old)),
                                    QString::from(next),
                                    ms,
                                );
                            })
                            .is_ok()
                        {
                            let _ = rx.recv_timeout(Duration::from_secs(2));
                        }
                        let Ok(check) = read(&config) else {
                            return false;
                        };
                        if check["manage"] == false
                            || (automatic && check["slideshow"]["on"] != true)
                        {
                            return false;
                        }
                    }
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
                s.as_mut().rust_mut().ready = None;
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn niri_ripple_timing() {
        assert_eq!(ripple_ms(&json!({})), Some(1500));
        for (speed, ms) in [(0., 1500), (0.1, 600), (1.2, 1800), (3., 3750)] {
            assert_eq!(
                ripple_ms(&json!({"transition":{"style":"ripple","speed":speed}})),
                Some(ms)
            );
        }
        assert_eq!(ripple_ms(&json!({"transition":{"style":"none"}})), None);
    }

    #[test]
    fn picker_can_be_disabled_without_changing_slideshow_or_folders() {
        let data =
            json!({"manage":true,"folders":["~/Wallpapers"],"slideshow":{"on":true},"custom":0});
        let mut disabled = change(data.clone(), &["picker".into(), "off".into()]).unwrap();
        assert_eq!(disabled["picker"], false);
        disabled.as_object_mut().unwrap().remove("picker");
        assert_eq!(disabled, data);
    }

    #[test]
    fn pictures_match_rice_walls_depth_and_sorting() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        fs::create_dir_all(root.join("sub/deep")).unwrap();
        for file in [
            "Z.jpg",
            "sub/Ảnh.png",
            "sub/a.JPEG",
            "sub/deep/b.png",
            "notes.txt",
        ] {
            fs::write(root.join(file), []).unwrap();
        }
        let files = pictures(&[(root.to_path_buf(), true)], "");
        assert_eq!(
            files,
            [
                root.join("sub/a.JPEG"),
                root.join("Z.jpg"),
                root.join("sub/Ảnh.png")
            ]
        );
    }
}
