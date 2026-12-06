//! Build script: the program's version and the kit it carries, read from the
//! tree it is built from.
//!
//! The version is VERSION's `shared-layer:` line. The kit is every file git
//! would hand over — tracked files with their working changes, plus untracked
//! files no ignore rule names — the same set `t_kit_tree` in tests/lib.sh
//! copies, so `agentic-sdlc bootstrap` starts from the tree `sh bootstrap.sh`
//! would run in.

#[path = "src/archive.rs"]
#[allow(dead_code)]
mod archive;

use archive::Entry;
use std::collections::BTreeSet;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::process::Command;
use std::{env, fs};

fn main() {
    let root = env::var("CARGO_MANIFEST_DIR").expect("cargo sets CARGO_MANIFEST_DIR");
    let root = Path::new(&root);

    let version_file = fs::read_to_string(root.join("VERSION")).expect("build.rs: cannot read VERSION");
    let version = shared_layer_version(&version_file).expect("build.rs: VERSION names no shared-layer version");
    println!("cargo:rustc-env=AGENTIC_SDLC_VERSION={version}");

    // `cargo install --git` builds in a checkout where cargo has written
    // `.cargo-ok`, its own marker, untracked and named by no ignore rule: not
    // the kit's, so excluded (an exclude names untracked files only).
    let listed = git(root, &["ls-files", "-co", "--exclude-standard", "--exclude=/.cargo-ok", "-z"]);
    let mut entries = Vec::new();
    let mut watched = BTreeSet::new();
    for path in listed.split('\0').filter(|p| !p.is_empty()) {
        let full = root.join(path);
        // A tracked file deleted in the working tree is not handed over.
        let Ok(meta) = fs::symlink_metadata(&full) else { continue };
        let entry = if meta.file_type().is_symlink() {
            let target = fs::read_link(&full).expect("build.rs: cannot read a symlink");
            Entry::Link { path: path.to_string(), target: target.to_str().expect("build.rs: a non-UTF-8 symlink target").to_string() }
        } else if meta.is_file() {
            let data = fs::read(&full).expect("build.rs: cannot read a kit file");
            Entry::File { path: path.to_string(), mode: meta.permissions().mode() & 0o777, data }
        } else {
            // A nested repository: never part of the kit.
            continue;
        };
        entries.push(entry);
        watched.insert(path.split('/').next().unwrap_or(path).to_string());
    }

    // Rebuild when the kit moves: each top-level file and directory it holds
    // (cargo scans a directory whole), and the index, for a file git starts
    // tracking. target/ is never watched — it is ignored, so never listed.
    for top in &watched {
        println!("cargo:rerun-if-changed={}", root.join(top).display());
    }
    let index = git(root, &["rev-parse", "--git-path", "index"]);
    println!("cargo:rerun-if-changed={}", root.join(index.trim()).display());

    let out = env::var("OUT_DIR").expect("cargo sets OUT_DIR");
    fs::write(Path::new(&out).join("kit.bin"), archive::encode(&entries)).expect("build.rs: cannot write the kit archive");
}

/// The `shared-layer:` value of a VERSION file's text.
fn shared_layer_version(text: &str) -> Option<&str> {
    text.lines().find_map(|line| line.strip_prefix("shared-layer:")).map(str::trim).filter(|v| !v.is_empty())
}

fn git(root: &Path, args: &[&str]) -> String {
    let out = Command::new("git")
        .arg("-C")
        .arg(root)
        .args(args)
        .output()
        .expect("build.rs: git is required to list the kit's files");
    assert!(out.status.success(), "build.rs: git {} failed: {}", args.join(" "), String::from_utf8_lossy(&out.stderr));
    String::from_utf8(out.stdout).expect("build.rs: git printed a non-UTF-8 path")
}
