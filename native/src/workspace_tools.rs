//! rice-niri, rice-rules @ f311fd2. Explicit Windows overrides only.
use crate::{ipc, komorebi, store, win, worker::Timers};
use regex::Regex;
use serde_json::{json, Value};
use std::{
    collections::{HashMap, HashSet},
    path::Path,
    sync::{
        atomic::{AtomicU8, Ordering},
        Arc, LazyLock, Mutex, RwLock, Weak,
    },
    time::{Duration, Instant},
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
fn layout_values(data: &Value) -> Value {
    let mut layout = json!({});
    for (k, v) in data.as_object().into_iter().flatten() {
        if matches!(k.as_str(), "gaps" | "border" | "opacity") || layout_command(k, v).is_some() {
            layout[k] = v.clone();
        }
    }
    layout
}

pub(crate) fn clear_layout_overrides(data: &mut Value) -> bool {
    let keys = layout_values(data);
    let Some(entries) = data.as_object_mut() else {
        return false;
    };
    let before = entries.len();
    for key in keys.as_object().unwrap().keys() {
        entries.remove(key);
    }
    before != entries.len()
}

pub fn load(root: &Path) -> Result<(Value, bool), String> {
    load_into(root, &CURRENT)
}
fn load_into(root: &Path, current: &RwLock<Arc<Prefs>>) -> Result<(Value, bool), String> {
    let data = read(root)?;
    let previous = current.read().unwrap().clone();
    let replay = previous.data.is_object() && layout_values(&previous.data) != layout_values(&data);
    if previous.data != data {
        *current.write().unwrap() = Arc::new(compile(&data)?)
    }
    Ok((data, replay))
}
pub fn save(root: &Path, key: &str, raw: &str) -> Result<Value, String> {
    let mut data = read(root)?;
    let v: Value = serde_json::from_str(raw).map_err(|e| e.to_string())?;
    let valid = match key {
        "gaps" => matches!(v["inner"].as_u64(), Some(0..=40)) && matches!(v["outer"].as_u64(), Some(0..=80)),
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
    store::atomic(&root.join(FILE), data.to_string().as_bytes(), false).map_err(|e| e.to_string())?;
    *CURRENT.write().unwrap() = Arc::new(prefs);
    Ok(data)
}
fn query(t: &str) -> Option<Value> {
    ipc::request(&json!({"type":t}), true, 1000)
}
fn acknowledged(t: &str, content: Value) -> bool {
    ipc::request(&json!({"type":t,"content":content}), true, 1300) == Some(json!(true))
}
// SocketMessage at 72aa4c9. Never pass a profile key through as a command.
const BORDER_KINDS: &[(&str, &str)] = &[
    ("single", "Single"),
    ("unfocused", "Unfocused"),
    ("floating", "Floating"),
    ("stack", "Stack"),
    ("monocle", "Monocle"),
    ("unfocused_locked", "UnfocusedLocked"),
];

fn rgb_hex(rgb: &Value) -> Option<String> {
    let channel = |k: &str| u8::try_from(rgb[k].as_u64()?).ok();
    Some(format!(
        "#{:02X}{:02X}{:02X}",
        channel("r")?,
        channel("g")?,
        channel("b")?
    ))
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
            let prefix = if key == "movementMs" {
                "movement"
            } else {
                "workspace"
            };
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
            return Some((
                "BorderColour",
                json!([kind, rgb >> 16, (rgb >> 8) & 255, rgb & 255]),
            ));
        }
    };
    Some((name, v.clone()))
}

// The WM revalidates this identity and the old value under its command lock.
fn column_target(data: &Value) -> Option<Value> {
    if data["ponie_protocol"] != 1 {
        return None;
    }
    let (mi, m) = komorebi::focused_monitor(data)?;
    let wi = m["workspaces"]["focused"].as_u64()? as usize;
    let ws = array(&m["workspaces"]["elements"]).get(wi)?;
    if ws["tile"] != true || ws["layout"]["Default"] != "Scrolling" || ws["ponie_gaming"] == true {
        return None;
    }
    Some(
        json!({"monitor":mi, "workspace":wi, "name":ws["name"], "id":ws["workspace_id"].as_str()?,
        "columns":ws["layout_options"]["scrolling"]["columns"].as_u64().unwrap_or(3)}),
    )
}

