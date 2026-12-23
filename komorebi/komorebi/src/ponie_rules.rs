//! PonieShell commands. All state comparisons and mutations run under the
//! command listener's WindowManager lock. No foreground-relative toggles.
use crate::core::{PonieWindowRule, SocketMessage};
use crate::monitor::Monitor;
use crate::window::Window;
use crate::window_manager::WindowManager;
use crate::windows_api::WindowsApi;
use crate::workspace::Workspace;
use color_eyre::eyre;

use crate::animation::{self, prefix::AnimationPrefix};
use crate::core::WindowKind;
use crate::{border_manager as border, stackbar_manager as stack, transparency_manager as alpha};
use std::collections::{HashMap, HashSet};
use std::sync::atomic::Ordering::SeqCst;

type Setting = (
    std::mem::Discriminant<SocketMessage>,
    Option<WindowKind>,
    Option<AnimationPrefix>,
);
type Gaps = (Option<i32>, Option<i32>);

/// Keep the pre-override values inside the WM. The Settings process can be
/// closed, restarted, or replaced while the same shell profile is active.
#[derive(Debug, Default)]
pub(crate) struct Overrides {
    pub revision: String,
    original: HashMap<Setting, Option<SocketMessage>>,
    gaps: HashMap<String, Gaps>,
}

fn key(command: &SocketMessage) -> Setting {
    let mut key = (std::mem::discriminant(command), None, None);
    match command {
        SocketMessage::BorderColour(kind, ..) => key.1 = Some(*kind),
        SocketMessage::AnimationDuration(_, prefix) => key.2 = *prefix,
        _ => (),
    }
    key
}

fn layout_setting(command: &SocketMessage) -> bool {
    use SocketMessage::*;
    matches!(
        command,
        Border(..)
            | BorderWidth(1..=12)
            | BorderOffset(-50..=50)
            | BorderColour(_, 0..=255, 0..=255, 0..=255)
            | BorderStyle(..)
            | Transparency(..)
            | TransparencyAlpha(..)
            | StackbarMode(..)
            | StackbarLabel(..)
            | StackbarHeight(1..=100)
            | StackbarTabWidth(1..=500)
            | MouseFollowsFocus(..)
            | ResizeDelta(1..=500)
            | AnimationFps(30 | 60 | 120 | 240)
            | AnimationDuration(
                1..=1000,
                Some(AnimationPrefix::Movement | AnimationPrefix::Workspace)
            )
    )
}

fn snapshot(wm: &WindowManager, cmd: &SocketMessage) -> Option<SocketMessage> {
    use SocketMessage::*;
    Some(match cmd {
        Border(_) => Border(border::BORDER_ENABLED.load(SeqCst)),
        BorderWidth(_) => BorderWidth(border::BORDER_WIDTH.load(SeqCst)),
        BorderOffset(_) => BorderOffset(border::BORDER_OFFSET.load(SeqCst)),
        BorderStyle(_) => BorderStyle(border::STYLE.load()),
        BorderColour(kind, ..) => {
            let value = match kind {
                WindowKind::Single => border::FOCUSED.load(SeqCst),
                WindowKind::Stack => border::STACK.load(SeqCst),
                WindowKind::Monocle => border::MONOCLE.load(SeqCst),
                WindowKind::Unfocused => border::UNFOCUSED.load(SeqCst),
                WindowKind::UnfocusedLocked => border::UNFOCUSED_LOCKED.load(SeqCst),
                WindowKind::Floating => border::FLOATING.load(SeqCst),
            };
            let c = komorebi_themes::colour::Rgb::from(value);
            BorderColour(*kind, c.r, c.g, c.b)
        }
        Transparency(_) => Transparency(alpha::TRANSPARENCY_ENABLED.load(SeqCst)),
        TransparencyAlpha(_) => TransparencyAlpha(alpha::TRANSPARENCY_ALPHA.load(SeqCst)),
        StackbarMode(_) => StackbarMode(stack::STACKBAR_MODE.load()),
        StackbarLabel(_) => StackbarLabel(stack::STACKBAR_LABEL.load()),
        StackbarHeight(_) => StackbarHeight(stack::STACKBAR_TAB_HEIGHT.load(SeqCst)),
        StackbarTabWidth(_) => StackbarTabWidth(stack::STACKBAR_TAB_WIDTH.load(SeqCst)),
        MouseFollowsFocus(_) => MouseFollowsFocus(wm.mouse_follows_focus),
        ResizeDelta(_) => ResizeDelta(wm.resize_delta),
        AnimationFps(_) => AnimationFps(animation::ANIMATION_FPS.load(SeqCst)),
        AnimationDuration(_, Some(prefix)) => AnimationDuration(
            *animation::ANIMATION_DURATION_PER_ANIMATION
                .lock()
                .get(prefix)?,
            Some(*prefix),
        ),
        _ => return None,
    })
}

