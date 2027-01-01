//! `check-table` — the check-table reader: does every requirement a ticket
//! covers have one passing row, at the tier the ticket stamped, in its PR's
//! check table? (PRD-18, T-115). The port of `scripts/check-table.sh`, whose
//! file is now its forward.
//!
//! `check-table [--paths <file>] <pr-body-file> <ticket-body-file>` prints requirement ids,
//! tokens and row numbers only: exit 0 nothing, 1 one `<word>: <id>` line per
//! gap, 2 a refusal (a broken row named by number), 3 no table. The id, the
//! `Covers:` value and the fence are the program's (`requirement`); the
//! tokens and the bounds are `scripts/vocab.sh`'s `fields`, and the ticket's
//! `Test-tier:` and `Accept-test:` lines go through its `check`, both run
//! from beside the forward as the sh tool ran them.
//!
//! `--paths <file>` names the PR's changed paths, one a line, and lets the
//! reader judge a body with no table itself (T-210): a diff whose every path
//! is one of the factory's records — under `.factory/items/` or
//! `.factory/inbox/`, never the manifest `.factory/project.yaml` — exits 3,
//! `records-only`; any other diff, an empty file included, owes one
//! `missing-row:` per covered id, exit 1. No line of the file is printed.

use crate::requirement::{self as req, chomp, is_blank as blank, is_space, keyed_lines, read, trim_with};
use std::ffi::{OsStr, OsString};
use std::io::Write;
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::process::{Command, Stdio};

const HEAD: &[u8] = b"| Requirement | Test tier | Result | Evidence |";

fn say(why: &str) -> u8 {
    eprintln!("x check-table: {why}");
    2
}

/// `agentic-sdlc check-table [--paths <file>] <pr-body-file> <ticket-body-file>`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    if let Err(code) = req::require_library(&["req_covers_ids", "fence_strip"], say) {
        return code;
    }
    let here = req::script_dir();
    let vocab = req::join(&here, "vocab.sh");
    if !req::can(&vocab, req::R_OK) {
        return say("scripts/vocab.sh, the vocabulary checker, is missing beside this script — restore it from the kit");
    }
    // The usage line stays the sh tool's, word for word: the port suite holds the two to it.
    const USAGE: &str = "usage: sh scripts/check-table.sh <pr-body-file> <ticket-body-file>";
    let mut args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    let mut paths = None;
    if args.first().map(Vec::as_slice) == Some(b"--paths") {
        if args.len() < 2 {
            return say(USAGE);
        }
        let Some(p) = read(&args[1]) else {
            return say("the paths file is not a readable file — write the PR's changed paths into a file first");
        };
        paths = Some(p);
        args.drain(..2);
    }
    if args.len() != 2 {
        return say(USAGE);
    }
    let (Some(pr), Some(tk)) = (read(&args[0]), read(&args[1])) else {
        return say("a body is not a readable file — fetch the PR body and the ticket body into files first");
    };
    match judge(&vocab, &pr, &tk, paths.as_deref()) {
        Ok(out) => req::emit(&out, u8::from(!out.is_empty())),
        Err(code) => code,
    }
}

/// `sh <vocab> <verb>` with `input` on stdin: its status and stdout, its
/// stderr dropped, run in the C locale as the sh tool exported it.
fn vocab_run(vocab: &[u8], verb: &str, input: &[u8]) -> (bool, Vec<u8>) {
    let child = Command::new("sh")
        .arg(OsStr::from_bytes(vocab))
        .arg(verb)
        .env("LC_ALL", "C")
        .env_remove("AGENTIC_SDLC_SCRIPT")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn();
    let Ok(mut child) = child else { return (false, Vec::new()) };
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(input);
    }
    match child.wait_with_output() {
        Ok(o) => (o.status.success(), o.stdout),
        Err(_) => (false, Vec::new()),
    }
}

/// Every value of a `<prefix><value>` line of the fields, joined by newlines.
fn field(fields: &[u8], prefix: &[u8]) -> Vec<u8> {
    let vals: Vec<&[u8]> = req::lines(fields).into_iter().filter_map(|l| l.strip_prefix(prefix)).collect();
    vals.join(&b'\n')
}

