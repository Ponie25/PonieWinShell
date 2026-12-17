//! Windows 11 SystemTray adapter for Bar.qml. Only UIA buttons are live.
//! Explorer's icon cache is artwork, never an authority for actions.
use crate::win;
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::json;
use sha1::{Digest, Sha1};
use std::{
    path::Path,
    ptr::{null, null_mut},
};
use windows::{
    core::Interface,
    Win32::{
        Foundation::HWND,
        System::{Com::*, Ole::*, Variant::VARIANT},
        UI::Accessibility::*,
    },
};
use windows_sys::Win32::{
    System::Registry::*,
    UI::WindowsAndMessaging::{FindWindowExW, FindWindowW},
};

// UIA runtime IDs distinguish multiple icons with identical names. Never
// replay a click by index after Explorer reorders or removes an icon.
fn key(button: &IUIAutomationElement, pid: u32, bridge: usize) -> Option<String> {
    unsafe {
        let a = button.GetRuntimeId().ok()?;
        if a.is_null() {
            return None;
        }
        let id = (|| {
            let lo = SafeArrayGetLBound(a, 1).ok()?;
            let hi = SafeArrayGetUBound(a, 1).ok()?;
            if !(0..64).contains(&hi.checked_sub(lo)?) {
                return None;
            }
            let mut id = format!("{pid}.{bridge}");
            for i in lo..=hi {
                let mut n = 0i32;
                SafeArrayGetElement(a, &i, (&mut n as *mut i32).cast()).ok()?;
                id.push_str(&format!(".{n}"));
            }
            Some(id)
        })();
        let _ = SafeArrayDestroy(a);
        id
    }
}

fn visit(mut f: impl FnMut(String, String, &IUIAutomationElement) -> bool) -> bool {
    let _apt = win::Apartment::mta();
    unsafe {
        let Ok(uia): windows::core::Result<IUIAutomation> =
            CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER)
        else {
            return false;
        };
        let Ok(condition) = uia
            .CreatePropertyCondition(UIA_AutomationIdPropertyId, &VARIANT::from("NotifyItemIcon"))
        else {
            return false;
        };
        let task = FindWindowW(win::wide("Shell_TrayWnd").as_ptr(), null());
        let pid = win::pid(task as usize);
        if pid == 0 {
            return false;
        }
        for parent in [
            task,
            FindWindowW(
                win::wide("TopLevelWindowForOverflowXamlIsland").as_ptr(),
                null(),
            ),
        ] {
            if parent.is_null() || win::pid(parent as usize) != pid {
                continue;
            }
            let bridge = FindWindowExW(
                parent,
                null_mut(),
                win::wide("Windows.UI.Composition.DesktopWindowContentBridge").as_ptr(),
                null(),
            );
            if bridge.is_null() || win::pid(bridge as usize) != pid {
                continue;
            }
            let Ok(root) = uia.ElementFromHandle(HWND(bridge)) else {
                continue;
            };
            let Ok(nodes) = root.FindAll(TreeScope_Descendants, &condition) else {
                continue;
            };
            for i in 0..nodes.Length().unwrap_or(0) {
                let Ok(button) = nodes.GetElement(i) else {
                    continue;
                };
                let Ok(name) = button.CurrentName() else {
                    continue;
                };
                let Some(id) = key(&button, pid, bridge as usize) else {
                    continue;
                };
                if f(id, name.to_string(), &button) {
                    return true;
                }
            }
        }
    }
    false
}

pub fn activate(id: &str, menu: bool) -> bool {
    let mut ok = false;
    visit(|key, _, button| {
        if key != id {
            return false;
        }
        unsafe {
            ok = if menu {
                button
                    .cast::<IUIAutomationElement3>()
                    .and_then(|e| e.ShowContextMenu())
                    .is_ok()
            } else {
                button
                    .GetCurrentPatternAs::<IUIAutomationInvokePattern>(UIA_InvokePatternId)
                    .and_then(|p| p.Invoke())
                    .is_ok()
            };
        }
        true
    });
    ok
}

fn normalized(s: &str) -> String {
    s.chars()
        .filter(|c| c.is_alphanumeric())
        .flat_map(char::to_lowercase)
        .collect()
}

struct Snapshot {
    pin: String,
    tip: String,
    app: String,
    png: Vec<u8>,
}

impl Snapshot {
    fn score(&self, title: &str) -> usize {
        if !self.tip.is_empty() && self.tip == title {
            return usize::MAX;
        }
        [&self.tip, &self.app]
            .iter()
            .filter(|s| {
                s.len() >= 3
                    && (title.contains(s.as_str()) || (title.len() >= 3 && s.starts_with(title)))
            })
            .map(|s| s.len().min(title.len()))
            .max()
            .unwrap_or_default()
    }
}