impl Overrides {
    fn gap_update(&mut self, ws: &mut Workspace, gaps: Option<(i32, i32)>) -> bool {
        let current = (ws.container_padding, ws.workspace_padding);
        let target = if let Some((inner, margin)) = gaps {
            self.gaps.entry(ws.workspace_id.clone()).or_insert(current);
            (Some(inner), Some(margin))
        } else if let Some(original) = self.gaps.remove(&ws.workspace_id) {
            original
        } else {
            return false;
        };
        (ws.container_padding, ws.workspace_padding) = target;
        target != current
    }
}

impl WindowManager {
    pub(crate) fn ponie_layout_apply(
        &mut self,
        revision: &str,
        commands: &[SocketMessage],
        gaps: Option<(i32, i32)>,
    ) -> eyre::Result<bool> {
        let keys: HashSet<_> = commands.iter().map(key).collect();
        if commands.len() > 32
            || revision.len() > 64
            || keys.len() != commands.len()
            || !commands.iter().all(layout_setting)
            || !matches!(gaps, None | Some((0..=40, 0..=80)))
        {
            return Ok(false);
        }
        // A failed partial application remains visibly pending and retryable.
        self.ponie_layout.revision = "pending".into();
        let mut updates = Vec::new();
        for (k, original) in &self.ponie_layout.original {
            if keys.contains(k) {
                continue;
            }
            if let Some(original) = original {
                updates.push(original.clone());
            } else if let Some(prefix) = k.2 {
                // Inherited duration must stay inherited after removing a rule.
                animation::ANIMATION_DURATION_PER_ANIMATION
                    .lock()
                    .remove(&prefix);
            }
        }
        for cmd in commands {
            let current = snapshot(self, cmd);
            let changed = current
                .as_ref()
                .is_none_or(|c| serde_json::to_value(c).ok() != serde_json::to_value(cmd).ok());
            self.ponie_layout
                .original
                .entry(key(cmd))
                .or_insert(current);
            if changed {
                updates.push(cmd.clone());
            }
        }
        // Reuse the normal typed setters (including side effects) under this
        // same WM lock. The allowlist excludes all nested profile commands.
        for cmd in &updates {
            self.process_command(cmd.clone(), std::io::sink())?;
        }
        let mut layout = std::mem::take(&mut self.ponie_layout);
        let mut alive = HashSet::new();
        let geometry = updates.iter().any(|cmd| {
            matches!(
                cmd,
                SocketMessage::Border(_)
                    | SocketMessage::BorderWidth(_)
                    | SocketMessage::BorderOffset(_)
                    | SocketMessage::StackbarHeight(_)
            )
        });
        let mut refresh = vec![];
        for (mi, monitor) in self.monitors_mut().iter_mut().enumerate() {
            let active = monitor.focused_workspace_idx();
            let mut repaint = geometry;
            for (wi, ws) in monitor.workspaces_mut().iter_mut().enumerate() {
                alive.insert(ws.workspace_id.clone());
                if layout.gap_update(ws, gaps) && wi == active {
                    repaint = true;
                }
            }
            if repaint {
                refresh.push(mi);
            }
        }
        layout.gaps.retain(|id, _| alive.contains(id));
        self.ponie_layout = layout;
        for mi in refresh {
            self.update_focused_workspace_by_monitor_idx(mi)?;
        }
        self.ponie_layout
            .original
            .retain(|key, _| keys.contains(key));
        self.ponie_layout.revision = revision.to_owned();
        Ok(true)
    }
}
pub(crate) fn columns(ws: &mut Workspace, id: &str, expected: usize, count: usize) -> bool {
    if id.is_empty()
        || ws.workspace_id != id
        || !ws.tile
        || !ws.is_scrolling()
        || ws.ponie_gaming
        || ws.fullscreen_owner.is_some()
        || !(1..=8).contains(&count)
        || ws
            .layout_options
            .and_then(|o| o.scrolling)
            .map_or(3, |o| o.columns)
            != expected
    {
        return false;
    }
    ws.set_scrolling_columns(count);
    true
}

