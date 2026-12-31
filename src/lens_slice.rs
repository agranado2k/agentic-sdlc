//! `lens-slice` — the slice of a branch's diff each `/review-pr` standards
//! lens reads, the whole diff for the behavior axis, and `--areas`, the review
//! areas a path belongs to (PRD-18, T-122). The port of `scripts/lens-slice.sh`,
//! whose file is now its forward; the contract is written in that file's header.
//!
//! The policy is read through the policy-file parser, never sourced: a line it
//! refuses is exit 78 with nothing written (docs/specs/port.md, ruling 8), and
//! `LENS_SLICE_RULES` is not taken from the environment. A policy the base
//! cannot give is the slicer's own exit 3: every lens gets the whole diff.
//! Patterns are matched by awk, as the sh slicer matched them, so a policy's
//! expression means what it meant.

use crate::behavior_delta::git;
use crate::guards::{foreign_owner, git_quiet, policy_at_base, print, read_policy, say, AtBase, Load};
use crate::requirement::{self as req, cat, chomp, env_nonempty, is_blank, is_file, os, path, physical, toplevel};
use std::ffi::OsString;
use std::io::Read;
use std::os::unix::ffi::OsStringExt;
use std::process::{Command, Stdio};

const ROSTER: [&str; 6] = ["security", "api-crud", "pattern", "simplicity", "reuse-dry", "test-hygiene"];
const USAGE: &[u8] = b"usage: sh scripts/lens-slice.sh <base-ref> <out-dir> | --areas";
const POLICY: &[u8] = b"scripts/lens-slice.config.sh";

/// `die`: one stderr line, the caller-error status.
fn die(parts: &[&[u8]]) -> u8 {
    say(&[b"lens-slice: ", &parts.concat()]);
    2
}

/// The rules one policy file assigns.
fn rules_in(file: &[u8]) -> Result<Vec<u8>, u8> {
    match read_policy(file) {
        Load::Loaded(p) => Ok(p.get("LENS_SLICE_RULES").to_vec()),
        Load::Exit(code) => Err(code),
        Load::Unconfigured | Load::Closed(_) => Err(2),
    }
}

/// `load_given`: the rules as the override names them, else as the working
/// tree beside the forward has them, else none.
fn load_given(here: &[u8]) -> Result<Vec<u8>, u8> {
    if let Some(named) = env_nonempty("LENS_SLICE_CONFIG") {
        if !is_file(&named) {
            return Err(die(&[b"LENS_SLICE_CONFIG=", &named, b" does not exist"]));
        }
        return rules_in(&named);
    }
    let beside = req::join(here, "lens-slice.config.sh");
    if is_file(&beside) {
        rules_in(&beside)
    } else {
        Ok(Vec::new())
    }
}

/// The rules as `POLICY_BASE` has them, or that the base cannot give them.
enum Rules {
    Read(Vec<u8>),
    /// Failed closed, with the reader's line when it gave one.
    Closed(Vec<u8>),
}

/// `load_at_base`: the rules at `base`, never the working tree's in place of
/// a base that cannot be read.
fn load_at_base(here: &[u8], base: &[u8]) -> Result<Rules, u8> {
    if !is_file(&req::join(here, "guards.lib.sh")) {
        say(&[b"lens-slice: POLICY_BASE is set but guards.lib.sh, the base read, is missing beside the slicer."]);
        return Ok(Rules::Closed(Vec::new()));
    }
    let Some(top) = toplevel(None).and_then(|t| physical(&t)) else {
        return Err(die(&[b"POLICY_BASE is set but this is not a git working tree"]));
    };
    let over = env_nonempty("LENS_SLICE_CONFIG");
    if over.is_none() {
        // The cwd repository's base is this slicer's policy only when the
        // slicer is that repository's own; crossing is LENS_SLICE_CONFIG's job.
        if let Some(own) = foreign_owner(here, &top) {
            say(&[
                b"lens-slice: refusing to read ",
                &top,
                b"'s lens-slice policy at ",
                base,
                " \u{2014} it is not the slicer's own repository (".as_bytes(),
                &own,
                b"). Set LENS_SLICE_CONFIG to cross repositories on purpose.",
            ]);
            return Ok(Rules::Closed(Vec::new()));
        }
    }
    match policy_at_base(here, &top, over.as_deref(), base, POLICY, &say) {
        AtBase::Copy(copy) => rules_in(&copy).map(|r| Rules::Read(chomp(r))),
        AtBase::Outside => load_given(here).map(Rules::Read),
        AtBase::Closed(line) => Ok(Rules::Closed(line)),
    }
}

