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
        _ => layout_command(key, &v).is_some(),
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
// SocketMessage at 72aa4c9. Never pass a profile key through as a command.
const BORDER_KINDS: &[(&str, &str)] = &[
    ("single", "Single"), ("unfocused", "Unfocused"), ("floating", "Floating"),
    ("stack", "Stack"), ("monocle", "Monocle"), ("unfocused_locked", "UnfocusedLocked"),
];

fn rgb_hex(rgb: &Value) -> Option<String> {
    let channel = |k: &str| u8::try_from(rgb[k].as_u64()?).ok();
    Some(format!("#{:02X}{:02X}{:02X}", channel("r")?, channel("g")?, channel("b")?))
}

fn layout_command(key: &str, v: &Value) -> Option<(&'static str, Value)> {
    let integer = |min, max| v.as_i64().is_some_and(|n| (min..=max).contains(&n));
    let name = match key {
        "borderStyle" if matches!(v.as_str(), Some("System" | "Square" | "Rounded")) => "BorderStyle",
        "borderOffset" if integer(-50, 50) => "BorderOffset",
        "mouseFollowsFocus" if v.is_boolean() => "MouseFollowsFocus",
        "resizeDelta" if integer(1, 500) => "ResizeDelta",
        "stackMode" if matches!(v.as_str(), Some("Always" | "Never" | "OnStack")) => "StackbarMode",
        "stackLabel" if matches!(v.as_str(), Some("Process" | "Title")) => "StackbarLabel",
        "stackHeight" if integer(1, 100) => "StackbarHeight",
        "stackWidth" if integer(1, 500) => "StackbarTabWidth",
        "animationFps" if matches!(v.as_u64(), Some(30 | 60 | 120 | 240)) => "AnimationFps",
        "movementMs" | "workspaceMs" if integer(1, 1000) => {
            let prefix = if key == "movementMs" { "movement" } else { "workspace" };
            return Some(("AnimationDuration", json!([v, prefix])));
        }
        _ => {
            let colour = key.strip_prefix("border_")?;
            let (_, kind) = BORDER_KINDS.iter().find(|(k, _)| *k == colour)?;
            let hex = v.as_str()?.strip_prefix('#')?;
            if hex.len() != 6 || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
                return None;
            }
            let rgb = u32::from_str_radix(hex, 16).ok()?;
            return Some(("BorderColour", json!([kind, rgb >> 16, (rgb >> 8) & 255, rgb & 255])));
        }
    };
    Some((name, v.clone()))
}

// ScrollingLayoutColumns applies only to the focused workspace. Never replay
// it against an index that may be reused by a dynamic or Gaming workspace.
fn column_target(data: &Value) -> Option<Value> {
    let (mi, m) = komorebi::focused_monitor(data)?;
    let wi = m["workspaces"]["focused"].as_u64()? as usize;
    let ws = array(&m["workspaces"]["elements"]).get(wi)?;
    if ws["tile"] != true || ws["layout"]["Default"] != "Scrolling" || ws["name"] == "Gaming" {
        return None;
    }
    Some(json!({"monitor":mi, "workspace":wi, "name":ws["name"],
        "columns":ws["layout_options"]["scrolling"]["columns"].as_u64().unwrap_or(3)}))
}

