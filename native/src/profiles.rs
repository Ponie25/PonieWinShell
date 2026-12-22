//! bin/rice-profile, bin/rice-backup (f311fd2) and backend/profiles.py.
//! Never unpack an archive directly over the running shell's profile.
use crate::store::atomic;
use flate2::{read::GzDecoder, write::GzEncoder, Compression};
use serde_json::{json, Value};
use std::{
    collections::HashSet,
    fs::{self, File},
    io::{self, Read},
    path::{Path, PathBuf},
    time::SystemTime,
};
use tempfile::NamedTempFile;
use windows_sys::Win32::{Foundation::SYSTEMTIME, System::SystemInformation::GetLocalTime};

const LIMIT: u64 = 400 * 1024 * 1024;
const PREFIX: &str = "home/.config/rice/";
const APP: &str = "DarkShadow's Shell";
fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "Invalid profile entry")
}
fn valid_part(value: &str) -> bool {
    let stem = value
        .split('.')
        .next()
        .unwrap_or_default()
        .trim_end()
        .to_ascii_uppercase();
    !value.is_empty()
        && !value.ends_with(['.', ' '])
        && !value.chars().any(|c| c < ' ' || "\\/:*?\"<>|".contains(c))
        && !matches!(
            stem.as_str(),
            "CON" | "PRN" | "AUX" | "NUL" | "CONIN$" | "CONOUT$"
        )
        && !["COM", "LPT"].iter().any(|p| {
            stem.strip_prefix(p)
                .is_some_and(|n| n.chars().count() == 1 && "123456789¹²³".contains(n))
        })
}
fn check(name: &str) -> io::Result<&str> {
    let name = name.trim();
    if name.chars().count() > 40
        || name.eq_ignore_ascii_case("active")
        || !valid_part(name)
        || name
            .chars()
            .enumerate()
            .any(|(i, c)| !(c.is_alphanumeric() || c == '_' || i > 0 && " .+-".contains(c)))
    {
        return Err(io::Error::other(
            "Use a name of up to 40 letters, numbers, spaces, . + -",
        ));
    }
    Ok(name)
}
fn link(meta: &fs::Metadata) -> bool {
    use std::os::windows::fs::MetadataExt;
    meta.file_attributes() & 0x400 != 0
}
fn destination(root: &Path, relative: &str) -> io::Result<PathBuf> {
    let mut p = root.to_owned();
    for part in relative.split('/') {
        if !valid_part(part) {
            return Err(invalid());
        }
        p.push(part);
        match p.symlink_metadata() {
            Ok(meta) if link(&meta) => return Err(invalid()),
            Err(e) if e.kind() != io::ErrorKind::NotFound => return Err(e),
            _ => {}
        }
    }
    Ok(p)
}
fn picture(path: &Path) -> bool {
    path.extension().is_some_and(|e| {
        matches!(
            e.to_string_lossy().to_lowercase().as_str(),
            "jpg" | "jpeg" | "png" | "bmp"
        )
    })
}
fn files(dir: &Path, prefix: &str, out: &mut Vec<(String, PathBuf)>) -> io::Result<()> {
    for entry in fs::read_dir(dir)? {
        let path = entry?.path();
        let name = path
            .file_name()
            .and_then(|s| s.to_str())
            .ok_or_else(invalid)?;
        let meta = path.symlink_metadata()?;
        if link(&meta) {
            continue;
        }
        if meta.is_dir() && !matches!(name, "cache" | "tmp" | ".cache") {
            files(&path, &format!("{prefix}{name}/"), out)?;
        } else if meta.is_file() && !name.ends_with(".tmp") && !name.ends_with(".lock") {
            out.push((format!("{prefix}{name}"), path));
        }
    }
    Ok(())
}
fn archive(path: &Path) -> io::Result<tar::Archive<GzDecoder<File>>> {
    let file = File::open(path)?;
    if file.metadata()?.len() > LIMIT {
        return Err(invalid());
    }
    Ok(tar::Archive::new(GzDecoder::new(file)))
}
fn metadata(entries: &mut tar::Entries<GzDecoder<File>>) -> io::Result<Value> {
    let mut item = entries.next().ok_or_else(invalid)??;
    if !item.header().entry_type().is_file()
        || item.path_bytes() != &b"backup.json"[..]
        || item.size() > LIMIT
    {
        return Err(invalid());
    }
    let meta: Value = serde_json::from_reader(&mut item)?;
    if meta["app"] != APP || meta["format"].as_i64() != Some(1) {
        return Err(invalid());
    }
    Ok(meta)
}
fn commit(file: NamedTempFile, dest: &Path) -> io::Result<()> {
    file.as_file().sync_all()?;
    match file.persist(dest) {
        Ok(_) => Ok(()),
        Err(e) if matches!(e.error.raw_os_error(), Some(5 | 32)) => {
            std::thread::sleep(std::time::Duration::from_millis(1));
            e.file.persist(dest).map(|_| ()).map_err(|e| e.error)
        }
        Err(e) => Err(e.error),
    }
}
fn same(a: &Path, b: &Path) -> io::Result<bool> {
    let mut a = File::open(a)?;
    let mut b = File::open(b)?;
    if a.metadata()?.len() != b.metadata()?.len() {
        return Ok(false);
    }
    let mut x = [0; 16384];
    let mut y = [0; 16384];
    loop {
        let n = a.read(&mut x)?;
        if n == 0 {
            return Ok(true);
        }
        b.read_exact(&mut y[..n])?;
        if x[..n] != y[..n] {
            return Ok(false);
        }
    }
}

