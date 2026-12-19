//! RecorderPage.qml @ f311fd2. D3D11 desktop duplication -> NVENC.
//! Native resolution stays on the GPU. Only downscaling reads frames back.
use crate::{spectrum::Mix, win};
use serde_json::Value;
use std::{
    io::{Read, Seek, Write},
    os::windows::process::CommandExt,
    path::PathBuf,
    process::{Command, Stdio},
    sync::mpsc::{self, Receiver, RecvTimeoutError},
    time::{Duration, Instant, SystemTime},
};
use windows::Win32::{Media::Audio::*, System::Com::*};
use windows_sys::Win32::UI::WindowsAndMessaging::{GetSystemMetrics, SM_CXSCREEN, SM_CYSCREEN};

pub fn folder() -> PathBuf {
    #[cfg(feature = "ui-tests")]
    if let Some(out) = std::env::var_os("PONIE_TEST_OUTPUT") {
        return PathBuf::from(out).join("Recordings");
    }
    PathBuf::from(crate::config::ffi::moviesFolder().to_string()).join("PonieShell/Recordings")
}
pub struct Options {
    dir: PathBuf,
    size: (i32, i32),
    config: Value,
    #[cfg(test)]
    region: Option<(i32, i32)>,
}
pub fn options() -> Options {
    Options {
        dir: folder(),
        size: unsafe { (GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN)) },
        config: crate::workspace_tools::record_options(),
        #[cfg(test)]
        region: None,
    }
}
fn encoder() -> Result<PathBuf, String> {
    let file = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|p| p.join("tools/ffmpeg.exe")))
        .filter(|p| p.is_file())
        .or_else(|| {
            std::env::var_os("LOCALAPPDATA")
                .map(|p| PathBuf::from(p).join("PonieShell/tools/ffmpeg.exe"))
                .filter(|p| p.is_file())
        });
    file.ok_or_else(|| {
        "Install FFmpeg with ddagrab and h264_nvenc in %LOCALAPPDATA%\\PonieShell\\tools".into()
    })
}
// rice-hotcorner::video_args @ f311fd2. Match FFmpeg scale=-2:H
// (nearest even width) for the bitrate, without cropping the capture.
fn output_size(config: &Value, w: i32, h: i32) -> (i32, i32) {
    let height = match config["rec_res"].as_str() {
        Some("1440") => 1440,
        Some("1080") => 1080,
        Some("720") => 720,
        _ => return (w, h),
    };
    if height >= h {
        return (w, h);
    }
    let width = (w as f64 * height as f64 / (2. * h as f64)).round() as i32 * 2;
    (width, height)
}

