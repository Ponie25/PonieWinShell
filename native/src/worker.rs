//! Serial background jobs. Created on first use, joined on shutdown.
use std::{sync::mpsc, thread};
type Job = Box<dyn FnOnce() + Send>;
#[derive(Default)]
pub struct Worker {
    tx: Option<mpsc::Sender<Job>>,
    thread: Option<thread::JoinHandle<()>>,
}
impl Worker {
    pub fn submit(&mut self, job: impl FnOnce() + Send + 'static) -> bool {
        if self.tx.is_none() {
            let (tx, rx) = mpsc::channel::<Job>();
            let Ok(join) = thread::Builder::new()
                .name("PonieShell IO".into())
                .spawn(move || {
                    for task in rx {
                        task()
                    }
                })
            else {
                return false;
            };
            self.tx = Some(tx);
            self.thread = Some(join);
        }
        if self.tx.as_ref().unwrap().send(Box::new(job)).is_err() {
            // The receiver is gone. Report this failure to the caller and let
            // the next command start a fresh worker. Never replay a WM action.
            self.tx.take();
            if let Some(handle) = self.thread.take() {
                let _ = handle.join();
            }
            return false;
        }
        true
    }
    #[cfg(any(test, feature = "ui-tests"))]
    pub fn disconnected() -> Self {
        let (tx, _) = mpsc::channel();
        Self {
            tx: Some(tx),
            thread: None,
        }
    }
}
impl Drop for Worker {
    fn drop(&mut self) {
        self.tx.take();
        if let Some(handle) = self.thread.take() {
            let _ = handle.join();
        }
    }
}

#[test]
fn disconnected_worker_rejects_once_then_recovers() {
    let mut worker = Worker::disconnected();
    assert!(!worker.submit(|| panic!("must not replay rejected work")));
    let (tx, rx) = mpsc::channel();
    assert!(worker.submit(move || tx.send(42).unwrap()));
    assert_eq!(rx.recv_timeout(std::time::Duration::from_secs(2)), Ok(42));
}

// Delayed rule actions have their own queue. A timer never occupies the
// worker used by workspace clicks, Overview or shutdown.
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};
use std::time::{Duration, Instant};

type Timer = (Instant, Box<dyn FnMut() -> Option<Duration> + Send>);
#[derive(Default)]
pub struct Timers {
    tx: Option<mpsc::Sender<Timer>>,
    stop: Arc<AtomicBool>,
    task: Option<thread::JoinHandle<()>>,
}
impl Timers {
    pub fn after(
        &mut self,
        delay: Duration,
        action: impl FnMut() -> Option<Duration> + Send + 'static,
    ) -> bool {
        if self.tx.is_none() {
            let (tx, rx) = mpsc::channel::<Timer>();
            let stop = self.stop.clone();
            let Ok(task) = thread::Builder::new()
                .name("PonieShell rules".into())
                .spawn(move || {
                    let mut pending: Vec<Timer> = vec![];
                    while !stop.load(Ordering::Acquire) {
                        let Some((i, &(when, _))) = pending.iter().enumerate().min_by_key(|(_, t)| t.0)
                        else {
                            let Ok(timer) = rx.recv() else { break };
                            pending.push(timer);
                            continue;
                        };
                        let remaining = when.saturating_duration_since(Instant::now());
                        if remaining.is_zero() {
                            let (_, mut action) = pending.swap_remove(i);
                            if let Some(delay) = action() {
                                pending.push((Instant::now() + delay, action));
                            }
                        } else {
                            match rx.recv_timeout(remaining) {
                                Ok(timer) => pending.push(timer),
                                Err(mpsc::RecvTimeoutError::Timeout) => (),
                                Err(mpsc::RecvTimeoutError::Disconnected) => break,
                            }
                        }
                    }
                })
            else {
                return false;
            };
            self.tx = Some(tx);
            self.task = Some(task);
        }
        if self
            .tx
            .as_ref()
            .unwrap()
            .send((Instant::now() + delay, Box::new(action)))
            .is_err()
        {
            self.tx.take();
            if let Some(task) = self.task.take() {
                let _ = task.join();
            }
            return false;
        }
        true
    }
}
impl Drop for Timers {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Release);
        self.tx.take();
        if let Some(task) = self.task.take() {
            let _ = task.join();
        }
    }
}

#[test]
fn simultaneous_delays_never_queue_behind_each_other_or_navigation() {
    let mut timers = Timers::default();
    let mut navigation = Worker::default();
    let (tx, rx) = mpsc::channel();
    for _ in 0..10 {
        let tx = tx.clone();
        assert!(timers.after(Duration::from_millis(400), move || {
            tx.send(1).unwrap();
            None
        }));
    }
    let now = Instant::now();
    let mut latency = vec![];
    let (click, observed) = mpsc::channel();
    for _ in 0..100 {
        let click = click.clone();
        let sent = Instant::now();
        assert!(navigation.submit(move || click.send(sent.elapsed()).unwrap()));
        latency.push(observed.recv_timeout(Duration::from_millis(350)).unwrap());
    }
    latency.sort_unstable();
    println!(
        "100 navigation jobs with 10 pending 400ms timers, queue p50 {:?}, p95 {:?}",
        latency[49], latency[94]
    );
    for _ in 0..10 {
        assert_eq!(rx.recv_timeout(Duration::from_secs(1)), Ok(1));
    }
    assert!(now.elapsed() < Duration::from_secs(2));
    let now = Instant::now();
    assert!(timers.after(Duration::from_secs(60), || panic!("cancelled on shutdown")));
    drop(timers);
    assert!(now.elapsed() < Duration::from_secs(1));
}