// Old archives have no explicit flag for a complete backup. Require all of
// the core files seeded by Store::load except the optional WM settings.
fn stage_missing_layout_files(
    root: &Path,
    seen: &HashSet<String>,
    staged: &mut Vec<(PathBuf, NamedTempFile)>,
) -> io::Result<()> {
    const CORE: &[&str] = &[
        "color-mode",
        "bar.json",
        "palette.json",
        "fonts.json",
        "hypr.json",
        "minimal.json",
        "effects.json",
        "shadows.json",
        "rofi.json",
        "notify.json",
        "windows-overrides.json",
    ];
    let contains = |name: &str| seen.contains(&root.join(name).to_string_lossy().to_lowercase());
    if !CORE.iter().all(|file| contains(file)) {
        return Ok(());
    }
    for name in ["windows-tools.json", "settings-app.json"] {
        if contains(name) {
            continue;
        }
        let path = destination(root, name)?;
        if !path.try_exists()? {
            continue;
        }
        let mut current: Value = serde_json::from_reader(File::open(&path)?)?;
        let changed = if name == "settings-app.json" {
            current
                .as_object_mut()
                .and_then(|o| o.remove("komorebiWorkspaces"))
                .is_some()
        } else {
            crate::workspace_tools::clear_layout_overrides(&mut current)
        };
        if changed {
            // Commit and roll back with the other files in the restore.
            let mut temp = tempfile::Builder::new().suffix(".tmp").tempfile_in(root)?;
            serde_json::to_writer_pretty(&mut temp, &current)?;
            staged.push((path, temp));
        }
    }
    Ok(())
}