/// The lines `printf '%s\n' "$lines"` gives, for a lifted set.
fn joined(lines: &[Vec<u8>]) -> Vec<u8> {
    let mut v = lines.join(&b'\n');
    v.push(b'\n');
    v
}

/// Awk's default field split: runs of blanks and newlines, leading ones skipped.
fn awk_fields(line: &[u8]) -> Vec<&[u8]> {
    line.split(|&c| c == b' ' || c == b'\t' || c == b'\n').filter(|f| !f.is_empty()).collect()
}

/// `[ "$n" -le "$bound" ]`: false for a bound that is no integer.
fn within(n: usize, bound: &[u8]) -> bool {
    std::str::from_utf8(trim_with(bound, blank)).ok().and_then(|b| b.parse::<i64>().ok()).is_some_and(|b| n as i64 <= b)
}

struct Row {
    id: Vec<u8>,
    tier: Vec<u8>,
    res: Vec<u8>,
    key: Vec<u8>,
}

/// Does every line of a non-empty paths file name one of the factory's
/// records — a path under `.factory/items/` or `.factory/inbox/`, something
/// after the slash? (T-210) A carriage return is dropped first.
pub fn records_only(paths: &[u8]) -> bool {
    let clean: Vec<u8> = paths.iter().copied().filter(|&c| c != b'\r').collect();
    let body = clean.strip_suffix(b"\n").unwrap_or(&clean);
    body.split(|&c| c == b'\n').all(|l| {
        [&b".factory/items/"[..], b".factory/inbox/"].iter().any(|pre| l.len() > pre.len() && l.starts_with(pre))
    })
}

