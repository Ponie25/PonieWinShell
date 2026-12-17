use ponieshell::{bar, motion, store::Store};
use serde_json::{json, Value};
use std::fs;
use tempfile::TempDir;

fn isolated() -> (TempDir, Store) {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path().join("rice");
    (temp, Store { root })
}

#[test]
fn clean_profile_no_removed_branches() {
    let (_tmp, store) = isolated();
    let p = store.load().unwrap();
    assert!(p["settings_app"].get("appearance").is_none());
    for k in ["details", "launcher_m3", "power_menu", "cc_panel"] {
        assert!(p["windows"].get(k).is_none())
    }
    assert!(store.save("../other", json!({})).is_err());
    assert_eq!(p, store.load().unwrap());
}

#[test]
fn recover_without_overwriting_invalid_data() {
    let (_tmp, store) = isolated();
    let file = store.root.join("bar.json");
    let patch = json!({"window_gap":0,"logo_move":false,"foreign":{"saved":true}});
    store.save("bar", patch.clone()).unwrap();
    assert!(!store.save("bar", patch.clone()).unwrap());
    fs::write(&file, "{").unwrap();
    let result = store.load().unwrap();
    for (key, v) in patch.as_object().unwrap() {
        assert_eq!(result["bar"][key], *v)
    }
    assert!(store.save("bar", json!({"height":30})).is_err());
    assert_eq!(fs::read_to_string(file).unwrap(), "{");
}

#[test]
fn group_metadata_survives_and_disabled_modules_stay_disabled() {
    let (_tmp, store) = isolated();
    store
        .save(
            "bar",
            json!({"layout":{"extension":0,"groups":{"foreign":false,"left":[["title"]]}}}),
        )
        .unwrap();
    store
        .update(
            "bar",
            "layout",
            r#"{"center":["clock","island"],"right":["title","title"]}"#,
        )
        .unwrap();
    let value: Value =
        serde_json::from_slice(&fs::read(store.root.join("bar.json")).unwrap()).unwrap();
    assert_eq!(value["layout"]["extension"], 0);
    assert_eq!(value["layout"]["groups"], json!({"foreign":false}));
    assert_eq!(value["layout"]["center"], json!(["island"]));
    assert_eq!(value["layout"]["right"], json!(["title"]));
    assert_eq!(value["island_off"], false);
}

#[test]
fn minimal_preserves_later_changes() {
    let (_tmp, store) = isolated();
    store.load().unwrap();
    store.update("minimal", "bar", "true").unwrap();
    store.update("minimal", "on", "true").unwrap();
    assert_eq!(store.load().unwrap()["bar"]["style"], "flat");
    store.update("bar", "style", r#""pills""#).unwrap();
    store.update("minimal", "on", "false").unwrap();
    let p = store.load().unwrap();
    assert_eq!(p["bar"]["style"], "pills");
    assert!(p["minimal"].get("prev_style").is_none());
}

#[cfg(windows)]
#[test]
fn sharing_violation_keeps_both_files() {
    use std::os::windows::fs::OpenOptionsExt;
    let (_tmp, store) = isolated();
    store.save("bar", json!({"window_gap":0})).unwrap();
    let path = store.root.join("bar.json");
    let handle = fs::OpenOptions::new()
        .read(true)
        .share_mode(1)
        .open(&path)
        .unwrap();
    assert!(store.save("bar", json!({"window_gap":3})).is_err());
    assert_eq!(
        fs::read(&path).unwrap(),
        fs::read(store.root.join("last-good/bar.json")).unwrap()
    );
    drop(handle);
    assert!(store.save("bar", json!({"window_gap":3})).unwrap());
}

#[test]
fn invalid_style_and_zero() {
    assert_eq!(
        motion::panel(&json!({"anim":{"style":[],"enabled":false}}))["enabled"],
        false
    );
    assert_eq!(bar::normalize(json!({"edge_gap":0}))["window_gap"], 0);
}

#[test]
#[ignore = "Generate a private reference using tests/reference.py first"]
fn python_reference() {
    let path = std::path::PathBuf::from(std::env::var_os("PONIE_REFERENCE").unwrap());
    let cases: Value =
        serde_json::from_slice(&fs::read(path.join("expected.json")).unwrap()).unwrap();
    for name in ["copy", "empty", "invalid", "custom"] {
        let profile = Store {
            root: path.join(name),
        }
        .load()
        .unwrap();
        for (key, v) in cases[name].as_object().unwrap() {
            assert_eq!(&profile[key], v, "{name}/{key}")
        }
        assert_eq!(profile, cases[name]);
    }
    use ponieshell::{colors, komorebi};
    if let Some(wm) = cases["wm"].as_array() {
        assert_eq!(wm.len(), 72);
        for case in wm {
            let state = komorebi::parse(&case[0]);
            assert_eq!(state.focused, case[1]["focused_id"]);
            assert_eq!(state.total, case[1]["total_ws"]);
            assert_eq!(state.tiled, case[1]["tiled"]);
            assert_eq!(state.max_ws(3), case[2]);
            for (i, b) in state.occupied.iter().enumerate() {
                assert_eq!(*b, case[1]["occupied"][(i + 1).to_string()]);
            }
            let layout = komorebi::overview_layout(&case[0]["monitors"]["elements"][0]).unwrap();
            assert_eq!(json!(layout), case[3]);
        }
    }
    let check = |p: colors::Palette, expected: &Value, seed: &str| {
        assert_eq!(p.len(), expected.as_object().unwrap().len());
        for (name, c) in p {
            assert_eq!(c.css(), expected[name], "{seed}/{name}");
        }
    };
    for row in cases["colors"].as_array().unwrap() {
        let seed = row[0].as_str().unwrap();
        let m = colors::m3(seed);
        assert_eq!(json!(colors::logo("moon", "theme", m["primary"])), row[4]);
        check(m, &row[1], seed);
        assert_eq!(colors::parse(seed, "").accent_hi().hex(), row[2]);
        for (theme, palette) in row[3].as_object().unwrap() {
            check(
                colors::npal(seed, theme, 0.74, 0.81, false, true),
                palette,
                seed,
            )
        }
    }
    for pair in cases["motions"].as_array().unwrap() {
        assert_eq!(motion::panel(&pair[0]), pair[1])
    }
    for pair in cases["bars"].as_array().unwrap() {
        assert_eq!(bar::normalize(pair[0].clone()), pair[1])
    }
    for row in cases["widgets"].as_array().unwrap() {
        let args: Vec<String> = serde_json::from_value(row[1].clone()).unwrap();
        assert_eq!(
            ponieshell::desktop::change(&row[0], &args).unwrap_or(Value::Null),
            row[2],
            "{args:?}"
        );
    }
}

#[test]
fn overview_springs_and_colors() {
    let p = motion::overview(
        &json!({"anim":{"style":"pop"},"borders":{"mode":"custom","active":"INVALID","inactive":"12AB34"},"opts":{"general.border_size":20}}),
        &json!({"corner":"top-left"}),
    );
    assert_eq!(p["enabled"], false);
    assert_eq!(p["ov"], json!([0.75, 780]));
    assert_eq!(p["ws"], json!([0.7, 800]));
    assert_eq!(p["border"], 12);
    assert_eq!(p["active"], "#f6f5f4");
    assert_eq!(p["inactive"], "#12ab34");
}
