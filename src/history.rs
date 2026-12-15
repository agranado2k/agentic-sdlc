//! The shared-layer history the program carries (distribution/R18, R19).
//!
//! For every release from the first that ships the program up to its own,
//! the program carries that release's shared layer: VERSION and each file its
//! `files:` list names, with the file's permission bits. A release's
//! migration copies the files its release changed and checks each against
//! the copy the release before it shipped, so both copies must be in hand.
//! The build script writes the history from the kit's git tags and the tree
//! it builds; the program reads it. Both include this one file.
//!
//! Layout: a kit archive (`archive.rs`) of two kinds of entry. `blob/<key>`
//! holds one file's bytes, once however many releases ship it; `release/<v>`
//! holds a release's manifest, one `<mode in octal> <key> <path>` line per
//! file, VERSION among them.

use crate::archive::{self, Entry};
use std::collections::BTreeMap;

pub const VERSION_FILE: &str = "VERSION";

/// One file a release ships: its path, permission bits and blob key.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Shipped {
    pub path: String,
    pub mode: u32,
    pub key: String,
}

#[derive(Debug, PartialEq, Eq)]
pub struct Release {
    pub version: Vec<u64>,
    pub files: Vec<Shipped>,
}

impl Release {
    pub fn file(&self, path: &str) -> Option<&Shipped> {
        self.files.iter().find(|f| f.path == path)
    }
}

#[derive(Debug, Default)]
pub struct History {
    /// Oldest first.
    pub releases: Vec<Release>,
    pub blobs: BTreeMap<String, Vec<u8>>,
}

impl History {
    pub fn release(&self, version: &[u64]) -> Option<&Release> {
        self.releases.iter().find(|r| r.version == version)
    }

    pub fn bytes(&self, file: &Shipped) -> Option<&[u8]> {
        self.blobs.get(&file.key).map(Vec::as_slice)
    }
}

pub use crate::version::{compare, parse_version, shared_layer, show};

/// The first release that ships the program: the major release that forwards
/// `trace.sh emit` to it (PRD-17, T-112). Its `UPDATING.md` recipe, which
/// installs the program, is the last one a person applies by hand, and the
/// carried history starts there.
pub const FIRST_PROGRAM_RELEASE: [u64; 3] = [1, 0, 0];

/// The paths a VERSION text's `files:` list names, in scripts/manifest.lib.sh's
/// grammar: an indented line's first word; comments and blank lines skipped;
/// the list ends at the first other line. The build script reads it.
#[cfg_attr(not(test), allow(dead_code))]
pub fn files_section(version_text: &str) -> Vec<String> {
    let mut paths = Vec::new();
    let mut inlist = false;
    for line in version_text.lines() {
        if !inlist {
            inlist = line.starts_with("files:");
            continue;
        }
        let body = line.trim_start_matches([' ', '\t']);
        if body.starts_with('#') || body.is_empty() {
            continue;
        }
        if body.len() == line.len() {
            break;
        }
        if let Some(word) = body.split([' ', '\t']).next() {
            paths.push(word.to_string());
        }
    }
    paths
}

// The build script writes the history; the program only reads it.
#[cfg_attr(not(test), allow(dead_code))]
pub fn encode(history: &History) -> Vec<u8> {
    let mut entries: Vec<Entry> = history
        .blobs
        .iter()
        .map(|(key, data)| Entry::File { path: format!("blob/{key}"), mode: 0o644, data: data.clone() })
        .collect();
    for release in &history.releases {
        let manifest: String =
            release.files.iter().map(|f| format!("{:o} {} {}\n", f.mode, f.key, f.path)).collect();
        entries.push(Entry::File {
            path: format!("release/{}", show(&release.version)),
            mode: 0o644,
            data: manifest.into_bytes(),
        });
    }
    archive::encode(&entries)
}

#[cfg_attr(test, allow(dead_code))]
pub fn decode(bytes: &[u8]) -> Result<History, String> {
    let mut history = History::default();
    for entry in archive::decode(bytes)? {
        let Entry::File { path, data, .. } = entry else {
            return Err("the carried history holds a symlink".into());
        };
        if let Some(key) = path.strip_prefix("blob/") {
            history.blobs.insert(key.to_string(), data);
        } else if let Some(v) = path.strip_prefix("release/") {
            let version = parse_version(v).ok_or_else(|| format!("the carried history names a release '{v}'"))?;
            let text = String::from_utf8(data).map_err(|_| format!("release {v}'s manifest is not UTF-8"))?;
            let files = text
                .lines()
                .map(|line| {
                    let mut parts = line.splitn(3, ' ');
                    let mode = parts.next().and_then(|m| u32::from_str_radix(m, 8).ok());
                    match (mode, parts.next(), parts.next()) {
                        (Some(mode), Some(key), Some(path)) => {
                            Ok(Shipped { path: path.to_string(), mode, key: key.to_string() })
                        }
                        _ => Err(format!("release {v}'s manifest holds a malformed line")),
                    }
                })
                .collect::<Result<Vec<_>, _>>()?;
            history.releases.push(Release { version, files });
        } else {
            return Err(format!("the carried history holds an unknown entry '{path}'"));
        }
    }
    history.releases.sort_by(|a, b| compare(&a.version, &b.version));
    for release in &history.releases {
        if let Some(f) = release.files.iter().find(|f| !history.blobs.contains_key(&f.key)) {
            return Err(format!("release {}'s {} has no bytes in the carried history", show(&release.version), f.path));
        }
    }
    Ok(history)
}
