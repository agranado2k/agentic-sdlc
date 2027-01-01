//! `risk` — the risk rule (PRD-18, T-120): a pull request's effective risk,
//! judged from the planner's `Risk:` stamp and the earned records of the
//! review areas its diff touches, printed as closed tokens and recorded once
//! as a `risk.judge` event. The port of `scripts/risk.sh`, whose file is now
//! its forward; its header is the rule, kept there.
//!
//! `risk <base> <head> --pr <N> [--ticket <N>|T-<n>] [--ticket-file <path>]`.
//! Exit 0 whatever risk it prints; 2 a caller error, or a value the
//! vocabulary checker refused. Every unknown fails closed to `high`. The
//! stamp, the review areas, the thresholds, the trace and the vocabulary are
//! read through the sh tools beside the forward; the kill switch from the
//! base's copy of the risk policy, read by `policy-values`' parser, never run.

use crate::policy;
use crate::ruling;
use crate::requirement::{is_space, trim_with};
use crate::sibling::{self, commit, committed_at, digits, envelope, field, git, lines, s, say_out, sh};
use std::ffi::{OsStr, OsString};
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::os::unix::fs::DirBuilderExt;
use std::path::PathBuf;

const USAGE: &str =
    "usage: sh scripts/risk.sh <base> <head> --pr <N> [--ticket <N>|T-<n>] [--ticket-file <path>]";

fn say(why: &str) {
    eprintln!("risk: {why}");
}

fn die(why: &str) -> u8 {
    say(why);
    2
}

/// A scratch directory, removed when dropped.
struct Scratch(PathBuf);

impl Scratch {
    fn new() -> Option<Scratch> {
        let nanos = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).ok()?.subsec_nanos();
        let p = std::env::temp_dir().join(format!("risk.{}{nanos:x}", std::process::id()));
        std::fs::DirBuilder::new().mode(0o700).create(&p).ok()?;
        Some(Scratch(p))
    }
}

impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// The scratch directory and the stand-in in it, for the signal handler.
static SCRATCH_PATHS: std::sync::OnceLock<[std::ffi::CString; 2]> = std::sync::OnceLock::new();

extern "C" {
    fn raise(sig: std::ffi::c_int) -> std::ffi::c_int;
    fn rmdir(path: *const std::ffi::c_char) -> std::ffi::c_int;
}

/// HUP, INT or TERM: the scratch goes, as risk.sh's trap took it, then the
/// signal ends the run. Only async-signal-safe calls.
extern "C" fn on_signal(sig: std::ffi::c_int) {
    // SAFETY: the paths are NUL-terminated and live for the program's life;
    // unlink, rmdir, signal and raise are async-signal-safe, and SIG_DFL
    // then raise ends the process by the signal itself.
    unsafe {
        if let Some([dir, gh]) = SCRATCH_PATHS.get() {
            crate::requirement::unlink(gh.as_ptr());
            rmdir(dir.as_ptr());
        }
        crate::requirement::signal(sig, crate::requirement::SIG_DFL);
        raise(sig);
    }
}

impl Scratch {
    /// Remove the directory on HUP, INT or TERM as well as on drop.
    fn on_signals(&self) {
        let c = |p: &std::path::Path| std::ffi::CString::new(p.as_os_str().as_bytes()).ok();
        if let (Some(dir), Some(gh)) = (c(&self.0), c(&self.0.join("gh"))) {
            if SCRATCH_PATHS.set([dir, gh]).is_ok() {
                crate::requirement::on_terminating_signals(on_signal);
            }
        }
    }
}

