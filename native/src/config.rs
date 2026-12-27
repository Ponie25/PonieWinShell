use crate::pacer::{new_pacer, FramePacer};
use crate::shortcuts;
use crate::store::Store;
use cxx_qt::CxxQtType;
use cxx_qt_lib::{QString, QVariant};
use serde_json::{json, Value};
use std::pin::Pin;

#[cxx_qt::bridge]
pub mod ffi {
    extern "Rust" {
        type FramePacer;
        fn request_settings(page: &QString) -> bool;
        fn command_path() -> QString;
        fn start_diagnostics(shell: bool);
        fn qt_diagnostic(message: &QString);
        fn new_pacer() -> Box<FramePacer>;
        fn configure(self: &mut FramePacer, fps: i32);
        fn delay(self: &mut FramePacer, id: usize) -> i32;
        fn forget(self: &mut FramePacer, id: usize);
    }
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
        include!("cxx-qt-lib/qvariant.h");
        type QVariant = cxx_qt_lib::QVariant;
        include!("ponieshell/src/runtime.h");
        fn run(qml: &QString, page: &QString, options: &QString) -> i32;
        fn asJson(v: &QVariant) -> QString;
        fn mapFromJson(text: &QString) -> QVariant;
        fn primaryDisplay() -> QVariant;
        fn osName() -> QString;
        fn kernelVersion() -> QString;
        fn qtVersion() -> QString;
        fn copyText(text: &QString);
        fn copyRecording(file: &QString);
        fn trashRecording(file: &QString) -> bool;
        fn picturesFolder() -> QString;
        fn moviesFolder() -> QString;
        fn desktopCursor() -> QVariant;
        fn parseKey(text: &QString) -> u32;
        fn editorFocused() -> bool;
        fn postEditorKey(key: u32, mods: u32);
        fn setEditor(item: &QVariant) -> bool;
    }

    extern "RustQt" {
        #[qobject]
        #[qproperty(QVariant, bar_config, cxx_name = "barConfig")]
        #[qproperty(QVariant, overview_config, cxx_name = "overviewConfig")]
        #[qproperty(QVariant, desktop_config, cxx_name = "desktopConfig")]
        #[qproperty(QVariant, palette_config, cxx_name = "paletteConfig")]
        #[qproperty(QVariant, fonts_config, cxx_name = "fontsConfig")]
        #[qproperty(QVariant, minimal_config, cxx_name = "minimalConfig")]
        #[qproperty(QVariant, effects_config, cxx_name = "effectsConfig")]
        #[qproperty(QVariant, settings_app_config, cxx_name = "settingsAppConfig")]
        #[qproperty(QVariant, windows_overrides, cxx_name = "windowsOverrides")]
        #[qproperty(QVariant, notify_config, cxx_name = "notifyConfig")]
        #[qproperty(QVariant, shadows_config, cxx_name = "shadowsConfig")]
        #[qproperty(QVariant, rofi_config, cxx_name = "rofiConfig")]
        #[qproperty(QVariant, sfx_config, cxx_name = "sfxConfig")]
        #[qproperty(QVariant, sound_config, cxx_name = "soundConfig")]
        #[qproperty(QVariant, cc_config, cxx_name = "ccConfig")]
        #[qproperty(QVariant, vibe_config, cxx_name = "vibeConfig")]
        #[qproperty(QVariant, region_config, cxx_name = "regionConfig")]
        #[qproperty(QVariant, weather_config, cxx_name = "weatherConfig")]
        #[qproperty(QVariant, panel_motion, cxx_name = "panelMotion")]
        #[qproperty(QVariant, primary_display, cxx_name = "primaryDisplay")]
        #[qproperty(QString, username, cxx_name = "username")]
        #[qproperty(QString, os_name, cxx_name = "osName")]
        #[qproperty(QString, accent_color, cxx_name = "accentColor")]
        #[qproperty(QString, vibe_accent, cxx_name = "vibeAccent")]
        #[qproperty(QString, color_mode, cxx_name = "colorMode")]
        #[qproperty(i32, animation_fps, READ, NOTIFY, cxx_name = "animationFps")]
        #[qproperty(QString, bar_config_json, cxx_name = "barConfigJson")]
        #[qproperty(QString, control_layout, cxx_name = "controlLayout")]
        #[qproperty(QVariant, power_modes, cxx_name = "powerModes")]
        #[qproperty(QVariant, profiles)]
        #[qproperty(QVariant, wallpapers)]
        #[qproperty(QVariant, focus_timer, cxx_name = "focusTimer")]
        #[qproperty(QVariant, system_info, cxx_name = "systemInfo")]
        #[qproperty(QVariant, care_stats, cxx_name = "careStats")]
        #[qproperty(QVariant, tools)]
        #[qproperty(bool, gaming)]
        #[qproperty(bool, recording)]
        #[qproperty(f64, record_since, cxx_name = "recordSince")]
        #[qproperty(bool, finalizing)]
        #[qproperty(QString, record_result, cxx_name = "recordResult")]
        #[qproperty(QVariant, layout_info, cxx_name = "layoutInfo")]
        #[qproperty(QString, tool_error, cxx_name = "toolError")]
        #[qproperty(QVariant, release_info, cxx_name = "releaseInfo")]
        #[qproperty(bool, update_watch, cxx_name = "updateWatch")]
        #[qproperty(bool, checking_release, cxx_name = "checkingRelease")]
        #[qproperty(bool, applying_release, cxx_name = "applyingRelease")]
        #[qproperty(QString, release_log, cxx_name = "releaseLog")]
        #[qproperty(QString, release_error, cxx_name = "releaseError")]
        #[qproperty(QString, shell_version, cxx_name = "shellVersion")]
        #[qproperty(QString, desktop_user, cxx_name = "desktopUser")]
        #[qproperty(QString, shortcuts)]
        #[qproperty(QString, weather_condition, cxx_name = "weatherCondition")]
        type Config = super::ConfigRust;
        #[qsignal]
        fn changed(self: Pin<&mut Config>, section: QString);
        #[qsignal]
        fn failed(self: Pin<&mut Config>, message: QString);
        #[qsignal]
        #[cxx_name = "configChanged"]
        fn config_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "barChanged"]
        fn bar_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "desktopChanged"]
        fn desktop_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "widgetFilesChanged"]
        fn widget_files_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "paletteChanged"]
        fn palette_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "fontsChanged"]
        fn fonts_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "hyprChanged"]
        fn hypr_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "overviewChanged"]
        fn overview_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "minimalChanged"]
        fn minimal_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "regionChanged"]
        fn region_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "effectsChanged"]
        fn effects_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "shadowsChanged"]
        fn shadows_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "settingsAppChanged"]
        fn settings_app_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "windowsChanged"]
        fn windows_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "displayChanged"]
        fn display_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "notifyChanged"]
        fn notify_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "sfxChanged"]
        fn sfx_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "soundChanged"]
        fn sound_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "ccChanged"]
        fn cc_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "rofiChanged"]
        fn rofi_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "controlCenterChanged"]
        fn control_center_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "weatherChanged"]
        fn weather_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "forecastChanged"]
        fn forecast_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "vibeChanged"]
        fn vibe_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "lyricsChanged"]
        fn lyrics_changed(self: Pin<&mut Config>);
        #[qsignal]
        #[cxx_name = "panelCommand"]
        fn panel_command(self: Pin<&mut Config>, name: QString, line: QString);
        #[qsignal]
        #[cxx_name = "panelRequested"]
        fn panel_requested(self: Pin<&mut Config>, name: QString);
        #[qsignal]
        #[cxx_name = "captureRequested"]
        fn capture_requested(self: Pin<&mut Config>, full: bool);
        #[qsignal]
        #[cxx_name = "barPopup"]
        fn bar_popup(self: Pin<&mut Config>, line: QString);
        #[qsignal]
        #[cxx_name = "settingsRequested"]
        fn settings_requested(self: Pin<&mut Config>, page: QString);
        #[qinvokable]
        #[cxx_name = "openSettings"]
        fn open_settings(self: Pin<&mut Config>, page: &QString);
        #[qinvokable]
        #[cxx_name = "sampleCare"]
        fn sample_care(self: Pin<&mut Config>);
        #[qinvokable]
        #[cxx_name = "checkUpdates"]
        fn check_updates(self: Pin<&mut Config>, mode: i32);
        #[qinvokable]
        #[cxx_name = "installRelease"]
        fn install_release(self: Pin<&mut Config>);
        #[qinvokable]
        #[cxx_name = "watchUpdates"]
        fn watch_updates(self: Pin<&mut Config>, enabled: bool) -> bool;
        #[qinvokable]
        #[cxx_name = "markNotified"]
        fn mark_notified(self: &Config);
        #[qsignal]
        #[cxx_name = "updateAvailable"]
        fn update_available(self: Pin<&mut Config>, version: QString);
        #[qsignal]
        #[cxx_name = "updateReady"]
        fn update_ready(self: Pin<&mut Config>);
        #[qinvokable]
        #[cxx_name = "runAction"]
        fn run_action(self: Pin<&mut Config>, action: &QString);
        #[qinvokable]
        #[cxx_name = "refreshLayout"]
        fn refresh_layout(self: Pin<&mut Config>);
        #[qinvokable]
        #[cxx_name = "cursorState"]
        fn cursor_state(self: &Config) -> QVariant;
        #[qinvokable]
        #[cxx_name = "applyCursor"]
        fn apply_cursor(self: Pin<&mut Config>, theme: &QString, size: i32) -> bool;
        #[qinvokable]
        fn restore_cursor(self: Pin<&mut Config>);
        #[qinvokable]
        #[cxx_name = "cursorPosition"]
        fn cursor_position(self: &Config) -> QVariant;
        #[qinvokable]
        #[cxx_name = "toggleRecord"]
        fn toggle_record(self: Pin<&mut Config>);
        #[qinvokable]
        #[cxx_name = "recordFolder"]
        fn record_folder(self: &Config);
        #[qsignal]
        #[cxx_name = "recordCard"]
        fn record_card(self: Pin<&mut Config>, file: QString);
        #[qsignal]
        #[cxx_name = "recordStrip"]
        fn record_strip(self: Pin<&mut Config>, file: QString, info: QVariant);
        #[qsignal]
        #[cxx_name = "recordNotice"]
        fn record_notice(self: Pin<&mut Config>, title: QString, body: QString);
        #[qinvokable]
        #[cxx_name = "recordAction"]
        fn record_action(self: Pin<&mut Config>, action: &QString, file: &QString, a: f64, b: f64);
        #[qinvokable]
        #[cxx_name = "saveTool"]
        fn save_tool(self: Pin<&mut Config>, key: &QString, raw: &QString) -> bool;
        #[qinvokable]
        #[cxx_name = "setDnd"]
        fn set_dnd(self: Pin<&mut Config>, value: bool);
        #[qinvokable]
        #[cxx_name = "openTaskManager"]
        fn open_task_manager(self: &Config);
        #[qinvokable]
        #[cxx_name = "openTerminal"]
        fn open_terminal(self: &Config);
        #[qinvokable]
        #[cxx_name = "captureRegion"]
        fn capture_region(self: Pin<&mut Config>);
        #[qinvokable]
        #[cxx_name = "useShellNotifications"]
        fn use_shell_notifications(self: Pin<&mut Config>);
        #[qinvokable]
        #[cxx_name = "notificationSound"]
        fn notification_sound(self: Pin<&mut Config>, app: &QString, replaced: bool);
        #[qsignal]
        #[cxx_name = "testNotificationRequested"]
        fn test_notification_requested(self: Pin<&mut Config>, title: QString, body: QString);
        #[qinvokable]
        #[cxx_name = "previewNotification"]
        fn preview_notification(self: Pin<&mut Config>, name: &QString, volume: i32);
        #[qinvokable]
        fn sound(self: Pin<&mut Config>, pack: &QString, event: &QString, volume: i32);
        #[qinvokable]
        #[cxx_name = "saveControlLayout"]
        fn save_control_layout(self: Pin<&mut Config>, raw: &QString) -> bool;
        #[qinvokable]
        #[cxx_name = "pinControl"]
        fn pin_control(self: Pin<&mut Config>, module: &QString) -> bool;
        #[qinvokable]
        #[cxx_name = "setLauncher"]
        fn set_launcher(self: Pin<&mut Config>, key: &QString, value: &QVariant);
        #[qinvokable]
        fn reset(self: Pin<&mut Config>, name: &QString);
        #[qinvokable]
        fn refresh(self: Pin<&mut Config>);
        #[qinvokable]
        fn commands(self: Pin<&mut Config>, name: &QString, initial: bool);
        #[qsignal]
        fn delayed_capture(self: Pin<&mut Config>);
        #[qinvokable]
        fn reload(self: Pin<&mut Config>) -> bool;
        #[qinvokable]
        fn directory(self: &Config) -> QString;
        #[qinvokable]
        fn copy_shots(self: &Config) -> bool;
        #[qinvokable]
        #[cxx_name = "shortcutStatus"]
        fn shortcut_status(self: &Config, key: &QString, text: &QString) -> QString;
        #[qinvokable]
        #[cxx_name = "shortcutConflict"]
        fn shortcut_conflict(self: &Config, key: &QString, text: &QString) -> QString;
        #[qinvokable]
        #[cxx_name = "setShortcut"]
        fn save_shortcut(self: Pin<&mut Config>, key: &QString, text: &QString) -> bool;
        #[qinvokable]
        #[cxx_name = "captureShortcut"]
        fn capture_shortcut(self: Pin<&mut Config>, item: &QVariant);
        #[qinvokable]
        fn bind_keys(self: Pin<&mut Config>);
        #[qinvokable]
        fn stop_keys(self: &Config);
        #[qinvokable]
        fn hotkey(self: &Config, id: u32) -> QString;
        #[qinvokable]
        fn section(self: &Config, name: &QString) -> QString;
        #[qinvokable]
        fn save(self: Pin<&mut Config>, name: &QString, key: &QString, raw: &QString) -> bool;
        #[qinvokable]
        #[cxx_name = "editWorkspace"]
        fn edit_workspace(self: Pin<&mut Config>, slot: &QString, expected: &QString, next: &QString) -> bool;
        #[qinvokable]
        #[cxx_name = "setAnimationFps"]
        fn save_fps(self: Pin<&mut Config>, fps: i32) -> bool;
        #[qinvokable]
        fn uptime(self: &Config) -> f64;
        #[qinvokable]
        #[cxx_name = "powerMode"]
        fn power_mode(self: &Config, name: &QString) -> QString;
        #[qinvokable]
        #[cxx_name = "copyColor"]
        fn copy_color(self: &Config, color: &QString);
        #[qinvokable]
        #[cxx_name = "setDesktop"]
        fn set_desktop(
            self: Pin<&mut Config>,
            section: &QString,
            key: &QString,
            raw: &QString,
        ) -> bool;
        #[qinvokable]
        #[cxx_name = "desktopCommand"]
        fn desktop_command(self: Pin<&mut Config>, args: &QVariant) -> bool;
        #[qinvokable]
        #[cxx_name = "desktopFace"]
        fn desktop_face(self: &Config) -> QString;
        #[qinvokable]
        #[cxx_name = "setVibe"]
        fn set_vibe(self: Pin<&mut Config>, key: &QString, value: &QString) -> bool;
        #[qsignal]
        #[cxx_name = "tryWeather"]
        fn try_weather(self: Pin<&mut Config>, name: QString);
        #[qinvokable]
        #[cxx_name = "readNote"]
        fn read_note(self: &Config) -> QString;
        #[qinvokable]
        #[cxx_name = "writeNote"]
        fn write_note(self: &Config, value: &QString) -> bool;

        #[qobject]
        #[qproperty(bool, switching)]
        type ProfileService = super::ProfileServiceRust;
        #[qsignal]
        fn finished(self: Pin<&mut ProfileService>, data: QVariant, error: QString);
        #[qsignal]
        #[cxx_name = "wallRestored"]
        fn wall_restored(self: Pin<&mut ProfileService>, path: QString);
        #[qinvokable]
        fn command(self: Pin<&mut ProfileService>, action: &QString, name: &QString) -> bool;
    }
    impl cxx_qt::Threading for ProfileService {}
    impl cxx_qt::Threading for Config {}
}

