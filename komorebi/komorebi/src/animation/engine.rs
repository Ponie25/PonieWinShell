use color_eyre::eyre;

use serde::Deserialize;
use serde::Serialize;
use std::cell::RefCell;
use std::sync::atomic::Ordering;
use std::time::Duration;
use std::time::Instant;

use super::ANIMATION_DURATION_GLOBAL;
use super::ANIMATION_FPS;
use super::ANIMATION_MANAGER;
use super::RenderDispatcher;

static ANIMATION_CHANGED: parking_lot::Condvar = parking_lot::Condvar::new();

#[derive(Debug, Default, Clone, Copy, Serialize, Deserialize, PartialEq)]
#[cfg_attr(feature = "schemars", derive(schemars::JsonSchema))]
pub struct AnimationEngine;

impl AnimationEngine {
    pub fn wait_for_all_animations() {
        let max_duration = Duration::from_secs(20);
        let spent_duration = Instant::now();

        while ANIMATION_MANAGER.lock().count() > 0 {
            if spent_duration.elapsed() >= max_duration {
                break;
            }

            std::thread::sleep(Duration::from_millis(
                ANIMATION_DURATION_GLOBAL.load(Ordering::SeqCst),
            ));
        }
    }

    fn claim(key: &str, request: u64) -> bool {
        let deadline = Instant::now() + Duration::from_secs(5);
        let mut manager = ANIMATION_MANAGER.lock();
        while manager.is_latest(key, request) {
            if manager.start(key, request) {
                return true;
            }
            if ANIMATION_CHANGED
                .wait_until(&mut manager, deadline)
                .timed_out()
            {
                manager.withdraw(key, request);
                tracing::warn!("timed out waiting for {key} to finish");
                break;
            }
        }
        false
    }

    pub fn cancel(key: &str) -> bool {
        let request = ANIMATION_MANAGER.lock().reserve(key);
        ANIMATION_CHANGED.notify_all();
        if !Self::claim(key, request) {
            return false;
        }
        ANIMATION_MANAGER.lock().end(key);
        ANIMATION_CHANGED.notify_all();
        true
    }

    /// Animate with `render_dispatcher` for `duration`.
    ///
    /// Inside an [`AnimationBatch`] the animation is held back and started
    /// together with the other animations of the batch when it ends; outside
    /// one it starts straight away.
    pub fn animate(
        render_dispatcher: impl RenderDispatcher + Send + 'static,
        duration: Duration,
    ) -> eyre::Result<()> {
        let animation = Animation {
            dispatcher: Box::new(render_dispatcher),
            duration,
            owned_key: None,
        };

        let batched = BATCH.with(|batch| match batch.borrow_mut().as_mut() {
            Some(animations) => {
                animations.push(animation);
                None
            }
            None => Some(animation),
        });

        if let Some(animation) = batched {
            Self::run(vec![animation]);
        }

        Ok(())
    }