pub fn set_columns(request: &Value) -> bool {
    matches!(request["count"].as_u64(), Some(1..=8))
        && query("State").and_then(|state| column_target(&state))
            .is_some_and(|current| request["target"] == current)
        && send("ScrollingLayoutColumns", request["count"].clone())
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
    let mut live = json!({
        "windows":windows,"inner":inner,"outer":outer,
        "border":if global["border_enabled"]==true{global["border_width"].clone()}else{json!(0)},
        "opacity":opacity, "target":column_target(&data),
        "resizeDelta":data["resize_delta"], "mouseFollowsFocus":data["mouse_follows_focus"],
        "borderStyle":global["border_style"], "borderOffset":global["border_offset"],
        "stackMode":global["stackbar_mode"], "stackLabel":global["stackbar_label"],
        "stackHeight":global["stackbar_height"], "stackWidth":global["stackbar_tab_width"],
    });
    for (key, _) in BORDER_KINDS {
        if let Some(colour) = rgb_hex(&global["border_colours"][key]) {
            live[format!("border_{key}")] = json!(colour);
        }
    }
    Some(live)
}
fn padding(inner: u64, outer: u64) -> (u64, u64) {
    (inner, outer.max(2 * inner) - inner)
}
pub fn apply_layout(p: &Value, only: Option<&str>) -> bool {
    let mut ok = true;
    if let Some(entries) = p.as_object() {
        for (key, v) in entries {
            if only.is_none_or(|k| k == key) {
                if let Some((name, content)) = layout_command(key, v) {
                    ok &= send(name, content);
                }
            }
        }
    }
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
    gaming_owners: HashMap<usize, u32>,
    retiring: Option<usize>,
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
    retire: Option<(usize, HashMap<usize, u32>)>,
}
// rice-rules::target @ f311fd2. The Windows preset supplies the floating
// rules at creation time. Never toggle the foreground window to make it float.
fn gaming_silent(w: &Value) -> Option<bool> {
    if komorebi::genshin(&w["exe"]) && w["class"] == "UnityWndClass" {
        Some(false)
    } else if w["exe"].as_str().is_some_and(|s| s.eq_ignore_ascii_case("HYP.exe"))
        && w["title"] == "HoYoPlay"
    {
        Some(true)
    } else {
        None
    }
}
fn gaming_rule(w: &Value) -> Option<Value> {
    gaming_silent(w).map(|silent| json!({"ws":"Gaming","silent":silent}))
}

fn gaming_members(ws: &Value) -> impl Iterator<Item = &Value> {
    komorebi::members(ws)
        .chain(array(&ws["monocle_container"]["windows"]["elements"]))
        .chain(std::iter::once(&ws["maximized_window"]))
        .filter(|w| gaming_silent(w).is_some())
}

// Only claim the trailing spare. Never convert a numbered workspace with
// other windows, a named workspace or an active fullscreen override.
fn gaming_spare(data: &Value) -> Option<(usize, usize)> {
    let (mi, m) = komorebi::focused_monitor(data)?;
    let spaces = array(&m["workspaces"]["elements"]);
    if spaces.iter().any(|ws| ws["name"] == "Gaming") {
        return None;
    }
    let state = komorebi::parse(data);
    let dst = (state.spare() - 1) as usize;
    let ws = spaces.get(dst)?;
    (state.occupied.get(dst) == Some(&false)
        && ws["tile"] == true
        && ws["fullscreen_owner"].is_null()
        && ws["float_override"] != true)
        .then_some((mi, dst))
}