pub fn set_columns(request: &Value) -> bool {
    let target = &request["target"];
    matches!(request["count"].as_u64(), Some(1..=8))
        && query("State")
            .and_then(|state| column_target(&state))
            .is_some_and(|current| *target == current)
        && acknowledged(
            "PonieWorkspaceColumns",
            json!([
                target["monitor"],
                target["workspace"],
                target["id"],
                target["columns"],
                request["count"]
            ]),
        )
}

pub fn info() -> Option<Value> {
    let data = query("State")?;
    // Older builds may not supply GlobalState / GenerateStaticConfig. Treat
    // that as a protocol mismatch, not as an offline editable profile.
    if data["ponie_protocol"] != 1 {
        return Some(json!({"protocol":data["ponie_protocol"].as_u64().unwrap_or_default()}));
    }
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
        "protocol": data["ponie_protocol"].as_u64().unwrap_or_default(),
        "customNames": spaces.iter().take(20).map(|space| {
            space["name"].as_str().filter(|s| s.bytes().any(|c| !c.is_ascii_digit())).unwrap_or("")
        }).collect::<Vec<_>>(),
        "border":if global["border_enabled"]==true{global["border_width"].clone()}else{json!(0)},
        "opacity":opacity, "target":column_target(&data),
        "resizeDelta":data["resize_delta"], "mouseFollowsFocus":data["mouse_follows_focus"],
        "borderStyle":global["border_style"], "borderOffset":global["border_offset"],
        "stackMode":global["stackbar_mode"], "stackLabel":global["stackbar_label"],
        "stackHeight":global["stackbar_height"], "stackWidth":global["stackbar_tab_width"],
        "movementMs":global["movement_duration_ms"], "workspaceMs":global["workspace_duration_ms"],
        "animationFps":global["animation_fps"],
    });
    for (key, _) in BORDER_KINDS {
        if let Some(colour) = rgb_hex(&global["border_colours"][key]) {
            live[format!("border_{key}")] = json!(colour);
        }
    }
    let prefs = CURRENT.read().unwrap().clone();
    live["pendingLayout"] = json!(
        pending_layout(&data, &prefs.data)
            || (data["ponie_protocol"] == 1 && differs_from_live(&prefs.data, &live))
    );
    Some(live)
}
fn padding(inner: u64, outer: u64) -> (u64, u64) {
    (inner, outer.max(2 * inner) - inner)
}
fn layout_request(p: &Value) -> Value {
    use sha2::{Digest, Sha256};
    let mut commands = Vec::new();
    let mut push = |name: &str, content: Value| commands.push(json!({"type":name,"content":content}));
    for (key, v) in p.as_object().into_iter().flatten() {
        if let Some((name, content)) = layout_command(key, v) {
            push(name, content);
        }
    }
    let gaps = match (p["gaps"]["inner"].as_u64(), p["gaps"]["outer"].as_u64()) {
        (Some(gi @ 0..=40), Some(go @ 0..=80)) => Some(padding(gi, go)),
        _ => None,
    };
    if let Some(n @ 0..=12) = p["border"].as_u64() {
        if n > 0 {
            push("BorderWidth", json!(n));
        }
        push("Border", json!(n > 0));
    }
    if let Some(n @ 30..=100) = p["opacity"].as_u64() {
        if n < 100 {
            push("TransparencyAlpha", json!((n * 255 + 50) / 100));
        }
        push("Transparency", json!(n < 100));
    }
    // Equivalent JSON with a different property order is the same revision.
    commands.sort_by_cached_key(|c| c.to_string());
    let revision = if commands.is_empty() && gaps.is_none() {
        String::new()
    } else {
        win::hex(&Sha256::digest(json!([commands, gaps]).to_string().as_bytes()))
    };
    json!([revision, commands, gaps])
}

fn pending_layout(data: &Value, prefs: &Value) -> bool {
    if data["ponie_protocol"] != 1 {
        return false;
    }
    let request = layout_request(prefs);
    let revision = request[0].as_str().unwrap_or_default();
    data["ponie_layout"].as_str().unwrap_or_default() != revision
        || FAILED_LAYOUT.lock().unwrap().as_deref() == Some(revision)
}

fn differs_from_live(prefs: &Value, live: &Value) -> bool {
    for (key, v) in layout_values(prefs).as_object().into_iter().flatten() {
        if key == "gaps" {
            if let (Some(inner), Some(outer)) = (v["inner"].as_u64(), v["outer"].as_u64()) {
                let (inner, margin) = padding(inner, outer);
                if live["inner"] != inner || live["outer"] != inner + margin {
                    return true;
                }
            }
        } else if key.starts_with("border_") {
            if !live[key]
                .as_str()
                .unwrap_or_default()
                .eq_ignore_ascii_case(v.as_str().unwrap_or_default())
            {
                return true;
            }
        } else if live[key] != *v {
            return true;
        }
    }
    false
}

