//! `ruling` — the ruling recorder (PRD-18, T-120): a `keep` or `change`
//! ruling on one outward item of a pull request's Axis-2 confirm-list,
//! recorded as a `ruling` event, and the listing of the outward items not yet
//! ruled `keep` at the head. The port of `scripts/ruling.sh`, whose file is
//! now its forward; its header is the interface, kept there.
//!
//! `ruling <PR> <A2-n> keep|change [--head <commit>]`, `<PR> --unruled
//! [--head <commit>]`, `<PR> --defaults --base <ref> [--head <commit>]`.
//! Exit 0 recorded, held, listed or an unconfigured trace; 1 the trace refused
//! the event; 2 a caller error or nothing to rule on; 4 the forge named no
//! head. The trace is read and written through `scripts/trace.sh` beside the
//! forward, the base's risk policy through `scripts/policy.sh read` and
//! `policy-values`' parser — read, never run.

use crate::policy;
use crate::sibling::{self, committed_at, envelope, field, git, is_iso, lines, say_out, sh};
use std::ffi::OsString;
use std::os::unix::ffi::OsStringExt;

/// The agent-harness markers: `.githooks/pre-commit`'s agent_markers, word
/// for word, held equal by tests/ruling.test.sh.
pub const AGENT_MARKERS: &str =
    "CLAUDECODE CLAUDE_CODE_SESSION_ID TRACE_SESSION GEMINI_CLI CODEX_SANDBOX CODEX_SANDBOX_NETWORK_DISABLED CODEX_THREAD_ID";

const USAGE: &str = "usage: sh scripts/ruling.sh <PR> <A2-n> keep|change [--head <commit>] | <PR> --unruled [--head <commit>] | <PR> --defaults --base <ref> [--head <commit>]";

/// A stop: the stderr line and the exit status.
struct Stop(String, u8);

fn die(why: impl Into<String>) -> Stop {
    Stop(why.into(), 2)
}

fn say(why: &str) {
    eprintln!("ruling: {why}");
}

enum Mode {
    Rule { item: Vec<u8>, outcome: Vec<u8> },
    Unruled,
    Defaults,
}

/// `agentic-sdlc ruling …`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    match record(&args) {
        Ok(()) => 0,
        Err(Stop(why, code)) => {
            if !why.is_empty() {
                say(&why);
            }
            code
        }
    }
}

fn digits(v: &[u8]) -> bool {
    !v.is_empty() && v.iter().all(u8::is_ascii_digit)
}

fn s(v: &[u8]) -> String {
    String::from_utf8_lossy(v).into_owned()
}

fn record(args: &[Vec<u8>]) -> Result<(), Stop> {
    if args.len() < 2 {
        return Err(die(USAGE));
    }
    let pr = &args[0];
    let rest = &args[1..];
    for a in rest {
        if a == b"--by" || a.starts_with(b"--by=") || a.starts_with(b"by=") || a.starts_with(b"data.by=") {
            return Err(die("who rules is read from the environment, never an argument — nothing recorded"));
        }
    }
    if !digits(pr) || pr[0] == b'0' || pr.len() > 9 {
        return Err(die(format!("the PR is its number, digits: {USAGE}")));
    }
    let pr = s(pr);
    let mut mode: Option<Mode> = None;
    let (mut head_arg, mut base_arg) = (Vec::new(), Vec::new());
    let mut i = 0;
    while i < rest.len() {
        let a = rest[i].as_slice();
        let more = rest.len() - i >= 2;
        match a {
            b"--unruled" | b"--defaults" => {
                if mode.is_some() {
                    return Err(die(USAGE));
                }
                mode = Some(if a == b"--unruled" { Mode::Unruled } else { Mode::Defaults });
                i += 1;
            }
            b"--head" | b"--base" => {
                if !more {
                    return Err(die(USAGE));
                }
                if a == b"--head" { head_arg.clone_from(&rest[i + 1]) } else { base_arg.clone_from(&rest[i + 1]) }
                i += 2;
            }
            _ if a.starts_with(b"A2-") => {
                if mode.is_some() {
                    return Err(die(USAGE));
                }
                if !digits(&a[3..]) || a.len() > 11 {
                    return Err(die(format!("an item is A2-<n>: {USAGE}")));
                }
                if !more {
                    return Err(die(USAGE));
                }
                let o = &rest[i + 1];
                if o != b"keep" && o != b"change" {
                    return Err(die(format!("a ruling is keep or change: {USAGE}")));
                }
                mode = Some(Mode::Rule { item: a.to_vec(), outcome: o.clone() });
                i += 2;
            }
            _ => return Err(die(USAGE)),
        }
    }
    let Some(mode) = mode else { return Err(die(USAGE)) };
    if matches!(mode, Mode::Defaults) {
        if base_arg.is_empty() {
            return Err(die(format!("--defaults reads the ruling defaults at a base: {USAGE}")));
        }
    } else if !base_arg.is_empty() {
        return Err(die(format!("--base goes with --defaults only: {USAGE}")));
    }

    if sh("trace.sh", &[b"dir"], &[], None).text().is_empty() {
        say("the trace is unconfigured — nothing recorded");
        return Ok(());
    }

    let (head, head_at) = head_of(&pr, &head_arg)?;
    let state = State::read(&pr, &head, &head_at)?;
    match mode {
        Mode::Unruled => {
            for line in state.unruled_lines(&pr, &self_name()) {
                say_out(&line);
            }
            Ok(())
        }
        Mode::Defaults => defaults(&pr, &head, &base_arg, &state),
        Mode::Rule { item, outcome } => rule(&pr, &head, &item, &outcome, &state),
    }
}

