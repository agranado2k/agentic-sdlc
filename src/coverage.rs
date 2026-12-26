//! `coverage` — the coverage check: which requirements no ticket covers, and
//! which tickets cover nothing (PRD-18, T-115). The port of
//! `scripts/coverage.sh`, whose file is now its forward.
//!
//! `coverage <prd-body-file> <ticket-file>…` reads the PRD's requirement
//! lines and each ticket's one bare `Covers:` line, and prints ids and labels
//! only: exit 0 nothing, 1 `uncovered: <id>` then `orphan: <label>` lines, 2 a
//! refusal on stderr, 3 a PRD with no requirement lines. The grammar is the
//! program's (`requirement`).

use crate::requirement::{self as req, readable_file};
use std::ffi::OsString;
use std::io::Write;
use std::os::unix::ffi::OsStringExt;

fn say(why: &str) -> u8 {
    eprintln!("x coverage: {why}");
    2
}

/// `agentic-sdlc coverage <prd-body-file> <ticket-file>…`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    let lib = req::join(&req::script_dir(), "requirement.lib.sh");
    match req::library_defines(&lib, &["req_prd_ids", "req_covers_ids"]) {
        Ok(()) => {}
        Err(None) => {
            return say("scripts/requirement.lib.sh, the requirement grammar, is missing beside this script — restore it from the kit")
        }
        Err(Some(f)) => return say(&format!("scripts/requirement.lib.sh defines no {f} — restore it from the kit")),
    }
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    if args.len() < 2 {
        return say("usage: sh scripts/coverage.sh <prd-body-file> <ticket-file>... — one file per drafted ticket, named by its label");
    }
    let Some(prd) = read(&args[0]) else { return say("the PRD body is not a readable file") };
    let reqs = req::prd_ids(&prd);
    if reqs.is_empty() {
        say("the PRD body carries no requirement lines — nothing to check");
        return 3;
    }
    let mut covered: Vec<Vec<u8>> = Vec::new();
    let mut orphans: Vec<Vec<u8>> = Vec::new();
    for t in &args[1..] {
        let label = t.rsplit(|&c| c == b'/').next().unwrap_or(t);
        if label.is_empty() || !label.iter().all(|&c| c.is_ascii_alphanumeric() || b"._-".contains(&c)) {
            return say("a ticket file's name is not a label ([A-Za-z0-9._-]) — name each file by its draft number");
        }
        let name = String::from_utf8_lossy(label);
        let Some(body) = read(t) else { return say(&format!("ticket {name}: not a readable file")) };
        let lines = covers_lines(&body);
        match lines.len() {
            0 => orphans.push(label.to_vec()),
            1 => match req::covers_ids(req::covers_value(&lines[0])) {
                Some(ids) => covered.extend(ids),
                None => {
                    return say(&format!(
                        "ticket {name}: its Covers: line is neither a list of requirement ids nor none (prefactor|open-issue|release)"
                    ))
                }
            },
            n => return say(&format!("ticket {name}: {n} Covers: lines — a ticket carries one")),
        }
    }
    let mut out = Vec::new();
    for r in reqs.iter().filter(|r| !covered.contains(r)) {
        out.extend_from_slice(b"uncovered: ");
        out.extend_from_slice(r);
        out.push(b'\n');
    }
    for o in &orphans {
        out.extend_from_slice(b"orphan: ");
        out.extend_from_slice(o);
        out.push(b'\n');
    }
    let gap = u8::from(!out.is_empty());
    let mut o = std::io::stdout().lock();
    if o.write_all(&out).and_then(|()| o.flush()).is_err() {
        return 1;
    }
    gap
}

/// `[ -f f ] && [ -r f ]`, then its bytes.
pub fn read(p: &[u8]) -> Option<Vec<u8>> {
    if !readable_file(p) {
        return None;
    }
    std::fs::read(req::path(p)).ok()
}

/// A ticket body's bare `Covers:` lines, every carriage return dropped.
pub fn covers_lines(body: &[u8]) -> Vec<Vec<u8>> {
    keyed_lines(body, b"Covers:")
}

/// A body's lines that open with `key`, every carriage return dropped first.
pub fn keyed_lines(body: &[u8], key: &[u8]) -> Vec<Vec<u8>> {
    let clean: Vec<u8> = body.iter().copied().filter(|&c| c != b'\r').collect();
    req::lines(&clean).into_iter().filter(|l| l.starts_with(key)).map(<[u8]>::to_vec).collect()
}
