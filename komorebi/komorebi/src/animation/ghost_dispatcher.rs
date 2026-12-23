//! The animation of one window by a ghost: a picture of the window is moved
//! and scaled in its place while the window itself, cloaked, is laid out at
//! its new size, and then shown again under the ghost as it dissolves.
//!
//! Windows of a workspace that is switched are slid with ghosts too, out of
//! and into the monitor. Their ghosts are cut off at the edge of the monitor
//! so that none of them is drawn on a monitor next to it.

use crate::AnimationStyle;
use crate::animation::ANIMATION_MANAGER;
use crate::animation::GHOST_MOVEMENT_ENABLED;
use crate::animation::RenderDispatcher;
use crate::animation::ghost;
use crate::animation::ghost::GhostWindow;
use crate::animation::lerp::Lerp;
use crate::animation::prefix::AnimationPrefix;
use crate::animation::prefix::new_animation_key;
use crate::animation::snapshot;
use crate::animation::snapshot::Snapshot;
use crate::animation::transition;
use crate::border_manager;
use crate::com::SetCloak;
use crate::core::Rect;
use crate::focus_manager;
use crate::stackbar_manager;
use crate::transparency_manager;
use crate::window::Window;
use crate::windows_api::WindowsApi;
use color_eyre::eyre;
use parking_lot::Mutex;
use std::sync::atomic::AtomicBool;
use std::sync::atomic::Ordering;
use std::thread;

/// What the window is made to do by its ghost
#[derive(Clone, Copy, Debug, PartialEq)]
enum Mode {
    /// Move to another place, and be shown there again when it has got ready
    Move,
    /// Slide out of the monitor and be hidden: the window is hidden as soon as
    /// its ghost is up, and not shown again. None of the ghost is drawn
    /// outside `clip`.
    SlideOut { clip: Rect },
    /// Slide into the monitor from where it is hidden, and be shown when it
    /// has got most of the way. None of the ghost is drawn outside `clip`.
    SlideIn { clip: Rect },
}

/// How far through a slide into a monitor the window is shown, and the ghost
/// starts to fade. It is later than for a move because the ghost has all of
/// the way in to go, and the window would be where it is seen to be only at
/// the end.
const SLIDE_IN_REVEAL_AT: f64 = 0.85;

pub(crate) struct GhostDispatcher {
    mode: Mode,
    hwnd: isize,
    start_rect: Rect,
    target_rect: Rect,
    top: bool,
    style: AnimationStyle,
    /// Some between successful pre_render and post_render/cleanup_on_cancel when
    /// ghost movement is active. None for the legacy code path.
    ghost: Mutex<Option<GhostWindow>>,
    /// Tracks whether the source has been cloaked so cleanup can uncloak idempotently.
    cloaked: AtomicBool,
    /// Last lerped logical rect actually applied; used by cleanup_on_cancel to
    /// snap the real window to the position the user was last seeing.
    last_animated_rect: Mutex<Rect>,
    /// Position observed before the last asynchronous horizontal move.
    slide_from: Mutex<Option<i32>>,
    /// Resizing the cloaked source to its target, which is done while the
    /// animation runs because it can take a while.
    resize: Mutex<Option<thread::JoinHandle<eyre::Result<()>>>>,
    /// Whether the source has been shown again, under the fading ghost
    revealed: AtomicBool,
    /// How far through the animation the source was shown again, which is
    /// when the ghost starts to fade
    revealed_at: Mutex<f64>,
    /// Whether the source is laid out once it has been shown, and not before: a
    /// window that renders through a swap chain is not laid out while it is hidden
    resize_after_reveal: AtomicBool,
}

impl GhostDispatcher {
    pub(crate) const PREFIX: AnimationPrefix = AnimationPrefix::Movement;

    pub(crate) fn new(
        hwnd: isize,
        start_rect: Rect,
        target_rect: Rect,
        top: bool,
        style: AnimationStyle,
    ) -> Self {
        Self::with_mode(Mode::Move, hwnd, start_rect, target_rect, top, style)
    }

