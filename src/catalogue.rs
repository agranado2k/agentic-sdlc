//! `catalogue` — admit the declared runtime skill roots against the canonical
//! source bytes (PRD-18, T-129). The port of `scripts/catalogue.sh`, whose
//! file is now its forward; the declaration's grammar is scripts/catalogue.md.
//!
//! Everything is compared as bytes, in the C locale. A path is matched name by
//! name against its directory's entries, never by a stat a case-folding
//! filesystem would answer. Nothing is printed unless every root is admitted.

use crate::requirement::{self as req, cat, is_file, lines, path};
use crate::sibling::{git_loud, shell_line};
use std::ffi::OsString;
use std::io::Write;
use std::os::unix::ffi::OsStringExt;

type Step<T> = Result<T, u8>;

const SOURCE: &[u8] = b".agents/skills";

/// `die`: one stderr line, the refusal's status.
fn die(parts: &[&[u8]]) -> u8 {
    let _ = std::io::stderr().write_all(&cat(&[b"catalogue: ", &parts.concat(), b"\n"]));
    2
}

fn is_dir(p: &[u8]) -> bool {
    std::fs::metadata(path(p)).is_ok_and(|m| m.is_dir())
}

fn is_link(p: &[u8]) -> bool {
    std::fs::symlink_metadata(path(p)).is_ok_and(|m| m.is_symlink())
}

/// A file's git blob id, as it stands on disk.
fn hash(p: &[u8]) -> Step<Vec<u8>> {
    let ran = git_loud(&[b"hash-object", b"--no-filters", b"--", p]);
    if ran.ok() {
        Ok(ran.text())
    } else {
        Err(die(&[b"cannot hash ", p]))
    }
}

/// A path the catalogue can name: letters, digits and `_./-`, no empty, `.`
/// or `..` component. One leading `/` is an absolute path.
fn is_valid_path(p: &[u8]) -> bool {
    let plain = |c: &u8| c.is_ascii_alphanumeric() || b"_./-".contains(c);
    p.iter().all(plain) && p.strip_prefix(b"/").unwrap_or(p).split(|&c| c == b'/').all(|part| !matches!(part, b"" | b"." | b".."))
}

fn valid_path(p: &[u8]) -> Step<()> {
    if is_valid_path(p) {
        Ok(())
    } else {
        Err(die(&[b"unsupported path: ", p]))
    }
}

/// A directory's entries in the order the sh walk's three globs gave them:
/// the plain names, the dotted, then those opening with two dots.
fn entries(dir: &[u8]) -> Vec<Vec<u8>> {
    let Ok(found) = std::fs::read_dir(path(dir)) else { return Vec::new() };
    let mut names: Vec<Vec<u8>> = found.flatten().map(|e| e.file_name().into_vec()).collect();
    names.sort_by_key(|n| (n.iter().take(2).take_while(|&&c| c == b'.').count(), n.clone()));
    names
}

/// Each component compared with its directory's entries, its case exact.
fn exact_path(p: &[u8]) -> Step<()> {
    valid_path(p)?;
    let (mut base, rest) = match p.strip_prefix(b"/") {
        Some(rest) => (b"/".to_vec(), rest),
        None => (b"./".to_vec(), p),
    };
    for part in rest.split(|&c| c == b'/') {
        if !entries(&base).iter().any(|e| e == part) {
            return Err(die(&[b"missing or wrong-case path: ", p]));
        }
        base = cat(&[&base, part, b"/"]);
    }
    Ok(())
}

/// Every file under `dir`, one `<class>|<path>|<identity>` line each, added
/// to `out`; with `source`, the two trees must hold the same names and bytes.
/// A canonical tree, which has no `source`, must hold no linked directory.
fn walk(dir: &[u8], class: &[u8], source: Option<&[u8]>, out: &mut Vec<u8>) -> Step<()> {
    exact_path(dir)?;
    if !is_dir(dir) {
        return Err(die(&[b"not a catalogue directory: ", dir]));
    }
    if source.is_none() && is_link(dir) {
        return Err(die(&[b"canonical directory must not be linked: ", dir]));
    }
    if let Some(s) = source.filter(|s| !is_dir(s)) {
        return Err(die(&[b"catalogue type mismatch: ", dir, b" (source: ", s, b")"]));
    }
    for name in entries(dir) {
        let entry = cat(&[dir, b"/", &name]);
        valid_path(&entry)?;
        let other = source.map(|s| cat(&[s, b"/", &name]));
        if let Some(o) = &other {
            exact_path(o)?;
        }
        if is_dir(&entry) {
            walk(&entry, class, other.as_deref(), out)?;
        } else if is_file(&entry) {
            let identity = hash(&entry)?;
            if let Some(o) = &other {
                if !is_file(o) {
                    return Err(die(&[b"not a regular catalogue file: ", o]));
                }
                if identity != hash(o)? {
                    return Err(die(&[b"stale copy: ", &entry, b" (source: ", o, b")"]));
                }
            }
            out.extend_from_slice(&cat(&[class, b"|", &entry, b"|", &identity, b"\n"]));
        } else {
            return Err(die(&[b"not a regular catalogue file: ", &entry]));
        }
    }
    for name in source.map(entries).unwrap_or_default() {
        exact_path(&cat(&[dir, b"/", &name]))?;
    }
    Ok(())
}