fn owns(hwnd: isize, pid: u32) -> bool {
    pid != 0 && WindowsApi::is_window(hwnd) && WindowsApi::window_thread_process_id(hwnd).0 == pid
}

fn eligible(ws: &Workspace) -> bool {
    ws.monocle_container.is_none() && ws.maximized_window.is_none() && ws.fullscreen_owner.is_none()
}

fn source_matches(m: &Monitor, rule: &PonieWindowRule, actual_pid: u32) -> bool {
    rule.pid != 0
        && rule.pid == actual_pid
        && !rule.workspace_id.is_empty()
        && m.workspaces().get(rule.workspace).is_some_and(|ws| {
            ws.workspace_id == rule.workspace_id
                && eligible(ws)
                && (ws.floating_windows().iter().any(|w| w.hwnd == rule.hwnd)
                    || (!rule.gaming
                        && ws
                            .containers()
                            .iter()
                            .any(|c| c.focused_window().is_some_and(|w| w.hwnd == rule.hwnd))))
        })
}

// Only a free trailing slot beyond every reservation can become Gaming.
// A user-created workspace with this name is never adopted.
fn gaming_target(m: &mut Monitor) -> Option<usize> {
    if let Some((i, ws)) = m
        .workspaces()
        .iter()
        .enumerate()
        .find(|(_, ws)| ws.ponie_gaming)
    {
        return (!ws.tile && eligible(ws)).then_some(i);
    }
    let mut name = "Gaming".to_owned();
    for n in 1.. {
        if !m
            .workspaces()
            .iter()
            .any(|ws| ws.name.as_ref() == Some(&name))
        {
            break;
        }
        name = format!("Gaming (auto {n})");
    }
    let idx = m
        .workspaces()
        .iter()
        .rposition(|ws| !ws.is_empty() || ws.reserved || ws.has_custom_name())
        .map_or(0, |i| i + 1)
        .max(crate::desktop_rules::reserved());
    m.ensure_workspace_count(idx + 1);
    let ws = &mut m.workspaces_mut()[idx];
    if !ws.is_empty() || ws.float_override == Some(true) || !eligible(ws) {
        return None;
    }
    ws.ponie_gaming = true;
    ws.name = Some(name.clone());
    ws.tile = false;
    m.workspace_names.insert(idx, name);
    Some(idx)
}

pub(crate) fn retire(m: &mut Monitor, id: &str) -> bool {
    let Some(idx) = m.workspaces().iter().position(|ws| {
        !id.is_empty()
            && ws.workspace_id == id
            && ws.ponie_gaming
            && !ws.tile
            && ws.is_empty()
            && eligible(ws)
    }) else {
        return false;
    };
    let ws = &mut m.workspaces_mut()[idx];
    ws.ponie_gaming = false;
    ws.name = Some((idx + 1).to_string());
    ws.tile = true;
    ws.desktop_rule = None;
    m.workspace_names.insert(idx, (idx + 1).to_string());
    crate::desktop_rules::sync(m);
    true
}

