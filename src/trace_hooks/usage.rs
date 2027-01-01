//! What a transcript spent, as trace events (#251): one event per model with
//! its four token counts, and at least one event whatever happens. The counts
//! are the Node extractor's, `transcript-usage.mjs`, whose header says how a
//! message is counted once, and where a rollup is judged.
//!
//! Every shape that could not be read is one event with `outcome=fail`, the
//! reason, and no counts: a partial sum would read as success.

use super::{fields, id_ok, or, reader, why_of, Fields, Hook};
use crate::requirement::{cat, is_blank, is_file, lines};
use crate::sibling::{envelope, field, s};
use crate::stamp::on_path;

const EXTRACTOR: &str = "transcript-usage";
/// The extractor's own status: the rows are good, the rollup was refused.
const ROLLUP_REFUSED: i32 = 3;

const NO_NODE: &str = "node is not on PATH, so the transcript could not be read for token counts — put its directory on the path through a personal, uncommitted .claude/settings.local.json env entry (see adapters/claude-code/README.md: When node is managed per user)";

/// How far earlier reads of one subject already went, from the trace's own
/// events of it.
#[derive(Default)]
pub struct Anchors {
    /// The subject's events, as the trace prints them: the extractor takes
    /// each model's own anchor from them (#408).
    recorded: Vec<u8>,
    /// The last message any of them counted: an empty read is then nothing
    /// new, rather than nothing to read.
    after: Vec<u8>,
}

impl Hook {
    pub fn anchors(&self, subject: &[u8], kind: &str) -> Anchors {
        let recorded = self.trace(&[b"show", subject, b"--kind", kind.as_bytes()], false).text();
        let last = lines(&recorded).into_iter().rev().find_map(|l| field(envelope(l).1, "last_msg"));
        let after = last.filter(|id| id_ok(id)).unwrap_or_default().to_vec();
        Anchors { recorded, after }
    }

    /// A session's `session.usage` events for what its transcript holds beyond
    /// the trace's last read of it, `shared` on each.
    pub fn session_usage(&self, session: &[u8], transcript: &[u8], shared: &Fields) {
        let kind = "session.usage";
        let anchors = if id_ok(session) { self.anchors(&cat(&[b"session:", session]), kind) } else { Anchors::default() };
        if is_file(transcript) {
            return self.tokens(transcript, kind, true, &anchors, shared);
        }
        let why = cat(&["the transcript the payload named cannot be read: ".as_bytes(), or(transcript, "none named")]);
        self.emit(&[("kind", kind.as_bytes()), ("outcome", b"fail"), ("reason", &why)], shared);
    }

    /// One event of `kind` per model in the transcript, past `anchors`; with
    /// `rollup`, the compaction gap beside them (#407).
    pub fn tokens(&self, transcript: &[u8], kind: &str, rollup: bool, anchors: &Anchors, shared: &Fields) {
        let kind = ("kind", kind.as_bytes());
        let fail = |why: &[u8]| self.emit(&[kind, ("outcome", b"fail"), ("reason", why)], shared);
        if on_path("node").is_none() {
            return fail(NO_NODE.as_bytes());
        }
        let flags: &[&[u8]] = if rollup { &[b"--rollup", b"--resume"] } else { &[b"--resume"] };
        let recorded = cat(&[&anchors.recorded, b"\n"]);
        let read = reader(self, "transcript-usage.mjs", &[flags, &[transcript]].concat(), &recorded);
        let why = why_of(&read.err, EXTRACTOR);
        if !read.ok() && read.code != Some(ROLLUP_REFUSED) {
            return fail(or(&why, "the transcript usage extractor failed and said nothing"));
        }
        if !read.ok() {
            let why = or(&why, "the rollup was refused and the extractor said nothing");
            self.emit(&[kind, ("outcome", b"fail"), ("data.via", b"rollup"), ("reason", why)], shared);
        }
        let rows: Vec<Vec<&[u8]>> = lines(&read.out).into_iter().map(|l| l.split(|&c| is_blank(c)).filter(|w| !w.is_empty()).collect()).collect();
        // One word: the read stopped short of a last line still being written.
        let partial = rows.iter().any(|r| r[..] == [&b"partial"[..]]);
        let partial: &[(&str, &[u8])] = if partial { &[("data.partial", b"yes")] } else { &[] };
        let (gaps, counted): (Vec<_>, Vec<_>) = rows.iter().filter(|r| r.len() > 6).partition(|r| r[5] == b"rollup");
        for r in gaps {
            let why = format!("the agent harness rollup counts these tokens and no assistant line carries them (data.reason {})", s(r[6]));
            let gap = [kind, ("data.via", r[5]), ("data.reason", r[6])];
            self.emit(&[&gap[..1], &counts(r), &gap[1..], &snapshots(r), &[("reason", why.as_bytes())]].concat(), shared);
        }
        if counted.is_empty() && !anchors.after.is_empty() {
            let why = format!("nothing new in the transcript since {}, which an earlier usage event counted", s(&anchors.after));
            let none = [kind, ("data.last_msg", &anchors.after), ("data.msgs", b"0")];
            return self.emit(&[&none[..], partial, &[("reason", why.as_bytes())]].concat(), shared);
        }
        if counted.is_empty() {
            return fail("the transcript carries no assistant message with a usage block — nothing to read yet".as_bytes());
        }
        for r in counted {
            let read_to = [("data.msgs", r[5]), ("data.last_msg", r[6])];
            self.emit(&[&[kind][..], &counts(r), &read_to, &snapshots(r), partial].concat(), shared);
        }
    }
}

/// A row's model and its four counts.
fn counts<'a>(r: &[&'a [u8]]) -> [(&'static str, &'a [u8]); 5] {
    [("model", r[0]), ("tok_in", r[1]), ("tok_out", r[2]), ("tok_cache_w", r[3]), ("tok_cache_r", r[4])]
}

/// How many of a row's messages were written mid-stream (#608), when any.
fn snapshots<'a>(r: &[&'a [u8]]) -> Vec<(&'static str, &'a [u8])> {
    r.get(7).map(|n| ("data.out_snapshot", *n)).into_iter().collect()
}

/// A subject's fields, with the session beside it.
pub fn of_session(session: &[u8]) -> Fields {
    if !id_ok(session) {
        return Fields::new();
    }
    fields(&[("subject", &cat(&[b"session:", session])), ("session", session)])
}
