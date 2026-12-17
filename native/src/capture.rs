//! backend/capture.py and bin/rice-hotcorner shot-done.
use crate::{win, worker::Worker};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QImage, QRect, QSize, QString, QVariant};
use serde_json::{json, Value};
use std::{
    path::{Path, PathBuf},
    pin::Pin,
    ptr::null_mut,
};
use windows_sys::Win32::{
    Foundation::*,
    Graphics::{Dwm::*, Gdi::*},
    UI::WindowsAndMessaging::*,
};

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
        include!("cxx-qt-lib/qimage.h");
        type QImage = cxx_qt_lib::QImage;
        include!("cxx-qt-lib/qsize.h");
        type QSize = cxx_qt_lib::QSize;
        include!("ponieshell/src/runtime.h");
        fn shotScreen() -> QString;
        fn fallbackShot() -> QImage;
        fn prepareShot(window: &QVariant);
        fn holdShot(key: &QString, image: &QImage);
        fn getShot(key: &QString) -> QImage;
        fn copyImage(image: &QImage);
        fn pixelName(image: &QImage) -> QString;
        fn fileImage(path: &QString) -> QImage;
        fn pngSize(path: &QString) -> QSize;
        fn localPathUrl(path: &QString) -> QString;
        fn trashFile(path: &QString);
        fn writeShot(image: &QImage, path: &QString) -> i32;
        /// # Safety
        /// Pass an owned, deselected DIB and its valid top-down RGB32 pixel buffer.
        unsafe fn ownDib(bits: usize, bitmap: usize, w: i32, h: i32) -> QImage;
    }
    extern "Rust" {
        fn desktop_image(left: i32, top: i32) -> QImage;
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(bool, copy_shots, cxx_name = "copyShots")]
        type Capture = super::CaptureRust;
        #[qsignal]
        fn present(self: Pin<&mut Capture>, kind: QString, file: QString);
        #[qinvokable]
        fn capture(self: Pin<&mut Capture>, full: bool);
        #[qinvokable]
        fn geometry(self: &Capture) -> QVariant;
        #[qinvokable]
        #[cxx_name = "prepareOverlay"]
        fn prepare_overlay(self: &Capture, window: &QVariant);
        #[qinvokable]
        fn windows(self: &Capture) -> QVariant;
        #[qinvokable]
        fn release(self: &Capture);
        #[qinvokable]
        fn crop(self: Pin<&mut Capture>, action: &QString, x: i32, y: i32, w: i32, h: i32);
        #[qinvokable]
        #[cxx_name = "copyText"]
        fn copy_text(self: &Capture, text: &QString);
        #[qinvokable]
        fn action(self: Pin<&mut Capture>, action: &QString, file: &QString);
        #[qinvokable]
        #[cxx_name = "imageSize"]
        fn image_size(self: &Capture, file: &QString) -> QSize;
        #[qinvokable]
        #[cxx_name = "localUrl"]
        fn local_url(self: &Capture, file: &QString) -> QString;
    }
    impl cxx_qt::Threading for Capture {}
}
fn dib(left: i32, top: i32, wallpaper: bool) -> QImage {
    unsafe {
        let mon = MonitorFromPoint(POINT { x: left, y: top }, MONITOR_DEFAULTTONULL);
        let mut info = MONITORINFO {
            cbSize: size_of::<MONITORINFO>() as _,
            ..Default::default()
        };
        if mon.is_null() || GetMonitorInfoW(mon, &mut info) == 0 {
            return QImage::default();
        }
        let r = info.rcMonitor;
        let (w, h) = (r.right - r.left, r.bottom - r.top);
        if (left, top) != (r.left, r.top) || w <= 0 || h <= 0 {
            return QImage::default();
        }
        let header = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as _,
                biWidth: w,
                biHeight: -h,
                biPlanes: 1,
                biBitCount: 32,
                ..Default::default()
            },
            ..Default::default()
        };
        let screen = GetDC(null_mut());
        if screen.is_null() {
            return QImage::default();
        }
        let dc = CreateCompatibleDC(screen);
        if dc.is_null() {
            ReleaseDC(null_mut(), screen);
            return QImage::default();
        }
        let mut bits = null_mut();
        let bmp = CreateDIBSection(screen, &header, DIB_RGB_COLORS, &mut bits, null_mut(), 0);
        let mut ok = false;
        if !bmp.is_null() && !bits.is_null() {
            let prev = SelectObject(dc, bmp);
            if !prev.is_null() {
                let drawn = if wallpaper {
                    ((left == 0 && top == 0) || SetViewportOrgEx(dc, -left, -top, null_mut()) != 0)
                        && PaintDesktop(dc) != 0
                } else {
                    BitBlt(dc, 0, 0, w, h, screen, left, top, SRCCOPY | CAPTUREBLT) != 0
                };
                ok = drawn && GdiFlush() != 0;
                SelectObject(dc, prev);
            }
        }
        DeleteDC(dc);
        ReleaseDC(null_mut(), screen);
        if ok {
            // QImage takes ownership until the last consumer (clipboard, QML or PNG) releases it.
            return ffi::ownDib(bits as _, bmp as _, w, h);
        }
        if !bmp.is_null() {
            DeleteObject(bmp);
        }
        QImage::default()
    }
}
fn desktop_image(left: i32, top: i32) -> QImage {
    let img = dib(left, top, true);
    if img.is_null() {
        if let Some(p) = crate::wallpapers::current() {
            return ffi::fileImage(&QString::from(p.to_string_lossy().as_ref()));
        }
    }
    img
}
fn map(v: &Value) -> QVariant {
    crate::config::ffi::mapFromJson(&QString::from(v.to_string()))
}
struct Bounds {
    left: f64,
    top: f64,
    w: f64,
    h: f64,
    dpr: f64,
    rows: Vec<Value>,
}
unsafe extern "system" fn visit(hwnd: HWND, ctx: isize) -> i32 {
    if IsWindowVisible(hwnd) == 0 || IsIconic(hwnd) != 0 || hwnd == GetShellWindow() {
        return 1;
    }
    let mut cloaked = 0u32;
    let mut r = RECT::default();
    DwmGetWindowAttribute(
        hwnd,
        DWMWA_CLOAKED as _,
        (&mut cloaked as *mut u32).cast(),
        4,
    );
    if cloaked != 0
        || DwmGetWindowAttribute(
            hwnd,
            DWMWA_EXTENDED_FRAME_BOUNDS as _,
            (&mut r as *mut RECT).cast(),
            size_of::<RECT>() as _,
        ) != 0
    {
        return 1;
    }
    let b = &mut *(ctx as *mut Bounds);
    let (x, y) = (
        (r.left as f64 - b.left) / b.dpr,
        (r.top as f64 - b.top) / b.dpr,
    );
    let (w, h) = (
        (r.right - r.left) as f64 / b.dpr,
        (r.bottom - r.top) as f64 / b.dpr,
    );
    if w > 4. && h > 0. && x < b.w && y < b.h && x + w > 0. && y + h > 0. {
        let mut title = [0; 512];
        if GetWindowTextW(hwnd, title.as_mut_ptr(), 512) > 0 {
            b.rows
                .push(json!({"x":x,"y":y,"w":w,"h":h,"title":win::from_buf(&title),"app":""}))
        }
    }
    1
}
fn directory() -> PathBuf {
    PathBuf::from(crate::config::ffi::picturesFolder().to_string()).join("PonieShell/Captures")
}
fn save(image: &QImage, dir: &Path) -> Option<String> {
    std::fs::create_dir_all(dir).ok()?;
    let mut t = SYSTEMTIME::default();
    unsafe {
        windows_sys::Win32::System::SystemInformation::GetLocalTime(&mut t);
    }
    let stem = format!(
        "Screenshot_{:04}-{:02}-{:02}_{:02}-{:02}-{:02}",
        t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond
    );
    for n in 0..10000 {
        let suffix = if n == 0 {
            String::new()
        } else {
            format!("_{n}")
        };
        let path = dir
            .join(format!("{stem}{suffix}.png"))
            .to_string_lossy()
            .replace('\\', "/");
        match ffi::writeShot(image, &QString::from(&path)) {
            1 => return Some(path),
            0 => continue,
            _ => break,
        }
    }
    None
}
#[derive(Default)]
pub struct CaptureRust {
    copy_shots: bool,
    serial: u64,
    geo: Value,
    worker: Worker,
}
impl ffi::Capture {
    fn serial_key(mut self: Pin<&mut Self>) -> QString {
        self.as_mut().rust_mut().serial += 1;
        QString::from(self.serial.to_string())
    }
    fn capture(mut self: Pin<&mut Self>, full: bool) {
        if !ffi::getShot(&QString::default()).is_null() {
            return;
        }
        let Ok(geo) = serde_json::from_str::<Value>(&ffi::shotScreen().to_string()) else {
            return;
        };
        let mut image = dib(
            geo["x"].as_i64().unwrap_or_default() as _,
            geo["y"].as_i64().unwrap_or_default() as _,
            false,
        );
        if image.is_null() {
            image = ffi::fallbackShot()
        }
        if image.is_null() {
            eprintln!("Screen capture unavailable");
            return;
        }
        self.as_mut().rust_mut().geo = geo;
        let key = self.as_mut().serial_key();
        if full {
            self.finish("save", image)
        } else {
            ffi::holdShot(&QString::default(), &image);
            self.present(
                QString::from("snip"),
                QString::from(format!("image://frozen/{key}")),
            )
        }
    }
    fn geometry(&self) -> QVariant {
        map(&self.geo)
    }
    fn prepare_overlay(&self, w: &QVariant) {
        ffi::prepareShot(w)
    }
    fn windows(&self) -> QVariant {
        let field = |key: &str| self.geo[key].as_f64().unwrap_or_default();
        let mut b = Bounds {
            left: field("x"),
            top: field("y"),
            w: field("width"),
            h: field("height"),
            dpr: field("dpr"),
            rows: vec![],
        };
        if b.dpr > 0. {
            unsafe {
                EnumWindows(Some(visit), (&mut b as *mut Bounds) as isize);
            }
        }
        map(&Value::Array(b.rows))
    }
    fn release(&self) {
        ffi::holdShot(&QString::default(), &QImage::default())
    }
    fn crop(self: Pin<&mut Self>, action: &QString, x: i32, y: i32, w: i32, h: i32) {
        let image = ffi::getShot(&QString::default());
        if w < 1 || h < 1 || image.is_null() {
            return;
        }
        let region = image.copy(&QRect::new(x, y, w, h));
        if action.to_string() == "color" {
            let color = ffi::pixelName(&region);
            self.copy_text(&color);
            self.present(QString::from("color"), color);
        } else {
            self.finish(&action.to_string(), region)
        }
    }
    fn copy_text(&self, text: &QString) {
        crate::config::ffi::copyText(text)
    }
    fn finish(mut self: Pin<&mut Self>, action: &str, image: QImage) {
        if action == "pin" {
            let key = self.as_mut().serial_key();
            ffi::holdShot(&key, &image);
            self.present(QString::from("pin"), key);
            return;
        }
        if matches!(action, "copy" | "search") || (action == "save" && self.copy_shots) {
            ffi::copyImage(&image)
        }
        if action == "search" {
            win::open("https://lens.google.com/");
        }
        if matches!(action, "save" | "edit") {
            let thread = self.qt_thread();
            let edit = action == "edit";
            let dir = directory();
            self.rust_mut().worker.submit(move || {
                if let Some(path) = save(&image, &dir) {
                    let _ = thread.queue(move |s| {
                        s.present(
                            QString::from(if edit { "edit" } else { "card" }),
                            QString::from(path),
                        )
                    });
                } else {
                    eprintln!("Cannot save screenshot")
                }
            });
        }
    }
    fn action(self: Pin<&mut Self>, action: &QString, file: &QString) {
        let p = PathBuf::from(file.to_string());
        let dir = directory();
        match action.to_string().as_str() {
            "drop" if !file.is_empty() => ffi::holdShot(file, &QImage::default()),
            "copyPin" if !file.is_empty() => ffi::copyImage(&ffi::getShot(file)),
            "folder" => {
                if std::fs::create_dir_all(&dir).is_ok() {
                    win::open(&dir.to_string_lossy());
                }
            }
            a if p.parent() == Some(&dir) && p.extension().is_some_and(|ext| ext == "png") => {
                match a {
                    "shot-edit" => self.present(QString::from("edit"), file.clone()),
                    "shot-pin" => self.finish("pin", ffi::fileImage(file)),
                    "copy" => ffi::copyImage(&ffi::fileImage(file)),
                    "trash" => ffi::trashFile(file),
                    _ => (),
                }
            }
            _ => (),
        }
    }
    fn image_size(&self, file: &QString) -> QSize {
        ffi::pngSize(file)
    }
    fn local_url(&self, file: &QString) -> QString {
        ffi::localPathUrl(file)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn isolated_pin_and_save() {
        assert!(directory().ends_with("PonieShell/Captures"));
        let dir = tempfile::tempdir().unwrap();
        let mut img =
            QImage::from_width_height_and_format(64, 48, cxx_qt_lib::QImageFormat::Format_RGB32);
        img.fill(&cxx_qt_lib::QColor::from_rgb(25, 55, 95));
        let k = QString::from("2");
        ffi::holdShot(&k, &img);
        assert_eq!(ffi::getShot(&k).width(), 64);
        let a = save(&img, dir.path()).unwrap();
        let b = save(&img, dir.path()).unwrap();
        assert_ne!(a, b);
        assert_eq!(ffi::pngSize(&QString::from(a)), QSize::new(64, 48));
        ffi::holdShot(&k, &QImage::default());
        assert!(ffi::getShot(&k).is_null());
    }
}
