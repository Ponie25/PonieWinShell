//! CoreAudio endpoints and QML AudioBackend. See backend/audio.py.
use crate::{
    mixer::{self, Command, Mixer},
    sounds, spectrum,
    worker::Worker,
};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QByteArray, QString, QVariant};
use serde_json::{json, Value};
use std::{
    collections::HashMap,
    pin::Pin,
    ptr::null,
    sync::{mpsc, LazyLock, Mutex},
};
use windows::{
    core::{implement, Interface, Result, PCWSTR},
    Win32::{
        Foundation::PROPERTYKEY,
        Media::Audio::{Endpoints::*, *},
        System::Com::*,
    },
};

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
        include!("cxx-qt-lib/qbytearray.h");
        type QByteArray = cxx_qt_lib::QByteArray;
        include!("ponieshell/src/runtime.h");
        fn bandList(bytes: &QByteArray) -> QVariant;
    }
    extern "Rust" {
        fn mixer_path(key: &QString) -> QString;
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(f64, volume,READ,NOTIFY=changed)]
        #[qproperty(bool, muted,READ,NOTIFY=changed)]
        #[qproperty(bool, mic_muted,cxx_name="micMuted",READ,NOTIFY=changed)]
        #[qproperty(f64, mic_volume,cxx_name="micVolume",READ,NOTIFY=changed)]
        #[qproperty(bool, has_mic,cxx_name="hasMic",READ,NOTIFY=changed)]
        #[qproperty(bool, has_output,cxx_name="hasOutput",READ,NOTIFY=changed)]
        #[qproperty(QVariant, app_streams,cxx_name="appStreams",READ,NOTIFY=streams_changed)]
        #[qproperty(QVariant, app_levels,cxx_name="appLevels",READ,NOTIFY=levels_changed)]
        type Audio = super::AudioRust;
        #[qsignal]
        fn changed(self: Pin<&mut Audio>);
        #[qsignal]
        #[cxx_name = "streamsChanged"]
        fn streams_changed(self: Pin<&mut Audio>);
        #[qsignal]
        #[cxx_name = "levelsChanged"]
        fn levels_changed(self: Pin<&mut Audio>);
        #[qsignal]
        #[cxx_name = "outputChanged"]
        fn output_changed(self: Pin<&mut Audio>);
        #[qsignal]
        #[cxx_name = "spectrumFrame"]
        fn spectrum_frame(self: Pin<&mut Audio>, levels: QVariant);
        #[qinvokable]
        fn start(self: Pin<&mut Audio>);
        #[qinvokable]
        fn stop(self: Pin<&mut Audio>);
        #[qinvokable]
        #[cxx_name = "setMicVolume"]
        fn set_mic_volume(self: Pin<&mut Audio>, value: f64);
        #[qinvokable]
        #[cxx_name = "setVolume"]
        fn set_volume(self: Pin<&mut Audio>, value: f64);
        #[qinvokable]
        #[cxx_name = "setMute"]
        fn set_mute(self: Pin<&mut Audio>, mic: bool, muted: bool);
        #[qinvokable]
        #[cxx_name = "playEffect"]
        fn play_effect(self: Pin<&mut Audio>, pack: &QString, event: &QString, volume: i32);
        #[qinvokable]
        #[cxx_name = "holdMixer"]
        fn hold_mixer(self: Pin<&mut Audio>);
        #[qinvokable]
        #[cxx_name = "releaseMixer"]
        fn release_mixer(self: Pin<&mut Audio>);
        #[qinvokable]
        #[cxx_name = "muteApp"]
        fn mute_app(self: &Audio, key: &QString, muted: bool);
        #[qinvokable]
        #[cxx_name = "volumeApp"]
        fn volume_app(self: &Audio, key: &QString, level: f64);
        #[qinvokable]
        fn spectrum(self: Pin<&mut Audio>, enabled: bool, fps: i32);
    }
    impl cxx_qt::Threading for Audio {}
}
#[implement(IMMNotificationClient, IAudioEndpointVolumeCallback)]
struct Listener(Box<dyn Fn(Option<bool>) + Send + Sync>);
impl IMMNotificationClient_Impl for Listener_Impl {
    fn OnDeviceStateChanged(&self, _: &PCWSTR, _: DEVICE_STATE) -> Result<()> {
        Ok(())
    }
    fn OnDeviceAdded(&self, _: &PCWSTR) -> Result<()> {
        Ok(())
    }
    fn OnDeviceRemoved(&self, _: &PCWSTR) -> Result<()> {
        Ok(())
    }
    fn OnPropertyValueChanged(&self, _: &PCWSTR, _: &PROPERTYKEY) -> Result<()> {
        Ok(())
    }
    fn OnDefaultDeviceChanged(&self, flow: EDataFlow, role: ERole, _: &PCWSTR) -> Result<()> {
        if role == eMultimedia {
            (self.0)(Some(flow == eRender))
        }
        Ok(())
    }
}
impl IAudioEndpointVolumeCallback_Impl for Listener_Impl {
    fn OnNotify(&self, _: *mut AUDIO_VOLUME_NOTIFICATION_DATA) -> Result<()> {
        (self.0)(None);
        Ok(())
    }
}
struct Endpoints {
    devices: IMMDeviceEnumerator,
    listener: IMMNotificationClient,
    callback: IAudioEndpointVolumeCallback,
    ends: [Option<IAudioEndpointVolume>; 2],
}
impl Endpoints {
    fn detach(&mut self) {
        for end in &mut self.ends {
            if let Some(e) = end.take() {
                unsafe {
                    let _ = e.UnregisterControlChangeNotify(&self.callback);
                }
            }
        }
    }
    fn bind(&mut self) {
        self.detach();
        self.ends = [eRender, eCapture].map(|flow| unsafe {
            let endpoint: IAudioEndpointVolume = self
                .devices
                .GetDefaultAudioEndpoint(flow, eMultimedia)
                .ok()?
                .Activate(CLSCTX_ALL, None)
                .ok()?;
            endpoint.RegisterControlChangeNotify(&self.callback).ok()?;
            Some(endpoint)
        });
    }
}
impl Drop for Endpoints {
    fn drop(&mut self) {
        self.detach();
        unsafe {
            let _ = self
                .devices
                .UnregisterEndpointNotificationCallback(&self.listener);
        }
    }
}
static PATHS: LazyLock<Mutex<HashMap<String, String>>> = LazyLock::new(Default::default);
fn mixer_path(key: &QString) -> QString {
    PATHS
        .lock()
        .unwrap()
        .get(&key.to_string())
        .map(|v| QString::from(v.as_str()))
        .unwrap_or_default()
}
fn map(v: &Value) -> QVariant {
    crate::config::ffi::mapFromJson(&QString::from(v.to_string()))
}
#[derive(Default)]
pub struct AudioRust {
    volume: f64,
    muted: bool,
    mic_muted: bool,
    mic_volume: f64,
    has_mic: bool,
    has_output: bool,
    app_levels: QVariant,
    app_streams: QVariant,
    endpoints: Option<Endpoints>,
    users: u32,
    streams: Value,
    levels: Value,
    mixer: Option<Mixer>,
    session_id: u64,
    session_worker: Worker,
    rate: i32,
    loopback: Option<mpsc::Sender<()>>,
    loop_id: u64,
    fft: Worker,
    sfx: Worker,
}
impl ffi::Audio {
    fn start(mut self: Pin<&mut Self>) {
        self.as_mut().sessions(false);
        let _ = self.connect_devices();
    }
    fn connect_devices(mut self: Pin<&mut Self>) -> Result<()> {
        let thread = self.qt_thread();
        let listener: IMMNotificationClient = Listener(Box::new(move |change| {
            let _ = thread.queue(move |mut a| {
                if a.endpoints.is_none() {
                    return;
                }
                if let Some(output) = change {
                    if output {
                        a.as_mut().output_changed();
                        if a.loopback.is_some() {
                            let rate = a.rate;
                            a.as_mut().spectrum(true, rate)
                        }
                    }
                    a.bind()
                } else {
                    a.read()
                }
            });
        }))
        .into();
        let callback = listener.cast()?;
        let devices: IMMDeviceEnumerator =
            unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_INPROC_SERVER)? };
        unsafe {
            devices.RegisterEndpointNotificationCallback(&listener)?;
        }
        self.as_mut().rust_mut().endpoints = Some(Endpoints {
            listener,
            devices,
            callback,
            ends: Default::default(),
        });
        self.bind();
        Ok(())
    }
    fn bind(mut self: Pin<&mut Self>) {
        if let Some(e) = self.as_mut().rust_mut().endpoints.as_mut() {
            e.bind()
        }
        self.as_mut().read();
        if self.users > 0 {
            self.sessions(true)
        }
    }
    fn read(mut self: Pin<&mut Self>) {
        let Some(ends) = &self.endpoints else { return };
        let [(vol, mute, out), (mic, mic_mute, input)] = ends.ends.each_ref().map(|v| {
            v.as_ref()
                .and_then(|e| unsafe {
                    Some((
                        e.GetMasterVolumeLevelScalar().ok()? as f64,
                        e.GetMute().ok()?.as_bool(),
                        true,
                    ))
                })
                .unwrap_or_default()
        });
        if (vol, mute, out, mic, mic_mute, input)
            != (
                self.volume,
                self.muted,
                self.has_output,
                self.mic_volume,
                self.mic_muted,
                self.has_mic,
            )
        {
            {
                let mut s = self.as_mut().rust_mut();
                s.volume = vol;
                s.muted = mute;
                s.mic_muted = mic_mute;
                s.mic_volume = mic;
                s.has_mic = input;
                s.has_output = out;
            }
            self.changed();
        }
    }
    fn write(self: Pin<&mut Self>, mic: bool, f: impl FnOnce(&IAudioEndpointVolume) -> Result<()>) {
        if let Some(end) = self
            .endpoints
            .as_ref()
            .and_then(|e| e.ends[mic as usize].as_ref())
        {
            if f(end).is_ok() {
                self.read()
            } else {
                self.bind()
            }
        }
    }
    fn set_volume(self: Pin<&mut Self>, value: f64) {
        self.write(false, |e| unsafe {
            e.SetMasterVolumeLevelScalar(value.clamp(0., 1.) as f32, null())
        })
    }
    fn set_mic_volume(self: Pin<&mut Self>, value: f64) {
        self.write(true, |e| unsafe {
            e.SetMasterVolumeLevelScalar(value.clamp(0., 1.) as f32, null())
        })
    }
    fn set_mute(self: Pin<&mut Self>, mic: bool, muted: bool) {
        self.write(mic, |e| unsafe { e.SetMute(muted, null()) })
    }
    fn play_effect(self: Pin<&mut Self>, pack: &QString, event: &QString, volume: i32) {
        if self.has_output {
            sounds::effect(
                &mut self.rust_mut().sfx,
                &pack.to_string(),
                &event.to_string(),
                volume,
                false,
            )
        }
    }
    fn accept(mut self: Pin<&mut Self>, nodes: Value, levels: Value) {
        if self.levels != levels {
            {
                let mut s = self.as_mut().rust_mut();
                s.app_levels = map(&levels);
                s.levels = levels;
            }
            self.as_mut().levels_changed()
        }
        if self.streams != nodes {
            *PATHS.lock().unwrap() = nodes
                .as_array()
                .unwrap()
                .iter()
                .filter_map(|v| {
                    Some((
                        v["id"].as_str()?.to_owned(),
                        v["properties"]["application.process.binary"]
                            .as_str()?
                            .to_owned(),
                    ))
                })
                .collect();
            {
                let mut s = self.as_mut().rust_mut();
                s.app_streams = map(&nodes);
                s.streams = nodes;
            }
            self.streams_changed()
        }
    }
    fn sessions(mut self: Pin<&mut Self>, enable: bool) {
        self.as_mut().rust_mut().mixer = None;
        self.as_mut().rust_mut().session_id += 1;
        self.as_mut().accept(json!([]), json!({}));
        if !enable || !self.has_output {
            return;
        }
        let id = self.session_id;
        let thread = self.qt_thread();
        let (tx, rx) = mpsc::channel();
        self.as_mut().rust_mut().mixer = Some(Mixer(tx.clone()));
        self.rust_mut().session_worker.submit(move || {
            let _ = mixer::watch(tx, rx, |nodes, levels| {
                let _ = thread.queue(move |s| {
                    if s.session_id == id {
                        s.accept(nodes, levels)
                    }
                });
            });
        });
    }
    fn hold_mixer(mut self: Pin<&mut Self>) {
        self.as_mut().rust_mut().users += 1;
        if self.users == 1 {
            self.sessions(true)
        }
    }
    fn release_mixer(mut self: Pin<&mut Self>) {
        let n = self.users.saturating_sub(1);
        self.as_mut().rust_mut().users = n;
        if n == 0 {
            self.sessions(false)
        }
    }
    fn mute_app(&self, key: &QString, muted: bool) {
        if let Some(m) = &self.mixer {
            let key = key.to_string();
            if self.levels.get(&key).is_some() {
                let _ = m.0.send(Command::Mute(key, muted));
            }
        }
    }
    fn volume_app(&self, key: &QString, level: f64) {
        if let Some(m) = &self.mixer {
            let key = key.to_string();
            if self.levels.get(&key).is_some() {
                let _ = m.0.send(Command::Volume(key, level as f32));
            }
        }
    }
    fn spectrum(mut self: Pin<&mut Self>, enabled: bool, fps: i32) {
        self.as_mut().rust_mut().loopback = None;
        self.as_mut().rust_mut().loop_id += 1;
        if !enabled || cfg!(feature = "ui-tests") {
            return;
        }
        let id = self.loop_id;
        let thread = self.qt_thread();
        let (tx, rx) = mpsc::channel();
        let mut s = self.rust_mut();
        s.rate = fps.max(0);
        s.loopback = Some(tx);
        s.fft.submit(move || {
            let _ = spectrum::watch(rx, fps, |bands| {
                let _ = thread.queue(move |a| {
                    if a.loop_id == id {
                        a.spectrum_frame(ffi::bandList(&QByteArray::from(bands.as_slice())))
                    }
                });
            });
        });
    }
    fn stop(mut self: Pin<&mut Self>) {
        self.as_mut().spectrum(false, 0);
        self.as_mut().rust_mut().users = 0;
        self.as_mut().sessions(false);
        self.rust_mut().endpoints = None;
    }
}
