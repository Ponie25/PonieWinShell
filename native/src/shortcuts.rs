//! backend/appbar.py PanelShortcuts and the scoped shortcut editor.
use crate::{config::ffi, store::DEFAULTS};
use cxx_qt_lib::QString;
use serde_json::{json, Value};
use std::{cell::RefCell, ptr::null_mut};
use windows_sys::Win32::UI::{Input::KeyboardAndMouse::*, WindowsAndMessaging::*};

const SNIP: (u32, u32) = (12, 83);
const PRINT: (u32, u32) = (0, 44);
const WALLPAPER: (u32, u32) = (8, 87);

// The hook eats W, so Explorer otherwise sees a bare Win press on release.
// Send a balanced, unassigned VK while Win is still down (AHK menu masking).
fn mask_start() {
    let pair = [0, KEYEVENTF_KEYUP].map(|flags| INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: 0xe8,
                dwFlags: flags,
                ..Default::default()
            },
        },
    });
    // SAFETY: both INPUT records are initialized and valid for the call.
    unsafe {
        SendInput(
            pair.len() as u32,
            pair.as_ptr(),
            std::mem::size_of::<INPUT>() as i32,
        );
    }
}

fn reserved(name: &str, pair: (u32, u32)) -> bool {
    matches!(
        (name, pair),
        ("snip" | "snip_alt", SNIP | PRINT) | ("wallpaper", WALLPAPER)
    )
}
const NAMED: &[(u32, u32)] = &[
    (0x1000004, 13),
    (32, 32),
    (0x1000001, 9),
    (0x1000009, 44),
    (0x1000003, 8),
    (0x1000007, 46),
    (0x1000006, 45),
    (0x1000010, 36),
    (0x1000011, 35),
    (0x1000016, 33),
    (0x1000017, 34),
    (0x1000012, 37),
    (0x1000013, 38),
    (0x1000014, 39),
    (0x1000015, 40),
    (45, 189),
    (61, 187),
    (44, 188),
    (46, 190),
    (47, 191),
    (59, 186),
    (91, 219),
    (93, 221),
    (92, 220),
    (96, 192),
    (39, 222),
];
const F1: u32 = 0x1000030;

fn parse(text: &str) -> Option<(u32, u32)> {
    let combined = ffi::parseKey(&QString::from(text.replace("Win+", "Meta+")));
    let key = combined & 0x01ff_ffff;
    let mods = ((combined >> 27) & 1)
        | ((combined >> 25) & 2)
        | ((combined >> 23) & 4)
        | ((combined >> 25) & 8);
    let vk = match key {
        0x1000009 => 44,
        k if (F1..F1 + 24).contains(&k) => 112 + k - F1,
        _ if mods & 11 == 0 => return None,
        48..=57 | 65..=90 => key,
        _ => NAMED.iter().find(|p| p.0 == key)?.1,
    };
    Some((mods, vk))
}
fn qt(vk: u32) -> Option<u32> {
    match vk {
        112..=135 => Some(F1 + vk - 112),
        48..=57 | 65..=90 => Some(vk),
        _ => Some(NAMED.iter().find(|p| p.1 == vk)?.0),
    }
}
fn definitions() -> &'static serde_json::Map<String, Value> {
    DEFAULTS["shortcuts"].as_object().unwrap()
}
pub fn definitions_json() -> QString {
    QString::from(
        Value::Array(
            definitions()
                .iter()
                .map(|(k, p)| json!({"key":k,"label":p[0],"default":p[1]}))
                .collect(),
        )
        .to_string(),
    )
}
pub fn known(name: &str) -> bool {
    definitions().contains_key(name)
}
pub fn conflict(name: &str, text: &str, current: &Value) -> String {
    if text.is_empty() {
        return String::new();
    }
    let Some(pair) = parse(text).filter(|p| p.1 != 123) else {
        return "Unsupported shortcut.".into();
    };
    for (k, label) in definitions() {
        if k != name && current[k].as_str().and_then(parse) == Some(pair) {
            return label[0].as_str().unwrap().into();
        }
    }
    if reserved(name, pair)
        || (current[name].as_str().and_then(parse) == Some(pair)
            && registered(name, current[name].as_str().unwrap_or_default()) == Some(true))
    {
        return String::new();
    }
    if probe(pair) {
        String::new()
    } else {
        "Windows or another app".into()
    }
}
fn probe(pair: (u32, u32)) -> bool {
    #[cfg(not(test))]
    unsafe {
        if RegisterHotKey(null_mut(), 0x3ffe, pair.0 | MOD_NOREPEAT, pair.1) != 0 {
            UnregisterHotKey(null_mut(), 0x3ffe);
            return true;
        }
    }
    let _ = pair;
    false
}

