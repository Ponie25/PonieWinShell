//! bin/rice-bar at f311fd2 and ponieshell/bar_model.py.
use crate::store::{merge, DEFAULTS};
use serde_json::{json, Value};
use std::{
    collections::{HashMap, HashSet},
    io,
};

const ZONES: [&str; 3] = ["left", "center", "right"];
pub fn number(v: &Value) -> Option<f64> {
    v.as_f64()
        .or_else(|| v.as_str()?.trim().parse().ok())
        .or_else(|| v.as_bool().map(|b| u8::from(b) as f64))
}

fn module(s: &str) -> &str {
    if s == "clock" {
        "island"
    } else {
        s
    }
}
fn list(v: &Value) -> impl Iterator<Item = &Value> {
    v.as_array().into_iter().flatten()
}

fn ordered(modules: &[&str], groups: &Value) -> Vec<Vec<String>> {
    let mut membership = HashMap::new();
    for (idx, group) in list(groups).enumerate() {
        for name in list(group).filter_map(Value::as_str) {
            membership.entry(module(name)).or_insert(idx);
        }
    }
    let mut current = modules.iter().find_map(|name| membership.get(name));
    let mut out = Vec::new();
    for name in modules {
        let next = membership.get(name).or(current);
        if out.is_empty() || current != next {
            out.push(Vec::new())
        }
        out.last_mut().unwrap().push(name.to_string());
        current = next;
    }
    out
}

pub fn clean(raw: &Value) -> Value {
    let mut out = json!({});
    let mut seen = HashSet::new();
    let all = &DEFAULTS["modules"];
    for zone in ZONES {
        let modules: Vec<_> = list(&raw[zone])
            .filter_map(Value::as_str)
            .map(module)
            .filter(|name| list(all).any(|v| v == name) && seen.insert(*name))
            .collect();
        out[zone] = json!(modules);
        let groups = &raw["groups"][zone];
        if groups.is_array() {
            out["groups"][zone] = json!(ordered(&modules, groups))
        }
    }
    out["available"] = json!(list(all)
        .filter(|x| !seen.contains(x.as_str().unwrap()))
        .collect::<Vec<_>>());
    out
}

pub fn extensions(old: &Value, next: &mut Value) {
    if let Some(fields) = old.as_object() {
        for (key, val) in fields {
            if !ZONES.contains(&key.as_str())
                && !matches!(key.as_str(), "groups" | "available")
                && next.get(key).is_none()
            {
                next[key] = val.clone();
            }
        }
        if let Some(groups) = old["groups"].as_object() {
            for (key, val) in groups {
                if !ZONES.contains(&key.as_str()) && next["groups"].get(key).is_none() {
                    next["groups"][key] = val.clone()
                }
            }
        }
    }
}

pub fn validate(key: &str, v: &Value) -> io::Result<Value> {
    if key == "tray_pins" {
        let pins = v
            .as_array()
            .ok_or_else(|| io::Error::other("Expected tray icon IDs"))?;
        let mut seen = HashSet::new();
        if pins
            .iter()
            .any(|v| !v.as_str().is_some_and(|s| !s.is_empty() && seen.insert(s)))
        {
            return Err(io::Error::other("Invalid or duplicate tray icon ID"));
        }
        return Ok(v.clone());
    }
    if DEFAULTS["bar_defaults"].get(key).is_none() {
        return Err(io::Error::other("Unknown bar key"));
    }
    if list(&DEFAULTS["bar_bools"]).any(|k| k == key) {
        return Ok(json!(
            v == true
                || v == 1
                || matches!(
                    v.as_str()
                        .unwrap_or("")
                        .trim()
                        .to_ascii_lowercase()
                        .as_str(),
                    "1" | "true" | "on" | "yes"
                )
        ));
    }
    if key == "style" && v == "google" {
        return Ok(json!("dynamic"));
    }
    if let Some(options) = DEFAULTS["bar_choices"][key].as_array() {
        if options.contains(v) {
            return Ok(v.clone());
        }
        return Err(io::Error::other("Invalid bar option"));
    }
    if key == "window_gap" && v.is_null() {
        return Ok(Value::Null);
    }
    let range = &DEFAULTS["bar_ranges"][key];
    let n = number(v)
        .ok_or_else(|| io::Error::other("Expected bar number"))?
        .max(range[0].as_f64().unwrap())
        .min(range[1].as_f64().unwrap());
    Ok(if key == "opacity" {
        json!(format!("{n:.2}").parse::<f64>().unwrap())
    } else {
        json!(n as i64)
    })
}

pub fn normalize(raw: Value) -> Value {
    let mut out = merge(json!({}), &raw);
    for (key, default) in DEFAULTS["bar_defaults"].as_object().unwrap() {
        let v = raw.get(key).or_else(|| {
            if key == "window_gap" {
                raw.get("edge_gap")
            } else {
                None
            }
        });
        out[key] = match v {
            None => default.clone(),
            Some(v) if default.is_boolean() => json!(v == true),
            Some(v) => validate(key, v).unwrap_or_else(|_| default.clone()),
        };
    }
    out["layout"] = clean(raw.get("layout").unwrap_or(&DEFAULTS["default_layout"]));
    if !raw["v"].is_i64() && !raw["v"].is_boolean() {
        out["v"] = json!(2)
    }
    out
}
