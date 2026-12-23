use std::collections::HashMap;
use std::collections::VecDeque;
use std::sync::atomic::Ordering;

use color_eyre::eyre;
use color_eyre::eyre::OptionExt;
use color_eyre::eyre::bail;
use serde::Deserialize;
use serde::Serialize;

use crate::border_manager::BORDER_ENABLED;
use crate::border_manager::BORDER_OFFSET;
use crate::border_manager::BORDER_WIDTH;
use crate::core::Rect;

use crate::DEFAULT_CONTAINER_PADDING;
use crate::DEFAULT_WORKSPACE_PADDING;
use crate::DefaultLayout;
use crate::FloatingLayerBehaviour;
use crate::Layout;
use crate::OperationDirection;
use crate::Wallpaper;
use crate::WindowsApi;
use crate::container::Container;
use crate::ring::Ring;
use crate::workspace::Workspace;
use crate::workspace::WorkspaceGlobals;
use crate::workspace::WorkspaceLayer;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[cfg_attr(feature = "schemars", derive(schemars::JsonSchema))]
pub struct Monitor {
    pub id: isize,
    pub name: String,
    pub device: String,
    pub device_id: String,
    pub serial_number_id: Option<String>,
    pub size: Rect,
    pub work_area_size: Rect,
    pub work_area_offset: Option<Rect>,
    pub window_based_work_area_offset: Option<Rect>,
    pub window_based_work_area_offset_limit: isize,
    pub workspaces: Ring<Workspace>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub last_focused_workspace: Option<usize>,
    pub workspace_names: HashMap<usize, String>,
    pub container_padding: Option<i32>,
    pub workspace_padding: Option<i32>,
    pub wallpaper: Option<Wallpaper>,
    pub floating_layer_behaviour: Option<FloatingLayerBehaviour>,
}

impl_ring_elements!(Monitor, Workspace);

#[derive(Serialize)]
pub struct MonitorInformation {
    pub id: isize,
    pub name: String,
    pub device: String,
    pub device_id: String,
    pub serial_number_id: Option<String>,
    pub size: Rect,
}

impl From<&Monitor> for MonitorInformation {
    fn from(monitor: &Monitor) -> Self {
        Self {
            id: monitor.id,
            name: monitor.name.clone(),
            device: monitor.device.clone(),
            device_id: monitor.device_id.clone(),
            serial_number_id: monitor.serial_number_id.clone(),
            size: monitor.size,
        }
    }
}

pub fn new(
    id: isize,
    size: Rect,
    work_area_size: Rect,
    name: String,
    device: String,
    device_id: String,
    serial_number_id: Option<String>,
) -> Monitor {
    let mut workspaces = Ring::default();
    workspaces.elements_mut().push_back(Workspace::default());

    Monitor {
        id,
        name,
        device,
        device_id,
        serial_number_id,
        size,
        work_area_size,
        work_area_offset: None,
        window_based_work_area_offset: None,
        window_based_work_area_offset_limit: 1,
        workspaces,
        last_focused_workspace: None,
        workspace_names: HashMap::default(),
        container_padding: None,
        workspace_padding: None,
        wallpaper: None,
        floating_layer_behaviour: None,
    }
}

impl Monitor {
    pub fn new(
        id: isize,
        size: Rect,
        work_area_size: Rect,
        name: String,
        device: String,
        device_id: String,
        serial_number_id: Option<String>,
    ) -> Self {
        new(
            id,
            size,
            work_area_size,
            name,
            device,
            device_id,
            serial_number_id,
        )
    }

    pub fn placeholder() -> Self {
        Self {
            id: 0,
            name: "PLACEHOLDER".to_string(),
            device: "".to_string(),
            device_id: "".to_string(),
            serial_number_id: None,
            size: Default::default(),
            work_area_size: Default::default(),
            work_area_offset: None,
            window_based_work_area_offset: None,
            window_based_work_area_offset_limit: 0,
            workspaces: Default::default(),
            last_focused_workspace: None,
            workspace_names: Default::default(),
            container_padding: None,
            workspace_padding: None,
            wallpaper: None,
            floating_layer_behaviour: None,
        }
    }