#[derive(Default)]
pub struct ConfigRust {
    gaming: bool,
    recording: bool,
    record_since: f64,
    finalizing: bool,
    record_result: QString,
    record_stop: Option<std::sync::mpsc::Sender<()>>,
    recorder: crate::worker::Worker,
    // Drop the owner before the worker joins, allowing FFmpeg to stop on exit.
    edit_lifetime: std::sync::Arc<()>,
    record_edits: crate::worker::Worker,
    tools: QVariant,
    layout_info: QVariant,
    tool_error: QString,
    layout_worker: crate::worker::Worker,
    measuring: bool,
    care_stats: QVariant,
    care_worker: crate::worker::Worker,
    updates: crate::worker::Worker,
    update_watch: bool,
    release_info: QVariant,
    release: Option<crate::update::Release>,
    update_handoff: Option<String>,
    checking_release: bool,
    applying_release: bool,
    release_log: QString,
    release_error: QString,
    last_checked: u64,
    sounds: crate::worker::Worker,
    last_ding: Option<std::time::Instant>,
    cursor: crate::cursor::State,
    store: Store,
    profile: Value,
    bar_config: QVariant,
    overview_config: QVariant,
    desktop_config: QVariant,
    palette_config: QVariant,
    fonts_config: QVariant,
    minimal_config: QVariant,
    effects_config: QVariant,
    settings_app_config: QVariant,
    windows_overrides: QVariant,
    notify_config: QVariant,
    shadows_config: QVariant,
    rofi_config: QVariant,
    sfx_config: QVariant,
    sound_config: QVariant,
    cc_config: QVariant,
    vibe_config: QVariant,
    region_config: QVariant,
    weather_config: QVariant,
    panel_motion: QVariant,
    primary_display: QVariant,
    username: QString,
    os_name: QString,
    accent_color: QString,
    // Runtime only. Settings and the shell have separate QML engines.
    vibe_accent: QString,
    color_mode: QString,
    animation_fps: i32,
    bar_config_json: QString,
    control_layout: QString,
    power_modes: QVariant,
    profiles: QVariant,
    wallpapers: QVariant,
    focus_timer: QVariant,
    system_info: QVariant,
    shell_version: QString,
    desktop_user: QString,
    shortcuts: QString,
    live_keys: bool,
    commands: [String; 5],
    weather_condition: QString,
}