/// The name `--unruled`'s commands give the recorder: scripts/ruling.sh, or
/// the wrapper RULING_SELF names when it is `scripts/<name>.sh`.
fn self_name() -> String {
    let v = std::env::var_os("RULING_SELF").map(OsString::into_vec).unwrap_or_default();
    if let Some(name) = v.strip_prefix(b"scripts/") {
        let ok = v.ends_with(b".sh")
            && v.len() >= b"scripts/.sh".len()
            && name.first() != Some(&b'.')
            && name.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'.' || c == b'-');
        if ok {
            return s(&v);
        }
    }
    "scripts/ruling.sh".into()
}

/// The head to rule at and its committed date: the clone's commit `--head`
/// names, or the forge's head of the PR.
fn head_of(pr: &str, head_arg: &[u8]) -> Result<(Vec<u8>, Vec<u8>), Stop> {
    let (head, head_at) = if head_arg.is_empty() {
        let jq = ".headRefOid as $h\n\t\t| {oid: $h, committedDate: ((.commits // []) | map(select(.oid == $h)) | last | .committedDate // \"\")}\n\t\t| to_entries[] | \"\\(.key)=\\(.value | tostring | gsub(\"[\\r\\n]\"; \" \"))\"";
        let mut c = std::process::Command::new("gh");
        c.args(["pr", "view", pr, "--json", "headRefOid,commits", "--jq", jq])
            .env("LC_ALL", "C")
            .env_remove("AGENTIC_SDLC_SCRIPT")
            .stdin(std::process::Stdio::null())
            .stderr(std::process::Stdio::null());
        let f = match c.output() {
            Ok(o) if o.status.success() => o.stdout,
            _ => Vec::new(),
        };
        let pick = |key: &[u8]| -> Vec<u8> {
            lines(&f).into_iter().find_map(|l| l.strip_prefix(key)).map(<[u8]>::to_vec).unwrap_or_default()
        };
        (pick(b"oid="), pick(b"committedDate="))
    } else {
        let mut spec = head_arg.to_vec();
        spec.extend_from_slice(b"^{commit}");
        let r = git(&[b"rev-parse", b"--verify", b"--quiet", &spec]);
        if !r.ok() {
            return Err(die("--head names no commit here"));
        }
        let head = r.text();
        let at = committed_at(&head);
        (head, at)
    };
    if !(head.len() == 40 && head.iter().all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(c))) {
        return Err(Stop(format!("the forge named no head commit for PR #{pr} — nothing recorded"), 4));
    }
    if !is_iso(&head_at) {
        return Err(Stop(format!("the head commit of PR #{pr} carries no committed date — nothing recorded"), 4));
    }
    Ok((head, head_at))
}

/// The PR's events of one kind, subject matched on the envelope; a trace it
/// cannot read is a stop.
fn show(pr: &str, kind: &str) -> Result<Vec<Vec<u8>>, Stop> {
    let subject = format!("pr:#{pr}");
    let r = sh("trace.sh", &[b"show", subject.as_bytes(), b"--kind", kind.as_bytes()], &[], None);
    if !r.ok() {
        return Err(die("the trace could not be read — nothing recorded"));
    }
    let want = format!("\"subject\":\"pr:#{pr}\"");
    Ok(lines(&r.out)
        .into_iter()
        .filter(|l| sibling::find(envelope(l).0, want.as_bytes()).is_some())
        .map(<[u8]>::to_vec)
        .collect())
}

