//! `subagent-stop`: one subagent finished, and what it spent. The subject is
//! the agent and its own transcript is the one read, never its session's. The
//! file's header holds the rules: the wait for a final message, the phantom
//! stop that writes nothing and is counted, and a later stop that counts only
//! what an earlier one did not.

use super::handed::{prompt_of, Served};
use super::session::add_phantom;
use super::usage::Anchors;
use super::wait::{ended_by, tail_facts, until_ended};
use super::{expand, fields, id_ok, whole_number, Fields, Hook};
use crate::guards::say;
use crate::requirement::{cat, path, readable_file};

const KIND: &str = "agent.stop";

/// The SubagentStop hook.
pub fn stop(mut hook: Hook) {
    let Some(dir) = hook.dir(false) else { return };
    let sid = hook.field("session_id");
    let agent = hook.field("agent_id");
    let transcript = expand(hook.field("agent_transcript_path"));
    let cwd = expand(hook.field("cwd"));
    let prompt = prompt_of(&transcript);
    // The run its spawn handed it, else the one open in the checkout its
    // session's cwd names, or this process's own when it names none.
    let handed = hook.run_handed(&prompt);
    if !handed {
        hook.run_open_in(&cwd, &sid);
    }
    let served = hook.served(&prompt).unwrap_or_else(Served::unattributed);
    let mut shared = attribution(&served, handed, &agent, &sid);
    for (key, value) in [("data.agent_type", hook.field("agent_type")), ("data.transcript", transcript.clone()), ("data.cwd", cwd)] {
        if !value.is_empty() {
            shared.extend(fields(&[(key, &value)]));
        }
    }
    let bound = match whole_number(&hook.setting("TRACE_AGENT_WAIT_MS")) {
        Ok(n) => n.filter(|&n| n > 0),
        Err(bad) => {
            say(&[
                b"x trace: TRACE_AGENT_WAIT_MS='",
                &bad,
                "' is not a number of milliseconds — give a whole number from 1 to 99999 with no leading zero, or leave it empty for no wait. The subagent-stop hook did not wait.".as_bytes(),
            ]);
            shared.extend(fields(&[("data.wait_refused", &bad)]));
            None
        }
    };
    record(&hook, &dir, &sid, &agent, &transcript, bound, shared);
}

/// What the stop's events say of the spawn: its subject, what it served, its
/// session and its ticket. With no run handed, no run ties the stop to the
/// ticket, so the ticket is recorded as a key too (#847).
fn attribution(served: &Served, handed: bool, agent: &[u8], sid: &[u8]) -> Fields {
    let mut out = Fields::new();
    let mut add = |key: &str, value: &[u8]| {
        if !value.is_empty() {
            out.extend(fields(&[(key, value)]));
        }
    };
    if id_ok(agent) {
        add("subject", &cat(&[b"agent:", agent]));
    }
    add("tier", &served.tier);
    add("domain", &served.domain);
    add("skill", &served.skill);
    let mut related: Vec<Vec<u8>> = Vec::new();
    if id_ok(sid) {
        related.push(cat(&[b"session:", sid]));
        add("session", sid);
    }
    if !served.ticket.is_empty() {
        related.push(cat(&[b"ticket:", &served.ticket]));
        if !handed {
            add("data.ticket", &served.ticket);
        }
    }
    add("related", &related.join(&b' '));
    out
}

/// The stop's event, or its phantom's count.
fn record(hook: &Hook, dir: &[u8], sid: &[u8], agent: &[u8], transcript: &[u8], bound: Option<i64>, mut shared: Fields) {
    let kind = ("kind", KIND.as_bytes());
    if transcript.is_empty() {
        return hook.emit(&[kind, ("reason", b"the payload named no subagent transcript, so no tokens were read")], &shared);
    }
    if std::fs::symlink_metadata(path(transcript)).is_err() {
        return add_phantom(dir, sid);
    }
    if !readable_file(transcript) {
        let why = cat(&[b"the subagent transcript exists but cannot be read as a file, so no tokens were read: ", transcript]);
        return hook.emit(&[kind, ("outcome", b"fail"), ("reason", &why)], &shared);
    }
    let waited = bound.map(|ms| (ms, until_ended(transcript, ms)));
    if let Some((ms, (false, waited))) = waited {
        let facts = tail_facts(transcript);
        shared.extend(fields(&facts.iter().map(|(k, v)| (*k, &v[..])).collect::<Vec<_>>()));
        let why = format!("the subagent transcript did not end on a final message within the {ms} ms bound, so no tokens were read — a partial sum would be an undercount");
        return hook.emit(&[kind, ("outcome", b"fail"), ("data.waited_ms", waited.to_string().as_bytes()), ("reason", why.as_bytes())], &shared);
    }
    if let Some(by) = ended_by(transcript) {
        shared.extend(fields(&[("data.final", by.as_bytes())]));
    }
    if let Some((_, (_, waited))) = waited {
        shared.extend(fields(&[("data.waited_ms", waited.to_string().as_bytes())]));
    }
    // Every stop of one agent reads the same file, so each counts past the
    // agent's own earlier events (#565).
    let anchors = if id_ok(agent) { hook.anchors(&cat(&[b"agent:", agent]), KIND) } else { Anchors::default() };
    hook.tokens(transcript, KIND, false, &anchors, &shared);
}
