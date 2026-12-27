//! `behavior-delta` — a deterministic candidate list for the behavior axis of
//! a two-axis review (PRD-18, T-118): the branch's deltas in the contract
//! artifacts the guards policy's `BEHAVIOR_DELTA_SURFACES` names, listed from
//! git, judging nothing. The port of `scripts/behavior-delta.sh`, whose file
//! is now its forward; the contract is written in that file's header.
//!
//! The policy is read as the pairing guard reads it (`crate::guards`); with
//! `POLICY_BASE` naming a ref whose policy cannot be read, the reader's line
//! comes first and every changed path is a candidate. Patterns are matched by
//! `grep -E` and lists sorted by `sort -u`, as the sh tool did, so a policy's
//! expression and a list's order mean what they meant.

use crate::guards::{load_policy, print, say, Load, Policy};
use crate::requirement::{self as req, cat, chomp, grep, os, sort_u};
use std::ffi::OsString;
use std::os::unix::ffi::OsStringExt;
use std::process::{Command, Stdio};

/// A git command, its stderr the caller's: `(status, stdout as $(…) keeps it)`.
fn git(args: &[&[u8]]) -> (Option<i32>, Vec<u8>) {
    match Command::new("git").args(args.iter().map(|a| os(a))).stdin(Stdio::null()).stderr(Stdio::inherit()).output() {
        Ok(o) => (o.status.code(), chomp(o.stdout)),
        Err(_) => (None, Vec::new()),
    }
}

/// awk's default fields: split on blanks, none empty.
fn fields(line: &[u8]) -> Vec<&[u8]> {
    line.split(|&c| c == b' ' || c == b'\t').filter(|f| !f.is_empty()).collect()
}

/// `awk '<cond on $1> {print $NF}'` over `rows`, one output line per match.
fn last_fields(rows: &[u8], keep: impl Fn(&[u8]) -> bool) -> Vec<u8> {
    let picked: Vec<&[u8]> = req::lines(rows)
        .into_iter()
        .filter_map(|l| {
            let f = fields(l);
            keep(f.first().copied().unwrap_or(b"")).then(|| f.last().copied().unwrap_or(b""))
        })
        .collect();
    chomp(picked.join(&b'\n'))
}

/// `section <title> <list>`: nothing for an empty list.
fn section(title: &[u8], list: &[u8]) {
    if list.is_empty() {
        return;
    }
    let mut s = cat(&[b"\n## ", title, b"\n"]);
    for l in req::lines(&cat(&[list, b"\n"])) {
        s.extend_from_slice(&cat(&[b"  ", l, b"\n"]));
    }
    print(&s);
}

/// The Conventional Commit type of a subject, empty when it is not one:
/// `^[a-z]+(\([^)]*\))?!?:[[:space:]]`.
pub fn commit_type(s: &[u8]) -> &[u8] {
    let n = s.iter().take_while(|c| c.is_ascii_lowercase()).count();
    if n == 0 {
        return b"";
    }
    let mut i = n;
    if s.get(i) == Some(&b'(') {
        match s[i + 1..].iter().position(|&c| c == b')') {
            Some(j) => i += j + 2,
            None => return b"",
        }
    }
    if s.get(i) == Some(&b'!') {
        i += 1;
    }
    let space = |c: &u8| matches!(c, b' ' | b'\t' | b'\n' | 0x0b | 0x0c | b'\r');
    if s.get(i) == Some(&b':') && s.get(i + 1).is_some_and(space) {
        &s[..n]
    } else {
        b""
    }
}

