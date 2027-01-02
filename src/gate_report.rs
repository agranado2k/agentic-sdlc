//! `agentic-sdlc gate report <gate>` and `gate rule <event> right|wrong`
//! (PRD-19 R18 to R20, the kit's ADR-0058): the evidence the operator
//! promotes a gate to `enforce` on.
//!
//! `report` lists each `gate.observe` of the gate since its mode last changed
//! in the gates policy at the base, one line each — the event, its subject,
//! reason, date, latest ruling and who made it, or `unruled` — then one
//! verdict line: `ready: enforce` when there is a case and the operator ruled
//! every one `right`, else `not-ready: <n> wrong` or `not-ready: <n> unruled`,
//! a `right` of anyone else's counted as unruled. It changes no policy.
//! Exit 0 with a verdict, 1 with none, said on stderr, when the policy or the
//! trace cannot be read; 2 a caller error.
//!
//! `rule` records one `gate.ruling` on `gate:<gate>` naming the event and who
//! ruled, `session` or `operator` as the ruling recorder decides it, and
//! nothing when the event's latest ruling already says so. Exit 0 ruled, 1 not
//! recorded, 2 a caller error or an event that is no `gate.observe`.
//!
//! WHEN THE MODE CHANGED is read from the base's own line of commits, its
//! first parents, so a change dates from the merge that brought it to the
//! base. A commit whose policy cannot be read is no change, and a shallow
//! clone that does not reach the change lists every case: an unknown lists
//! more cases, never fewer.

use std::path::Path;

use crate::gate::{self, Call, Mode};
use crate::json::Value;
use crate::ruling::{OPERATOR, SESSION};
use crate::{ruling, trace};

const REPORT_USAGE: &str = "usage: agentic-sdlc gate report <gate>";
const RULE_USAGE: &str = "usage: agentic-sdlc gate rule <event> right|wrong";

/// `gate report <gate>` — the exit status.
pub fn report(args: &[String]) -> u8 {
    let [gate] = args else {
        eprintln!("{REPORT_USAGE}");
        return 2;
    };
    if !gate::shape_ok("gate", gate) {
        eprintln!("gate: the gate '{gate}' is not {}", gate::shape_of("gate.block", "gate"));
        return 2;
    }
    match report_of(gate) {
        Ok(text) => {
            println!("{text}");
            0
        }
        Err(why) => {
            eprintln!("gate: no report on {gate}: {why}");
            1
        }
    }
}

fn report_of(gate: &str) -> Result<String, String> {
    let top = trace::toplevel().ok_or("not inside a git repository")?;
    let call = call(gate);
    let base = gate::base_of(&top, &call)?;
    let mode = gate::mode_at(&top, &base, gate)?;
    let since = mode_changed(&top, &base, gate, &mode);
    if since.is_none() {
        eprintln!("gate: this clone's history does not reach {gate}'s last mode change, so every case is listed");
    }
    Ok(render(&events(&top, &call)?, gate, since.as_deref()))
}

/// `gate rule <event> right|wrong` — the exit status.
pub fn rule(args: &[String]) -> u8 {
    let (event, outcome) = match args {
        [e, o] if o == "right" || o == "wrong" => (e, o),
        _ => {
            eprintln!("{RULE_USAGE}");
            return 2;
        }
    };
    let Some(top) = trace::toplevel() else {
        eprintln!("gate: no ruling: not inside a git repository");
        return 1;
    };
    let read = || events(&top, &call(""));
    let held = match read() {
        Ok(held) => held,
        Err(why) => {
            eprintln!("gate: no ruling: {why}");
            return 1;
        }
    };
    let Some(gate) = held.iter().find(|e| is(e, "gate.observe") && text(e, "id") == event).map(|e| data(e, "gate")) else {
        eprintln!("gate: the trace holds no gate.observe '{event}' to rule on");
        return 2;
    };
    let by = ruling::ruler();
    if latest(&held, event).is_some_and(|r| r.says(outcome, by)) {
        return 0;
    }
    gate::emit(
        Some(&top),
        &[
            "kind=gate.ruling".into(),
            format!("subject=gate:{gate}"),
            format!("outcome={outcome}"),
            format!("data.event={event}"),
            format!("data.by={by}"),
        ],
    );
    // The trace script writes where the checkout's own policy points, which
    // may not be the trace the base names: the ruling counts once it is read
    // back from that one.
    if read().is_ok_and(|now| latest(&now, event).is_some_and(|r| r.says(outcome, by))) {
        return 0;
    }
    eprintln!("gate: the ruling on {event} was not recorded in the trace the report reads");
    1
}

/// A call that names the gate alone, at the default base.
fn call(gate: &str) -> Call {
    Call { gate: gate.into(), subject: String::new(), branch: String::new(), cause: String::new(), base: None }
}

/// The trace's gate events, in the order written. An event line that cannot
/// be read is an error: a lost case would read as a readier gate.
fn events(top: &Path, call: &Call) -> Result<Vec<Value>, String> {
    let dir = gate::trace_dir(top, call).ok_or("the trace is unconfigured, or its policy cannot be read at the base")?;
    let lines = gate::trace_lines(&dir).map_err(|e| format!("cannot read the trace at {}: {e}", dir.display()))?;
    gate::gate_events(&lines).collect::<Option<_>>().ok_or_else(|| format!("the trace at {} holds a gate event that is not JSON", dir.display()))
}