    pub fn focused_workspace_name(&self) -> Option<String> {
        self.focused_workspace()
            .map(|w| w.name.clone())
            .unwrap_or(None)
    }

    pub fn focused_workspace_layout(&self) -> Option<Layout> {
        self.focused_workspace().and_then(|workspace| {
            if workspace.tile {
                Some(workspace.layout.clone())
            } else {
                None
            }
        })
    }

    pub fn load_focused_workspace(&mut self, mouse_follows_focus: bool) -> eyre::Result<()> {
        let focused_idx = self.focused_workspace_idx();
        let hmonitor = self.id;
        let monitor_wp = self.wallpaper.clone();
        for (i, workspace) in self.workspaces_mut().iter_mut().enumerate() {
            if i == focused_idx {
                workspace.restore(mouse_follows_focus, hmonitor, &monitor_wp)?;
            } else {
                workspace.hide(None);
            }
        }

        Ok(())
    }

    /// Updates the `globals` field of all workspaces
    pub fn update_workspaces_globals(&mut self, offset: Option<Rect>) {
        let container_padding = self
            .container_padding
            .or(Some(DEFAULT_CONTAINER_PADDING.load(Ordering::SeqCst)));
        let workspace_padding = self
            .workspace_padding
            .or(Some(DEFAULT_WORKSPACE_PADDING.load(Ordering::SeqCst)));
        let (border_width, border_offset) = {
            let border_enabled = BORDER_ENABLED.load(Ordering::SeqCst);
            if border_enabled {
                let border_width = BORDER_WIDTH.load(Ordering::SeqCst);
                let border_offset = BORDER_OFFSET.load(Ordering::SeqCst);
                (border_width, border_offset)
            } else {
                (0, 0)
            }
        };
        let work_area = self.work_area_size;
        let work_area_offset = self.work_area_offset.or(offset);
        let window_based_work_area_offset = self.window_based_work_area_offset;
        let window_based_work_area_offset_limit = self.window_based_work_area_offset_limit;
        let floating_layer_behaviour = self.floating_layer_behaviour;

        for workspace in self.workspaces_mut() {
            workspace.globals = WorkspaceGlobals {
                container_padding,
                workspace_padding,
                border_width,
                border_offset,
                work_area,
                work_area_offset,
                window_based_work_area_offset,
                window_based_work_area_offset_limit,
                floating_layer_behaviour,
            }
        }
    }

    /// Updates the `globals` field of workspace with index `workspace_idx`
    pub fn update_workspace_globals(&mut self, workspace_idx: usize, offset: Option<Rect>) {
        let container_padding = self
            .container_padding
            .or(Some(DEFAULT_CONTAINER_PADDING.load(Ordering::SeqCst)));
        let workspace_padding = self
            .workspace_padding
            .or(Some(DEFAULT_WORKSPACE_PADDING.load(Ordering::SeqCst)));
        let (border_width, border_offset) = {
            let border_enabled = BORDER_ENABLED.load(Ordering::SeqCst);
            if border_enabled {
                let border_width = BORDER_WIDTH.load(Ordering::SeqCst);
                let border_offset = BORDER_OFFSET.load(Ordering::SeqCst);
                (border_width, border_offset)
            } else {
                (0, 0)
            }
        };
        let work_area = self.work_area_size;
        let work_area_offset = self.work_area_offset.or(offset);
        let window_based_work_area_offset = self.window_based_work_area_offset;
        let window_based_work_area_offset_limit = self.window_based_work_area_offset_limit;
        let floating_layer_behaviour = self.floating_layer_behaviour;

        if let Some(workspace) = self.workspaces_mut().get_mut(workspace_idx) {
            workspace.globals = WorkspaceGlobals {
                container_padding,
                workspace_padding,
                border_width,
                border_offset,
                work_area,
                work_area_offset,
                window_based_work_area_offset,
                window_based_work_area_offset_limit,
                floating_layer_behaviour,
            }
        }
    }

    pub fn add_container(
        &mut self,
        container: Container,
        workspace_idx: Option<usize>,
    ) -> eyre::Result<()> {
        let workspace = if let Some(idx) = workspace_idx {
            self.workspaces_mut()
                .get_mut(idx)
                .ok_or_eyre(format!("there is no workspace at index {idx}"))?
        } else {
            self.focused_workspace_mut()
                .ok_or_eyre("there is no workspace")?
        };

        workspace.add_container_to_back(container);

        Ok(())
    }

