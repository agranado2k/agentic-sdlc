//! `stamp` — the stamp reader: a ticket's stamp lines, checked, out of an
//! untrusted body (PRD-18, T-116). The port of `scripts/stamp.sh`, whose file
//! is now its forward; the contract — what a stamp line is, the bound, and
//! exits 0, 2, 3, 4 and 5 — is written in that file's header.
//!
//! The body comes from the tracker (`gh issue view`) for an issue number, or
//! from `factory stamp` for a factory ticket id; the checker is
//! `scripts/vocab.sh` and the requirement grammar `scripts/requirement.lib.sh`,
//! both found from the git top level the forward's file lives in, never the
//! caller's directory. The only ticket text that leaves this program is lines
//! the checker passed; a refusal names the field, never the value.
//!
//! The per-key bound is counted by the same awk program the sh tool ran: its
//! message names the policy's per-field bounds in awk's own array order,
//! which differs between awks, so only awk can print it byte for byte.

use crate::requirement::{self as req, cat, chomp, covers_ids, dirname, is_space, os, path, trim_with};
use std::ffi::{OsStr, OsString};
use std::io::Write;
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::process::{Command, Stdio};

/// Lines of a key the reader passes on when the policy publishes no bound.
const STAMP_PER_KEY: &str = "8";

const BOUND_AWK: &str = r#"
	FILENAME == bounds {
		if ($0 ~ /^bound: [0-9]+$/) { sub(/^bound: /, ""); max = $0 + 0 }
		else if ($0 ~ /^bound [a-z][a-z0-9-]*: [0-9]+$/) { k = $2; sub(/:$/, "", k); b[k] = $3 + 0 }
		next
	}
	{
		k = $0; sub(/:.*/, "", k); sub(/^[[:space:]]*/, "", k); sub(/[[:space:]]*$/, "", k)
		gsub(/[[:space:]_]+/, "-", k); n[tolower(k)]++
	}
	END {
		split("accept-test class confidence covers domain label risk risk-confidence targets test-tier tier", ks, " ")
		for (i = 1; i in ks; i++) {
			k = ks[i]; m = (k in b) ? b[k] : max
			if (n[k] > m) printf "%s%d %s lines", (s++ ? ", " : ""), n[k], k
		}
		if (s) { printf " — past the bound of %d a key", max; for (k in b) printf ", %d %s", b[k], k }
	}"#;

fn say(why: &[u8]) {
    let line = [&b"x stamp: "[..], why, b"\n"].concat();
    let _ = std::io::stderr().write_all(&line);
}

fn usage() -> u8 {
    say("usage: sh scripts/stamp.sh <issue-number> | T-<n> — the issue's number, digits only, or a factory ticket id, T- and 1 to 6 digits (a temporary T-~<hex> id is not stampable)".as_bytes());
    2
}

/// A child in the reader's environment: the C locale, as the sh tool exported it.
fn child(program: impl AsRef<OsStr>) -> Command {
    let mut c = Command::new(program);
    c.env("LC_ALL", "C").env_remove("AGENTIC_SDLC_SCRIPT");
    c
}

/// A child's exit as sh reports it: its code, or 128 and the signal.
pub fn code(s: std::process::ExitStatus) -> i32 {
    use std::os::unix::process::ExitStatusExt;
    s.code().unwrap_or_else(|| 128 + s.signal().unwrap_or(0))
}

/// What the one argument names.
enum Target {
    Issue(Vec<u8>),
    Ticket(Vec<u8>),
}

/// `T-` and 1 to 6 digits, or digits alone; anything else is a usage error.
fn target(a: &[u8]) -> Option<Target> {
    let digits = |s: &[u8]| !s.is_empty() && s.iter().all(u8::is_ascii_digit);
    match a.strip_prefix(b"T-") {
        Some(n) if n.first().is_some_and(u8::is_ascii_digit) => (digits(n) && a.len() <= 8).then(|| Target::Ticket(a.to_vec())),
        _ => digits(a).then(|| Target::Issue(a.to_vec())),
    }
}