/// When the gate took the mode it has at the base, as the trace spells a
/// time: the newest commit on the base's first parents that changed it, or
/// the one that brought the policy in. None when this clone cannot say.
fn mode_changed(top: &Path, base: &str, gate: &str, mode: &Mode) -> Option<String> {
    let top_arg = top.to_string_lossy();
    let git = |args: &[&str]| trace::git(&[&["-C", &*top_arg], args].concat());
    let log = git(&["rev-list", "--first-parent", "--timestamp", base, "--", gate::POLICY])?;
    let commits: Vec<(&str, &str)> = log.lines().filter_map(|l| l.split_once(' ')).collect();
    let mut took = None;
    for (at, commit) in &commits {
        match gate::mode_at(top, commit, gate) {
            Err(_) => continue,
            Ok(m) if m == *mode => took = Some(*at),
            Ok(_) => return spelled(took?),
        }
    }
    let (first, commit) = commits.last()?;
    let joined = git(&["rev-parse", "--verify", "--quiet", &format!("{commit}^")]).is_some()
        || git(&["rev-parse", "--is-shallow-repository"]).as_deref() == Some("false");
    joined.then(|| spelled(first))?
}

fn spelled(secs: &str) -> Option<String> {
    Some(trace::stamp(secs.parse().ok()?, true))
}

/// The report's text: a line per case, then the verdict line.
fn render(events: &[Value], gate: &str, since: Option<&str>) -> String {
    let mut out = String::new();
    let (mut cases, mut right, mut wrong) = (0, 0, 0);
    for e in events.iter().filter(|e| is(e, "gate.observe") && data(e, "gate") == gate) {
        let at = text(e, "ts");
        if !at.is_empty() && since.is_some_and(|s| at < s) {
            continue;
        }
        let id = text(e, "id");
        let ruled = latest(events, id);
        cases += 1;
        right += usize::from(ruled == Some(Ruling { outcome: "right", by: OPERATOR }));
        wrong += usize::from(ruled.is_some_and(|r| r.outcome == "wrong"));
        let said = ruled.map_or_else(|| "unruled".into(), |r| format!("{} {}", r.outcome, r.by));
        let date = at.split('T').next().unwrap_or(at);
        out.push_str(&format!("{id} {} {} {date} {said}\n", text(e, "subject"), data(e, "cause")));
    }
    out.push_str(&match (cases, wrong) {
        (_, 1..) => format!("not-ready: {wrong} wrong"),
        (1.., _) if right == cases => "ready: enforce".into(),
        _ => format!("not-ready: {} unruled", cases - right),
    });
    out
}

/// A ruling on one case, and who made it: `unknown` for a ruling written
/// before its event named anyone.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Ruling<'a> {
    outcome: &'a str,
    by: &'a str,
}

impl Ruling<'_> {
    /// Whether `by` ruling `outcome` would only repeat this one. A session
    /// adds nothing to the operator's; the operator's adds to a session's.
    fn says(self, outcome: &str, by: &str) -> bool {
        self.outcome == outcome && (self.by == by || self.by == OPERATOR)
    }
}

/// The event's latest ruling.
fn latest<'a>(events: &'a [Value], event: &str) -> Option<Ruling<'a>> {
    let found = events.iter().rev().find(|e| is(e, "gate.ruling") && data(e, "event") == event)?;
    let by = Some(data(found, "by")).filter(|by| [OPERATOR, SESSION].contains(by)).unwrap_or("unknown");
    Some(Ruling { outcome: text(found, "outcome"), by })
}

fn is(event: &Value, kind: &str) -> bool {
    text(event, "kind") == kind
}

fn text<'a>(event: &'a Value, key: &str) -> &'a str {
    event.get(key).and_then(Value::as_str).unwrap_or("")
}

fn data<'a>(event: &'a Value, key: &str) -> &'a str {
    event.get("data").map_or("", |d| text(d, key))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn events(lines: &[(&str, &str, &str, &str, &str)]) -> Vec<Value> {
        let line = |(id, ts, kind, outcome, data): &(&str, &str, &str, &str, &str)| {
            format!(r#"{{"id":"{id}","ts":"{ts}","kind":"{kind}","subject":"tree:0","outcome":"{outcome}","data":{{{data}}}}}"#)
        };
        let text: Vec<String> = lines.iter().map(line).collect();
        gate::gate_events(&text.join("\n")).collect::<Option<_>>().expect("JSON lines")
    }

    const G: &str = r#""gate":"g","cause":"missing""#;

    #[test]
    fn a_case_at_the_second_of_the_change_is_listed_and_one_before_it_is_not() {
        let e = events(&[
            ("a", "2026-05-01T00:00:00Z", "gate.observe", "observed", G),
            ("b", "2026-04-30T23:59:59Z", "gate.observe", "observed", G),
        ]);
        assert_eq!(render(&e, "g", Some("2026-05-01T00:00:00Z")), "a tree:0 missing 2026-05-01 unruled\nnot-ready: 1 unruled");
        assert!(render(&e, "g", None).ends_with("not-ready: 2 unruled"));
    }

    #[test]
    fn no_case_is_not_ready() {
        assert_eq!(render(&[], "g", None), "not-ready: 0 unruled");
    }

    #[test]
    fn a_wrong_case_outranks_an_unruled_one_and_the_latest_ruling_stands() {
        let ruled = |id, outcome| (id, "2026-05-02T00:00:00Z", "gate.ruling", outcome, r#""event":"a""#);
        let e = events(&[
            ("a", "2026-05-01T00:00:00Z", "gate.observe", "observed", G),
            ("b", "2026-05-01T00:00:00Z", "gate.observe", "observed", G),
            ruled("r1", "right"),
            ruled("r2", "wrong"),
        ]);
        assert_eq!(latest(&e, "a"), Some(Ruling { outcome: "wrong", by: "unknown" }));
        assert_eq!(latest(&e, "b"), None);
        assert!(render(&e, "g", None).ends_with("not-ready: 1 wrong"));
    }
}
