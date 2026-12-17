//! PowerBackend for the Bar, Control Center, WifiMenu and BluetoothMenu.
use crate::{power, win, wireless, worker::Worker};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QString, QVariant};
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    pin::Pin,
    ptr::{null, null_mut},
};
use windows::{
    Devices::Radios::*, Foundation::TypedEventHandler, Networking::Connectivity::NetworkInformation,
};
use windows_sys::Win32::{
    Devices::Display::*,
    Foundation::*,
    Graphics::Gdi::*,
    Security::*,
    System::{Power::*, Shutdown::*, Threading::*},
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
        #[qproperty(bool, has_batt, cxx_name = "hasBatt")]
        #[qproperty(i32, batt_pct, cxx_name = "battPct")]
        #[qproperty(bool, plugged)]
        #[qproperty(bool, charging)]
        #[qproperty(QVariant, controls)]
        type Power = super::PowerRust;
        #[qsignal]
        fn changed(self: Pin<&mut Power>);
        #[qsignal]
        #[cxx_name = "wirelessReady"]
        fn wireless_ready(
            self: Pin<&mut Power>,
            kind: QString,
            action: QString,
            rows: QVariant,
            error: QString,
        );
        #[qsignal]
        fn delayed(self: Pin<&mut Power>, action: QString, ms: i32);
        #[qinvokable]
        fn start(self: Pin<&mut Power>);
        #[qinvokable]
        fn stop(self: Pin<&mut Power>);
        #[qinvokable]
        fn refresh(self: Pin<&mut Power>);
        #[qinvokable]
        #[cxx_name = "keepAwake"]
        fn keep_awake(self: Pin<&mut Power>, value: bool);
        #[qinvokable]
        fn wireless(self: Pin<&mut Power>, kind: &QString, action: &QString, key: &QString)
            -> bool;
        #[qinvokable]
        #[cxx_name = "refreshControls"]
        fn refresh_controls(self: Pin<&mut Power>);
        #[qinvokable]
        #[cxx_name = "setPowerMode"]
        fn set_power_mode(self: Pin<&mut Power>, key: &QString);
        #[qinvokable]
        #[cxx_name = "setRadio"]
        fn set_radio(self: Pin<&mut Power>, name: &QString, on: bool);
        #[qinvokable]
        #[cxx_name = "setBrightness"]
        fn set_brightness(self: Pin<&mut Power>, value: i32);
        #[qinvokable]
        #[cxx_name = "requestAction"]
        fn request_action(self: Pin<&mut Power>, action: &QString);
        #[qinvokable]
        fn dispatch(self: Pin<&mut Power>, action: &QString);
    }
    impl cxx_qt::Threading for Power {}
}
struct Watched {
    radio: Radio,
    token: Option<i64>,
}
impl Drop for Watched {
    fn drop(&mut self) {
        if let Some(token) = self.token.take() {
            let _ = self.radio.RemoveStateChanged(token);
        }
    }
}
#[derive(Default)]
pub struct PowerRust {
    has_batt: bool,
    batt_pct: i32,
    charging: bool,
    plugged: bool,
    controls: QVariant,
    awake: bool,
    radios: HashMap<&'static str, Watched>,
    radio_busy: bool,
    radio_worker: Worker,
    busy: [bool; 2],
    tasks: [Worker; 2],
    display: Worker,
    reading: bool,
    level: Option<i32>,
    next: Option<i32>,
    stopped: bool,
}
fn battery(s: &SYSTEM_POWER_STATUS) -> (bool, i32, bool, bool) {
    let has = s.BatteryFlag & 128 == 0 && s.BatteryFlag != 255 && s.BatteryLifePercent <= 100;
    let pct = if has { s.BatteryLifePercent as i32 } else { 0 };
    let plugged = has && s.ACLineStatus == 1;
    (
        has,
        pct,
        plugged,
        has && (s.BatteryFlag & 8 != 0 || plugged && pct >= 99),
    )
}
fn ssid() -> Option<String> {
    let profile = NetworkInformation::GetInternetConnectionProfile().ok()?;
    if !profile.IsWlanConnectionProfile().ok()? {
        return None;
    }
    Some(
        profile
            .WlanConnectionProfileDetails()
            .ok()?
            .GetConnectedSsid()
            .ok()?
            .to_string(),
    )
}
impl ffi::Power {
    fn start(mut self: Pin<&mut Self>) {
        self.as_mut().rust_mut().stopped = false;
        self.as_mut().refresh();
        self.publish()
    }
    fn stop(mut self: Pin<&mut Self>) {
        if self.awake {
            self.as_mut().keep_awake(false)
        }
        let mut s = self.rust_mut();
        s.stopped = true;
        s.radios.clear();
    }
    fn refresh(mut self: Pin<&mut Self>) {
        let mut st = SYSTEM_POWER_STATUS::default();
        if unsafe { GetSystemPowerStatus(&mut st) } == 0 {
            return;
        }
        let next = battery(&st);
        if next != (self.has_batt, self.batt_pct, self.plugged, self.charging) {
            self.as_mut().set_has_batt(next.0);
            self.as_mut().set_batt_pct(next.1);
            self.as_mut().set_plugged(next.2);
            self.as_mut().set_charging(next.3);
            self.changed()
        }
    }
    fn publish(self: Pin<&mut Self>) {
        let mut v = json!({"bright":self.level.unwrap_or(-1),"awake":self.awake});
        if let Some(mode) = power::mode("") {
            v["profile"] = json!(mode);
            v["profiles"] = json!(power::MODES.map(|pair| pair.0));
        }
        for (&name, r) in &self.radios {
            if let Ok(state @ (RadioState::On | RadioState::Off)) = r.radio.State() {
                v[name] = json!(state == RadioState::On)
            }
        }
        if v["wifi"] == true {
            if let Some(name) = ssid() {
                v["ssid"] = json!(name)
            }
        }
        self.set_controls(crate::config::ffi::mapFromJson(&QString::from(
            v.to_string(),
        )))
    }
    fn keep_awake(mut self: Pin<&mut Self>, value: bool) {
        if unsafe {
            SetThreadExecutionState(
                ES_CONTINUOUS
                    | if value {
                        ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED
                    } else {
                        0
                    },
            )
        } != 0
        {
            self.as_mut().rust_mut().awake = value;
            self.publish()
        }
    }
    fn wireless(mut self: Pin<&mut Self>, kind: &QString, action: &QString, key: &QString) -> bool {
        if cfg!(feature = "ui-tests") {
            // UI tests drive wirelessReady without querying or changing real radios.
            return false;
        }
        let kind = kind.to_string();
        let i = match kind.as_str() {
            "wifi" => 0,
            "bluetooth" => 1,
            _ => return false,
        };
        if self.busy[i] {
            return false;
        }
        let thread = self.qt_thread();
        let action = action.to_string();
        let key = key.to_string();
        let queued = self.as_mut().rust_mut().tasks[i].submit(move || {
            let result = if i == 0 {
                wireless::wifi(&action, &key)
            } else {
                wireless::bluetooth(action == "scan")
            };
            let (rows, err) = match result {
                Ok(v) => (v, String::new()),
                Err(e) => (vec![], e.to_string()),
            };
            let _ = thread.queue(move |mut s| {
                s.as_mut().rust_mut().busy[i] = false;
                if !s.stopped {
                    s.wireless_ready(
                        QString::from(kind),
                        QString::from(action),
                        crate::config::ffi::mapFromJson(&QString::from(
                            Value::Array(rows).to_string(),
                        )),
                        QString::from(err),
                    )
                }
            });
        });
        self.rust_mut().busy[i] = queued;
        queued
    }
    fn refresh_controls(mut self: Pin<&mut Self>) {
        if self.radio_busy {
            return;
        }
        let thread = self.qt_thread();
        let queued = self.as_mut().rust_mut().radio_worker.submit(move || {
            let _apt = win::Apartment::mta();
            let mut devices = HashMap::new();
            if let Ok(radios) = Radio::GetRadiosAsync().and_then(|op| op.join()) {
                for radio in radios {
                    let name = match radio.Kind() {
                        Ok(RadioKind::WiFi) => "wifi",
                        Ok(RadioKind::Bluetooth) => "bluetooth",
                        _ => continue,
                    };
                    devices.insert(name, radio);
                }
            }
            let _ = thread.queue(move |mut s| {
                s.as_mut().rust_mut().radio_busy = false;
                if s.stopped {
                    return;
                }
                s.as_mut().rust_mut().radios.clear();
                for (name, radio) in devices {
                    let thread = s.qt_thread();
                    let handler = TypedEventHandler::<Radio, windows::core::IInspectable>::new(
                        move |_, _| {
                            let _ = thread.queue(|s| {
                                if !s.stopped {
                                    s.publish()
                                }
                            });
                            Ok(())
                        },
                    );
                    let token = radio.StateChanged(&handler).ok();
                    s.as_mut()
                        .rust_mut()
                        .radios
                        .insert(name, Watched { radio, token });
                }
                s.publish()
            });
        });
        self.rust_mut().radio_busy = queued;
    }
    fn set_radio(mut self: Pin<&mut Self>, name: &QString, on: bool) {
        if self.radio_busy {
            return;
        }
        let Some(radio) = self
            .radios
            .get(name.to_string().as_str())
            .map(|r| r.radio.clone())
        else {
            return;
        };
        // Request UI permission on Qt's thread, then await the operation on a worker.
        let Ok(access) = Radio::RequestAccessAsync() else {
            return;
        };
        let thread = self.qt_thread();
        let queued = self.as_mut().rust_mut().radio_worker.submit(move || {
            let _apt = win::Apartment::mta();
            if access.join().is_ok_and(|v| v == RadioAccessStatus::Allowed) {
                let state = if on { RadioState::On } else { RadioState::Off };
                if let Err(e) = radio.SetStateAsync(state).and_then(|op| op.join()) {
                    eprintln!("Radio: {e}")
                }
            }
            let _ = thread.queue(|mut s| {
                s.as_mut().rust_mut().radio_busy = false;
                if !s.stopped {
                    s.publish()
                }
            });
        });
        self.rust_mut().radio_busy = queued;
    }
    fn set_power_mode(self: Pin<&mut Self>, key: &QString) {
        let name = key.to_string();
        if power::MODES.iter().any(|(n, _)| *n == name) {
            power::mode(&name);
            self.publish()
        }
    }
    fn set_brightness(self: Pin<&mut Self>, n: i32) {
        if self.level.is_some_and(|v| v >= 0) {
            self.display(Some(n.clamp(1, 100)))
        }
    }
    fn display(mut self: Pin<&mut Self>, target: Option<i32>) {
        if self.reading {
            self.rust_mut().next = target;
            return;
        }
        let thread = self.qt_thread();
        let queued = self.as_mut().rust_mut().display.submit(move || {
            let level = brightness(target);
            let _ = thread.queue(move |mut s| {
                let next = {
                    let mut data = s.as_mut().rust_mut();
                    data.reading = false;
                    data.level = Some(level);
                    data.next.take()
                };
                if !s.stopped {
                    if next.is_some() {
                        s.display(next)
                    } else {
                        s.publish()
                    }
                }
            });
        });
        self.rust_mut().reading = queued;
    }
    fn request_action(self: Pin<&mut Self>, action: &QString) {
        if matches!(
            action.to_string().as_str(),
            "lock" | "suspend" | "logout" | "reboot" | "poweroff"
        ) {
            self.delayed(action.clone(), 150)
        }
    }
    fn dispatch(self: Pin<&mut Self>, action: &QString) {
        if self.stopped || cfg!(any(test, feature = "ui-tests")) {
            return;
        }
        let name = action.to_string();
        let ok = unsafe {
            match name.as_str() {
                "lock" | "suspend" => {
                    let ok = LockWorkStation() != 0;
                    if ok && name == "suspend" {
                        self.delayed(QString::from("sleep"), 600)
                    }
                    ok
                }
                "logout" => ExitWindowsEx(EWX_LOGOFF, 0) != 0,
                "sleep" | "poweroff" | "reboot" => system_power(&name),
                _ => return,
            }
        };
        if !ok {
            eprintln!("Power request {name} failed")
        }
    }
}
unsafe fn system_power(name: &str) -> bool {
    let mut token = null_mut();
    if OpenProcessToken(
        GetCurrentProcess(),
        TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY,
        &mut token,
    ) == 0
    {
        return false;
    }
    let result = (|| {
        let mut new = TOKEN_PRIVILEGES {
            PrivilegeCount: 1,
            ..Default::default()
        };
        new.Privileges[0].Attributes = SE_PRIVILEGE_ENABLED;
        if LookupPrivilegeValueW(null(), SE_SHUTDOWN_NAME, &mut new.Privileges[0].Luid) == 0 {
            return false;
        }
        let mut old = TOKEN_PRIVILEGES::default();
        SetLastError(0);
        if AdjustTokenPrivileges(
            token,
            0,
            &new,
            size_of::<TOKEN_PRIVILEGES>() as _,
            &mut old,
            &mut 0,
        ) == 0
            || GetLastError() != 0
        {
            return false;
        }
        let ok = match name {
            "sleep" => SetSuspendState(false, false, false),
            "reboot" => ExitWindowsEx(EWX_REBOOT, 0) != 0,
            "poweroff" => ExitWindowsEx(EWX_POWEROFF, 0) != 0,
            _ => false,
        };
        AdjustTokenPrivileges(token, 0, &old, 0, null_mut(), null_mut());
        ok
    })();
    CloseHandle(token);
    result
}
fn brightness(target: Option<i32>) -> i32 {
    unsafe {
        let monitor = MonitorFromPoint(POINT::default(), MONITOR_DEFAULTTOPRIMARY);
        let mut n = 0;
        if GetNumberOfPhysicalMonitorsFromHMONITOR(monitor, &mut n) == 0 || n == 0 {
            return -1;
        }
        let mut list = vec![PHYSICAL_MONITOR::default(); n as usize];
        if GetPhysicalMonitorsFromHMONITOR(monitor, n, list.as_mut_ptr()) == 0 {
            return -1;
        }
        let h = list[0].hPhysicalMonitor;
        let read = || {
            let (mut low, mut cur, mut high) = (0, 0, 0);
            (GetMonitorBrightness(h, &mut low, &mut cur, &mut high) != 0 && high > low)
                .then_some((low, cur, high))
        };
        let result = (|| {
            let (low, _, high) = read()?;
            if let Some(t) = target {
                SetMonitorBrightness(
                    h,
                    low + (t as f64 * (high - low) as f64 / 100.).round_ties_even() as u32,
                );
            }
            let (low, current, high) = read()?;
            Some(
                (100. * (current as f64 - low as f64) / (high - low) as f64).round_ties_even()
                    as i32,
            )
        })();
        DestroyPhysicalMonitors(n, list.as_ptr());
        result.unwrap_or(-1)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn battery_flags() {
        for (flag, pct, ac, expected) in [
            (128, 99, 1, (false, 0, false, false)),
            (255, 0, 0, (false, 0, false, false)),
            (0, 101, 1, (false, 0, false, false)),
            (8, 22, 0, (true, 22, false, true)),
            (0, 99, 1, (true, 99, true, true)),
            (0, 98, 1, (true, 98, true, false)),
        ] {
            assert_eq!(
                battery(&SYSTEM_POWER_STATUS {
                    BatteryFlag: flag,
                    BatteryLifePercent: pct,
                    ACLineStatus: ac,
                    ..Default::default()
                }),
                expected
            );
        }
    }
}