/// `command -v <name>` for an executable on PATH: its file.
pub fn on_path(name: &str) -> Option<Vec<u8>> {
    let p = std::env::var_os("PATH")?;
    p.as_bytes().split(|&c| c == b':').find_map(|d| {
        let dir: &[u8] = if d.is_empty() { b"." } else { d };
        let f = cat(&[dir, b"/", name.as_bytes()]);
        (std::fs::metadata(path(&f)).is_ok_and(|m| m.is_file()) && req::can(&f, 1)).then_some(f)
    })
}

/// A scratch directory under `${TMPDIR:-/tmp}`, removed when dropped.
pub(crate) struct Scratch(pub(crate) std::path::PathBuf);

impl Scratch {
    /// One named `<name>.<unique>`.
    pub(crate) fn make(name: &str) -> Option<Scratch> {
        let base = std::env::var_os("TMPDIR").filter(|t| !t.is_empty()).unwrap_or_else(|| "/tmp".into());
        Scratch::make_in(std::path::Path::new(&base), name)
    }

    /// The same under a directory the caller names.
    pub(crate) fn make_in(base: &std::path::Path, name: &str) -> Option<Scratch> {
        let seed = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.subsec_nanos());
        for n in 0..100u32 {
            let dir = base.join(format!("{name}.{}{seed:x}{n}", std::process::id()));
            use std::os::unix::fs::DirBuilderExt;
            if std::fs::DirBuilder::new().mode(0o700).create(&dir).is_ok() {
                return Some(Scratch(dir));
            }
        }
        None
    }
}

/// The scratch directory and its two files, for the signal handler.
static SCRATCH_PATHS: std::sync::OnceLock<[std::ffi::CString; 3]> = std::sync::OnceLock::new();

extern "C" {
    fn raise(sig: std::ffi::c_int) -> std::ffi::c_int;
    fn rmdir(path: *const std::ffi::c_char) -> std::ffi::c_int;
}
use crate::requirement::{signal, unlink};

/// HUP, INT or TERM: the scratch directory goes, then the signal ends the
/// reader as it would have — never on to a verdict with its scratch gone.
/// Only async-signal-safe calls: unlink, rmdir, signal and raise.
extern "C" fn on_signal(sig: std::ffi::c_int) {
    // SAFETY: the paths are NUL-terminated and live for the program's life;
    // each call is async-signal-safe, and SIG_DFL then raise ends the
    // process by the signal itself.
    unsafe {
        if let Some([dir, fields, lifted]) = SCRATCH_PATHS.get() {
            unlink(fields.as_ptr());
            unlink(lifted.as_ptr());
            rmdir(dir.as_ptr());
        }
        signal(sig, req::SIG_DFL);
        raise(sig);
    }
}

impl Scratch {
    /// Remove the directory on HUP, INT or TERM as well as on drop.
    fn on_signals(&self) {
        let c = |p: std::path::PathBuf| std::ffi::CString::new(p.into_os_string().into_vec()).ok();
        if let (Some(d), Some(f), Some(l)) = (c(self.0.clone()), c(self.0.join("fields")), c(self.0.join("lifted"))) {
            let _ = SCRATCH_PATHS.set([d, f, l]);
            req::on_terminating_signals(on_signal);
        }
    }
}

impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// Does the line open with a stamp key, as the sh tool's filter reads one:
/// `^[[:space:]]*(<keys>)[[:space:]]*:`, case folded, `label` for a ticket.
pub fn is_stamp_line(line: &[u8], with_label: bool) -> bool {
    let lower: Vec<u8> = line.to_ascii_lowercase();
    let s = &lower[lower.iter().position(|&c| !is_space(c)).unwrap_or(lower.len())..];
    let colon_after = |rest: &[u8]| rest.iter().find(|&&c| !is_space(c)) == Some(&b':');
    let simple: &[&[u8]] = &[b"tier", b"confidence", b"domain", b"targets", b"class", b"covers", b"risk"];
    let label: &[&[u8]] = if with_label { &[b"label"] } else { &[] };
    if simple.iter().chain(label).any(|w| s.strip_prefix(*w).is_some_and(colon_after)) {
        return true;
    }
    let compound: [(&[u8], &[u8]); 3] = [(b"risk", b"confidence"), (b"test", b"tier"), (b"accept", b"test")];
    compound.iter().any(|(first, second)| {
        let Some(rest) = s.strip_prefix(*first) else { return false };
        let rest = match rest.first() {
            Some(b'-') => &rest[1..],
            Some(&c) if is_space(c) || c == b'_' => &rest[rest.iter().position(|&c| !(is_space(c) || c == b'_')).unwrap_or(rest.len())..],
            _ => return false,
        };
        rest.strip_prefix(*second).is_some_and(colon_after)
    })
}