/// awk's default fields of a line: split on blanks, none empty.
fn fields(line: &[u8]) -> Vec<&[u8]> {
    line.split(|&c| is_blank(c)).filter(|f| !f.is_empty()).collect()
}

/// Refuse a record for a lens off the roster, or one of more than three
/// fields, before anything is written.
fn refuse_malformed(rules: &[u8]) -> Result<(), u8> {
    let records: Vec<Vec<&[u8]>> = req::lines(rules).into_iter().map(fields).filter(|f| !f.is_empty()).collect();
    let named = |bad: &dyn Fn(&[&[u8]]) -> bool| records.iter().filter(|r| bad(r)).map(|r| r[0]).collect::<Vec<_>>().join(&b' ');
    let unknown = named(&|r| !ROSTER.iter().any(|l| l.as_bytes() == r[0]));
    if !unknown.is_empty() {
        return Err(die(&[b"LENS_SLICE_RULES names a lens not on the roster (", ROSTER.join(" ").as_bytes(), b"): ", &unknown]));
    }
    let long = named(&|r| r.len() > 3);
    if !long.is_empty() {
        return Err(die(&[b"LENS_SLICE_RULES has a record of more than three fields (lens include exclude): ", &long]));
    }
    Ok(())
}

/// Through ENVIRON, not `-v`: `awk -v` processes escapes, turning `\.` into `.`.
/// The program opens on its second line, as the sh slicer's did: awk's account
/// of a pattern it cannot read names the line.
const SELECT: &[u8] = br#"
NF && $0 ~ ENVIRON["LS_INC"] && (ENVIRON["LS_EXC"] == "" || $0 !~ ENVIRON["LS_EXC"])"#;

/// `lens_paths`: the paths the lens's first record selects, every path when it
/// has none; a path of blanks alone is dropped.
fn lens_paths(rules: &[u8], lens: &str, paths: &[u8]) -> Vec<u8> {
    let record = req::lines(rules).into_iter().map(fields).find(|f| f.first() == Some(&lens.as_bytes()));
    let Some(record) = record else {
        return req::lines(paths).into_iter().filter(|l| !fields(l).is_empty()).collect::<Vec<_>>().join(&b'\n');
    };
    let nth = |i: usize| record.get(i).copied().unwrap_or_default();
    chomp(req::filter("awk", &[SELECT], &cat(&[paths, b"\n"]), &[("LS_INC", nth(1)), ("LS_EXC", nth(2))]).1)
}

/// `--areas`: every lens named, then each path in the areas its rule selects.
fn areas(rules: &[u8]) -> u8 {
    let mut stdin = Vec::new();
    if let Err(e) = std::io::stdin().read_to_end(&mut stdin) {
        return die(&[format!("cannot read the paths: {e}").as_bytes()]);
    }
    let paths = chomp(stdin);
    let mut out: Vec<u8> = ROSTER.iter().flat_map(|l| format!("{l}\t\n").into_bytes()).collect();
    for lens in ROSTER {
        for p in req::lines(&lens_paths(rules, lens, &paths)) {
            out.extend_from_slice(&cat(&[lens.as_bytes(), b"\t", p, b"\n"]));
        }
    }
    req::emit(&out, 0)
}

/// `write`: the diff over exactly those paths, and its line on stdout.
fn write(out: &[u8], name: &str, base: &[u8], paths: &[u8]) -> Result<(), u8> {
    let file = cat(&[out, b"/", name.as_bytes(), b".diff"]);
    let made = std::fs::File::create(path(&file)).map_err(|e| die(&[b"cannot write ", &file, format!(": {e}").as_bytes()]))?;
    // One literal pathspec per path: no glob or magic in a file name widens it.
    let specs: Vec<Vec<u8>> = req::lines(paths).into_iter().filter(|p| !p.is_empty()).map(|p| cat(&[b":(literal)", p])).collect();
    if !specs.is_empty() {
        let ran = Command::new("git")
            .args(["-c", "core.quotePath=false", "diff"])
            .arg(os(base))
            .args(["HEAD", "--"])
            .args(specs.iter().map(|s| os(s)))
            .stdin(Stdio::null())
            .stdout(made)
            .status();
        match ran {
            Ok(st) if st.success() => {}
            Ok(st) => return Err(st.code().map_or(1, |c| c as u8)),
            Err(e) => return Err(die(&[b"cannot run git diff for ", name.as_bytes(), format!(": {e}").as_bytes()])),
        }
    }
    print(&cat(&[name.as_bytes(), format!(" {} ", specs.len()).as_bytes(), &file, b"\n"]));
    Ok(())
}