/// `agentic-sdlc behavior-delta [<base-ref>]`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    let here = match req::forward_dir("behavior-delta") {
        Ok(h) => h,
        Err(code) => return code,
    };
    let mut failed: Option<Vec<u8>> = None;
    let policy = match load_policy(&here) {
        Load::Loaded(p) => p,
        Load::Unconfigured => Policy::default(),
        Load::Closed(line) => {
            failed = Some(if line.is_empty() { b"-".to_vec() } else { line });
            Policy::default()
        }
        Load::Exit(code) => return code,
    };
    let surfaces = policy.get("BEHAVIOR_DELTA_SURFACES");
    let test_re = policy.get("GUARD_TEST_RE");
    let feature_re = policy.get("BEHAVIOR_DELTA_FEATURE_RE");

    let base_ref = args.first().map(|a| a.clone().into_vec()).filter(|a| !a.is_empty()).unwrap_or_else(|| b"origin/main".to_vec());
    let (st, base) = git(&[b"merge-base", &base_ref, b"HEAD"]);
    if st != Some(0) {
        say(&[b"cannot resolve merge-base(", &base_ref, b", HEAD)"]);
        return 1;
    }

    // $NF, not $2: a rename row's last field is the path at HEAD.
    let (st, status) = git(&[b"diff", b"--name-status", &base, b"HEAD"]);
    if st != Some(0) {
        return st.map_or(1, |c| c as u8);
    }
    let all = last_fields(&status, |_| true);
    let modified = last_fields(&status, |f| f.starts_with(b"M"));

    if let Some(line) = failed.as_deref().filter(|l| *l != b"-") {
        print(&cat(&[line, b"\n"]));
    }
    let branch = git(&[b"rev-parse", b"--abbrev-ref", b"HEAD"]).1;
    let short = git(&[b"rev-parse", b"--short", &base]).1;
    print(&cat(&["# Behavior-delta candidates \u{2014} ".as_bytes(), &branch, b" vs ", &base_ref, b" (merge-base ", &short, b")\n"]));

    if failed.is_some() {
        let at = std::env::var_os("POLICY_BASE").map(OsString::into_vec).unwrap_or_default();
        section(&cat(&["Every changed path \u{2014} the guards policy at POLICY_BASE=".as_bytes(), &at, b" cannot be read, so each is a candidate"]), &all);
        return 0;
    }
    if surfaces.is_empty() {
        print(b"\nNo contract artifacts configured. Add surfaces to BEHAVIOR_DELTA_SURFACES\n");
        print("in scripts/guards.config.sh \u{2014} until then this script cannot see anything,\n".as_bytes());
        print(b"which is not the same as there being nothing to see.\n");
        return 0;
    }

    // An edit to an existing assertion is a behavior change; an addition is
    // new coverage.
    let edited_tests = if test_re.is_empty() { Vec::new() } else { grep("-E", test_re, &modified) };
    section(b"Edited existing tests / specs (assertion changes = behavior changes)", &edited_tests);

    // Records are `label|regex`, split on the first pipe.
    let mut contract_re: Vec<u8> = Vec::new();
    let mut found_any = false;
    for record in req::lines(&cat(&[surfaces, b"\n"])) {
        if record.is_empty() || record.starts_with(b"#") {
            continue;
        }
        let Some(bar) = record.iter().position(|&c| c == b'|') else {
            say(&[b"behavior-delta: ignoring malformed surface record (no '|'): ", record]);
            continue;
        };
        let (label, re) = (&record[..bar], &record[bar + 1..]);
        if re.is_empty() {
            continue;
        }
        contract_re = if contract_re.is_empty() { re.to_vec() } else { cat(&[&contract_re, b"|", re]) };
        let hits = grep("-E", re, &all);
        found_any |= !hits.is_empty();
        section(label, &hits);
    }

    // A refactor or style commit whose own diff touches a contract artifact:
    // merges, pure moves and the unit test tier skipped (the header says why).
    let mut mixed: Vec<Vec<u8>> = Vec::new();
    let range = cat(&[&base, b"..HEAD"]);
    let shas = git(&[b"rev-list", b"--no-merges", &range]).1;
    for sha in shas.split(|c| c.is_ascii_whitespace()).filter(|s| !s.is_empty()) {
        let subject = git(&[b"log", b"-1", b"--format=%s", sha]).1;
        if !matches!(commit_type(&subject), b"refactor" | b"style") {
            continue;
        }
        let rows = git(&[b"diff-tree", b"--no-commit-id", b"--name-status", b"--find-renames", b"-r", sha]).1;
        if rows.is_empty() {
            continue;
        }
        let mut non_test = last_fields(&rows, |f| matches!(f, b"A" | b"M" | b"D"));
        if !test_re.is_empty() {
            non_test = grep("-Ev", test_re, &non_test);
        }
        let mut found = grep("-E", &contract_re, &non_test);
        if !feature_re.is_empty() {
            let edited = last_fields(&rows, |f| f == b"M");
            found = cat(&[&found, b"\n", &grep("-E", feature_re, &edited)]);
        }
        let kept: Vec<&[u8]> = req::lines(&found).into_iter().filter(|l| !l.is_empty()).collect();
        let hits = sort_u(&kept.join(&b'\n'));
        if hits.is_empty() {
            continue;
        }
        let short = git(&[b"rev-parse", b"--short", sha]).1;
        let mut entry = cat(&[&short, b" ", &subject]);
        for h in req::lines(&cat(&[&hits, b"\n"])) {
            entry.extend_from_slice(&cat(&[b"\n  ", h]));
        }
        mixed.push(entry);
    }
    let mixed = mixed.join(&b'\n');
    section(b"Commit separation \xe2\x80\x94 refactor/style commits touching contract artifacts", &mixed);

    if edited_tests.is_empty() && !found_any && mixed.is_empty() {
        print(b"\nNo contract-artifact deltas on this branch.\n");
    }
    0
}
