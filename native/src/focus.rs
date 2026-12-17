//! Shared session clock, bin/rice-focus and backend/focus.py.
use crate::store::{atomic, merge, Store};
use cxx_qt::CxxQtType;
use cxx_qt_lib::{QString, QVariant};
use serde_json::{json, Value};
use std::{
    fs, io,
    path::{Path, PathBuf},
    pin::Pin,
    time::{SystemTime, UNIX_EPOCH},
};

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(QVariant, state)]
        type Focus = super::FocusRust;
        #[qsignal]
        fn changed(self: Pin<&mut Focus>);
        #[qsignal]
        fn notify(self: Pin<&mut Focus>, title: QString, body: QString);
        #[qsignal]
        fn dnd(self: Pin<&mut Focus>, value: bool);
        #[qinvokable]
        fn load(self: Pin<&mut Focus>);
        #[qinvokable]
        fn command(self: Pin<&mut Focus>, cmd: &QString);
    }
}
fn idle() -> Value {
    json!({"phase":"idle","end":0,"paused":false,"left":0,"round":1,"len":0,"dnd_ours":false})
}
fn read(p: &Path) -> Value {
    fs::read(p)
        .ok()
        .and_then(|s| serde_json::from_slice::<Value>(&s).ok())
        .filter(Value::is_object)
        .unwrap_or(json!({}))
}
fn recover(data: Value) -> Value {
    let s = merge(idle(), &data);
    if !matches!(s["phase"].as_str(), Some("idle" | "work" | "break"))
        || !s["paused"].is_boolean()
        || !s["dnd_ours"].is_boolean()
        || ["end", "left", "round", "len"]
            .iter()
            .any(|k| !s[*k].as_f64().is_some_and(|v| v >= 0. && v.is_finite()))
    {
        idle()
    } else {
        s
    }
}
fn left(s: &Value, now: f64) -> i64 {
    if s["phase"] == "idle" {
        0
    } else if s["paused"] == true {
        s["left"].as_f64().unwrap_or_default() as i64
    } else {
        (s["end"].as_f64().unwrap_or_default() - now)
            .max(0.)
            .round_ties_even() as i64
    }
}
fn begin(s: &mut Value, phase: &str, minutes: i64, now: f64) {
    s["phase"] = json!(phase);
    s["end"] = json!(now + (minutes * 60) as f64);
    s["paused"] = json!(false);
    s["left"] = json!(minutes * 60);
    s["len"] = json!(minutes * 60);
}
struct Update {
    state: Value,
    dnd: Option<bool>,
    message: Option<(&'static str, String)>,
    seconds: i64,
}
fn step(mut s: Value, cmd: &str, cfg: &Value, profile: &Value, now: f64) -> Option<Update> {
    let setting = |k: &str, default: i64, lo: f64, hi: f64| {
        cfg[k].as_f64().map_or(default, |v| v.clamp(lo, hi) as i64)
    };
    let widget = &profile["desktop"]["widgets"]["focus"];
    let work = widget["focus"]
        .as_i64()
        .filter(|v| widget["enabled"] == true && (5..=120).contains(v))
        .unwrap_or_else(|| setting("work", 25, 5., 120.));
    let pause = setting("break", 5, 1., 30.);
    let rounds = setting("rounds", 4, 2., 8.);
    let mut seconds = 0;
    let mut message = None;
    let phase = s["phase"].as_str()?;
    let cmd = if cmd == "toggle" && phase == "idle" {
        "start"
    } else {
        cmd
    };
    match cmd {
        "start" => {
            if phase == "idle" {
                s["round"] = json!(1)
            }
            begin(&mut s, "work", work, now)
        }
        "break" => begin(&mut s, "break", pause, now),
        "toggle" => {
            let paused = s["paused"] == true;
            if paused {
                s["end"] = json!(now + s["left"].as_f64()?)
            } else {
                s["left"] = json!(left(&s, now))
            }
            s["paused"] = json!(!paused)
        }
        "stop" => {
            if phase == "work" {
                seconds = s["len"].as_f64()? as i64 - left(&s, now)
            }
            s["phase"] = json!("idle");
            s["end"] = json!(0);
            s["paused"] = json!(false);
            s["left"] = json!(0);
            s["round"] = json!(1)
        }
        "next" | "skip" => {
            if phase == "idle" || cmd == "next" && (s["paused"] == true || left(&s, now) > 2) {
                return None;
            }
            let round = s["round"].as_f64()? as i64;
            if phase == "work" {
                seconds = s["len"].as_f64()? as i64 - if cmd == "skip" { left(&s, now) } else { 0 };
                let n = if round % rounds == 0 {
                    setting("long", 15, 5., 60.)
                } else {
                    pause
                };
                begin(&mut s, "break", n, now);
                if cmd == "next" {
                    message = Some((
                        "Time for a break",
                        format!("{n} minutes. Stand up, look away from the screen."),
                    ))
                }
            } else {
                let round = round.saturating_add(1);
                s["round"] = json!(round);
                begin(&mut s, "work", work, now);
                if cmd == "next" {
                    message = Some((
                        "Back to work",
                        format!("Round {round}: {work} minutes of focus."),
                    ))
                }
            }
        }
        _ => return None,
    }
    let working = s["phase"] == "work" && s["paused"] == false;
    let on = working && cfg["dnd"] != false && profile["cc"]["dnd"] != true;
    let ours = s["dnd_ours"] == true;
    let off = !working && ours;
    s["dnd_ours"] = json!(working && (on || ours));
    Some(Update {
        state: s,
        dnd: (on || off).then_some(on),
        message,
        seconds,
    })
}
#[derive(Default)]
pub struct FocusRust {
    store: Store,
    state: QVariant,
    current: Value,
}
pub fn date() -> String {
    let mut t = windows_sys::Win32::Foundation::SYSTEMTIME::default();
    unsafe {
        windows_sys::Win32::System::SystemInformation::GetLocalTime(&mut t);
    }
    format!("{:04}-{:02}-{:02}", t.wYear, t.wMonth, t.wDay)
}
impl ffi::Focus {
    fn base(&self) -> PathBuf {
        let home = PathBuf::from(std::env::var_os("USERPROFILE").unwrap_or_default());
        if self.store.root == home.join(".config/rice") {
            home
        } else {
            self.store.root.clone()
        }
    }
    fn path(&self) -> PathBuf {
        self.base().join(".cache/rice/focus.json")
    }
    fn publish(mut self: Pin<&mut Self>, s: Value) {
        let v = crate::config::ffi::mapFromJson(&QString::from(s.to_string()));
        self.as_mut().rust_mut().current = s;
        self.as_mut().set_state(v);
        self.changed()
    }
    fn load(self: Pin<&mut Self>) {
        let s = recover(read(&self.path()));
        self.publish(s)
    }
    fn command(self: Pin<&mut Self>, cmd: &QString) {
        if let Err(e) = self.update(&cmd.to_string()) {
            eprintln!("Focus: {e}")
        }
    }
    fn update(mut self: Pin<&mut Self>, cmd: &str) -> io::Result<()> {
        let cfg = read(&self.store.root.join("focus.json"));
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs_f64();
        let Some(next) = step(self.current.clone(), cmd, &cfg, &self.store.load()?, now) else {
            return Ok(());
        };
        atomic(&self.path(), next.state.to_string().as_bytes(), false)?;
        if let Some(dnd) = next.dnd {
            self.as_mut().dnd(dnd)
        }
        self.as_mut().publish(next.state);
        if let Some((title, body)) = next.message {
            self.as_mut()
                .notify(QString::from(title), QString::from(body))
        }
        if next.seconds >= 30 {
            let file = self.base().join(".local/share/rice/focus").join(date());
            let prev = fs::read_to_string(&file)
                .ok()
                .and_then(|s| s.trim().parse::<i64>().ok())
                .unwrap_or_default();
            atomic(
                &file,
                prev.saturating_add((next.seconds as f64 / 60.).round_ties_even() as i64)
                    .to_string()
                    .as_bytes(),
                false,
            )?;
        }
        Ok(())
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ownership_pause_and_long_break() {
        assert_eq!(recover(json!({"left":false})), idle());
        let mut p = json!({"desktop":{"widgets":{"focus":{"enabled":true,"focus":10}}}});
        let cfg = json!({"rounds":2,"long":100});
        let start = step(idle(), "toggle", &cfg, &p, 0.).unwrap();
        assert_eq!(start.dnd, Some(true));
        assert_eq!(start.state["len"], 600);
        p["cc"]["dnd"] = json!(true);
        let pause = step(start.state, "toggle", &cfg, &p, 35.).unwrap();
        assert_eq!(pause.dnd, Some(false));
        assert_eq!(pause.state["left"], 565);
        assert!(step(pause.state.clone(), "next", &cfg, &p, 900.).is_none());
        let run = step(pause.state, "toggle", &cfg, &p, 100.).unwrap();
        assert_eq!(run.dnd, None);
        let rest = step(run.state, "next", &cfg, &p, 665.).unwrap();
        assert_eq!(rest.dnd, None);
        assert_eq!(rest.seconds, 600);
        let second = step(rest.state, "skip", &cfg, &p, 670.).unwrap();
        let long = step(second.state, "skip", &cfg, &p, 790.).unwrap();
        assert_eq!(long.seconds, 120);
        assert_eq!(long.state["len"], 3600);
        assert!(long.message.is_none());
    }
}