/// `<word>` when the vocabulary's surface field holds it, `other` otherwise.
pub fn surface_of(word: &[u8]) -> Vec<u8> {
    if word.is_empty() || !word.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-') {
        return b"other".to_vec();
    }
    if sibling::tool("vocab.sh").is_file() {
        let mut line = b"Surface: ".to_vec();
        line.extend_from_slice(word);
        if !sh("vocab.sh", &[&line], &[], None).ok() {
            return b"other".to_vec();
        }
    }
    word.to_vec()
}

/// What the trace says at the head: the outward items of the latest Axis-2
/// verdict, `(item, surface)` in confirm-list order, and the rulings at the
/// head, `(item, by, outcome)` oldest first.
pub struct State {
    items: Vec<(Vec<u8>, Vec<u8>)>,
    rulings: Vec<Vec<Vec<u8>>>,
}

impl State {
    fn read(pr: &str, head: &[u8], head_at: &[u8]) -> Result<State, Stop> {
        let (mut t, mut l): (Vec<u8>, Vec<u8>) = (Vec::new(), Vec::new());
        for line in show(pr, "review.verdict")? {
            let (e, m) = envelope(&line);
            if sibling::find(m, b"\"axis\":\"2\"").is_some() {
                t = field(e, "ts").unwrap_or_default().to_vec();
                l = field(m, "outward_items").unwrap_or_default().to_vec();
            }
        }
        if t.is_empty() {
            return Err(die(format!("PR #{pr} has no Axis-2 verdict in the trace — nothing recorded")));
        }
        if !is_iso(&t) || t.as_slice() < head_at {
            return Err(die(format!(
                "PR #{pr}'s latest Axis-2 verdict predates its head {} — review the head first; nothing recorded",
                s(head)
            )));
        }
        let mut items = Vec::new();
        if !l.is_empty() {
            for e in l.split(|&c| c == b',') {
                let (i, rest) = match e.iter().position(|&c| c == b':') {
                    Some(p) => (&e[..p], &e[p + 1..]),
                    None => (e, e),
                };
                if i.len() > 3 && i.starts_with(b"A2-") && digits(&i[3..]) {
                    items.push((i.to_vec(), surface_of(rest)));
                }
            }
        }
        let mut want = b"\"head\":\"".to_vec();
        want.extend_from_slice(head);
        want.push(b'"');
        let rulings = show(pr, "ruling")?
            .iter()
            .filter(|l| sibling::find(l, &want).is_some())
            .map(|l| {
                let v = |k| field(l, k).unwrap_or_default().to_vec();
                // awk printed the three and split them again on blanks.
                let joined = [v("item"), v("by"), v("outcome")].join(&b' ');
                joined.split(|c| c.is_ascii_whitespace()).filter(|w| !w.is_empty()).map(<[u8]>::to_vec).collect()
            })
            .collect();
        Ok(State { items, rulings })
    }

    fn col(r: &[Vec<u8>], n: usize) -> &[u8] {
        r.get(n).map_or(b"", Vec::as_slice)
    }

    /// The maker of the latest operator or default ruling of the item at the
    /// head when it reads keep.
    fn ruled_by(&self, item: &[u8]) -> Option<Vec<u8>> {
        let mut last: Option<(&[u8], &[u8])> = None;
        for r in &self.rulings {
            let by = Self::col(r, 1);
            if Self::col(r, 0) == item && (by == b"operator" || by == b"default") {
                last = Some((by, Self::col(r, 2)));
            }
        }
        last.filter(|(_, o)| *o == b"keep").map(|(b, _)| b.to_vec())
    }

    fn holds(&self, item: &[u8], by: &[u8], outcome: Option<&[u8]>) -> bool {
        self.rulings
            .iter()
            .any(|r| Self::col(r, 0) == item && Self::col(r, 1) == by && outcome.is_none_or(|o| Self::col(r, 2) == o))
    }

    /// `--unruled`'s lines, per outward item in confirm-list order.
    pub fn unruled_lines(&self, pr: &str, me: &str) -> Vec<Vec<u8>> {
        let mut out = Vec::new();
        for (i, sfc) in &self.items {
            let (i, sfc) = (s(i), s(sfc));
            match self.ruled_by(i.as_bytes()) {
                Some(b) => out.push(format!("ruled: {i} {sfc} {}", s(&b)).into_bytes()),
                None => {
                    out.push(format!("unruled: {i} {sfc}").into_bytes());
                    out.push(format!("keep: sh {me} {pr} {i} keep").into_bytes());
                    out.push(format!("change: sh {me} {pr} {i} change").into_bytes());
                }
            }
        }
        out
    }
}

