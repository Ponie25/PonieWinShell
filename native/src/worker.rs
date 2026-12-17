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