    /// A window that slides from where it is to `target_rect`, which is out of
    /// the monitor, and is hidden
    pub(crate) fn slide_out(
        hwnd: isize,
        start_rect: Rect,
        target_rect: Rect,
        clip: Rect,
        style: AnimationStyle,
    ) -> Self {
        Self::with_mode(
            Mode::SlideOut { clip },
            hwnd,
            start_rect,
            target_rect,
            false,
            style,
        )
    }

    /// A window that is hidden, and slides from `start_rect`, which is out of
    /// the monitor, to `target_rect`, where it is shown
    pub(crate) fn slide_in(
        hwnd: isize,
        start_rect: Rect,
        target_rect: Rect,
        top: bool,
        clip: Rect,
        style: AnimationStyle,
    ) -> Self {
        Self::with_mode(
            Mode::SlideIn { clip },
            hwnd,
            start_rect,
            target_rect,
            top,
            style,
        )
    }

    fn with_mode(
        mode: Mode,
        hwnd: isize,
        start_rect: Rect,
        target_rect: Rect,
        top: bool,
        style: AnimationStyle,
    ) -> Self {
        let revealed_at = match mode {
            Mode::SlideIn { .. } => SLIDE_IN_REVEAL_AT,
            Mode::Move | Mode::SlideOut { .. } => ghost::REVEAL_AT,
        };

        Self {
            mode,
            hwnd,
            start_rect,
            target_rect,
            top,
            style,
            ghost: Mutex::new(None),
            cloaked: AtomicBool::new(false),
            last_animated_rect: Mutex::new(start_rect),
            slide_from: Mutex::new(None),
            resize: Mutex::new(None),
            revealed: AtomicBool::new(false),
            revealed_at: Mutex::new(revealed_at),
            resize_after_reveal: AtomicBool::new(false),
        }
    }

    /// What nothing of the ghost is to be drawn outside of
    fn clip(&self) -> Option<Rect> {
        match self.mode {
            Mode::Move => None,
            Mode::SlideOut { clip } | Mode::SlideIn { clip } => Some(clip),
        }
    }

    /// How far through the animation the window can be shown again
    fn reveal_at(&self) -> f64 {
        match self.mode {
            Mode::SlideIn { .. } => SLIDE_IN_REVEAL_AT,
            Mode::Move | Mode::SlideOut { .. } => ghost::REVEAL_AT,
        }
    }

    /// Whether the window is shown again before the animation is over, which
    /// the one that is hidden by it never is
    fn reveals(&self) -> bool {
        !matches!(self.mode, Mode::SlideOut { .. })
    }

    fn horizontal_slide(&self) -> bool {
        self.mode == Mode::Move
            && self.start_rect.top == self.target_rect.top
            && self.start_rect.right == self.target_rect.right
            && self.start_rect.bottom == self.target_rect.bottom
    }

    // Keep the real HWND focusable. Cloaking it can return focus to its
    // neighbour, and moving it on each tick ties the strip to each app's
    // message pump. Use the workspace's live DWM thumbnails instead.
    fn prepare_horizontal(&self, screen: Rect) -> eyre::Result<()> {
        let ghost = GhostWindow::live_content(self.hwnd, self.start_rect, screen)?;
        let parked = Rect {
            left: screen.left - self.start_rect.right - screen.right,
            ..self.start_rect
        };
        // The park can deliver LOCATIONCHANGE before slide_window returns.
        // Take over the border first, and undo the handoff on fallback.
        border_manager::set_ghosted(self.hwnd, true);
        if let Err(error) = WindowsApi::slide_window(self.hwnd, &parked) {
            border_manager::set_ghosted(self.hwnd, false);
            return Err(error);
        }
        *self.ghost.lock() = Some(ghost);
        // Don't start the strip while a slow window is still visible at
        // its old position. All three preparations run concurrently.
        let start = std::time::Instant::now();
        while start.elapsed() < std::time::Duration::from_millis(100)
            && WindowsApi::window_rect(self.hwnd).is_ok_and(|r| r.left != parked.left)
        {
            unsafe {
                let _ = windows::Win32::Graphics::Dwm::DwmFlush();
            }
        }
        Ok(())
    }

