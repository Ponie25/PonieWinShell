//! A refused async resize is indistinguishable from a queued resize at
//! submission. Sample after motion, retry once and require two stable samples.
//! Each workspace owns its current check. A fresh layout drops all old
//! observations, including a pending retry, before touching the windows.

use crate::WINDOW_HANDLING_BEHAVIOUR;
use crate::animation::ANIMATION_MANAGER;
use crate::animation::prefix::{AnimationPrefix, new_animation_key};
use crate::core::{Rect, WindowHandlingBehaviour};
use crate::live_resize;
use crate::window::Window;
use crate::window_manager::WindowManager;
use crate::windows_api::WindowsApi;
use crate::workspace::Workspace;
use crossbeam_channel::{Sender, bounded};
use komorebi_scrolling::Visibility;
use parking_lot::Mutex;
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

const TOLERANCE: i32 = 16;
const INTERVAL: Duration = Duration::from_millis(150);
const MAX_SAMPLES: usize = 16;
static WAKE: OnceLock<Sender<()>> = OnceLock::new();

#[derive(Clone, Debug, PartialEq)]
struct Target {
    index: usize,
    id: String,
    hwnd: isize,
    rect: Rect,
    column: i32,
    retried: bool,
    previous: Option<i32>,
    needed: Option<i32>,
}

#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Check {
    targets: Vec<Target>,
    remaining: usize,
    next: Instant,
}

impl Check {
    fn capture(ws: &Workspace) -> Option<Self> {
        let space = ws.scrolling.as_ref()?;
        let targets: Vec<_> = space
            .layout()
            .into_iter()
            .enumerate()
            .filter_map(|(index, placement)| {
                let container = ws.containers().get(index)?;
                let rect = *ws.latest_layout.get(index)?;
                // Never turn a cropped sliver or a parked window into a
                // permanent minimum for an entire column.
                if placement.id != container.id
                    || placement.visibility != Visibility::Visible
                    || rect.right <= 0
                    || rect.bottom <= 0
                {
                    return None;
                }
                Some(Target {
                    index,
                    id: placement.id,
                    hwnd: container.focused_window()?.hwnd,
                    rect,
                    column: placement.rect.width,
                    retried: false,
                    previous: None,
                    needed: None,
                })
            })
            .collect();
        (!targets.is_empty()).then(|| Self {
            targets,
            remaining: MAX_SAMPLES,
            next: Instant::now() + INTERVAL,
        })
    }

    fn current(&self, ws: &Workspace) -> bool {
        ws.tile
            && ws.is_scrolling()
            && ws.maximized_window.is_none()
            && ws.monocle_container.is_none()
            && ws.fullscreen_owner.is_none()
            && self.targets.iter().all(|target| {
                ws.latest_layout.get(target.index) == Some(&target.rect)
                    && ws.containers().get(target.index).is_some_and(|container| {
                        container.id == target.id
                            && container.focused_window().map(|w| w.hwnd) == Some(target.hwnd)
                    })
            })
    }