    /// Adds a container to this `Monitor` using the move direction to calculate if the container
    /// should be added in front of all containers, in the back or in place of the focused
    /// container, moving the rest along. The move direction should be from the origin monitor
    /// towards the target monitor or from the origin workspace towards the target workspace.
    pub fn add_container_with_direction(
        &mut self,
        container: Container,
        workspace_idx: Option<usize>,
        direction: OperationDirection,
    ) -> eyre::Result<()> {
        let workspace = if let Some(idx) = workspace_idx {
            self.workspaces_mut()
                .get_mut(idx)
                .ok_or_eyre(format!("there is no workspace at index {idx}"))?
        } else {
            self.focused_workspace_mut()
                .ok_or_eyre("there is no workspace")?
        };

        match direction {
            OperationDirection::Left => {
                // insert the container into the workspace on the monitor at the back (or rightmost position)
                // if we are moving across a boundary to the left (back = right side of the target)
                match workspace.layout {
                    Layout::Default(layout) => match layout {
                        DefaultLayout::RightMainVerticalStack => {
                            workspace.add_container_to_front(container);
                        }
                        DefaultLayout::UltrawideVerticalStack
                            if workspace.containers().len() == 1 =>
                        {
                            workspace.insert_container_at_idx(0, container);
                        }
                        _ => {
                            workspace.add_container_to_back(container);
                        }
                    },
                    Layout::Custom(_) => {
                        workspace.add_container_to_back(container);
                    }
                }
            }
            OperationDirection::Right => {
                // insert the container into the workspace on the monitor at the front (or leftmost position)
                // if we are moving across a boundary to the right (front = left side of the target)
                match workspace.layout {
                    Layout::Default(layout) => {
                        let target_index = layout.leftmost_index(workspace.containers().len());

                        match layout {
                            DefaultLayout::RightMainVerticalStack
                            | DefaultLayout::UltrawideVerticalStack
                                if workspace.containers().len() == 1 =>
                            {
                                workspace.add_container_to_back(container);
                            }
                            _ => {
                                workspace.insert_container_at_idx(target_index, container);
                            }
                        }
                    }
                    Layout::Custom(_) => {
                        workspace.add_container_to_front(container);
                    }
                }
            }
            OperationDirection::Up | OperationDirection::Down => {
                // insert the container into the workspace on the monitor at the position
                // where the currently focused container on that workspace is
                workspace.insert_container_at_idx(workspace.focused_container_idx(), container);
            }
        };

        Ok(())
    }

    /// Reserved indices must remain addressable by number. Relative navigation
    /// traverses only named/pinned or occupied slots, then the dynamic tail.
    pub(crate) fn adjacent_visible(&self, index: usize, direction: crate::core::CycleDirection) -> Option<usize> {
        self.adjacent_after(index, direction, crate::desktop_rules::reserved())
    }

    fn adjacent_after(&self, mut index: usize, direction: crate::core::CycleDirection, reserved: usize) -> Option<usize> {
        let spaces = self.workspaces();
        loop {
            index = crate::window_manager::adjacent_workspace_idx(index, spaces.len(), direction)?;
            let ws = &spaces[index];
            if index >= reserved || !ws.is_empty() || Self::is_named(ws) {
                return Some(index);
            }
        }
    }

    fn is_named(ws: &Workspace) -> bool {
        ws.pinned || ws.has_custom_name()
    }

    // niri 8ed0da4 Monitor::clean_up_workspaces. The numeric names in the
    // Windows preset are position labels. Keep user names and active blanks.
    pub(crate) fn clean_up_workspaces(&mut self) {
        self.compact_after(crate::desktop_rules::reserved());
    }

