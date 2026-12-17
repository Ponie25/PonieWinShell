use ponieshell::profiles::Profiles;
use std::{fs, path::PathBuf};

#[test]
fn archive_switch_and_preserve_changes() {
    let root = tempfile::tempdir().unwrap();
    let rice = root.path().join("rice");
    fs::create_dir_all(&rice).unwrap();
    let p = Profiles::new(rice.clone(), root.path(), root.path());
    let path = rice.join("bar.json");
    fs::write(&path, r#"{"height":32}"#).unwrap();
    p.run("save", "Hồ sơ 1").unwrap();
    fs::write(&path, r#"{"height":34}"#).unwrap();
    p.run("save", "Another").unwrap();
    p.run("use", "Another").unwrap();
    fs::write(&path, r#"{"height":36}"#).unwrap();
    p.run("use", "Hồ sơ 1").unwrap();
    assert_eq!(fs::read_to_string(&path).unwrap(), r#"{"height":34}"#);
    assert_eq!(p.list().unwrap()["active"], "Hồ sơ 1");
    p.run("use", "Another").unwrap();
    assert_eq!(fs::read_to_string(&path).unwrap(), r#"{"height":36}"#);
    p.run("delete", "Another").unwrap();
    assert_eq!(p.list().unwrap()["active"], "");
    assert_eq!(p.list().unwrap()["profiles"].as_array().unwrap().len(), 1);
    for bad in [
        "../test",
        "a\\b",
        "CON",
        "NUL.txt",
        "active",
        "d:",
        "..",
        "LPT1",
        "trailing.",
    ] {
        assert!(p.run("save", bad).is_err());
    }
}

#[test]
fn wallpaper_conflict_rolls_back_settings() {
    let root = tempfile::tempdir().unwrap();
    let rice = root.path().join("rice");
    fs::create_dir_all(&rice).unwrap();
    let mut p = Profiles::new(rice.clone(), root.path(), root.path());
    let file = rice.join("test.json");
    let wall = root.path().join("wall.png");
    fs::write(&wall, b"A").unwrap();
    p.current_wall = Some(wall);
    fs::write(&file, "{}").unwrap();
    p.run("save", "A").unwrap();
    fs::write(&file, r#"{"keep":0}"#).unwrap();
    fs::create_dir_all(&p.walls).unwrap();
    fs::write(p.walls.join("wall.png"), b"B").unwrap();
    assert!(p.run("use", "A").is_err());
    assert_eq!(fs::read_to_string(file).unwrap(), r#"{"keep":0}"#);
    assert_eq!(fs::read(p.walls.join("wall.png")).unwrap(), b"B");
}

#[test]
#[ignore = "Generate with native/tests/archives.py first"]
fn exchange() {
    let root = PathBuf::from(std::env::var_os("PONIE_ARCHIVES").unwrap());
    let rice = root.join("native");
    let p = Profiles::new(rice.clone(), &root, &root);
    for name in [
        "badpath",
        "badjson",
        "duplicate",
        "junction",
        "reserved",
        "cache",
        "link",
    ] {
        assert!(p.run("use", name).is_err(), "{name}");
        assert!(!rice.join("early.txt").exists());
        assert!(!root.join("outside").exists());
    }
    p.run("use", "Python").unwrap();
    assert_eq!(fs::read_to_string(rice.join("note.txt")).unwrap(), "Python");
    fs::write(rice.join("note.txt"), "Rust").unwrap();
    p.run("save", "Rust").unwrap();
}