fn map(value: &Value) -> QVariant {
    ffi::mapFromJson(&QString::from(value.to_string()))
}

fn command_dir() -> std::path::PathBuf {
    std::path::PathBuf::from(std::env::var_os("USERPROFILE").unwrap_or_default())
        .join(".cache/rice")
}
fn request_settings(page: &QString) -> bool {
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    crate::store::atomic(
        &command_dir().join("settings-show"),
        format!("{now} {page}").as_bytes(),
        false,
    )
    .is_ok()
}
fn command_path() -> QString {
    let dir = command_dir();
    let _ = std::fs::create_dir_all(&dir);
    QString::from(dir.to_string_lossy().as_ref())
}

// The AppBar lock serializes shell and standalone Settings instances. Short
// commands that forward to the running shell must not rotate its log.
static LOG_PATH: std::sync::OnceLock<std::path::PathBuf> = std::sync::OnceLock::new();
static LOG_WRITE: std::sync::Mutex<()> = std::sync::Mutex::new(());

fn start_diagnostics(shell: bool) {
    let Some(local) = std::env::var_os("LOCALAPPDATA").filter(|s| !s.is_empty()) else {
        return;
    };
    let dir = std::path::PathBuf::from(local).join("PonieShell/Diagnostics");
    if !dir.is_absolute() || std::fs::create_dir_all(&dir).is_err() {
        return;
    }
    let file = if shell { "shell.log" } else { "settings.log" };
    if LOG_PATH.set(dir.join(file)).is_err() {
        return;
    }
    diagnostic(&format!(
        "start version={} rust={}",
        env!("CARGO_PKG_VERSION"),
        env!("PONIE_RUSTC")
    ));
    let previous = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        // A panic payload can contain arbitrary user input. Record the source
        // first in case resolving the stack fails during process teardown.
        if let Some(location) = info.location() {
            diagnostic(&format!("rust panic at {location}"));
        } else {
            diagnostic("rust panic");
        }
        diagnostic(&format!(
            "backtrace {}",
            std::backtrace::Backtrace::force_capture()
        ));
        previous(info);
    }));
}

fn qt_diagnostic(message: &QString) {
    diagnostic(&message.to_string());
}

pub fn diagnostic(message: &str) {
    use std::io::Write;
    use windows_sys::Win32::System::{
        SystemInformation::GetSystemTime, Threading::GetCurrentThreadId,
    };

    let Some(path) = LOG_PATH.get() else { return };
    // Avoid waiting on another thread if the panic hook runs during shutdown.
    let guard = if std::thread::panicking() {
        LOG_WRITE.try_lock().ok()
    } else {
        LOG_WRITE.lock().ok()
    };
    if guard.is_none() {
        return;
    }
    let mut time = windows_sys::Win32::Foundation::SYSTEMTIME::default();
    unsafe { GetSystemTime(&mut time) };
    let thread = unsafe { GetCurrentThreadId() };
    let message: String = message.chars().take(8192).collect();
    let line = format!(
        "{:04}-{:02}-{:02}T{:02}:{:02}:{:02}.{:03}Z pid={} tid={} {}\n",
        time.wYear, time.wMonth, time.wDay, time.wHour, time.wMinute, time.wSecond,
        time.wMilliseconds, std::process::id(), thread, message.replace(['\n', '\r'], " ")
    );
    if std::fs::metadata(path).is_ok_and(|m| m.len() + line.len() as u64 > 1024 * 1024)
        && std::fs::rename(path, path.with_extension("previous.log")).is_err()
    {
        return;
    }
    if let Ok(mut file) = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)
    {
        let _ = file.write_all(line.as_bytes());
    }
}