/// The `ruled:` lines `--unruled` would print at the head, for the risk rule;
/// `None` when the recorder would refuse or fail.
pub fn ruled_count(pr: &str, head: &[u8]) -> Option<usize> {
    if sh("trace.sh", &[b"dir"], &[], None).text().is_empty() {
        return Some(0);
    }
    let (head, head_at) = head_of(pr, head).ok()?;
    let state = State::read(pr, &head, &head_at).ok()?;
    Some(state.items.iter().filter(|(i, _)| state.ruled_by(i).is_some()).count())
}

fn emit(pr: &str, item: &[u8], surface: &[u8], head: &[u8], by: &[u8], outcome: &[u8]) -> bool {
    let kv = |k: &str, v: &[u8]| {
        let mut a = k.as_bytes().to_vec();
        a.extend_from_slice(v);
        a
    };
    let subject = format!("subject=pr:#{pr}");
    sh(
        "trace.sh",
        &[
            b"emit",
            b"kind=ruling",
            subject.as_bytes(),
            &kv("outcome=", outcome),
            &kv("data.item=", item),
            &kv("data.surface=", surface),
            &kv("data.head=", head),
            &kv("data.by=", by),
        ],
        &[("TRACE_QUIET", "1".as_ref())],
        None,
    )
    .ok()
}

fn rule(pr: &str, head: &[u8], item: &[u8], outcome: &[u8], state: &State) -> Result<(), Stop> {
    let Some((_, surface)) = state.items.iter().find(|(i, _)| i == item) else {
        return Err(die(format!(
            "{} is not among the outward items of PR #{pr}'s latest Axis-2 verdict — nothing recorded",
            s(item)
        )));
    };
    let session = AGENT_MARKERS.split(' ').any(|m| std::env::var_os(m).is_some_and(|v| !v.is_empty()));
    let by: &[u8] = if session { b"session" } else { b"operator" };
    let line = format!("ruling: {} pr:#{pr} {} {} {} {}", s(outcome), s(item), s(surface), s(head), s(by));
    if state.holds(item, by, Some(outcome)) {
        say("that ruling is already in the trace — nothing recorded");
        say_out(line.as_bytes());
        return Ok(());
    }
    if !emit(pr, item, surface, head, by, outcome) {
        return Err(Stop("the trace refused the ruling — nothing recorded".into(), 1));
    }
    say_out(line.as_bytes());
    Ok(())
}

/// The base's `RISK_RULING_DEFAULTS` entries, split on blanks as sh's
/// unquoted expansion splits them; none when the copy cannot be parsed.
fn default_entries(copy: &[u8]) -> Vec<Vec<u8>> {
    let Ok(text) = std::fs::read(std::ffi::OsStr::new(&s(copy))) else { return Vec::new() };
    let Ok(values) = policy::parse(&text) else { return Vec::new() };
    values
        .get("RISK_RULING_DEFAULTS")
        .map(|v| v.split(|&c| c == b' ' || c == b'\t' || c == b'\n').filter(|w| !w.is_empty()).map(<[u8]>::to_vec).collect())
        .unwrap_or_default()
}