    /// Run animations together on one thread, one frame at a time.
    ///
    /// Every animation is prepared before the first frame is drawn, so that
    /// they all start from the same moment, and every frame of all of them is
    /// drawn before the compositor is asked to present it, so that they are
    /// seen to move together. Animating the windows of a layout one thread at
    /// a time lets each of them be a little ahead of or behind the others.
    #[allow(clippy::cast_precision_loss)]
    fn run(animations: Vec<Animation>) {
        let animations = {
            let mut manager = ANIMATION_MANAGER.lock();
            animations
                .into_iter()
                .filter_map(|animation| {
                    let key = animation.dispatcher.get_animation_key();
                    let request = match animation.dispatcher.horizontal_target() {
                        Some(rect) => manager.reserve_horizontal(&key, rect)?,
                        None => manager.reserve(&key),
                    };
                    Some((key, request, animation))
                })
                .collect::<Vec<_>>()
        };
        if animations.is_empty() {
            return;
        }
        ANIMATION_CHANGED.notify_all();
        std::thread::spawn(move || {
            // A scoped join here can pin every already-visible thumbnail if
            // one window stops answering PrintWindow. Preserve submission
            // order and a common first frame, but bound the whole barrier.
            let deadline = Instant::now() + LANDING_DEADLINE;
            let mut ready: Vec<_> = (0..animations.len()).map(|_| None).collect();
            // No buffering: either the batch takes ownership or the worker
            // gets its animation back, even at the deadline.
            let (tx, rx) = crossbeam_channel::bounded(0);
            for (index, (key, request, mut animation)) in animations.into_iter().enumerate() {
                let tx = tx.clone();
                std::thread::spawn(move || {
                    if !Self::claim(&key, request) {
                        return;
                    }
                    animation.owned_key = Some(key.clone());
                    if !animation.dispatcher.refresh_start() {
                        return;
                    }
                    if let Err(error) = animation.dispatcher.pre_render() {
                        tracing::warn!("animation {key} could not be prepared: {error}");
                        return;
                    }
                    if let Err(crossbeam_channel::SendError((_, key, animation))) =
                        tx.send((index, key, animation))
                    {
                        // Never replay an old movement after the batch finished.
                        // Keep the key until the source is restored or handed off.
                        if ANIMATION_MANAGER.lock().is_cancelled(&key) {
                            animation.dispatcher.cleanup_on_cancel();
                        } else {
                            Self::finish(vec![(key, animation)], false);
                        }
                    }
                });
            }
            drop(tx);
            loop {
                match rx.recv_deadline(deadline) {
                    Ok((index, key, animation)) => ready[index] = Some((key, animation)),
                    Err(crossbeam_channel::RecvTimeoutError::Disconnected) => break,
                    Err(crossbeam_channel::RecvTimeoutError::Timeout) => {
                        tracing::warn!(
                            "animation preparation timed out, continuing with ready windows"
                        );
                        break;
                    }
                }
            }
            drop(rx);
            let mut pending = ready.into_iter().flatten().collect::<Vec<_>>();

            let target_frame_time =
                Duration::from_secs_f64(1.0 / ANIMATION_FPS.load(Ordering::Relaxed).max(1) as f64);
            let animation_start = Instant::now();

            let mut stats = FrameStats::default();
            let mut previous_frame_start: Option<Instant> = None;

            while !pending.is_empty() {
                let frame_start = Instant::now();
                let elapsed = animation_start.elapsed().as_secs_f64();
                let interval = previous_frame_start.map(|previous| frame_start - previous);
                previous_frame_start = Some(frame_start);

                let mut finished = Vec::new();
                let mut remaining = Vec::with_capacity(pending.len());
                for (key, animation) in pending {
                    if ANIMATION_MANAGER.lock().is_cancelled(&key) {
                        // As with landing, snapping a cancelled HWND back can
                        // block. Only its replacement must wait for cleanup.
                        std::thread::spawn(move || {
                            animation.dispatcher.cleanup_on_cancel();
                            drop(animation);
                        });
                        continue;
                    }
                    let progress = elapsed / animation.duration.as_secs_f64();
                    if progress.is_nan() || progress >= 1.0 {
                        finished.push((key, animation));
                    } else {
                        animation.dispatcher.render(progress).ok();
                        remaining.push((key, animation));
                    }
                }
                pending = remaining;

                stats.add(frame_start.elapsed(), interval, target_frame_time);

                Self::finish(finished, pending.is_empty());

                // wait for the frame to be presented
                let paced = pending
                    .iter()
                    .any(|(_, animation)| animation.dispatcher.paces_with_compositor());
                if paced {
                    unsafe {
                        let _ = windows::Win32::Graphics::Dwm::DwmFlush();
                    }
                }

                // then for the rest of the time the frame is meant to take
                let frame_time_elapsed = frame_start.elapsed();
                let left = target_frame_time.saturating_sub(frame_time_elapsed);
                // A sub-millisecond sleep after a vblank can skip the next one on Windows.
                if !pending.is_empty() && (!paced || left >= Duration::from_millis(1)) {
                    std::thread::sleep(left);
                }
            }

            tracing::debug!("animations: {stats}");
        });
    }

