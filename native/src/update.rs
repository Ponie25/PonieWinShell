//! Windows counterpart of bin/rice-update @ f311fd2. Only published stable
//! Windows packages are installable. Neither the URL nor commands come from QML.
use serde_json::{json, Value};
use std::{
    fs,
    io::{self, BufRead},
    os::windows::process::CommandExt,
    path::Path,
    process::{Command, Stdio},
};
const VERSION: &str = env!("CARGO_PKG_VERSION");
const HOST: &str = "api.github.com";
const LATEST: &str = "/repos/Ponie25/PonieWinShell/releases/latest";
const LIMIT: u64 = 256 * 1024 * 1024;

pub fn now() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}
pub fn preferences(root: &Path) -> Value {
    let data: Value = fs::read(root.join("update.json"))
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or(json!({}));
    json!({"watch":data["watch"]!=false,"every_minutes":data["every_minutes"].as_i64().unwrap_or(1440).clamp(60,10080)})
}
pub fn watch(root: &Path, enabled: bool) -> bool {
    let path = root.join("update.json");
    let mut data: Value = match fs::read(&path) {
        Ok(bytes) => match serde_json::from_slice::<Value>(&bytes) {
            Ok(v) if v.is_object() => v,
            _ => return false,
        },
        Err(e) if e.kind() == io::ErrorKind::NotFound => json!({}),
        Err(_) => return false,
    };
    data["watch"] = json!(enabled);
    crate::store::atomic(&path, data.to_string().as_bytes(), false).is_ok()
}

#[derive(Clone, Debug)]
pub struct Release {
    pub version: String,
    pub available: bool,
    news: Vec<String>,
    digest: String,
    size: u64,
    delta: Option<(String, u64)>,
    pub setup: Option<String>,
}
fn version(s: &str) -> Option<[u32; 3]> {
    let mut numbers = s.split('.');
    let mut parts = [0; 3];
    for n in &mut parts {
        let raw = numbers.next()?;
        *n = raw.parse().ok()?;
        if raw != n.to_string() {
            return None;
        }
    }
    numbers.next().is_none().then_some(parts)
}
// The pre-Setup r3 package has no uninstall registration. Only offer
// migration at the original pair of paths. Setup revalidates the owner,
// both task definitions and the running processes before making changes.
const LEGACY: &str = "r3-horizontal-v2";
fn legacy_layout(programs: &Path) -> bool {
    let old = programs.join("PonieShell").join(LEGACY).join("Komorebi");
    !programs.join("PonieWinShell").exists()
        && [
            "bin/ponie/komorebi.exe",
            "bin/AutoHotkey64.exe",
            "bin/komorebic.exe",
            "niri-hotkeys.ahk",
            "komorebi.json",
            "applications.json",
        ]
        .iter()
        .all(|file| old.join(file).is_file())
}

fn installation() -> Result<Option<String>, &'static str> {
    const KEY: &str = r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{9E422ED8-F654-498C-8301-229059605507}_is1";
    let Some(local) = std::env::var_os("LOCALAPPDATA") else {
        return Ok(None);
    };
    let exe = Path::new(&local).join("Programs/PonieWinShell/PonieShell.exe");
    if std::env::current_exe().ok().as_ref() != Some(&exe) {
        return Ok(None);
    }
    let core = Path::new(&std::env::var_os("ProgramFiles").ok_or("Missing Program Files")?)
        .join("PonieWinShell");
    let location = crate::about::read(KEY, "InstallLocation");
    if location.is_empty() && !core.join("owner.sid").exists() {
        return Ok(core.parent().filter(|p| legacy_layout(p)).map(|_| LEGACY.into()));
    }
    let installed = crate::about::read(KEY, "DisplayVersion");
    if Path::new(&location) != core
        || !core.join("owner.sid").is_file()
        || version(&installed).is_none()
    {
        return Err("Incomplete Setup registration. Run Setup manually.");
    }
    Ok(Some(installed))
}