fn retire_gaming(mi: usize, owners: &HashMap<usize, u32>) -> Option<()> {
    // A hidden HoYoPlay is still the owner while the game starts. A reused
    // handle from another process must not keep the workspace alive.
    if !owners.is_empty() {
        // As for a silent move, let the burst of Hide/Destroy events finish.
        std::thread::sleep(std::time::Duration::from_millis(400));
    }
    if owners.iter().any(|(&id, &pid)| win::pid(id) == pid) {
        return None;
    }
    let state = query("State")?;
    let spaces = array(&state["monitors"]["elements"][mi]["workspaces"]["elements"]);
    let idx = komorebi::gaming_workspace(spaces)?;
    if spaces.iter().any(|ws| gaming_members(ws).next().is_some()) {
        return None;
    }
    send("WorkspaceTiling", json!([mi,idx,true])).then_some(())?;
    let latest = query("State")?;
    let spaces = array(&latest["monitors"]["elements"][mi]["workspaces"]["elements"]);
    let idx = spaces.iter().position(|ws| ws["name"] == "Gaming" && ws["tile"] == true)?;
    // Unnaming lets the normal cleanup preserve focus, other windows and
    // Overview's pending drag. Never close or delete the workspace directly.
    send("WorkspaceName", json!([mi,idx,(idx+1).to_string()])).then_some(())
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
        let focused = komorebi::focused_monitor(data);
        let spaces = focused.map_or(&[][..], |(_, m)| array(&m["workspaces"]["elements"]));
        let gaming = !result.disable_game && spaces.first()
            .is_some_and(|ws| ws.get("fullscreen_owner").is_some());
        // Only the named route handles the game on the dynamic preset.
        result.disable_game |= gaming;
        if gaming {
            let mut present = false;
            for w in spaces.iter().flat_map(gaming_members) {
                present = true;
                if let Some(id) = w["hwnd"].as_u64().map(|v| v as usize) {
                    let pid = win::pid(id);
                    if pid != 0 {
                        self.gaming_owners.insert(id, pid);
                    }
                }
            }
            self.gaming_owners.retain(|&id, pid| win::pid(id) == *pid);
            let retire = (!present && komorebi::gaming_workspace(spaces).is_some())
                .then_some(self.gaming_owners.len());
            if retire.is_some() && self.retiring != retire {
                result.retire = focused.map(|(mi, _)| (mi, self.gaming_owners.clone()));
            }
            self.retiring = retire;
        }
        let initial = self.topology.is_empty();
        let next = monitors
            .iter()
            .map(|m| array(&m["workspaces"]["elements"]).len())
            .collect::<Vec<_>>();
        if initial && (prefs.data["gaps"].is_object() || prefs.data["opacity"].is_number()
            || prefs.data["border"].is_number() || prefs.data.as_object().is_some_and(|p|
                p.iter().any(|(k, v)| layout_command(k, v).is_some()))) {
            result.layout = Some(prefs.data.clone());
        } else if next != self.topology && prefs.data["gaps"].is_object() {
            result.layout = Some(json!({"gaps":prefs.data["gaps"]}));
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
            let automatic = gaming && gaming_silent(w).is_some();
            if (initial && !automatic) || (!automatic && prefs.rules.is_empty()) || self.done.contains(&id) {
                self.done.insert(id);
                continue;
            }
            let first = self.pending.entry(id).or_insert_with(Instant::now);
            if first.elapsed().as_secs() >= 4 {
                self.done.insert(id);
                continue;
            }
            let explicit = prefs.rules.iter().find(|(re, r)| {
                let field = if r["by"] == "title" { "title" } else { "exe" };
                w[field]
                    .as_str()
                    .is_some_and(|s| !s.is_empty() && re.is_match(s))
            });
            let rule = explicit.map(|(_, r)| r.clone())
                .or_else(|| if automatic { gaming_rule(w) } else { None });
            if let Some(rule) = rule {
                self.done.insert(id);
                result.actions.push(Action {
                    previous: self.foreground,
                    id,
                    pid: win::pid(id),
                    rule,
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
        self.actions.is_empty() && self.layout.is_none() && self.retire.is_none()
    }
    pub fn apply(self) {
        if let Some((mi, owners)) = self.retire {
            retire_gaming(mi, &owners);
        }
        if let Some(p) = self.layout {
            apply_layout(&p, None);
        }
        for a in self.actions {
            a.apply();
        }
    }
}
impl Action {
    fn prepare_gaming(&self, mut data: Value) -> Option<Value> {
        let (mi, monitor) = komorebi::focused_monitor(&data)?;
        let spaces = array(&monitor["workspaces"]["elements"]);
        if komorebi::gaming_workspace(spaces).is_some() {
            return Some(data);
        }
        let matches = |m: &Value| {
            win::pid(self.id) == self.pid && self.pid != 0
                && array(&m["workspaces"]["elements"]).iter().flat_map(komorebi::floating)
                    .any(|w| w["hwnd"] == self.id && gaming_rule(w).as_ref() == Some(&self.rule))
        };
        if !matches(monitor) {
            return None;
        }
        crate::wm::ensure_spare(&data)?;
        data = query("State")?;
        let (current, monitor) = komorebi::focused_monitor(&data)?;
        if current != mi || !matches(monitor) {
            return None;
        }
        let (_, dst) = gaming_spare(&data)?;
        send("WorkspaceName", json!([mi,dst,"Gaming"])).then_some(())?;
        // The two application rules already put the actual HWNDs on the
        // floating layer. Never toggle the user's focused workspace.
        send("NamedWorkspaceTiling", json!(["Gaming",false])).then_some(())?;
        query("State")
    }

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
        let mut state = query("State")?;
        if self.rule["ws"] == "Gaming" {
            state = self.prepare_gaming(state)?;
        }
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
        let target = self.rule["ws"].as_str()?;
        let dst = if target == "Gaming" {
            // The launcher may have hidden and the ring compacted since Show.
            // Require the same floating window and resolve the name afresh.
            komorebi::floating(&spaces[src]).iter().find(|w| w["hwnd"] == id
                && gaming_rule(w).as_ref() == Some(&self.rule))?;
            komorebi::gaming_workspace(spaces)?
        } else {
            target.parse::<usize>().ok()?.checked_sub(1)?
        };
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
                if target == "Gaming" {
                    let latest = query("State")?;
                    let (monitor, current) = komorebi::focused_monitor(&latest)?;
                    let now = array(&current["workspaces"]["elements"]);
                    if monitor != mi || komorebi::gaming_workspace(now) != Some(dst)
                        || !komorebi::floating(now.get(src)?).iter().any(|w| w["hwnd"] == id)
                    {
                        return None;
                    }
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
                && (self.rule["ws"] != "Gaming"
                    || komorebi::gaming_workspace(array(&current["workspaces"]["elements"])) == Some(dst))
                && current["workspaces"]["elements"].get(src).is_some()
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
    fn hoyoplay_hide_game_exit_and_same_launcher_handle() {
        let mut observer = Observer::default();
        let launcher = json!({"hwnd":198420,"exe":"HYP.exe","title":"HoYoPlay"});
        let game = json!({"hwnd":7932120,"exe":"GenshinImpact.exe","class":"UnityWndClass"});
        let mut data = json!({"monitors":{"focused":0,"elements":[{"workspaces":{
            "focused":0,"elements":[{"fullscreen_owner":null,"tile":true},{"name":"2","tile":true}]
        }}]}});
        let mut change = |windows: Value| {
            data["monitors"]["elements"][0]["workspaces"]["elements"][0]["floating_windows"] = windows;
            observer.observe(&data)
        };
        assert!(change(json!([])).empty());
        let first = change(json!([launcher]));
        assert_eq!(first.actions.len(), 1);
        assert_eq!(first.actions[0].rule, json!({"ws":"Gaming","silent":true}));
        assert!(change(json!([launcher])).empty());
        assert!(change(json!([])).empty());
        let playing = change(json!([game]));
        assert_eq!(playing.actions.len(), 1);
        assert_eq!(playing.actions[0].rule, json!({"ws":"Gaming","silent":false}));
        assert!(!playing.isolate(7932120));
        assert!(change(json!([game])).empty());
        assert!(change(json!([])).empty());
        assert_eq!(change(json!([launcher])).actions.len(), 1);
        assert!(gaming_rule(&json!({"exe":"GenshinImpact.exe","class":"IME"})).is_none());
        assert!(gaming_rule(&json!({"exe":"HYP.exe","title":"Update"})).is_none());
        let mut spaces = vec![json!({}), json!({"name":"Gaming","tile":false}), json!({})];
        assert_eq!(komorebi::gaming_workspace(&spaces), Some(1));
        spaces.remove(0);
        assert_eq!(komorebi::gaming_workspace(&spaces), Some(0));
        spaces.remove(0);
        assert_eq!(komorebi::gaming_workspace(&spaces), None);
    }
    #[test]
    fn gaming_is_temporary_and_preserves_numbered_workspaces() {
        let mut observer = Observer::default();
        let mut state = json!({"monitors":{"focused":0,"elements":[{"workspaces":{
            "focused":1,"elements":[{"tile":true,"fullscreen_owner":null,
                "containers":{"elements":[{}]}},
                {"name":"2","tile":true,"floating_windows":[{"hwnd":17,"exe":"GenshinImpact.exe","class":"UnityWndClass"}]},
                {"name":"3","tile":true}]
        }}]}});
        assert_eq!(gaming_spare(&state), Some((0,2)));
        let opening = observer.observe(&state);
        assert_eq!(opening.actions.len(), 1);
        assert!(!opening.isolate(17));
        let spaces = &mut state["monitors"]["elements"][0]["workspaces"]["elements"];
        spaces[2]["fullscreen_owner"] = json!([42,123]);
        assert_eq!(gaming_spare(&state), None);
        state["monitors"]["elements"][0]["workspaces"]["elements"][2] =
            json!({"name":"Gaming","tile":false});
        assert_eq!(gaming_spare(&state), None);
        assert!(observer.observe(&state).empty());
        let spaces = &mut state["monitors"]["elements"][0]["workspaces"]["elements"];
        spaces[1]["floating_windows"] = json!([]);
        spaces[2]["floating_windows"] = json!([{"hwnd":52,"exe":"editor.exe"}]);
        assert_eq!(observer.observe(&state).retire.unwrap().0, 0);
        assert!(observer.observe(&state).empty());
        state["monitors"]["elements"][0]["workspaces"]["elements"][2] =
            json!({"name":"3","tile":true,"floating_windows":[{"hwnd":52,"exe":"editor.exe"}]});
        assert!(observer.observe(&state).empty());
        assert!(komorebi::parse(&state).occupied[2]);
    }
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
    fn layout_commands_are_typed_and_keep_zero_and_false() {
        for (key, value, name, expected) in [
            ("border_single", json!("#7fc8FF"), "BorderColour", json!(["Single",127,200,255])),
            ("border_unfocused_locked", json!("#000000"), "BorderColour", json!(["UnfocusedLocked",0,0,0])),
            ("mouseFollowsFocus", json!(false), "MouseFollowsFocus", json!(false)),
            ("borderOffset", json!(0), "BorderOffset", json!(0)),
            ("movementMs", json!(326), "AnimationDuration", json!([326,"movement"])),
            ("workspaceMs", json!(291), "AnimationDuration", json!([291,"workspace"])),
            ("stackMode", json!("OnStack"), "StackbarMode", json!("OnStack")),
        ] {
            assert_eq!(layout_command(key, &value), Some((name, expected)));
        }
        assert_eq!(rgb_hex(&json!({"r":0,"g":10,"b":255})).as_deref(), Some("#000AFF"));
        for (key, value) in [
            ("border_single", json!("#abcdef0")), ("border_float", json!("#777777")),
            ("border_stack", json!("#+12345")), ("mouseFollowsFocus", json!(0)),
            ("stackMode", json!("Off")), ("animationFps", json!(0)),
            ("resizeDelta", json!(-2)), ("columns", json!(2)), ("unknown", json!(true)),
        ] {
            assert!(layout_command(key, &value).is_none());
        }
    }
    #[test]
    fn columns_are_local_and_exclude_gaming() {
        let mut data = json!({"monitors":{"focused":0,"elements":[{"workspaces":{
            "focused":0, "elements":[{"tile":true, "layout":{"Default":"Scrolling"},
                "layout_options":{"scrolling":{"columns":2}}}, {"tile":false,"name":"Gaming"}]
        }}]}});
        assert_eq!(column_target(&data).unwrap()["columns"], 2);
        data["monitors"]["elements"][0]["workspaces"]["focused"] = json!(1);
        assert!(column_target(&data).is_none());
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
