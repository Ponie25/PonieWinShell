//! Settings > Cursors. See bin/rice-cursor and settings/rice/cursor.json at f311fd2.
//! Use session cursors, leaving the user's persistent Windows scheme intact.
use crate::store::atomic;
use flate2::read::GzDecoder;
use serde_json::{json, Value};
use std::{
    fs,
    io::{self, Read},
    os::windows::ffi::OsStrExt,
    path::Path,
    ptr::null_mut,
    sync::LazyLock,
};
use windows_sys::Win32::UI::WindowsAndMessaging::*;

const DEFAULT: &str = "Bibata-Modern-Ice";
static PACKS: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!("../cursors/packs.json")).expect("cursor packs")
});
static THEMES: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!("../cursors/themes.json")).expect("cursor catalogue")
});

macro_rules! themes {
    ($($id:literal),+) => {
        fn pack(id: &str) -> Option<&'static [u8]> {
            match id {
                $($id => Some(include_bytes!(concat!("../cursors/", $id, ".tar"))),)+
                _ => None,
            }
        }
    }
}
themes!(
    "Bibata-Modern-Ice",
    "Bibata-Modern-Classic",
    "catppuccin-mocha-dark-cursors",
    "catppuccin-mocha-mauve-cursors",
    "phinger-cursors-dark",
    "phinger-cursors-light",
    "phinger-cursors-dark-left",
    "phinger-cursors-light-left",
    "rose-pine-hyprcursor"
);

#[derive(Clone, Debug, PartialEq)]
pub struct Choice {
    theme: String,
    size: i32,
}

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "Invalid cursor theme or size")
}

fn read(root: &Path) -> io::Result<Option<Value>> {
    let bytes = match fs::read(root.join("cursor.json")) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        result => result?,
    };
    let data: Value = serde_json::from_slice(&bytes)?;
    if !data.is_object() {
        return Err(invalid());
    }
    Ok(Some(data))
}

impl Choice {
    pub fn new(theme: String, size: i32) -> io::Result<Self> {
        if pack(&theme).is_none() || !(16..=64).contains(&size) || size % 2 != 0 {
            return Err(invalid());
        }
        Ok(Self { theme, size })
    }

    pub fn load(root: &Path) -> io::Result<Option<Self>> {
        let Some(data) = read(root)? else {
            return Ok(None);
        };
        let theme = data["theme"].as_str().unwrap_or(DEFAULT);
        let normalize = |s: &str| {
            s.chars()
                .filter(char::is_ascii_alphanumeric)
                .collect::<String>()
                .to_ascii_lowercase()
        };
        let theme = THEMES
            .as_array()
            .unwrap()
            .iter()
            .filter_map(|t| t["id"].as_str())
            .find(|id| normalize(id) == normalize(theme))
            .unwrap_or(DEFAULT);
        let size = data["size"]
            .as_i64()
            .filter(|n| (16..=64).contains(n) && n % 2 == 0)
            .unwrap_or(24);
        Ok(Some(Self::new(theme.into(), size as i32)?))
    }

    fn save(&self, root: &Path) -> io::Result<()> {
        let mut data = read(root)?.unwrap_or_else(|| json!({}));
        data["theme"] = json!(self.theme);
        data["size"] = json!(self.size);
        atomic(
            &root.join("cursor.json"),
            &serde_json::to_vec(&data)?,
            false,
        )?;
        Ok(())
    }

    fn prepare(&self) -> io::Result<Vec<(u32, Cursor)>> {
        let mut archive = tar::Archive::new(pack(&self.theme).ok_or_else(invalid)?);
        let key = self.size.to_string();
        let dir = tempfile::tempdir()?;
        for entry in archive.entries()? {
            let entry = entry?;
            if entry.path_bytes() != key.as_bytes() {
                continue;
            }
            // Read only the embedded resources for this size.
            let mut files = tar::Archive::new(GzDecoder::new(entry));
            let mut handles = Vec::new();
            for file in files.entries()? {
                let mut file = file?;
                let path = file.path()?.into_owned();
                let id = path
                    .file_stem()
                    .and_then(|s| s.to_str())
                    .and_then(|s| s.parse().ok())
                    .ok_or_else(invalid)?;
                let mut bytes = Vec::with_capacity(file.size() as usize);
                file.read_to_end(&mut bytes)?;
                let h = if bytes.starts_with(b"RIFF") {
                    // LoadImageW handles all ANI frames and the per-frame rates.
                    let path = dir.path().join(path);
                    fs::write(&path, bytes)?;
                    let wide: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
                    unsafe {
                        LoadImageW(
                            null_mut(),
                            wide.as_ptr(),
                            IMAGE_CURSOR,
                            self.size,
                            self.size,
                            LR_LOADFROMFILE,
                        )
                    }
                } else {
                    // Single-image CUR from tools/cursors.py. RT_CURSOR begins
                    // with the 4-byte hotspot, then the DIB, aligned to a DWORD.
                    if bytes.len() < 62 || bytes[..6] != [0, 0, 2, 0, 1, 0] {
                        return Err(invalid());
                    }
                    let mut resource = Vec::with_capacity(bytes.len() / 4);
                    resource.push(u32::from_le_bytes(bytes[10..14].try_into().unwrap()));
                    resource.extend(
                        bytes[22..]
                            .as_chunks::<4>()
                            .0
                            .iter()
                            .copied()
                            .map(u32::from_le_bytes),
                    );
                    unsafe {
                        CreateIconFromResourceEx(
                            resource.as_ptr().cast(),
                            (resource.len() * 4) as u32,
                            0,
                            0x30000,
                            self.size,
                            self.size,
                            0,
                        )
                    }
                };
                if h.is_null() {
                    return Err(io::Error::last_os_error());
                }
                handles.push((id, Cursor(h)));
            }
            if handles.len() == 13 {
                return Ok(handles);
            }
        }
        Err(invalid())
    }
}