static FAILED_LAYOUT: Mutex<Option<String>> = Mutex::new(None);

pub fn apply_layout(p: &Value) -> bool {
    // The subscriber and Settings have independent workers. Serialize writes
    // and discard an older profile if the queue outlived a profile switch.
    static APPLY: Mutex<()> = Mutex::new(());
    let _guard = APPLY.lock().unwrap();
    let current = CURRENT.read().unwrap().clone();
    if layout_values(p) != layout_values(&current.data) {
        return true;
    }
    let request = layout_request(p);
    let ok = query("State").is_some_and(|s| s["ponie_protocol"] == 1 && s["is_paused"] != true)
        && acknowledged("PonieLayout", request.clone());
    *FAILED_LAYOUT.lock().unwrap() = (!ok).then(|| request[0].as_str().unwrap_or_default().to_owned());
    ok
}

type Key = (usize, u32);
const WAITING: u8 = 0;
const IN_FLIGHT: u8 = 1;
const APPLIED: u8 = 2;
const EXPIRED: u8 = 3;

struct Seen {
    first: Instant,
    status: Arc<AtomicU8>,
}

#[derive(Default)]
pub struct Observer {
    foreground: Option<Key>,
    topology: Vec<Vec<String>>,
    seen: HashMap<Key, Seen>,
    gaming_owners: HashMap<usize, HashSet<Key>>,
    retiring: HashMap<String, Arc<AtomicU8>>,
    paused: bool,
}

struct Action {
    previous: Option<Key>,
    id: usize,
    pid: u32,
    rule: Value,
    status: Weak<AtomicU8>,
    deadline: Instant,
}
struct Retire {
    monitor: usize,
    id: String,
    owners: HashSet<Key>,
    status: Weak<AtomicU8>,
}
#[derive(Default)]
pub struct Changes {
    layout: Option<Value>,
    actions: Vec<Action>,
    retire: Vec<Retire>,
}