/// The reader, with the PR's changed paths when the caller gave them.
pub fn judge(vocab: &[u8], pr: &[u8], tk: &[u8], paths: Option<&[u8]>) -> Result<Vec<u8>, u8> {
    // --- the vocabulary
    let (ok, fields) = vocab_run(vocab, "fields", b"");
    let fields = chomp(fields);
    if !ok {
        if fields.starts_with(b"fail-closed ") {
            let first = fields.split(|&c| c == b'\n').next().unwrap_or(&[]);
            let mut o = std::io::stdout().lock();
            let _ = o.write_all(first).and_then(|()| o.write_all(b"\n")).and_then(|()| o.flush());
            let base = std::env::var_os("POLICY_BASE").unwrap_or_default();
            return Err(say(&format!(
                "the vocabulary policy at POLICY_BASE={} cannot be read — failing closed",
                base.to_string_lossy()
            )));
        }
        return Err(say("scripts/vocab.sh could not print its fields — the vocabulary policy is broken"));
    }
    let tiers = field(&fields, b"test-tier (keyed): ");
    let results = field(&fields, b"result: ");
    if tiers.is_empty() || results.is_empty() {
        return Err(say("the vocabulary policy declares no test-tier or no result field — add them (UPDATING.md, 0.91.0)"));
    }
    let mut bound = field(&fields, b"bound test-tier: ");
    if bound.is_empty() {
        bound = field(&fields, b"bound: ");
    }
    if bound.is_empty() {
        bound = b"8".to_vec();
    }

    // --- the ticket
    let covers = keyed_lines(tk, b"Covers:");
    let covered = match covers.len() {
        0 => Vec::new(),
        1 => req::covers_ids(req::covers_value(&covers[0])).ok_or_else(|| {
            say("the ticket's Covers: line is neither a list of requirement ids nor none (prefactor|open-issue|release)")
        })?,
        n => return Err(say(&format!("the ticket carries {n} Covers: lines — a ticket carries one"))),
    };
    let stamp_lines = keyed_lines(tk, b"Test-tier:");
    let mut stamps: Vec<(Vec<u8>, Vec<u8>)> = Vec::new();
    if !stamp_lines.is_empty() {
        let n = stamp_lines.len();
        if !within(n, &bound) {
            return Err(say(&format!(
                "the ticket carries {n} Test-tier: lines — the policy's bound is {}",
                String::from_utf8_lossy(&bound)
            )));
        }
        if !vocab_run(vocab, "check", &joined(&stamp_lines)).0 {
            return Err(say("the ticket's Test-tier: lines are refused by scripts/vocab.sh — run it on them to see why"));
        }
        for l in &stamp_lines {
            let f = awk_fields(l);
            stamps.push((f.get(1).unwrap_or(&&b""[..]).to_vec(), f.get(2).unwrap_or(&&b""[..]).to_vec()));
        }
    }
    let accept_lines = keyed_lines(tk, b"Accept-test:");
    let mut approved: Vec<(Vec<u8>, Vec<u8>)> = Vec::new();
    if !accept_lines.is_empty() {
        let n = accept_lines.len();
        let mut abound = field(&fields, b"bound accept-test: ");
        if abound.is_empty() {
            abound = bound.clone();
        }
        if !within(n, &abound) {
            return Err(say(&format!(
                "the ticket carries {n} Accept-test: lines — the policy's bound is {}",
                String::from_utf8_lossy(&abound)
            )));
        }
        if !vocab_run(vocab, "check", &joined(&accept_lines)).0 {
            return Err(say("the ticket's Accept-test: lines are refused by scripts/vocab.sh — run it on them to see why"));
        }
        for l in &accept_lines {
            let v = trim_with(&l[b"Accept-test:".len()..], is_space);
            approved.push(accept_entry(v));
        }
    }

    // --- the table: outside every fence, above the appendix marker
    let clean: Vec<u8> = pr.iter().copied().filter(|&c| c != b'\r').collect();
    let above = above_appendix(&chomp(clean));
    // The sh tool counted the markers with grep, whose `[ \t]` is a space, a
    // backslash or a `t`, and parsed the table with awk, whose `[ \t]` is a
    // space or a tab: both readings are kept as they were.
    let grep_blank = |c: u8| c == b' ' || c == b'\\' || c == b't';
    let m = above.iter().filter(|l| is_marker(l, b"<!-- check-table -->", grep_blank)).count();
    if m == 0 {
        say("the PR body carries no check table (no <!-- check-table --> marker line above the explain-diff marker)");
        // Judged against the diff (T-210): a records-only diff owes no table.
        let Some(paths) = paths else { return Err(3) };
        if records_only(paths) {
            say("records-only: the diff changes only the factory's records — the check table is not applicable");
            return Err(3);
        }
        if covered.is_empty() {
            return Err(3);
        }
        let mut out = Vec::new();
        for id in &covered {
            out.extend_from_slice(b"missing-row: ");
            out.extend_from_slice(id);
            out.push(b'\n');
        }
        return Ok(out);
    }
    if m > 1 {
        return Err(say(&format!("the PR body carries {m} check-table markers — a body carries one table")));
    }
    let rows = parse_rows(&above, &tiers, &results).map_err(|what| say(&format!("{what} breaks the check table's grammar (the kit's ADR-0037 clause 9)")))?;

    // --- the verdict
    let mut out = Vec::new();
    let mut line = |word: &str, id: &[u8]| {
        out.extend_from_slice(word.as_bytes());
        out.extend_from_slice(b": ");
        out.extend_from_slice(id);
        out.push(b'\n');
    };
    for id in &covered {
        let mine: Vec<&Row> = rows.iter().filter(|r| r.id == *id).collect();
        let Some(first) = mine.first() else {
            line("missing-row", id);
            continue;
        };
        let want = stamps.iter().find(|(k, _)| k == id).map(|(_, t)| t.as_slice()).unwrap_or(b"");
        if !want.is_empty() && want != first.tier.as_slice() {
            line("tier-differs", id);
        }
        if approved.iter().any(|(k, _)| k == id) && !approved.iter().any(|(k, p)| k == id && *p == first.key) {
            line("not-approved", id);
        }
        match first.res.as_slice() {
            b"fail" => line("fail", id),
            b"skipped" => line("skipped", id),
            _ => {}
        }
        if mine.len() != 1 {
            line("extra-row", id);
        }
    }
    let mut seen: Vec<&[u8]> = Vec::new();
    for r in &rows {
        if seen.contains(&r.id.as_slice()) {
            continue;
        }
        seen.push(&r.id);
        if !covered.contains(&r.id) {
            line("extra-row", &r.id);
        }
    }
    Ok(out)
}