impl ffi::Config {
    fn sample_care(mut self: Pin<&mut Self>) {
        use cxx_qt::Threading;
        if self.measuring {
            return;
        }
        self.as_mut().rust_mut().measuring = true;
        let thread = self.qt_thread();
        if !self.as_mut().rust_mut().care_worker.submit(move || {
            let data = crate::about::performance().unwrap_or(json!({"error":true}));
            let _ = thread.queue(move |mut cfg| {
                cfg.as_mut().rust_mut().measuring = false;
                cfg.set_care_stats(map(&data));
            });
        }) {
            self.as_mut().rust_mut().measuring = false;
            self.set_care_stats(map(&json!({"error":true})));
        }
    }
    fn watch_updates(mut self: Pin<&mut Self>, enabled: bool) -> bool {
        if !crate::update::watch(&self.store.root, enabled) {
            return false;
        }
        self.as_mut().set_update_watch(enabled);
        true
    }
    fn check_updates(mut self: Pin<&mut Self>, mode: i32) {
        use cxx_qt::Threading;
        if self.checking_release || self.applying_release {
            return;
        }
        let now = crate::update::now();
        let prefs = crate::update::preferences(&self.store.root);
        // The legacy ZIP updater opens Update Center after the switch.
        let handoff = if mode == 1 {
            self.as_mut().rust_mut().update_handoff.take()
        } else { None };
        let wait = match mode {
            1 if handoff.is_some() => 0,
            0 | 1 if !self.update_watch => return,
            0 => prefs["every_minutes"].as_u64().unwrap_or(1440) * 60,
            1 => 600,
            _ => 0,
        };
        if now.saturating_sub(self.last_checked) < wait {
            return;
        }
        self.as_mut().set_release_error(QString::default());
        self.as_mut().set_release_log(QString::default());
        self.as_mut().set_checking_release(true);
        self.as_mut().rust_mut().last_checked = now;
        let thread = self.qt_thread();
        if !self.as_mut().rust_mut().updates.submit(move || {
            let result = crate::update::check();
            let _ = thread.queue(move |mut cfg| {
                cfg.as_mut().set_checking_release(false);
                match result {
                    Ok(release) => {
                        let view = release.view(now);
                        let notify = cfg.update_watch && release.available && mode == 0;
                        let resume = handoff.is_some() && release.setup.is_some()
                            && release.available && release.version == env!("CARGO_PKG_VERSION");
                        let version = release.version.clone();
                        cfg.as_mut().rust_mut().release = Some(release);
                        cfg.as_mut().set_release_info(map(&view));
                        if resume {
                            cfg.as_mut().rust_mut().update_handoff = handoff;
                            cfg.as_mut().install_release();
                        }
                        let told = command_dir().join("poniewinshell-notified");
                        if notify && std::fs::read_to_string(&told).ok().as_ref() != Some(&version)
                        {
                            cfg.as_mut()
                                .update_available(QString::from(version.as_str()));
                        }
                    }
                    Err(error) => {
                        cfg.as_mut().rust_mut().release = None;
                        cfg.set_release_info(map(
                            &json!({"error":error,"installed":env!("CARGO_PKG_VERSION")}),
                        ));
                    }
                }
            });
        }) {
            self.as_mut().set_checking_release(false);
            self.set_release_info(map(&json!({"error":"Worker unavailable"})));
        }
    }
    fn mark_notified(self: &Self) {
        if let Some(release) = &self.release {
            let _ = crate::store::atomic(
                &command_dir().join("poniewinshell-notified"),
                release.version.as_bytes(),
                false,
            );
        }
    }
    fn install_release(mut self: Pin<&mut Self>) {
        use cxx_qt::Threading;
        if self.applying_release || self.checking_release {
            return;
        }
        let Some(release) = self.release.clone().filter(|r| r.available) else {
            return;
        };
        self.as_mut().set_release_error(QString::default());
        self.as_mut().set_release_log(QString::default());
        let handoff = self.as_mut().rust_mut().update_handoff.take();
        self.as_mut().set_applying_release(true);
        let thread = self.qt_thread();
        if !self.as_mut().rust_mut().updates.submit(move || {
            let result = crate::update::prepare(release, handoff, |line| {
                let _ = thread.queue(move |cfg| {
                    let log = format!("{}\n{}", cfg.release_log, line);
                    cfg.set_release_log(QString::from(log));
                });
            });
            let _ = thread.queue(move |mut cfg| match result {
                Ok(()) => cfg.update_ready(),
                Err(error) => {
                    cfg.as_mut().set_applying_release(false);
                    cfg.set_release_error(QString::from(error.to_string()));
                }
            });
        }) {
            self.as_mut().set_applying_release(false);
            self.set_release_error(QString::from("Worker unavailable"));
        }
    }
    fn cursor_state(&self) -> QVariant {
        map(&self.cursor.view())
    }
    fn apply_cursor(mut self: Pin<&mut Self>, theme: &QString, size: i32) -> bool {
        let mut data = self.as_mut().rust_mut();
        let root = data.store.root.clone();
        let result = crate::cursor::Choice::new(theme.to_string(), size)
            .and_then(|c| data.cursor.change(Some(c), Some(&root)));
        match result {
            Ok(()) => {
                self.changed(QString::from("cursor"));
                true
            }
            Err(e) => {
                self.failed(QString::from(e.to_string()));
                false
            }
        }
    }
    fn restore_cursor(self: Pin<&mut Self>) {
        self.sync_cursor(true);
    }
    fn sync_cursor(mut self: Pin<&mut Self>, shell: bool) {
        let root = self.store.root.clone();
        match self.as_mut().rust_mut().cursor.reload(&root, shell) {
            Ok(true) => self.changed(QString::from("cursor")),
            Ok(false) => (),
            Err(e) => self.failed(QString::from(e.to_string())),
        }
    }
    fn cursor_position(&self) -> QVariant { ffi::desktopCursor() }
    fn record_folder(&self) {
        let folder = crate::recorder::folder();
        if std::fs::create_dir_all(&folder).is_ok(){crate::win::open(&folder.to_string_lossy());}
    }
    fn present_recording(mut self: Pin<&mut Self>, file: String) {
        use cxx_qt::Threading;
        self.as_mut()
            .set_record_result(QString::from(file.as_str()));
        self.as_mut().record_card(QString::from(file.as_str()));
        let owner = std::sync::Arc::downgrade(&self.edit_lifetime);
        let thread = self.qt_thread();
        self.rust_mut().record_edits.submit(move || {
            let result = crate::recorder::preview(std::path::Path::new(&file), owner, |info| {
                let path = file.clone();
                let _ = thread.queue(move |s| {
                    if s.record_result.to_string() == path {
                        s.record_strip(QString::from(path), map(&info));
                    }
                });
            });
            let _ = thread.queue(move |s| {
                if s.record_result.to_string() != file {
                    return;
                }
                match result {
                    Ok(info) => s.record_strip(QString::from(file), map(&info)),
                    Err(err) => {
                        s.record_notice(QString::from("Preview unavailable"), QString::from(err))
                    }
                }
            });
        });
    }

