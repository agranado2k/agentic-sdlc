//! Build script: the program's version and the kit it carries, read from the
//! tree it is built from.
//!
//! The version is VERSION's `shared-layer:` line. The kit is every file git
//! would hand over — tracked files with their working changes, plus untracked
//! files no ignore rule names — the same set `t_kit_tree` in tests/lib.sh
//! copies, so `agentic-sdlc bootstrap` starts from the tree `sh bootstrap.sh`
//! would run in.
//!
//! The history (`src/history.rs`) is the shared layer of every release from
//! the first that ships the program up to this one: each older release read
//! from its `v<version>` tag, this one from the tree. A checkout without the
//! tags builds a program that can migrate only from its own release; with
//! `AGENTIC_SDLC_HISTORY=required` in its environment, as the release
//! workflow sets, such a build fails instead.

#[path = "src/archive.rs"]
#[allow(dead_code)]
mod archive;
#[path = "src/version.rs"]
#[allow(dead_code)]
mod version;
#[path = "src/history.rs"]
#[allow(dead_code)]
mod history;

use archive::Entry;
use history::{History, Release, Shipped};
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

    // A tag made or moved rebuilds the history.
    for refs in ["refs/tags", "packed-refs"] {
        let path = git(root, &["rev-parse", "--git-path", refs]);
        println!("cargo:rerun-if-changed={}", root.join(path.trim()).display());
    }
    println!("cargo:rerun-if-env-changed=AGENTIC_SDLC_HISTORY");
    let history = shared_layer_history(root, &version_file);
    fs::write(Path::new(&out).join("history.bin"), history::encode(&history))
        .expect("build.rs: cannot write the shared-layer history");
}

use history::FIRST_PROGRAM_RELEASE;

/// Every tagged release from FIRST_PROGRAM_RELEASE up to, not including, this
/// tree's own, then this tree's own release.
fn shared_layer_history(root: &Path, version_file: &str) -> History {
    let own = history::shared_layer(version_file).expect("build.rs: VERSION names no shared-layer version");
    let mut history = History::default();
    let mut tags: Vec<(Vec<u64>, String)> = git(root, &["tag", "--list", "v*"])
        .lines()
        .filter_map(|t| history::parse_version(t).map(|v| (v, t.to_string())))
        .filter(|(v, _)| history::compare(v, &FIRST_PROGRAM_RELEASE).is_ge() && history::compare(v, &own).is_lt())
        .collect();
    tags.sort_by(|a, b| history::compare(&a.0, &b.0));
    for (version, tag) in tags {
        let text = git(root, &["show", &format!("{tag}:VERSION")]);
        if history::shared_layer(&text).as_ref() != Some(&version) {
            println!("cargo:warning=tag {tag}'s VERSION names another release; left out of the history");
            continue;
        }
        let tree = git(root, &["ls-tree", "-r", "-z", &tag]);
        let listed: BTreeSet<String> =
            history::files_section(&text).into_iter().chain([history::VERSION_FILE.to_string()]).collect();
        let mut files = Vec::new();
        for item in tree.split('\0').filter(|i| !i.is_empty()) {
            let Some((meta, path)) = item.split_once('\t') else { continue };
            if !listed.contains(path) {
                continue;
            }
            let mut meta = meta.split(' ');
            let (Some(mode), Some("blob"), Some(key)) = (meta.next(), meta.next(), meta.next()) else { continue };
            let mode = if mode == "100755" { 0o755 } else { 0o644 };
            if !history.blobs.contains_key(key) {
                history.blobs.insert(key.to_string(), git_bytes(root, &["cat-file", "blob", key]));
            }
            files.push(Shipped { path: path.to_string(), mode, key: key.to_string() });
        }
        history.releases.push(Release { version, files });
    }
    if env::var("AGENTIC_SDLC_HISTORY").as_deref() == Ok("required")
        && history::compare(&own, &FIRST_PROGRAM_RELEASE).is_gt()
        && !history.releases.first().is_some_and(|r| history::compare(&r.version, &FIRST_PROGRAM_RELEASE).is_eq())
    {
        panic!(
            "build.rs: AGENTIC_SDLC_HISTORY=required, but this checkout holds no tag v{} — fetch the tags \
             (actions/checkout's fetch-depth: 0) so the program carries every release's shared layer",
            history::show(&FIRST_PROGRAM_RELEASE)
        );
    }
    // This tree's own release, from the working tree as the kit archive is.
    let mut files = Vec::new();
    let paths: Vec<String> =
        history::files_section(version_file).into_iter().chain([history::VERSION_FILE.to_string()]).collect();
    for path in paths {
        let full = root.join(&path);
        let Ok(data) = fs::read(&full) else {
            println!("cargo:warning=VERSION lists {path}, which this tree does not hold");
            continue;
        };
        let executable = fs::metadata(&full).map(|m| m.permissions().mode() & 0o111 != 0).unwrap_or(false);
        let key = git(root, &["hash-object", "--", &path]).trim().to_string();
        history.blobs.entry(key.clone()).or_insert(data);
        files.push(Shipped { path, mode: if executable { 0o755 } else { 0o644 }, key });
    }
    history.releases.push(Release { version: own, files });
    history
}

/// The `shared-layer:` value of a VERSION file's text.
fn shared_layer_version(text: &str) -> Option<&str> {
    text.lines().find_map(|line| line.strip_prefix("shared-layer:")).map(str::trim).filter(|v| !v.is_empty())
}

fn git(root: &Path, args: &[&str]) -> String {
    String::from_utf8(git_bytes(root, args)).expect("build.rs: git printed a non-UTF-8 path")
}

fn git_bytes(root: &Path, args: &[&str]) -> Vec<u8> {
    let out = Command::new("git")
        .arg("-C")
        .arg(root)
        .args(args)
        .output()
        .expect("build.rs: git is required to list the kit's files");
    assert!(out.status.success(), "build.rs: git {} failed: {}", args.join(" "), String::from_utf8_lossy(&out.stderr));
    out.stdout
}
