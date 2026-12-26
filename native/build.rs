fn main() {
    let manifest = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("ponieshell.manifest");
    println!("cargo:rerun-if-changed=ponieshell.manifest");
    println!("cargo:rustc-link-arg-bin=PonieShell=/MANIFEST:EMBED");
    println!(
        "cargo:rustc-link-arg-bin=PonieShell=/MANIFESTINPUT:{}",
        manifest.display()
    );
    println!("cargo:rerun-if-changed=src/glass_host.h");
    println!("cargo:rerun-if-changed=src/glass_optics.h");
    println!("cargo:rerun-if-changed=src/glass_anchor.h");
    println!("cargo:rerun-if-changed=src/glass.cpp");
    println!("cargo:rustc-link-lib=windowsapp");
    println!("cargo:rustc-link-lib=CoreMessaging");
    println!("cargo:rustc-link-lib=dwmapi");
    println!("cargo:rerun-if-changed=src/icons.h");
    println!("cargo:rerun-if-changed=src/frozen.h");
    println!("cargo:rerun-if-changed=src/shell_windows.h");
    println!("cargo:rerun-if-changed=src/runtime.h");
    let compiler = std::process::Command::new(std::env::var_os("RUSTC").unwrap())
        .arg("-V")
        .output()
        .unwrap();
    let version = String::from_utf8(compiler.stdout).unwrap();
    println!(
        "cargo:rustc-env=PONIE_RUSTC={}",
        version.split_whitespace().nth(1).unwrap()
    );
    let builder = cxx_qt_build::CxxQtBuilder::new()
        .qt_module("Quick")
        .qt_module("Qml")
        .qt_module("Gui")
        .include_prefix("ponieshell")
        .file("src/config.rs")
        .file("src/appbar.rs")
        .file("src/active.rs")
        .file("src/wm.rs")
        .file("src/capture.rs")
        .file("src/controls.rs")
        .file("src/focus.rs")
        .file("src/stats.rs")
        .file("src/media.rs")
        .file("src/notifications.rs")
        .file("src/audio.rs")
        .file("src/launcher.rs")
        .file("src/wallpapers.rs")
        .cpp_file("src/glass_anchor.h")
        .cpp_file("src/glass.cpp")
        .cpp_file("src/runtime.cpp");
    #[cfg(any(feature = "ui-tests", feature = "measure"))]
    let builder = {
        println!("cargo:rustc-link-lib=user32");
        println!("cargo:rerun-if-changed=tests/ui.h");
        println!("cargo:rerun-if-changed=tests/overview.h");
        println!("cargo:rerun-if-changed=tests/shell.h");
        println!("cargo:rerun-if-changed=tests/controls.h");
        println!("cargo:rerun-if-changed=tests/frames.h");
        println!("cargo:rerun-if-changed=tests/live.h");
        println!("cargo:rerun-if-changed=tests/lifetime.h");
        println!("cargo:rerun-if-changed=tests/widgets.h");
        println!("cargo:rerun-if-changed=tests/visualizer.h");
        println!("cargo:rerun-if-changed=tests/services.h");
        // Optional DXGI counters for exactly the SDK used for this test.
        println!("cargo:rerun-if-env-changed=PONIE_DXGI_HEADERS");
        unsafe {
            builder.cc_builder(|cc| {
                if cfg!(feature = "ui-tests") {
                    cc.define("PONIE_UI_TESTS", None);
                } else {
                    cc.define("PONIE_MEASURE", None);
                }
                if let Some(root) = std::env::var_os("PONIE_DXGI_HEADERS") {
                    let root = std::path::PathBuf::from(root);
                    cc.define("PONIE_DXGI_TEST", None);
                    for module in ["QtCore", "QtGui"] {
                        let ver = root.join(module).join("6.12.1");
                        cc.include(ver.join(module)).include(ver);
                    }
                }
            })
        }
    };
    builder.build();
}
