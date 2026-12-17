//! bin/rice-lyrics f311fd2. A cache miss requires explicit opt-in.
use crate::{store::atomic, win};
use regex::Regex;
use serde_json::{json, Value};
use sha1::{Digest, Sha1};
use std::{
    fs,
    path::{Path, PathBuf},
    sync::LazyLock,
};
const UA: &str =
    "DarkShadow's Shell lyrics widget (https://github.com/shadowww-dev/DarkShadowShell)";
fn parse(lrc: &str) -> Value {
    static TIME: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"\[(\d+):(\d+(?:\.\d+)?)\]").unwrap());
    static TAG: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\[[^\]]*\]").unwrap());
    let mut rows = vec![];
    for line in lrc.lines() {
        let text = TAG.replace_all(line, "");
        for c in TIME.captures_iter(line) {
            if let (Ok(m), Ok(s)) = (c[1].parse::<u32>(), c[2].parse::<f64>()) {
                let at = format!("{:.2}", m as f64 * 60. + s)
                    .parse::<f64>()
                    .unwrap_or_default();
                if at.is_finite() {
                    rows.push((at, text.trim().to_owned()))
                }
            }
        }
    }
    rows.sort_by(|a, b| a.0.total_cmp(&b.0));
    json!(rows)
}
fn query(s: &str) -> String {
    win::quote(s).replace('/', "%2F").replace("%20", "+")
}
fn get(path: &str) -> Option<Value> {
    let bytes = win::https("lrclib.net", &format!("/api/{path}"), UA, 8000)?;
    serde_json::from_slice(&bytes).ok()
}
fn synced(v: &Value) -> &str {
    v["syncedLyrics"].as_str().unwrap_or_default()
}
fn plain(v: &Value) -> &str {
    v["plainLyrics"].as_str().unwrap_or_default()
}
pub fn lookup(rice: &Path, artist: &str, title: &str, album: &str, duration: i32) -> Value {
    static VIDEO: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?i)\s*[\(\[][^\)\]]*(official|video|audio|lyrics?|hd|4k|visuali[sz]er)[^\)\]]*[\)\]]").unwrap()
    });
    static TOPIC: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\s*-\s*Topic$").unwrap());
    let t = VIDEO.replace_all(title.trim(), "");
    let a = TOPIC.replace(artist.trim(), "");
    let (artist, title, album) = (a.trim(), t.trim(), album.trim());
    let hash = win::hex(&Sha1::digest(
        format!("{}|{}", artist.to_lowercase(), title.to_lowercase()).as_bytes(),
    ));
    let path = PathBuf::from(std::env::var_os("USERPROFILE").unwrap_or_default())
        .join(format!(".cache/rice/lyrics/{hash}.json"));
    if path.is_file() {
        return fs::read(path)
            .ok()
            .and_then(|s| serde_json::from_slice(&s).ok())
            .unwrap_or(json!({}));
    }
    let cfg = rice.join("lyrics.json");
    if !cfg.is_file() {
        return json!({"off":true});
    }
    let Some(cfg) = fs::read(cfg)
        .ok()
        .and_then(|s| serde_json::from_slice::<Value>(&s).ok())
    else {
        return json!({});
    };
    if cfg["enabled"] != true {
        return json!({"off":true});
    }
    let mut q = format!(
        "get?artist_name={}&track_name={}",
        query(artist),
        query(title)
    );
    if !album.is_empty() {
        q.push_str(&format!("&album_name={}", query(album)))
    }
    if duration > 0 {
        q.push_str(&format!("&duration={duration}"))
    }
    let mut track = if artist.is_empty() { None } else { get(&q) };
    if !track
        .as_ref()
        .is_some_and(|v| !synced(v).is_empty() || !plain(v).is_empty())
    {
        track = get(&format!(
            "search?q={}",
            query(format!("{artist} {title}").trim())
        ))
        .and_then(|v| {
            let list = v.as_array()?;
            list.iter()
                .find(|v| !synced(v).is_empty())
                .or_else(|| list.first())
                .cloned()
        });
    }
    let v = track.as_ref().unwrap_or(&Value::Null);
    let out = json!({"synced":parse(synced(v)),"plain":plain(v),"found":!plain(v).is_empty()||!synced(v).is_empty()});
    if track.is_some() {
        let _ = atomic(&path, out.to_string().as_bytes(), false);
    }
    out
}
#[test]
fn stamps_and_opt_in() {
    assert_eq!(
        parse("[00:15.20][00:01.5] One\n[ar:sample]\n[01:00] Two"),
        json!([[1.5, "One"], [15.2, "One"], [60.0, "Two"]])
    );
    let dir = tempfile::tempdir().unwrap();
    assert_eq!(
        lookup(dir.path(), "fixture - Topic", "a (Official Video)", "", 0),
        json!({"off":true})
    );
}