    pub(crate) fn compact_after(&mut self, reserved: usize) {
        let mut active = self.focused_workspace_idx();
        let len = self.workspaces().len();
        if active >= len {
            return;
        }
        let named = Self::is_named;
        let last = self.workspaces().iter().rposition(|ws| !ws.is_empty() || named(ws));
        // If the active empty workspace already follows all used ones it
        // doubles as the spare. Visiting it must never produce another.
        let spare = if last.is_none_or(|i| active > i) { active } else { len - 1 };
        for idx in (0..len).rev() {
            let ws = &self.workspaces()[idx];
            if idx < reserved || ws.reserved || idx == active || idx == spare || named(ws) || !ws.is_empty() {
                continue;
            }
            self.workspaces_mut().remove(idx);
            if idx < active {
                active -= 1;
            }
            self.last_focused_workspace = self.last_focused_workspace
                .filter(|&prev| prev != idx)
                .map(|prev| prev - usize::from(prev > idx));
        }
        if len != self.workspaces().len() {
            self.workspaces.focus(active);
            self.reindex_names();
        }
    }

    pub(crate) fn reindex_names(&mut self) {
        self.workspace_names.clear();
        for (i, ws) in self.workspaces.elements_mut().iter_mut().enumerate() {
            if ws.name.is_some() && !ws.has_custom_name() {
                ws.name = Some((i + 1).to_string());
            }
            if let Some(name) = ws.name.clone() {
                self.workspace_names.insert(i, name);
            }
        }
    }

    pub fn remove_workspace_by_idx(&mut self, idx: usize) -> Option<Workspace> {
        if self.workspaces().get(idx)?.reserved || idx < crate::desktop_rules::reserved() {
            return None;
        }
        let active = self.focused_workspace_idx();
        let removed = self.workspaces_mut().remove(idx)?;
        self.workspaces.focus(active.saturating_sub(usize::from(idx <= active)));
        self.last_focused_workspace = self.last_focused_workspace
            .filter(|&prev| prev != idx)
            .map(|prev| prev - usize::from(prev > idx));
        self.reindex_names();
        Some(removed)
    }

    pub fn ensure_workspace_count(&mut self, ensure_count: usize) {
        if self.workspaces().len() < ensure_count {
            self.workspaces_mut()
                .resize_with(ensure_count, Workspace::default);
            crate::desktop_rules::sync(self);
        }
    }

    pub fn remove_workspaces(&mut self) -> VecDeque<Workspace> {
        std::mem::take(self.workspaces_mut())
    }

    /// Compare the ordered list while the WM holds its command lock. A
    /// compact + refill can leave both the count and the indices unchanged.
    pub(crate) fn matches_overview(&self, guard: &crate::core::OverviewGuard) -> bool {
        self.id == guard.monitor_id
            && self.workspaces().iter().map(|ws| &ws.workspace_id).eq(&guard.workspace_ids)
    }

    // Overview owns the foreground. Never infer the dragged window from focus.
    pub(crate) fn move_preview(&mut self, from: usize, to: usize, hwnd: isize) -> bool {
        if from == to || [from, to].iter().any(|&i| {
            self.workspaces().get(i).is_none_or(|ws| {
                ws.monocle_container.is_some() || ws.maximized_window.is_some()
            })
        }) {
            return false;
        }
        let source = &mut self.workspaces_mut()[from];
        if let Some(i) = source.floating_windows().iter().position(|w| w.hwnd == hwnd) {
            let Some(window) = source.take_float(i) else {
                return false;
            };
            self.workspaces_mut()[to].add_float(window);
        } else {
            let Some(i) = source.container_idx_for_window(hwnd) else {
                return false;
            };
            let current = &source.containers()[i];
            if current.focused_window().map(|w| w.hwnd) != Some(hwnd) {
                return false;
            }
            let container = if current.windows().len() == 1 {
                let focused = source.focused_container_idx();
                let Some(container) = source.remove_container_by_idx(i) else {
                    return false;
                };
                if i < source.latest_layout.len() {
                    source.latest_layout.remove(i);
                }
                source.focus_container(if focused >= i { focused.saturating_sub(1) } else { focused });
                container
            } else {
                let Some(window) = source.containers_mut()[i].remove_focused_window() else {
                    return false;
                };
                let mut single = Container::default();
                single.add_window(window);
                single
            };
            let target = &mut self.workspaces_mut()[to];
            target.layer = WorkspaceLayer::Tiling;
            target.add_container_to_back(container);
        }
        true
    }