    /// Return None while a measurement is outstanding. Apply all minima
    /// together so a strip with two slow applications is only laid out once.
    fn sample(
        &mut self,
        ws: &mut Workspace,
        immediate: bool,
        mut measure: impl FnMut(isize) -> Option<Rect>,
        mut retry: impl FnMut(isize, &Rect),
    ) -> Option<bool> {
        if !self.current(ws) {
            return Some(false);
        }
        let Some(space) = ws.scrolling.as_mut() else {
            return Some(false);
        };
        self.remaining = self.remaining.saturating_sub(1);
        self.next = Instant::now() + INTERVAL;
        let mut pending = false;
        for target in &mut self.targets {
            target.needed = None;
            let Some(actual) = measure(target.hwnd) else {
                target.previous = None;
                pending = true;
                continue;
            };
            let excess = actual.right - target.rect.right;
            if excess <= TOLERANCE {
                target.previous = None;
                continue;
            }
            if !immediate {
                if !target.retried {
                    target.retried = true;
                    retry(target.hwnd, &target.rect);
                    pending = true;
                    continue;
                }
                // A window still at its previous location may have a queued
                // move. It is safer to skip than to learn its old width.
                if actual.left.abs_diff(target.rect.left) > TOLERANCE as u32
                    || actual.top.abs_diff(target.rect.top) > TOLERANCE as u32
                {
                    target.previous = None;
                    pending = true;
                    continue;
                }
                let previous = target.previous.replace(actual.right);
                if previous.is_none_or(|w| w.abs_diff(actual.right) > 2) {
                    pending = true;
                    continue;
                }
            }
            target.needed = Some((target.column + excess).min(space.viewport().width));
        }
        if !immediate && pending && self.remaining != 0 {
            return None;
        }
        let mut changed = false;
        for target in &self.targets {
            if let Some(needed) = target.needed
                && needed > target.column
                && let Some((min, max)) = space.width_limits(&target.id)
                && min.is_none_or(|min| needed > min)
            {
                tracing::info!(
                    "scrolling: window {} needs a column of at least {needed}px",
                    target.hwnd
                );
                space.set_width_limits(&target.id, Some(needed), max);
                changed = true;
            }
        }
        Some(changed)
    }
}

fn measure(hwnd: isize) -> Option<Rect> {
    let window = Window { hwnd };
    if live_resize::is_dragging(hwnd)
        || live_resize::is_covered(hwnd)
        || crate::HIDDEN_HWNDS.lock().contains(&hwnd)
        || crate::border_manager::is_ghosted(hwnd)
        || crate::animation::transition::is_entering(hwnd)
        || crate::animation::transition::is_exiting(hwnd)
        || ANIMATION_MANAGER.lock().in_progress(&new_animation_key(
            AnimationPrefix::Movement,
            hwnd.to_string(),
        ))
        || window.is_miminized()
        || window.is_maximized()
        || !window.is_visible()
        || WindowsApi::is_window_cloaked(hwnd).unwrap_or(false)
    {
        return None;
    }
    WindowsApi::window_rect(hwnd).ok()
}

impl Workspace {
    pub(crate) fn check_scrolling_widths(&mut self) -> bool {
        if live_resize::is_pacing() {
            return false;
        }
        let Some(mut check) = Check::capture(self) else {
            return false;
        };
        if crate::animation::movement_duration_ms() == 0
            && !live_resize::is_stepping()
            && matches!(
                WINDOW_HANDLING_BEHAVIOUR.load(),
                WindowHandlingBehaviour::Sync
            )
        {
            return check
                .sample(self, true, measure, |_, _| {})
                .unwrap_or(false);
        }
        if let Some(wake) = WAKE.get() {
            self.width_check = Some(check);
            let _ = wake.try_send(());
        }
        false
    }

    fn poll_scrolling_widths(&mut self) -> bool {
        let Some(mut check) = self.width_check.take() else {
            return false;
        };
        if Instant::now() < check.next {
            self.width_check = Some(check);
            return true;
        }
        let result = check.sample(self, false, measure, |hwnd, rect| {
            if matches!(
                WINDOW_HANDLING_BEHAVIOUR.load(),
                WindowHandlingBehaviour::Async
            ) {
                let _ = WindowsApi::position_window(hwnd, rect, false, true);
            }
        });
        match result {
            None => {
                self.width_check = Some(check);
                true
            }
            Some(changed) => {
                if changed {
                    if let Err(error) = self.update_with_width_check(false) {
                        tracing::warn!("scrolling: could not apply column limits: {error}");
                    }
                    crate::border_manager::send_notification(None);
                    crate::stackbar_manager::send_notification();
                }
                false
            }
        }
    }
}