    fn land_horizontal(&self, rect: Rect) -> eyre::Result<()> {
        let result = WindowsApi::slide_window(self.hwnd, &rect);
        // ASYNC_WINDOW_POS may still be in the app's queue. Keep the
        // thumbnail up until the window is underneath it, even on reversal.
        let start = std::time::Instant::now();
        while result.is_ok() && start.elapsed() < std::time::Duration::from_millis(100) {
            unsafe {
                let _ = windows::Win32::Graphics::Dwm::DwmFlush();
            }
            match WindowsApi::window_rect(self.hwnd) {
                Ok(current) if current.left != rect.left => continue,
                _ => break,
            }
        }
        border_manager::set_ghosted(self.hwnd, false);
        self.dispose_ghost();
        result
    }

    fn pre_render_move(&self) {
        if self.horizontal_slide() {
            // Keep the live path for cross-monitor moves and disabled ghosts.
            if !self.top
                && self.use_ghost()
                && let [screen] = WindowsApi::monitor_rects().as_slice()
                && let Err(error) = self.prepare_horizontal(*screen)
            {
                tracing::warn!("horizontal slide using live window {}: {error}", self.hwnd);
            }
            return;
        }
        if self.use_ghost() {
            // The ghost is a snapshot of the window as it is now, which is
            // taken before anything is done to the window, and shown at the
            // LOGICAL rect (visible content area) the window is in. It does
            // not follow the window, so it shows the old frame for as long as
            // the window takes to lay itself out again, which is what the
            // animation is for.
            match GhostWindow::create(self.hwnd, self.start_rect, None) {
                Ok(ghost) => {
                    *self.ghost.lock() = Some(ghost);
                    border_manager::set_ghosted(self.hwnd, true);

                    // DwmSetWindowAttribute(DWMWA_CLOAK) is rejected with
                    // E_ACCESSDENIED for foreign HWNDs; the undocumented
                    // IApplicationView::SetCloak path used elsewhere does not
                    // have that restriction.
                    SetCloak(Window { hwnd: self.hwnd }.hwnd(), 1, 2);
                    self.cloaked.store(true, Ordering::SeqCst);

                    // The window is resized now rather than when the animation
                    // is over, so that it has the animation to paint at its new
                    // size in, while it cannot be seen.
                    self.start_resize();
                }
                Err(error) => {
                    tracing::warn!(
                        "ghost movement: failed to create ghost for hwnd {}: {error}; \
                         falling back to legacy path",
                        self.hwnd
                    );
                }
            }
        }
    }

    fn pre_render_slide_out(&self, clip: Rect) {
        if self.ghost.lock().is_some() {
            self.hide_exited();
            return;
        }
        if self.use_ghost()
            && WindowsApi::is_window_visible(self.hwnd)
            && !WindowsApi::is_window_cloaked(self.hwnd).unwrap_or_default()
        {
            // the picture is taken of the window as it is, and its ghost is up
            // before the window is hidden so that nothing flickers in between
            let start = std::time::Instant::now();
            let ghost = GhostWindow::live(self.hwnd, self.start_rect, clip).or_else(|error| {
                tracing::debug!("workspace exit using snapshot: {error}");
                let picture = Snapshot::capture(self.hwnd)?;
                // kept for when the window is back, which is not to be asked for a
                // picture of itself then, as it is hidden
                snapshot::remember(self.hwnd, &picture);

                GhostWindow::create_from(
                    self.with_border(picture),
                    self.hwnd,
                    self.start_rect,
                    Some(clip),
                    start,
                )
            });

            match ghost {
                Ok(ghost) => *self.ghost.lock() = Some(ghost),
                Err(error) => tracing::warn!(
                    "workspace transition: failed to create ghost for hwnd {}: {error}; \
                     hiding the window without it",
                    self.hwnd
                ),
            }
        }

        self.hide_exited();
    }