    /// Land animations that have reached their end.
    ///
    /// Each lands on a thread of its own, drawing its last frame there too: landing one means
    /// calling into its window, which can be slow or never come back, and that is not to keep
    /// the others from landing. A batch that is not landed by `LANDING_DEADLINE` is left to the
    /// threads that have not come back, so that what comes after it is not kept waiting.
    fn finish(animations: Vec<(String, Animation)>, wait: bool) {
        if animations.is_empty() {
            return;
        }

        let (landed_tx, landed_rx) = std::sync::mpsc::channel();
        let count = animations.len();
        let keys: Vec<String> = animations.iter().map(|(key, _)| key.clone()).collect();

        for (key, animation) in animations {
            let landed_tx = landed_tx.clone();

            std::thread::spawn(move || {
                tracing::trace!("landing {key}: drawing the last frame");
                // limit progress to 1.0 if animation took longer, and process
                // the animation for 1.0 to set the target position
                animation.dispatcher.render(1.0).ok();

                tracing::trace!("landing {key}: finishing");
                if let Err(error) = animation.dispatcher.post_render() {
                    tracing::warn!("animation {key} could not be completed: {error}");
                }

                drop(animation);
                tracing::trace!("landing {key}: landed");
                let _ = landed_tx.send(key);
            });
        }

        // A slow last frame must not stall the next frame of a longer
        // animation in the same batch. Each worker owns its key until drop.
        if !wait {
            return;
        }
        drop(landed_tx);

        let deadline = Instant::now() + LANDING_DEADLINE;
        let mut landed = 0;
        let mut not_landed = keys;

        while landed < count {
            match landed_rx.recv_timeout(deadline.saturating_duration_since(Instant::now())) {
                Ok(key) => {
                    landed += 1;
                    not_landed.retain(|not_landed| *not_landed != key);
                }
                Err(_) => break,
            }
        }

        if landed < count {
            tracing::warn!(
                "{} of {count} animations did not land in {} ms; they are left to land on their own: {}",
                count - landed,
                LANDING_DEADLINE.as_millis(),
                not_landed.join(", ")
            );
        }
    }
}

/// Bound preparation, landing and thumbnail inactivity, not animation duration.
pub(super) const LANDING_DEADLINE: Duration = Duration::from_secs(2);

/// What the frames of a group of animations cost, to see whether they keep up
#[derive(Default)]
struct FrameStats {
    frames: u32,
    work: Duration,
    longest_work: Duration,
    intervals: u32,
    interval: Duration,
    longest_interval: Duration,
    late: u32,
    target: Duration,
}

impl FrameStats {
    /// `work` is what drawing the frame took, `interval` the time from the
    /// start of the frame before it
    fn add(&mut self, work: Duration, interval: Option<Duration>, target: Duration) {
        self.frames += 1;
        self.work += work;
        self.longest_work = self.longest_work.max(work);
        self.target = target;

        if let Some(interval) = interval {
            self.intervals += 1;
            self.interval += interval;
            self.longest_interval = self.longest_interval.max(interval);

            if interval > target + target / 2 {
                self.late += 1;
            }
        }
    }
}

impl std::fmt::Display for FrameStats {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let ms = |duration: Duration| duration.as_secs_f64() * 1000.0;
        let average = |total: Duration, count: u32| ms(total) / f64::from(count.max(1));

        write!(
            f,
            "{} frames, drawing took {:.2} ms on average and {:.2} ms at most, frames came \
             every {:.2} ms on average and {:.2} ms at most, {} of them more than half as \
             late again as the {:.0} ms they are meant to take",
            self.frames,
            average(self.work, self.frames),
            ms(self.longest_work),
            average(self.interval, self.intervals),
            ms(self.longest_interval),
            self.late,
            ms(self.target),
        )
    }
}

struct Animation {
    dispatcher: Box<dyn RenderDispatcher + Send>,
    duration: Duration,
    owned_key: Option<String>,
}

