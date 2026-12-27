//! Schema and seeds from ponieshell/store.py, not from the user's live profile.
use serde_json::{json, Value};
use std::{
    fs,
    io::{self, Write},
    path::{Path, PathBuf},
    sync::LazyLock,
    time::Duration,
};

pub static DEFAULTS: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!("defaults.json")).expect("profile constants")
});
const SECTIONS: &[&str] = &[
    "desktop",
    "bar",
    "palette",
    "fonts",
    "hypr",
    "settings_app",
    "minimal",
    "effects",
    "shadows",
    "rofi",
    "notify",
    "sfx",
    "sound",
    "weather",
    "vibe",
    "region",
    "lyrics",
    "control_center",
    "hotcorner",
    "cc",
    "windows",
];

pub struct Store {
    pub root: PathBuf,
}

impl Default for Store {
    fn default() -> Self {
        let root = std::env::var_os("PONIESHELL_RICE_DIR")
            .filter(|s| !s.is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                PathBuf::from(std::env::var_os("USERPROFILE").expect("USERPROFILE"))
                    .join(".config/rice")
            });
        Self { root }
    }
}

fn filename(section: &str) -> io::Result<String> {
    match section {
        "windows" => Ok("windows-overrides.json".into()),
        "color_mode" => Ok("color-mode".into()),
        s if SECTIONS.contains(&s) => Ok(format!("{}.json", s.replace('_', "-"))),
        _ => Err(io::Error::other("Unknown profile section")),
    }
}

fn read(path: &Path) -> io::Result<Option<Value>> {
    match fs::read(path) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
        bytes => {
            let data: Value = serde_json::from_slice(&bytes?)?;
            if !data.is_object() {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidData,
                    "expected JSON object",
                ));
            }
            Ok(Some(data))
        }
    }
}

pub fn atomic(path: &Path, content: &[u8], seed: bool) -> io::Result<bool> {
    let dir = path
        .parent()
        .ok_or_else(|| io::Error::other("Missing profile directory"))?;
    fs::create_dir_all(dir)?;
    if fs::read(path).is_ok_and(|b| b == content) {
        return Ok(false);
    }
    let mut file = tempfile::NamedTempFile::new_in(dir)?;
    file.write_all(content)?;
    file.as_file().sync_all()?;
    if seed {
        return match file.persist_noclobber(path) {
            Ok(_) => Ok(true),
            Err(e) if e.error.kind() == io::ErrorKind::AlreadyExists => Ok(false),
            Err(e) => Err(e.error),
        };
    }
    match file.persist(path) {
        Ok(_) => Ok(true),
        Err(e) if matches!(e.error.raw_os_error(), Some(5 | 32)) => {
            std::thread::sleep(Duration::from_millis(1));
            e.file.persist(path).map(|_| true).map_err(|e| e.error)
        }
        Err(e) => Err(e.error),
    }
}

fn encode(v: &Value) -> io::Result<Vec<u8>> {
    let mut bytes = serde_json::to_vec_pretty(v)?;
    bytes.push(b'\n');
    Ok(bytes)
}

pub fn merge(mut base: Value, other: &Value) -> Value {
    if let Some(fields) = other.as_object() {
        base.as_object_mut().unwrap().extend(fields.clone());
    }
    base
}

// Keep archived and newly edited rules within the WM desktop_rules schema.
// Existing malformed entries can still be repaired one slot at a time.
pub(crate) fn validate_workspace_rules(rules: &Value) -> io::Result<()> {
    let Some(entries) = rules.as_object() else {
        return Err(io::Error::other("komorebiWorkspaces must be an object"));
    };
    for (key, rule) in entries {
        if key != "default"
            && !key
                .parse::<u8>()
                .is_ok_and(|n| (1..=20).contains(&n) && key == &n.to_string())
        {
            return Err(io::Error::other(format!(
                "Workspace {key}: expected 1–20 or default"
            )));
        }
        let Some(fields) = rule.as_object() else {
            return Err(io::Error::other(format!("Workspace {key}: invalid rule")));
        };
        for (field, value) in fields {
            let valid = match field.as_str() {
                "columns" => matches!(value.as_u64(), Some(1..=8)),
                "layout" => matches!(
                    value.as_str(),
                    Some(
                        "Scrolling"
                            | "Floating"
                            | "BSP"
                            | "Grid"
                            | "Columns"
                            | "Rows"
                            | "VerticalStack"
                            | "HorizontalStack"
                            | "RightMainVerticalStack"
                            | "UltrawideVerticalStack"
                    )
                ),
                "align" => matches!(value.as_str(), Some("Left" | "Center" | "Right")),
                "insert" => matches!(value.as_str(), Some("Left" | "Focused" | "Right")),
                _ => false,
            };
            if !valid {
                let range = if field == "columns" { " (1–8)" } else { "" };
                return Err(io::Error::other(format!(
                    "Workspace {key}: invalid {field}{range}"
                )));
            }
        }
    }
    Ok(())
}