// Settings and the shell share the same GUI thread and process.
#[derive(Default)]
struct Session {
    keys: Vec<(String, String, bool)>,
    hook: usize,
    // Windows can own Print, Win+Shift+S and Win+W. Use the same hook for all three.
    hooked: Vec<(usize, (u32, u32))>,
    editing: bool,
    held: [u64; 4],
    // WinPrefixDown in niri-hotkeys.ahk can withhold Win from Windows.
    // Track both sides separately without consuming the modifiers.
    win_prefix: [Option<(bool, usize)>; 2],
}
thread_local! {static SESSION:RefCell<Session>=RefCell::default();}
pub fn registered(name: &str, text: &str) -> Option<bool> {
    SESSION.with_borrow(|s| {
        s.keys
            .iter()
            .find(|(k, v, _)| k == name && v == text)
            .map(|e| e.2)
    })
}
pub fn action(id: usize) -> String {
    SESSION.with_borrow(|s| match id.checked_sub(1).and_then(|n| s.keys.get(n)) {
        Some((name, _, true)) if name == "launcher_alt" => "launcher".into(),
        Some((name, _, true)) if name == "snip_alt" => "snip".into(),
        Some((name, _, true)) => name.clone(),
        _ => String::new(),
    })
}
impl Session {
    fn update_hook(&mut self) -> bool {
        if self.editing || !self.hooked.is_empty() {
            if self.hook == 0 {
                self.hook =
                    unsafe { SetWindowsHookExW(WH_KEYBOARD_LL, Some(on_key), null_mut(), 0) }
                        as usize;
            }
            return self.hook != 0;
        }
        if self.hook != 0 {
            unsafe {
                UnhookWindowsHookEx(self.hook as _);
            }
            self.hook = 0;
            self.held = [0; 4];
            self.win_prefix = [None; 2];
        }
        true
    }
    fn reset(&mut self) {
        for (n, (_, _, active)) in self.keys.drain(..).enumerate() {
            if active && !self.hooked.iter().any(|(id, _)| *id == n + 1) {
                unsafe {
                    UnregisterHotKey(null_mut(), (n + 1) as i32);
                }
            }
        }
        self.hooked.clear();
        self.update_hook();
    }
    fn consume(&mut self, vk: u32, down: bool, injected: bool, extra: usize) -> bool {
        if vk >= 256 {
            return false;
        }
        if matches!(vk, 91 | 92) {
            // AHK masks Win with a synthetic up before forwarding the chord.
            // Only the matching sender can end a synthetic press. Always
            // honor a physical release, including after a modifier repeat.
            let side = &mut self.win_prefix[(vk - 91) as usize];
            if down {
                if !injected || side.is_none() {
                    *side = Some((injected, extra));
                }
            } else if !injected || *side == Some((true, extra)) {
                *side = None;
            }
        }
        let i = (vk / 64) as usize;
        let bit = 1u64 << (vk % 64);
        if self.held[i] & bit != 0 {
            if !down {
                self.held[i] &= !bit
            }
            return true;
        }
        if !down {
            return false;
        }
        let editing = self.editing && ffi::editorFocused();
        if !editing && !self.hooked.iter().any(|(_, (_, key))| *key == vk) {
            return false;
        }
        let pressed = |k: i32| unsafe { GetAsyncKeyState(k) < 0 };
        let forwarded_win = pressed(91) || pressed(92);
        let win = forwarded_win
            || self.held[1] & (3 << 27) != 0
            || (vk == WALLPAPER.1 && self.win_prefix.iter().any(Option::is_some));
        let mods = (win as u32) * 8
            + (pressed(16) as u32) * 4
            + (pressed(17) as u32) * 2
            + pressed(18) as u32;
        if editing {
            if !matches!(vk, 91 | 92) {
                let Some(key) = qt(vk) else { return false };
                ffi::postEditorKey(key, mods);
            }
        } else {
            let Some((id, _)) = self.hooked.iter().find(|(_, pair)| *pair == (mods, vk)) else {
                return false;
            };
            if unsafe { PostMessageW(null_mut(), WM_HOTKEY, *id, 0) } == 0 {
                return false;
            }
            // A withheld Win never reaches Explorer. In that case an
            // injected mask would instead go to the active application.
            if (mods, vk) == WALLPAPER && forwarded_win {
                mask_start();
            }
        }
        self.held[i] |= bit;
        true
    }
}
unsafe extern "system" fn on_key(code: i32, w: usize, l: isize) -> isize {
    if code == 0 && l != 0 {
        let event = unsafe { &*(l as *const KBDLLHOOKSTRUCT) };
        if SESSION
            .try_with(|s| {
                s.try_borrow_mut().is_ok_and(|mut s| {
                    s.consume(
                        event.vkCode,
                        matches!(w as u32, WM_KEYDOWN | WM_SYSKEYDOWN),
                        event.flags & LLKHF_INJECTED != 0,
                        event.dwExtraInfo,
                    )
                })
            })
            .unwrap_or(false)
        {
            return 1;
        }
    }
    unsafe { CallNextHookEx(null_mut(), code, w, l) }
}
pub fn edit(active: bool) -> bool {
    SESSION.with_borrow_mut(|s| {
        s.editing = active;
        if !s.update_hook() {
            s.editing = false;
            return false;
        }
        true
    })
}
pub fn stop() {
    SESSION.with_borrow_mut(|s| {
        s.editing = false;
        s.reset()
    })
}
pub fn bind(current: &Value) {
    SESSION.with_borrow_mut(|s| {
        if !s.keys.is_empty() && s.keys.iter().all(|(k, v, _)| current[k] == *v) {
            return;
        }
        s.reset();
        for (n, k) in definitions().keys().enumerate() {
            let text = current[k].as_str().unwrap_or_default();
            let active = match parse(text) {
                Some(pair) if reserved(k, pair) => {
                    s.hooked.push((n + 1, pair));
                    if s.update_hook() {
                        true
                    } else {
                        s.hooked.pop();
                        false
                    }
                }
                Some((mods, vk)) => unsafe {
                    RegisterHotKey(null_mut(), (n + 1) as i32, mods | MOD_NOREPEAT, vk) != 0
                },
                None => false,
            };
            if !text.is_empty() && !active {
                eprintln!("Global shortcut unavailable for {k}")
            }
            s.keys.push((k.clone(), text.into(), active));
        }
    })
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn withheld_win_keys_are_independent_and_released() {
        let mut session = Session::default();
        for (vk, down, expected) in [
            (91, true, 1),
            (91, true, 1),
            (92, true, 3),
            (91, false, 2),
            (92, false, 0),
        ] {
            assert!(!session.consume(vk, down, false, 0));
            let [left, right] = session.win_prefix;
            assert_eq!(left.is_some() as u8 + 2 * right.is_some() as u8, expected);
        }
        assert!(!session.consume(WALLPAPER.1, true, false, 0));
        assert!(!session.consume(WALLPAPER.1, false, false, 0));
    }
    #[test]
    fn synthetic_win_mask_does_not_end_the_original_press() {
        for injected in [false, true] {
            for vk in [91, 92] {
                let mut s = Session::default();
                let side = (vk - 91) as usize;
                assert!(!s.consume(vk, true, injected, 1));
                assert!(!s.consume(vk, false, true, 2));
                assert_eq!(s.win_prefix[side], Some((injected, 1)));
                assert!(!s.consume(vk, true, true, 2));
                assert!(!s.consume(vk, false, true, 2));
                assert_eq!(s.win_prefix[side], Some((injected, 1)));
                assert!(!s.consume(vk, false, injected, 1));
                assert_eq!(s.win_prefix, [None; 2]);
            }
        }
    }
    #[test]
    fn portable() {
        for (s, p) in [
            ("Win+Shift+S", Some(SNIP)),
            ("Win+W", Some(WALLPAPER)),
            ("Shift+Print", Some((4, 44))),
            ("Alt+Space", Some((1, 32))),
            ("Meta+R", Some((8, 82))),
            ("Ctrl+Alt+F24", Some((3, 135))),
            ("Ctrl+PgUp", Some((2, 33))),
            ("F1", Some((0, 112))),
            ("Shift+S", None),
            ("Ctrl+K, Ctrl+C", None),
            ("", None),
        ] {
            assert_eq!(parse(s), p, "{s}")
        }
        for &(k, v) in NAMED {
            assert_eq!(qt(v), Some(k))
        }
        let cur = json!({"snip":"Print","launcher":"Alt+Space"});
        assert_eq!(conflict("snip", "Alt+Space", &cur), "Launcher");
        assert_eq!(conflict("snip", "F12", &cur), "Unsupported shortcut.");
        assert_eq!(conflict("snip", "Meta+Shift+S", &cur), "");
        assert_eq!(conflict("snip_alt", "Win+Shift+S", &cur), "");
        assert_eq!(conflict("snip", "Print", &cur), "");
        assert_eq!(conflict("snip_alt", "Print", &cur), "Capture");
        assert!(!reserved("snip", (1, 44)));
        assert!(!reserved("snip", (8, 44)));
        assert_eq!(conflict("wallpaper", "Meta+W", &cur), "");
        assert!(!reserved("wallpaper", (12, 87)));
        assert_eq!(
            conflict("launcher", "Win+W", &json!({"wallpaper":"Meta+W"})),
            "Wallpaper picker"
        );
        assert_eq!(conflict("snip", "", &cur), "");
    }
}