// 1.1–1.3 helpers keep the downloaded ZIP and matching backup while they
// observe the new process for five seconds. Capture that pair once at startup.
// The helper also requires the old updater's success entry before elevation.
pub fn legacy_handoff() -> Option<String> {
    let core = installation().ok()??;
    if cfg!(feature = "ui-tests") || (core != LEGACY && version(&core)? >= version(VERSION)?) {
        return None;
    }
    let exe = std::env::current_exe().ok()?;
    find_handoff(exe.parent()?.parent()?)
}
fn find_handoff(parent: &Path) -> Option<String> {
    use sha2::{Digest, Sha256};
    for entry in fs::read_dir(parent).ok()?.flatten() {
        let name = entry.file_name();
        let Some(stamp) = name
            .to_str()
            .and_then(|s| s.strip_prefix(".PonieWinShell-"))
        else {
            continue;
        };
        if stamp.len() != 32 || !stamp.bytes().all(|b| b.is_ascii_hexdigit()) {
            continue;
        }
        let backup = parent.join(format!("PonieWinShell-backup-{stamp}"));
        if !entry.path().join("release.zip").is_file()
            || !entry
                .path()
                .join("release.zip")
                .metadata()
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.elapsed().ok())
                .is_some_and(|age| age.as_secs() < 60)
        {
            continue;
        }
        let Ok(v) = fs::read_to_string(backup.join("VERSION")) else {
            continue;
        };
        if !matches!(
            v.trim(),
            "1.1.0" | "1.2.0" | "1.3.0" | "1.3.1" | "1.3.2" | "1.4.0" | "1.4.1"
        ) {
            continue;
        }
        let Ok(script) = fs::read(backup.join("tools/apply-update.ps1")) else {
            continue;
        };
        let digest: String = Sha256::digest(script)
            .iter()
            .map(|b| format!("{b:02X}"))
            .collect();
        if matches!(
            digest.as_str(),
            "5E3AAF7BCFD330065DDB77C5DA548A976ACF583E5AE520CCC13036B20D43E903"
                | "E29EC0536FBACEE109DB6804CCE68AB96FBF9AE243D2B5059EB85DBA427E1524"
                | "BB7314506A20EF34EE2E50D3FF4831668579B319CD9D4EA7AC30F40C9E97CBD9"
                | "580D98EE4733D16BA0A92D7842F66EDBAD018D7A615B0496478A07C0463DA107"
        ) {
            return Some(stamp.to_owned());
        }
    }
    None
}