fn normalize(name: &str, mut data: Value) -> Value {
    let seeds = &DEFAULTS["seeds"];
    let mut result = match name {
        "desktop" => {
            for k in ["dock", "icons"] {
                if !data[k].is_object() {
                    data[k] = json!({})
                }
            }
            data["dock"]
                .as_object_mut()
                .unwrap()
                .retain(|k, v| match k.as_str() {
                    "apps" | "mods" => v.as_array().is_some_and(|a| a.iter().all(Value::is_string)),
                    "enabled" | "hover" | "reserve" | "pinnedStartup" | "pinButton"
                    | "appsButton" | "appMenu" | "media" | "nowText" | "background"
                    | "minimalBackground" | "tint" | "shade" => v.is_boolean(),
                    "iconSize" | "gap" | "magnify" => v.is_number(),
                    _ => true,
                });
            return data;
        }
        "bar" => return crate::bar::normalize(data),
        "fonts" => {
            data.as_object_mut()
                .unwrap()
                .retain(|_, v| !v.is_null() && v != "");
            seeds[name].clone()
        }
        "hypr" => {
            if !data["anim"].is_object() {
                data["anim"] = json!({"style":"emphasized"})
            }
            return data;
        }
        "settings_app" => DEFAULTS["settings"].clone(),
        "sfx" => DEFAULTS["sfx"].clone(),
        "hotcorner" => json!({"clipboard":true}),
        "cc" => json!({"engine":"shell","dnd":false}),
        "control_center" => return data,
        _ => seeds.get(name).cloned().unwrap_or_else(|| json!({})),
    };
    result = merge(result, &data);
    let v = &mut result;
    let integer = |x: &Value, lo: i64, hi: i64, d: i64| {
        json!(x
            .as_i64()
            .or_else(|| x.as_f64().map(|f| f as i64))
            .or_else(|| x.as_str()?.trim().parse().ok())
            .or_else(|| x.as_bool().map(i64::from))
            .unwrap_or(d)
            .clamp(lo, hi))
    };
    match name {
        "minimal" => {
            for k in ["on", "solid"] {
                v[k] = json!(v[k] == true)
            }
            v["bar"] = json!(v["bar"] != false);
            if !matches!(v["frame"].as_str(), Some("double" | "single" | "thin")) {
                v["frame"] = json!("double")
            }
            v["width"] = integer(&v["width"], 1, 8, 3);
        }
        "effects" => {
            for k in [
                "lite",
                "keep_blur",
                "keep_anim",
                "keep_gaps",
                "keep_shadows",
                "dnd",
                "edge",
            ] {
                v[k] = json!(v[k] == true)
            }
        }
        "shadows" => {
            for k in ["enabled", "bar", "panels", "widgets", "notifications"] {
                v[k] = json!(v.get(k).is_none_or(|x| x == true))
            }
            v["size"] = integer(&v["size"], 4, 40, 18);
            v["strength"] = integer(&v["strength"], 0, 100, 45);
        }
        "rofi" => {
            if !v["icon_scale"]
                .as_f64()
                .is_some_and(|x| (50.0..=100.0).contains(&x))
            {
                v["icon_scale"] = json!(100)
            }
        }
        "sfx" => {
            for (key, default) in DEFAULTS["sfx"].as_object().unwrap() {
                if default.is_boolean() && !v[key].is_boolean() {
                    v[key] = default.clone()
                }
            }
            if !DEFAULTS["packs"].as_array().unwrap().contains(&v["pack"]) {
                v["pack"] = DEFAULTS["sfx"]["pack"].clone()
            }
            match v["volume"].as_f64() {
                None => v["volume"] = DEFAULTS["sfx"]["volume"].clone(),
                Some(x) if x < 0.0 => v["volume"] = json!(0),
                Some(x) if x > 100.0 => v["volume"] = json!(100),
                _ => {}
            }
        }
        "notify" => {
            // Older seeds made desktop content visible through the notification text.
            for (key, old) in [("popup_opacity", 0.30), ("opacity", 0.46)] {
                let default = &seeds["notify"][key];
                v[key] = match crate::bar::number(&v[key]) {
                    Some(n) if n.is_finite() && n != old => json!(n.clamp(0.84, 1.0)),
                    _ => default.clone(),
                };
            }
        }
        "windows" => {
            if !v["shortcuts"].is_object() {
                v["shortcuts"] = json!({})
            }
            // Preserve an explicitly disabled or remapped Capture on upgrade.
            let keys = &mut v["shortcuts"];
            if !keys["snip_alt"].is_string()
                && (keys["snip"].as_str().is_some_and(|s| s != "Print")
                    || keys
                        .as_object()
                        .unwrap()
                        .values()
                        .any(|k| matches!(k.as_str(), Some("Meta+Shift+S" | "Win+Shift+S"))))
            {
                keys["snip_alt"] = json!("");
            }
            for (key, pair) in DEFAULTS["shortcuts"].as_object().unwrap() {
                if !v["shortcuts"][key].is_string() {
                    v["shortcuts"][key] = pair[1].clone()
                }
            }
        }
        _ => {}
    }
    result
}

