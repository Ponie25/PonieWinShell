//! bin/rice-weather @ f311fd2, backend/system_stats.py.
use crate::{store::atomic, win};
use serde_json::{json, Value};
use std::{fs, path::Path, time::Duration};
fn integer(v: &Value) -> Option<i64> {
    if v.is_null() {
        return Some(0);
    }
    let n = v.as_f64().or_else(|| v.as_str()?.parse::<f64>().ok())?;
    n.is_finite().then_some(n as i64)
}
fn desc(v: &Value) -> &str {
    v["weatherDesc"][0]["value"]
        .as_str()
        .unwrap_or_default()
        .trim()
}
fn list(v: &Value) -> &[Value] {
    v.as_array().map_or(&[], Vec::as_slice)
}
fn forecast(d: &Value, f: bool, today: &str, hour: i64) -> Option<Value> {
    let unit = if f { "F" } else { "C" };
    let temp = |v: &Value, k: &str| integer(&v[format!("{k}{unit}")]);
    let c = d["current_condition"].get(0)?;
    let area = &d["nearest_area"][0];
    let days = list(&d["weather"]);
    let mut hours = vec![];
    for day in days.iter().take(2) {
        for h in list(&day["hourly"]) {
            let hh = integer(&h["time"])? / 100;
            let date = day["date"].as_str()?;
            if !(0..24).contains(&hh) {
                return None;
            }
            if date < today || date == today && hh <= hour {
                continue;
            }
            hours.push(
                json!({"h":hh,"t":temp(h,"temp")?,"c":desc(h),"rain":integer(&h["chanceofrain"])?}),
            );
        }
    }
    hours.truncate(5);
    let mut daily = vec![];
    for day in days.iter().take(3) {
        let hourly = list(&day["hourly"]);
        if !hourly.is_empty() && hourly.len() < 5 {
            return None;
        }
        daily.push(json!({"d":day["date"].as_str()?,"hi":temp(day,"maxtemp")?,"lo":temp(day,"mintemp")?,"c":desc(&day["hourly"][4])}));
    }
    Some(
        json!({"temp":temp(c,"temp_")?,"feels":temp(c,"FeelsLike")?,"cond":desc(c),
 "hum":integer(&c["humidity"])?,"wind":integer(&c[if f{"windspeedMiles"}else{"windspeedKmph"}])?,
 "unit":unit,"place":area["areaName"][0]["value"].as_str().unwrap_or_default(),
 "country":area["country"][0]["value"].as_str().unwrap_or_default(),
 "hi":daily.first().map_or(json!(0),|v|v["hi"].clone()),"lo":daily.first().map_or(json!(0),|v|v["lo"].clone()),
 "hours":hours,"days":daily}),
    )
}
fn from_short(s: &str) -> Option<Value> {
    let mut parts = s.trim().split('|');
    let cond = parts.next()?.trim();
    let temp = parts.next()?.trim();
    let place = parts.next()?.trim().split(',').next()?;
    let n = temp
        .chars()
        .filter(|c| c.is_ascii_digit() || matches!(c, '+' | '-'))
        .collect::<String>()
        .parse::<i64>()
        .ok()?;
    Some(
        json!({"temp":n,"feels":n,"cond":cond,"hum":0,"wind":0,"unit":if temp.ends_with('F'){"F"}else{"C"},"place":place,"country":"","hi":n,"lo":n,"hours":[],"days":[]}),
    )
}
pub fn load(rice: &Path, dir: &Path, long: bool) -> Option<Value> {
    let setting = |file: &str| {
        fs::read(rice.join(file))
            .ok()
            .and_then(|s| serde_json::from_slice::<Value>(&s).ok())
            .unwrap_or_default()
    };
    let weather = setting("weather.json");
    let place = weather["place"].as_str().unwrap_or_default();
    let f = setting("region.json")["units"] == "f";
    let text = dir.join("weather.txt");
    let cache = if long {
        dir.join("weather.json")
    } else {
        text.clone()
    };
    let cached = || {
        let s = fs::read_to_string(&cache).ok()?;
        if long {
            serde_json::from_str(&s).ok()
        } else {
            Some(json!(s.trim()))
        }
    };
    let saved = fs::metadata(&cache).ok().filter(|m| m.len() > 0);
    if let Some(m) = &saved {
        if place.is_empty() || m.modified().ok()?.elapsed().unwrap_or_default().as_secs() < 1800 {
            return cached();
        }
    }
    if place.is_empty() {
        return None;
    }
    let fmt = if long {
        "j1"
    } else if f {
        "%C|%t|%l&u"
    } else {
        "%C|%t|%l&m"
    };
    let path = format!("/{}?format={fmt}&lang=en", win::quote(place));
    let attempts = if long { 2 } else { 1 };
    for i in 0..attempts {
        if i > 0 {
            std::thread::sleep(Duration::from_secs(1))
        }
        let Some(raw) = win::https(
            "wttr.in",
            &path,
            "PonieShell",
            if long { 15000 } else { 10000 },
        )
        .and_then(|b| String::from_utf8(b).ok()) else {
            continue;
        };
        let s = raw.trim();
        let value = if long {
            let mut now = windows_sys::Win32::Foundation::SYSTEMTIME::default();
            unsafe {
                windows_sys::Win32::System::SystemInformation::GetLocalTime(&mut now);
            }
            let Some(v) = serde_json::from_str(s)
                .ok()
                .and_then(|v| forecast(&v, f, &crate::focus::date(), now.wHour as _))
            else {
                continue;
            };
            v
        } else if s.matches('|').count() == 2 && !s.contains('<') && !s.contains("Unknown") {
            json!(s)
        } else {
            break;
        };
        let contents = if long {
            value.to_string()
        } else {
            s.to_owned()
        };
        if atomic(&cache, contents.as_bytes(), false).is_ok() {
            return Some(value);
        }
    }
    if saved.is_some() {
        return cached();
    }
    if long {
        return from_short(&fs::read_to_string(text).ok()?);
    }
    None
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cached_units_and_hours() {
        let mut hourly = vec![];
        for i in 0..8 {
            hourly.push(json!({"time":(300*i).to_string(),"tempC":22,"tempF":"72","weatherDesc":[{"value":" Clear "}]}))
        }
        let day = json!({"date":"2026-12-17","hourly":hourly,"maxtempF":85});
        let d =
            json!({"current_condition":[{"temp_F":"72","windspeedMiles":"16"}],"weather":[day]});
        let r = forecast(&d, true, "2026-12-17", 7).unwrap();
        assert_eq!(r["hours"][0]["h"], 9);
        assert_eq!(r["hours"].as_array().unwrap().len(), 5);
        assert_eq!(r["days"][0]["c"], "Clear");
        assert_eq!(r["temp"], 72);
        assert_eq!(r["hi"], 85);
        assert_eq!(from_short("Cloudy|-3°C|Oslo, NO").unwrap()["temp"], -3);
        assert_eq!(win::quote("Hà Nội"), "H%C3%A0%20N%E1%BB%99i");
    }
}