    #[tracing::instrument(skip(self))]
    pub fn move_container_to_workspace(
        &mut self,
        target_workspace_idx: usize,
        follow: bool,
        direction: Option<OperationDirection>,
    ) -> eyre::Result<bool> {
        self.move_container_with_foreground(
            target_workspace_idx, follow, direction, WindowsApi::foreground_window,
        )
    }

    fn move_container_with_foreground(
        &mut self,
        target_workspace_idx: usize,
        follow: bool,
        direction: Option<OperationDirection>,
        foreground: impl FnOnce() -> eyre::Result<isize>,
    ) -> eyre::Result<bool> {
        let workspace = self
            .focused_workspace_mut()
            .ok_or_eyre("there is no workspace")?;

        if workspace.maximized_window.is_some() {
            bail!("cannot move native maximized window to another monitor or workspace");
        }

        let foreground_hwnd = foreground()?;
        let floating_window_index = workspace
            .floating_windows()
            .iter()
            .position(|w| w.hwnd == foreground_hwnd);

        if let Some(idx) = floating_window_index {
            if let Some(window) = workspace.take_float(idx) {
                let workspaces = self.workspaces_mut();
                #[allow(clippy::option_if_let_else)]
                let target_workspace = match workspaces.get_mut(target_workspace_idx) {
                    None => {
                        workspaces.resize_with(target_workspace_idx + 1, Workspace::default);
                        workspaces.get_mut(target_workspace_idx).unwrap()
                    }
                    Some(workspace) => workspace,
                };

                target_workspace.add_float(window);
            }
        } else if workspace.layer == WorkspaceLayer::Floating {
            // A transient popup must not send the column underneath it.
            return Ok(false);
        } else {
            let container = workspace
                .remove_focused_container()
                .ok_or_eyre("there is no container")?;

            let workspaces = self.workspaces_mut();

            #[allow(clippy::option_if_let_else)]
            let target_workspace = match workspaces.get_mut(target_workspace_idx) {
                None => {
                    workspaces.resize_with(target_workspace_idx + 1, Workspace::default);
                    workspaces.get_mut(target_workspace_idx).unwrap()
                }
                Some(workspace) => workspace,
            };

            if target_workspace.monocle_container.is_some() {
                for container in target_workspace.containers_mut() {
                    container.restore();
                }

                for window in target_workspace.floating_windows_mut() {
                    window.restore();
                }

                target_workspace.reintegrate_monocle_container()?;
            }

            target_workspace.layer = WorkspaceLayer::Tiling;

            if let Some(direction) = direction {
                self.add_container_with_direction(
                    container,
                    Some(target_workspace_idx),
                    direction,
                )?;
            } else {
                target_workspace.add_container_to_back(container);
            }
        }

        if follow {
            self.focus_workspace(target_workspace_idx)?;
        }

        Ok(true)
    }

    #[tracing::instrument(skip(self))]
    pub fn focus_workspace(&mut self, idx: usize) -> eyre::Result<()> {
        tracing::info!("focusing workspace");

        {
            let workspaces = self.workspaces_mut();

            if workspaces.get(idx).is_none() {
                workspaces.resize_with(idx + 1, Workspace::default);
            }
            self.last_focused_workspace = Some(self.workspaces.focused_idx());
            self.workspaces.focus(idx);
        }

        // Always set the latest known name when creating the workspace for the first time
        {
            let name = { self.workspace_names.get(&idx).cloned() };
            if name.is_some() {
                self.workspaces_mut()
                    .get_mut(idx)
                    .ok_or_eyre("there is no workspace")?
                    .name = name;
            }
        }
        crate::desktop_rules::sync(self);

        Ok(())
    }

    pub fn new_workspace_idx(&self) -> usize {
        self.workspaces().len()
    }

