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
    UI::WindowsAndMessaging::{
        FindWindowExW, FindWindowW, GetForegroundWindow, IsWindowVisible, SetForegroundWindow,
    },
};

fn overflow() -> windows_sys::Win32::Foundation::HWND {
    unsafe {
        FindWindowW(
            windows_sys::w!("TopLevelWindowForOverflowXamlIsland"),
            null(),
        )
    }
}

// Explorer creates the overflow UIA tree lazily on the first chevron press.
// Only the serial tray worker may prime it, never the icon action path.
fn prepare_overflow(retry: bool) {
    use std::{cell::Cell, thread::sleep, time::Duration};
    thread_local! { static ATTEMPT: Cell<(u32, usize)> = const { Cell::new((0, 0)) }; }
    if !overflow().is_null() {
        return;
    }
    let _apt = win::Apartment::mta();
    unsafe {
        let task = FindWindowW(windows_sys::w!("Shell_TrayWnd"), null());
        let pid = win::pid(task as usize);
        let session = (pid, task as usize);
        if pid == 0 || (!retry && ATTEMPT.get() == session) {
            return;
        }
        let bridge = FindWindowExW(
            task,
            null_mut(),
            windows_sys::w!("Windows.UI.Composition.DesktopWindowContentBridge"),
            null(),
        );
        if bridge.is_null() || win::pid(bridge as usize) != pid {
            return;
        }
        let Ok(uia): windows::core::Result<IUIAutomation> =
            CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER)
        else {
            return;
        };
        let Ok(buttons) = uia.ElementFromHandle(HWND(bridge)).and_then(|root| {
            let cond = uia.CreatePropertyCondition(
                UIA_ClassNamePropertyId,
                &VARIANT::from("SystemTray.NormalButton"),
            )?;
            root.FindAll(TreeScope_Descendants, &cond)
        }) else {
            return;
        };
        for i in 0..buttons.Length().unwrap_or(0) {
            let Ok(button) = buttons.GetElement(i) else {
                continue;
            };
            if !is_chevron(
                &button.CurrentAutomationId().unwrap_or_default().to_string(),
                &button.CurrentName().unwrap_or_default().to_string(),
            ) {
                continue;
            }
            let Ok(toggle) =
                button.GetCurrentPatternAs::<IUIAutomationInvokePattern>(UIA_InvokePatternId)
            else {
                return;
            };
            let origin = GetForegroundWindow();
            let owner = win::pid(origin as usize);
            if !overflow().is_null() {
                return;
            }
            ATTEMPT.set(session);
            if toggle.Invoke().is_err() {
                return;
            }
            // Creation, layout and showing are separate events. A second
            // Invoke before the island becomes visible can leave it open.
            for _ in 0..100 {
                let island = overflow();
                if !island.is_null() && IsWindowVisible(island) != 0 {
                    if win::pid(island as usize) != pid {
                        return;
                    }
                    let _ = toggle.Invoke();
                    for _ in 0..50 {
                        if IsWindowVisible(island) == 0 {
                            break;
                        }
                        sleep(Duration::from_millis(10));
                    }
                    let current = GetForegroundWindow();
                    if (current == task || current == island)
                        && owner != 0
                        && win::pid(origin as usize) == owner
                        && IsWindowVisible(origin) != 0
                    {
                        SetForegroundWindow(origin);
                    }
                    break;
                }
                sleep(Duration::from_millis(10));
            }
            return;
        }
    }
}

