use std::{
    env,
    path::{Path, PathBuf},
    process::Command,
};

fn cmake(args: &[&str]) {
    let status = Command::new("cmake")
        .args(args)
        .status()
        .expect("Install CMake to compile the Qt shell");
    assert!(status.success(), "CMake failed building the desktop shell.");
}

// Keep the CLI, Qt and the signed installer's version probe in agreement.
// Fail malformed beta builds during compilation, before packaging or launch.
fn release_version() {
    for key in [
        "GEN_TRACKS_CHANNEL",
        "GEN_TRACKS_COMMIT",
        "GEN_TRACKS_BUILD",
    ] {
        println!("cargo:rerun-if-env-changed={key}");
    }
    let mut label = env::var("CARGO_PKG_VERSION").unwrap();
    match env::var("GEN_TRACKS_CHANNEL").as_deref() {
        Err(_) | Ok("stable") => {}
        Ok("beta") => {
            let commit = env::var("GEN_TRACKS_COMMIT").expect("Beta builds need GEN_TRACKS_COMMIT");
            let number = env::var("GEN_TRACKS_BUILD")
                .ok()
                .and_then(|s| s.parse::<u64>().ok());
            let build = number
                .filter(|n| *n > 0)
                .expect("Beta builds need a positive GEN_TRACKS_BUILD");
            assert!(
                commit.len() == 40
                    && commit
                        .bytes()
                        .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase()),
                "GEN_TRACKS_COMMIT must be the full lowercase Git revision"
            );
            label.push_str(&format!("-beta.{build}+g{}", &commit[..7]));
        }
        Ok(_) => panic!("GEN_TRACKS_CHANNEL must be stable or beta"),
    }
    println!("cargo:rustc-env=GT_DISPLAY_VERSION={label}");
}

fn main() {
    release_version();
    println!("cargo:rerun-if-env-changed=GEN_TRACKS_QT_BUILD");
    println!("cargo:rustc-check-cfg=cfg(ggml_vulkan)");
    for path in ["CMakeLists.txt", "native", "src", "share"] {
        println!("cargo:rerun-if-changed={path}");
    }
    // bin/build already compiled the Qt shell. A direct cargo build uses the
    // same target in the Cargo output directory.
    let folder = if let Some(path) = env::var_os("GEN_TRACKS_QT_BUILD") {
        PathBuf::from(path)
    } else {
        let out = Path::new(&env::var_os("OUT_DIR").unwrap()).join("qt");
        let path = out.to_str().unwrap();
        cmake(&[
            "-S",
            ".",
            "-B",
            path,
            "-DGT_SHELL_ONLY=ON",
            "-DCMAKE_BUILD_TYPE=Release",
        ]);
        cmake(&["--build", path, "--target", "qt_shell", "-j", "6"]);
        out
    };
    println!("cargo:rerun-if-changed={}/libqt_shell.a", folder.display());
    println!("cargo:rustc-link-search=native={}", folder.display());
    println!("cargo:rustc-link-lib=static=qt_shell");
    let features = folder.join("gguf-cpu.txt");
    println!("cargo:rerun-if-changed={}", features.display());
    let required = std::fs::read_to_string(features).expect("Configure the GGUF CPU kernels");
    println!(
        "cargo:rustc-env=GT_CPU_FEATURES={}",
        required.lines().collect::<Vec<_>>().join(" ")
    );
    let native = folder.join("gguf-libs.txt");
    println!("cargo:rerun-if-changed={}", native.display());
    for archive in std::fs::read_to_string(native)
        .expect("Build the GGUF runner")
        .lines()
    {
        let path = Path::new(archive);
        let name = path
            .file_stem()
            .unwrap()
            .to_str()
            .unwrap()
            .trim_start_matches("lib");
        println!("cargo:rerun-if-changed={archive}");
        println!(
            "cargo:rustc-link-search=native={}",
            path.parent().unwrap().display()
        );
        println!("cargo:rustc-link-lib=static={name}");
        if name == "ggml-vulkan" {
            println!("cargo:rustc-cfg=ggml_vulkan");
            println!("cargo:rustc-link-lib=vulkan");
        }
    }
    for module in [
        "Qt6QuickControls2",
        "Qt6Quick",
        "Qt6Qml",
        "Qt6Network",
        "Qt6DBus",
        "Qt6Svg",
        "Qt6Multimedia",
        "Qt6Gui",
        "Qt6Core",
        "libavcodec",
        "libavformat",
        "libavutil",
        "libswscale",
        "libpipewire-0.3",
    ] {
        pkg_config::probe_library(module)
            .expect("Install Qt 6, FFmpeg and PipeWire build dependencies");
    }
    println!("cargo:rustc-link-lib=stdc++");
}
