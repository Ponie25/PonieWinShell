//! Widget commands from bin/desktop-set and bin/rice-vibe at f311fd2.
use serde_json::{json, Value};
use std::sync::LazyLock;

static OPTIONS: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!("widgets.json")).expect("desktop-set constants")
});
fn has(items: &Value, s: &str) -> bool {
    items
        .as_array()
        .is_some_and(|a| a.iter().any(|item| item == s))
}
fn rounded(v: f64, n: usize) -> Value {
    json!(format!("{v:.n$}").parse::<f64>().unwrap())
}
fn number(raw: &str) -> Option<f64> {
    raw.trim().parse::<f64>().ok().filter(|v| v.is_finite())
}
fn geometry(widget: &str, k: &str, raw: &str) -> Option<Value> {
    Some(match k {
        "x" | "y" => json!(number(raw)?.max(0.) as i64),
        "w" | "h" => json!(number(raw)?.clamp(40., 8000.) as i64),
        "scale" => rounded(number(raw)?.clamp(0.4, 3.), 3),
        "opacity" | "bg" => rounded(number(raw)?.clamp(if k == "bg" { 0. } else { 0.1 }, 1.), 2),
        "flip" => json!(matches!(
            raw.to_lowercase().as_str(),
            "1" | "true" | "on" | "yes"
        )),
        "focus" if widget == "focus" => json!(number(raw)?.clamp(5., 120.) as i64),
        "font" if widget == "clock" && OPTIONS["fonts"].get(raw).is_some() => json!(raw),
        "style" if has(&OPTIONS["styles"][widget], raw) => json!(raw),
        "color" if has(&OPTIONS["colors"][widget], raw) => json!(raw),
        "metric" if widget == "gauge" && has(&OPTIONS["metrics"], raw) => json!(raw),
        _ if widget == "visualizer" && has(&OPTIONS["viz"][k], raw) => json!(raw),
        _ => return None,
    })
}

const GEOM: [&str; 5] = ["x", "y", "scale", "w", "h"];
pub fn change(cfg: &Value, args: &[String]) -> Option<Value> {
    let (cmd, a) = args.split_first()?;
    match cmd.as_str() {
        "edit" => return Some(json!({"editing":a.first()?=="on","editTab":""})),
        "auto-hide" => return Some(json!({"autoHide":a.first()?=="on"})),
        "widgets-opacity" => {
            return Some(json!({"widgetOpacity":number(a.first()?)?.clamp(0.2,1.)}))
        }
        "widgets-fps" => {
            let fps = number(a.first()?)? as i64;
            return Some(json!({"fps":if fps<=0{0}else{fps.clamp(20,240)}}));
        }
        _ => {}
    }
    let mut widgets = cfg.get("widgets").cloned().unwrap_or(json!({}));
    let mut clock = cfg.get("clock").cloned().unwrap_or(json!({}));
    let items = widgets.as_object_mut()?;
    let face = clock.as_object_mut()?;
    if cmd == "reset-pos" {
        face.retain(|k, _| !GEOM.contains(&k.as_str()));
        for (id, w) in items {
            if has(&OPTIONS["widgets"], id) {
                w.as_object_mut()?
                    .retain(|k, _| !GEOM.contains(&k.as_str()));
            }
        }
        return Some(json!({"clock":clock,"widgets":widgets}));
    }
    let widget = if cmd == "clock" {
        "clock"
    } else {
        a.first()?.as_str()
    };
    let target = if widget == "clock" {
        face
    } else {
        if !has(&OPTIONS["widgets"], widget) {
            return None;
        }
        items.entry(widget).or_insert(json!({})).as_object_mut()?
    };
    match cmd.as_str() {
        "widget" | "clock" if cmd == "widget" || a.first()? == "enabled" => {
            target.insert("enabled".into(), json!(a.get(1)? == "on"));
        }
        "geom" => {
            for (k, v) in GEOM.into_iter().zip(a.iter().skip(1)) {
                if let Some(value) = geometry(widget, k, v) {
                    target.insert(k.into(), value);
                }
            }
            if widget == "clock" {
                target.insert("placement".into(), json!("draggable"));
            }
        }
        "wset" | "clock" if a.len() >= 2 => {
            let key = &a[a.len() - 2];
            target.insert(key.clone(), geometry(widget, key, a.last()?)?);
        }
        "reset-widget" => target.retain(|k, _| {
            !has(&OPTIONS["geom"], k)
                || matches!(
                    k.as_str(),
                    "style"
                        | "color"
                        | "font"
                        | "focus"
                        | "metric"
                        | "bars"
                        | "shape"
                        | "gap"
                        | "gain"
                )
        }),
        _ => return None,
    }
    Some(if widget == "clock" {
        json!({"clock":clock})
    } else {
        json!({"widgets":widgets})
    })
}

pub fn vibe(key: &str, value: &str) -> Option<Value> {
    let v = match (key, value) {
        ("cover" | "edge" | "island" | "weather" | "lyrics", "on" | "off" | "true" | "false") => {
            json!(matches!(value, "on" | "true"))
        }
        ("edge_height", v) => rounded(number(v)?.clamp(0.06, 0.4), 3),
        ("bar", "bars" | "liquid" | "dots")
        | ("bar_size", "small" | "medium" | "wide")
        | ("edge_style", "glow" | "liquid")
        | ("lyrics_size", "small" | "medium" | "large")
        | ("weather_mode", "live" | "rain" | "snow" | "storm" | "fog" | "petals" | "fireflies") => {
            json!(value)
        }
        _ => return None,
    };
    Some(json!({(key):v}))
}