/// A single coalescing wakeup for all monitors. The worker sleeps without
/// the WM lock and never receives a snapshot that can outlive a new layout.
pub(crate) fn listen(wm: Arc<Mutex<WindowManager>>) {
    let (tx, rx) = bounded(1);
    if WAKE.set(tx).is_err() {
        return;
    }
    std::thread::spawn(move || {
        while rx.recv().is_ok() {
            loop {
                std::thread::sleep(INTERVAL);
                let mut wm = wm.lock();
                if wm.is_paused {
                    break;
                }
                let mut pending = false;
                for monitor in wm.monitors_mut() {
                    if let Some(ws) = monitor.focused_workspace_mut() {
                        pending |= ws.poll_scrolling_widths();
                    }
                }
                if !pending {
                    break;
                }
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::container::Container;
    use crate::core::{DefaultLayout, Layout};

    const AREA: Rect = Rect {
        left: 16,
        top: 0,
        right: 1200,
        bottom: 800,
    };

    fn scene(count: usize) -> (Workspace, Check) {
        let mut ws = Workspace {
            layout: Layout::Default(DefaultLayout::Scrolling),
            ..Default::default()
        };
        ws.set_scrolling_columns(3);
        for i in 0..count {
            let mut c = Container::default();
            c.add_window(Window {
                hwnd: 90001 + i as isize,
            });
            ws.insert_container_at_idx(i, c);
        }
        ws.focus_container(0);
        ws.latest_layout = ws
            .layout_scrolling(&AREA, 12)
            .iter()
            .map(|p| p.rect)
            .collect();
        let check = Check::capture(&ws).unwrap();
        (ws, check)
    }

    #[test]
    fn a_transient_refusal_is_retried_once_and_never_becomes_a_minimum() {
        let (mut ws, mut check) = scene(1);
        let rect = ws.latest_layout[0];
        let mut retries = 0;
        for (width, answer) in [(950, None), (376, Some(false))] {
            assert_eq!(
                check.sample(
                    &mut ws,
                    false,
                    |_| Some(Rect {
                        right: width,
                        ..rect
                    }),
                    |_, _| retries += 1,
                ),
                answer
            );
        }
        assert_eq!(retries, 1);
        assert_eq!(ws.layout_scrolling(&AREA, 12)[0].rect.right, 376);
    }

    #[test]
    fn stable_minimum_includes_chrome_and_pushes_neighbours_once() {
        let (mut ws, mut check) = scene(2);
        let layout = ws.latest_layout.clone();
        let mut retries = 0;
        for (width, answer) in [(950, None), (910, None), (920, None), (920, Some(true))] {
            let mut first = layout[0];
            first.right = width;
            assert_eq!(
                check.sample(
                    &mut ws,
                    false,
                    |hwnd| Some(if hwnd == 90001 { first } else { layout[1] }),
                    |_, _| retries += 1,
                ),
                answer
            );
        }
        assert_eq!(retries, 1);
        let after = ws.layout_scrolling(&AREA, 12);
        assert_eq!(after[0].rect.right, 920);
        assert_eq!(after[1].rect.left - after[0].rect.left, 944);
    }

    #[test]
    fn stale_container_tab_and_hidden_workspaces_discard_the_observation() {
        for mode in 0..4 {
            let (mut ws, mut check) = scene(2);
            match mode {
                0 => ws.containers_mut().swap(0, 1),
                1 => ws.containers_mut()[0].windows_mut()[0].hwnd = 90003,
                2 => ws.tile = false,
                _ => ws.latest_layout[0].left += 1,
            }
            assert_eq!(
                check.sample(&mut ws, false, |_| panic!(), |_, _| panic!()),
                Some(false)
            );
        }
    }

    #[test]
    fn no_measurement_of_parked_tiles_and_no_endless_retry_on_a_slow_app() {
        let (mut ws, mut check) = scene(4);
        assert_eq!(check.targets.len(), 3);
        let mut retries = 0;
        let stale = Rect {
            left: -1000,
            right: 950,
            ..AREA
        };
        for attempt in 1..=MAX_SAMPLES {
            let result = check.sample(
                &mut ws,
                false,
                |hwnd| (hwnd == 90001).then_some(stale),
                |_, _| retries += 1,
            );
            assert_eq!(result, (attempt == MAX_SAMPLES).then_some(false));
        }
        assert_eq!(retries, 1);
    }
}
