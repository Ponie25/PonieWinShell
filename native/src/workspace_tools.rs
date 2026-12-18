//! rice-niri, rice-rules @ f311fd2. Explicit Windows overrides only.
use crate::{ipc, komorebi, store, win};
use regex::Regex;
use serde_json::{json, Value};
use std::{
    collections::{HashMap, HashSet},
    path::Path,
    sync::{Arc, LazyLock, RwLock},
    time::Instant,
};

const FILE: &str = "windows-tools.json";
#[derive(Default)]
struct Prefs {
    data: Value,
    rules: Vec<(Regex, Value)>,
}
static CURRENT: LazyLock<RwLock<Arc<Prefs>>> = LazyLock::new(Default::default);
pub fn record_options() -> Value {
    CURRENT.read().unwrap().data["record"].clone()
}
fn read(root: &Path) -> Result<Value, String> {
    match std::fs::read(root.join(FILE)) {
        Ok(bytes) => serde_json::from_slice::<Value>(&bytes)
            .ok()
            .filter(Value::is_object)
            .ok_or("Invalid windows-tools.json".into()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(json!({})),
        Err(e) => Err(e.to_string()),
    }
}
fn array(v: &Value) -> &[Value] {
    v.as_array().map_or(&[], Vec::as_slice)
}
fn compile(data: &Value) -> Result<Prefs, String> {
    let mut rules = vec![];
    for r in array(&data["rules"]) {
        if r["on"] == false {
            continue;
        }
        let pat = r["match"].as_str().unwrap_or("").trim();
        if pat.is_empty() {
            return Err("Enter an app id or window title".into());
        }
        let re = Regex::new(pat).map_err(|e| e.to_string())?;
        let ws = r["ws"].as_str().unwrap_or("");
        if !ws.is_empty() && !matches!(ws.parse::<u32>(), Ok(1..=999)) {
            return Err("Workspace must be a number from 1 to 999".into());
        }
        if ws.is_empty() && r["float"] != true {
            return Err("Choose Float or enter a workspace".into());
        }
        rules.push((re, r.clone()));
    }
    Ok(Prefs {
        rules,
        data: data.clone(),
    })
}
pub fn load(root: &Path) -> Result<Value, String> {
    let data = read(root)?;
    if CURRENT.read().unwrap().data != data {
        *CURRENT.write().unwrap() = Arc::new(compile(&data)?)
    }
    Ok(data)
}
pub fn save(root: &Path, key: &str, raw: &str) -> Result<Value, String> {
    let mut data = read(root)?;
    let v: Value = serde_json::from_str(raw).map_err(|e| e.to_string())?;
    let valid = match key {
        "gaps" => {
            matches!(v["inner"].as_u64(), Some(0..=40))
                && matches!(v["outer"].as_u64(), Some(0..=80))
        }
        "border" => matches!(v.as_u64(), Some(0..=12)),
        "opacity" => matches!(v.as_u64(), Some(30..=100)),
        "rules" => v.is_array(),
        "isolate" => v.is_boolean(),
        "record" => v.is_object(),
        _ => false,
    };
    if !valid {
        return Err("Invalid option".into());
    }
    if data[key].is_object() && v.is_object() {
        data[key]
            .as_object_mut()
            .unwrap()
            .extend(v.as_object().unwrap().clone())
    } else {
        data[key] = v
    }
    let prefs = compile(&data)?;
    store::atomic(&root.join(FILE), data.to_string().as_bytes(), false)
        .map_err(|e| e.to_string())?;
    *CURRENT.write().unwrap() = Arc::new(prefs);
    Ok(data)
}
fn query(t: &str) -> Option<Value> {
    ipc::request(&json!({"type":t}), true, 1000)
}
fn send(t: &str, v: Value) -> bool {
    ipc::request(&json!({"type":t,"content":v}), false, 1000).is_some()
}
pub fn info() -> Option<Value> {
    let data = query("State")?;
    let global = query("GlobalState")?;
    let defaults = query("GenerateStaticConfig")?;
    let (_, m) = komorebi::focused_monitor(&data)?;
    let spaces = array(&m["workspaces"]["elements"]);
    let ws = spaces.get(m["workspaces"]["focused"].as_u64()? as usize)?;
    let padding = |name: &str| {
        ws[name]
            .as_i64()
            .or_else(|| m[name].as_i64())
            .or_else(|| defaults[format!("default_{name}")].as_i64())
    };
    let inner = padding("container_padding")?;
    let outer = padding("workspace_padding")? + inner;
    let windows = spaces
        .iter()
        .flat_map(komorebi::members)
        .map(|w| json!({"cls":w["exe"],"title":w["title"]}))
        .collect::<Vec<_>>();
    let opacity = if global["transparency_enabled"] == true {
        (global["transparency_alpha"].as_i64()? * 100 + 127) / 255
    } else {
        100
    };
    Some(
        json!({"windows":windows,"inner":inner,"outer":outer,"border":if global["border_enabled"]==true{global["border_width"].clone()}else{json!(0)},"opacity":opacity}),
    )
}
fn padding(inner: u64, outer: u64) -> (u64, u64) {
    (inner, outer.max(2 * inner) - inner)
}
pub fn apply_layout(p: &Value, only: Option<&str>) -> bool {
    let mut ok = true;
    if only.is_none_or(|k| k == "gaps") {
        if let (Some(gi @ 0..=40), Some(go @ 0..=80)) =
            (p["gaps"]["inner"].as_u64(), p["gaps"]["outer"].as_u64())
        {
            let Some(data) = query("State") else {
                return false;
            };
            let (inner, margin) = padding(gi, go);
            for (mi, m) in array(&data["monitors"]["elements"]).iter().enumerate() {
                for (wi, ws) in array(&m["workspaces"]["elements"]).iter().enumerate() {
                    if ws["container_padding"] != inner {
                        ok &= send("ContainerPadding", json!([mi, wi, inner]))
                    }
                    if ws["workspace_padding"] != margin {
                        ok &= send("WorkspacePadding", json!([mi, wi, margin]))
                    }
                }
            }
        }
    }
    if only.is_none_or(|k| k == "border") {
        if let Some(n @ 0..=12) = p["border"].as_u64() {
            if n > 0 {
                ok &= send("BorderWidth", json!(n))
            }
            ok &= send("Border", json!(n > 0))
        }
    }
    if only.is_none_or(|k| k == "opacity") {
        if let Some(n @ 30..=100) = p["opacity"].as_u64() {
            if n < 100 {
                ok &= send("TransparencyAlpha", json!((n * 255 + 50) / 100))
            }
            ok &= send("Transparency", json!(n < 100))
        }
    }
    ok
}

#[derive(Default)]
pub struct Observer {
    foreground: Option<(usize, u32)>,
    topology: Vec<usize>,
    done: HashSet<usize>,
    pending: HashMap<usize, Instant>,
}
struct Action {
    previous: Option<(usize, u32)>,
    id: usize,
    pid: u32,
    rule: Value,
}
#[derive(Default)]
pub struct Changes {
    layout: Option<Value>,
    actions: Vec<Action>,
    disable_game: bool,
}
impl Observer {
    pub fn observe(&mut self, data: &Value) -> Changes {
        let prefs = CURRENT.read().unwrap().clone();
        let mut result = Changes {
            disable_game: prefs.data["isolate"] == false,
            ..Default::default()
        };
        let monitors = array(&data["monitors"]["elements"]);
        if monitors.is_empty() {
            return result;
        }
        let initial = self.topology.is_empty();
        let next = monitors
            .iter()
            .map(|m| array(&m["workspaces"]["elements"]).len())
            .collect::<Vec<_>>();
        if next != self.topology
            && (prefs.data["gaps"].is_object()
                || initial
                    && (prefs.data["opacity"].is_number() || prefs.data["border"].is_number()))
        {
            result.layout = Some(prefs.data.clone());
        }
        self.topology = next;
        let mut alive = HashSet::new();
        for w in monitors
            .iter()
            .flat_map(|m| array(&m["workspaces"]["elements"]))
            .flat_map(komorebi::members)
        {
            let Some(id) = w["hwnd"].as_u64().map(|x| x as usize) else {
                continue;
            };
            alive.insert(id);
            if initial || prefs.rules.is_empty() || self.done.contains(&id) {
                self.done.insert(id);
                continue;
            }
            let first = self.pending.entry(id).or_insert_with(Instant::now);
            if first.elapsed().as_secs() >= 4 {
                self.done.insert(id);
                continue;
            }
            if let Some((_, r)) = prefs.rules.iter().find(|(re, r)| {
                let field = if r["by"] == "title" { "title" } else { "exe" };
                w[field]
                    .as_str()
                    .is_some_and(|s| !s.is_empty() && re.is_match(s))
            }) {
                self.done.insert(id);
                result.actions.push(Action {
                    previous: self.foreground,
                    id,
                    pid: win::pid(id),
                    rule: r.clone(),
                })
            }
        }
        if let Some(key) = win::foreground().filter(|(id, _)| alive.contains(id)) {
            self.foreground = Some(key);
        }
        self.done.retain(|id| alive.contains(id));
        self.pending
            .retain(|id, _| alive.contains(id) && !self.done.contains(id));
        result
    }
}
impl Changes {
    pub fn isolate(&self, id: usize) -> bool {
        !self.disable_game && !self.actions.iter().any(|a| a.id == id)
    }
    pub fn empty(&self) -> bool {
        self.actions.is_empty() && self.layout.is_none()
    }
    pub fn apply(self) {
        if let Some(p) = self.layout {
            apply_layout(&p, None);
        }
        for a in self.actions {
            a.apply();
        }
    }
}
impl Action {
    fn apply(&self) -> Option<()> {
        let (id, pid) = (self.id, self.pid);
        // Komorebi emits Show before Windows delivers the first Activate.
        // Coalesce that burst off the UI and subscription threads.
        // A silent move must also let the initial placement animation settle.
        let delay = if self.rule["silent"] == true {
            400
        } else {
            100
        };
        std::thread::sleep(std::time::Duration::from_millis(delay));
        let state = query("State")?;
        let (mi, m) = komorebi::focused_monitor(&state)?;
        let spaces = array(&m["workspaces"]["elements"]);
        let src = spaces
            .iter()
            .position(|ws| komorebi::members(ws).any(|w| w["hwnd"] == id))?;
        if pid == 0 || win::pid(id) != pid {
            return None;
        }
        let active = || m["workspaces"]["focused"] == src && win::foreground() == Some((id, pid));
        if self.rule["float"] == true
            && !komorebi::floating(&spaces[src])
                .iter()
                .any(|w| w["hwnd"] == id)
            && active()
        {
            query_no_reply("ToggleFloat")?;
            // Wait for the layer switch before handing focus back.
            std::thread::sleep(std::time::Duration::from_millis(100));
            let updated = query("State")?;
            if !komorebi::floating(
                &updated["monitors"]["elements"][mi]["workspaces"]["elements"][src],
            )
            .iter()
            .any(|w| w["hwnd"] == id)
            {
                return None;
            }
        }
        let dst = self.rule["ws"]
            .as_str()?
            .parse::<usize>()
            .ok()?
            .checked_sub(1)?;
        if dst == src {
            return Some(());
        }
        if dst >= spaces.len() {
            send("EnsureWorkspaces", json!([mi, dst + 1])).then_some(())?;
            let layout = &spaces.last()?["layout"]["Default"];
            if layout.is_string() {
                send("WorkspaceLayout", json!([mi, dst, layout]));
            }
        }
        // A queued WinEvent for the newly focused window can pull its
        // destination into view. Return focus before moving it in the background.
        if self.rule["silent"] == true && active() {
            let fallback = komorebi::members(&spaces[src])
                .filter_map(|w| w["hwnd"].as_u64().map(|v| v as usize))
                .find(|&hwnd| hwnd != id);
            let prior = self
                .previous
                .filter(|&(hwnd, owner)| {
                    hwnd != id
                        && win::pid(hwnd) == owner
                        && komorebi::members(&spaces[src]).any(|w| w["hwnd"] == hwnd)
                })
                .map(|p| p.0)
                .or(fallback);
            if let Some(hwnd) = prior {
                ipc::request(
                    &json!({"type":"FocusWorkspacePreview","content":[src,hwnd]}),
                    true,
                    1000,
                )?;
                // FocusWorkspacePreview queues a focus event in Komorebi.
                // Drain it before the moved HWND belongs to another desktop.
                std::thread::sleep(std::time::Duration::from_millis(100));
                if win::pid(id) != pid {
                    return None;
                }
            }
        }
        let action = if self.rule["silent"] != true && active() {
            "MoveWorkspaceFollow"
        } else {
            "MoveWorkspacePreview"
        };
        let guard = last_input();
        #[cfg(test)]
        println!(
            "dispatch {action} {src} -> {dst}, active {} input {guard:?}",
            active()
        );
        ipc::request(
            &json!({"type":action,"content":[src,dst,id,pid]}),
            true,
            1000,
        )
        .filter(|v| *v == true)?;
        // Windows may deliver a late Activate after a successful silent move.
        // Never counteract a new keyboard or mouse decision.
        if self.rule["silent"] == true && m["workspaces"]["focused"] == src && guard.is_some() {
            std::thread::sleep(std::time::Duration::from_millis(300));
            let latest = query("State")?;
            let (monitor, current) = komorebi::focused_monitor(&latest)?;
            let target = &current["workspaces"]["elements"][dst];
            #[cfg(test)]
            println!(
                "late focus {} active {} input {:?}",
                current["workspaces"]["focused"],
                active(),
                last_input()
            );
            if monitor == mi
                && current["workspaces"]["focused"] == dst
                && komorebi::members(target).any(|w| w["hwnd"] == id)
                && win::pid(id) == pid
                && guard == last_input()
            {
                ipc::request(
                    &json!({"type":"FocusWorkspacePreview","content":[src,0]}),
                    true,
                    1000,
                )?;
            }
        }
        Some(())
    }
}
fn last_input() -> Option<u32> {
    use windows_sys::Win32::UI::Input::KeyboardAndMouse::{GetLastInputInfo, LASTINPUTINFO};
    let mut info = LASTINPUTINFO {
        cbSize: std::mem::size_of::<LASTINPUTINFO>() as u32,
        dwTime: 0,
    };
    (unsafe { GetLastInputInfo(&mut info) } != 0).then_some(info.dwTime)
}
fn query_no_reply(name: &str) -> Option<Value> {
    ipc::request(&json!({"type":name}), false, 1000)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn window_open_event() {
        // Only the integration harness creates this disposable window.
        let Ok(mode) = std::env::var("PONIE_TEST_RULE_WINDOW") else {
            return;
        };
        let state = query("State").unwrap();
        let (_, m) = komorebi::focused_monitor(&state).unwrap();
        let from = m["workspaces"]["focused"].as_u64().unwrap();
        let to = (from + 1) % array(&m["workspaces"]["elements"]).len() as u64;
        assert_ne!(from, to);
        let r = json!({"match":"^PonieDummy[.]exe$","float":mode=="float","silent":mode!="follow","ws":(to+1).to_string()});
        let mut data = Observer::default();
        *CURRENT.write().unwrap() = Arc::new(compile(&json!({"rules":[r]})).unwrap());
        let (tx, rx) = std::sync::mpsc::channel();
        let _sub = ipc::Subscriber::start(move |s| {
            for a in data.observe(&s).actions {
                let _ = tx.send(a);
            }
        })
        .unwrap();
        println!("ready {from} -> {to}");
        let a = rx.recv_timeout(std::time::Duration::from_secs(6)).unwrap();
        println!(
            "active {} pid {}",
            win::foreground() == Some((a.id, a.pid)),
            a.pid
        );
        a.apply().unwrap();
        std::thread::sleep(std::time::Duration::from_millis(780));
        let state = query("State").unwrap();
        let (_, m) = komorebi::focused_monitor(&state).unwrap();
        let ws = &m["workspaces"]["elements"][to as usize];
        let float = komorebi::floating(ws).iter().any(|w| w["hwnd"] == a.id);
        println!("float {float} focus {}", m["workspaces"]["focused"]);
        assert!(komorebi::members(ws).any(|w| w["hwnd"] == a.id));
        assert_eq!(float, mode == "float");
        assert_eq!(
            m["workspaces"]["focused"],
            if mode == "follow" { to } else { from }
        );
    }
    #[test]
    fn niri_gaps_are_per_side() {
        assert_eq!(padding(8, 24), (8, 16));
        assert_eq!(padding(8, 11), (8, 8));
        assert_eq!(padding(0, 0), (0, 0));
    }
    #[test]
    fn reject_bad_rules() {
        assert!(compile(&json!({"rules":[{"match":"[","float":true}]})).is_err());
        assert!(compile(&json!({"rules":[{"match":"x","ws":"0"}]})).is_err());
        assert!(compile(&json!({"rules":[{"match":"^test\\.exe$","ws":"3"}]})).is_ok());
    }
}