/// The slice form: one diff per lens, then the whole diff.
fn slice(rules: &[u8], base_ref: &[u8], out: &[u8]) -> Result<(), u8> {
    let Some(base) = git_quiet(&[b"merge-base", base_ref, b"HEAD"]) else {
        return Err(die(&[b"cannot resolve merge-base(", base_ref, b", HEAD)"]));
    };
    // -z: unquoted names. Without it git quotes a non-ASCII or special name,
    // and the quoted form matches no pathspec, dropping the file everywhere.
    let mut changed = git(&[b"diff", b"--name-only", b"-z", &base, b"HEAD"]).1;
    for c in changed.iter_mut().filter(|c| **c == 0) {
        *c = b'\n';
    }
    let changed = chomp(changed);
    // mkdir's own account of a failure comes first, as it did.
    if !Command::new("mkdir").arg("-p").arg(os(out)).status().is_ok_and(|s| s.success()) {
        return Err(die(&[b"cannot create ", out]));
    }
    for lens in ROSTER {
        write(out, lens, &base, &lens_paths(rules, lens, &changed))?;
    }
    write(out, "behavior", &base, &changed)
}

/// `agentic-sdlc lens-slice <base-ref> <out-dir> | --areas`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    match req::forward_dir("lens-slice") {
        Ok(here) => sliced(&here, &args.iter().map(|a| a.clone().into_vec()).collect::<Vec<_>>()).unwrap_or_else(|code| code),
        Err(code) => code,
    }
}

fn sliced(here: &[u8], args: &[Vec<u8>]) -> Result<u8, u8> {
    let to = match args {
        [flag] if flag == b"--areas" => None,
        [base, out] if base != b"--areas" => Some((base, out)),
        _ => return Err(die(&[USAGE])),
    };
    // --areas never reads a base.
    let loaded = match env_nonempty("POLICY_BASE").filter(|_| to.is_some()) {
        Some(at) => match load_at_base(here, &at)? {
            Rules::Closed(line) => {
                // No rule is trusted, so no lens is narrowed: the strictest
                // slice is the whole diff, for every lens.
                say(&[
                    b"lens-slice: the lens-slice policy at POLICY_BASE=",
                    &at,
                    " cannot be read \u{2014} failing closed, every lens gets the whole diff".as_bytes(),
                ]);
                Rules::Closed(line)
            }
            read => read,
        },
        None => Rules::Read(load_given(here)?),
    };
    let rules: &[u8] = match &loaded {
        Rules::Read(r) if r.is_empty() => {
            say(&["lens-slice: no rules in LENS_SLICE_RULES \u{2014} every lens gets the whole diff".as_bytes()]);
            r
        }
        Rules::Read(r) => {
            refuse_malformed(r)?;
            r
        }
        Rules::Closed(_) => b"",
    };
    let Some((base, out)) = to else { return Ok(areas(rules)) };
    slice(rules, base, out)?;
    Ok(match loaded {
        Rules::Read(_) => 0,
        Rules::Closed(line) => {
            if !line.is_empty() {
                print(&cat(&[&line, b"\n"]));
            }
            3
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_lens_with_no_record_takes_every_path_but_a_blank_one() {
        assert_eq!(lens_paths(b"security ^docs/", "pattern", b"docs/a.md\n \nsrc/b.rs"), b"docs/a.md\nsrc/b.rs");
    }

    #[test]
    fn a_record_selects_by_its_include_and_drops_by_its_exclude() {
        let rules = b"security ^docs/ \\.md$\nsecurity .";
        assert_eq!(lens_paths(rules, "security", b"docs/a.md\ndocs/bxmd\nsrc/b.rs"), b"docs/bxmd");
    }

    #[test]
    fn a_record_off_the_roster_or_too_long_is_refused() {
        assert_eq!(refuse_malformed(b"\nsecurity ^a ^b\n"), Ok(()));
        assert_eq!(refuse_malformed(b"securty ^a"), Err(2));
        assert_eq!(refuse_malformed(b"security ^a ^b c"), Err(2));
    }
}