    fn record_action(mut self: Pin<&mut Self>, action: &QString, file: &QString, a: f64, b: f64) {
        use cxx_qt::Threading;
        if file != &self.record_result {
            return;
        }
        let path = std::path::PathBuf::from(file.to_string());
        if !crate::recorder::valid_file(&path, &crate::recorder::folder()) {
            self.record_notice(QString::from("Recording unavailable"), file.clone());
            return;
        }
        match action.to_string().as_str() {
            "copy" => ffi::copyRecording(file),
            "play" => {
                crate::win::open(&file.to_string());
            }
            "trash" => {
                if ffi::trashRecording(file) {
                    self.set_record_result(QString::default());
                } else {
                    self.record_notice(
                        QString::from("Could not move to Recycle Bin"),
                        file.clone(),
                    );
                }
            }
            "gif" | "rec-trim" => {
                let gif = action.to_string() == "gif";
                if gif {
                    self.as_mut().record_notice(
                        QString::from("Making a GIF..."),
                        QString::from(
                            path.with_extension("gif")
                                .file_name()
                                .unwrap()
                                .to_string_lossy()
                                .as_ref(),
                        ),
                    );
                }
                let owner = std::sync::Arc::downgrade(&self.edit_lifetime);
                let thread = self.qt_thread();
                if !self.as_mut().rust_mut().record_edits.submit(move || {
                    let result = crate::recorder::export(&path, gif, a, b, owner);
                    let _ = thread.queue(move |s| match result {
                        Ok(out)
                            if !gif && s.record_result.to_string() == path.to_string_lossy() =>
                        {
                            s.present_recording(out.to_string_lossy().into_owned());
                        }
                        Ok(out) => {
                            let name = out.file_name().unwrap().to_string_lossy();
                            let size = out.metadata().map(|m| m.len()).unwrap_or_default() as f64
                                / 1048576.;
                            s.record_notice(
                                QString::from(if gif { "GIF saved" } else { "Trimmed" }),
                                QString::from(format!("{name} ({size:.1} MB)")),
                            );
                        }
                        Err(err) => s.record_notice(
                            QString::from(if gif {
                                "The GIF did not work"
                            } else {
                                "Trimming did not work"
                            }),
                            QString::from(err),
                        ),
                    });
                }) {
                    self.record_notice(QString::from("Recorder unavailable"), file.clone());
                }
            }
            _ => {}
        }
    }