impl Store {
    pub fn snapshot_last_good(&self) -> io::Result<()> {
        for &section in SECTIONS.iter().chain(["color_mode"].iter()) {
            if section == "vibe" {
                continue;
            }
            let file = filename(section)?;
            let path = self.root.join(&file);
            if !path.is_file() {
                continue;
            }
            let bytes = if section == "color_mode" {
                fs::read(path)?
            } else if let Ok(Some(v)) = read(&path) {
                encode(&v)?
            } else {
                continue;
            };
            atomic(&self.root.join("last-good").join(file), &bytes, false)?;
        }
        Ok(())
    }
    pub fn load(&self) -> io::Result<Value> {
        let mut result = json!({});
        for &section in SECTIONS {
            let file = filename(section)?;
            let path = self.root.join(&file);
            let initial = DEFAULTS["seeds"].get(section);
            if section != "control_center" && !path.try_exists()? {
                if let Some(data) = initial {
                    atomic(&path, &encode(data)?, true)?;
                }
            }
            let raw = read(&path)
                .unwrap_or_else(|err| {
                    eprintln!("{file}: {err}");
                    read(&self.root.join("last-good").join(file)).unwrap_or_default()
                })
                .or_else(|| initial.cloned())
                .unwrap_or_else(|| json!({}));
            result[section] = normalize(section, raw);
        }
        let mode = self.root.join("color-mode");
        if !mode.try_exists()? {
            atomic(&mode, b"auto\n", true)?;
        }
        let text = fs::read_to_string(mode).unwrap_or_default();
        result["color_mode"] = json!(if text.trim().is_empty() {
            "auto"
        } else {
            text.trim()
        });
        Ok(result)
    }

    // Serialize shell and CLI writers across the complete read/modify/replace sequence.
    fn settings_lock(&self) -> io::Result<fs::File> {
        fs::create_dir_all(&self.root)?;
        let lock = fs::OpenOptions::new()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(self.root.join(".settings-app.lock"))?;
        lock.lock()?;
        Ok(lock)
    }

    // Edit just one slot against the current disk value, not the QML snapshot.
    // Null means unpin. An unrelated edit must survive an Undo.
    pub fn edit_workspace(&self, key: &str, expected: &Value, next: &Value) -> io::Result<bool> {
        let desired = if next.is_null() {
            json!({})
        } else {
            next.clone()
        };
        validate_workspace_rules(&json!({(key):desired}))?;
        let _lock = self.settings_lock()?;
        let path = self.root.join(filename("settings_app")?);
        let mut settings = read(&path)?.unwrap_or_else(|| json!({}));
        let rules = settings
            .as_object_mut()
            .unwrap()
            .entry("komorebiWorkspaces")
            .or_insert_with(|| json!({}));
        let rules = rules
            .as_object_mut()
            .ok_or_else(|| io::Error::other("Invalid workspace map"))?;
        if rules.get(key).unwrap_or(&Value::Null) != expected {
            return Ok(false);
        }
        if next.is_null() {
            rules.remove(key);
        } else {
            rules.insert(key.to_owned(), next.clone());
        }
        self.write_section(&path, &settings)?;
        Ok(true)
    }