    fn pre_render_slide_in(&self, clip: Rect) {
        if self.ghost.lock().is_none() && self.use_ghost() {
            match GhostWindow::live(self.hwnd, self.start_rect, clip) {
                Ok(ghost) => *self.ghost.lock() = Some(ghost),
                Err(error) => tracing::debug!("workspace entry using snapshot: {error}"),
            }
        }
        if self.ghost.lock().is_some() {
            self.lay_out_entering_window();
            return;
        }
        // its border has been held since it was put on this animation
        if self.use_ghost()
            && let Some(picture) = self.picture_of_entering_window()
        {
            let start = std::time::Instant::now();

            match GhostWindow::create_from(
                self.with_border(picture),
                self.hwnd,
                self.start_rect,
                Some(clip),
                start,
            ) {
                Ok(ghost) => {
                    *self.ghost.lock() = Some(ghost);
                    self.lay_out_entering_window();
                    return;
                }
                Err(error) => tracing::warn!(
                    "workspace transition: failed to create ghost for hwnd {}: {error}; \
                     showing the window at once",
                    self.hwnd
                ),
            }
        }

        self.show_entered_at_once();
    }

    /// The picture with the border the window has drawn around it, as the
    /// border window cannot slide with it: it would be seen on the monitors
    /// beside this one.
    fn with_border(&self, picture: Snapshot) -> Snapshot {
        border_manager::border_look(self.hwnd)
            .and_then(|look| picture.with_border(&look).ok())
            .unwrap_or(picture)
    }

    /// What the ghost of a window that is coming in shows. The window is hidden, so
    /// it is not asked to render itself if there is a picture of it from when
    /// it left: asking a hidden Chromium or Electron window to has been seen to
    /// leave it with a stale render target. The windows of other apps that have no
    /// such picture can be asked, and a Chromium window that has none is just shown.
    fn picture_of_entering_window(&self) -> Option<Snapshot> {
        let size = (self.target_rect.right, self.target_rect.bottom);

        if let Some(picture) = snapshot::recall(self.hwnd, size) {
            return Some(picture);
        }

        if ghost::is_swap_chain_window(self.hwnd) {
            tracing::debug!(
                "workspace transition: no picture of hwnd {} from when it left, so it is shown at once",
                self.hwnd
            );
            return None;
        }

        Snapshot::capture(self.hwnd).ok()
    }

    /// Have the window that is coming in at the size it is to have, if it is not
    /// already: a window that is where it is to be is left as it is, as laying it
    /// out again is how Chromium and Electron windows are left with a stale
    /// render target. Those that do have to be laid out are not until they are
    /// shown.
    fn lay_out_entering_window(&self) {
        let is_there =
            WindowsApi::window_rect(self.hwnd).is_ok_and(|rect| rect == self.target_rect);

        if is_there {
            return;
        }

        if ghost::is_swap_chain_window(self.hwnd) {
            self.resize_after_reveal.store(true, Ordering::SeqCst);
        } else {
            self.start_resize();
        }
    }

    fn use_ghost(&self) -> bool {
        // DWM has no thumbnail to show of a window that is minimized or gone
        GHOST_MOVEMENT_ENABLED.load(Ordering::Relaxed)
            && WindowsApi::is_window(self.hwnd)
            && !WindowsApi::is_iconic(self.hwnd)
    }

    fn finalise_managers(&self) {
        if ANIMATION_MANAGER
            .lock()
            .count_in_progress(GhostDispatcher::PREFIX)
            == 0
        {
            if WindowsApi::foreground_window().unwrap_or_default() == self.hwnd {
                focus_manager::send_notification(self.hwnd)
            }

            stackbar_manager::STACKBAR_TEMPORARILY_DISABLED.store(false, Ordering::SeqCst);

            stackbar_manager::send_notification();
            transparency_manager::send_notification();
        }
    }

    fn uncloak(&self) {
        if self.cloaked.swap(false, Ordering::SeqCst) {
            SetCloak(Window { hwnd: self.hwnd }.hwnd(), 1, 0);
        }
    }