impl Release {
    pub fn view(&self, checked: u64) -> Value {
        json!({"installed":VERSION,"latest":self.version,"update":self.available,"setup":self.setup,"news":self.news,"checked":checked})
    }
    fn parse(data: &Value, installed: &str, setup: Option<String>) -> Result<Self, &'static str> {
        if data["draft"] != false || data["prerelease"] != false {
            return Err("Not a stable release");
        }
        let tag = data["tag_name"].as_str().unwrap_or("");
        let latest = tag.strip_prefix('v').ok_or("Invalid version tag")?;
        let target = version(latest).ok_or("Invalid version")?;
        let shell = version(installed).ok_or("Unknown local version")?;
        let newer = if setup.as_deref() == Some(LEGACY) {
            target >= shell && target >= [1, 5, 0]
        } else if let Some(core) = &setup {
            let core = version(core).ok_or("Invalid Setup version")?;
            target >= shell && target >= core && (target > shell || target > core)
        } else {
            target > shell
        };
        let name = if setup.is_some() {
            "Setup.exe".to_owned()
        } else {
            format!("PonieWinShell-{latest}-windows-x64.zip")
        };
        let package = |name: &str| {
            let asset = data["assets"]
                .as_array()
                .and_then(|a| {
                    a.iter()
                        .find(|v| v["name"] == name && v["state"] == "uploaded")
                })
                .ok_or("Missing Windows x64 package")?;
            let size = asset["size"]
                .as_u64()
                .filter(|n| (1..=LIMIT).contains(n))
                .ok_or("Invalid package size")?;
            let digest = asset["digest"]
                .as_str()
                .and_then(|s| s.strip_prefix("sha256:"))
                .filter(|d| d.len() == 64 && d.bytes().all(|b| b.is_ascii_hexdigit()))
                .ok_or("Missing SHA-256 digest")?;
            Ok::<_, &'static str>((digest.to_owned(), size))
        };
        let (digest, size) = package(&name)?;
        // A ZIP cannot upgrade the machine-wide components managed by Setup.
        let delta = if newer && setup.is_none() {
            package(&format!("PonieWinShell-{latest}-delta-x64.zip"))
                .ok()
                .filter(|(_, bytes)| *bytes < size)
        } else {
            None
        };
        let news = data["body"]
            .as_str()
            .unwrap_or("")
            .lines()
            .map(|s| s.trim().trim_start_matches("- "))
            .filter(|s| !s.is_empty())
            .take(12)
            .map(|s| s.chars().take(500).collect())
            .collect();
        Ok(Self {
            version: latest.to_owned(),
            available: newer,
            setup,
            news,
            digest,
            size,
            delta,
        })
    }
}
pub fn check() -> Result<Release, &'static str> {
    let data = crate::win::https_bounded(HOST, LATEST, "PonieWinShell", 8000, 2 * 1024 * 1024)
        .ok_or("GitHub Releases unavailable. Try again later.")?;
    Release::parse(
        &serde_json::from_slice(&data).map_err(|_| "Invalid release metadata")?,
        VERSION,
        installation()?,
    )
}

// Only the verified installer requests elevation. The ZIP helper owns
// shutdown for portable builds. Setup manages the full stack itself.
pub fn prepare(
    release: Release,
    handoff: Option<String>,
    mut progress: impl FnMut(String),
) -> io::Result<()> {
    if !release.available {
        return Err(io::Error::other("Already up to date"));
    }
    let current = std::env::current_exe()?;
    let root = current
        .parent()
        .ok_or(io::Error::other("No install directory"))?;
    let script = root.join("tools/apply-update.ps1");
    if !script.is_file() || !root.join("VERSION").is_file() {
        return Err(io::Error::other(
            "Install the portable Windows package first",
        ));
    }
    let ps = std::path::PathBuf::from(
        std::env::var_os("SystemRoot").ok_or(io::Error::other("Windows directory missing"))?,
    )
    .join("System32/WindowsPowerShell/v1.0/powershell.exe");
    let shell = std::env::args().nth(1).as_deref() == Some("shell");
    let mut command = Command::new(ps);
    command
        .args([
            "-NoLogo",
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
        ])
        .arg(script)
        .arg("-Version")
        .arg(release.version)
        .arg("-Digest")
        .arg(release.digest)
        .arg("-Size")
        .arg(release.size.to_string())
        .arg("-Owner")
        .arg(std::process::id().to_string())
        .arg("-Mode")
        .arg(if shell { "shell" } else { "ui" });
    if release.setup.is_some() {
        command.arg("-Setup");
        if let Some(stamp) = handoff {
            command.arg("-Handoff").arg(stamp);
        }
    } else if let Some((digest, size)) = release.delta {
        command
            .arg("-DeltaDigest")
            .arg(digest)
            .arg("-DeltaSize")
            .arg(size.to_string());
    }
    let mut child = command
        .current_dir(root.parent().ok_or(io::Error::other("Invalid location"))?)
        .creation_flags(0x08000000)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()?;
    let mut error = String::from("Could not prepare update");
    for line in io::BufReader::new(child.stdout.take().unwrap()).lines() {
        let line = line?;
        if line == "READY" {
            return Ok(());
        }
        if let Some(msg) = line.strip_prefix("ERROR ") {
            error = msg.to_owned();
        } else if let Some(msg) = line.strip_prefix("STEP ") {
            progress(msg.to_owned());
        }
    }
    child.wait()?;
    Err(io::Error::other(error))
}