/// A body's lines outside every fence, down to the appendix marker.
fn above_appendix(body: &[u8]) -> Vec<Vec<u8>> {
    let own = req::fence_strip(&req::lines(body)).into_iter();
    own.take_while(|l| !is_marker(l, b"<!-- explain-diff-appendix -->", blank)).collect()
}

/// A `pass` row, and the test its evidence pins: each of the three is `-`
/// when the evidence is a URL.
#[derive(Debug, PartialEq)]
pub struct Pin {
    pub id: Vec<u8>,
    pub path: Vec<u8>,
    pub test: Vec<u8>,
    pub commit: Vec<u8>,
}

/// The `pass` rows of a body's check table, one per id, for a caller that had
/// the table held to its grammar first.
pub fn pins(body: &[u8]) -> Vec<Pin> {
    let clean: Vec<u8> = body.iter().copied().filter(|&c| c != b'\r').collect();
    let above = above_appendix(&clean);
    let table = above.iter().skip_while(|l| !is_marker(l, b"<!-- check-table -->", blank));
    let mut found: Vec<Pin> = Vec::new();
    // The marker, the header and the separator, then the rows.
    for row in table.skip(3).take_while(|l| l.starts_with(b"|")) {
        let cells: Vec<&[u8]> = trim(row).split(|&c| c == b'|').map(trim).collect();
        let [_, id, _, result, evidence, ..] = cells[..] else { continue };
        if result != b"pass" || !req::is_bounded_id(id) || found.iter().any(|p| p.id == id) {
            continue;
        }
        let none = || b"-".to_vec();
        let (path, test, commit) = match pin_parts(evidence) {
            Some(at) => {
                let colons = evidence.iter().position(|&c| c == b':').unwrap_or(at);
                (evidence[..colons].to_vec(), evidence[colons + 2..at].to_vec(), evidence[at + 1..].to_vec())
            }
            None => (none(), none(), none()),
        };
        found.push(Pin { id: id.to_vec(), path, test, commit });
    }
    found
}

/// An `Accept-test:` value, as `<id>` and its `<path>::<test>`: the first
/// field, and the value with that field and the blanks after it dropped —
/// up to the next tab, as the sh tool's tab-split read it.
fn accept_entry(v: &[u8]) -> (Vec<u8>, Vec<u8>) {
    let id = awk_fields(v).first().map_or(Vec::new(), |f| f.to_vec());
    let lead = v.iter().take_while(|&&c| blank(c)).count();
    let tok = v[lead..].iter().take_while(|&&c| !blank(c)).count();
    let gap = v[lead + tok..].iter().take_while(|&&c| blank(c)).count();
    let rest: &[u8] = if tok > 0 && gap > 0 { &v[lead + tok + gap..] } else { v };
    let pin = rest.split(|&c| c == b'\t').next().unwrap_or(&[]).to_vec();
    (id, pin)
}

/// `^[ \t]*<text>[ \t]*$`, the blank set given. The text opens and closes
/// on a character no blank set holds, so the indent is the line's whole run
/// of blanks.
fn is_marker(line: &[u8], text: &[u8], blank: impl Fn(u8) -> bool) -> bool {
    let lead = line.iter().take_while(|&&c| blank(c)).count();
    line[lead..].strip_prefix(text).is_some_and(|rest| rest.iter().all(|&c| blank(c)))
}

fn trim(s: &[u8]) -> &[u8] {
    trim_with(s, blank)
}

