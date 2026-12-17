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
impl Release {
    pub fn view(&self, checked: u64) -> Value {
        json!({"installed":VERSION,"latest":self.version,"update":self.available,"news":self.news,"checked":checked})
    }
    fn parse(data: &Value, installed: &str) -> Result<Self, &'static str> {
        if data["draft"] != false || data["prerelease"] != false {
            return Err("Not a stable release");
        }
        let tag = data["tag_name"].as_str().unwrap_or("");
        let latest = tag.strip_prefix('v').ok_or("Invalid version tag")?;
        let newer = version(latest).ok_or("Invalid version")?
            > version(installed).ok_or("Unknown local version")?;
        let name = format!("PonieWinShell-{latest}-windows-x64.zip");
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
            news,
            digest: digest.to_owned(),
            size,
        })
    }
}
pub fn check() -> Result<Release, &'static str> {
    let data = crate::win::https_bounded(HOST, LATEST, "PonieWinShell", 8000, 2 * 1024 * 1024)
        .ok_or("GitHub Releases unavailable. Try again later.")?;
    Release::parse(
        &serde_json::from_slice(&data).map_err(|_| "Invalid release metadata")?,
        VERSION,
    )
}

// The installed helper downloads into a sibling, verifies it, and only then
// asks this process to release Qt and its AppBar. It never elevates.
pub fn prepare(release: Release, mut progress: impl FnMut(String)) -> io::Result<()> {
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
    let mut child = Command::new(ps)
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
        .arg(if shell { "shell" } else { "ui" })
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
    fn numeric_order_and_no_downgrade() {
        let d = sample();
        assert!(Release::parse(&d, "1.9.9").unwrap().available);
        for v in ["1.10.0", "2.0.0"] {
            assert!(!Release::parse(&d, v).unwrap().available);
        }
        assert_eq!(Release::parse(&d, "1.0.0").unwrap().news, ["One", "Two"]);
    }
    #[test]
    fn reject_untrusted_release_values() {
        for field in ["draft", "prerelease", "tag_name", "assets"] {
            let mut data = sample();
            data[field] = json!(true);
            assert!(Release::parse(&data, "1.0.0").is_err());
        }
        for field in ["name", "digest", "size", "state"] {
            let mut data = sample();
            data["assets"][0][field] = json!("../bad");
            assert!(Release::parse(&data, "1.0.0").is_err());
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