/// `agentic-sdlc risk …`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    // The siblings run beside the forward, never from the current directory:
    // a pull request's own scripts/ would choose what its judge reads.
    if let Err(code) = crate::requirement::forward_dir("risk") {
        return code;
    }
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    if args.len() < 2 {
        return die(USAGE);
    }
    let (base_ref, head_ref) = (&args[0], &args[1]);
    let (mut pr, mut ticket, mut ticket_file) = (Vec::new(), Vec::new(), Vec::new());
    let mut i = 2;
    while i < args.len() {
        let slot = match args[i].as_slice() {
            b"--pr" => &mut pr,
            b"--ticket" => &mut ticket,
            b"--ticket-file" => &mut ticket_file,
            _ => return die(USAGE),
        };
        if args.len() - i < 2 {
            return die(USAGE);
        }
        slot.clone_from(&args[i + 1]);
        i += 2;
    }
    if !digits(&pr) || pr[0] == b'0' {
        return die(&format!("--pr takes a pull request's number, digits: {USAGE}"));
    }
    let ticket_ok = ticket.is_empty()
        || match ticket.strip_prefix(b"T-") {
            Some(n) if n.first().is_some_and(u8::is_ascii_digit) => digits(n),
            _ => digits(&ticket) && ticket[0] != b'0',
        };
    if !ticket_ok {
        return die("--ticket takes an issue number or a factory ticket id");
    }
    if !ticket_file.is_empty() && !std::path::Path::new(OsStr::from_bytes(&ticket_file)).is_file() {
        return die("--ticket-file is not a file");
    }
    let Some(base) = commit(base_ref) else { return die("the base names no commit here") };
    let Some(head) = commit(head_ref) else { return die("the head names no commit here") };
    let mb = git(&[b"merge-base", &base, &head]);
    if !mb.ok() {
        return die("the base and the head share no history");
    }
    let Some(tmp) = Scratch::new() else { return die("no scratch directory") };
    tmp.on_signals();
    let pr = s(&pr);

    let planner = planner_risk(&tmp, &ticket, &ticket_file);

    // The review areas the diff touches, in the roster's order.
    let paths = sibling::changed_paths(&mb.text(), &head);
    let a = sh("lens-slice.sh", &[b"--areas"], &[], Some(&sibling::paths_listing(&paths)));
    if !a.ok() {
        return die("the lens-slice policy cannot be read");
    }
    let (roster, hits) = sibling::areas(&a.out);
    let touched: Vec<&Vec<u8>> = roster.iter().filter(|r| hits.iter().any(|(h, _)| h == *r)).collect();
    let none = paths.iter().any(|p| !hits.iter().any(|(_, hp)| hp == p));

    // The earned records.
    let mut closed = false;
    let (mut miss, mut floor) = (None, None);
    let thr = sh("policy.sh", &[b"thresholds", b"--base", &base], &[], None);
    if thr.ok() {
        for l in lines(&thr.out) {
            if let Some(v) = l.strip_prefix(b"miss-rate-below ").filter(|v| digits(v)) {
                miss.get_or_insert(num(v));
            }
            if let Some(v) = l.strip_prefix(b"precision-floor ").filter(|v| digits(v)) {
                floor.get_or_insert(num(v));
            }
        }
    }
    if miss.is_none() || floor.is_none() {
        say("the risk policy's thresholds cannot be read at the base — every area is unlearned");
        closed = true;
    }
    let mut record = true;
    let mut settled = Vec::new();
    if sh("trace.sh", &[b"dir"], &[], None).text().is_empty() {
        say("the trace is unconfigured — every area is unlearned, nothing recorded");
        closed = true;
        record = false;
    } else {
        let r = sh("trace.sh", &[b"record", b"--settled"], &[], None);
        match r.code {
            Some(0) => settled = r.out,
            Some(3) => {
                say("the trace's SCHEMA is not one this reader can judge — every area is unlearned, nothing recorded");
                closed = true;
                record = false;
            }
            c => {
                say(&format!("the record reader exited {} — every area is unlearned", c.unwrap_or(1)));
                closed = true;
            }
        }
    }
    let mut verdicts: Vec<(Vec<u8>, bool)> = touched
        .iter()
        .map(|t| {
            let earned = !closed && earned(&settled, t, miss.unwrap_or(0.0), floor.unwrap_or(0.0));
            ((*t).clone(), earned)
        })
        .collect();
    if none {
        verdicts.push((b"none".to_vec(), false));
    }
    let unlearned = verdicts.iter().filter(|(_, e)| !e).map(|(a, _)| s(a)).collect::<Vec<_>>().join(" ");

    // The review at the head, and the outward items ruled keep there.
    let outward = if record { outward_at(&pr, &head) } else { None };
    let mut ruled = 0usize;
    let counted = outward.as_ref().and_then(|o| o.as_ref()).filter(|o| o.as_slice() != b"0");
    if counted.is_some() && sibling::tool("ruling.sh").is_file() && pr.len() <= 9 {
        ruled = ruling::ruled_count(&pr, &head).unwrap_or(0);
    }

    // The kill switch: the base's value, then the trip marker.
    let mut switch = "tripped";
    match switch_at(&base).as_deref() {
        Some(b"on") => switch = "on",
        Some(b"tripped") => {}
        _ => say("the kill switch's value cannot be read at the base — the switch reads tripped"),
    }
    let gd = git(&[b"rev-parse", b"--git-common-dir"]);
    let marker = gd.ok().then(|| PathBuf::from(OsStr::from_bytes(&gd.text())).join("risk-switch-tripped"));
    if marker.is_none_or(|m| std::fs::symlink_metadata(m).is_ok()) {
        switch = "tripped";
    }

    // The verdict: outward, then unlearned, then unclear.
    let mut rule = String::from("low");
    if !matches!(outward, Some(Some(_))) {
        rule = "high unclear".into();
    }
    if !unlearned.is_empty() {
        rule = "high unlearned".into();
    }
    if let Some(o) = counted {
        if (ruled as f64) < num(o) {
            rule = "high outward".into();
        }
    }
    if switch != "on" && rule == "low" {
        rule = "high unlearned".into();
    }
    let level = |r: &str| r.split(' ').next().unwrap_or_default().to_string();
    let (plevel, rlevel) = (level(&planner), level(&rule));
    let effective = if rlevel == "high" {
        rule.clone()
    } else if plevel == "high" {
        planner.clone()
    } else {
        "low".into()
    };
    let outcome = if plevel == rlevel { "agreed" } else { "disagreed" };
    for v in [&effective, &planner, &rule] {
        if !risk_checked(v) {
            return die("the vocabulary checker refused a risk value — nothing printed");
        }
    }
    say_out(format!("effective: {effective}\nplanner: {planner}\nrule: {rule}").as_bytes());
    for (a, e) in &verdicts {
        say_out(format!("area: {} {}", s(a), if *e { "earned" } else { "unlearned" }).as_bytes());
    }
    say_out(format!("switch: {switch}").as_bytes());

    if !record {
        return 0;
    }
    let subject = format!("pr:#{pr}");
    let judged = sh("trace.sh", &[b"show", subject.as_bytes(), b"--kind", b"risk.judge"], &[], None);
    let head_s = s(&head);
    let marks = [
        format!("\"head\":\"{head_s}\""),
        format!("\"planner\":\"{planner}\""),
        format!("\"rule\":\"{rule}\""),
        format!("\"effective\":\"{effective}\""),
        format!("\"switch\":\"{switch}\""),
    ];
    if lines(&judged.out).iter().any(|l| marks.iter().all(|m| sibling::find(l, m.as_bytes()).is_some())) {
        return 0;
    }
    let mut ev: Vec<String> = vec!["emit".into(), "kind=risk.judge".into(), format!("subject={subject}")];
    if !ticket.is_empty() {
        let t = s(&ticket);
        ev.push(if t.starts_with("T-") { format!("related=ticket:{t}") } else { format!("related=ticket:#{t}") });
    }
    ev.extend([
        format!("outcome={outcome}"),
        format!("data.head={head_s}"),
        format!("data.planner={planner}"),
        format!("data.rule={rule}"),
        format!("data.effective={effective}"),
    ]);
    if !unlearned.is_empty() {
        ev.push(format!("data.unlearned={unlearned}"));
    }
    ev.push(format!("data.switch={switch}"));
    let ev: Vec<&[u8]> = ev.iter().map(|a| a.as_bytes()).collect();
    if !sh("trace.sh", &ev, &[("TRACE_QUIET", "1".as_ref())], None).ok() {
        say("the trace refused the risk.judge event — the verdict above stands, unrecorded");
    }
    0
}