fn defaults(pr: &str, head: &[u8], base_arg: &[u8], state: &State) -> Result<(), Stop> {
    let mut spec = head.to_vec();
    spec.extend_from_slice(b"^{commit}");
    if !git(&[b"cat-file", b"-e", &spec]).ok() {
        return Err(die(format!("the head {} is not in this clone — fetch it; nothing recorded", s(head))));
    }
    let r = sh("policy.sh", &[b"read", b"scripts/risk.config.sh", b"--base", base_arg], &[], None);
    let copy = r.text();
    if !r.ok() || !std::path::Path::new(&s(&copy)).is_file() {
        let fc = lines(&copy).into_iter().find(|l| fail_closed_line(l)).map(s);
        say(&format!(
            "{} — no ruling default recorded",
            fc.unwrap_or_else(|| "fail-closed unreadable scripts/risk.config.sh".into())
        ));
        return Ok(());
    }
    let entries = default_entries(&copy);
    let mut bspec = base_arg.to_vec();
    bspec.extend_from_slice(b"^{commit}");
    let b = git(&[b"rev-parse", b"--verify", b"--quiet", &bspec]);
    if !b.ok() {
        return Err(die("the base names no commit here"));
    }
    let mb = git(&[b"merge-base", &b.text(), head]);
    if !mb.ok() {
        return Err(die("the base and the head share no history — nothing recorded"));
    }
    let paths = sibling::changed_paths(&mb.text(), head);
    let listing = paths_listing(&paths);
    let a = sh("lens-slice.sh", &[b"--areas"], &[], Some(&listing));
    if !a.ok() {
        return Err(die("the lens-slice policy cannot be read — nothing recorded"));
    }
    let (roster, hits) = sibling::areas(&a.out);
    let mut touched: Vec<Vec<u8>> = hits.iter().map(|(a, _)| a.clone()).collect();
    touched.sort();
    touched.dedup();
    if paths.iter().any(|p| !hits.iter().any(|(_, hp)| hp == p)) {
        touched.push(b"none".to_vec());
    }
    let mut good: Vec<Vec<u8>> = Vec::new();
    for e in &entries {
        let why = entry_fault(e, &roster);
        match why {
            Some(why) => {
                let shown = if e.len() > 80
                    || !e.iter().all(|&c| c.is_ascii_alphanumeric() || b":._-".contains(&c))
                {
                    "an entry".to_string()
                } else {
                    s(e)
                };
                say(&format!("ruling default {shown} not applied — {why}"));
            }
            None => good.push(e.clone()),
        }
    }
    if touched.is_empty() {
        return Ok(());
    }
    for (item, sfc) in &state.items {
        if sfc == b"other" {
            continue;
        }
        let mut ents = Vec::new();
        for area in &touched {
            let mut want = area.clone();
            want.push(b':');
            want.extend_from_slice(sfc);
            if !good.contains(&want) {
                ents.clear();
                break;
            }
            ents.push(b' ');
            ents.extend_from_slice(&want);
        }
        if ents.is_empty() {
            continue;
        }
        if state.holds(item, b"operator", None) {
            say(&format!("{} is ruled by the operator at the head — no default recorded over it", s(item)));
            continue;
        }
        if !state.holds(item, b"default", Some(b"keep")) && !emit(pr, item, sfc, head, b"default", b"keep") {
            return Err(Stop(format!("the trace refused the default ruling of {} — nothing recorded", s(item)), 1));
        }
        say_out(format!("ruling: keep pr:#{pr} {} {} {} default{}", s(item), s(sfc), s(head), s(&ents)).as_bytes());
    }
    Ok(())
}

/// `fail-closed <reason> <path>`, the policy reader's closed line.
fn fail_closed_line(l: &[u8]) -> bool {
    let w: Vec<&[u8]> = l.split(|&c| c == b' ').collect();
    w.len() == 3
        && w[0] == b"fail-closed"
        && !w[1].is_empty()
        && w[1].iter().all(|&c| c.is_ascii_lowercase() || c == b'-')
        && !w[2].is_empty()
        && w[2].iter().all(|&c| c.is_ascii_alphanumeric() || b"/._-".contains(&c))
}

/// Why a ruling default cannot be applied; `None` when it can.
fn entry_fault(e: &[u8], roster: &[Vec<u8>]) -> Option<&'static str> {
    const FORM: &str = "not of the form <review area>:<surface>";
    let colons = e.iter().filter(|&&c| c == b':').count();
    if !e.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b':' || c == b'-')
        || colons != 1
        || e.first() == Some(&b':')
        || e.last() == Some(&b':')
    {
        return Some(FORM);
    }
    let p = e.iter().position(|&c| c == b':').unwrap_or(0);
    if !roster.iter().any(|r| r.as_slice() == &e[..p]) {
        return Some("its area is not a review area of the lens-slice policy");
    }
    if surface_of(&e[p + 1..]) == b"other" {
        return Some("its surface is not in the vocabulary, or is other");
    }
    None
}

/// Paths one a line, for the lens slicer's stdin.
pub fn paths_listing(paths: &[Vec<u8>]) -> Vec<u8> {
    let mut v = Vec::new();
    for p in paths {
        v.extend_from_slice(p);
        v.push(b'\n');
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_entry_is_one_area_and_one_surface() {
        let roster = vec![b"security".to_vec()];
        assert_eq!(entry_fault(b"BAD!entry", &roster), Some("not of the form <review area>:<surface>"));
        assert_eq!(entry_fault(b"a:b:c", &roster), Some("not of the form <review area>:<surface>"));
        assert_eq!(entry_fault(b":flag", &roster), Some("not of the form <review area>:<surface>"));
        assert_eq!(entry_fault(b"nosuch:flag", &roster), Some("its area is not a review area of the lens-slice policy"));
    }

    #[test]
    fn the_closed_line_is_three_words() {
        assert!(fail_closed_line(b"fail-closed unreadable scripts/risk.config.sh"));
        assert!(!fail_closed_line(b"fail-closed unreadable scripts/risk config.sh"));
        assert!(!fail_closed_line(b"fail-closed Bad scripts/x"));
    }
}