#[derive(Clone)]
pub struct Profiles {
    pub rice: PathBuf,
    pub folder: PathBuf,
    pub walls: PathBuf,
    pub current_wall: Option<PathBuf>,
}
impl Profiles {
    pub fn new(rice: PathBuf, home: &Path, pictures: &Path) -> Self {
        let live = rice == home.join(".config/rice");
        let base = if live {
            home.to_owned()
        } else {
            rice.join(".cache")
        };
        let pics = if live && !pictures.as_os_str().is_empty() {
            pictures.to_owned()
        } else {
            base.join("Pictures")
        };
        Self {
            rice,
            folder: base.join(".local/share/rice/profiles"),
            walls: pics.join("Wallpapers"),
            current_wall: None,
        }
    }
    fn file(&self, name: &str) -> io::Result<PathBuf> {
        destination(&self.folder, &format!("{}.dsbackup", check(name)?))
    }
    fn active(&self) -> String {
        fs::read_to_string(self.folder.join("active"))
            .ok()
            .and_then(|s| check(&s).ok().map(str::to_owned))
            .unwrap_or_default()
    }
    pub fn list(&self) -> io::Result<Value> {
        let mut rows = Vec::new();
        if self.folder.try_exists()? {
            for entry in fs::read_dir(&self.folder)? {
                let path = entry?.path();
                let Some(name) = path.file_stem().and_then(|s| s.to_str()) else {
                    continue;
                };
                if self.file(name).ok().as_ref() != Some(&path) {
                    continue;
                }
                let Ok(mut tar) = archive(&path) else {
                    continue;
                };
                let Ok(meta) = metadata(&mut tar.entries()?) else {
                    continue;
                };
                let wall = meta["wallpaper"]
                    .as_str()
                    .and_then(|s| {
                        if valid_part(s) {
                            destination(&self.walls, s).ok()
                        } else {
                            None
                        }
                    })
                    .filter(|p| picture(p) && p.is_file())
                    .map(|p| {
                        cxx_qt_lib::QUrl::from_local_file(&cxx_qt_lib::QString::from(
                            p.to_string_lossy().as_ref(),
                        ))
                        .to_string()
                    })
                    .unwrap_or_default();
                rows.push(json!({"name":name,"made":meta["made"].as_str().unwrap_or(""),"wallpaper":wall,"size":path.metadata()?.len()}));
            }
        }
        rows.sort_by_key(|row| row["name"].as_str().unwrap().to_lowercase());
        let active = self.active();
        let known = rows.iter().any(|v| v["name"] == active);
        Ok(json!({"profiles":rows,"active":if known{active}else{String::new()}}))
    }
    fn save(&self, name: &str) -> io::Result<()> {
        let path = self.file(name)?;
        let mut all = vec![];
        files(&self.rice, PREFIX, &mut all)?;
        let count = all.len();
        let mut wall = String::new();
        let mut original = String::new();
        if let Some(p) = self
            .current_wall
            .as_ref()
            .filter(|p| picture(p) && p.is_file() && !p.is_symlink())
        {
            wall = p.file_name().unwrap().to_string_lossy().to_string();
            original = p.to_string_lossy().to_string();
            all.push((format!("wallpaper/{wall}"), p.clone()));
        }
        let mut t = SYSTEMTIME::default();
        // The unowned pointer refers to our initialized SYSTEMTIME on the stack.
        unsafe { GetLocalTime(&mut t) };
        let made = format!(
            "{:04}-{:02}-{:02} {:02}:{:02}",
            t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute
        );
        let meta = json!({"format":1,"app":APP,"made":made,"version":"","host":std::env::var("COMPUTERNAME").unwrap_or_default(),"wallpaper":wall,"wallpaper_path":original,"files":count});
        let mut tmp = NamedTempFile::new_in(&self.folder)?;
        let mut tar = tar::Builder::new(GzEncoder::new(&mut tmp, Compression::best()));
        tar.follow_symlinks(false);
        let data = serde_json::to_vec_pretty(&meta)?;
        let mut header = tar::Header::new_gnu();
        header.set_size(data.len() as u64);
        header.set_mode(0o644);
        header.set_mtime(
            SystemTime::now()
                .duration_since(SystemTime::UNIX_EPOCH)
                .unwrap_or_default()
                .as_secs(),
        );
        header.set_cksum();
        tar.append_data(&mut header, "backup.json", &data[..])?;
        let mut total = 0;
        for (key, p) in all {
            total += p.metadata()?.len();
            if total > LIMIT {
                return Err(invalid());
            }
            tar.append_path_with_name(p, key)?;
        }
        tar.into_inner()?.finish()?;
        if tmp.as_file().metadata()?.len() > LIMIT {
            return Err(invalid());
        }
        commit(tmp, &path)
    }
    fn restore(&self, name: &str, old: &str) -> io::Result<Option<PathBuf>> {
        let mut tar = archive(&self.file(name)?)?;
        let mut entries = tar.entries()?;
        let meta = metadata(&mut entries)?;
        let mut staged = Vec::new();
        let mut seen = HashSet::new();
        let mut rice_files = 0u64;
        let mut wall = None;
        let mut total = 0;
        for item in entries {
            let mut item = item?;
            if !item.header().entry_type().is_file() || item.size() > LIMIT - total {
                return Err(invalid());
            }
            total += item.size();
            let key = String::from_utf8(item.path_bytes().to_vec()).map_err(|_| invalid())?;
            let dest = if let Some(relative) = key.strip_prefix(PREFIX) {
                rice_files += 1;
                if matches!(
                    relative.to_ascii_lowercase().as_str(),
                    "version" | "repo" | "installed.sums"
                ) {
                    continue;
                }
                if relative
                    .split('/')
                    .next()
                    .unwrap()
                    .eq_ignore_ascii_case(".cache")
                {
                    return Err(invalid());
                }
                destination(&self.rice, relative)?
            } else if let Some(file) = key.strip_prefix("wallpaper/") {
                if !valid_part(file) || !picture(Path::new(file)) || meta["wallpaper"] != file {
                    return Err(invalid());
                }
                let dest = destination(&self.walls, file)?;
                wall = Some(dest.clone());
                dest
            } else {
                return Err(invalid());
            };
            if !seen.insert(dest.to_string_lossy().to_lowercase()) {
                return Err(invalid());
            }
            let parent = dest.parent().ok_or_else(invalid)?;
            fs::create_dir_all(parent)?;
            let mut temp = tempfile::Builder::new()
                .suffix(".tmp")
                .tempfile_in(parent)?;
            if io::copy(&mut item, &mut temp)? != item.size() {
                return Err(invalid());
            }
            if dest
                .extension()
                .is_some_and(|s| s.eq_ignore_ascii_case("json"))
            {
                let parsed = serde_json::from_reader::<_, Value>(File::open(temp.path())?)?;
                if dest == self.rice.join("settings-app.json") {
                    if let Some(rules) = parsed.get("komorebiWorkspaces") {
                        crate::store::validate_workspace_rules(rules)?;
                    }
                }
            }
            staged.push((dest, temp));
        }
        // Consume the gzip trailer before committing any staged files.
        io::copy(&mut tar.into_inner(), &mut io::sink())?;
        if staged.is_empty() {
            return Err(invalid());
        }
        if meta["files"].as_u64() == Some(rice_files) {
            stage_missing_layout_files(&self.rice, &seen, &mut staged)?;
        }
        if !old.is_empty() && old != name && self.file(old)?.is_file() {
            self.save(old)?
        }
        let mut applied = Vec::new();
        let result = (|| -> io::Result<()> {
            for (dest, temp) in staged {
                let previous = if dest.try_exists()? {
                    if same(&dest, temp.path())? {
                        continue;
                    }
                    if wall.as_ref() == Some(&dest) {
                        return Err(io::Error::other(
                            "A different wallpaper with the same name already exists",
                        ));
                    }
                    let mut copy = tempfile::Builder::new()
                        .suffix(".tmp")
                        .tempfile_in(dest.parent().unwrap())?;
                    io::copy(&mut File::open(&dest)?, &mut copy)?;
                    Some(copy)
                } else {
                    None
                };
                commit(temp, &dest)?;
                applied.push((dest, previous));
            }
            self.activate(name)
        })();
        if let Err(err) = result {
            for (dest, previous) in applied.into_iter().rev() {
                let rollback = if let Some(file) = previous {
                    commit(file, &dest)
                } else {
                    fs::remove_file(&dest)
                };
                if let Err(e) = rollback {
                    eprintln!("Rollback failed for {}: {e}", dest.display())
                }
            }
            return Err(err);
        }
        Ok(wall)
    }
    fn activate(&self, name: &str) -> io::Result<()> {
        atomic(
            &destination(&self.folder, "active")?,
            format!("{name}\n").as_bytes(),
            false,
        )?;
        Ok(())
    }
    pub fn run(&self, action: &str, name: &str) -> io::Result<Option<PathBuf>> {
        if action == "list" {
            return Ok(None);
        }
        let name = check(name)?;
        fs::create_dir_all(&self.folder)?;
        let old = self.active();
        match action {
            "save" => {
                self.save(name)?;
                if old.is_empty() {
                    self.activate(name)?
                }
            }
            "use" => return self.restore(name, &old),
            "delete" => {
                fs::remove_file(self.file(name)?)?;
                if old == name {
                    fs::remove_file(destination(&self.folder, "active")?)?;
                }
            }
            _ => return Err(invalid()),
        }
        Ok(None)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn old_full_profile_clears_only_layout_overrides_and_partial_import_keeps_them() {
        for full in [false, true] {
            let temp = tempfile::tempdir().unwrap();
            let root = temp.path().join("rice");
            let profiles = Profiles::new(root.clone(), temp.path(), temp.path());
            fs::create_dir_all(&profiles.folder).unwrap();
            if full {
                crate::store::Store { root: root.clone() }.load().unwrap();
                fs::remove_file(root.join("settings-app.json")).unwrap();
            } else {
                fs::write(root.join("bar.json"), b"{}").unwrap();
            }
            profiles.save("old").unwrap();
            let tools = json!({"record":{"fps":60},"isolate":false,"rules":[{"match":"x","float":true}],
                "border":4,"border_single":"#aabbcc","gaps":{"inner":4,"outer":16},"movementMs":333});
            let settings =
                json!({"language":"vi","komorebiWorkspaces":{"9":{"layout":"Floating"}}});
            fs::write(root.join("windows-tools.json"), tools.to_string()).unwrap();
            fs::write(root.join("settings-app.json"), settings.to_string()).unwrap();
            profiles.restore("old", "").unwrap();
            let read = |name: &str| {
                serde_json::from_reader::<_, Value>(File::open(root.join(name)).unwrap()).unwrap()
            };
            if full {
                assert_eq!(
                    read("windows-tools.json"),
                    json!({"record":tools["record"],"isolate":false,"rules":tools["rules"]})
                );
                assert_eq!(read("settings-app.json"), json!({"language":"vi"}));
            } else {
                assert_eq!(read("windows-tools.json"), tools);
                assert_eq!(read("settings-app.json"), settings);
            }
        }
    }
}