/// A declared dependency: its bytes' identity, or that an optional one is
/// absent, or that the class is never checked.
fn reference(class: &[u8], what: &[u8], out: &mut Vec<u8>) -> Step<()> {
    let found = match class {
        b"executable" | b"optional" => {
            valid_path(what)?;
            if class == b"optional" && std::fs::symlink_metadata(path(what)).is_err() {
                b"absent".to_vec()
            } else {
                exact_path(what)?;
                if !is_file(what) {
                    return Err(die(&[b"not a regular dependency: ", what]));
                }
                hash(what)?
            }
        }
        b"example" | b"external" => b"not-checked".to_vec(),
        _ => return Err(die(&[b"unknown reference class: ", class])),
    };
    out.extend_from_slice(&cat(&[b"reference|", class, b"|", what, b"|", &found, b"\n"]));
    Ok(())
}

/// The declaration's records, in order: the version first, then each root
/// walked and each reference resolved.
fn declared(text: &[u8], out: &mut Vec<u8>) -> Step<()> {
    let mut versioned = false;
    let mut roots: Vec<&[u8]> = Vec::new();
    for line in lines(text) {
        if line.is_empty() || line.starts_with(b"#") {
            continue;
        }
        if !versioned {
            if line != b"catalogue|1" {
                return Err(die(&[b"first record must be catalogue|1"]));
            }
            versioned = true;
            continue;
        }
        let fields: Vec<&[u8]> = line.split(|&c| c == b'|').collect();
        let (kind, name, mode) = match fields[..] {
            [kind, name, mode] if !name.is_empty() && !mode.is_empty() => (kind, name, mode),
            _ => return Err(die(&[b"malformed declaration: ", line])),
        };
        match kind {
            b"active" => {
                if mode != b"identical" {
                    return Err(die(&[b"unsupported transformation: ", mode]));
                }
                if roots.contains(&name) {
                    return Err(die(&[b"duplicate active root: ", name]));
                }
                out.extend_from_slice(&cat(&[b"root|", name, b"|", SOURCE, b"|identical\n"]));
                walk(name, b"active", Some(SOURCE), out)?;
                roots.push(name);
            }
            b"reference" => reference(name, mode, out)?,
            _ => return Err(die(&[b"unknown declaration: ", kind])),
        }
    }
    if !versioned {
        return Err(die(&[b"missing catalogue version"]));
    }
    if roots.is_empty() {
        return Err(die(&[b"no active roots declared"]));
    }
    Ok(())
}

/// The line of the sh tool's `cd`, which its shell's account of a failed one
/// names.
const CD_LINE: usize = 80;

/// The admission's report, whole.
fn check(args: &[Vec<u8>]) -> Step<Vec<u8>> {
    let (repository, given) = match args {
        [check, repository] if check == b"check" => (repository, &b""[..]),
        [check, repository, given] if check == b"check" => (repository, &given[..]),
        _ => return Err(die(&[b"usage: sh scripts/catalogue.sh check REPOSITORY [DECLARATION]"])),
    };
    if std::env::set_current_dir(path(repository)).is_err() {
        shell_line(CD_LINE, "cd \"$1\"", &[repository]);
        return Err(die(&[b"cannot open repository: ", repository]));
    }
    let declaration = if given.is_empty() { b"scripts/catalogue.config" } else { given };
    exact_path(declaration)?;
    if !is_file(declaration) {
        return Err(die(&[b"missing declaration: ", declaration]));
    }
    let mut skills = 0;
    for name in entries(SOURCE) {
        let skill = cat(&[SOURCE, b"/", &name]);
        if !is_dir(&skill) {
            continue;
        }
        let file = cat(&[&skill, b"/SKILL.md"]);
        exact_path(&file)?;
        if !is_file(&file) {
            return Err(die(&[b"not a regular skill: ", &file]));
        }
        skills += 1;
    }
    if skills == 0 {
        return Err(die(&[b"empty canonical catalogue: ", SOURCE]));
    }
    let mut out = cat(&[b"declaration|", declaration, b"|", &hash(declaration)?, b"\n"]);
    walk(SOURCE, b"source", None, &mut out)?;
    let Ok(text) = std::fs::read(path(declaration)) else {
        return Err(die(&[b"missing declaration: ", declaration]));
    };
    declared(&text, &mut out)?;
    out.extend_from_slice(b"admitted|1\n");
    Ok(out)
}

/// `agentic-sdlc catalogue check <repository> [<declaration>]`, its exit
/// status.
pub fn run(args: &[OsString]) -> u8 {
    if let Err(code) = req::forward_dir("catalogue") {
        return code;
    }
    match check(&args.iter().map(|a| a.clone().into_vec()).collect::<Vec<_>>()) {
        Ok(out) => req::emit(&out, 0),
        Err(code) => code,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_path_is_plain_with_no_empty_or_dotted_component() {
        for p in [&b"a/b.md"[..], b"/a/b", b".agents/skills", b"--stdin", b"a/..b", b"..a"] {
            assert!(is_valid_path(p), "{}", String::from_utf8_lossy(p));
        }
        for p in [&b""[..], b"/", b"a/", b"a//b", b".", b"..", b"./a", b"../a", b"a/./b", b"a/../b", b"a/.", b"a/..", b"//a", b"/../a", b"a b", b"a|b", b"\xc3\xa9"] {
            assert!(!is_valid_path(p), "{}", String::from_utf8_lossy(p));
        }
    }

    #[test]
    fn a_declaration_is_refused_before_its_first_root() {
        let mut out = Vec::new();
        for text in [&b"active|a|identical\n"[..], b"# none\n\n", b"catalogue|1\n", b"catalogue|1\ncatalogue|1\n", b"catalogue|1\nactive|a|b|c", b"catalogue|1\nmirror|a|b"] {
            assert_eq!(declared(text, &mut out), Err(2), "{}", String::from_utf8_lossy(text));
        }
        assert_eq!(out, b"");
        assert_eq!(reference(b"external", b"any thing", &mut out), Ok(()));
        assert_eq!(out, b"reference|external|any thing|not-checked\n");
    }
}