/// A line's key, folded as the checker folds one: case dropped, a run of
/// spaces or underscores read as a hyphen. One of the filter's words, so it
/// is safe to print; the value is not.
pub fn key_of(line: &[u8]) -> Vec<u8> {
    let head = &line[..line.iter().position(|&c| c == b':').unwrap_or(line.len())];
    let t = trim_with(head, is_space);
    let mut k = Vec::new();
    let mut in_run = false;
    for &c in t {
        if is_space(c) || c == b'_' {
            if !in_run {
                k.push(b'-');
            }
            in_run = true;
        } else {
            k.push(c.to_ascii_lowercase());
            in_run = false;
        }
    }
    k
}

/// Does the policy's `fields` output declare the key?
pub fn declared(fields: &[u8], key: &[u8]) -> bool {
    req::lines(fields).into_iter().any(|l| {
        let Some(rest) = l.strip_prefix(key) else { return false };
        let rest = ["(open)", "(query)", "(qualified)", "(keyed)", "(keyed pin)"]
            .iter()
            .find_map(|q| rest.strip_prefix(format!(" {q}").as_bytes()))
            .unwrap_or(rest);
        rest == b":" || rest.starts_with(b": ")
    })
}

/// The text after a line's first colon, trimmed.
fn value_of(line: &[u8]) -> &[u8] {
    let rest = &line[line.iter().position(|&c| c == b':').map_or(line.len(), |i| i + 1)..];
    trim_with(rest, is_space)
}

/// An `Accept-test:` line's requirement id: its value's first word.
fn accept_id(line: &[u8]) -> &[u8] {
    let v = value_of(line);
    &v[..v.iter().position(|&c| is_space(c)).unwrap_or(v.len())]
}

/// What the refusal says a field's vocabulary is, from the policy's fields.
pub fn vocabulary_said(fields: &[u8], key: &[u8]) -> Vec<u8> {
    let mut said: Vec<Vec<u8>> = Vec::new();
    for l in req::lines(fields) {
        let Some(rest) = l.strip_prefix(key) else { continue };
        let mut cur = l.to_vec();
        let mut printed = Vec::new();
        if rest.starts_with(b" (query):") {
            cur = b"a trace filter: kind=<kind> and up to seven <key>=<value> terms".to_vec();
            printed.push(cur.clone());
        }
        let rest_now = cur.strip_prefix(key).map(<[u8]>::to_vec);
        if let Some(r) = &rest_now {
            if r.starts_with(b" (keyed pin):") {
                cur = b"a requirement id, then a test pin <path>::<test-name>".to_vec();
                printed.push(cur.clone());
            }
        }
        if let Some(v) = cur.strip_prefix(key).and_then(|r| r.strip_prefix(b" (keyed): ")) {
            cur = cat(&[b"a requirement id, then one of ", v]);
            printed.push(cur.clone());
        }
        if let Some(r) = cur.strip_prefix(key) {
            let r = r.strip_prefix(b" (open)").unwrap_or(r);
            if let Some(v) = r.strip_prefix(b": ") {
                cur = v.to_vec();
                printed.push(cur.clone());
            }
        }
        if let Some(v) = cur.strip_prefix(key).and_then(|r| r.strip_prefix(b" (qualified): ")) {
            cur = v.to_vec();
            printed.push(cur.clone());
        }
        said.extend(printed);
    }
    said.join(&b'\n')
}