fn snapshots() -> Vec<Snapshot> {
    let mut out = vec![];
    unsafe {
        let mut root = null_mut();
        if RegOpenKeyExW(
            HKEY_CURRENT_USER,
            win::wide(r"Control Panel\NotifyIconSettings").as_ptr(),
            0,
            KEY_READ,
            &mut root,
        ) != 0
        {
            return out;
        }
        for index in 0.. {
            let mut sub = [0u16; 256];
            let mut len = sub.len() as u32;
            if RegEnumKeyExW(
                root,
                index,
                sub.as_mut_ptr(),
                &mut len,
                null_mut(),
                null_mut(),
                null_mut(),
                null_mut(),
            ) != 0
            {
                break;
            }
            let text = |name: &str| {
                let mut buf = [0u16; 1024];
                let mut n = std::mem::size_of_val(&buf) as u32;
                if RegGetValueW(
                    root,
                    sub.as_ptr(),
                    win::wide(name).as_ptr(),
                    RRF_RT_REG_SZ,
                    null_mut(),
                    buf.as_mut_ptr().cast(),
                    &mut n,
                ) == 0
                {
                    win::from_buf(&buf)
                } else {
                    String::new()
                }
            };
            let mut png = vec![0u8; 65536];
            let mut n = png.len() as u32;
            if RegGetValueW(
                root,
                sub.as_ptr(),
                win::wide("IconSnapshot").as_ptr(),
                RRF_RT_REG_BINARY,
                null_mut(),
                png.as_mut_ptr().cast(),
                &mut n,
            ) != 0
            {
                continue;
            }
            png.truncate(n as usize);
            if !png.starts_with(b"\x89PNG\r\n\x1a\n") {
                continue;
            }
            let path = text("ExecutablePath");
            let stem = Path::new(&path)
                .file_stem()
                .and_then(|s| s.to_str())
                .unwrap_or("");
            // Explorer stores the executable, UIA gives the localized tooltip.
            let mut app = normalized(stem);
            app = match app.as_str() {
                "cloudflarewarp" => "cloudflare".to_owned(),
                "securityhealthsystray" => "windowssecurity".to_owned(),
                "nvdisplaycontainer" => "nvidia".to_owned(),
                "explorer" => match text("IconGuid").to_ascii_uppercase().as_str() {
                    "{7820AE78-23E3-4229-82C1-E41CB67D5B9C}" => "safelyremovehardware".to_owned(),
                    "{6DA68F06-00F1-4E6E-8158-7F1FFD4F9DB9}" => "bluetooth".to_owned(),
                    _ => String::new(),
                },
                _ => app,
            };
            // GUIDs survive app upgrades. For legacy icons Explorer's key
            // already distinguishes the executable and notification ID.
            let guid = text("IconGuid");
            let pin = if guid.is_empty() {
                win::from_buf(&sub)
            } else {
                guid
            };
            out.push(Snapshot {
                pin,
                app,
                tip: normalized(&text("InitialTooltip")),
                png,
            });
        }
        RegCloseKey(root);
    }
    out
}

pub fn items() -> String {
    let mut rows = vec![];
    visit(|id, title, _| {
        rows.push((id, title));
        false
    });
    if rows.is_empty() {
        return "[]".into();
    }
    let cache = snapshots();
    let items: Vec<_> = rows
        .into_iter()
        .map(|(id, title)| {
            let name = normalized(&title);
            let image = cache
                .iter()
                .map(|s| (s.score(&name), s))
                .filter(|(n, _)| *n > 0)
                .max_by_key(|(n, _)| *n);
            let pin = image.map(|(_, s)| s.pin.clone()).unwrap_or_else(|| {
                format!("name-{}", STANDARD.encode(Sha1::digest(name.as_bytes())))
            });
            let icon = image
                .map(|(_, s)| format!("data:image/png;base64,{}", STANDARD.encode(&s.png)))
                .unwrap_or_default();
            json!({"id":id, "pin":pin, "title":title, "icon":icon})
        })
        .collect();
    json!(items).to_string()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn artwork_requires_a_match() {
        let icon = Snapshot {
            pin: "123".into(),
            tip: "".into(),
            app: "telegram".into(),
            png: vec![],
        };
        assert!(icon.score(&normalized("Telegram Desktop (8)")) > 0);
        assert_eq!(icon.score(""), 0);
        assert_eq!(icon.score("unrelated"), 0);
    }
    #[test]
    fn pins_survive_normalization() {
        let pins = json!(["app1", "app2"]);
        assert_eq!(crate::bar::validate("tray_pins", &pins).unwrap(), pins);
        assert_eq!(
            crate::bar::normalize(json!({"tray_pins":pins}))["tray_pins"],
            pins
        );
        assert!(crate::bar::validate("tray_pins", &json!(["id", "id"])).is_err());
        assert!(crate::bar::validate("tray_pins", &json!([])).is_ok());
    }
}