/// awk's reading of a field as a number: its leading digits.
pub fn num(v: &[u8]) -> f64 {
    let d: String = v.iter().take_while(|c| c.is_ascii_digit()).map(|&c| c as char).collect();
    d.parse().unwrap_or(0.0)
}

/// Whether the settled record earns the area: 20 settled landings, a miss
/// rate below `miss`, a precision at or above `floor`, no missed mistake
/// inside the fix window. The last line naming the area decides.
fn earned(record: &[u8], area: &[u8], miss: f64, floor: f64) -> bool {
    let mut ok = None;
    for l in lines(record) {
        let f: Vec<&[u8]> = l.split(|c| *c == b' ' || *c == b'\t').filter(|w| !w.is_empty()).collect();
        if f.len() == 11
            && f[1] == b"landings"
            && f[3] == b"missed"
            && f[5] == b"held"
            && f[7] == b"judged"
            && f[9] == b"window-missed"
            && f[0] == area
        {
            let n = |i: usize| if digits(f[i]) { num(f[i]) } else { f64::NAN };
            ok = Some(
                n(2) == 20.0
                    && n(4) * 100.0 < miss * n(2)
                    && n(8) > 0.0
                    && n(6) * 100.0 >= floor * n(8)
                    && n(10) == 0.0,
            );
        }
    }
    ok.unwrap_or(false)
}

