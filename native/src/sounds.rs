//! backend/audio.py, settings.py and bin/rice-sound. Scale the PCM buffer only.
use crate::{store::DEFAULTS, worker::Worker};
use std::{path::PathBuf, sync::OnceLock};
use windows_sys::Win32::Media::Audio::{PlaySoundW, SND_MEMORY, SND_NODEFAULT};
pub static ROOT: OnceLock<PathBuf> = OnceLock::new();
pub(crate) fn effect(worker: &mut Worker, pack: &str, event: &str, volume: i32, intro: bool) {
    if !(1..=100).contains(&volume)
        || !DEFAULTS["packs"]
            .as_array()
            .unwrap()
            .iter()
            .any(|v| v == pack)
    {
        return;
    }
    let path = if intro && event == "intro/tip" {
        event.to_owned()
    } else {
        if !event.bytes().all(|b| b.is_ascii_alphabetic() || b == b'-')
            || !event.bytes().any(|b| b.is_ascii_alphabetic())
        {
            return;
        }
        format!("{pack}/{event}")
    };
    play(worker, &path, volume as f64 / 100.);
}
pub(crate) fn notify(worker: &mut Worker, name: &str, volume: i32) -> bool {
    if volume <= 0
        || !matches!(
            name,
            "glass"
                | "droplet"
                | "chime"
                | "bubble"
                | "marimba"
                | "aurora"
                | "ping"
                | "harp"
                | "keys"
                | "ripple"
        )
    {
        return false;
    }
    play(worker, name, (volume.min(100) as f64 / 100.).powf(1.7))
}
fn scale(bytes: &mut [u8], gain: f64) -> Option<()> {
    if bytes.get(..4)? != b"RIFF" || bytes.get(8..12)? != b"WAVE" {
        return None;
    }
    let mut pcm = false;
    let mut pos = 12;
    while pos + 8 <= bytes.len() {
        let tag = &bytes[pos..pos + 4];
        let size = u32::from_le_bytes(bytes[pos + 4..pos + 8].try_into().ok()?) as usize;
        pos += 8;
        if tag == b"fmt " {
            pcm = size >= 16
                && bytes.get(pos..pos + 2)? == [1, 0]
                && bytes.get(pos + 14..pos + 16)? == [16, 0]
        }
        if tag == b"data" && pcm {
            for pair in bytes.get_mut(pos..pos + size)?.as_chunks_mut::<2>().0 {
                let v = i16::from_le_bytes([pair[0], pair[1]]);
                pair.copy_from_slice(&((v as f64 * gain).round_ties_even() as i16).to_le_bytes());
            }
            return Some(());
        }
        pos += size + size % 2;
    }
    None
}
fn play(worker: &mut Worker, event: &str, gain: f64) -> bool {
    if cfg!(any(test, feature = "ui-tests")) {
        return false;
    }
    let Some(root) = ROOT.get() else { return false };
    let file = root.join(format!("{event}.wav"));
    worker.submit(move || {
        let Ok(mut bytes) = std::fs::read(file) else {
            return;
        };
        if scale(&mut bytes, gain).is_some() {
            unsafe {
                PlaySoundW(
                    bytes.as_ptr().cast(),
                    std::ptr::null_mut(),
                    SND_MEMORY | SND_NODEFAULT,
                );
            }
        }
    })
}
#[test]
fn supplied_pcm() {
    let mut files =
        vec![PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../ponieshell/qml/sounds")];
    let mut count = 0;
    while let Some(file) = files.pop() {
        if file.is_dir() {
            files.extend(std::fs::read_dir(file).unwrap().flatten().map(|e| e.path()));
        } else if file.extension().is_some_and(|s| s == "wav") {
            let mut bytes = std::fs::read(&file).unwrap();
            assert!(scale(&mut bytes, 0.45).is_some(), "{file:?}");
            count += 1;
        }
    }
    assert!(count >= 10)
}
