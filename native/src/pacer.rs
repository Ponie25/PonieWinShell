//! Per-surface UpdateRequest budget, config_bridge.py::_FramePacer.
use std::{collections::HashMap, time::Instant};

pub struct FramePacer {
    start: Instant,
    period: f64,
    due: HashMap<usize, f64>,
}
pub fn new_pacer() -> Box<FramePacer> {
    Box::new(FramePacer {
        start: Instant::now(),
        period: 0.,
        due: HashMap::new(),
    })
}
impl FramePacer {
    pub fn configure(&mut self, fps: i32) {
        let period = if fps > 0 { 1. / fps as f64 } else { 0. };
        if self.period != period {
            self.period = period;
            self.due.clear();
        }
    }
    pub fn forget(&mut self, id: usize) {
        self.due.remove(&id);
    }
    pub fn delay(&mut self, id: usize) -> i32 {
        self.delay_at(id, self.start.elapsed().as_secs_f64())
    }
    fn delay_at(&mut self, id: usize, now: f64) -> i32 {
        if self.period == 0. {
            return 0;
        }
        let due = self.due.entry(id).or_insert(now);
        let wait = ((*due - now) * 1000.).round_ties_even() as i32;
        if wait > 0 {
            return wait;
        }
        if now - *due >= self.period {
            *due = now
        }
        *due += self.period;
        0
    }
}

#[test]
fn independent_surfaces_fractional_deadlines_and_live_switch() {
    let mut p = new_pacer();
    for (fps, ms) in [(30, 33), (60, 17), (120, 8), (0, 0)] {
        p.configure(fps);
        assert_eq!(p.delay_at(1, 0.), 0);
        assert_eq!(p.delay_at(1, 0.), ms);
        assert_eq!(p.delay_at(2, 0.), 0);
        assert_eq!(p.delay_at(1, 1.), 0);
        assert_eq!(p.delay_at(1, 1.), ms);
        p.forget(1);
        assert_eq!(p.delay_at(1, 1.), 0);
    }
    p.configure(60);
    assert_eq!(p.delay_at(1, 0.), 0);
    assert_eq!(p.delay_at(1, 0.017), 0);
    assert_eq!(p.delay_at(1, 0.017), 16);
}