/// The planner's risk: the ticket's one `Risk:` line, read through the stamp
/// reader, when it is of the risk grammar; `high unclear` otherwise.
fn planner_risk(tmp: &Scratch, ticket: &[u8], ticket_file: &[u8]) -> String {
    const UNCLEAR: &str = "high unclear";
    if ticket.is_empty() && ticket_file.is_empty() {
        return UNCLEAR.into();
    }
    let r = if !ticket_file.is_empty() && !ticket.starts_with(b"T-") {
        // The body is read THROUGH the stamp reader: a stand-in tracker hands
        // it the file as the issue's body, so its lift, bound and checker apply.
        let gh = tmp.0.join("gh");
        if std::fs::write(&gh, "#!/bin/sh\nexec cat \"$RISK_TICKET_FILE\"\n").is_err() {
            return UNCLEAR.into();
        }
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&gh, std::fs::Permissions::from_mode(0o755));
        let mut path = tmp.0.clone().into_os_string();
        path.push(":");
        path.push(std::env::var_os("PATH").unwrap_or_default());
        let n: &[u8] = if ticket.is_empty() { b"1" } else { ticket };
        sh("stamp.sh", &[n], &[("PATH", &path), ("RISK_TICKET_FILE", OsStr::from_bytes(ticket_file))], None)
    } else {
        sh("stamp.sh", &[ticket], &[], None)
    };
    if !r.ok() {
        return UNCLEAR.into();
    }
    risk_of(&r.out).unwrap_or_else(|| UNCLEAR.into())
}

