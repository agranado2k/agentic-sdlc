//! `coverage` — the coverage check: which requirements no ticket covers, and
//! which tickets cover nothing (PRD-18, T-115). The port of
//! `scripts/coverage.sh`, whose file is now its forward.
//!
//! `coverage <prd-body-file> <ticket-file>…` reads the PRD's requirement
//! lines and each ticket's one bare `Covers:` line, and prints ids and labels
//! only: exit 0 nothing, 1 `uncovered: <id>` then `orphan: <label>` lines, 2 a
//! refusal on stderr, 3 a PRD with no requirement lines. The grammar is the
//! program's (`requirement`).

use crate::requirement::{self as req, keyed_lines, read};
use std::ffi::OsString;
use std::os::unix::ffi::OsStringExt;

fn say(why: &str) -> u8 {
    eprintln!("x coverage: {why}");
    2
}

/// `agentic-sdlc coverage <prd-body-file> <ticket-file>…`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    if let Err(code) = req::require_library(&["req_prd_ids", "req_covers_ids"], say) {
        return code;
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
        let lines = keyed_lines(&body, b"Covers:");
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
    req::emit(&out, u8::from(!out.is_empty()))
}
