//! Waiting for a subagent's final message (#308). SubagentStop can run before
//! the transcript holds its last line, and a read then is a confident
//! undercount; so the stop waits, polling, for as long as TRACE_AGENT_WAIT_MS
//! says and past it by at most one poll.
//!
//! The clock and the nap are `date` and `sleep` on PATH, as the sh hook ran
//! them: a `date` with no sub-second field and a `sleep` that refuses a
//! fraction are hosts this rule has an answer for, and the seams its suite
//! drives those hosts through.

use super::{id_ok, keyed};
use crate::requirement::{is_blank, lines, os, path};
use crate::sibling::{command, digits, run as ran};

/// A poll's nap, in milliseconds, and the nap of a `sleep` with no fractions.
const NAP: i64 = 50;
const WHOLE: i64 = 1000;
/// A last line's kind is a word of the agent harness, never a payload.
const KIND_MAX: usize = 60;

/// How a transcript ended: `message`, its last user-or-assistant line an
/// assistant line whose stop_reason is set and is not tool_use, or `tool`, a
/// user line the agent harness marks as ending the turn (#565). None while
/// more is to come, or for the prompt that resumed the agent.
pub fn ended_by(transcript: &[u8]) -> Option<&'static str> {
    let text = std::fs::read(path(transcript)).ok()?;
    let says = |l: &[u8], key: &str, value: &[u8]| keyed(l, key).any(|v| v.starts_with(value));
    let (user, assistant) = (&b"\"user\""[..], &b"\"assistant\""[..]);
    let last = lines(&text).into_iter().rev().find(|l| says(l, "type", user) || says(l, "type", assistant))?;
    if says(last, "type", user) {
        return says(last, "toolEndsTurn", b"true").then_some("tool");
    }
    (says(last, "stop_reason", b"\"") && !says(last, "stop_reason", b"\"tool_use\"")).then_some("message")
}

/// A `date` answer of digits alone.
fn date(args: &[&[u8]]) -> Option<i64> {
    let mut c = command("date");
    c.args(args.iter().map(|a| os(a)));
    let asked = ran(c, None);
    let said = asked.text();
    (asked.ok() && digits(&said)).then(|| crate::budget::number(&said)).flatten()
}

/// The clock in milliseconds, or a file's last change; none where `date` has
/// no sub-second field.
fn millis(file: Option<&[u8]>) -> Option<i64> {
    let nanos = match file {
        Some(f) => date(&[b"-r", f, b"+%s%N"]),
        None => date(&[b"+%s%N"]),
    };
    nanos.map(|n| n / 1_000_000).filter(|&ms| ms > 0)
}

fn sleep(seconds: &str) -> bool {
    let mut c = command("sleep");
    c.arg(seconds);
    ran(c, None).ok()
}

/// Poll until the transcript ends or `bound` milliseconds pass: whether it
/// ended, and the milliseconds waited. Wall time where the clock allows it,
/// and never less than the naps taken, so a clock that steps back cannot
/// stretch the wait. A whole-second nap is taken only while the naps already
/// taken leave a whole second of the bound.
pub fn until_ended(transcript: &[u8], bound: i64) -> (bool, i64) {
    let mut start = millis(None);
    let (mut waited, mut napped, mut step) = (0, 0, NAP);
    loop {
        if ended_by(transcript).is_some() {
            return (true, waited);
        }
        if let Some(t0) = start {
            match millis(None) {
                Some(now) => waited = now - t0,
                // A clock that stops answering hands over to the naps.
                None => start = None,
            }
        }
        waited = waited.max(napped);
        let left = bound - waited;
        if left <= 0 {
            return (false, waited);
        }
        let mut nap = left.min(step);
        if step == WHOLE || !sleep(&format!("0.{nap:03}")) {
            step = WHOLE;
            if bound - napped < WHOLE {
                return (false, waited);
            }
            sleep("1");
            nap = WHOLE;
        }
        napped += nap;
        if start.is_none() {
            waited = napped;
        }
    }
}

/// What a wait that ran out can still say of the transcript (#387): its last
/// line's top-level `type`, how old that line is in milliseconds, and how
/// many lines it holds. What cannot be read is left out, never guessed.
pub fn tail_facts(transcript: &[u8]) -> Vec<(&'static str, Vec<u8>)> {
    let mut facts = Vec::new();
    let text = std::fs::read(path(transcript)).ok();
    if let Some(text) = &text {
        let held: Vec<&[u8]> = lines(text).into_iter().filter(|l| !l.iter().all(|&c| is_blank(c))).collect();
        let kind = held.last().and_then(|l| top_level_type(l)).filter(|k| k.len() <= KIND_MAX && id_ok(k));
        facts.extend(kind.map(|k| ("data.last_kind", k.to_vec())));
        facts.extend(age(transcript).map(|a| ("data.last_age_ms", a.to_string().into_bytes())));
        facts.push(("data.lines", held.len().to_string().into_bytes()));
    }
    facts
}

/// The age of a file's last change, in milliseconds, or in whole seconds
/// where the clock stops there.
fn age(file: &[u8]) -> Option<i64> {
    let fine = millis(None).zip(millis(Some(file)));
    let (now, changed) = match fine {
        Some(pair) => pair,
        None => (date(&[b"+%s"])? * WHOLE, date(&[b"-r", file, b"+%s"])? * WHOLE),
    };
    Some((now - changed).max(0))
}

/// The string value of a line's `type` key at depth one. A line nests objects
/// with a `type` of their own on either side of it, and may be cut short, so
/// its characters are walked once, by string and by depth.
fn top_level_type(line: &[u8]) -> Option<&[u8]> {
    let (mut depth, mut key, mut wanted, mut i) = (0, &b""[..], false, 0);
    while i < line.len() {
        match line[i] {
            b'"' => {
                let start = i + 1;
                i = start;
                while i < line.len() && line[i] != b'"' {
                    i += if line[i] == b'\\' { 2 } else { 1 };
                }
                let text = line.get(start..i).filter(|_| i < line.len())?;
                if depth == 1 && wanted {
                    return Some(text);
                }
                if depth == 1 {
                    key = text;
                }
            }
            b'{' | b'[' => (depth, wanted, key) = (depth + 1, false, b""),
            b'}' | b']' => depth -= 1,
            b':' if depth == 1 => (wanted, key) = (key == b"type", b""),
            b',' if depth == 1 => (wanted, key) = (false, b""),
            _ => {}
        }
        i += 1;
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_top_level_type_is_no_nested_one() {
        let line = br#"{"message":{"type":"message","content":[{"type":"text","text":"a { \"type\":\"fake\""}]},"note":"\"type\":\"decoy\"","type":"assistant","r":{"type":"text"}}"#;
        assert_eq!(top_level_type(line), Some(&b"assistant"[..]));
        assert_eq!(top_level_type(br#"{"message":{"type":"assistant"}}"#), None);
        assert_eq!(top_level_type(br#"{"type":"assis"#), None);
        assert_eq!(top_level_type(br#"{"type":1,"a":"b"}"#), None);
        assert_eq!(top_level_type(b"[\"type\"]}}{"), None);
        assert_eq!(top_level_type(b"\"a\\"), None);
    }
}