    /// Start resizing the cloaked source to its target rect, on a thread of
    /// its own: a window that is slow to take a new size would otherwise hold
    /// up the animation, and the ghost is on screen in its place meanwhile.
    fn start_resize(&self) {
        let hwnd = self.hwnd;
        let target = self.target_rect;
        let top = self.top;

        *self.resize.lock() = Some(thread::spawn(move || {
            let resized = WindowsApi::position_window(hwnd, &target, top, false);

            if resized.is_ok() {
                // A window that is hidden has no reason to lay itself out again
                // before it is shown, and Explorer takes its time over it when
                // it is: have it do it now, while the ghost is on screen.
                snapshot::paint_now(hwnd);

                // Windows that render through a swap chain are given a real
                // size change on the way (see `ghost::nudge_swap_chain_window`)
                // so that their compositor rebuilds its render target at the
                // final size. It takes as long as the window takes to answer
                // twice, which is why it is done here, while the window is
                // hidden, and not in the middle of the animation. It has to be
                // the last thing done to the size of the window before it is
                // shown: rendering the window leaves its compositor as stale as
                // it was, and the window then takes over a hundred
                // milliseconds to show anything.
                if ghost::is_swap_chain_window(hwnd) {
                    ghost::nudge_swap_chain_window(hwnd, &target, top);
                }
            }

            resized
        }));
    }

    /// Whether the resize started by `start_resize` is done, or never was
    fn resize_is_done(&self) -> bool {
        self.resize
            .lock()
            .as_ref()
            .is_none_or(thread::JoinHandle::is_finished)
    }

    /// Wait for the resize started by `start_resize` to be done
    fn finish_resize(&self) -> eyre::Result<()> {
        match self.resize.lock().take() {
            Some(resize) => resize
                .join()
                .unwrap_or_else(|_| Err(eyre::eyre!("the resize of hwnd {} panicked", self.hwnd))),
            None => Ok(()),
        }
    }

    /// Show the source again, at its target, under the ghost, which fades out
    /// over it from here on. By now it has had part of the animation to lay
    /// itself out at its new size, which is why this is not done at the end.
    fn reveal(&self, progress: f64) {
        if self.revealed.swap(true, Ordering::SeqCst) {
            return;
        }

        *self.revealed_at.lock() = progress.clamp(self.reveal_at(), 1.0);

        if let Err(error) = self.finish_resize() {
            // the window cannot be left hidden, and the next layout pass
            // puts it where it belongs
            tracing::warn!(
                "ghost movement: failed to resize hwnd {} to its target: {error}",
                self.hwnd
            );
        }

        self.show();
    }

    fn dispose_ghost(&self) {
        if let Some(ghost) = self.ghost.lock().take() {
            let _ = ghost.dispose();
        }
    }

    /// Show the window, which is to be seen from here on
    fn show(&self) {
        match self.mode {
            Mode::SlideIn { .. } => {
                // it was hidden by the workspace it is on, which is shown
                // again as it is, along with its border, which has been held
                // back because it cannot be cut off at the edge of the monitor
                // as the ghost is
                border_manager::set_held(self.hwnd, false);
                if transition::is_exiting(self.hwnd) {
                    return;
                }
                transition::finish_enter(self.hwnd);
                Window { hwnd: self.hwnd }.restore();
                border_manager::send_notification(Some(self.hwnd));

                // which is when it takes the focus it was asked to, if it was
                transition::focus_if_asked(self.hwnd);

                // and laid out, if it is not where it is to be, now that it is
                // shown and there is nothing to be left stale
                if self.resize_after_reveal.swap(false, Ordering::SeqCst) {
                    self.start_resize();
                }
            }
            Mode::Move | Mode::SlideOut { .. } => self.uncloak(),
        }
    }

    /// Hide the window that is slid out, as its ghost is in its place. It is
    /// left to the animation when the workspace is switched, so it is
    /// taken from there first, or hiding it would be left to the animation.
    fn hide_exited(&self) {
        // A cancelled slide may already have hidden the window. Only its
        // pending exit authorises hiding it, never a later slide back in.
        if transition::take_exit(self.hwnd) {
            border_manager::set_held(self.hwnd, false);
            Window { hwnd: self.hwnd }.hide();
        }
    }

    /// Show a window that is slid into the monitor at once, where it belongs.
    ///
    /// A window that is there already is only shown. One that renders through a
    /// swap chain is shown before it is laid out, and not after: laying one out
    /// while it is hidden is what leaves it blank or drawn off its place.
    fn show_entered_at_once(&self) {
        let is_there =
            WindowsApi::window_rect(self.hwnd).is_ok_and(|rect| rect == self.target_rect);

        if is_there {
            self.show();
            return;
        }

        if ghost::is_swap_chain_window(self.hwnd) {
            self.show();
            self.place_entered_window();
        } else {
            self.place_entered_window();
            self.show();
        }
    }

