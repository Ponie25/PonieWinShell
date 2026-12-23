//! PonieShell's saved settings. Only fixed layout values and bounded numeric
//! slots cross the user profile boundary. No commands or file paths are read.
use crate::monitor::Monitor;
use crate::workspace::Workspace;
use crate::{DefaultLayout, Layout, Notification, NotificationEvent, SocketMessage, WindowManager};
use hotwatch::notify::{self, RecursiveMode, Watcher};
use parking_lot::{Mutex, RwLock};
use serde::Deserialize;
use std::collections::BTreeMap;
use std::path::Path;
use std::sync::{Arc, OnceLock};
use std::time::Duration;

const FILE: &str = "settings-app.json";
const MAX_SLOT: usize = 20;
static RULES: OnceLock<RwLock<Profile>> = OnceLock::new();

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize, Default)]
pub(crate) enum Insert {
    #[default]
    Focused,
    Left,
    Right,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize, Default)]
enum Align {
    #[default]
    Left,
    Center,
    Right,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
enum Free {
    Floating,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(untagged)]
enum Mode {
    Tile(DefaultLayout),
    Free(Free),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub(crate) struct Rule {
    layout: Mode,
    columns: u8,
    align: Align,
    pub(crate) insert: Insert,
}
impl Default for Rule {
    fn default() -> Self {
        Self {
            layout: Mode::Tile(DefaultLayout::Scrolling),
            columns: 2,
            align: Align::Left,
            insert: Insert::Focused,
        }
    }
}
impl Rule {
    pub(crate) fn alignment(self) -> f64 {
        match self.align {
            Align::Left => 0.,
            Align::Center => 0.5,
            Align::Right => 1.,
        }
    }
    pub(crate) fn floating(self) -> bool {
        matches!(self.layout, Mode::Free(_))
    }
}

#[derive(Debug, Default, Clone, PartialEq)]
struct Profile {
    default: Rule,
    slots: BTreeMap<usize, Rule>,
}
impl Profile {
    fn parse(bytes: &[u8]) -> Option<Self> {
        Self::parse_with_previous(bytes, &Self::default())
    }

    fn parse_with_previous(bytes: &[u8], previous: &Self) -> Option<Self> {
        let data: serde_json::Value = serde_json::from_slice(bytes).ok()?;
        let Some(rules) = data.as_object()?.get("komorebiWorkspaces") else {
            return Some(Self::default());
        };
        let mut result = Self::default();
        for (key, value) in rules.as_object()? {
            let slot = key.parse::<usize>().ok().filter(|n| {
                (1..=MAX_SLOT).contains(n) && *key == n.to_string()
            });
            if slot.is_none() && key != "default" {
                tracing::warn!("Ignoring invalid workspace key {key:?}, expected default or 1..={MAX_SLOT}");
                continue;
            }
            let rule = Rule::deserialize(value)
                .ok()
                .filter(|rule| {
                    value.is_object() && (1..=8).contains(&rule.columns)
                        && ["layout", "align", "insert"].iter().all(|key| {
                            value.get(key).is_none_or(serde_json::Value::is_string)
                        })
                });
            // Omission intentionally unpins. A malformed value alone must
            // neither release a live pin nor discard valid sibling changes.
            if rule.is_none() {
                tracing::warn!("Invalid workspace rule {key}: check layout, columns (1..=8), align and insert");
            }
            if let Some(slot) = slot {
                if let Some(rule) = rule.or_else(|| previous.slots.get(&slot).copied()) {
                    result.slots.insert(slot, rule);
                }
            } else {
                result.default = rule.unwrap_or(previous.default);
            }
        }
        Some(result)
    }
    fn reserved(&self) -> usize {
        self.slots.keys().next_back().copied().unwrap_or(0)
    }