    fn toggle_record(mut self: Pin<&mut Self>) {
        use cxx_qt::Threading;
        if self.finalizing {return}
        if let Some(stop)=self.as_mut().rust_mut().record_stop.take(){
            self.as_mut().set_finalizing(true);
            let _=stop.send(());
            // f311fd2 clears the shared recording state on Stop. Keep the
            // finalizing guard until FFmpeg has closed the previous file.
            self.as_mut().set_recording(false);
            return
        }
        let (tx,rx)=std::sync::mpsc::channel();
        let options=crate::recorder::options();
        let thread=self.qt_thread();
        self.as_mut().set_record_result(QString::default());
        self.as_mut().set_record_since(0.);
        self.as_mut().set_recording(true);
        self.as_mut().rust_mut().record_stop=Some(tx);
        if !self.as_mut().rust_mut().recorder.submit(move || {
            let result=crate::recorder::record(rx,options,|started| {
                let _=thread.queue(move |mut s| {
                    if s.recording {s.as_mut().set_record_since(started);}
                });
            });
            let _=thread.queue(move |mut s| {
                s.as_mut().rust_mut().record_stop.take();
                s.as_mut().set_recording(false);
                s.as_mut().set_finalizing(false);
                match result {
                    Ok(file) => s.present_recording(file),
                    Err(err) => {
                        s.as_mut().set_record_result(QString::from(format!("Recording failed · {err}")));
                        s.record_notice(QString::from("Recording failed"),QString::from(err));
                    }
                }
            });
        }){
            self.as_mut().rust_mut().record_stop.take();
            self.as_mut().set_recording(false);
            self.set_record_result(QString::from("Recorder unavailable"));
        }
    }
    fn refresh_layout(self: Pin<&mut Self>) {
        use cxx_qt::Threading;
        let thread = self.qt_thread();
        self.rust_mut().layout_worker.submit(move || {
            let data = crate::workspace_tools::info().unwrap_or_else(|| json!({"offline":true}));
            let _ = thread.queue(move |s| s.set_layout_info(map(&data)));
        });
    }
    fn save_tool(mut self: Pin<&mut Self>, key: &QString, raw: &QString) -> bool {
        use cxx_qt::Threading;
        let key = key.to_string();
        if key == "columns" {
            let Ok(request) = serde_json::from_str(&raw.to_string()) else { return false };
            self.as_mut().set_tool_error(QString::default());
            let thread = self.qt_thread();
            let queued = self.as_mut().rust_mut().layout_worker.submit(move || {
                if !crate::workspace_tools::set_columns(&request) {
                    let _ = thread.queue(|s| s.set_tool_error(QString::from("Refresh and try again on a tiled workspace")));
                }
            });
            self.refresh_layout();
            return queued;
        }
        let saved = if key == "retryLayout" {
            crate::workspace_tools::load(&self.store.root).map(|(data, _)| data)
        } else {
            crate::workspace_tools::save(&self.store.root,&key,&raw.to_string())
        };
        match saved {
            Ok(data) => {
                self.as_mut().set_tool_error(QString::default());
                self.as_mut().set_tools(map(&data));
                if !matches!(key.as_str(),"rules"|"isolate"|"record") {
                    let thread = self.qt_thread();
                    self.as_mut().rust_mut().layout_worker.submit(move || {
                        if !crate::workspace_tools::apply_layout(&data) {
                            let _ = thread.queue(|s| s.set_tool_error(QString::from("Komorebi did not respond")));
                        }
                    });
                    self.refresh_layout();
                }
                true
            }
            Err(error) => {self.set_tool_error(QString::from(error)); false}
        }
    }
    fn open_settings(self: Pin<&mut Self>, page: &QString) {
        self.settings_requested(page.clone())
    }
    fn run_action(self: Pin<&mut Self>, action: &QString) {
        let name = action.to_string();
        match name.as_str() {
            "settings" => self.open_settings(&QString::from("home")),
            "snip" => self.capture_requested(false),
            "snip_full" => self.capture_requested(true),
            "files" => { if let Ok(home)=std::env::var("USERPROFILE"){crate::win::open(&home);} }
            "launcher" | "power" | "notifications" | "wallpaper" | "gaming" | "record" => {
                self.panel_requested(action.clone())
            }
            _ => return,
        }
        diagnostic(&format!("action {name}"));
    }
    fn open_task_manager(&self) {
        if let Some(root) = std::env::var_os("SystemRoot") {
            crate::win::open(
                &std::path::PathBuf::from(root)
                    .join("System32/Taskmgr.exe")
                    .to_string_lossy(),
            );
        }
    }
    fn open_terminal(&self) {
        let path = std::path::PathBuf::from(std::env::var_os("LOCALAPPDATA").unwrap_or_default())
            .join("Microsoft/WindowsApps/wt.exe");
        if path.is_file() {
            crate::win::open(&path.to_string_lossy());
        } else {
            crate::win::open(&std::env::var("COMSPEC").unwrap_or_else(|_| "cmd.exe".into()));
        }
    }
    fn capture_region(self: Pin<&mut Self>) {
        self.delayed_capture();
    }
    fn set_dnd(self: Pin<&mut Self>, value: bool) {
        self.patch("cc", Some(json!({"dnd":value})));
    }
    fn use_shell_notifications(self: Pin<&mut Self>) {
        self.patch("cc", Some(json!({"engine":"shell"})));
    }
    fn sound(self: Pin<&mut Self>, pack: &QString, event: &QString, volume: i32) {
        crate::sounds::effect(
            &mut self.rust_mut().sounds,
            &pack.to_string(),
            &event.to_string(),
            volume,
            true,
        )
    }
    fn preview_notification(self: Pin<&mut Self>, name: &QString, volume: i32) {
        crate::sounds::notify(&mut self.rust_mut().sounds, &name.to_string(), volume);
    }
    fn notification_sound(self: Pin<&mut Self>, app: &QString, replaced: bool) {
        if replaced
            || self.profile["cc"]["dnd"] == true
            || matches!(
                app.to_string().trim().to_lowercase().as_str(),
                "rice-media" | "swayosd" | "volume" | "brightness" | "brightnessctl"
            )
            || self
                .last_ding
                .is_some_and(|t| t.elapsed().as_millis() < 600)
        {
            return;
        }
        let mut s = self.rust_mut();
        let name = s.profile["notify"]["sound"]
            .as_str()
            .unwrap_or("glass")
            .to_owned();
        let v = &s.profile["notify"]["sound_volume"];
        let volume = v
            .as_f64()
            .or_else(|| v.as_str()?.parse().ok())
            .unwrap_or(45.) as i32;
        if crate::sounds::notify(&mut s.sounds, &name, volume) {
            s.last_ding = Some(std::time::Instant::now())
        }
    }
    fn set_launcher(self: Pin<&mut Self>, key: &QString, value: &QVariant) {
        let k = key.to_string();
        if matches!(
            k.as_str(),
            "layout" | "position" | "icons" | "lines" | "width" | "opacity"
        ) {
            if let Ok(value) = serde_json::from_str::<Value>(&ffi::asJson(value).to_string()) {
                self.patch("rofi", Some(json!({(k):value})));
            }
        }
    }
    fn pin_control(self: Pin<&mut Self>, module: &QString) -> bool {
        let m = json!(module.to_string());
        if !crate::store::DEFAULTS["modules"]
            .as_array()
            .unwrap()
            .contains(&m)
        {
            return false;
        }
        let Ok(mut p) = self.store.load() else {
            return false;
        };
        let layout = &mut p["bar"]["layout"];
        for zone in ["left", "center", "right"] {
            layout[zone].as_array_mut().unwrap().retain(|v| v != &m)
        }
        layout["right"].as_array_mut().unwrap().push(m);
        self.save(
            &QString::from("bar"),
            &QString::from("layout"),
            &QString::from(layout.to_string()),
        )
    }
    fn save_control_layout(self: Pin<&mut Self>, raw: &QString) -> bool {
        let Ok(mut data) = serde_json::from_str::<Value>(&raw.to_string()) else {
            return false;
        };
        let known = data
            .as_object_mut()
            .and_then(|d| d.remove("knownKeys"))
            .unwrap_or_else(|| json!([]));
        let Some(items) = data["items"].as_array_mut() else {
            return false;
        };
        if let Some(saved) = self.profile["control_center"]["items"].as_array() {
            let mut old = serde_json::Map::new();
            for v in saved {
                if let Some(k) = v["key"].as_str() {
                    old.insert(k.into(), v.clone());
                }
            }
            for v in items.iter_mut() {
                let Some(k) = v["key"].as_str() else {
                    return false;
                };
                if let Some(prior) = old.get(k) {
                    let mut merged = prior.clone();
                    merged
                        .as_object_mut()
                        .unwrap()
                        .extend(v.as_object().unwrap().clone());
                    *v = merged
                }
            }
            if let Some(known) = known.as_array().filter(|a| !a.is_empty()) {
                items.extend(
                    old.into_iter()
                        .filter_map(|(k, v)| (!known.contains(&json!(k))).then_some(v)),
                );
            }
        }
        self.patch("control_center", Some(data))
    }
    fn reset(self: Pin<&mut Self>, name: &QString) {
        let name = name.to_string();
        if matches!(name.as_str(), "fonts" | "rofi") {
            // bin/rice-rofi DEFAULTS differ from the initial saved profile.
            let defaults = if name == "rofi" {
                json!({"theme":"wallpaper","layout":"drawer","position":"center","width":620,
                    "radius":18,"transparency":true,"opacity":0.82,"blur":true,"icons":true,
                    "font_size":13,"lines":8,"icon_scale":100})
            } else {
                crate::store::DEFAULTS["seeds"]["fonts"].clone()
            };
            if let Err(e) = self.store.save(&name, defaults) {
                self.failed(QString::from(e.to_string()))
            } else {
                self.reload();
            }
        }
    }
    fn refresh(self: Pin<&mut Self>) {
        self.reload();
    }
    fn commands(mut self: Pin<&mut Self>, name: &QString, initial: bool) {
        let name = name.to_string();
        let dir = command_dir();
        if !initial && (name.is_empty() || name == "weather.json") {
            let cond = std::fs::read(dir.join("weather.json"))
                .ok()
                .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
                .and_then(|v| v["cond"].as_str().map(str::to_owned))
                .unwrap_or_default();
            self.as_mut().set_weather_condition(QString::from(cond));
            self.as_mut().forecast_changed();
        }
        for (n, file) in [
            "barpop-open",
            "launcher-open",
            "power-open",
            "cc-open",
            "settings-show",
        ]
        .iter()
        .enumerate()
        {
            if !name.is_empty() && name != *file {
                continue;
            }
            let Ok(line) = std::fs::read_to_string(dir.join(file)) else {
                continue;
            };
            let line = line.trim();
            if line.is_empty() || line == self.commands[n] {
                continue;
            }
            self.as_mut().rust_mut().commands[n] = line.to_owned();
            if initial {
                continue;
            }
            match *file {
                "settings-show" => self.as_mut().open_settings(&QString::from(
                    line.split_once(' ')
                        .map(|p| p.1)
                        .filter(|v| !v.is_empty())
                        .unwrap_or("home"),
                )),
                "barpop-open" => self.as_mut().bar_popup(QString::from(line)),
                _ => self
                    .as_mut()
                    .panel_command(QString::from(*file), QString::from(line)),
            }
        }
    }
    fn bind_keys(mut self: Pin<&mut Self>) {
        self.as_mut().rust_mut().live_keys = true;
        shortcuts::bind(&self.profile["windows"]["shortcuts"]);
    }
    fn stop_keys(&self) {
        shortcuts::stop()
    }
    fn hotkey(&self, id: u32) -> QString {
        QString::from(shortcuts::action(id as usize))
    }
    fn shortcut_status(&self, key: &QString, text: &QString) -> QString {
        QString::from(if text.is_empty() {
            "Off"
        } else if shortcuts::registered(&key.to_string(), &text.to_string()) == Some(false) {
            "Unavailable. Windows or another app is using this shortcut."
        } else {
            ""
        })
    }
    fn shortcut_conflict(&self, key: &QString, text: &QString) -> QString {
        QString::from(shortcuts::conflict(
            &key.to_string(),
            &text.to_string(),
            &self.profile["windows"]["shortcuts"],
        ))
    }
    fn capture_shortcut(self: Pin<&mut Self>, item: &QVariant) {
        if !shortcuts::edit(ffi::setEditor(item)) {
            self.failed(QString::from(std::io::Error::last_os_error().to_string()))
        }
    }
    fn save_shortcut(mut self: Pin<&mut Self>, key: &QString, text: &QString) -> bool {
        let key = key.to_string();
        if !shortcuts::known(&key) {
            return false;
        }
        let text = text.to_string().trim().replace("Win+", "Meta+");
        let result = (|| -> Result<(), String> {
            let current =
                self.store.load().map_err(|e| e.to_string())?["windows"]["shortcuts"].clone();
            let conflict = shortcuts::conflict(&key, &text, &current);
            if !conflict.is_empty() {
                return Err(format!("Shortcut unavailable. {conflict}"));
            }
            let mut next = current.clone();
            next[&key] = json!(text);
            self.store
                .save("windows", json!({"shortcuts":next}))
                .map_err(|e| e.to_string())?;
            if !self.as_mut().reload() {
                return Err("Cannot reload shortcuts.".into());
            }
            if !text.is_empty() && shortcuts::registered(&key, &text) == Some(false) {
                self.store
                    .save("windows", json!({"shortcuts":current}))
                    .map_err(|e| e.to_string())?;
                self.as_mut().reload();
                return Err("Shortcut unavailable. Your previous shortcut was kept.".into());
            }
            Ok(())
        })();
        if let Err(e) = result {
            self.failed(QString::from(e));
            false
        } else {
            true
        }
    }
    fn copy_color(&self, color: &QString) {
        ffi::copyText(color)
    }
    fn desktop_face(&self) -> QString {
        let Some(path) = crate::about::account_picture() else {
            return QString::default();
        };
        cxx_qt_lib::QUrl::from_local_file(&QString::from(path.to_string_lossy().as_ref()))
            .to_qstring()
    }
    fn read_note(&self) -> QString {
        let text = std::fs::read_to_string(self.store.root.join("note.txt"))
            .unwrap_or_default()
            .replace("\r\n", "\n");
        QString::from(text.strip_suffix('\n').unwrap_or(&text))
    }
    fn write_note(&self, value: &QString) -> bool {
        crate::store::atomic(
            &self.store.root.join("note.txt"),
            format!("{value}\n").as_bytes(),
            false,
        )
        .is_ok()
    }
    fn patch(self: Pin<&mut Self>, name: &str, patch: Option<Value>) -> bool {
        patch.is_some_and(|v| self.store.save(name, v).is_ok()) && self.reload()
    }
    fn set_vibe(self: Pin<&mut Self>, key: &QString, value: &QString) -> bool {
        self.patch(
            "vibe",
            crate::desktop::vibe(&key.to_string(), &value.to_string()),
        )
    }
    fn desktop_command(self: Pin<&mut Self>, args: &QVariant) -> bool {
        let args: Vec<_> = crate::wallpapers::ffi::stringArgs(args)
            .iter()
            .map(ToString::to_string)
            .collect();
        let patch = self
            .store
            .load()
            .ok()
            .and_then(|p| crate::desktop::change(&p["desktop"], &args));
        self.patch("desktop", patch)
    }
    fn set_desktop(self: Pin<&mut Self>, section: &QString, key: &QString, raw: &QString) -> bool {
        let section = section.to_string();
        if !matches!(section.as_str(), "dock" | "icons") {
            return false;
        }
        let Ok(mut p) = self.store.load() else {
            return false;
        };
        let Ok(value) = serde_json::from_str(&raw.to_string()) else {
            return false;
        };
        p["desktop"][&section][key.to_string()] = value;
        let patch = json!({(section.clone()):p["desktop"][&section]});
        self.patch("desktop", Some(patch))
    }
    fn power_mode(&self, name: &QString) -> QString {
        QString::from(crate::power::mode(&name.to_string()).unwrap_or_default())
    }
    fn directory(&self) -> QString {
        QString::from(self.store.root.to_string_lossy().as_ref())
    }
    fn copy_shots(&self) -> bool {
        self.profile["hotcorner"]["clipboard"] != false
    }
    fn section(&self, name: &QString) -> QString {
        let name = name.to_string();
        let value = self
            .profile
            .get(&name)
            .cloned()
            .unwrap_or_else(|| json!({}));
        QString::from(value.to_string())
    }
    fn uptime(&self) -> f64 {
        // GetTickCount64 takes no pointers and has no preconditions.
        (unsafe { windows_sys::Win32::System::SystemInformation::GetTickCount64() } / 1000) as f64
    }
    fn reload(mut self: Pin<&mut Self>) -> bool {
        let shell = self.live_keys;
        self.as_mut().sync_cursor(shell);
        match crate::workspace_tools::load(&self.store.root) {
            Ok((data, replay)) => {
                self.as_mut().set_tools(map(&data));
                if replay {
                    use cxx_qt::Threading;
                    let thread = self.qt_thread();
                    self.as_mut().rust_mut().layout_worker.submit(move || {
                        let ok = crate::workspace_tools::apply_layout(&data);
                        let _ = thread.queue(move |mut s| {
                            s.as_mut().set_tool_error(if ok { QString::default() }
                                else { QString::from("Komorebi did not respond") });
                            s.refresh_layout();
                        });
                    });
                }
            }
            Err(e) => self.as_mut().set_tool_error(QString::from(e.to_string())),
        }
        let watch = crate::update::preferences(&self.store.root)["watch"] != false;
        self.as_mut().set_update_watch(watch);
        self.as_mut().widget_files_changed();
        let mut data = match self.store.load() {
            Ok(data) => data,
            Err(e) => {
                eprintln!("{e}");
                self.failed(QString::from(e.to_string()));
                return false;
            }
        };
        if let Some(rules) = data["settings_app"].get("komorebiWorkspaces") {
            if let Err(error) = crate::store::validate_workspace_rules(rules) {
                data["settings_app"]["workspaceRuleError"] = json!(error.to_string());
            }
        }
        data["settings_app"]
            .as_object_mut()
            .unwrap()
            .remove("appearance");
        let fps = match data["windows"]["animation_fps"].as_i64() {
            Some(n @ (30 | 60 | 120)) => n as i32,
            _ => 0,
        };
        data["windows"] = json!({"shortcuts":data["windows"]["shortcuts"],"animation_fps":fps});
        self.as_mut().set_primary_display(ffi::primaryDisplay());
        let weather = std::env::var_os("USERPROFILE")
            .map(std::path::PathBuf::from)
            .and_then(|p| std::fs::read(p.join(".cache/rice/weather.json")).ok())
            .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
            .and_then(|v| v["cond"].as_str().map(str::to_owned))
            .unwrap_or_default();
        self.as_mut().set_weather_condition(QString::from(weather));
        if data == self.profile {
            return true;
        }
        let prev = std::mem::replace(&mut self.as_mut().rust_mut().profile, data);
        if self.live_keys {
            shortcuts::bind(&self.profile["windows"]["shortcuts"])
        }
        if prev.is_null() {
            self.as_mut().rust_mut().update_handoff = crate::update::legacy_handoff();
            self.as_mut().set_shortcuts(shortcuts::definitions_json());
            self.as_mut()
                .set_power_modes(map(&json!(crate::power::MODES.map(|m| m.0))));
            self.as_mut().set_os_name(ffi::osName());
            self.as_mut()
                .set_shell_version(QString::from(env!("CARGO_PKG_VERSION")));
            let info = crate::about::info(
                &self.os_name.to_string(),
                &ffi::kernelVersion().to_string(),
                &ffi::qtVersion().to_string(),
            );
            self.as_mut().set_system_info(map(&info));
            self.as_mut()
                .set_desktop_user(QString::from(std::env::var("USERNAME").unwrap_or_default()));
            self.as_mut()
                .set_username(QString::from(std::env::var("USERNAME").unwrap_or_default()));
        }
        let changed: Vec<_> = self
            .profile
            .as_object()
            .unwrap()
            .iter()
            .filter(|(k, v)| prev[*k] != **v)
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect();
        if prev["hypr"] != self.profile["hypr"] || prev["hotcorner"] != self.profile["hotcorner"] {
            let overview =
                crate::motion::overview(&self.profile["hypr"], &self.profile["hotcorner"]);
            self.as_mut().set_overview_config(map(&overview));
        }
        for (name, v) in &changed {
            let mut this = self.as_mut();
            match name.as_str() {
                "bar" => {
                    this.as_mut()
                        .set_bar_config_json(QString::from(v.to_string()));
                    this.set_bar_config(map(v));
                }
                "desktop" => {
                    this.set_desktop_config(map(v));
                }
                "color_mode" => {
                    this.set_color_mode(QString::from(match v.as_str() {
                        Some("dark") => "dark",
                        Some("light") => "light",
                        _ => "auto",
                    }));
                }
                "palette" => {
                    let accent = ["primary_container", "primary"]
                        .iter()
                        .find_map(|key| v[*key].as_str().filter(|s| !s.is_empty()))
                        .unwrap_or("#d4d4d4");
                    this.as_mut().set_accent_color(QString::from(accent));
                    this.set_palette_config(map(v));
                }
                "fonts" => {
                    this.set_fonts_config(map(v));
                }
                "minimal" => {
                    this.set_minimal_config(map(v));
                }
                "effects" => {
                    this.set_effects_config(map(v));
                }
                "settings_app" => {
                    this.set_settings_app_config(map(v));
                }
                "windows" => {
                    if this.animation_fps != fps {
                        this.as_mut().rust_mut().animation_fps = fps;
                        this.as_mut().animation_fps_changed();
                    }
                    this.set_windows_overrides(map(&json!({"shortcuts":v["shortcuts"]})));
                }
                "notify" => {
                    this.set_notify_config(map(v));
                }
                "shadows" => {
                    this.set_shadows_config(map(v));
                }
                "rofi" => {
                    this.set_rofi_config(map(v));
                }
                "sfx" => {
                    this.set_sfx_config(map(v));
                }
                "sound" => {
                    this.set_sound_config(map(v));
                }
                "cc" => {
                    this.set_cc_config(map(v));
                }
                "vibe" => {
                    this.set_vibe_config(map(v));
                }
                "region" => {
                    this.set_region_config(map(v));
                }
                "weather" => {
                    this.set_weather_config(map(v));
                }
                "hypr" => {
                    this.set_panel_motion(map(&crate::motion::panel(v)));
                }
                "control_center" => this.set_control_layout(QString::from(v.to_string())),
                _ => {}
            }
        }
        for (key, _) in changed {
            match key.as_str() {
                "bar" => self.as_mut().bar_changed(),
                "desktop" => self.as_mut().desktop_changed(),
                "palette" => self.as_mut().palette_changed(),
                "fonts" => self.as_mut().fonts_changed(),
                "hypr" => self.as_mut().hypr_changed(),
                "minimal" => self.as_mut().minimal_changed(),
                "region" => self.as_mut().region_changed(),
                "effects" => self.as_mut().effects_changed(),
                "shadows" => self.as_mut().shadows_changed(),
                "settings_app" => self.as_mut().settings_app_changed(),
                "windows" => self.as_mut().windows_changed(),
                "notify" => self.as_mut().notify_changed(),
                "sfx" => self.as_mut().sfx_changed(),
                "sound" => self.as_mut().sound_changed(),
                "cc" => self.as_mut().cc_changed(),
                "rofi" => self.as_mut().rofi_changed(),
                "control_center" => self.as_mut().control_center_changed(),
                "vibe" => self.as_mut().vibe_changed(),
                "lyrics" => self.as_mut().lyrics_changed(),
                _ => (),
            }
            self.as_mut().changed(QString::from(key));
        }
        if prev["hypr"] != self.profile["hypr"] || prev["hotcorner"] != self.profile["hotcorner"] {
            self.as_mut().overview_changed()
        }
        if prev["weather"] != self.profile["weather"] || prev["region"] != self.profile["region"] {
            self.as_mut().weather_changed()
        }
        self.config_changed();
        true
    }
    fn save(mut self: Pin<&mut Self>, name: &QString, key: &QString, raw: &QString) -> bool {
        let result = self
            .store
            .update(&name.to_string(), &key.to_string(), &raw.to_string());
        match result {
            Ok(()) => self.as_mut().reload(),
            Err(e) => {
                self.failed(QString::from(e.to_string()));
                false
            }
        }
    }
    fn edit_workspace(mut self: Pin<&mut Self>, slot: &QString, expected: &QString, next: &QString) -> bool {
        let (Ok(before), Ok(after)) = (serde_json::from_str(&expected.to_string()), serde_json::from_str(&next.to_string())) else {
            return false;
        };
        match self.store.edit_workspace(&slot.to_string(), &before, &after) {
            Ok(applied) => self.as_mut().reload() && applied,
            Err(e) => {
                self.failed(QString::from(e.to_string()));
                false
            }
        }
    }
    fn save_fps(mut self: Pin<&mut Self>, fps: i32) -> bool {
        matches!(fps, 0 | 30 | 60 | 120)
            && self.as_mut().save(
                &QString::from("windows"),
                &QString::from("animation_fps"),
                &QString::from(fps.to_string()),
            )
            && *self.animation_fps() == fps
    }
}