    pub fn save(&self, name: &str, mut patch: Value) -> io::Result<bool> {
        let _lock = (name == "settings_app")
            .then(|| self.settings_lock())
            .transpose()?;
        let file = filename(name)?;
        let path = self.root.join(&file);
        if name == "color_mode" {
            let mode = patch.as_str().unwrap_or_default().trim();
            return atomic(
                &path,
                format!("{}\n", if mode.is_empty() { "auto" } else { mode }).as_bytes(),
                false,
            );
        }
        let existing = read(&path)?.unwrap_or_else(|| json!({}));
        if !patch.is_object() {
            return Err(io::Error::other("Expected section object"));
        }
        if name == "bar" && patch["layout"].is_object() {
            crate::bar::extensions(&existing["layout"], &mut patch["layout"])
        }
        let mut next = merge(existing, &patch);
        if name == "minimal" && (next["on"] != true || next["bar"] == false) {
            let map = next.as_object_mut().unwrap();
            map.remove("prev_style");
            map.remove("prev_ws");
        }
        self.write_section(&path, &next)
    }

    fn write_section(&self, path: &Path, next: &Value) -> io::Result<bool> {
        let file = path
            .file_name()
            .ok_or_else(|| io::Error::other("Missing section file"))?;
        let bytes = encode(next)?;
        let changed = atomic(path, &bytes, false)?;
        if changed {
            if let Err(e) = atomic(&self.root.join("last-good").join(file), &bytes, false) {
                eprintln!("last-good: {e}")
            }
        }
        Ok(changed)
    }

    pub fn reset_ponie(&self) -> io::Result<()> {
        for (name, seed) in DEFAULTS["seeds"].as_object().unwrap() {
            if name == "control_center" {
                continue;
            }
            let mut initial = seed.clone();
            if name == "settings_app" {
                initial["komorebiWorkspaces"] = json!({});
                initial["extendedWorkspaceKeys"] = json!(false);
            }
            self.save(name, initial)?;
        }
        self.save("color_mode", json!("auto"))?;
        Ok(())
    }

    pub fn update(&self, name: &str, key: &str, raw: &str) -> io::Result<()> {
        let value: Value = serde_json::from_str(raw)?;
        // color-mode is plain text. Both the Settings and shell bridges
        // use update(), whereas the CLI already goes directly to save().
        if name == "color_mode" {
            if !matches!(value.as_str(), Some("light" | "dark" | "auto")) {
                return Err(io::Error::other("Unknown appearance mode"));
            }
            self.save(name, value)?;
            return Ok(());
        }
        let mut patch = json!({(key):value});
        match name {
            "bar" if key == "layout" => {
                patch[key] = crate::bar::clean(&value);
                patch["island_off"] = json!(patch[key]["available"]
                    .as_array()
                    .unwrap()
                    .contains(&json!("island")));
            }
            "bar" => patch[key] = crate::bar::validate(key, &value)?,
            "hypr" => patch = json!({"anim":merge(self.load()?["hypr"]["anim"].clone(),&patch)}),
            "minimal" => {
                read(&self.root.join("minimal.json"))?;
                let profile = self.load()?;
                let old = &profile["minimal"];
                let bar = &profile["bar"];
                patch["v"] = json!(2);
                let next = merge(old.clone(), &patch);
                let want = next["on"] == true && next["bar"] == true;
                if want != (old["on"] == true && old["bar"] == true) {
                    if want {
                        patch["prev_style"] = bar["style"].clone();
                        patch["prev_ws"] = bar["ws_style"].clone();
                        self.save("bar", json!({"style":"flat","ws_style":"numbers"}))?;
                    } else if old.get("prev_style").is_some() {
                        let mut back = json!({});
                        if bar["style"] == "flat" {
                            back["style"] = old["prev_style"].clone()
                        }
                        if bar["ws_style"] == "numbers" {
                            back["ws_style"] = old.get("prev_ws").cloned().unwrap_or(json!("dots"))
                        }
                        if back != json!({}) {
                            self.save("bar", back)?;
                        }
                    }
                }
            }
            "notify" | "rofi" if matches!(key, "opacity" | "popup_opacity") => {
                patch[key] = json!(crate::bar::number(&value)
                    .ok_or_else(|| io::Error::other("Invalid opacity"))?)
            }
            _ => {}
        }
        self.save(name, patch)?;
        Ok(())
    }
}

