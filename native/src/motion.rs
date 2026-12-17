//! bin/rice-niri motion_profile and panel_motion, f311fd2.
use crate::{bar::number, store::DEFAULTS};
use serde_json::{json, Value};

pub fn overview(hypr: &Value, corner: &Value) -> Value {
    let borders = &hypr["borders"];
    let custom = borders["mode"] == "custom";
    let style = panel(hypr);
    let springs = &DEFAULTS["motion"][style["style"].as_str().unwrap()][2];
    let border = number(&hypr["opts"]["general.border_size"])
        .unwrap_or(2.)
        .clamp(0., 12.) as i32;
    let color = |name: &str, fallback: &str, normal: &str| {
        if custom {
            crate::colors::parse(borders[name].as_str().unwrap_or(""), fallback).hex()
        } else {
            normal.to_owned()
        }
    };
    json!({
        "enabled":corner["enabled"]==false||corner["corner"]!="top-left",
        "ov":springs["ov"],"ws":springs["ws"],"view":springs["view"],"border":border,
        "active":color("active","#f6f5f4","#a8c7fa"),"inactive":color("inactive","#444444","#80595959")
    })
}

pub fn panel(hypr: &Value) -> Value {
    let a = &hypr["anim"];
    let style = a["style"].as_str().unwrap_or("calm");
    let style = DEFAULTS["old"][style].as_str().unwrap_or(style);
    let style = if DEFAULTS["motion"].get(style).is_some() {
        style
    } else {
        "calm"
    };
    let pct = number(&a["speed"]).unwrap_or(100.).clamp(50., 200.);
    let slowdown = if (pct - 100.).abs() > 0.5 {
        format!("{:.3}", 100. / pct).parse::<f64>().unwrap()
    } else {
        1.
    };
    let transition = |i: usize| {
        let spec = &DEFAULTS["motion"][style][i];
        let mut curve = spec[2].as_array().unwrap().clone();
        curve.extend([json!(1), json!(1)]);
        json!({"duration":(spec[1].as_f64().unwrap()*slowdown).round_ties_even() as i64,"curve":curve})
    };
    json!({"enabled":a["enabled"]!=false,"style":style,"slowdown":slowdown,"opening":transition(0),"closing":transition(1)})
}
