//! UserNotificationListener, preserving backend/notifications.py snapshot semantics.
use crate::{win, worker::Worker};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QString, QVariant};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    pin::Pin,
    sync::{LazyLock, Mutex},
};
use windows::{
    core::{Result, HSTRING},
    Foundation::TypedEventHandler,
    UI::Notifications::{
        Management::{
            UserNotificationListener as Listener, UserNotificationListenerAccessStatus as Access,
        },
        NotificationKinds, UserNotification, UserNotificationChangedEventArgs,
    },
};

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
    }
    extern "Rust" {
        fn sender_path(key: &QString) -> QString;
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(QVariant, items)]
        #[qproperty(bool, polling)]
        #[qproperty(bool, available)]
        type Notifications = super::NotificationRust;
        #[qsignal]
        fn changed(self: Pin<&mut Notifications>);
        #[qsignal]
        fn arrived(self: Pin<&mut Notifications>, item: QVariant);
        #[qinvokable]
        fn start(self: Pin<&mut Notifications>);
        #[qinvokable]
        fn stop(self: Pin<&mut Notifications>);
        #[qinvokable]
        fn refresh(self: Pin<&mut Notifications>);
        #[qinvokable]
        fn watch(self: Pin<&mut Notifications>, enabled: bool);
        #[qinvokable]
        fn dismiss(self: Pin<&mut Notifications>, key: u32);
    }
    impl cxx_qt::Threading for Notifications {}
}
type Paths = HashMap<String, String>;
static SENDERS: LazyLock<Mutex<Paths>> = LazyLock::new(Default::default);
fn sender_path(key: &QString) -> QString {
    SENDERS
        .lock()
        .unwrap()
        .get(&key.to_string())
        .map(|id| QString::from(format!(r"shell:AppsFolder\{id}")))
        .unwrap_or_default()
}
fn map(v: &Value) -> QVariant {
    crate::config::ffi::mapFromJson(&QString::from(v.to_string()))
}
fn row(toast: &UserNotification, senders: &mut Paths) -> Result<Value> {
    let app = toast.AppInfo()?;
    let binding = toast
        .Notification()?
        .Visual()?
        .GetBinding(&HSTRING::from("ToastGeneric"))?;
    let mut text = binding
        .GetTextElements()?
        .into_iter()
        .map(|el| el.Text().map(|v| v.to_string()))
        .collect::<Result<Vec<_>>>()?
        .into_iter();
    let id = app.AppUserModelId().unwrap_or_default().to_string();
    let url = if id.is_empty() {
        String::new()
    } else {
        let key = win::hex(&Sha256::digest(id.as_bytes()));
        senders.insert(key.clone(), id);
        format!("image://winicon/sender/{key}")
    };
    Ok(
        json!({"id":toast.Id()?,"appIcon":url,"appName":app.DisplayInfo()?.DisplayName()?.to_string(),
 "summary":text.next().unwrap_or_default(),"body":text.collect::<Vec<_>>().join("\n"),
 "created":(toast.CreationTime()?.UniversalTime-116444736000000000) as f64/10000.}),
    )
}
fn arrivals(previous: Option<&[Value]>, current: &[Value], baseline: bool) -> Vec<Value> {
    let Some(before) = previous.filter(|_| !baseline) else {
        return vec![];
    };
    current
        .iter()
        .filter_map(|v| {
            let old = before.iter().find(|x| x["id"] == v["id"]);
            if old == Some(v) {
                return None;
            }
            let mut item = v.clone();
            if old.is_some() {
                item["replaced"] = json!(true)
            }
            Some(item)
        })
        .collect()
}
#[derive(Default)]
pub struct NotificationRust {
    items: QVariant,
    polling: bool,
    available: bool,
    listener: Option<Listener>,
    token: Option<i64>,
    rows: Option<Vec<Value>>,
    watching: bool,
    ready: bool,
    again: bool,
    cancel: Option<Box<dyn FnOnce()>>,
    worker: Worker,
}
impl NotificationRust {
    fn detach(&mut self) {
        if let Some(cancel) = self.cancel.take() {
            cancel()
        }
        if let (Some(l), Some(t)) = (self.listener.take(), self.token.take()) {
            let _ = l.RemoveNotificationChanged(t);
        }
    }
}
impl Drop for NotificationRust {
    fn drop(&mut self) {
        self.detach()
    }
}
impl ffi::Notifications {
    fn start(mut self: Pin<&mut Self>) {
        self.as_mut().reset();
        let Ok(l) = Listener::Current() else { return };
        let Ok(op) = l.RequestAccessAsync() else {
            return;
        };
        let thread = self.qt_thread();
        let mut s = self.rust_mut();
        s.listener = Some(l);
        let cancel = op.clone();
        s.cancel = Some(Box::new(move || {
            let _ = cancel.Cancel();
        }));
        s.worker.submit(move || {
            let _apt = win::Apartment::mta();
            let allowed = op.join().is_ok_and(|v| v == Access::Allowed);
            let _ = thread.queue(move |mut this| {
                let Some(listener) = this.listener.clone() else {
                    return;
                };
                this.as_mut().rust_mut().cancel = None;
                if !allowed {
                    return this.reset();
                }
                let target = this.qt_thread();
                let callback = TypedEventHandler::<Listener, UserNotificationChangedEventArgs>::new(
                    move |_, _| {
                        let _ = target.queue(|n| {
                            if n.watching {
                                n.refresh()
                            }
                        });
                        Ok(())
                    },
                );
                this.as_mut().rust_mut().token = listener.NotificationChanged(&callback).ok();
                this.as_mut().rust_mut().again = false;
                this.refresh();
            });
        });
    }
    fn stop(mut self: Pin<&mut Self>) {
        self.as_mut().watch(false);
        self.rust_mut().detach()
    }
    fn reset(mut self: Pin<&mut Self>) {
        self.as_mut().set_available(false);
        self.as_mut().rust_mut().rows = None;
        self.as_mut().set_items(map(&json!([])));
        self.as_mut().set_polling(false);
        self.changed();
    }
    fn watch(mut self: Pin<&mut Self>, enabled: bool) {
        let poll = enabled && self.token.is_none() && self.rows.is_some();
        {
            let mut s = self.as_mut().rust_mut();
            s.watching = enabled;
            if !enabled {
                s.ready = false;
                s.again = false
            }
        }
        self.set_polling(poll)
    }
    fn dismiss(mut self: Pin<&mut Self>, key: u32) {
        if self
            .rows
            .as_ref()
            .is_some_and(|r| r.iter().any(|v| v["id"] == key))
        {
            if let Some(l) = &self.listener {
                let _ = l.RemoveNotification(key);
            }
            self.as_mut().refresh()
        }
    }
    fn refresh(mut self: Pin<&mut Self>) {
        if self.cancel.is_some() {
            self.rust_mut().again = true;
            return;
        }
        let Some(l) = self.listener.clone() else {
            return;
        };
        if !l.GetAccessStatus().is_ok_and(|a| a == Access::Allowed) {
            return self.reset();
        }
        let Ok(op) = l.GetNotificationsAsync(NotificationKinds::Toast) else {
            return self.reset();
        };
        let cancel = op.clone();
        self.as_mut().rust_mut().cancel = Some(Box::new(move || {
            let _ = cancel.Cancel();
        }));
        let thread = self.qt_thread();
        self.rust_mut().worker.submit(move || {
            let _apt = win::Apartment::mta();
            let result = op.join().map(|list| {
                let mut paths = Paths::new();
                let mut rows = list
                    .into_iter()
                    .filter_map(|t| row(&t, &mut paths).ok())
                    .collect::<Vec<_>>();
                rows.sort_by(|a, b| {
                    a["created"]
                        .as_f64()
                        .partial_cmp(&b["created"].as_f64())
                        .unwrap_or(std::cmp::Ordering::Equal)
                });
                (rows, paths)
            });
            let _ = thread.queue(move |mut s| {
                if s.listener.is_none() {
                    return;
                }
                s.as_mut().rust_mut().cancel = None;
                // An empty snapshot is valid. A failed read must leave Win+N
                // with Explorer until the listener can read history again.
                s.as_mut().set_available(result.is_ok());
                if let Ok((rows, paths)) = result {
                    *SENDERS.lock().unwrap() = paths;
                    let watching = s.watching;
                    if s.rows.is_none() {
                        s.as_mut().watch(watching)
                    }
                    if s.rows.as_ref() != Some(&rows) {
                        let delta = arrivals(s.rows.as_deref(), &rows, !s.ready);
                        let items = map(&json!(rows));
                        s.as_mut().rust_mut().rows = Some(rows);
                        s.as_mut().watch(watching);
                        s.as_mut().set_items(items);
                        s.as_mut().changed();
                        for item in delta {
                            s.as_mut().arrived(map(&item))
                        }
                    }
                    s.as_mut().rust_mut().ready = watching;
                }
                if s.again {
                    s.as_mut().rust_mut().again = false;
                    s.refresh()
                }
            });
        });
    }
}
#[test]
fn no_replay_and_replacement() {
    let old = [json!({"id":1}), json!({"id":2})];
    let current = [
        json!({"id":1}),
        json!({"id":2,"body":"new"}),
        json!({"id":3}),
    ];
    assert!(arrivals(None, &current, false).is_empty());
    assert!(arrivals(Some(&old), &current, true).is_empty());
    assert_eq!(
        arrivals(Some(&old), &current, false),
        [
            json!({"id":2,"body":"new","replaced":true}),
            json!({"id":3})
        ]
    );
}