    pub fn update_focused_workspace(&mut self, offset: Option<Rect>) -> eyre::Result<()> {
        crate::desktop_rules::sync(self);
        let offset = if self.work_area_offset.is_some() {
            self.work_area_offset
        } else {
            offset
        };

        let focused_workspace_idx = self.focused_workspace_idx();
        self.update_workspace_globals(focused_workspace_idx, offset);
        self.focused_workspace_mut()
            .ok_or_eyre("there is no workspace")?
            .update()?;

        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sparse_navigation_preserves_numbers_and_the_spare() {
        use crate::core::CycleDirection::{Next, Previous};
        let mut m = Monitor::new(0, Rect::default(), Rect::default(), "Test".into(),
            "Test".into(), "Test".into(), None);
        m.ensure_workspace_count(10);
        m.workspaces_mut()[0].pinned = true;
        m.workspaces_mut()[8].pinned = true;
        m.workspaces_mut()[4].name = Some("5".into());
        assert_eq!(m.adjacent_after(0, Next, 9), Some(8));
        assert_eq!(m.adjacent_after(8, Previous, 9), Some(0));
        assert_eq!(m.adjacent_after(8, Next, 9), Some(9));
        assert_eq!(m.adjacent_after(9, Next, 9), None);
        assert_eq!(m.adjacent_after(0, Previous, 9), None);
        m.workspaces_mut()[4].floating_windows_mut().push_back(crate::window::Window::from(42isize));
        assert_eq!(m.adjacent_after(0, Next, 9), Some(4));
        assert_eq!(m.adjacent_after(8, Previous, 9), Some(4));
        m.workspaces_mut()[4].floating_windows_mut().clear();
        m.workspaces_mut()[2].containers_mut().push_back(Container::default());
        assert_eq!(m.adjacent_after(8, Previous, 9), Some(2));
        m.workspaces_mut()[2].containers_mut().clear();
        m.workspaces_mut()[3].name = Some("Gaming".into());
        assert_eq!(m.adjacent_after(0, Next, 9), Some(3));
        m.workspaces_mut()[3].name = None;
        m.compact_after(9);
        assert!(m.workspaces()[8].pinned);
        assert_eq!(m.adjacent_after(0, Next, 9), Some(8));
        assert_eq!(m.adjacent_after(0, Next, 0), Some(1));
    }

    #[test]
    fn compact_numbered_workspaces_preserves_active_windows_and_names() {
        let mut m = Monitor::new(0, Rect::default(), Rect::default(), "Test".into(),
            "Test".into(), "Test".into(), None);
        m.ensure_workspace_count(8);
        for i in 0..8 {
            m.workspaces_mut()[i].name = Some((i + 1).to_string());
        }
        m.workspaces_mut()[1].containers_mut().push_back(Container::default());
        m.workspaces_mut()[2].name = Some("Music".into());
        m.workspaces_mut()[4].floating_windows_mut().push_back(crate::window::Window::from(42isize));
        m.workspaces_mut()[4].fullscreen_owner = Some((42, 99));
        m.workspaces_mut()[5].monocle_container = Some(Container::default());
        m.workspaces_mut()[6].maximized_window = Some(crate::window::Window::from(43isize));
        m.workspaces.focus(4);
        m.last_focused_workspace = Some(1);
        m.clean_up_workspaces();
        assert_eq!(m.workspaces().len(), 6);
        assert_eq!(m.focused_workspace_idx(), 2);
        assert_eq!(m.last_focused_workspace, Some(0));
        assert_eq!(m.workspace_names[&1], "Music");
        assert_eq!(m.workspace_names[&2], "3");
        assert_eq!(m.workspaces()[2].fullscreen_owner, Some((42, 99)));
        assert_eq!(m.workspaces()[2].floating_windows()[0].hwnd, 42);
        assert!(m.workspaces()[5].is_empty());
        m.workspaces_mut()[2] = Workspace::default();
        m.clean_up_workspaces();
        assert_eq!(m.workspaces().len(), 6);
        m.workspaces.focus(3);
        m.clean_up_workspaces();
        assert_eq!(m.workspaces().len(), 5);
        assert_eq!(m.focused_workspace_idx(), 2);
        m.workspaces_mut().iter_mut().for_each(|ws| *ws = Workspace::default());
        m.clean_up_workspaces();
        assert_eq!((m.focused_workspace_idx(), m.workspaces().len()), (0, 1));
    }

    #[test]
    fn test_add_container() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        // Add container to the default workspace
        m.add_container(Container::default(), Some(0)).unwrap();

        // Should contain a container in the current focused workspace
        let workspace = m.focused_workspace_mut().unwrap();
        assert_eq!(workspace.containers().len(), 1);
    }

    #[test]
    fn test_remove_workspace_by_idx() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        let new_workspace_index = m.new_workspace_idx();
        assert_eq!(new_workspace_index, 1);