fn bitrate(config: &Value, w: i32, h: i32, fps: i32) -> u64 {
    let mbps = match config["rec_quality"].as_str() {
        Some("best") => 35.,
        Some("balanced") => 9.,
        Some("small") => 4.5,
        _ => 18.,
    };
    (mbps * 1e6 * w as f64 * h as f64 / (1920. * 1080.) * (0.55 + 0.45 * fps as f64 / 60.)).round()
        as u64
}
type Format = (&'static str, u32, usize, usize);
fn audio(
    mic: bool,
    ready: mpsc::Sender<Format>,
    input: Receiver<std::process::ChildStdin>,
    stop: Receiver<()>,
) -> windows::core::Result<()> {
    let _apt = win::Apartment::mta();
    unsafe {
        let devices: IMMDeviceEnumerator =
            CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_INPROC_SERVER)?;
        let client: IAudioClient = devices
            .GetDefaultAudioEndpoint(if mic { eCapture } else { eRender }, eMultimedia)?
            .Activate(CLSCTX_ALL, None)?;
        let fmt = client.GetMixFormat()?;
        let mix = Mix::read(fmt);
        let init = client.Initialize(
            AUDCLNT_SHAREMODE_SHARED,
            if mic { 0 } else { AUDCLNT_STREAMFLAGS_LOOPBACK },
            10000000,
            0,
            fmt,
            None,
        );
        CoTaskMemFree(Some(fmt.cast()));
        init?;
        let Some(mix) = mix else { return Ok(()) };
        let capture: IAudioCaptureClient = client.GetService()?;
        let (_, rate, _, stride) = mix.pcm();
        let _ = ready.send(mix.pcm());
        let Ok(mut out) = input.recv() else {
            return Ok(());
        };
        client.Start()?;
        let now = Instant::now();
        let mut written = 0usize;
        let mut bytes = Vec::new();
        while matches!(
            stop.recv_timeout(Duration::from_millis(10)),
            Err(RecvTimeoutError::Timeout)
        ) {
            bytes.clear();
            while capture.GetNextPacketSize()? > 0 {
                let (mut p, mut count, mut flags) = (std::ptr::null_mut(), 0, 0);
                capture.GetBuffer(&mut p, &mut count, &mut flags, None, None)?;
                let len = count as usize * stride;
                if cfg!(feature = "ui-tests")
                    || p.is_null()
                    || flags & AUDCLNT_BUFFERFLAGS_SILENT.0 as u32 != 0
                {
                    bytes.resize(bytes.len() + len, 0)
                } else {
                    bytes.extend_from_slice(std::slice::from_raw_parts(p, len))
                }
                capture.ReleaseBuffer(count)?;
                if count == 0 {
                    break;
                }
            }
            // Render endpoints stop producing packets during silence.
            let due = (now.elapsed().as_secs_f64() * rate as f64) as usize;
            let missing = due.saturating_sub(written + bytes.len() / stride);
            if missing > rate as usize / 20 {
                bytes.resize(bytes.len() + missing.min(rate as usize) * stride, 0)
            }
            if out.write_all(&bytes).is_err() {
                break;
            }
            written += bytes.len() / stride;
        }
        client.Stop()
    }
}
pub fn record(stop: Receiver<()>, opt: Options, started: impl FnOnce(f64)) -> Result<String, String> {
    let (w, h) = opt.size;
    let config = &opt.config;
    let fps = if config["rec_fps"] == "30" { 30 } else { 60 };
    let mic = config["rec_mic"] == true;
    let sound = mic || config["rec_sound"] != false;
    let mut filter =
        format!("ddagrab=output_idx=0:framerate={fps}:draw_mouse=1:video_size={w}x{h}");
    #[cfg(test)]
    if let Some((x, y)) = opt.region {
        filter.push_str(&format!(":offset_x={x}:offset_y={y}"));
    }
    filter.push_str(":output_fmt=8bit");
    let mut c = Command::new(encoder()?);
    // The isolated UI build drives the actual stop buttons and PCM pipe
    // without saving desktop pixels or samples from the user's audio devices.
    #[cfg(feature = "ui-tests")]
    {
        filter = format!("testsrc2=size={w}x{h}:rate={fps}");
        c.arg("-re");
    }
    c.creation_flags(0x08000000).args([
        "-hide_banner",
        "-loglevel",
        "error",
        "-nostats",
        "-n",
        "-f",
        "lavfi",
        "-i",
        &filter,
    ]);
    let (input, pipe) = mpsc::channel();
    let (end, done) = mpsc::channel();
    let mut audio_worker = None;
    if sound {
        let (tx, rx) = mpsc::channel();
        audio_worker = Some(std::thread::spawn(move || audio(mic, tx, pipe, done)));
        let (fmt, rate, ch, _) = rx
            .recv_timeout(Duration::from_secs(3))
            .map_err(|_| "WASAPI unavailable")?;
        c.args([
            "-nostdin",
            "-thread_queue_size",
            "512",
            "-probesize",
            "32",
            "-analyzeduration",
            "0",
            "-f",
            fmt,
            "-ar",
            &rate.to_string(),
            "-ac",
            &ch.to_string(),
            "-i",
            "pipe:0",
            "-shortest",
            "-c:a",
            "aac",
            "-ac",
            "2",
            "-b:a",
            "160k",
        ]);
    }
    let (out_w, out_h) = output_size(config, w, h);
    if out_h < h {
        // ddagrab supplies D3D11 textures. The UI test source is already in RAM.
        let input = if cfg!(feature = "ui-tests") {
            ""
        } else {
            "hwdownload,format=bgra,"
        };
        c.arg("-vf")
            .arg(format!("{input}scale=-2:{out_h}:flags=lanczos,format=yuv420p"));
    }
    video_args(&mut c, bitrate(config, out_w, out_h, fps), fps);
    std::fs::create_dir_all(&opt.dir).map_err(|e| e.to_string())?;
    let stamp = SystemTime::now()
        .duration_since(SystemTime::UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    let file = opt.dir.join(format!("PonieShell-{stamp}.mp4"));
    // As in run_ffmpeg, diagnostics must not fill a pipe while we wait for EOF.
    let mut log = tempfile::tempfile().map_err(|e| e.to_string())?;
    let mut child = c
        .arg(&file)
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(log.try_clone().map_err(|e| e.to_string())?)
        .spawn()
        .map_err(|e| e.to_string())?;
    let mut stdin = child.stdin.take();
    if sound {
        let _ = input.send(stdin.take().unwrap());
    }
    // Like REC_INFO in rice-hotcorner, count from the encoder start, not
    // from the button press. Windows may take a while to open the output.
    let mut started = Some(started);
    let mut requested = false;
    while child.try_wait().map_err(|e| e.to_string())?.is_none() {
        if let Some(notify) = started.take() {
            match file.metadata() {
                Ok(meta) => {
                    let created = meta.created().unwrap_or_else(|_| SystemTime::now());
                    let elapsed = created.duration_since(SystemTime::UNIX_EPOCH).unwrap_or_default();
                    notify(elapsed.as_secs_f64());
                }
                Err(_) => started = Some(notify),
            }
        }
        if !matches!(
            stop.recv_timeout(Duration::from_millis(100)),
            Err(RecvTimeoutError::Timeout)
        ) {
            requested = true;
            break;
        }
    }
    // With WASAPI, EOF on the PCM input ends -shortest. Only a silent
    // recording accepts the interactive quit command on stdin.
    let _ = end.send(());
    if let Some(mut pipe) = stdin {
        let _ = pipe.write_all(b"q\n");
    }
    let wait = Instant::now();
    let mut timed_out = false;
    while child.try_wait().map_err(|e| e.to_string())?.is_none() {
        if wait.elapsed() > Duration::from_secs(6) {
            timed_out = true;
            let _ = child.kill();
            break;
        }
        std::thread::sleep(Duration::from_millis(25));
    }
    let status = child.wait().map_err(|e| e.to_string())?;
    if let Some(worker) = audio_worker {
        let _ = worker.join();
    }
    if timed_out {
        return Err("FFmpeg timed out while finishing the recording".into());
    }
    if !status.success() || !requested || file.metadata().map_or(true, |m| m.len() < 1024) {
        let mut bytes = Vec::new();
        log.rewind()
            .and_then(|_| log.take(65536).read_to_end(&mut bytes))
            .map_err(|e| e.to_string())?;
        return Err(String::from_utf8_lossy(&bytes)
            .lines()
            .next()
            .unwrap_or("Encoder stopped unexpectedly")
            .chars()
            .take(240)
            .collect());
    }
    Ok(file.to_string_lossy().into_owned())
}

fn video_args(c: &mut Command, rate: u64, fps: i32) {
    // rice-hotcorner video_args uses the selected output rate. With live
    // PCM and -shortest, delayed/reordered NVENC frames can stall both inputs.
    c.args([
        "-fps_mode",
        "cfr",
        "-r",
        &fps.to_string(),
        "-c:v",
        "h264_nvenc",
        "-preset",
        "p4",
        "-tune",
        "hq",
        "-bf",
        "0",
        "-delay",
        "0",
        "-b:v",
        &rate.to_string(),
        "-g",
        &(fps * 2).to_string(),
        "-movflags",
        "+frag_keyframe+empty_moov",
    ]);
}
// rice-hotcorner @ f311fd2: rec-strip, rec-trim and gif. Work only on the
// current recording and never overwrite the source or an earlier export.
pub fn valid_file(file: &std::path::Path, dir: &std::path::Path) -> bool {
    file.parent() == Some(dir)
        && file.extension().is_some_and(|ext| ext == "mp4")
        && file
            .file_name()
            .is_some_and(|name| name.to_string_lossy().starts_with("PonieShell-"))
        && file.symlink_metadata().is_ok_and(|m| m.is_file())
}

type Lifetime = std::sync::Weak<()>;

fn ffmpeg() -> Result<Command, String> {
    let mut c = Command::new(encoder()?);
    c.creation_flags(0x08000000)
        .args(["-nostdin", "-hide_banner", "-nostats"]);
    Ok(c)
}

// Keep diagnostics off the pipe while waiting, including during long encodes.
fn run_ffmpeg(cmd: &mut Command, limit: u64, owner: &Lifetime) -> Result<String, String> {
    use std::io::{Read, Seek};
    if owner.strong_count() == 0 {
        return Err("Shell closed".into());
    }
    let mut log = tempfile::tempfile().map_err(|e| e.to_string())?;
    let mut child = cmd
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(log.try_clone().map_err(|e| e.to_string())?)
        .spawn()
        .map_err(|e| e.to_string())?;
    let start = Instant::now();
    let status = loop {
        if let Ok(Some(status)) = child.try_wait() {
            break status;
        }
        if owner.strong_count() == 0 || start.elapsed() >= Duration::from_secs(limit) {
            let _ = child.kill();
            let _ = child.wait();
            return Err("FFmpeg interrupted or timed out".into());
        }
        std::thread::sleep(Duration::from_millis(25));
    };
    let mut bytes = vec![];
    log.rewind()
        .and_then(|_| log.take(65536).read_to_end(&mut bytes))
        .map_err(|e| e.to_string())?;
    let text = String::from_utf8_lossy(&bytes);
    if !status.success() {
        return Err(text
            .lines()
            .next()
            .unwrap_or("FFmpeg failed")
            .chars()
            .take(200)
            .collect());
    }
    Ok(text.into_owned())
}

fn duration(log: &str) -> Option<f64> {
    let time = log
        .lines()
        .find_map(|line| line.trim().strip_prefix("Duration: "))?;
    let mut parts = time.split(',').next()?.split(':');
    let h: u32 = parts.next()?.parse().ok()?;
    let m: u32 = parts.next()?.parse().ok()?;
    let s: f64 = parts.next()?.parse().ok()?;
    let total = f64::from(h) * 3600.0 + f64::from(m) * 60.0 + s;
    (total.is_finite() && total > 0.).then_some(total)
}

fn jpeg(path: &std::path::Path) -> Option<String> {
    use base64::Engine;
    let bytes = std::fs::read(path).ok()?;
    (!bytes.is_empty()).then(|| {
        format!(
            "data:image/jpeg;base64,{}",
            base64::engine::general_purpose::STANDARD.encode(bytes)
        )
    })
}

pub fn preview(
    file: &std::path::Path,
    owner: Lifetime,
    ready: impl FnOnce(Value),
) -> Result<Value, String> {
    let tmp = tempfile::tempdir().map_err(|e| e.to_string())?;
    let thumb = tmp.path().join("thumb.jpg");
    let mut sec = 0.0;
    // The bundled FFmpeg prints container duration when opening the input.
    for at in ["1", "0"] {
        let text = run_ffmpeg(
            ffmpeg()?
                .args(["-y", "-ss", at, "-i"])
                .arg(file)
                .args(["-frames:v", "1", "-vf", "scale=360:-2"])
                .arg(&thumb),
            15,
            &owner,
        )?;
        sec = duration(&text).unwrap_or_default();
        if thumb.metadata().is_ok_and(|m| m.len() > 0) {
            break;
        }
    }
    let mb = file.metadata().map_err(|e| e.to_string())?.len() as f64 / 1048576.;
    let mut info = serde_json::json!({
        "sec":sec, "mb":(mb*10.).round()/10., "thumb":jpeg(&thumb).unwrap_or_default(),
        "frames":[], "ffmpeg":true
    });
    if sec >= 0.5 {
        // Show the preview without waiting for the full strip on long recordings.
        ready(info.clone());
        let filter = format!("fps=10/{:.3},scale=192:-2", sec.max(0.5));
        let mut c = ffmpeg()?;
        c.args(["-loglevel", "error", "-i"])
            .arg(file)
            .args(["-vf", &filter, "-frames:v", "10"])
            .arg(tmp.path().join("f%02d.jpg"));
        if run_ffmpeg(&mut c, 60, &owner).is_ok() {
            info["frames"] = Value::from((1..=10)
                .filter_map(|i| jpeg(&tmp.path().join(format!("f{i:02}.jpg"))))
                .collect::<Vec<_>>());
        }
    }
    Ok(info)
}

pub fn export(
    file: &std::path::Path,
    gif: bool,
    a: f64,
    b: f64,
    owner: Lifetime,
) -> Result<PathBuf, String> {
    let cut = !gif || a != 0. || b != 0.;
    if cut && !(a.is_finite() && b.is_finite() && a >= 0. && b - a >= 0.3) {
        return Err("Invalid recording range".into());
    }
    let dir = file.parent().ok_or("Missing recording folder")?;
    let mut time = unsafe { std::mem::zeroed() };
    unsafe { windows_sys::Win32::System::SystemInformation::GetLocalTime(&mut time) };
    let stamp = format!("{:02}{:02}{:02}", time.wHour, time.wMinute, time.wSecond);
    let ext = if gif { "gif" } else { "mp4" };
    let stem = file
        .file_stem()
        .ok_or("Missing file name")?
        .to_string_lossy();
    let name = if !gif {
        format!("{stem}_cut-{stamp}")
    } else if cut {
        format!("{stem}_{stamp}")
    } else {
        stem.to_string()
    };
    let tmp = tempfile::Builder::new()
        .suffix(&format!(".part.{ext}"))
        .tempfile_in(dir)
        .map_err(|e| e.to_string())?
        .into_temp_path();
    let mut c = ffmpeg()?;
    c.args(["-y", "-loglevel", "error"]);
    if cut {
        c.args(["-ss", &format!("{a:.2}"), "-to", &format!("{b:.2}")]);
    }
    c.arg("-i").arg(file);
    if gif {
        c.args(["-vf","fps=15,scale='min(960,iw)':-2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle","-loop","0"]);
    } else {
        c.args([
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-crf",
            "20",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-movflags",
            "+faststart",
        ]);
    }
    run_ffmpeg(c.arg(&tmp), if gif { 1800 } else { 3600 }, &owner)?;
    if !tmp.metadata().is_ok_and(|m| m.len() > 0) {
        return Err("Empty output".into());
    }
    let mut out = dir.join(format!("{name}.{ext}"));
    if out.exists() {
        out = dir.join(format!(
            "{name}_{}.{ext}",
            SystemTime::now()
                .duration_since(SystemTime::UNIX_EPOCH)
                .unwrap_or_default()
                .as_millis()
        ));
    }
    tmp.persist_noclobber(&out).map_err(|e| e.to_string())?;
    Ok(out)
}


#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn recording_card_inputs() {
        assert_eq!(
            duration("  Duration: 01:02:03.25, start: 0.0"),
            Some(3723.25)
        );
        assert_eq!(duration("  Duration: N/A, start: 0.0"), None);
        let dir = tempfile::tempdir().unwrap();
        let f = dir.path().join("PonieShell-1.mp4");
        std::fs::write(&f, b"test").unwrap();
        assert!(valid_file(&f, dir.path()));
        assert!(!valid_file(&f, &dir.path().join("other")));
        assert!(!valid_file(&f.with_extension("exe"), dir.path()));
        let life = std::sync::Arc::new(());
        for (a, b) in [(0., 0.2), (1., 0.), (-1., 2.), (f64::NAN, 1.)] {
            assert!(export(&f, false, a, b, std::sync::Arc::downgrade(&life)).is_err());
        }
    }

    #[test]
    fn recording_card_media() {
        let Some(sample) = std::env::var_os("PONIE_TEST_CARD_FILE") else {
            return;
        };
        let dir = tempfile::tempdir().unwrap();
        let f = dir.path().join("PonieShell-2.mp4");
        std::fs::copy(sample, &f).unwrap();
        let owner = std::sync::Arc::new(());
        let weak = std::sync::Arc::downgrade(&owner);
        let mut first = None;
        let info = preview(&f, weak.clone(), |data| first = Some(data)).unwrap();
        assert_eq!(first.unwrap()["thumb"], info["thumb"]);
        assert!(info["sec"].as_f64().unwrap() > 1.5);
        assert!(info["thumb"]
            .as_str()
            .unwrap()
            .starts_with("data:image/jpeg"));
        assert_eq!(info["frames"].as_array().unwrap().len(), 10);
        let clip = export(&f, false, 0.2, 1.3, weak.clone()).unwrap();
        let len = preview(&clip, weak.clone(), |_| {}).unwrap()["sec"]
            .as_f64()
            .unwrap();
        assert!((len - 1.1).abs() < 0.15);
        for (a, b) in [(0., 0.), (0.2, 1.3)] {
            let gif = export(&f, true, a, b, weak.clone()).unwrap();
            assert!(std::fs::read(&gif).unwrap().starts_with(b"GIF8"));
        }
        let before = std::fs::read(f.with_extension("gif")).unwrap();
        let next = export(&f, true, 0., 0., weak.clone()).unwrap();
        assert_ne!(next, f.with_extension("gif"));
        assert_eq!(before, std::fs::read(f.with_extension("gif")).unwrap());
        drop(owner);
        assert!(export(&f, false, 0., 1., weak).is_err());
    }

    #[test]
    fn recorder_resolution_preserves_aspect_and_never_upscales() {
        let size = |res: &str, w, h| output_size(&serde_json::json!({"rec_res":res}), w, h);
        assert_eq!(output_size(&Value::Null, 3840, 2160), (3840, 2160));
        for res in ["native", "invalid", "0", "900"] {
            assert_eq!(size(res, 3840, 2160), (3840, 2160));
        }
        assert_eq!(size("1440", 3840, 2160), (2560, 1440));
        assert_eq!(size("1080", 3840, 2160), (1920, 1080));
        assert_eq!(size("720", 3840, 2160), (1280, 720));
        assert_eq!(size("1080", 3440, 1440), (2580, 1080));
        assert_eq!(size("720", 1366, 768), (1280, 720));
        assert_eq!(size("1440", 1920, 1080), (1920, 1080));
        assert_eq!(size("1080", 1920, 1080), (1920, 1080));
    }

    #[test]
    fn rate_matches_recorder_page() {
        assert_eq!(bitrate(&Value::Null, 1920, 1080, 60), 18_000_000);
        assert_eq!(
            bitrate(&serde_json::json!({"rec_quality":"small"}), 3840, 2160, 30),
            13_950_000
        );
    }
    #[test]
    #[ignore = "requires the bundled FFmpeg and NVENC"]
    fn audio_eof_finishes_live_video() {
        // An endless video source must stop when the audio stream ends.
        // No desktop, playback device, or microphone is needed for this test.
        let dir = tempfile::tempdir().unwrap();
        let owner = std::sync::Arc::new(());
        let weak = std::sync::Arc::downgrade(&owner);
        for fps in [30, 60] {
            let file = dir.path().join(format!("test-{fps}.mp4"));
            let mut c = ffmpeg().unwrap();
            c.args(["-re", "-f", "lavfi", "-i", &format!("testsrc2=s=640x360:r={fps}")])
                .args(["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo:d=2"])
                .args(["-shortest", "-c:a", "aac", "-b:a", "160k"]);
            video_args(&mut c, bitrate(&Value::Null, 640, 360, fps), fps);
            run_ffmpeg(c.arg(&file), 6, &weak).unwrap();
            let log = run_ffmpeg(
                ffmpeg().unwrap().arg("-i").arg(&file).args(["-f", "null", "-"]),
                6,
                &weak,
            )
            .unwrap();
            assert!((duration(&log).unwrap() - 2.).abs() < 0.1, "{log}");
            assert!(log.contains("Audio: aac") && log.contains(&format!("{fps} fps")), "{log}");
        }
    }
    #[test]
    fn isolated_region() {
        let Some(dir) = std::env::var_os("PONIE_TEST_RECORDER_DIR") else {
            return;
        };
        let (tx, rx) = mpsc::channel();
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_secs(4));
            let _ = tx.send(());
        });
        let result = record(
            rx,
            Options {
                dir: dir.into(),
                size: (640, 360),
                region: Some((640, 540)),
                config: serde_json::json!({"rec_sound":false}),
            },
            |_| {},
        );
        println!("{result:?}");
        assert!(result.is_ok());
    }
}