fn set_float(ws: &mut Workspace, hwnd: isize, activate: bool) -> eyre::Result<bool> {
    if ws.floating_windows().iter().any(|w| w.hwnd == hwnd) {
        return Ok(false);
    }
    let Some(idx) = ws.container_idx_for_window(hwnd) else {
        return Ok(false);
    };
    if ws.containers()[idx]
        .focused_window()
        .is_none_or(|w| w.hwnd != hwnd)
    {
        return Ok(false);
    }
    let previous = (
        ws.layer,
        ws.focused_container_idx(),
        ws.focused_floating_window_idx(),
    );
    let single = ws.containers()[idx].windows().len() == 1;
    ws.focus_container(idx);
    ws.new_floating_window()?;
    if single && idx < ws.latest_layout.len() {
        ws.latest_layout.remove(idx);
    }
    if !activate {
        ws.layer = previous.0;
        if !ws.containers().is_empty() {
            let old = previous
                .1
                .saturating_sub(usize::from(single && idx < previous.1));
            ws.focus_container(old.min(ws.containers().len() - 1));
        }
        if previous.2 < ws.floating_windows().len() {
            ws.floating_windows.focus(previous.2);
        }
        ws.reconcile_layer();
    }
    Ok(true)
}

impl WindowManager {
    pub(crate) fn ponie_window_rule(&mut self, rule: &PonieWindowRule) -> eyre::Result<bool> {
        let (mi, src, hwnd) = (rule.monitor, rule.workspace, rule.hwnd);
        let foreground =
            self.focused_monitor_idx() == mi && WindowsApi::foreground_window().ok() == Some(hwnd);
        let placement = self.window_management_behaviour.toggle_float_placement;
        let Some(m) = self.monitors_mut().get_mut(mi) else {
            return Ok(false);
        };
        if !WindowsApi::is_window(hwnd)
            || !source_matches(m, rule, WindowsApi::window_thread_process_id(hwnd).0)
        {
            return Ok(false);
        }
        let mut window = Window::from(hwnd);
        let dst = if rule.gaming {
            let exe = window.exe().unwrap_or_default();
            if !(exe.eq_ignore_ascii_case("GenshinImpact.exe")
                && window.class().as_deref().ok() == Some("UnityWndClass")
                || exe.eq_ignore_ascii_case("HYP.exe")
                    && window.title().as_deref().ok() == Some("HoYoPlay"))
            {
                return Ok(false);
            }
            let Some(idx) = gaming_target(m) else {
                return Ok(false);
            };
            idx
        } else if let Some(dst) = rule.destination {
            if dst >= 999
                || m.workspaces().get(dst).map(|ws| &ws.workspace_id)
                    != rule.destination_id.as_ref()
            {
                return Ok(false);
            }
            m.ensure_workspace_count(dst + 1);
            if !eligible(&m.workspaces()[dst]) {
                return Ok(false);
            }
            dst
        } else {
            src
        };
        let active = m.focused_workspace_idx();
        let follow = src != dst && foreground && active == src && !rule.silent;
        let floated = rule.float
            && set_float(
                &mut m.workspaces_mut()[src],
                hwnd,
                foreground && active == src && src == dst,
            )?;
        if floated && placement.should_center() {
            let _ = window.center(&m.work_area_size, placement.should_resize());
        }
        if src != dst {
            if !m.move_preview(src, dst, hwnd) {
                return Ok(false);
            }
            if rule.silent
                && foreground
                && active == src
                && let Some((prior, pid)) = rule.previous
                && owns(prior, pid)
                && m.workspaces()[src].contains_window(prior)
                && WindowsApi::foreground_window().ok() == Some(hwnd)
            {
                let _ = Window::from(prior).focus(false);
            }
            if dst == active {
                window.restore();
            } else {
                window.hide();
            }
        }
        if follow {
            self.focus_workspace(dst)?;
        } else if active == src || active == dst {
            let _guard = crate::live_resize::InPlace::new();
            self.update_focused_workspace_by_monitor_idx(mi)?;
        }
        Ok(true)
    }