#[cfg(test)]
mod tests {
    use super::*;
    fn sample() -> Value {
        json!({"draft":false,"prerelease":false,"tag_name":"v1.10.0","body":"- One\n- Two","assets":[{"name":"PonieWinShell-1.10.0-windows-x64.zip","state":"uploaded","digest":format!("sha256:{}","1".repeat(64)),"size":8012}]})
    }
    #[test]
    fn zip_handoff_requires_matching_backup_and_known_helper() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        let stamp = "0123456789abcdef0123456789abcdef";
        let work = dir.join(format!(".PonieWinShell-{stamp}"));
        let backup = dir.join(format!("PonieWinShell-backup-{stamp}"));
        fs::create_dir(&work).unwrap();
        fs::create_dir_all(backup.join("tools")).unwrap();
        fs::write(work.join("release.zip"), b"test").unwrap();
        fs::write(backup.join("VERSION"), "1.3.0").unwrap();
        let script = backup.join("tools/apply-update.ps1");
        fs::write(&script, b"unknown").unwrap();
        assert_eq!(find_handoff(dir), None);
        if let Some(fixtures) = std::env::var_os("PONIE_TEST_OLD_UPDATERS") {
            for old in ["1.1.0", "1.2.0", "1.3.0"] {
                fs::write(backup.join("VERSION"), old).unwrap();
                fs::copy(Path::new(&fixtures).join(old), &script).unwrap();
                assert_eq!(find_handoff(dir).as_deref(), Some(stamp));
            }
            fs::write(backup.join("VERSION"), VERSION).unwrap();
            assert_eq!(find_handoff(dir), None);
            fs::write(backup.join("VERSION"), "1.3.0").unwrap();
            fs::remove_file(work.join("release.zip")).unwrap();
            assert_eq!(find_handoff(dir), None);
        }
    }
    #[test]
    fn full_update_uses_setup_and_handles_a_partial_upgrade() {
        let mut d = sample();
        let managed = |data: &Value, shell: &str, core: &str| {
            Release::parse(data, shell, Some(core.to_owned()))
        };
        assert!(managed(&d, "1.3.0", "1.3.0").is_err());
        let mut setup = d["assets"][0].clone();
        setup["name"] = json!("Setup.exe");
        setup["size"] = json!(9988);
        d["assets"].as_array_mut().unwrap().push(setup);
        let r = managed(&d, "1.10.0", "1.3.0").unwrap();
        assert!(r.available);
        assert_eq!(r.size, 9988);
        assert_eq!(r.view(0)["setup"], "1.3.0");
        assert_eq!(Release::parse(&d, "1.3.0", None).unwrap().size, 8012);
        assert!(!managed(&d, "1.10.0", "1.10.0").unwrap().available);
        assert!(!managed(&d, "1.11.0", "1.3.0").unwrap().available);
        assert!(!managed(&d, "1.3.0", "1.11.0").unwrap().available);
        for field in ["name", "state", "digest", "size"] {
            let mut bad = d.clone();
            bad["assets"][1][field] = json!("bad");
            assert!(managed(&bad, "1.3.0", "1.3.0").is_err());
        }
    }
    #[test]
    fn legacy_migration_requires_known_paths_and_matching_or_newer_setup() {
        let temp = tempfile::tempdir().unwrap();
        let old = temp.path().join("PonieShell").join(LEGACY).join("Komorebi");
        fs::create_dir_all(old.join("bin/ponie")).unwrap();
        for f in ["bin/ponie/komorebi.exe", "bin/komorebic.exe", "bin/AutoHotkey64.exe",
                  "komorebi.json", "applications.json"] {
            fs::write(old.join(f), b"").unwrap();
        }
        assert!(!legacy_layout(temp.path()));
        fs::write(old.join("niri-hotkeys.ahk"), b"").unwrap();
        assert!(legacy_layout(temp.path()));
        fs::create_dir(temp.path().join("PonieWinShell")).unwrap();
        assert!(!legacy_layout(temp.path()));
        let mut data = sample();
        let mut setup = data["assets"][0].clone();
        setup["name"] = json!("Setup.exe");
        data["assets"].as_array_mut().unwrap().push(setup);
        let offer = |d: &Value, v: &str| Release::parse(d, v, Some(LEGACY.into())).unwrap();
        data["tag_name"] = json!("v1.5.0");
        assert!(offer(&data, "1.5.0").available);
        assert!(!offer(&data, "1.5.1").available);
        data["tag_name"] = json!("v1.4.1");
        assert!(!offer(&data, "1.4.0").available);
    }
    #[test]
    fn delta_requires_a_smaller_verified_asset_and_a_full_zip() {
        let mut d = sample();
        let mut delta = d["assets"][0].clone();
        delta["name"] = json!("PonieWinShell-1.10.0-delta-x64.zip");
        delta["size"] = json!(400);
        d["assets"].as_array_mut().unwrap().push(delta);
        let parse = |data: &Value| Release::parse(data, "1.3.2", None).unwrap().delta;
        assert_eq!(parse(&d), Some(("1".repeat(64), 400)));
        for (field, value) in [
            ("size", json!(8012)),
            ("size", json!(0)),
            ("digest", json!("bad")),
            ("state", json!("new")),
            ("name", json!("PonieWinShell-1.9.9-delta-x64.zip")),
        ] {
            let mut bad = d.clone();
            bad["assets"][1][field] = value;
            assert!(parse(&bad).is_none());
        }
        d["assets"][0]["name"] = json!("Setup.exe");
        assert!(Release::parse(&d, "1.3.2", None).is_err());
        assert!(Release::parse(&d, "1.3.2", Some("1.3.2".into()))
            .unwrap()
            .delta
            .is_none());
    }
    #[test]
    fn numeric_order_and_no_downgrade() {
        let d = sample();
        assert!(Release::parse(&d, "1.9.9", None).unwrap().available);
        for v in ["1.10.0", "2.0.0"] {
            assert!(!Release::parse(&d, v, None).unwrap().available);
        }
        assert_eq!(
            Release::parse(&d, "1.0.0", None).unwrap().news,
            ["One", "Two"]
        );
    }
    #[test]
    fn reject_untrusted_release_values() {
        for field in ["draft", "prerelease", "tag_name", "assets"] {
            let mut data = sample();
            data[field] = json!(true);
            assert!(Release::parse(&data, "1.0.0", None).is_err());
        }
        for field in ["name", "digest", "size", "state"] {
            let mut data = sample();
            data["assets"][0][field] = json!("../bad");
            assert!(Release::parse(&data, "1.0.0", None).is_err());
        }
        for tag in [
            "1.0",
            "0.1.1.1",
            "2.0.0-beta",
            "2.0.1/..",
            "1.+1.0",
            "01.0.0",
        ] {
            assert!(version(tag).is_none());
        }
    }
    #[test]
    fn respect_opt_out_and_keep_unknown_settings() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        let file = root.join("update.json");
        fs::write(&file, r#"{"watch":false,"every_minutes":0,"unknown":12}"#).unwrap();
        assert_eq!(preferences(root), json!({"watch":false,"every_minutes":60}));
        assert!(watch(root, true));
        assert!(fs::read_to_string(&file)
            .unwrap()
            .contains("\"unknown\":12"));
        fs::write(&file, "broken").unwrap();
        assert!(!watch(root, false));
        assert_eq!(fs::read_to_string(file).unwrap(), "broken");
    }
    #[test]
    fn care_returns_one_resident_process() {
        let stats = crate::about::performance().unwrap();
        assert_eq!(stats["rows"][0]["mem"], stats["total"]);
        assert!(stats["total"].as_u64().unwrap() > 0);
        assert!(stats["rows"][0]["cpu"].as_f64().unwrap() >= 0.);
    }
}