struct Cursor(HCURSOR);
impl Drop for Cursor {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe {
                DestroyCursor(self.0);
            }
        }
    }
}

fn install(handles: Option<Vec<(u32, Cursor)>>) -> io::Result<()> {
    // A copied profile still shares the interactive Windows session's system cursors.
    if cfg!(any(test, feature = "ui-tests", feature = "measure")) {
        return Ok(());
    }
    if let Some(handles) = handles {
        for (id, mut h) in handles {
            // SetSystemCursor consumes the handle. Never pass a shared LoadCursor handle.
            let raw = std::mem::replace(&mut h.0, null_mut());
            if unsafe { SetSystemCursor(raw, id) } == 0 {
                return Err(io::Error::last_os_error());
            }
        }
    } else if unsafe { SystemParametersInfoW(SPI_SETCURSORS, 0, null_mut(), 0) } == 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

#[derive(Default)]
pub struct State {
    selected: Option<Choice>,
    active: bool,
}

impl State {
    pub fn view(&self) -> Value {
        let selection = self.selected.as_ref();
        json!({"packs": *PACKS, "themes": *THEMES, "theme": selection.map_or("", |s| s.theme.as_str()),
               "size": selection.map_or(24, |s| s.size), "defaultTheme": DEFAULT})
    }

    // Standalone Settings can inspect a saved profile without applying it on open.
    pub fn reload(&mut self, root: &Path, shell: bool) -> io::Result<bool> {
        let next = Choice::load(root)?;
        if next == self.selected && !(shell && !self.active && next.is_some()) {
            return Ok(false);
        }
        if self.active || shell && next.is_some() {
            self.change(next, None)?;
        } else {
            self.selected = next;
        }
        Ok(true)
    }

    pub fn change(&mut self, next: Option<Choice>, save_to: Option<&Path>) -> io::Result<()> {
        let handles = next.as_ref().map(Choice::prepare).transpose()?;
        let result = install(handles).and_then(|()| {
            if let (Some(root), Some(choice)) = (save_to, next.as_ref()) {
                choice.save(root)?;
            }
            Ok(())
        });
        if let Err(error) = result {
            let old = self.selected.as_ref().filter(|_| self.active);
            if let Err(revert) = old.map(Choice::prepare).transpose().and_then(install) {
                return Err(io::Error::other(format!(
                    "{error}. Cursor rollback failed: {revert}"
                )));
            }
            return Err(error);
        }
        self.active = next.is_some();
        self.selected = next;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn profile_roundtrip() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let path = root.join("cursor.json");
        let mut state = State::default();
        assert!(!state.reload(root, false).unwrap());
        assert!(!path.exists());
        fs::write(
            &path,
            br#"{"theme":"bibata_modern_ice","size":0,"extra":false}"#,
        )
        .unwrap();
        assert!(state.reload(root, false).unwrap());
        assert_eq!(state.view()["theme"], DEFAULT);
        assert_eq!(state.view()["size"], 24);
        for size in (16..=64).step_by(2) {
            let new = Choice::new("phinger-cursors-dark".into(), size).unwrap();
            new.save(root).unwrap();
            assert_eq!(Choice::load(root).unwrap(), Some(new));
            assert_eq!(read(root).unwrap().unwrap()["extra"], false);
        }
        assert!(Choice::new("../bad".into(), 24).is_err());
        for size in [0, 15, 17, 65] {
            assert!(Choice::new(DEFAULT.into(), size).is_err());
        }
        fs::write(&path, b"{").unwrap();
        assert!(state.reload(root, false).is_err());
        assert!(state.selected.unwrap().save(root).is_err());
        assert_eq!(fs::read(&path).unwrap(), b"{");
    }

    #[test]
    fn load_windows_cursor_resources() {
        let ids = [
            OCR_NORMAL,
            OCR_IBEAM,
            OCR_WAIT,
            OCR_CROSS,
            OCR_UP,
            OCR_SIZENWSE,
            OCR_SIZENESW,
            OCR_SIZEWE,
            OCR_SIZENS,
            OCR_SIZEALL,
            OCR_NO,
            OCR_HAND,
            OCR_APPSTARTING,
        ];
        for theme in THEMES.as_array().unwrap() {
            for size in (16..=64).step_by(2) {
                let choice = Choice::new(theme["id"].as_str().unwrap().into(), size).unwrap();
                let handles = choice.prepare().unwrap();
                assert_eq!(handles.iter().map(|p| p.0).collect::<Vec<_>>(), ids);
            }
        }
    }
}