#[test]
fn notification_contrast_and_capture_defaults() {
    let profile = normalize("notify", json!({"popup_opacity":0.3, "opacity":0.46}));
    assert_eq!(profile["popup_opacity"], 0.94);
    assert_eq!(profile["opacity"], 0.90);
    assert_eq!(profile["quiet_windows"], true);
    let custom = normalize(
        "notify",
        json!({"popup_opacity":0.98,"opacity":0.5,"quiet_windows":false}),
    );
    assert_eq!(custom["popup_opacity"], 0.98);
    assert_eq!(custom["opacity"], 0.84);
    assert_eq!(custom["quiet_windows"], false);
    let keys = |k| normalize("windows", json!({"shortcuts":k}))["shortcuts"].clone();
    for k in [json!({}), json!({"snip":"Print"})] {
        let defaults = keys(k);
        assert_eq!(defaults["snip"], "Print");
        assert_eq!(defaults["snip_alt"], "Meta+Shift+S");
        assert_eq!(defaults["snip_full"], "Shift+Print");
    }
    for k in [
        json!({"snip":""}),
        json!({"snip":"Win+Shift+S"}),
        json!({"snip":"F3"}),
        json!({"launcher":"Meta+Shift+S"}),
        json!({"snip_alt":""}),
    ] {
        assert_eq!(keys(k)["snip_alt"], "");
    }
}

#[cfg(test)]
mod workspace_tests {
    use super::*;
    #[test]
    fn appearance_updates_use_the_existing_scalar_profile() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store { root: dir.path().into() };
        let prefs = br#"{"shellTheme":"golden","liveGlass":true,"future":0}"#;
        fs::write(store.root.join("settings-app.json"), prefs).unwrap();
        for mode in ["light", "dark", "auto"] {
            store.update("color_mode", "", &json!(mode).to_string()).unwrap();
            assert_eq!(fs::read_to_string(store.root.join("color-mode")).unwrap(), format!("{mode}\n"));
            assert_eq!(store.load().unwrap()["color_mode"], mode);
        }
        assert!(store.update("color_mode", "", "false").is_err());
        assert_eq!(store.load().unwrap()["color_mode"], "auto");
        assert_eq!(fs::read(store.root.join("settings-app.json")).unwrap(), prefs);
    }
    #[test]
    fn archived_rules_validate_each_field_and_report_the_offending_slot() {
        assert!(validate_workspace_rules(&json!({"default": {}, "20":{"layout":"Floating"}, "1":{"columns":8,"insert":"Focused"}})).is_ok());
        for bad in [
            json!(null),
            json!({"columns":0}),
            json!({"columns":9}),
            json!({"layout":"Rows2"}),
            json!({"insert":"Center"}),
            json!({"align":"Focused"}),
            json!({"unknown":0}),
        ] {
            let err = validate_workspace_rules(&json!({"1":{},"9":bad})).unwrap_err();
            assert!(err.to_string().contains("Workspace 9"));
        }
        assert!(validate_workspace_rules(&json!({"09":{}})).is_err());
    }
    #[test]
    fn stale_undo_cannot_overwrite_a_newer_rule() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store {
            root: dir.path().into(),
        };
        let old = json!({"columns":3});
        let new = json!({"columns":4});
        let outside = json!({"layout":"Floating"});
        assert!(store.edit_workspace("1", &Value::Null, &old).unwrap());
        assert!(store.edit_workspace("1", &old, &new).unwrap());
        assert!(store.edit_workspace("5", &Value::Null, &outside).unwrap());
        assert!(store.edit_workspace("1", &new, &old).unwrap());
        assert!(store.edit_workspace("1", &old, &outside).unwrap());
        assert!(!store.edit_workspace("1", &old, &Value::Null).unwrap());
        let pins = &store.load().unwrap()["settings_app"]["komorebiWorkspaces"];
        assert_eq!(pins["5"], outside);
        assert_eq!(pins["1"], outside);
        assert!(store.edit_workspace("21", &Value::Null, &old).is_err());
    }
    #[test]
    fn reset_clears_pins_defaults_and_keeps_unrelated_data() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store {
            root: dir.path().into(),
        };
        store
            .save(
                "settings_app",
                json!({"komorebiWorkspaces":{"default":{},"1":{},"9":{"layout":"Floating"}},
            "extendedWorkspaceKeys":true,"unrelated":123}),
            )
            .unwrap();
        store.reset_ponie().unwrap();
        let file = read(&dir.path().join("settings-app.json"))
            .unwrap()
            .unwrap();
        assert_eq!(file["komorebiWorkspaces"], json!({}));
        assert_eq!(file["extendedWorkspaceKeys"], false);
        assert_eq!(file["unrelated"], 123);
        assert_eq!(
            file,
            read(&dir.path().join("last-good/settings-app.json"))
                .unwrap()
                .unwrap()
        );
    }
}