fn parse_rows(above: &[Vec<u8>], tiers: &[u8], results: &[u8]) -> Result<Vec<Row>, String> {
    let tiers = [&b" "[..], tiers, b" "].concat();
    let results = [&b" "[..], results, b" "].concat();
    let has = |set: &[u8], tok: &[u8]| {
        let needle = [&b" "[..], tok, b" "].concat();
        !tok.is_empty() && set.windows(needle.len()).any(|w| w == needle.as_slice())
    };
    let mut state = 0;
    let mut rows = Vec::new();
    let mut r = 0;
    for line in above {
        match state {
            0 => {
                if is_marker(line, b"<!-- check-table -->", blank) {
                    state = 1;
                }
            }
            1 => {
                if trim(line) != HEAD {
                    return Err("the header row".into());
                }
                state = 2;
            }
            2 => {
                if !is_separator(trim(line)) {
                    return Err("the separator row".into());
                }
                state = 3;
            }
            _ => {
                if line.first() != Some(&b'|') {
                    break;
                }
                r += 1;
                if r > 64 {
                    return Err(format!("row {r} (a table holds at most 64 rows)"));
                }
                let t = trim(line);
                if t.last() != Some(&b'|') || t.len() < 2 {
                    return Err(format!("row {r}"));
                }
                let inner = &t[1..t.len() - 1];
                let cells: Vec<&[u8]> = if inner.is_empty() { Vec::new() } else { inner.split(|&c| c == b'|').collect() };
                if cells.len() != 4 {
                    return Err(format!("row {r}"));
                }
                let (id, tier, res, ev) = (trim(cells[0]), trim(cells[1]), trim(cells[2]), trim(cells[3]));
                if !req::is_bounded_id(id) || !has(&tiers, tier) || !has(&results, res) || !evidence_ok(ev, res) {
                    return Err(format!("row {r}"));
                }
                let key = match pin_parts(ev) {
                    Some(at) => ev[..at].to_vec(),
                    None => b"-".to_vec(),
                };
                rows.push(Row { id: id.to_vec(), tier: tier.to_vec(), res: res.to_vec(), key });
            }
        }
    }
    match state {
        1 => Err("the header row".into()),
        2 => Err("the separator row".into()),
        _ => Ok(rows),
    }
}

/// `^\|([ \t]*:?-+:?[ \t]*\|){4}$`.
fn is_separator(t: &[u8]) -> bool {
    let Some(rest) = t.strip_prefix(b"|") else { return false };
    let Some(inner) = rest.strip_suffix(b"|") else { return false };
    let cells: Vec<&[u8]> = inner.split(|&c| c == b'|').collect();
    cells.len() == 4
        && cells.iter().all(|c| {
            let c = trim(c);
            let c = c.strip_prefix(b":").unwrap_or(c);
            let c = c.strip_suffix(b":").unwrap_or(c);
            !c.is_empty() && c.iter().all(|&d| d == b'-')
        })
}

fn plain(c: u8) -> bool {
    c.is_ascii_alphanumeric() || b"._/-".contains(&c)
}

/// `^[A-Za-z0-9._/-]+::[ -~]+@[0-9a-fA-F]+$`: the index of the `@` before the sha.
fn pin_parts(s: &[u8]) -> Option<usize> {
    let p = s.iter().take_while(|&&c| plain(c)).count();
    if p == 0 || !s[p..].starts_with(b"::") {
        return None;
    }
    let rest = &s[p + 2..];
    if !rest.iter().all(|&c| (0x20..=0x7e).contains(&c)) {
        return None;
    }
    let at = rest.iter().rposition(|&c| c == b'@')?;
    let sha = &rest[at + 1..];
    (at > 0 && !sha.is_empty() && sha.iter().all(u8::is_ascii_hexdigit)).then_some(p + 2 + at)
}

fn evidence_ok(s: &[u8], result: &[u8]) -> bool {
    if s == b"-" {
        return result == b"skipped";
    }
    if let Some(at) = pin_parts(s) {
        let sha = s.len() - at - 1;
        return (7..=40).contains(&sha) && at <= 200;
    }
    s.strip_prefix(b"https://").is_some_and(|u| !u.is_empty() && u.iter().all(|&c| plain(c) || b":#?=&%".contains(&c)))
        && s.len() <= 200
}