    fn place_entered_window(&self) {
        if let Err(error) =
            WindowsApi::position_window(self.hwnd, &self.target_rect, self.top, false)
        {
            tracing::warn!(
                "workspace transition: failed to place hwnd {}: {error}",
                self.hwnd
            );
        }
    }
}

impl RenderDispatcher for GhostDispatcher {
    fn horizontal_target(&self) -> Option<Rect> {
        (!self.top && self.horizontal_slide()).then_some(self.target_rect)
    }

    fn get_animation_key(&self) -> String {
        new_animation_key(GhostDispatcher::PREFIX, self.hwnd.to_string())
    }

    fn refresh_start(&mut self) -> bool {
        // Like niri's activate_workspace_with_anim_config, start a reversal at
        // the last displayed position, leaving the thumbnail on screen.
        let slide = ANIMATION_MANAGER
            .lock()
            .take_slide(&self.get_animation_key());
        if !matches!(self.mode, Mode::Move)
            && let Some((rect, ghost)) = slide
            && rect.left == self.start_rect.left
            && rect.right == self.start_rect.right
            && rect.bottom == self.start_rect.bottom
        {
            tracing::debug!(
                "workspace slide resumed at y={} for {}",
                rect.top,
                self.hwnd
            );
            self.start_rect = rect;
            *self.last_animated_rect.lock() = rect;
            *self.ghost.lock() = Some(ghost);
        }
        // The old ghost may have snapped back from its destination during cancellation.
        if matches!(self.mode, Mode::Move) {
            if !WindowsApi::is_window_visible(self.hwnd) || WindowsApi::is_iconic(self.hwnd) {
                return false;
            }
            if WindowsApi::is_window_cloaked(self.hwnd).unwrap_or_default() {
                // Uncloaking after a reversal can take another compositor
                // frame. Do not take a blank snapshot or lose the layout.
                if !crate::HIDDEN_HWNDS.lock().contains(&self.hwnd) {
                    self.place_entered_window();
                }
                return false;
            }
            if let Ok(rect) = WindowsApi::window_rect(self.hwnd) {
                self.start_rect = rect;
                *self.last_animated_rect.lock() = rect;
                return rect != self.target_rect;
            }
        }
        true
    }

    fn released(&self) {
        self.finalise_managers();
    }

    fn pre_render(&self) -> eyre::Result<()> {
        stackbar_manager::STACKBAR_TEMPORARILY_DISABLED.store(true, Ordering::SeqCst);
        stackbar_manager::send_notification();

        match self.mode {
            Mode::Move => self.pre_render_move(),
            Mode::SlideOut { clip } => self.pre_render_slide_out(clip),
            Mode::SlideIn { clip } => self.pre_render_slide_in(clip),
        }

        Ok(())
    }

    fn paces_with_compositor(&self) -> bool {
        self.horizontal_slide() || self.ghost.lock().is_some()
    }