    pub(crate) fn ponie_restore_silent(
        &mut self,
        mi: usize,
        id: &str,
        hwnd: isize,
        pid: u32,
        input: u32,
    ) -> eyre::Result<bool> {
        use windows::Win32::UI::Input::KeyboardAndMouse::{GetLastInputInfo, LASTINPUTINFO};
        let mut info = LASTINPUTINFO {
            cbSize: size_of::<LASTINPUTINFO>() as u32,
            dwTime: 0,
        };
        if self.focused_monitor_idx() != mi
            || id.is_empty()
            || !owns(hwnd, pid)
            || WindowsApi::foreground_window().ok() != Some(hwnd)
            || !self.focused_workspace()?.contains_window(hwnd)
            || !unsafe { GetLastInputInfo(&mut info) }.as_bool()
            || info.dwTime != input
        {
            return Ok(false);
        }
        let Some(m) = self.focused_monitor() else {
            return Ok(false);
        };
        let Some(idx) = m.workspaces().iter().position(|ws| ws.workspace_id == id) else {
            return Ok(false);
        };
        if idx != m.focused_workspace_idx() {
            self.focus_workspace(idx)?;
        }
        Ok(true)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::container::Container;
    use crate::workspace::WorkspaceLayer;
    use crate::{DefaultLayout, Layout, Rect};
    fn monitor() -> Monitor {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "Test".into(),
            "Test".into(),
            "Test".into(),
            None,
        );
        m.ensure_workspace_count(2);
        m
    }
    #[test]
    fn reject_stale_temporary_columns() {
        let mut m = monitor();
        let ws = &mut m.workspaces_mut()[0];
        ws.layout = Layout::Default(DefaultLayout::Scrolling);
        ws.set_scrolling_columns(2);
        let id = ws.workspace_id.clone();
        assert!(!columns(ws, "stale", 2, 3));
        assert!(!columns(ws, &id, 4, 3));
        assert!(!columns(ws, &id, 2, 9));
        assert!(columns(ws, &id, 2, 3));
        assert!(!columns(ws, &id, 2, 4));
        ws.tile = false;
        assert!(!columns(ws, &id, 3, 4));
    }
    #[test]
    fn profile_switch_restores_only_overridden_values_and_acknowledges_revision() {
        // Private, unserved socket. No monitor discovery, HWNDs or WM process.
        let dir = std::env::temp_dir().join(nanoid::nanoid!(10));
        std::fs::create_dir(&dir).unwrap();
        let path = dir.join("wm");
        let mut wm = WindowManager::new(crossbeam_channel::never(), Some(path.clone())).unwrap();
        wm.virtual_desktop_id = None;
        wm.resize_delta = 87;
        wm.mouse_follows_focus = true;
        let send = |wm: &mut WindowManager, revision: &str, list: Vec<SocketMessage>| {
            let mut ack = Vec::new();
            wm.process_command(
                SocketMessage::PonieLayout(revision.into(), list, None),
                &mut ack,
            )
            .unwrap();
            ack
        };
        assert_eq!(
            send(
                &mut wm,
                "A",
                vec![
                    SocketMessage::ResizeDelta(110),
                    SocketMessage::MouseFollowsFocus(false)
                ]
            ),
            b"true"
        );
        assert_eq!(wm.resize_delta, 110);
        assert!(!wm.mouse_follows_focus);
        assert_eq!(
            send(&mut wm, "B", vec![SocketMessage::ResizeDelta(120)]),
            b"true"
        );
        assert!(wm.mouse_follows_focus);
        assert_eq!(wm.resize_delta, 120);
        assert_eq!(
            send(&mut wm, "invalid", vec![SocketMessage::ToggleFloat]),
            b"false"
        );
        assert_eq!(wm.ponie_layout.revision, "B");
        assert_eq!(send(&mut wm, "", vec![]), b"true");
        assert_eq!(wm.resize_delta, 87);
        assert!(wm.ponie_layout.original.is_empty());
        drop(wm);
        if path.exists() {
            std::fs::remove_file(path).unwrap();
        }
        std::fs::remove_dir(dir).unwrap();
    }
    #[test]
    fn removing_gap_override_restores_each_workspace_by_id() {
        let mut m = monitor();
        let mut overrides = Overrides::default();
        m.workspaces_mut()[0].container_padding = None;
        m.workspaces_mut()[1].container_padding = Some(11);
        for ws in m.workspaces_mut() {
            overrides.gap_update(ws, Some((8, 16)));
            overrides.gap_update(ws, Some((12, 18)));
        }
        m.workspaces_mut().swap(0, 1);
        for ws in m.workspaces_mut() {
            overrides.gap_update(ws, None);
        }
        assert_eq!(m.workspaces()[0].container_padding, Some(11));
        assert_eq!(m.workspaces()[1].container_padding, None);
    }
    #[test]
    fn float_assignment_checks_identity_and_preserves_new_focus() {
        let mut m = monitor();
        let ws = &mut m.workspaces_mut()[0];
        for hwnd in [101isize, 102] {
            let mut c = Container::default();
            c.add_window(Window::from(hwnd));
            ws.add_container_to_back(c);
        }
        ws.focus_container(1);
        let mut rule = PonieWindowRule {
            monitor: 0,
            workspace: 0,
            workspace_id: ws.workspace_id.clone(),
            hwnd: 101,
            pid: 7,
            float: true,
            silent: false,
            destination: None,
            destination_id: None,
            gaming: false,
            previous: None,
        };
        assert!(!source_matches(&m, &rule, 8));
        assert!(source_matches(&m, &rule, 7));
        rule.workspace_id = "stale".into();
        assert!(!source_matches(&m, &rule, 7));
        let ws = &mut m.workspaces_mut()[0];
        assert!(set_float(ws, 101, false).unwrap());
        assert!(!set_float(ws, 101, false).unwrap());
        assert_eq!(ws.layer, WorkspaceLayer::Tiling);
        assert_eq!(
            ws.focused_container()
                .unwrap()
                .focused_window()
                .unwrap()
                .hwnd,
            102
        );
        assert_eq!(ws.floating_windows()[0].hwnd, 101);
    }
    #[test]
    fn retire_only_empty_shell_owned_gaming_workspaces() {
        let mut m = monitor();
        m.workspaces_mut()[0].name = Some("Gaming".into());
        m.workspaces_mut()[0].tile = false;
        let id = m.workspaces()[0].workspace_id.clone();
        assert_eq!(gaming_target(&mut m), Some(1));
        assert_eq!(m.workspaces()[1].name.as_deref(), Some("Gaming (auto 1)"));
        assert_eq!(m.workspaces()[0].name.as_deref(), Some("Gaming"));
        assert!(!retire(&mut m, &id));
        m.workspaces_mut()[0].name = Some("Personal".into());
        let i = gaming_target(&mut m).unwrap();
        let id = m.workspaces()[i].workspace_id.clone();
        assert!(!retire(&mut m, "stale"));
        m.workspaces_mut()[i].add_float(Window::from(101isize));
        assert!(!retire(&mut m, &id));
        m.workspaces_mut()[i].take_float(0);
        assert!(retire(&mut m, &id));
        assert!(!retire(&mut m, &id));
        assert!(m.workspaces()[i].tile);
        assert_eq!(m.workspaces()[0].name.as_deref(), Some("Personal"));
    }
    #[test]
    fn acknowledged_layout_rejects_unrelated_and_nested_commands() {
        let cmd = serde_json::from_str::<SocketMessage>(
            r#"{"type":"PonieLayout","content":["v1",[{"type":"BorderWidth","content":4}],null]}"#,
        )
        .unwrap();
        assert!(!layout_setting(&cmd));
        assert!(!layout_setting(&SocketMessage::ToggleFloat));
        assert!(layout_setting(&SocketMessage::BorderWidth(4)));
    }
}