        // Create workspace 2
        m.focus_workspace(new_workspace_index).unwrap();

        // Should have 2 workspaces
        assert_eq!(m.workspaces().len(), 2);

        // Create workspace 3
        m.focus_workspace(new_workspace_index + 1).unwrap();

        // Should have 3 workspaces
        assert_eq!(m.workspaces().len(), 3);

        // Remove workspace 1
        m.remove_workspace_by_idx(1);

        // Should have only 2 workspaces
        assert_eq!(m.workspaces().len(), 2);
    }

    #[test]
    fn test_remove_workspaces() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        let new_workspace_index = m.new_workspace_idx();
        assert_eq!(new_workspace_index, 1);

        // Create workspace 2
        m.focus_workspace(new_workspace_index).unwrap();

        // Should have 2 workspaces
        assert_eq!(m.workspaces().len(), 2);

        // Create workspace 3
        m.focus_workspace(new_workspace_index + 1).unwrap();

        // Should have 3 workspaces
        assert_eq!(m.workspaces().len(), 3);

        // Remove all workspaces
        m.remove_workspaces();

        // All workspaces should be removed
        assert_eq!(m.workspaces().len(), 0);
    }

    #[test]
    fn test_remove_nonexistent_workspace() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        // Try to remove a workspace that doesn't exist
        let removed_workspace = m.remove_workspace_by_idx(1);

        // Should return None since there is no workspace at index 1
        assert!(removed_workspace.is_none());
    }

    #[test]
    fn test_focus_workspace() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        let new_workspace_index = m.new_workspace_idx();
        assert_eq!(new_workspace_index, 1);

        // Focus workspace 2
        m.focus_workspace(new_workspace_index).unwrap();

        // Should have 2 workspaces
        assert_eq!(m.workspaces().len(), 2);

        // Should be focused on workspace 2
        assert_eq!(m.focused_workspace_idx(), 1);
    }

    #[test]
    fn test_new_workspace_idx() {
        let m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        let new_workspace_index = m.new_workspace_idx();

        // Should be the last workspace index: 1
        assert_eq!(new_workspace_index, 1);
    }

    #[test]
    fn preview_moves_only_the_named_window() {
        use crate::window::Window;
        let mut m = Monitor::new(0, Rect::default(), Rect::default(), String::new(),
                                 String::new(), String::new(), None);
        m.ensure_workspace_count(2);
        for id in [10, 20] {
            let mut c = Container::default();
            c.add_window(Window::from(id));
            m.workspaces_mut()[0].add_container_to_back(c);
        }
        assert!(!m.move_preview(0, 1, 30));
        assert!(!m.move_preview(0, 2, 10));
        assert!(!m.move_preview(0, 0, 10));
        assert!(m.move_preview(0, 1, 10));
        assert!(!m.move_preview(0, 1, 10));
        assert!(m.workspaces()[0].contains_window(20));
        assert!(m.workspaces()[1].contains_window(10));
        assert_eq!(m.focused_workspace_idx(), 0);
        m.workspaces_mut()[1].floating_windows_mut().push_back(Window::from(33));
        assert!(m.move_preview(1, 0, 33));
        assert_eq!(m.workspaces()[0].floating_windows()[0].hwnd, 33);
        assert_eq!(m.workspaces()[1].layer, WorkspaceLayer::Tiling);
        assert!(m.move_preview(0, 1, 20));
        assert_eq!(m.workspaces()[0].layer, WorkspaceLayer::Floating);
        m.workspaces_mut()[1].add_float(Window::from(44));
        assert!(m.move_preview(1, 0, 44));
        assert_eq!(m.workspaces()[0].focused_floating_window().unwrap().hwnd, 44);
        assert_eq!(m.workspaces()[1].layer, WorkspaceLayer::Tiling);
    }

    #[test]
    fn test_move_container_to_workspace() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        let new_workspace_index = m.new_workspace_idx();
        assert_eq!(new_workspace_index, 1);

        {
            // Create workspace 1 and add 3 containers
            let workspace = m.focused_workspace_mut().unwrap();
            for _ in 0..3 {
                let container = Container::default();
                workspace.add_container_to_back(container);
            }

            // Should have 3 containers in workspace 1
            assert_eq!(m.focused_workspace().unwrap().containers().len(), 3);
        }

        // Create and focus workspace 2
        m.focus_workspace(new_workspace_index).unwrap();

        // Focus workspace 1
        m.focus_workspace(0).unwrap();

        // Move container to workspace 2
        m.move_container_with_foreground(1, true, None, || Ok(42)).unwrap();

        // Should be focused on workspace 2
        assert_eq!(m.focused_workspace_idx(), 1);

        // Workspace 2 should have 1 container now
        assert_eq!(m.focused_workspace().unwrap().containers().len(), 1);

        // Move to workspace 1
        m.focus_workspace(0).unwrap();

        // Workspace 1 should have 2 containers
        assert_eq!(m.focused_workspace().unwrap().containers().len(), 2);

        // Move a another container from workspace 1 to workspace 2 without following
        m.move_container_with_foreground(1, false, None, || Ok(42)).unwrap();

        // Should have 1 container
        assert_eq!(m.focused_workspace().unwrap().containers().len(), 1);

        // Should still be focused on workspace 1
        assert_eq!(m.focused_workspace_idx(), 0);

        // Switch to workspace 2
        m.focus_workspace(1).unwrap();

        // Workspace 2 should now have 2 containers
        assert_eq!(m.focused_workspace().unwrap().containers().len(), 2);
    }

    #[test]
    fn test_move_container_to_nonexistent_workspace() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        {
            // Create workspace 1 and add 3 containers
            let workspace = m.focused_workspace_mut().unwrap();
            for _ in 0..3 {
                let container = Container::default();
                workspace.add_container_to_back(container);
            }

            // Should have 3 containers in workspace 1
            assert_eq!(m.focused_workspace().unwrap().containers().len(), 3);
        }

        // Should only have 1 workspace
        assert_eq!(m.workspaces().len(), 1);

        // Try to move a container to a workspace that doesn't exist
        // A locked desktop may have no foreground window. Check the failure
        // path before supplying an explicit foreground for the synthetic ring.
        assert!(m.move_container_with_foreground(8, true, None, || {
            bail!("no foreground")
        }).is_err());
        assert_eq!(m.workspaces().len(), 1);
        assert_eq!(m.focused_workspace().unwrap().containers().len(), 3);
        m.move_container_with_foreground(8, true, None, || Ok(42)).unwrap();

        // Should have 9 workspaces now
        assert_eq!(m.workspaces().len(), 9);
        assert_eq!(m.workspaces().iter().map(|ws| &ws.workspace_id)
            .collect::<std::collections::HashSet<_>>().len(), 9);

        // Should be focused on workspace 8
        assert_eq!(m.focused_workspace_idx(), 8);

        // Should have 1 container in workspace 8
        assert_eq!(m.focused_workspace().unwrap().containers().len(), 1);
    }

    #[test]
    fn test_ensure_workspace_count_workspace_contains_two_workspaces() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        // Create and focus another workspace
        let new_workspace_index = m.new_workspace_idx();
        m.focus_workspace(new_workspace_index).unwrap();

        // Should have 2 workspaces now
        assert_eq!(m.workspaces().len(), 2, "Monitor should have 2 workspaces");

        // Ensure the monitor has at least 5 workspaces
        m.ensure_workspace_count(5);

        // Monitor should have 5 workspaces
        assert_eq!(m.workspaces().len(), 5, "Monitor should have 5 workspaces");
    }

    #[test]
    fn test_ensure_workspace_count_only_default_workspace() {
        let mut m = Monitor::new(
            0,
            Rect::default(),
            Rect::default(),
            "TestMonitor".to_string(),
            "TestDevice".to_string(),
            "TestDeviceID".to_string(),
            Some("TestMonitorID".to_string()),
        );

        // Ensure the monitor has at least 5 workspaces
        m.ensure_workspace_count(5);

        // Monitor should have 5 workspaces
        assert_eq!(m.workspaces().len(), 5, "Monitor should have 5 workspaces");

        // Try to call the ensure workspace count again to ensure it doesn't change
        m.ensure_workspace_count(3);
        assert_eq!(m.workspaces().len(), 5, "Monitor should have 5 workspaces");
    }
}