    /// The old fork wrote both names together when it reserved a slot.
    /// Upgrade only that exact pair in pre-protocol startup quicksaves.
    /// A manual "WS 9" in a new session is always just a name.
    fn migrate_quicksave(&self, protocol: u32, monitor: &mut Monitor) {
        if protocol != 0 {
            return;
        }
        for &slot in self.slots.keys() {
            let idx = slot - 1;
            let Some(ws) = monitor.workspaces().get(idx) else { continue };
            let marker = format!("WS {slot}");
            if ws.workspace_id.is_empty() && !ws.pinned && !ws.reserved
                && ws.name.as_ref() == Some(&marker)
                && monitor.workspace_names.get(&idx) == Some(&marker)
            {
                let name = slot.to_string();
                monitor.workspaces_mut()[idx].name = Some(name.clone());
                monitor.workspace_names.insert(idx, name);
                tracing::info!("Migrated legacy workspace pin {slot} from startup state");
            }
        }
    }

    fn apply(&self, monitor: &mut Monitor) {
        let n = self.reserved();
        if n > 0 && monitor.workspaces().len() <= n {
            // The extra empty workspace is niri's spare.
            monitor.workspaces_mut().resize_with(n + 1, Workspace::default);
        }
        for (i, ws) in monitor.workspaces_mut().iter_mut().enumerate() {
            let slot = i + 1;
            let pin = self.slots.get(&slot);
            ws.reserved = slot <= n;
            // The name belongs to the user, including a literal "WS 9".
            if ws.has_custom_name() {
                ws.pinned = false;
                ws.desktop_rule = None;
                continue;
            }
            let rule = pin.copied().unwrap_or(self.default);
            let changed = ws.desktop_rule != Some(rule) || ws.pinned != pin.is_some();
            ws.pinned = pin.is_some();
            if !changed && pin.is_none() && !ws.is_empty() {
                continue;
            }
            let layout = match rule.layout {
                Mode::Tile(layout) => layout,
                Mode::Free(_) => DefaultLayout::BSP,
            };
            if ws.layout != Layout::Default(layout) {
                ws.layout = Layout::Default(layout);
                ws.layout_flip = None;
                ws.resize_dimensions.fill(None);
                ws.scrolling = None;
            }
            if ws.fullscreen_owner.is_none() && (changed || pin.is_some()) {
                ws.tile = !rule.floating();
            }
            if changed && layout == DefaultLayout::Scrolling {
                ws.set_scrolling_columns(usize::from(rule.columns));
            }
            ws.desktop_rule = Some(rule);
        }
    }
}

pub(crate) fn reserved() -> usize {
    RULES.get().map_or(0, |rules| rules.read().reserved())
}
pub(crate) fn sync(monitor: &mut Monitor) {
    if let Some(rules) = RULES.get() {
        rules.read().apply(monitor);
    }
}
fn load(path: &Path) -> Option<Profile> {
    match std::fs::read(path) {
        Ok(data) => match RULES.get() {
            Some(rules) => Profile::parse_with_previous(&data, &rules.read()),
            None => Profile::parse(&data),
        },
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Some(Profile::default()),
        _ => None,
    }
}
fn refresh(wm: &mut WindowManager, next: Profile) {
    let Some(rules) = RULES.get() else { return };
    if *rules.read() == next {
        return;
    }
    let before = rules.read().reserved();
    let after = next.reserved();
    *rules.write() = next;
    let offset = wm.work_area_offset;
    for m in wm.monitors_mut() {
        sync(m);
        if after < before {
            m.compact_after(after);
        }
        if let Err(e) = m.update_focused_workspace(offset) {
            tracing::warn!("Cannot refresh workspace layout: {e}");
        }
    }
    wm.update_known_hwnds();
    crate::border_manager::send_force_update();
    crate::stackbar_manager::send_notification();
    let _ = crate::notify_subscribers(
        Notification {
            event: NotificationEvent::Socket(SocketMessage::State),
            state: (&*wm).into(),
        },
        true,
    );
    tracing::info!("Applied workspace preferences, reserved through {after}");
}

pub fn start(wm: &Arc<Mutex<WindowManager>>, quicksave: Option<crate::state::State>) {
    let root = std::env::var_os("PONIESHELL_RICE_DIR")
        .filter(|dir| !dir.is_empty())
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| dirs::home_dir().unwrap_or_default().join(".config/rice"));
    let path = root.join(FILE);
    let (tx, rx) = std::sync::mpsc::sync_channel(1);
    let watcher = notify::recommended_watcher(move |result: notify::Result<notify::Event>| {
        if let Ok(event) = result
            && event
                .paths
                .iter()
                .any(|p| p.file_name().is_some_and(|s| s == FILE))
        {
            let _ = tx.try_send(());
        }
    })
    .and_then(|mut watcher| {
        watcher.watch(&root, RecursiveMode::NonRecursive)?;
        Ok(watcher)
    });
    // Use the very same profile for interpreting old markers and the first
    // sync. Live reloads and explicit state loads never reinterpret names.
    let profile = load(&path).unwrap_or_default();
    if let Some(mut state) = quicksave {
        for monitor in state.monitors.elements_mut() {
            profile.migrate_quicksave(state.ponie_protocol, monitor);
        }
        wm.lock().apply_state(state);
    }
    RULES.get_or_init(|| RwLock::new(profile));
    for monitor in wm.lock().monitors_mut() {
        sync(monitor);
    }
    let Ok(watcher) = watcher else {
        tracing::warn!("Cannot watch PonieShell workspace settings");
        return;
    };
    let weak = Arc::downgrade(wm);
    std::thread::spawn(move || {
        let _watcher = watcher;
        while rx.recv().is_ok() {
            while rx.recv_timeout(Duration::from_millis(100)).is_ok() {}
            let Some(wm) = weak.upgrade() else { break };
            if let Some(next) = load(&path) {
                refresh(&mut wm.lock(), next);
            } else {
                tracing::warn!("Ignoring invalid workspace settings");
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::Rect;
    #[test]
    fn slot_nine_survives_compaction_and_can_be_released() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "test".into(),
            "test".into(),
            "test".into(),
            None,
        );
        let profile =
            Profile::parse(br#"{"komorebiWorkspaces":{"9":{"layout":"Floating"}}}"#).unwrap();
        profile.apply(&mut m);
        m.compact_after(profile.reserved());
        assert_eq!(m.workspaces().len(), 10);
        assert!(!m.workspaces()[8].tile);
        assert!(m.workspaces()[9].tile && m.workspaces()[9].is_scrolling());
        assert!(m.workspaces()[8].pinned);
        assert!(m.workspaces()[8].name.is_none());
        assert!(m.workspaces().iter().take(9).all(|w| w.reserved));
        assert!(!m.workspaces()[9].reserved);
        m.workspaces_mut()[8].tile = true;
        profile.apply(&mut m);
        assert!(!m.workspaces()[8].tile);
        Profile::default().apply(&mut m);
        assert!(m.workspaces().iter().all(|w| !w.pinned && !w.reserved));
        assert!(m.workspaces()[8].tile && m.workspaces()[8].is_scrolling());
        m.compact_after(0);
        assert_eq!(m.workspaces().len(), 1);
    }
    #[test]
    fn settings_boundaries_and_special_desktops() {
        for input in [
            r#"{"0":{}}"#,
            r#"{"21":{}}"#,
            r#"{"1":{"columns":0}}"#,
            r#"{"1":{"columns":9}}"#,
            r#"{"1":{"layout":"Oops"}}"#,
        ] {
            assert_eq!(
                Profile::parse(format!(r#"{{"komorebiWorkspaces":{input}}}"#).as_bytes()),
                Some(Profile::default())
            );
        }
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "test".into(),
            "test".into(),
            "test".into(),
            None,
        );
        m.ensure_workspace_count(4);
        m.workspaces_mut()[1].name = Some("Gaming".into());
        m.workspaces_mut()[1].tile = false;
        let profile = Profile::parse(
            br#"{"komorebiWorkspaces":{"default":{"layout":"Grid"},"3":{"layout":"Rows"}}}"#,
        )
        .unwrap();
        profile.apply(&mut m);
        assert_eq!(
            m.workspaces()[0].layout,
            Layout::Default(DefaultLayout::Grid)
        );
        assert!(!m.workspaces()[1].tile);
        assert_eq!(
            m.workspaces()[2].layout,
            Layout::Default(DefaultLayout::Rows)
        );
        assert_eq!(
            m.workspaces()[3].layout,
            Layout::Default(DefaultLayout::Grid)
        );
    }

    #[test]
    fn bad_rules_are_isolated_and_only_explicit_omissions_unpin() {
        let last = Profile::parse(br#"{"komorebiWorkspaces":{
            "default":{"columns":4},"9":{"layout":"Floating"},"10":{}
        }}"#).unwrap();
        let partial = br#"{"komorebiWorkspaces":{
            "default":{"columns":9},"1":{"columns":3},"9":{"columns":0},
            "2":{"layout":"Unknown"},"3":{"align":"no"},"4":{"insert":"no"},
            "5":{"column":4},"6":7,"7":[],"8":null,"01":{},"21":{},"20":{},
            "11":{"layout":{"Scrolling":null}},"12":{"align":{"Left":null}}
        }}"#;
        let first = Profile::parse(partial).unwrap();
        assert_eq!(first.default, Rule::default());
        assert_eq!(first.slots.keys().copied().collect::<Vec<_>>(), [1, 20]);
        assert_eq!(first.slots[&1].columns, 3);
        let next = Profile::parse_with_previous(partial, &last).unwrap();
        assert_eq!(next.default, last.default);
        assert_eq!(next.slots.keys().copied().collect::<Vec<_>>(), [1, 9, 20]);
        assert_eq!(next.slots[&9], last.slots[&9]);
        assert_eq!(Profile::parse_with_previous(b"{}", &last), Some(Profile::default()));
        assert!(Profile::parse(br#"{"komorebiWorkspaces":[]}"#).is_none());
        assert!(Profile::parse(b"[").is_none());
    }

    fn monitor() -> Monitor {
        Monitor::new(17, Rect::default(), Rect::default(),
            "test".into(), "test".into(), "test".into(), None)
    }

    #[test]
    fn only_exact_legacy_quicksave_markers_with_active_pins_are_migrated() {
        let rules = Profile::parse(br#"{"komorebiWorkspaces":{
            "1":{},"3":{},"4":{},"5":{},"6":{},"7":{},"9":{"layout":"Floating"}
        }}"#).unwrap();
        let mut m = monitor();
        m.ensure_workspace_count(10);
        for (i, name) in ["WS 1", "WS 2", "WS 03", "Gaming", "WS 5", "WS 6", "WS 7",
                          "WS 9", "WS 9", "10"].into_iter().enumerate() {
            let ws = &mut m.workspaces_mut()[i];
            ws.name = Some(name.into());
            if i != 6 {
                ws.workspace_id.clear();
            }
        }
        m.reindex_names();
        m.workspace_names.remove(&4);
        m.workspace_names.insert(5, "custom".into());
        let original = m.clone();
        rules.migrate_quicksave(1, &mut m);
        assert_eq!(m, original);
        rules.migrate_quicksave(0, &mut m);
        for i in 1..8 {
            assert_eq!(m.workspaces()[i].name, original.workspaces()[i].name);
            assert_eq!(m.workspace_names.get(&i), original.workspace_names.get(&i));
        }
        for i in [0, 8] {
            assert_eq!(m.workspace_names[&i], (i + 1).to_string());
            assert_eq!(m.workspaces()[i].name.as_ref(), m.workspace_names.get(&i));
        }
        for ws in m.workspaces_mut() {
            ws.reset_restored_identity();
        }
        rules.apply(&mut m);
        rules.apply(&mut m);
        assert!(m.workspaces()[0].pinned && m.workspaces()[8].pinned);
        assert!(!m.workspaces()[8].tile);
        // Only the unmatched name at slot 8 survives. Never create a second copy.
        assert_eq!(m.workspaces().iter().filter(|w| w.name.as_deref() == Some("WS 9")).count(), 1);
        assert_eq!(m.workspaces().iter().filter(|w| w.pinned).count(), 2);
    }

    #[test]
    fn custom_names_win_without_becoming_markers() {
        let mut m = monitor();
        m.ensure_workspace_count(10);
        let rules = Profile::parse(br#"{"komorebiWorkspaces":{
            "1":{},"8":{"layout":"Floating"},"9":{"layout":"Floating"}
        }}"#).unwrap();
        m.workspaces_mut()[0].name = Some("1".into());
        m.workspaces_mut()[7].name = Some("Gaming".into());
        m.workspaces_mut()[8].name = Some("WS 9".into());
        m.reindex_names();
        let original_names = m.workspace_names.clone();
        for profile in [&rules, &Profile::default(), &rules] {
            profile.apply(&mut m);
            assert_eq!(m.workspace_names, original_names);
            for i in [7, 8] {
                let ws = &m.workspaces()[i];
                assert!(!ws.pinned && ws.tile && ws.desktop_rule.is_none());
                assert_eq!(ws.name.as_ref(), original_names.get(&i));
            }
        }
        assert!(m.workspaces()[0].pinned);
        assert!(m.workspaces()[8].reserved);
        m.workspaces_mut()[8].name = Some("9".into());
        rules.apply(&mut m);
        assert!(m.workspaces()[8].pinned && !m.workspaces()[8].tile);
    }

    #[test]
    fn direct_removal_preserves_reserved_ids_and_frozen_overview_detects_refill() {
        let mut m = monitor();
        let rules = Profile::parse(br#"{"komorebiWorkspaces":{"1":{},"9":{"layout":"Floating"}}}"#).unwrap();
        rules.apply(&mut m);
        m.workspaces_mut()[8].add_float(crate::window::Window::from(42));
        m.workspaces.focus(2);
        let guard = crate::core::OverviewGuard {
            monitor_id: m.id,
            workspace_ids: m.workspaces().iter().map(|w| w.workspace_id.clone()).collect(),
        };
        assert_eq!(guard.workspace_ids.iter().collect::<std::collections::HashSet<_>>().len(), 10);
        assert!(m.matches_overview(&guard));
        let mut other = guard.clone();
        other.monitor_id += 1;
        assert!(!m.matches_overview(&other));
        for idx in 0..9 {
            assert!(m.remove_workspace_by_idx(idx).is_none());
            assert_eq!(m.focused_workspace_idx(), 2);
            assert!(m.matches_overview(&guard));
            assert!(m.workspaces()[8].contains_window(42));
        }
        Profile::default().apply(&mut m);
        m.compact_after(0);
        assert!(m.workspaces()[1].contains_window(42));
        assert!(!m.matches_overview(&guard));
        m.ensure_workspace_count(10);
        assert!(!m.matches_overview(&guard));
        assert!(m.remove_workspace_by_idx(2).is_some());
    }

    #[test]
    fn saved_state_cannot_replay_identity_or_pin_authority() {
        let ws = Workspace { pinned: true, reserved: true, ..Workspace::default() };
        let data = serde_json::to_value(&ws).unwrap();
        assert_eq!(data["workspace_id"], ws.workspace_id);
        assert_eq!(data["pinned"], true);
        assert_eq!(data["reserved"], true);
        let mut restored: Workspace = serde_json::from_value(data).unwrap();
        assert!(restored.pinned && restored.reserved);
        assert_eq!(restored.workspace_id, ws.workspace_id);
        restored.reset_restored_identity();
        assert!(!restored.pinned && !restored.reserved);
        assert_ne!(restored.workspace_id, ws.workspace_id);
    }
}