#[derive(Default)]
pub struct ProfileServiceRust {
    busy: bool,
    switching: bool,
    worker: crate::worker::Worker,
}

impl ffi::ProfileService {
    fn command(mut self: Pin<&mut Self>, action: &QString, name: &QString) -> bool {
        use cxx_qt::Threading;
        use std::path::PathBuf;
        if self.busy {
            return false;
        }
        let home = PathBuf::from(std::env::var_os("USERPROFILE").unwrap_or_default());
        let mut archives = crate::profiles::Profiles::new(
            Store::default().root,
            &home,
            &PathBuf::from(ffi::picturesFolder().to_string()),
        );
        let action = action.to_string();
        let name = name.to_string();
        let thread = self.qt_thread();
        self.as_mut().rust_mut().busy = true;
        self.as_mut().set_switching(action == "use");
        let queued = self.as_mut().rust_mut().worker.submit(move || {
            if action == "save" || action == "use" {
                archives.current_wall = crate::wallpapers::current();
            }
            let result = archives
                .run(&action, &name)
                .and_then(|wall| Ok((archives.list()?, wall)));
            let _ = thread.queue(move |mut service| {
                service.as_mut().rust_mut().busy = false;
                service.as_mut().set_switching(false);
                match result {
                    Ok((data, wall)) => {
                        if let Some(path) = wall {
                            service
                                .as_mut()
                                .wall_restored(QString::from(path.to_string_lossy().as_ref()));
                        }
                        service.finished(map(&data), QString::default());
                    }
                    Err(e) => service.finished(map(&json!({})), QString::from(e.to_string())),
                }
            });
        });
        if !queued {
            self.as_mut().rust_mut().busy = false;
            self.set_switching(false);
        }
        queued
    }
}