fn gaming_silent(w: &Value) -> Option<bool> {
    if komorebi::genshin(&w["exe"]) && w["class"] == "UnityWndClass" {
        Some(false)
    } else if w["exe"]
        .as_str()
        .is_some_and(|s| s.eq_ignore_ascii_case("HYP.exe"))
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

fn selected_rule(prefs: &Prefs, w: &Value) -> Option<Value> {
    prefs
        .rules
        .iter()
        .find(|(re, r)| {
            let field = if r["by"] == "title" { "title" } else { "exe" };
            w[field].as_str().is_some_and(|s| !s.is_empty() && re.is_match(s))
        })
        .map(|(_, r)| r.clone())
        .or_else(|| {
            if prefs.data["isolate"] == false {
                None
            } else {
                gaming_rule(w)
            }
        })
}

fn retiring_id(ws: &Value) -> Option<&str> {
    (ws["ponie_gaming"] == true
        && ws["tile"] == false
        && ws["fullscreen_owner"].is_null()
        && ws["monocle_container"].is_null()
        && ws["maximized_window"].is_null()
        && komorebi::members(ws).next().is_none())
    .then(|| ws["workspace_id"].as_str())
    .flatten()
}

impl Observer {
    pub fn observe(&mut self, data: &Value, connected: bool) -> Changes {
        let prefs = CURRENT.read().unwrap().clone();
        self.observe_with(data, connected, &prefs, win::pid, win::foreground())
    }

    fn observe_with(
        &mut self,
        data: &Value,
        connected: bool,
        prefs: &Prefs,
        pid_of: impl Fn(usize) -> u32,
        foreground: Option<Key>,
    ) -> Changes {
        let mut result = Changes::default();
        // Dropping the per-window tokens also invalidates timers from an older WM.
        if connected || data["ponie_protocol"] != 1 {
            *self = Self::default();
        }
        let monitors = array(&data["monitors"]["elements"]);
        if monitors.is_empty() || data["ponie_protocol"] != 1 {
            return result;
        }
        if data["is_paused"] == true {
            self.paused = true;
            return result;
        }
        let resumed = std::mem::take(&mut self.paused);
        let initial = self.topology.is_empty();
        let next: Vec<Vec<_>> = monitors
            .iter()
            .map(|m| {
                array(&m["workspaces"]["elements"])
                    .iter()
                    .map(|ws| ws["workspace_id"].as_str().unwrap_or("").to_owned())
                    .collect()
            })
            .collect();
        if ((initial || resumed)
            && (layout_values(&prefs.data) != json!({}) || pending_layout(data, &prefs.data)))
            || (next != self.topology && prefs.data["gaps"].is_object())
        {
            result.layout = Some(prefs.data.clone());
        }
        self.topology = next;

        let mut alive = HashSet::new();
        let mut retiring = HashSet::new();
        let now = Instant::now();
        for (mi, m) in monitors.iter().enumerate() {
            let spaces = array(&m["workspaces"]["elements"]);
            // Switching off isolation only prevents new assignments. An existing
            // shell-owned workspace remains our responsibility until empty.
            let owners = self.gaming_owners.entry(mi).or_default();
            owners.retain(|&(id, pid)| pid_of(id) == pid);
            let mut present = false;
            for w in spaces.iter().flat_map(gaming_members) {
                present = true;
                if let Some(id) = w["hwnd"].as_u64().map(|n| n as usize) {
                    let pid = pid_of(id);
                    if pid != 0 {
                        owners.insert((id, pid));
                    }
                }
            }
            if !present {
                for id in spaces.iter().filter_map(retiring_id) {
                    retiring.insert(id.to_owned());
                    let status = self.retiring.entry(id.to_owned()).or_default();
                    if matches!(status.load(Ordering::Acquire), WAITING | EXPIRED) {
                        status.store(IN_FLIGHT, Ordering::Release);
                        result.retire.push(Retire {
                            monitor: mi,
                            id: id.to_owned(),
                            owners: owners.clone(),
                            status: Arc::downgrade(status),
                        });
                    }
                }
            }
            for w in spaces.iter().flat_map(komorebi::members) {
                let Some(id) = w["hwnd"].as_u64().map(|x| x as usize) else {
                    continue;
                };
                let pid = pid_of(id);
                if id == 0 || pid == 0 {
                    continue;
                }
                let key = (id, pid);
                alive.insert(key);
                let seen = self.seen.entry(key).or_insert_with(|| Seen {
                    first: now,
                    status: Arc::new(AtomicU8::new(WAITING)),
                });
                if seen.status.load(Ordering::Acquire) != WAITING {
                    continue;
                }
                let automatic = prefs.data["isolate"] != false && gaming_silent(w).is_some();
                if (initial && !automatic) || now.duration_since(seen.first) >= Duration::from_secs(4) {
                    seen.status.store(EXPIRED, Ordering::Release);
                    continue;
                }
                if let Some(rule) = selected_rule(prefs, w) {
                    seen.status.store(IN_FLIGHT, Ordering::Release);
                    result.actions.push(Action {
                        previous: self.foreground,
                        id,
                        pid,
                        rule,
                        status: Arc::downgrade(&seen.status),
                        deadline: now + Duration::from_secs(4),
                    });
                }
            }
        }
        if let Some(key) = foreground.filter(|key| alive.contains(key)) {
            self.foreground = Some(key);
        }
        self.seen.retain(|key, _| alive.contains(key));
        self.retiring.retain(|id, _| retiring.contains(id));
        self.gaming_owners.retain(|mi, _| *mi < monitors.len());
        result
    }
}

impl Changes {
    #[cfg(test)]
    fn empty(&self) -> bool {
        self.actions.is_empty() && self.layout.is_none() && self.retire.is_empty()
    }

    pub fn schedule(self, timers: &mut Timers) {
        if let Some(data) = self.layout {
            let mut attempts = 0;
            timers.after(Duration::ZERO, move || {
                if apply_layout(&data) {
                    return None;
                }
                attempts += 1;
                if attempts >= 3 {
                    crate::config::diagnostic("Komorebi settings not acknowledged");
                    return None;
                }
                Some(Duration::from_millis(500))
            });
        }
        for retire in self.retire {
            retire.schedule(timers);
        }
        for action in self.actions {
            action.schedule(timers);
        }
    }
}

impl Retire {
    fn schedule(self, timers: &mut Timers) {
        let token = self.status.clone();
        let mut attempts = 0;
        if !timers.after(Duration::from_millis(400), move || {
            self.status.upgrade()?;
            // A hidden HoYoPlay may survive the game. Check the owner again
            // even if Destroy produces no fresh WM state.
            if self.owners.iter().any(|&(id, pid)| win::pid(id) == pid) {
                return Some(Duration::from_secs(1));
            }
            if let Some(data) = query("State") {
                let spaces = array(&data["monitors"]["elements"][self.monitor]["workspaces"]["elements"]);
                if data["ponie_protocol"] != 1
                    || spaces.iter().flat_map(gaming_members).next().is_some()
                    || !spaces.iter().any(|ws| retiring_id(ws) == Some(self.id.as_str()))
                {
                    self.status.upgrade()?.store(EXPIRED, Ordering::Release);
                    return None;
                }
                self.status.upgrade()?;
                if acknowledged("PonieRetireGaming", json!([self.monitor, self.id])) {
                    self.status.upgrade()?.store(APPLIED, Ordering::Release);
                    return None;
                }
            }
            attempts += 1;
            if attempts >= 3 {
                self.status.upgrade()?.store(EXPIRED, Ordering::Release);
                return None;
            }
            Some(Duration::from_millis(400))
        }) {
            if let Some(s) = token.upgrade() {
                s.store(EXPIRED, Ordering::Release);
            }
        }
    }
}

impl Action {
    fn request(&self, data: &Value, prefs: &Prefs) -> Option<Value> {
        if data["ponie_protocol"] != 1 {
            return None;
        }
        // The active display may have changed during the application's
        // startup. Resolve the actual source across all monitors on each try.
        for (mi, m) in array(&data["monitors"]["elements"]).iter().enumerate() {
            let spaces = array(&m["workspaces"]["elements"]);
            for (src, ws) in spaces.iter().enumerate() {
                let Some(w) = komorebi::members(ws).find(|w| w["hwnd"] == self.id) else {
                    continue;
                };
                if selected_rule(prefs, w).as_ref() != Some(&self.rule) {
                    return None;
                }
                let target = self.rule["ws"].as_str().unwrap_or("");
                let gaming = target == "Gaming";
                let destination = if target.is_empty() || gaming {
                    None
                } else {
                    Some(target.parse::<usize>().ok()?.checked_sub(1)?)
                };
                let destination_id = destination
                    .and_then(|i| spaces.get(i))
                    .map(|ws| &ws["workspace_id"]);
                return Some(
                    json!({"monitor":mi,"workspace":src,"workspace_id":ws["workspace_id"].as_str()?,
                    "hwnd":self.id,"pid":self.pid,"float":self.rule["float"]==true,
                    "silent":self.rule["silent"]==true,"gaming":gaming,"destination":destination,
                    "destination_id":destination_id,"previous":self.previous}),
                );
            }
        }
        None
    }

    // A successful silent move may need a deferred focus check. A refused
    // target is retried from a fresh State instead of replaying stale indices.
    fn apply(&self) -> Result<Option<Value>, ()> {
        if self.pid == 0 || win::pid(self.id) != self.pid {
            return Err(());
        }
        let data = query("State").ok_or(())?;
        let prefs = CURRENT.read().unwrap().clone();
        let request = self.request(&data, &prefs).ok_or(())?;
        let (mi, src) = (
            request["monitor"].as_u64().ok_or(())? as usize,
            request["workspace"].as_u64().ok_or(())? as usize,
        );
        let guard = last_input();
        let check = request["silent"] == true
            && data["monitors"]["focused"] == mi
            && data["monitors"]["elements"][mi]["workspaces"]["focused"] == src
            && (request["gaming"] == true
                || (request["destination"].is_number() && request["destination"] != src));
        if self.status.upgrade().is_none() || !acknowledged("PonieWindowRule", request.clone()) {
            return Err(());
        }
        Ok(guard
            .filter(|_| check)
            .map(|input| json!([mi, request["workspace_id"], self.id, self.pid, input])))
    }

    fn schedule(self, timers: &mut Timers) {
        self.schedule_with(timers, Self::apply);
    }

    fn schedule_with(
        self,
        timers: &mut Timers,
        mut dispatch: impl FnMut(&Self) -> Result<Option<Value>, ()> + Send + 'static,
    ) {
        let delay = if self.rule["silent"] == true { 400 } else { 100 };
        let token = self.status.clone();
        let mut attempts = 0;
        let mut late: Option<Value> = None;
        if !timers.after(Duration::from_millis(delay), move || {
            self.status.upgrade()?;
            if let Some(check) = late.take() {
                // WM verifies the original workspace, foreground HWND, PID
                // and last input timestamp together before returning focus.
                acknowledged("PonieRestoreSilent", check);
                return None;
            }
            if Instant::now() < self.deadline {
                if let Ok(check) = dispatch(&self) {
                    self.status.upgrade()?.store(APPLIED, Ordering::Release);
                    late = check;
                    return late.as_ref().map(|_| Duration::from_millis(300));
                }
                attempts += 1;
                if attempts < 4 {
                    return Some(Duration::from_millis(150 * attempts));
                }
            }
            self.status.upgrade()?.store(EXPIRED, Ordering::Release);
            crate::config::diagnostic("Komorebi window rule expired without acknowledgement");
            None
        }) {
            if let Some(s) = token.upgrade() {
                s.store(WAITING, Ordering::Release);
            }
        }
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
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn hoyoplay_hide_game_exit_and_same_launcher_handle() {
        let mut observer = Observer::default();
        let launcher = json!({"hwnd":198420,"exe":"HYP.exe","title":"HoYoPlay"});
        let game = json!({"hwnd":7932120,"exe":"GenshinImpact.exe","class":"UnityWndClass"});
        let mut data = json!({"ponie_protocol":1,"monitors":{"focused":0,"elements":[{"workspaces":{
            "focused":0,"elements":[{"fullscreen_owner":null,"tile":true},{"name":"2","tile":true}]
        }}]}});
        let mut change = |windows: Value| {
            data["monitors"]["elements"][0]["workspaces"]["elements"][0]["floating_windows"] = windows;
            observer.observe_with(&data, false, &Prefs::default(), |_| 1, None)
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

        assert!(change(json!([game])).empty());
        assert!(change(json!([])).empty());
        assert_eq!(change(json!([launcher])).actions.len(), 1);
        assert!(gaming_rule(&json!({"exe":"GenshinImpact.exe","class":"IME"})).is_none());
        assert!(gaming_rule(&json!({"exe":"HYP.exe","title":"Update"})).is_none());
        let mut spaces = vec![
            json!({"name":"Gaming","tile":false}),
            json!({"name":"Gaming (auto 1)","tile":false,"ponie_gaming":true}),
            json!({}),
        ];
        assert_eq!(komorebi::gaming_workspace(&spaces), Some(1));
        spaces.remove(0);
        assert_eq!(komorebi::gaming_workspace(&spaces), Some(0));
        spaces.remove(0);
        assert_eq!(komorebi::gaming_workspace(&spaces), None);
    }
    #[test]
    fn gaming_retirement_survives_disabling_and_respects_user_windows() {
        for order in [[17, 18], [18, 17]] {
            let mut observer = Observer::default();
            let state = |windows: Value, owned: bool| {
                json!({"ponie_protocol":1,"monitors":{"focused":0,
                "elements":[{"workspaces":{"focused":0,"elements":[
                  {"workspace_id":"normal","tile":true},
                  {"workspace_id":"game","name":"Gaming","ponie_gaming":owned,"tile":false,"floating_windows":windows}
                ]}}]}})
            };
            let mut windows = vec![
                json!({"hwnd":17,"exe":"GenshinImpact.exe","class":"UnityWndClass"}),
                json!({"hwnd":18,"exe":"HYP.exe","title":"HoYoPlay"}),
            ];
            let enabled = compile(&json!({})).unwrap();
            let disabled = compile(&json!({"isolate":false})).unwrap();
            let initial = observer.observe_with(&state(json!(windows), true), true, &enabled, |_| 1, None);
            assert_eq!(initial.actions.len(), 2);
            for id in order {
                windows.retain(|w| w["hwnd"] != id);
                let changes =
                    observer.observe_with(&state(json!(windows), true), false, &disabled, |_| 0, None);
                assert_eq!(changes.retire.len(), usize::from(windows.is_empty()));
                assert!(changes.actions.is_empty());
            }
            let other = state(json!([{"hwnd":52,"exe":"editor.exe"}]), true);
            assert!(observer
                .observe_with(&other, false, &disabled, |_| 1, None)
                .empty());
            assert!(komorebi::parse(&other).occupied[1]);
            assert!(observer
                .observe_with(&state(json!([]), false), false, &disabled, |_| 0, None)
                .empty());
        }
    }

    #[test]
    fn rule_re_resolves_monitor_after_focus_change_and_cancels_reused_handles() {
        let mut observer = Observer::default();
        let prefs =
            compile(&json!({"rules":[{"by":"title","match":"^Ready$","ws":"2","float":true}]})).unwrap();
        let mut state = json!({"ponie_protocol":1,"monitors":{"focused":0,"elements":[
            {"workspaces":{"focused":0,"elements":[{"workspace_id":"A"},{"workspace_id":"B"}]}},
            {"workspaces":{"focused":0,"elements":[{"workspace_id":"C"}]}}
        ]}});
        observer.observe_with(&state, true, &prefs, |_| 7, None);
        let update = |s: &mut Value, title: &str| {
            s["monitors"]["elements"][0]["workspaces"]["elements"][0]["floating_windows"] =
                json!([{"hwnd":45,"title":title}]);
        };
        update(&mut state, "Loading");
        assert!(observer.observe_with(&state, false, &prefs, |_| 7, None).empty());
        update(&mut state, "Ready");
        let changes = observer.observe_with(&state, false, &prefs, |_| 7, None);
        let action = &changes.actions[0];
        state["monitors"]["focused"] = json!(1);
        assert!(observer.observe_with(&state, false, &prefs, |_| 7, None).empty());
        let req = action.request(&state, &prefs).unwrap();
        assert_eq!(req["monitor"], 0);
        assert_eq!(req["workspace_id"], "A");
        assert_eq!(req["destination_id"], "B");
        assert_eq!(req["pid"], 7);
        assert_eq!(
            action.status.upgrade().unwrap().load(Ordering::Acquire),
            IN_FLIGHT
        );
        let fresh = observer.observe_with(&state, false, &prefs, |_| 8, None);
        assert_eq!(fresh.actions[0].pid, 8);
        assert!(action.status.upgrade().is_none());
        state["ponie_protocol"] = json!(0);
        assert!(observer.observe_with(&state, false, &prefs, |_| 8, None).empty());
        assert!(fresh.actions[0].status.upgrade().is_none());
    }

    #[test]
    fn same_topology_reconnect_replays_all_overrides_and_profile_reload_detects_layout_changes() {
        let mut observer = Observer::default();
        let root = tempfile::tempdir().unwrap();
        let a = json!({"border":3,"movementMs":210,"gaps":{"inner":4,"outer":12}});
        let b = json!({"border":4,"movementMs":320,"gaps":{"inner":8,"outer":24}});
        let state = json!({"ponie_protocol":1,"monitors":{"focused":0,"elements":[
            {"workspaces":{"focused":0,"elements":[{"workspace_id":"A"}]}}
        ]}});
        let prefs = compile(&a).unwrap();
        let first = observer.observe_with(&state, true, &prefs, |_| 1, None);
        assert_eq!(first.layout, Some(a.clone()));
        assert!(observer.observe_with(&state, false, &prefs, |_| 1, None).empty());
        assert_eq!(
            observer.observe_with(&state, true, &prefs, |_| 1, None).layout,
            Some(a.clone())
        );
        std::fs::write(root.path().join(FILE), a.to_string()).unwrap();
        let current = RwLock::default();
        load_into(root.path(), &current).unwrap();
        assert!(!load_into(root.path(), &current).unwrap().1);
        std::fs::write(root.path().join(FILE), b.to_string()).unwrap();
        assert_eq!(load_into(root.path(), &current).unwrap(), (b, true));
    }
    #[test]
    fn transient_refusal_retries_and_only_a_positive_ack_marks_done() {
        let mut timers = Timers::default();
        let (tx, rx) = std::sync::mpsc::channel();
        let status = Arc::new(AtomicU8::new(IN_FLIGHT));
        let action = Action {
            id: 17,
            pid: 24,
            previous: None,
            rule: json!({"float":true}),
            status: Arc::downgrade(&status),
            deadline: Instant::now() + Duration::from_secs(3),
        };
        let mut n = 0;
        action.schedule_with(&mut timers, move |a| {
            n += 1;
            assert_eq!(a.status.upgrade().unwrap().load(Ordering::Acquire), IN_FLIGHT);
            tx.send(n).unwrap();
            if n == 1 {
                Err(())
            } else {
                Ok(None)
            }
        });
        assert_eq!(rx.recv_timeout(Duration::from_secs(2)), Ok(1));
        assert_eq!(rx.recv_timeout(Duration::from_secs(2)), Ok(2));
        assert_eq!(
            rx.recv_timeout(Duration::from_secs(1)),
            Err(std::sync::mpsc::RecvTimeoutError::Disconnected)
        );
        assert_eq!(status.load(Ordering::Acquire), APPLIED);
    }
    #[test]
    fn revision_checks_omitted_keys_and_effective_values() {
        let a = json!({"movementMs":320,"border":4,"border_single":"#AbCdEF","gaps":{"inner":8,"outer":10}});
        let b = json!({"gaps":{"outer":10,"inner":8},"border_single":"#ABCDEF","border":4,"movementMs":320});
        let request = layout_request(&a);
        assert_eq!(request, layout_request(&b));
        let mut state = json!({"ponie_protocol":1,"ponie_layout":request[0]});
        assert!(!pending_layout(&state, &a));
        assert!(pending_layout(&state, &json!({})));
        state["ponie_layout"] = json!("pending");
        assert!(pending_layout(&state, &a));
        let mut live = json!({"movementMs":320,"border":4,"border_single":"#ABCDEF","inner":8,"outer":16});
        assert!(!differs_from_live(&a, &live));
        live["movementMs"] = json!(261);
        assert!(differs_from_live(&a, &live));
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
        let _sub = ipc::Subscriber::start(move |s, first| {
            for a in data.observe(&s, first).actions {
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
        // Exercise the production debounce, retry and guarded focus restore.
        // Dispatching directly drops the deferred silent-focus check.
        let id = a.id;
        let status = a.status.upgrade().unwrap();
        let mut timers = Timers::default();
        a.schedule(&mut timers);
        let until = Instant::now() + Duration::from_secs(4);
        while status.load(Ordering::Acquire) != APPLIED && Instant::now() < until {
            std::thread::sleep(Duration::from_millis(20));
        }
        assert_eq!(status.load(Ordering::Acquire), APPLIED);
        std::thread::sleep(Duration::from_millis(780));
        let state = query("State").unwrap();
        let (_, m) = komorebi::focused_monitor(&state).unwrap();
        let ws = &m["workspaces"]["elements"][to as usize];
        let float = komorebi::floating(ws).iter().any(|w| w["hwnd"] == id);
        println!("float {float} focus {}", m["workspaces"]["focused"]);
        assert!(komorebi::members(ws).any(|w| w["hwnd"] == id));
        assert_eq!(float, mode == "float");
        assert_eq!(
            m["workspaces"]["focused"],
            if mode == "follow" { to } else { from }
        );
    }
    #[test]
    fn layout_commands_are_typed_and_keep_zero_and_false() {
        for (key, value, name, expected) in [
            (
                "border_single",
                json!("#7fc8FF"),
                "BorderColour",
                json!(["Single", 127, 200, 255]),
            ),
            (
                "border_unfocused_locked",
                json!("#000000"),
                "BorderColour",
                json!(["UnfocusedLocked", 0, 0, 0]),
            ),
            (
                "mouseFollowsFocus",
                json!(false),
                "MouseFollowsFocus",
                json!(false),
            ),
            ("borderOffset", json!(0), "BorderOffset", json!(0)),
            (
                "movementMs",
                json!(326),
                "AnimationDuration",
                json!([326, "movement"]),
            ),
            (
                "workspaceMs",
                json!(291),
                "AnimationDuration",
                json!([291, "workspace"]),
            ),
            ("stackMode", json!("OnStack"), "StackbarMode", json!("OnStack")),
        ] {
            assert_eq!(layout_command(key, &value), Some((name, expected)));
        }
        assert_eq!(
            rgb_hex(&json!({"r":0,"g":10,"b":255})).as_deref(),
            Some("#000AFF")
        );
        for (key, value) in [
            ("border_single", json!("#abcdef0")),
            ("border_float", json!("#777777")),
            ("border_stack", json!("#+12345")),
            ("mouseFollowsFocus", json!(0)),
            ("stackMode", json!("Off")),
            ("animationFps", json!(0)),
            ("resizeDelta", json!(-2)),
            ("columns", json!(2)),
            ("unknown", json!(true)),
        ] {
            assert!(layout_command(key, &value).is_none());
        }
    }
    #[test]
    fn columns_are_local_and_exclude_gaming() {
        let mut data = json!({"ponie_protocol":1,"monitors":{"focused":0,"elements":[{"workspaces":{
            "focused":0, "elements":[{"workspace_id":"A", "tile":true, "layout":{"Default":"Scrolling"},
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
