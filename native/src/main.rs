#![cfg_attr(
    all(not(debug_assertions), not(feature = "ui-tests")),
    windows_subsystem = "windows"
)]
use cxx_qt_lib::QString;
use ponieshell::{
    config,
    store::{Store, DEFAULTS},
};
use serde_json::{json, Value};
use std::process::ExitCode;
use windows::Win32::System::WinRT::{RoInitialize, RoUninitialize, RO_INIT_SINGLETHREADED};
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
fn value(raw: &str) -> Result<Value> {
    let v = raw.trim();
    Ok(match v.to_lowercase().as_str() {
        "null" | "none" => Value::Null,
        "on" | "true" => json!(true),
        "false" | "off" => json!(false),
        _ if raw.starts_with(['[', '{']) => serde_json::from_str(raw)?,
        _ if v.contains('.') => v
            .parse::<f64>()
            .map(|n| json!(n))
            .unwrap_or_else(|_| json!(raw)),
        _ => v
            .parse::<i64>()
            .map(|n| json!(n))
            .unwrap_or_else(|_| json!(raw)),
    })
}
fn edit(args: &[String]) -> Result<u8> {
    let store = Store::default();
    let mut data = store.load()?;
    let result = match args {
        [cmd, section, key, raw] if cmd == "set" => {
            let mut val = value(raw)?;
            if section == "color_mode" {
                store.save(section, val.clone())?;
            } else {
                let Some(part) = data.get_mut(section) else {
                    return Err("Unknown section".into());
                };
                if section == "bar" {
                    val = ponieshell::bar::validate(key, &val)?;
                }
                if let ("hypr", Some(k)) = (section.as_str(), key.strip_prefix("anim.")) {
                    part["anim"][k] = val.clone()
                } else {
                    part[key] = val.clone()
                }
                store.save(section, part.take())?;
            }
            json!({"section":section,"key":key,"value":val,"saved":true,"rice_dir":store.root})
        }
        [cmd] if cmd == "reset-ponie" => {
            for (name, seed) in DEFAULTS["seeds"].as_object().unwrap() {
                if name != "control_center" {
                    store.save(name, seed.clone())?;
                }
            }
            store.save("color_mode", json!("auto"))?;
            json!({"restored":"ponie-f311fd2","rice_dir":store.root})
        }
        _ => return Err("PonieShell set SECTION KEY VALUE | reset-ponie".into()),
    };
    store.snapshot_last_good()?;
    println!("{result:#}");
    Ok(0)
}
fn launch() -> Result<u8> {
    let args = std::env::args().skip(1).collect::<Vec<_>>();
    let mut it = args.iter().map(String::as_str);
    let shell = match it.next() {
        Some("ui") | None => false,
        Some("shell") => true,
        Some("set" | "reset-ponie") => return edit(&args),
        _ => return Err("PonieShell shell | ui [--page PAGE] | set | reset-ponie".into()),
    };
    let mut page = if shell { "" } else { "home" };
    let mut opts = json!({"delay":1200});
    while let Some(arg) = it.next() {
        match arg {
            "--page" if !shell => page = it.next().ok_or("Missing page")?,
            "--autostart" if shell => opts["autostart"] = json!(true),
            "--screenshot" => opts["shot"] = json!(it.next().ok_or("Missing screenshot path")?),
            "--open-island" if shell => opts["island"] = json!(it.next().ok_or("Missing tab")?),
            "--exit-after" | "--screenshot-delay" if shell => {
                let k = if arg == "--exit-after" {
                    "exit"
                } else {
                    "delay"
                };
                opts[k] = json!(it.next().ok_or("Missing time")?.parse::<i32>()?)
            }
            _ if !shell && !arg.starts_with('-') => page = arg,
            _ => return Err(format!("Invalid argument {arg}").into()),
        }
    }
    if !shell && page.is_empty() {
        page = "home"
    }
    // A top-level qml/ shadows Qt's QML import on Windows (case-insensitive).
    let qml = std::env::current_exe()?
        .with_file_name("ponieshell")
        .join("qml");
    #[cfg(any(debug_assertions, feature = "ui-tests"))]
    let qml = if qml.is_dir() {
        qml
    } else {
        std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .join("ponieshell/qml")
    };
    let qml = std::path::absolute(qml)?;
    if !qml.join("Shell.qml").is_file() {
        return Err("Cannot find Shell.qml".into());
    }
    let _ = ponieshell::sounds::ROOT.set(qml.join("sounds"));
    unsafe {
        RoInitialize(RO_INIT_SINGLETHREADED)?;
    }
    let result = config::ffi::run(
        &QString::from(qml.to_string_lossy().as_ref()),
        &QString::from(page),
        &QString::from(opts.to_string()),
    );
    unsafe {
        RoUninitialize();
    }
    config::diagnostic(&format!("exit code={result}"));
    Ok(result as u8)
}
fn main() -> ExitCode {
    match launch() {
        Ok(n) => ExitCode::from(n),
        Err(e) => {
            eprintln!("PonieShell: {e}");
            ExitCode::FAILURE
        }
    }
}