fn is_chevron(id: &str, label: &str) -> bool {
    // Never invoke a NotifyItemIcon or an arbitrary system button.
    id == "SystemTrayIcon"
        && (label.eq_ignore_ascii_case("Show hidden icons")
            || label.eq_ignore_ascii_case("Show hidden icons Show")
            || label == "Hiển thị biểu tượng ẩn")
}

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
        for parent in [task, overflow()] {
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

// QsMenuOpener counterpart. Explorer has no tree until the application opens
// its popup. Leave unfamiliar, nested or inaccessible menus entirely native.
#[derive(Clone)]
pub struct Menu {
    pub key: String,
    pub rows: serde_json::Value,
    pid: u32,
}
fn popups() -> Vec<usize> {
    use windows_sys::Win32::UI::WindowsAndMessaging::*;
    unsafe extern "system" fn collect(h: windows_sys::Win32::Foundation::HWND, l: isize) -> i32 {
        unsafe {
            if IsWindowVisible(h) != 0 {
                let class = crate::active::class(h as usize);
                if class == "#32768" || class.starts_with("WindowsForms10.Window.") {
                    (*(l as *mut Vec<usize>)).push(h as usize);
                }
            }
        }
        1
    }
    let mut out = vec![];
    unsafe {
        EnumWindows(Some(collect), &mut out as *mut _ as isize);
    }
    out
}
fn menu_rows(h: usize) -> Option<(serde_json::Value, Vec<Option<IUIAutomationInvokePattern>>)> {
    unsafe {
        let uia: IUIAutomation =
            CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER).ok()?;
        let root = uia.ElementFromHandle(HWND(h as _)).ok()?;
        if root.CurrentControlType().ok()? != UIA_MenuControlTypeId {
            return None;
        }
        let all = uia.CreateTrueCondition().ok()?;
        let nodes = root.FindAll(TreeScope_Children, &all).ok()?;
        let count = nodes.Length().ok()?;
        if !(1..=100).contains(&count) {
            return None;
        }
        let mut rows = Vec::new();
        let mut calls = Vec::new();
        for i in 0..count {
            let node = nodes.GetElement(i).ok()?;
            let kind = node.CurrentControlType().ok()?;
            if kind == UIA_SeparatorControlTypeId {
                rows.push(
                    json!({"isSeparator":true,"text":"","enabled":false,"icon":"","buttonType":0}),
                );
                calls.push(None);
                continue;
            }
            // WinForms can expose a nested ToolStrip as children without
            // implementing ExpandCollapse. Keep Explorer's live menu intact.
            if kind != UIA_MenuItemControlTypeId
                || node.FindAll(TreeScope_Children, &all).ok()?.Length().ok()? != 0
            {
                return None;
            }
            let text = node.CurrentName().ok()?.to_string();
            if text.trim().is_empty() {
                return None;
            }
            if let Ok(sub) = node.GetCurrentPatternAs::<IUIAutomationExpandCollapsePattern>(
                UIA_ExpandCollapsePatternId,
            ) {
                if sub.CurrentExpandCollapseState().ok()? != ExpandCollapseState_LeafNode {
                    return None;
                }
            }
            let enabled = node.CurrentIsEnabled().ok()?.as_bool();
            let toggle = node
                .GetCurrentPatternAs::<IUIAutomationTogglePattern>(UIA_TogglePatternId)
                .ok();
            let checked =
                toggle.as_ref().and_then(|t| t.CurrentToggleState().ok()) == Some(ToggleState_On);
            rows.push(json!({"text":text,"enabled":enabled,"icon":"","isSeparator":false,"hasChildren":false,
                "buttonType":if toggle.is_some(){1}else{0},"checkState":if checked{2}else{0}}));
            calls.push(if enabled {
                Some(
                    node.GetCurrentPatternAs::<IUIAutomationInvokePattern>(UIA_InvokePatternId)
                        .ok()?,
                )
            } else {
                None
            });
        }
        if calls.iter().all(Option::is_none) {
            return None;
        }
        Some((serde_json::Value::Array(rows), calls))
    }
}
fn matches_selection(menu: &Menu, pid: u32, rows: &serde_json::Value, i: usize) -> bool {
    menu.pid == pid && menu.rows == *rows && rows[i]["enabled"] == true
}
pub fn popup(key: &str, selection: Option<(Menu, usize)>) -> Option<Menu> {
    use std::{thread::sleep, time::Duration};
    use windows_sys::Win32::UI::WindowsAndMessaging::*;
    let _apt = win::Apartment::mta();
    let old = popups();
    if !activate(key, true) {
        return None;
    }
    for _ in 0..18 {
        sleep(Duration::from_millis(12));
        let (fg, pid) = match win::foreground() {
            Some(x) => x,
            None => continue,
        };
        let Some(h) = popups()
            .into_iter()
            .find(|h| !old.contains(h) && win::pid(*h) == pid)
        else {
            continue;
        };
        let (rows, calls) = menu_rows(h)?;
        if win::pid(h) != pid
            || unsafe { IsWindowVisible(h as _) } == 0
            || win::foreground() != Some((fg, pid))
        {
            return None;
        }
        if let Some((menu, i)) = selection {
            // UIA elements expire on dismissal. Confirm owner, order, enabled
            // states and every label again before dispatching the selection.
            if matches_selection(&menu, pid, &rows, i) {
                if let Some(Some(p)) = calls.get(i) {
                    unsafe {
                        let _ = p.Invoke();
                    }
                }
            }
            return None;
        }
        unsafe {
            if PostMessageW(h as _, WM_KEYDOWN, 27, 1) == 0 {
                return None;
            }
            for _ in 0..20 {
                sleep(Duration::from_millis(8));
                if IsWindowVisible(h as _) == 0 {
                    return Some(Menu {
                        key: key.into(),
                        pid,
                        rows,
                    });
                }
            }
        }
        break;
    }
    None
}

#[test]
fn reject_changed_tray_commands() {
    let rows = json!([{"text":"Open","enabled":true},{"text":"Exit","enabled":false}]);
    let menu = Menu {
        key: "sample".into(),
        pid: 24,
        rows: rows.clone(),
    };
    assert!(matches_selection(&menu, 24, &rows, 0));
    assert!(!matches_selection(&menu, 25, &rows, 0));
    assert!(!matches_selection(&menu, 24, &rows, 1));
    assert!(!matches_selection(&menu, 24, &rows, 2));
    assert!(!matches_selection(
        &menu,
        24,
        &json!([{"text":"Exit","enabled":true}]),
        0
    ));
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

pub fn items(initialize: bool, retry: bool) -> String {
    if initialize {
        prepare_overflow(retry);
    }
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
    fn prime_only_the_explorer_chevron() {
        assert!(is_chevron("SystemTrayIcon", "Show Hidden Icons"));
        assert!(!is_chevron("NotifyItemIcon", "Show Hidden Icons"));
        assert!(!is_chevron("SystemTrayIcon", "Show Hidden Icons Hide"));
        assert!(!is_chevron("SystemTrayIcon", "Volume"));
    }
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
