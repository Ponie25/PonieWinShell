//! Player.qml and backend/media.py. SMTC events and lazy artwork decoding.
use crate::{
    store::{merge, Store},
    win,
    worker::Worker,
};
use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::{QByteArray, QImage, QString, QVariant};
use serde_json::{json, Value};
use std::{
    path::Path,
    pin::Pin,
    time::{SystemTime, UNIX_EPOCH},
};
use windows::{
    core::Result,
    Foundation::TypedEventHandler,
    Media::Control::*,
    Storage::Streams::{Buffer, DataReader, IRandomAccessStreamReference, InputStreamOptions},
};
type Session = GlobalSystemMediaTransportControlsSession;
type Manager = GlobalSystemMediaTransportControlsSessionManager;
type Info = GlobalSystemMediaTransportControlsSessionPlaybackInfo;
type Status = GlobalSystemMediaTransportControlsSessionPlaybackStatus;

#[cxx_qt::bridge]
pub mod ffi {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
        include!("cxx-qt-lib/qbytearray.h");
        type QByteArray = cxx_qt_lib::QByteArray;
        include!("cxx-qt-lib/qimage.h");
        type QImage = cxx_qt_lib::QImage;
        include!("ponieshell/src/runtime.h");
        fn setCover(image: &QImage);
        fn decodeCover(data: &QByteArray) -> QImage;
    }
    extern "RustQt" {
        #[qobject]
        #[qproperty(QVariant, data)]
        #[qproperty(f64, position)]
        type Media = super::MediaRust;
        #[qsignal]
        fn changed(self: Pin<&mut Media>);
        #[qsignal]
        #[cxx_name = "lyricsReady"]
        fn lyrics_ready(self: Pin<&mut Media>, key: QString, json: QString);
        #[qinvokable]
        fn start(self: Pin<&mut Media>);
        #[qinvokable]
        fn stop(self: Pin<&mut Media>);
        #[qinvokable]
        fn tick(self: Pin<&mut Media>);
        #[qinvokable]
        fn command(self: Pin<&mut Media>, action: &QString, seconds: f64);
        #[qinvokable]
        fn lyrics(
            self: Pin<&mut Media>,
            key: &QString,
            artist: &QString,
            title: &QString,
            album: &QString,
            duration: i32,
        );
    }
    impl cxx_qt::Threading for Media {}
}
#[derive(Default)]
pub struct MediaRust {
    data: QVariant,
    position: f64,
    values: Value,
    store: Store,
    manager: Option<Manager>,
    sessions: Vec<Session>,
    session: Option<Session>,
    generation: u64,
    subscriptions: Vec<Box<dyn FnOnce()>>,
    stopped: bool,
    worker: Worker,
    lyrics_worker: Worker,
}
impl MediaRust {
    fn detach(&mut self) {
        for remove in self.subscriptions.drain(..) {
            remove()
        }
    }
}
impl Drop for MediaRust {
    fn drop(&mut self) {
        self.detach()
    }
}
fn artwork(source: IRandomAccessStreamReference) -> Result<QImage> {
    let stream = source.OpenReadAsync()?.join()?;
    let result = (|| {
        let n = stream.Size()?;
        if !(1..=16 * 1024 * 1024).contains(&n) {
            return Ok(QImage::default());
        }
        let buf = Buffer::Create(n as u32)?;
        let buf = stream
            .ReadAsync(&buf, n as _, InputStreamOptions::None)?
            .join()?;
        let mut bytes = vec![0; buf.Length()? as usize];
        DataReader::FromBuffer(&buf)?.ReadBytes(&mut bytes)?;
        Ok(ffi::decodeCover(&QByteArray::from(bytes.as_slice())))
    })();
    let _ = stream.Close();
    result
}
fn position(start: i64, end: i64, pos: i64, elapsed: f64, rate: f64) -> (f64, f64) {
    let length = (end.saturating_sub(start) as f64 / 1e7).max(0.);
    let offset = pos.saturating_sub(start) as f64 / 1e7 + elapsed.max(0.) * rate;
    (length, offset.clamp(0., length))
}
impl ffi::Media {
    fn start(mut self: Pin<&mut Self>) {
        self.as_mut().rust_mut().stopped = false;
        self.as_mut().publish(json!({}));
        let thread = self.qt_thread();
        self.rust_mut().worker.submit(move || {
            let _apt = win::Apartment::mta();
            match Manager::RequestAsync().and_then(|op| op.join()) {
                Ok(m) => {
                    let _ = thread.queue(move |mut s| {
                        if !s.stopped {
                            s.as_mut().rust_mut().manager = Some(m);
                            let _ = s.update("sessions");
                        }
                    });
                }
                Err(e) => eprintln!("SMTC unavailable: {e}"),
            }
        });
    }
    fn stop(self: Pin<&mut Self>) {
        let mut s = self.rust_mut();
        s.stopped = true;
        s.detach();
        s.generation += 1;
        s.sessions.clear();
        s.manager = None;
        s.session = None;
        ffi::setCover(&QImage::default());
    }
    fn publish(mut self: Pin<&mut Self>, values: Value) {
        let data = if self.values.is_object() {
            merge(self.values.clone(), &values)
        } else {
            values
        };
        if self.values == data {
            return;
        }
        let map = crate::config::ffi::mapFromJson(&QString::from(data.to_string()));
        self.as_mut().rust_mut().values = data;
        self.as_mut().set_data(map);
        self.changed()
    }
    fn update(mut self: Pin<&mut Self>, mut event: &'static str) -> Result<()> {
        let Some(manager) = self.manager.clone() else {
            return Ok(());
        };
        if event == "sessions" {
            self.as_mut().rust_mut().detach();
            macro_rules! listen {
                ($obj:expr,$ty:ty,$args:ty,$method:ident,$remove:ident,$event:literal) => {{
                    let thread = self.qt_thread();
                    let callback = TypedEventHandler::<$ty, $args>::new(move |_, _| {
                        let _ = thread.queue(|s| {
                            let _ = s.update($event);
                        });
                        Ok(())
                    });
                    if let Ok(token) = $obj.$method(&callback) {
                        let obj = $obj.clone();
                        self.as_mut()
                            .rust_mut()
                            .subscriptions
                            .push(Box::new(move || {
                                let _ = obj.$remove(token);
                            }));
                    }
                }};
            }
            listen!(
                manager,
                Manager,
                SessionsChangedEventArgs,
                SessionsChanged,
                RemoveSessionsChanged,
                "sessions"
            );
            let sessions = manager.GetSessions()?.into_iter().collect::<Vec<_>>();
            for item in &sessions {
                listen!(
                    item,
                    Session,
                    PlaybackInfoChangedEventArgs,
                    PlaybackInfoChanged,
                    RemovePlaybackInfoChanged,
                    "playback"
                );
                listen!(
                    item,
                    Session,
                    MediaPropertiesChangedEventArgs,
                    MediaPropertiesChanged,
                    RemoveMediaPropertiesChanged,
                    "track"
                );
                listen!(
                    item,
                    Session,
                    TimelinePropertiesChangedEventArgs,
                    TimelinePropertiesChanged,
                    RemoveTimelinePropertiesChanged,
                    "timeline"
                );
            }
            self.as_mut().rust_mut().sessions = sessions;
        }
        let mut pick = None;
        for session in &self.sessions {
            let info = session.GetPlaybackInfo()?;
            let playing = info.PlaybackStatus()? == Status::Playing;
            if pick.is_none() || playing {
                pick = Some((session.clone(), info, playing))
            }
            if playing {
                break;
            }
        }
        if self.session.as_ref() != pick.as_ref().map(|p| &p.0) {
            event = "track";
            {
                let mut s = self.as_mut().rust_mut();
                s.session = pick.as_ref().map(|p| p.0.clone());
                s.generation += 1;
                s.values = Value::Null;
            }
            ffi::setCover(&QImage::default());
            self.as_mut().publish(json!({}));
        }
        let Some((selected, info, playing)) = pick else {
            self.set_position(0.);
            return Ok(());
        };
        let name = selected.SourceAppUserModelId()?.to_string();
        let base = Path::new(name.rsplit('!').next().unwrap_or_default())
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or_default();
        let controls = info.Controls()?;
        self.as_mut().publish(json!({"identity":base.strip_suffix(".exe").unwrap_or(base),"playing":playing,
 "canTogglePlaying":controls.IsPlayPauseToggleEnabled()? || if playing{controls.IsPauseEnabled()?}else{controls.IsPlayEnabled()?},
 "canGoNext":controls.IsNextEnabled()?,"canGoPrevious":controls.IsPreviousEnabled()?,"canSeek":controls.IsPlaybackPositionEnabled()?}));
        let _ = self.as_mut().timeline(Some(info));
        if event == "track" {
            self.as_mut().rust_mut().generation += 1;
            let generation = self.generation;
            let thread = self.qt_thread();
            self.rust_mut().worker.submit(move || {
                let _apt = win::Apartment::mta();
                let Ok(meta) = selected
                    .TryGetMediaPropertiesAsync()
                    .and_then(|op| op.join())
                else {
                    return;
                };
                let data = json!({
                    "title":meta.Title().unwrap_or_default().to_string(),
                    "artist":meta.Artist().unwrap_or_default().to_string(),
                    "album":meta.AlbumTitle().unwrap_or_default().to_string(),"art":""
                });
                let _ = thread.queue(move |s| {
                    if s.generation == generation {
                        ffi::setCover(&QImage::default());
                        s.publish(data);
                    }
                });
                let Ok(cover) = meta.Thumbnail().and_then(artwork) else {
                    return;
                };
                if !cover.is_null() {
                    let _ = thread.queue(move |s| {
                        if s.generation == generation {
                            ffi::setCover(&cover);
                            s.publish(json!({"art":format!("image://mediaart/{generation}")}));
                        }
                    });
                }
            });
        }
        Ok(())
    }
    fn timeline(mut self: Pin<&mut Self>, info: Option<Info>) -> Result<()> {
        let Some(session) = self.session.as_ref() else {
            return Ok(());
        };
        let line = session.GetTimelineProperties()?;
        let (start, end) = (line.StartTime()?.Duration, line.EndTime()?.Duration);
        let (elapsed, rate) = if self.values["playing"] == true && end > start {
            let info = match info {
                Some(v) => v,
                None => session.GetPlaybackInfo()?,
            };
            let rate = info
                .PlaybackRate()
                .and_then(|v| v.Value())
                .ok()
                .filter(|rate| rate.is_finite() && *rate > 0.)
                .unwrap_or(1.);
            let now = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_secs_f64();
            (
                now - (line.LastUpdatedTime()?.UniversalTime - 116444736000000000) as f64 / 1e7,
                rate,
            )
        } else {
            (0., 1.)
        };
        let (length, pos) = position(start, end, line.Position()?.Duration, elapsed, rate);
        if self.values["length"].as_f64() != Some(length)
            || self.values["playbackRate"].as_f64() != Some(rate)
        {
            self.as_mut().publish(json!({"length":length,"playbackRate":rate}))
        }
        self.set_position(pos);
        Ok(())
    }
    fn tick(self: Pin<&mut Self>) {
        let _ = self.timeline(None);
    }
    fn command(mut self: Pin<&mut Self>, action: &QString, seconds: f64) {
        if self.as_mut().send(&action.to_string(), seconds).is_err() {
            let _ = self.update("sessions");
        }
    }
    fn send(mut self: Pin<&mut Self>, action: &str, seconds: f64) -> Result<()> {
        let Some(session) = self.session.clone() else {
            return Ok(());
        };
        let c = session.GetPlaybackInfo()?.Controls()?;
        let playing = self.values["playing"] == true;
        let length = self.values["length"].as_f64().unwrap_or_default();
        let op = match action {
            "toggle" if c.IsPlayPauseToggleEnabled()? => session.TryTogglePlayPauseAsync()?,
            "toggle" if playing && c.IsPauseEnabled()? => session.TryPauseAsync()?,
            "toggle" if !playing && c.IsPlayEnabled()? => session.TryPlayAsync()?,
            "next" if c.IsNextEnabled()? => session.TrySkipNextAsync()?,
            "prev" if c.IsPreviousEnabled()? => session.TrySkipPreviousAsync()?,
            "seek" if c.IsPlaybackPositionEnabled()? && length > 0. => {
                let start = session.GetTimelineProperties()?.StartTime()?.Duration as f64 / 1e7;
                let to = seconds.clamp(0., length);
                let op = session
                    .TryChangePlaybackPositionAsync(((start + to) * 1e7).round_ties_even() as _)?;
                self.as_mut().set_position(to);
                op
            }
            _ => return Ok(()),
        };
        let thread = self.qt_thread();
        self.rust_mut().worker.submit(move || {
            let _apt = win::Apartment::mta();
            if !op.join().unwrap_or(false) {
                let _ = thread.queue(|s| s.tick());
            }
        });
        Ok(())
    }
    fn lyrics(
        self: Pin<&mut Self>,
        key: &QString,
        artist: &QString,
        title: &QString,
        album: &QString,
        duration: i32,
    ) {
        let thread = self.qt_thread();
        let rice = self.store.root.clone();
        let [key, a, t, b] = [key, artist, title, album].map(ToString::to_string);
        self.rust_mut().lyrics_worker.submit(move || {
            let result = crate::lyrics::lookup(&rice, &a, &t, &b, duration);
            let _ = thread.queue(move |s| {
                if !s.stopped {
                    s.lyrics_ready(QString::from(key), QString::from(result.to_string()))
                }
            });
        });
    }
}
#[test]
fn bounds() {
    assert_eq!(position(10000000, 41000000, 20000000, 1., 1.5), (3.1, 2.5));
    assert_eq!(position(10000000, 41000000, 20000000, 20., 1.), (3.1, 3.1));
    assert_eq!(position(10000000, 10000000, 0, -1., 1.), (0., 0.));
}