/// `printf '%s\n' <lines> | sh <vocab>`: the check's exit as sh reports it,
/// its stdout passed through and its stderr dropped.
fn check(vocab: &[u8], lines: &[u8]) -> i32 {
    let spawned = child("sh").arg(os(vocab)).stdin(Stdio::piped()).stdout(Stdio::inherit()).stderr(Stdio::null()).spawn();
    let Ok(mut c) = spawned else { return 127 };
    if let Some(mut i) = c.stdin.take() {
        let _ = i.write_all(lines);
    }
    c.wait().map_or(127, code)
}

fn joined(lines: &[Vec<u8>]) -> Vec<u8> {
    lines.iter().flat_map(|l| [&l[..], b"\n"]).flatten().copied().collect()
}

/// `agentic-sdlc stamp <issue-number> | T-<n>`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    if args.len() != 1 {
        return usage();
    }
    let Some(target) = target(&args[0]) else { return usage() };
    let (subj, with_label) = match &target {
        Target::Ticket(t) => (cat(&[b"ticket ", t]), true),
        Target::Issue(n) => (cat(&[b"issue #", n]), false),
    };

    // The checkout is the one this tool's file lives in, never the caller's:
    // the forward names it. Run with no forward, there is no kit to name, and
    // a `scripts/` under the current directory is never run in its place.
    if std::env::var_os("AGENTIC_SDLC_SCRIPT").is_none_or(|s| s.is_empty()) {
        say(b"run it through scripts/stamp.sh - AGENTIC_SDLC_SCRIPT names no kit, and the current directory's scripts are never run");
        return 2;
    }
    let here_given = req::script_dir();
    let here = std::fs::canonicalize(path(&here_given)).map(|p| p.into_os_string().into_vec()).unwrap_or(here_given);
    let top = child("git")
        .env_remove("GIT_DIR")
        .env_remove("GIT_WORK_TREE")
        .arg("-C")
        .arg(os(&here))
        .args(["rev-parse", "--show-toplevel"])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output();
    let root = match top {
        Ok(o) if o.status.success() => chomp(o.stdout),
        _ => dirname(&here),
    };
    let vocab = cat(&[&root, b"/scripts/vocab.sh"]);

    // A factory ticket: a factory project, and the factory's own reader.
    // Decided before anything is made or run; nothing is fetched, so no 4.
    if let Target::Ticket(t) = &target {
        let manifest = cat(&[&root, b"/.factory/project.yaml"]);
        if !std::fs::metadata(path(&manifest)).is_ok_and(|m| m.is_file()) {
            say(&cat(&[t, b": this checkout is no factory project \xe2\x80\x94 no .factory/project.yaml at its git top level, ", &root, b"; nothing read"]));
            return 2;
        }
        if on_path("factory").is_none() {
            say(&cat(&[t, ": no `factory` binary on PATH, so no factory stamp read — read the ticket's forge issue instead: sh scripts/stamp.sh <issue-number>".as_bytes()]));
            return 3;
        }
    }

    let Some(scratch) = Scratch::make("stamp") else {
        say("no scratch directory — nothing read".as_bytes());
        return if with_label { 3 } else { 4 };
    };
    scratch.on_signals();

    let body = match &target {
        Target::Ticket(t) => {
            let o = child("factory")
                .env_remove("GIT_DIR")
                .env_remove("GIT_WORK_TREE")
                .current_dir(path(&root))
                .arg("stamp")
                .arg(os(t))
                .stdin(Stdio::inherit())
                .stderr(Stdio::null())
                .output();
            let (rc, out) = match o {
                Ok(o) => (code(o.status), o.stdout),
                Err(_) => (127, Vec::new()),
            };
            match rc {
                0 => out,
                2 | 3 | 5 => {
                    let why = match rc {
                        2 => ": factory stamp refused it — no such ticket, or a refused value; nothing printed",
                        3 => ": factory stamp read no stamp — no stamp line, or no checker; not a refusal, nothing printed",
                        _ => ": factory stamp found too many stamp lines of a key — a stop, nothing printed",
                    };
                    say(&cat(&[t, why.as_bytes()]));
                    return rc as u8;
                }
                n => {
                    say(&cat(&[t, format!(": factory stamp exited {n}, a status it does not define — no stamp read, nothing printed").as_bytes()]));
                    return 3;
                }
            }
        }
        Target::Issue(n) => {
            let fetch = || {
                child("gh")
                    .args([os(b"issue"), os(b"view"), os(n), os(b"--json"), os(b"body"), os(b"--jq"), os(b".body")])
                    .stdin(Stdio::inherit())
                    .stderr(Stdio::inherit())
                    .output()
                    .ok()
                    .filter(|o| o.status.success())
                    .map(|o| o.stdout)
            };
            match fetch().or_else(fetch) {
                Some(b) => b,
                None => {
                    say(&cat(&[b"fetching issue #", n, " failed twice (the tracker's error is above) — a stop, never a missing line".as_bytes()]));
                    return 4;
                }
            }
        }
    };

    // The checker, asked BEFORE anything is lifted: one that cannot answer
    // `fields` cannot check either, and its 2 there is no refusal.
    if !std::fs::metadata(path(&vocab)).is_ok_and(|m| m.is_file()) {
        say(&cat(&[b"the checker ", &vocab, " is gone from this project — no stamp read, nothing unchecked printed".as_bytes()]));
        return 3;
    }
    let fields = match child("sh").arg(os(&vocab)).arg("fields").stderr(Stdio::null()).output() {
        Ok(o) if o.status.success() => o.stdout,
        _ => {
            say(&cat(&[b"the checker ", &vocab, " cannot run here (its policy file missing or malformed?) — no stamp read, nothing unchecked printed".as_bytes()]));
            return 3;
        }
    };

    // Lift. A NUL is a line break: inside a value it splits it.
    let lifted = lift(&body, with_label);
    if lifted.is_empty() {
        let label = if with_label { "Label:, " } else { "" };
        say(&cat(&[&subj, format!(" carries no Tier:, Confidence:, {label}Domain:, Targets:, Class:, Covers:, Risk:, Risk-confidence:, Test-tier: or Accept-test: line — no stamp read, not a refusal").as_bytes()]));
        return 3;
    }

    // The bound, per key whatever its spelling, counted before any per-line work.
    let (ff, lf) = (scratch.0.join("fields"), scratch.0.join("lifted"));
    if std::fs::write(&ff, &fields).is_err() || std::fs::write(&lf, joined(&lifted)).is_err() {
        say("no scratch directory — nothing read".as_bytes());
        return if with_label { 3 } else { 4 };
    }
    let over = child("awk")
        .arg("-v")
        .arg(format!("max={STAMP_PER_KEY}"))
        .arg(BOUND_AWK)
        .arg(OsString::from_vec(cat(&[b"bounds=", ff.as_os_str().as_bytes()])))
        .arg(&ff)
        .arg(&lf)
        .stdin(Stdio::null())
        .stderr(Stdio::inherit())
        .output()
        .map(|o| o.stdout)
        .unwrap_or_default();
    let over = chomp(over);
    if !over.is_empty() {
        say(&cat(&[&subj, ": too many stamp lines — ".as_bytes(), &over, "; nothing checked, nothing printed — a stop".as_bytes()]));
        return 5;
    }

    // A line whose field the policy does not declare is never checked, never printed.
    let mut lines: Vec<Vec<u8>> = Vec::new();
    let (mut dropped, mut has_covers) = (false, false);
    for line in &lifted {
        let key = key_of(line);
        if key == b"covers" {
            lines.push(line.clone());
            has_covers = true;
        } else if declared(&fields, &key) {
            lines.push(line.clone());
        } else {
            say(&cat(&[&subj, b": the ", &key, " line names a field this project's policy does not declare — not checked, not printed".as_bytes()]));
            dropped = true;
        }
    }

    // Covers: lines against the requirement grammar, one value however many say it.
    let mut cov_bad = false;
    let mut cov_seen: Option<Vec<u8>> = None;
    if has_covers {
        let grammar = cat(&[&root, b"/scripts/requirement.lib.sh"]);
        if !req::can(&grammar, req::R_OK) {
            say(&cat(&[&subj, b" carries a Covers: line and the requirement grammar ", &grammar, " is gone — no stamp read, nothing unchecked printed".as_bytes()]));
            return 3;
        }
        if req::library_defines(&grammar, &["req_covers_ids"]).is_err() {
            say(&cat(&[&subj, b" carries a Covers: line and the requirement grammar ", &grammar, " defines no req_covers_ids — no stamp read, nothing unchecked printed".as_bytes()]));
            return 3;
        }
        for line in lines.iter().filter(|l| key_of(l) == b"covers") {
            let v = value_of(line);
            if covers_ids(v).is_none() {
                cov_bad = true;
                continue;
            }
            if cov_seen.as_deref().is_some_and(|s| s != v) {
                cov_bad = true;
            }
            cov_seen = Some(v.to_vec());
        }
    }
    // Accept-test: lines name ids on the ticket's own Covers: line (acceptance/R6).
    let on_covers = |line: &[u8]| {
        !cov_bad
            && cov_seen.as_deref().filter(|s| !s.is_empty()).and_then(covers_ids).is_some_and(|ids| ids.iter().any(|i| i == accept_id(line)))
    };
    let acc_bad = lines.iter().filter(|l| key_of(l) == b"accept-test").any(|l| !on_covers(l));

    let mut rc = if lines.is_empty() { 0 } else { check(&vocab, &joined(&lines)) };
    if rc == 0 && (cov_bad || acc_bad) {
        rc = 2;
    }
    match rc {
        0 => {
            if dropped && !lines.iter().any(|l| is_tier_line(l)) {
                say(&cat(&[&subj, b": no Tier: line was checked \xe2\x80\x94 no stamp read"]));
                return 3;
            }
            return req::emit(&joined(&lines), 0);
        }
        2 => {}
        n => {
            say(&cat(&[b"the checker ", &vocab, format!(" cannot run the check (exit {n}) — no stamp read, nothing unchecked printed").as_bytes()]));
            return 3;
        }
    }

    // Refused: name the field of each line refused on its own, or say the
    // lines are refused together.
    let mut named = false;
    for line in &lines {
        let key = key_of(line);
        if key == b"covers" {
            if covers_ids(value_of(line)).is_some() {
                continue;
            }
            say(&cat(&[&subj, ": the covers line is refused — it is neither a comma-separated list of requirement ids nor none (prefactor|open-issue|release); the value is not printed: it is the ticket's text".as_bytes()]));
            named = true;
            continue;
        }
        if check(&vocab, &cat(&[line, b"\n"])) == 0 {
            if key == b"accept-test" && !on_covers(line) {
                say(&cat(&[&subj, ": the accept-test line is refused — its requirement id is not on the ticket's Covers: line; the value is not printed: it is the ticket's text".as_bytes()]));
                named = true;
            }
            continue;
        }
        let vocab_words = vocabulary_said(&fields, &key);
        say(&cat(&[&subj, b": the ", &key, " line is refused — its value is not in the ".as_bytes(), &key, b" vocabulary (", &vocab_words, "); the value is not printed: it is the ticket's text".as_bytes()]));
        named = true;
    }
    if !named {
        say(&cat(&[&subj, ": the stamp lines are refused together — a field given two values, or a rule across fields; read them in the ticket".as_bytes()]));
    }
    2
}

/// The body's stamp lines, and nothing else of it: carriage returns dropped,
/// a NUL a line break (inside a value it splits it). Only these lines ever
/// reach the checker — never the body.
pub fn lift(body: &[u8], with_label: bool) -> Vec<Vec<u8>> {
    let clean: Vec<u8> = body.iter().filter(|&&c| c != b'\r').map(|&c| if c == 0 { b'\n' } else { c }).collect();
    req::lines(&clean).into_iter().filter(|l| is_stamp_line(l, with_label)).map(<[u8]>::to_vec).collect()
}

/// `^[[:space:]]*tier[[:space:]]*:`, case folded.
fn is_tier_line(line: &[u8]) -> bool {
    let lower = line.to_ascii_lowercase();
    let s = &lower[lower.iter().position(|&c| !is_space(c)).unwrap_or(lower.len())..];
    s.strip_prefix(b"tier").is_some_and(|r| r.iter().find(|&&c| !is_space(c)) == Some(&b':'))
}