impl Drop for Animation {
    fn drop(&mut self) {
        if let Some(key) = self.owned_key.take() {
            ANIMATION_MANAGER.lock().end(&key);
            ANIMATION_CHANGED.notify_all();
            self.dispatcher.released();
        }
    }
}

thread_local! {
    static BATCH: RefCell<Option<Vec<Animation>>> = const { RefCell::new(None) };
}

/// Collects the animations started on this thread while it is alive, and
/// starts them together once it is dropped.
///
/// Batches nest; the animations are started when the outermost one ends.
pub struct AnimationBatch {
    outermost: bool,
}

impl AnimationBatch {
    pub fn begin() -> Self {
        let outermost = BATCH.with(|batch| {
            let mut batch = batch.borrow_mut();
            if batch.is_none() {
                *batch = Some(Vec::new());
                true
            } else {
                false
            }
        });

        Self { outermost }
    }
}

impl Drop for AnimationBatch {
    fn drop(&mut self) {
        if !self.outermost {
            return;
        }

        let animations = BATCH.with(|batch| batch.borrow_mut().take().unwrap_or_default());
        if !animations.is_empty() {
            AnimationEngine::run(animations);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use parking_lot::Mutex;
    use std::sync::Arc;

    struct Recorder {
        name: &'static str,
        events: Arc<Mutex<Vec<String>>>,
        block_pre: Option<crossbeam_channel::Receiver<()>>,
        block_cancel: Option<crossbeam_channel::Receiver<()>>,
    }

    impl RenderDispatcher for Recorder {
        fn get_animation_key(&self) -> String {
            format!("engine-test-{}", self.name)
        }

        fn pre_render(&self) -> eyre::Result<()> {
            self.events.lock().push(format!("pre {}", self.name));
            if let Some(blocked) = &self.block_pre {
                let _ = blocked.recv();
            }
            Ok(())
        }

        fn render(&self, _progress: f64) -> eyre::Result<()> {
            self.events.lock().push(format!("render {}", self.name));
            Ok(())
        }

        fn post_render(&self) -> eyre::Result<()> {
            self.events.lock().push(format!("post {}", self.name));
            Ok(())
        }

        fn cleanup_on_cancel(&self) {
            self.events.lock().push(format!("cancel {}", self.name));
            if let Some(blocked) = &self.block_cancel {
                let _ = blocked.recv();
            }
        }
    }

    fn recorder(name: &'static str, events: &Arc<Mutex<Vec<String>>>) -> Recorder {
        Recorder {
            name,
            events: events.clone(),
            block_pre: None,
            block_cancel: None,
        }
    }

    fn wait_for(events: &Arc<Mutex<Vec<String>>>, event: &str) {
        let start = Instant::now();
        while !events.lock().iter().any(|e| e == event) {
            assert!(
                start.elapsed() < Duration::from_secs(5),
                "timed out waiting for '{event}', saw {:?}",
                events.lock()
            );
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    #[test]
    fn stalled_preparation_does_not_hold_a_reversal_or_its_neighbours() {
        let events = Arc::new(Mutex::new(Vec::new()));
        let (resume, blocked) = crossbeam_channel::bounded(0);
        {
            let _batch = AnimationBatch::begin();
            let mut slow = recorder("slow-prep", &events);
            slow.block_pre = Some(blocked);
            AnimationEngine::animate(slow, Duration::ZERO).unwrap();
            AnimationEngine::animate(recorder("reverse", &events), Duration::from_secs(30))
                .unwrap();
            AnimationEngine::animate(recorder("neighbour", &events), Duration::ZERO).unwrap();
        }
        wait_for(&events, "pre slow-prep");
        wait_for(&events, "pre reverse");
        AnimationEngine::animate(recorder("reverse", &events), Duration::ZERO).unwrap();

        // The blocked window hasn't returned. Its siblings must be able to
        // release their keys and the replacement must get its last frame.
        wait_for(&events, "post reverse");
        wait_for(&events, "post neighbour");
        assert!(!events.lock().iter().any(|e| e == "post slow-prep"));
        resume.send(()).unwrap();
        wait_for(&events, "post slow-prep");
        let events = events.lock();
        for event in [
            "cancel reverse",
            "post reverse",
            "post neighbour",
            "post slow-prep",
        ] {
            assert_eq!(events.iter().filter(|e| *e == event).count(), 1, "{event}");
        }
    }

    #[test]
    fn stalled_cancellation_does_not_freeze_other_windows() {
        let events = Arc::new(Mutex::new(Vec::new()));
        let (resume, blocked) = crossbeam_channel::bounded(0);
        {
            let _batch = AnimationBatch::begin();
            let mut slow = recorder("slow-cancel", &events);
            slow.block_cancel = Some(blocked);
            AnimationEngine::animate(slow, Duration::from_secs(30)).unwrap();
            AnimationEngine::animate(recorder("peer", &events), Duration::from_secs(30)).unwrap();
        }
        wait_for(&events, "render peer");
        AnimationEngine::animate(recorder("slow-cancel", &events), Duration::ZERO).unwrap();
        wait_for(&events, "cancel slow-cancel");
        AnimationEngine::animate(recorder("peer", &events), Duration::ZERO).unwrap();
        wait_for(&events, "post peer");
        assert!(!events.lock().iter().any(|e| e == "post slow-cancel"));
        resume.send(()).unwrap();
        wait_for(&events, "post slow-cancel");
    }

    #[test]
    fn batched_animations_are_prepared_before_any_is_drawn() {
        let events = Arc::new(Mutex::new(Vec::new()));

        {
            let _batch = AnimationBatch::begin();
            AnimationEngine::animate(recorder("batch-a", &events), Duration::from_millis(80))
                .unwrap();
            AnimationEngine::animate(recorder("batch-b", &events), Duration::from_millis(80))
                .unwrap();

            // nothing starts until the batch ends
            std::thread::sleep(Duration::from_millis(50));
            assert!(events.lock().is_empty());
        }

        wait_for(&events, "post batch-a");
        wait_for(&events, "post batch-b");

        let events = events.lock();
        let first_render = events
            .iter()
            .position(|e| e.starts_with("render"))
            .expect("the animations were drawn");
        assert!(events[..first_render].contains(&"pre batch-a".to_string()));
        assert!(events[..first_render].contains(&"pre batch-b".to_string()));

        // both are drawn in every frame, not one after the other
        let first_a = events.iter().position(|e| e == "render batch-a").unwrap();
        let first_b = events.iter().position(|e| e == "render batch-b").unwrap();
        assert!(first_a.abs_diff(first_b) <= 1);

        // and both finish at their target
        assert_eq!(events.iter().filter(|e| *e == "post batch-a").count(), 1);
        assert_eq!(events.iter().filter(|e| *e == "post batch-b").count(), 1);
    }

    #[test]
    fn nested_batches_start_when_the_outermost_one_ends() {
        let events = Arc::new(Mutex::new(Vec::new()));

        {
            let _outer = AnimationBatch::begin();
            {
                let _inner = AnimationBatch::begin();
                AnimationEngine::animate(recorder("nested", &events), Duration::from_millis(20))
                    .unwrap();
            }

            std::thread::sleep(Duration::from_millis(50));
            assert!(events.lock().is_empty());
        }

        wait_for(&events, "post nested");
    }

    /// Lands never: its last frame does not come back
    struct Stuck(Recorder);

    impl RenderDispatcher for Stuck {
        fn get_animation_key(&self) -> String {
            self.0.get_animation_key()
        }

        fn pre_render(&self) -> eyre::Result<()> {
            self.0.pre_render()
        }

        fn render(&self, progress: f64) -> eyre::Result<()> {
            if progress >= 1.0 {
                std::thread::sleep(Duration::from_secs(3600));
            }
            Ok(())
        }

        fn post_render(&self) -> eyre::Result<()> {
            self.0.post_render()
        }

        fn cleanup_on_cancel(&self) {}
    }

    #[test]
    fn an_animation_that_does_not_come_back_does_not_keep_the_others_from_landing() {
        let events = Arc::new(Mutex::new(Vec::new()));

        {
            let _batch = AnimationBatch::begin();
            AnimationEngine::animate(Stuck(recorder("stuck", &events)), Duration::from_millis(20))
                .unwrap();
            AnimationEngine::animate(recorder("fine", &events), Duration::from_millis(20)).unwrap();
        }

        wait_for(&events, "post fine");
        assert!(!events.lock().iter().any(|e| e == "post stuck"));
    }

    #[test]
    fn an_early_stalled_landing_does_not_pause_the_next_frame() {
        let events = Arc::new(Mutex::new(Vec::new()));
        let start = Instant::now();
        {
            let _batch = AnimationBatch::begin();
            AnimationEngine::animate(Stuck(recorder("early", &events)), Duration::ZERO).unwrap();
            AnimationEngine::animate(recorder("later", &events), Duration::from_millis(60))
                .unwrap();
        }
        wait_for(&events, "post later");
        assert!(start.elapsed() < LANDING_DEADLINE);
    }

    #[test]
    fn animations_outside_a_batch_start_straight_away() {
        let events = Arc::new(Mutex::new(Vec::new()));

        AnimationEngine::animate(recorder("alone", &events), Duration::from_millis(20)).unwrap();

        wait_for(&events, "post alone");
    }

    #[test]
    fn an_animation_without_a_duration_still_ends() {
        let events = Arc::new(Mutex::new(Vec::new()));

        AnimationEngine::animate(recorder("instant", &events), Duration::ZERO).unwrap();

        wait_for(&events, "post instant");
    }

    #[test]
    fn only_the_last_request_can_replace_an_animation_during_cleanup() {
        let mut manager = super::super::animation_manager::AnimationManager::new();
        let owner = manager.reserve("tile");
        assert!(manager.start("tile", owner));
        let stale = manager.reserve("tile");
        let latest = manager.reserve("tile");
        assert!(manager.is_cancelled("tile"));
        assert!(!manager.start("tile", latest));
        manager.end("tile");
        assert!(!manager.start("tile", stale));
        assert!(manager.start("tile", latest));
        assert!(!manager.is_cancelled("tile"));
        manager.end("tile");
        assert_eq!(manager.count(), 0);
        let next = manager.reserve("tile");
        assert!(!manager.start("tile", stale));
        manager.withdraw("tile", next);
        assert_eq!(manager.count(), 0);
    }

    #[test]
    fn duplicate_keys_in_one_batch_only_prepare_the_last_request() {
        let events = Arc::new(Mutex::new(Vec::new()));
        {
            let _batch = AnimationBatch::begin();
            for _ in 0..12 {
                AnimationEngine::animate(recorder("same", &events), Duration::ZERO).unwrap();
            }
        }
        wait_for(&events, "post same");
        assert_eq!(events.lock().iter().filter(|e| *e == "pre same").count(), 1);
    }

    #[test]
    fn a_newer_animation_replaces_a_running_one_without_waiting_long() {
        let events = Arc::new(Mutex::new(Vec::new()));

        AnimationEngine::animate(recorder("replaced", &events), Duration::from_secs(30)).unwrap();
        wait_for(&events, "pre replaced");

        let replaced_at = Instant::now();
        AnimationEngine::animate(recorder("replaced", &events), Duration::from_millis(20)).unwrap();

        wait_for(&events, "cancel replaced");
        wait_for(&events, "post replaced");

        assert!(replaced_at.elapsed() < Duration::from_secs(2));

        let events = events.lock();
        let cancelled = events.iter().position(|e| e == "cancel replaced").unwrap();
        let posted = events.iter().position(|e| e == "post replaced").unwrap();
        assert!(cancelled < posted);
        assert_eq!(events.iter().filter(|e| *e == "pre replaced").count(), 2);
    }
}