    fn render(&self, progress: f64) -> eyre::Result<()> {
        let logical = self.start_rect.lerp(self.target_rect, progress, self.style);
        if self.horizontal_slide() {
            if let Some(ghost) = self.ghost.lock().as_ref() {
                ghost.update(logical, 255)?;
                border_manager::animate_to(self.hwnd, logical);
                *self.last_animated_rect.lock() = logical;
                return Ok(());
            }
            // As in live_resize, skip intermediate requests while the app
            // is catching up. Never queue old frames behind a busy browser.
            if progress >= 1.0 {
                return WindowsApi::slide_window(self.hwnd, &self.target_rect);
            }
            let shown = WindowsApi::window_rect(self.hwnd)?.left;
            let mut from = self.slide_from.lock();
            if shown == logical.left || *from == Some(shown) {
                return Ok(());
            }
            WindowsApi::slide_window(self.hwnd, &logical)?;
            *from = Some(shown);
            return Ok(());
        }
        *self.last_animated_rect.lock() = logical;

        let ghost_active = self.ghost.lock().is_some();
        if ghost_active {
            // A window that is slow to take its new size is not waited for: the
            // animation goes on with the ghost as it is, and the window is
            // shown when it is ready, or once the animation is over.
            if self.reveals()
                && progress >= self.reveal_at()
                && !self.revealed.load(Ordering::SeqCst)
                && self.resize_is_done()
            {
                self.reveal(progress);
            }

            let opacity = if self.revealed.load(Ordering::SeqCst) {
                ghost::ghost_opacity(progress, *self.revealed_at.lock())
            } else {
                255
            };

            if let Some(ghost) = self.ghost.lock().as_ref()
                && let Err(error) = ghost.update_clipped(logical, opacity, self.clip())
            {
                tracing::trace!("ghost update failed: {error}");
            }

            // the border of a window that slides in or out of the monitor is not
            // moved with it, as it cannot be cut off at the edge of the monitor
            if matches!(self.mode, Mode::Move) {
                border_manager::animate_to(self.hwnd, logical);
            }
        } else if matches!(self.mode, Mode::Move) {
            // Legacy path: animations always run on a separate thread, so we don't
            // gate on WINDOW_HANDLING_BEHAVIOUR here.
            WindowsApi::move_window(self.hwnd, &logical, false)?;
            WindowsApi::invalidate_rect(self.hwnd, None, false);
        }

        Ok(())
    }

    fn post_render(&self) -> eyre::Result<()> {
        if self.horizontal_slide() {
            if self.ghost.lock().is_some() {
                return self.land_horizontal(self.target_rect);
            }
            // render(1.0) sent the endpoint. Do not force a frame change.
            if self.top {
                WindowsApi::raise_window(self.hwnd)?;
            }
            return Ok(());
        }
        let Some(ghost) = self.ghost.lock().take() else {
            if !matches!(self.mode, Mode::Move) {
                // the window was hidden or shown at once, without a ghost
                return Ok(());
            }

            // Legacy path: the final reposition, then one DWM frame's wait so
            // the app's first post-move paint lands.
            let landed = WindowsApi::position_window(self.hwnd, &self.target_rect, self.top, false);
            self.uncloak();
            unsafe {
                let _ = windows::Win32::Graphics::Dwm::DwmFlush();
            }
            return landed;
        };

        // Normally done a good while ago, but not for a window that was slow to
        // take its new size, which is waited for now, with the ghost on screen
        // over it, and then faded out of the way a little more quickly than
        // it otherwise would be.
        if self.reveals() && !self.revealed.load(Ordering::SeqCst) {
            tracing::trace!("landing hwnd {}: revealing it", self.hwnd);
            self.reveal(1.0);
            tracing::trace!("landing hwnd {}: fading its ghost out", self.hwnd);
            ghost.fade_out(self.target_rect, self.clip());
        }

        // a window that was laid out after it was shown is done being by now, or is
        // waited for, so that nothing is left running when the animation is over
        if matches!(self.mode, Mode::SlideIn { .. }) {
            tracing::trace!("landing hwnd {}: waiting for its layout", self.hwnd);
            let _ = self.finish_resize();
        }

        tracing::trace!("landing hwnd {}: disposing of its ghost", self.hwnd);
        border_manager::set_ghosted(self.hwnd, false);
        let _ = ghost.dispose();

        Ok(())
    }