/// The value of the first `Risk:` line, blanks squeezed, when it is `low` or
/// `high <reason>`.
fn risk_of(stamp: &[u8]) -> Option<String> {
    let first = lines(stamp).into_iter().find_map(|l| {
        let l = trim_with(l, is_space);
        if l.len() < 4 || !l[..4].eq_ignore_ascii_case(b"risk") {
            return None;
        }
        let l = &l[4..];
        let l = trim_with(l, is_space);
        let l = l.strip_prefix(b":")?;
        Some(trim_with(l, is_space))
    })?;
    let mut v: Vec<u8> = Vec::new();
    for &c in first {
        let c = if c == b'\t' { b' ' } else { c };
        if !(c == b' ' && v.last() == Some(&b' ')) {
            v.push(c);
        }
    }
    let ok = v == b"low"
        || v.strip_prefix(b"high ").is_some_and(|r| !r.is_empty() && r.iter().all(|&c| c.is_ascii_lowercase() || c == b'-'));
    ok.then(|| s(&v))
}

/// The latest Axis-2 `review.verdict` on the PR stamped at or after the
/// head's committer date: `Some(Some(count))` for its outward count in
/// digits, `Some(None)` for one with no count, `None` for no such verdict.
fn outward_at(pr: &str, head: &[u8]) -> Option<Option<Vec<u8>>> {
    let at = committed_at(head);
    let subject = format!("pr:#{pr}");
    let want = format!("\"subject\":\"pr:#{pr}\"");
    let r = sh("trace.sh", &[b"show", subject.as_bytes(), b"--kind", b"review.verdict"], &[], None);
    let mut o = None;
    for l in lines(&r.out) {
        let (e, m) = envelope(l);
        let fresh = !at.is_empty()
            && sibling::find(e, want.as_bytes()).is_some()
            && field(e, "ts").is_some_and(|ts| ts >= at.as_slice())
            && sibling::find(m, b"\"axis\":\"2\"").is_some();
        if fresh {
            o = Some(field(m, "outward").filter(|v| digits(v)).map(<[u8]>::to_vec));
        }
    }
    o
}

/// The kill switch's value in the base's copy of the risk policy, read by
/// the policy parser; `None` when the copy cannot be had or read.
fn switch_at(base: &[u8]) -> Option<Vec<u8>> {
    let r = sh("policy.sh", &[b"read", b"scripts/risk.config.sh", b"--base", base], &[], None);
    if !r.ok() {
        return None;
    }
    let text = std::fs::read(OsStr::from_bytes(&r.text())).ok()?;
    let values = policy::parse(&text).ok()?;
    let mut v = values.get("RISK_KILL_SWITCH")?.to_vec();
    while v.last() == Some(&b'\n') {
        v.pop();
    }
    Some(v)
}

/// The one value, of the risk grammar's shape, checked as the risk rule.
fn risk_checked(v: &str) -> bool {
    (v == "low" || v.starts_with("high "))
        && sh("vocab.sh", &[b"check", b"--writer", b"risk-rule", format!("Risk: {v}").as_bytes()], &[], None).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_scratch_directory_is_the_callers_alone() {
        use std::os::unix::fs::PermissionsExt;
        let tmp = Scratch::new().unwrap();
        let mode = std::fs::metadata(&tmp.0).unwrap().permissions().mode();
        assert_eq!(mode & 0o777, 0o700);
    }

    #[test]
    fn the_planners_risk_is_the_first_risk_line_squeezed() {
        assert_eq!(risk_of(b"Tier: x\n  risk :\thigh \t shared-layer \r\n").as_deref(), Some("high shared-layer"));
        assert_eq!(risk_of(b"Risk: low\nRisk: high outward\n").as_deref(), Some("low"));
        assert_eq!(risk_of(b"Risk: maybe\n"), None);
        assert_eq!(risk_of(b"Risk-confidence: low\n"), None);
    }

    #[test]
    fn an_area_is_earned_on_twenty_clean_settled_landings() {
        let rec = b"security landings 20 missed 0 held 40 judged 40 window-missed 0\n\
                    pattern landings 19 missed 0 held 38 judged 38 window-missed 0\n";
        assert!(earned(rec, b"security", 5.0, 80.0));
        assert!(!earned(rec, b"pattern", 5.0, 80.0));
        assert!(!earned(rec, b"reuse-dry", 5.0, 80.0));
    }
}
