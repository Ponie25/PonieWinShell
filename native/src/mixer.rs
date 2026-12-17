//! CoreAudio session subscriptions. COM interfaces stay on this MTA.
use crate::{active, win};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    path::Path,
    ptr::null,
    sync::mpsc::{self, Sender},
};
use windows::{
    core::{implement, Interface, Ref, Result, BOOL, GUID, PCWSTR, PWSTR},
    Win32::{Media::Audio::*, System::Com::*},
};

pub enum Command {
    Refresh,
    Levels,
    Mute(String, bool),
    Volume(String, f32),
    Stop,
}
pub struct Mixer(pub Sender<Command>);
impl Drop for Mixer {
    fn drop(&mut self) {
        let _ = self.0.send(Command::Stop);
    }
}
#[implement(IAudioSessionNotification, IAudioSessionEvents)]
struct Events(Sender<Command>);
impl Events_Impl {
    fn refresh(&self) -> Result<()> {
        let _ = self.0.send(Command::Refresh);
        Ok(())
    }
}
impl IAudioSessionNotification_Impl for Events_Impl {
    fn OnSessionCreated(&self, _: Ref<IAudioSessionControl>) -> Result<()> {
        self.refresh()
    }
}
impl IAudioSessionEvents_Impl for Events_Impl {
    fn OnDisplayNameChanged(&self, _: &PCWSTR, _: *const GUID) -> Result<()> {
        self.refresh()
    }
    fn OnIconPathChanged(&self, _: &PCWSTR, _: *const GUID) -> Result<()> {
        Ok(())
    }
    fn OnSimpleVolumeChanged(&self, _: f32, _: BOOL, _: *const GUID) -> Result<()> {
        let _ = self.0.send(Command::Levels);
        Ok(())
    }
    fn OnChannelVolumeChanged(&self, _: u32, _: *const f32, _: u32, _: *const GUID) -> Result<()> {
        Ok(())
    }
    fn OnGroupingParamChanged(&self, _: *const GUID, _: *const GUID) -> Result<()> {
        Ok(())
    }
    fn OnStateChanged(&self, _: AudioSessionState) -> Result<()> {
        self.refresh()
    }
    fn OnSessionDisconnected(&self, _: AudioSessionDisconnectReason) -> Result<()> {
        self.refresh()
    }
}
unsafe fn string(p: PWSTR) -> String {
    if p.is_null() {
        return String::new();
    }
    let s = p.to_string().unwrap_or_default();
    CoTaskMemFree(Some(p.0.cast()));
    s
}
struct Session {
    control: IAudioSessionControl2,
    volume: ISimpleAudioVolume,
    node: Value,
    events: IAudioSessionEvents,
    key: String,
}
impl Drop for Session {
    fn drop(&mut self) {
        unsafe {
            let _ = self
                .control
                .UnregisterAudioSessionNotification(&self.events);
        }
    }
}
unsafe fn enumerate(
    manager: &IAudioSessionManager2,
    events: &IAudioSessionEvents,
    sessions: &mut Vec<Session>,
) -> Result<()> {
    let list = manager.GetSessionEnumerator()?;
    let mut seen = std::collections::HashSet::new();
    for i in 0..list.GetCount()? {
        let _ = (|| -> Result<()> {
            let base = list.GetSession(i)?;
            let control: IAudioSessionControl2 = base.cast()?;
            let pid = control.GetProcessId()?;
            if pid == std::process::id() || control.GetState()? == AudioSessionStateExpired {
                return Ok(());
            }
            let key = win::hex(&Sha256::digest(
                string(control.GetSessionInstanceIdentifier()?).as_bytes(),
            ));
            seen.insert(key.clone());
            if sessions.iter().any(|s| s.key == key) {
                return Ok(());
            }
            let volume = base.cast()?;
            let path = active::identity(pid, false).0;
            let mut name = string(control.GetDisplayName()?);
            if name.is_empty() || name.starts_with('@') {
                name = Path::new(&path)
                    .file_stem()
                    .map(|s| s.to_string_lossy().into_owned())
                    .unwrap_or_else(|| {
                        if pid == 0 {
                            "System Sounds".into()
                        } else {
                            pid.to_string()
                        }
                    })
            }
            let url = if path.is_empty() {
                String::new()
            } else {
                format!("image://winicon/mixer/{key}")
            };
            let node = json!({"id":key,"ready":true,"name":name,"properties":{"application.name":name,"application.process.binary":path,"application.icon-name":url}});
            control.RegisterAudioSessionNotification(events)?;
            sessions.push(Session {
                control,
                volume,
                node,
                key,
                events: events.clone(),
            });
            Ok(())
        })();
    }
    sessions.retain(|s| seen.contains(&s.key));
    Ok(())
}
unsafe fn apply(sessions: &[Session], cmd: Command) -> Result<()> {
    match cmd {
        Command::Mute(key, value) => {
            if let Some(s) = sessions.iter().find(|s| s.key == key) {
                s.volume.SetMute(value, null())?
            }
        }
        Command::Volume(key, value) => {
            if let Some(s) = sessions.iter().find(|s| s.key == key) {
                s.volume.SetMute(false, null())?;
                s.volume.SetMasterVolume(value.clamp(0., 1.), null())?;
            }
        }
        _ => (),
    }
    Ok(())
}
pub fn watch(
    tx: Sender<Command>,
    rx: mpsc::Receiver<Command>,
    publish: impl Fn(Value, Value),
) -> Result<()> {
    let _apt = win::Apartment::mta();
    unsafe {
        let devices: IMMDeviceEnumerator =
            CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_INPROC_SERVER)?;
        let manager: IAudioSessionManager2 = devices
            .GetDefaultAudioEndpoint(eRender, eMultimedia)?
            .Activate(CLSCTX_ALL, None)?;
        let created: IAudioSessionNotification = Events(tx).into();
        let events: IAudioSessionEvents = created.cast()?;
        let mut sessions = vec![];
        manager.RegisterSessionNotification(&created)?;
        let mut command = Command::Refresh;
        while !matches!(command, Command::Stop) {
            if (matches!(command, Command::Refresh) || apply(&sessions, command).is_err())
                && enumerate(&manager, &events, &mut sessions).is_err()
            {
                publish(json!([]), json!({}));
                break;
            }
            let mut levels = json!({});
            let mut nodes = vec![];
            for session in &sessions {
                let (Ok(level), Ok(muted)) =
                    (session.volume.GetMasterVolume(), session.volume.GetMute())
                else {
                    continue;
                };
                levels[&session.key] = json!({"volume":level,"muted":muted.as_bool()});
                nodes.push(&session.node);
            }
            publish(json!(nodes), levels);
            let Ok(cmd) = rx.recv() else { break };
            command = cmd;
        }
        let _ = manager.UnregisterSessionNotification(&created);
    }
    Ok(())
}
#[cfg(test)]
#[test]
#[ignore = "read-only local CoreAudio enumeration"]
fn lifecycle() {
    let (tx, rx) = mpsc::channel();
    tx.send(Command::Stop).unwrap();
    watch(tx, rx, |nodes, levels| {
        assert_eq!(
            nodes.as_array().unwrap().len(),
            levels.as_object().unwrap().len()
        )
    })
    .unwrap()
}