    fn cleanup_on_cancel(&self) {
        if self.horizontal_slide() {
            if self.ghost.lock().is_some() {
                let last = *self.last_animated_rect.lock();
                if let Err(error) = self.land_horizontal(last) {
                    tracing::warn!("could not land cancelled slide {}: {error}", self.hwnd);
                }
            }
            // The replacement reads the live rect in refresh_start.
            return;
        }
        if !self.revealed.load(Ordering::SeqCst)
            && match self.mode {
                Mode::SlideIn { .. } => transition::is_exiting(self.hwnd),
                Mode::SlideOut { .. } => transition::is_entering(self.hwnd),
                Mode::Move => false,
            }
            && let Some(ghost) = self.ghost.lock().take()
        {
            ANIMATION_MANAGER.lock().pass_slide(
                &self.get_animation_key(),
                *self.last_animated_rect.lock(),
                ghost,
            );
        }
        match self.mode {
            Mode::Move => {}
            Mode::SlideOut { .. } => {
                // all that was left to do is to hide the window
                self.hide_exited();
                self.dispose_ghost();
                return;
            }
            Mode::SlideIn { .. } => {
                let _ = self.finish_resize();

                if self.revealed.swap(true, Ordering::SeqCst) {
                    // it was shown, and is where it is
                } else if transition::is_exiting(self.hwnd) {
                    // on its way out again, which is the next to hide it, and
                    // showing it before that would be seen
                    border_manager::set_held(self.hwnd, false);
                } else {
                    self.show_entered_at_once();
                }

                self.dispose_ghost();
                return;
            }
        }

        // Snap the real window to wherever the ghost was last drawn so the next
        // dispatcher can capture an accurate start_rect. Then uncloak and tear
        // down the ghost.
        let _ = self.finish_resize();

        if WindowsApi::is_window(self.hwnd) {
            let target = *self.last_animated_rect.lock();

            if let Err(error) = WindowsApi::position_window(self.hwnd, &target, false, false) {
                tracing::warn!(
                    "ghost movement cancel: failed to snap hwnd {} to last rect: {error}",
                    self.hwnd
                );
            }

            self.revealed.store(true, Ordering::SeqCst);
            self.uncloak();
        }

        border_manager::set_ghosted(self.hwnd, false);
        self.dispose_ghost();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    #[ignore = "needs an interactive desktop"]
    fn reversing_a_slide_keeps_the_thumbnail_and_last_visible_position() {
        let hwnd = 0x7e57_2401;
        let clip = Rect {
            left: 0,
            top: 60,
            right: 3840,
            bottom: 2100,
        };
        let home = Rect {
            left: 28,
            top: 88,
            right: 100,
            bottom: 80,
        };
        let away = Rect {
            top: 88 - 2376,
            ..home
        };
        let midway = Rect { top: -500, ..home };
        let old = GhostDispatcher::slide_out(hwnd, home, away, clip, AnimationStyle::Linear);
        let mut next =
            GhostDispatcher::slide_in(hwnd, away, home, false, clip, AnimationStyle::Linear);
        let key = old.get_animation_key();
        let first = ANIMATION_MANAGER.lock().reserve(&key);
        assert!(ANIMATION_MANAGER.lock().start(&key, first));
        *old.last_animated_rect.lock() = midway;
        *old.ghost.lock() = Some(
            GhostWindow::create_from(
                Snapshot::solid(100, 80, 0),
                hwnd,
                midway,
                Some(clip),
                std::time::Instant::now(),
            )
            .unwrap(),
        );
        transition::expect_enter(hwnd, -2376, clip);
        let second = ANIMATION_MANAGER.lock().reserve(&key);
        old.cleanup_on_cancel();
        ANIMATION_MANAGER.lock().end(&key);
        assert!(ANIMATION_MANAGER.lock().start(&key, second));
        assert!(next.refresh_start());
        assert_eq!(next.start_rect, midway);
        assert!(next.ghost.lock().is_some());
        assert!(old.ghost.lock().is_none());
        assert!(ANIMATION_MANAGER.lock().take_slide(&key).is_none());
        next.dispose_ghost();
        transition::finish_enter(hwnd);
        ANIMATION_MANAGER.lock().end(&key);
    }

    #[test]
    fn only_horizontal_moves_of_an_unchanged_surface_use_the_slide_path() {
        let a = Rect {
            left: 28,
            top: 88,
            right: 2378,
            bottom: 2044,
        };
        let b = Rect { left: -470, ..a };
        let style = AnimationStyle::Linear;
        let live = |target| GhostDispatcher::new(0, a, target, false, style).horizontal_slide();
        assert!(live(b));
        assert!(!live(Rect { top: 89, ..b }));
        assert!(!live(Rect { right: 2377, ..b }));
        assert!(!live(Rect { bottom: 2043, ..b }));
        assert!(!GhostDispatcher::slide_out(0, a, b, a, style).horizontal_slide());
        assert!(!GhostDispatcher::slide_in(0, a, b, false, a, style).horizontal_slide());
    }
}
