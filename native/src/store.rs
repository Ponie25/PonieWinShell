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
        "windows" => {
            if !v["shortcuts"].is_object() {
                v["shortcuts"] = json!({})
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

    pub fn save(&self, name: &str, mut patch: Value) -> io::Result<bool> {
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
        let bytes = encode(&next)?;
        let changed = atomic(&path, &bytes, false)?;
        if changed {
            if let Err(e) = atomic(&self.root.join("last-good").join(file), &bytes, false) {
                eprintln!("last-good: {e}")
            }
        }
        Ok(changed)
    }

    pub fn update(&self, name: &str, key: &str, raw: &str) -> io::Result<()> {
        let value: Value = serde_json::from_str(raw)?;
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
