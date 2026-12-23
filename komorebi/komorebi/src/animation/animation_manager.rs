use std::collections::HashMap;

use super::ghost::GhostWindow;
use super::prefix::AnimationPrefix;
use crate::core::Rect;

#[derive(Debug, Default)]
struct AnimationState {
    in_progress: bool,
    waiting: Option<u64>,
    // A focus event can repeat the layout while DWM is moving the columns.
    horizontal_target: Option<Rect>,
    // Kept only until the next owner claims this key or the key is removed.
    slide: Option<(Rect, GhostWindow)>,
}

#[derive(Debug)]
pub struct AnimationManager {
    animations: HashMap<String, AnimationState>,
    next_request: u64,
}

impl Default for AnimationManager {
    fn default() -> Self {
        Self::new()
    }
}

impl AnimationManager {
    pub fn new() -> Self {
        Self {
            animations: HashMap::new(),
            next_request: 0,
        }
    }

    pub fn is_cancelled(&self, key: &str) -> bool {
        self.animations
            .get(key)
            .is_some_and(|s| s.waiting.is_some())
    }

    pub fn in_progress(&self, key: &str) -> bool {
        self.animations.contains_key(key)
    }

    // Reserve in submission order, before spawning workers. A delayed worker must
    // never cancel a newer animation, even if the old entry has been removed.
    pub fn reserve(&mut self, key: &str) -> u64 {
        self.next_request = self.next_request.wrapping_add(1);
        let state = self.animations.entry(key.to_owned()).or_default();
        state.waiting = Some(self.next_request);
        state.horizontal_target = None;
        self.next_request
    }

    // Record the destination before spawning the worker. SystemForeground
    // often repeats the same request during DWM thumbnail registration.
    pub(super) fn reserve_horizontal(&mut self, key: &str, rect: Rect) -> Option<u64> {
        if self
            .animations
            .get(key)
            .is_some_and(|s| s.horizontal_target == Some(rect))
        {
            return None;
        }
        let request = self.reserve(key);
        self.animations.get_mut(key)?.horizontal_target = Some(rect);
        Some(request)
    }

    pub fn is_latest(&self, key: &str, request: u64) -> bool {
        self.animations
            .get(key)
            .is_some_and(|s| s.waiting == Some(request))
    }

    pub fn start(&mut self, key: &str, request: u64) -> bool {
        if let Some(state) = self.animations.get_mut(key)
            && !state.in_progress
            && state.waiting == Some(request)
        {
            state.waiting = None;
            state.in_progress = true;
            return true;
        }
        false
    }

    pub fn withdraw(&mut self, key: &str, request: u64) {
        if let Some(state) = self.animations.get_mut(key)
            && state.waiting == Some(request)
        {
            state.waiting = None;
            state.horizontal_target = None;
            if !state.in_progress {
                self.animations.remove(key);
            }
        }
    }

    pub fn end(&mut self, key: &str) {
        if let Some(state) = self.animations.get_mut(key) {
            state.in_progress = false;
            if state.waiting.is_none() {
                self.animations.remove(key);
            }
        }
    }

    pub(super) fn pass_slide(&mut self, key: &str, rect: Rect, ghost: GhostWindow) {
        if let Some(state) = self.animations.get_mut(key)
            && state.waiting.is_some()
        {
            state.slide = Some((rect, ghost));
        }
    }

    pub(super) fn take_slide(&mut self, key: &str) -> Option<(Rect, GhostWindow)> {
        self.animations.get_mut(key)?.slide.take()
    }

    pub fn count_in_progress(&self, animation_key_prefix: AnimationPrefix) -> usize {
        let prefix = animation_key_prefix.to_string();
        self.animations
            .iter()
            .filter(|(key, state)| state.in_progress && key.starts_with(&prefix))
            .count()
    }

    pub fn count(&self) -> usize {
        self.animations.len()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn repeated_focus_layout_does_not_restart_a_slide_or_block_reversal() {
        let mut manager = AnimationManager::new();
        let key = "move-1";
        let target = Rect::default();
        let reverse = Rect { left: 20, ..target };
        let first = manager.reserve_horizontal(key, target).unwrap();
        assert!(manager.reserve_horizontal(key, target).is_none());
        assert!(manager.start(key, first));
        assert!(manager.reserve_horizontal(key, target).is_none());
        assert!(!manager.is_cancelled(key));
        let next = manager.reserve_horizontal(key, reverse).unwrap();
        assert!(manager.is_cancelled(key));
        manager.end(key);
        assert!(manager.reserve_horizontal(key, reverse).is_none());
        assert!(manager.start(key, next));
        manager.end(key);
        assert_eq!(manager.count(), 0);
        assert!(manager.reserve_horizontal(key, reverse).is_some());
    }
}
