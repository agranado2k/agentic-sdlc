//! An outward action's **idempotency key** (PRD-21, T-142; `reliability/R1`):
//! the run id and the step, `<run>:<step>`, the one spelling every tool that
//! acts on a forge gives it — so a retry of the action finds what an earlier
//! attempt of the same run left, whatever the caller was told.

use crate::requirement::{cat, env_nonempty};
use crate::sibling;
use crate::trace::table;
use std::ffi::OsStr;

/// The outcome of an action whose lookup the forge did not answer, so nobody
/// can tell whether it was already taken (`reliability/R4`).
pub const UNKNOWN_OUTCOME: &str = "unknown-outcome";

/// The jq filter that keeps only what someone who may write to the repository
/// posted: a posted key is public, so a stranger could write it too (ADR-0063
/// clause 6).
pub const BY_A_WRITER: &[u8] = br#"select(.author_association | IN("OWNER","MEMBER","COLLABORATOR"))"#;

/// The run this action belongs to: `TRACE_RUN`'s when it is set, else the one
/// open on the caller's stack, read through the trace beside the forward with
/// `env` set for it. None when there is no run, or the word is no run id: the
/// key is written into a body on a forge, so nothing else ever reaches it.
pub fn run(env: &[(&str, &OsStr)]) -> Option<Vec<u8>> {
    let named = env_nonempty("TRACE_RUN").unwrap_or_else(|| {
        let current = sibling::sh("trace.sh", &[b"current"], env, None).text();
        current.split(|&c| c == b' ').next().unwrap_or_default().to_vec()
    });
    is_run(&named).then_some(named)
}

fn is_run(v: &[u8]) -> bool {
    std::str::from_utf8(v).is_ok_and(|v| crate::ere::matches(v, table("TRACE_RUN_ID_ERE")))
}

/// `<run>:<step>`.
pub fn key(run: &[u8], step: &str) -> Vec<u8> {
    cat(&[run, b":", step.as_bytes()])
}

/// The hidden marker that opens a pull request's body under a key. A skill
/// writes it there, so its spelling is /implement's text too.
pub fn marker(key: &[u8]) -> Vec<u8> {
    cat(&[b"<!-- idempotency: key=", key, b" -->"])
}

/// Whether a line is a key's marker and nothing else: a reader of a landing's
/// title passes over it, since a keyed merge's body opens with one (ADR-0068).
pub fn is_marker(line: &str) -> bool {
    line.strip_prefix("<!-- idempotency: key=").and_then(|l| l.strip_suffix(" -->")).is_some_and(|key| !key.contains(' '))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_key_is_the_run_and_the_step_and_only_a_run_id_makes_one() {
        let run = b"20261201T000000Z-4242-0a1b2c3d";
        assert_eq!(key(run, "review-post"), b"20261201T000000Z-4242-0a1b2c3d:review-post");
        assert_eq!(marker(b"r:pr-open"), b"<!-- idempotency: key=r:pr-open -->");
        assert!(is_marker("<!-- idempotency: key=r:merge -->"));
        for title in ["fix: x", "fix: x <!-- idempotency: key=r:merge -->", "<!-- idempotency: key=r:merge --> fix: x"] {
            assert!(!is_marker(title), "{title}");
        }
        assert!(is_run(run));
        for bad in [&b""[..], b"--> x", b"20261201T000000Z-4242-0a1b2c3d -->", b"20261201T000000Z-4242-0a1b2c3d\n", b"\xff"] {
            assert!(!is_run(bad));
        }
    }
}
