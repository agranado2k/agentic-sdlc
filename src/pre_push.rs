//! `agentic-sdlc pre-push` — the pre-push hook, `.githooks/pre-push`'s
//! forward (PRD-18, T-127). The contract — the trace-run guard, the docs gate
//! and the pairing guard, each with its own loud bypass — is written in that
//! file's header.
//!
//! The gates stay scripts of the repository being pushed, each run from there
//! as the hook always ran it, in the caller's own environment and locale, less
//! the repository git names to a hook (`spawn`): this only resolves the range
//! and says what a refusal means.

use crate::guards::say;
use crate::requirement::{chomp, env_nonempty, is_file, join, lines, os, path};
use crate::sibling::{find, s};
use std::io::Read;
use std::process::{Command, Stdio};

const ZERO: &[u8] = b"0000000000000000000000000000000000000000";

/// A ref line git hands the hook.
struct Ref {
    local: Vec<u8>,
    sha: Vec<u8>,
    remote_sha: Vec<u8>,
}

/// `agentic-sdlc pre-push`, its exit status.
pub fn run() -> u8 {
    let top = crate::spawn::command("git").args(["rev-parse", "--show-toplevel"]).stdin(Stdio::null()).stderr(Stdio::inherit()).output();
    let Some(root) = top.ok().filter(|o| o.status.success()).map(|o| chomp(o.stdout)) else { return 1 };
    let mut input = Vec::new();
    let _ = std::io::stdin().read_to_end(&mut input);
    let refs = outgoing(&input);

    if !bypassed("PUSH_WITHOUT_TRACE", "trace-run guard") && is_file(&join(&root, "scripts/trace.sh")) && !traced(&root, &refs) {
        return 1;
    }
    if !bypassed("PUSH_WITHOUT_DOCS", "docs gate") && !script(&join(&root, "scripts/check.sh")).status().is_ok_and(|s| s.success()) {
        say(&["\nx pre-push: docs gate failed (see above).\n  Fix it, or bypass once with: PUSH_WITHOUT_DOCS=1 git push".as_bytes()]);
        return 1;
    }
    if bypassed("PUSH_WITHOUT_TESTS", "TDD pairing guard") {
        return 0;
    }
    u8::from(!paired(&root, &refs))
}

/// Whether the variable is exactly `1`, said loudly.
fn bypassed(variable: &str, guard: &str) -> bool {
    let set = env_nonempty(variable).is_some_and(|v| v == b"1");
    if set {
        say(&[format!("WARNING  {variable}=1 \u{2014} {guard} BYPASSED for this push.").as_bytes()]);
    }
    set
}

/// The refs that send something: a deletion and a line with no commit left
/// out.
fn outgoing(input: &[u8]) -> Vec<Ref> {
    lines(input)
        .into_iter()
        .map(|l| {
            let mut f = l.split(|c| c.is_ascii_whitespace()).filter(|f| !f.is_empty()).map(<[u8]>::to_vec);
            let mut next = || f.next().unwrap_or_default();
            let (local, sha) = (next(), next());
            next();
            Ref { local, sha, remote_sha: next() }
        })
        .filter(|r| !r.sha.is_empty() && r.sha != ZERO)
        .collect()
}

fn script(file: &[u8]) -> Command {
    let mut c = crate::spawn::command("sh");
    c.arg(os(file)).env_remove("AGENTIC_SDLC_SCRIPT").stdin(Stdio::null());
    c
}

// --- 0. trace run for a claim branch -----------------------------------------

/// The ticket id a claim branch names: `<type>/t-<digits>-<slug>`, the digits
/// two, or up to six with no leading zero.
fn claimed(local_ref: &[u8]) -> Option<String> {
    let branch = local_ref.strip_prefix(b"refs/heads/").unwrap_or(local_ref);
    let slash = branch.iter().position(|&c| c == b'/')?;
    if slash == 0 || !branch[..slash].iter().all(u8::is_ascii_lowercase) {
        return None;
    }
    let rest = branch[slash + 1..].strip_prefix(b"t-")?;
    let n = rest.iter().take_while(|c| c.is_ascii_digit()).count();
    let slug = rest[n..].strip_prefix(b"-").is_some_and(|slug| !slug.is_empty());
    (slug && (n == 2 || (3..=6).contains(&n) && rest[0] != b'0')).then(|| format!("T-{}", s(&rest[..n])))
}

/// Whether every claim branch pushed has its ticket's `ticket.start` in a run;
/// true while the trace is off, and for a ref the trace cannot answer for.
/// The kit reads its own trace policy, and an exported TRACE_CONFIG wins.
fn traced(root: &[u8], refs: &[Ref]) -> bool {
    let kit = join(root, "scripts/trace.kit.config.sh");
    let (config, command) = match env_nonempty("TRACE_CONFIG") {
        None if is_file(&kit) => (kit, "sh scripts/trace.kit.sh"),
        given => (given.unwrap_or_default(), "sh scripts/trace.sh"),
    };
    let read = |args: &[&str]| {
        script(b"scripts/trace.sh").args(args).current_dir(path(root)).env("TRACE_CONFIG", os(&config)).env("TRACE_QUIET", "1").stderr(Stdio::null()).output().ok()
    };
    if read(&["dir"]).is_none_or(|o| chomp(o.stdout).is_empty()) {
        return true;
    }
    for ticket in refs.iter().filter_map(|r| claimed(&r.local)) {
        let Some(starts) = read(&["show", &format!("ticket:{ticket}"), "--kind", "ticket.start"]).filter(|o| o.status.success()) else { continue };
        if find(&starts.stdout, b",\"run\":\"").is_none() {
            say(&[format!("x pre-push: no trace run for {ticket} \u{2014} begin one and record its ticket.start (/implement step 1): {command} begin implement subject=ticket:{ticket}").as_bytes()]);
            return false;
        }
    }
    true
}

// --- 2. TDD pairing guard ------------------------------------------------------

/// Whether no ref pushed breaks the pairing rule. Only the guard's exit 1, a
/// violation, blocks: a base that does not resolve, or a range that cannot be
/// diffed, is no reason to block on a guess.
fn paired(root: &[u8], refs: &[Ref]) -> bool {
    let plain = join(root, "scripts/tdd-pairing-guard.sh");
    if !is_file(&plain) {
        return true;
    }
    // The kit's own policy, when this is the kit: its wrapper is a kit-only
    // file, and an exported GUARDS_CONFIG says which policy is meant.
    let kit = join(root, "scripts/guards.kit.sh");
    let guard = if env_nonempty("GUARDS_CONFIG").is_none() && is_file(&kit) { kit } else { plain };
    let hint = "Write the failing test first, or bypass once with: PUSH_WITHOUT_TESTS=1 git push";
    let mut ok = true;
    let mut said = false;
    for r in refs {
        let Some(base) = range_base(r) else { continue };
        let mut c = script(&guard);
        c.args([os(&base), os(&r.sha)]).args(["--label", "pre-push", "--hint", hint]);
        // One push, one "guard is unconfigured" warning.
        if std::mem::replace(&mut said, true) {
            c.env("TDD_PAIRING_GUARD_QUIET", "1");
        }
        ok &= c.status().ok().and_then(|s| s.code()) != Some(1);
    }
    ok
}

/// Where the pushed range starts: the remote's commit, or for a new branch
/// where it forked from the default branch.
fn range_base(r: &Ref) -> Option<Vec<u8>> {
    if r.remote_sha != ZERO {
        return Some(r.remote_sha.clone()).filter(|b| !b.is_empty());
    }
    ["origin/HEAD", "origin/main"].iter().find_map(|d| {
        let o = crate::spawn::command("git").arg("merge-base").arg(os(&r.sha)).arg(d).stdin(Stdio::null()).stderr(Stdio::null()).output().ok()?;
        o.status.success().then(|| chomp(o.stdout)).filter(|b| !b.is_empty())
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_claim_branch_names_its_ticket_as_a_canonical_id_spells_it() {
        for (b, want) in [("feat/t-07-x", "T-07"), ("fix/t-127-a-b", "T-127"), ("feat/t-123456-x", "T-123456")] {
            assert_eq!(claimed(format!("refs/heads/{b}").as_bytes()).as_deref(), Some(want));
        }
        for b in ["feat/t-7-x", "feat/t-012-x", "feat/t-1234567-x", "feat/t-127", "feat/t-127-", "Feat/t-12-x", "/t-12-x", "a/b/t-12-x", "t-12-x"] {
            assert_eq!(claimed(format!("refs/heads/{b}").as_bytes()), None, "{b}");
        }
    }

    #[test]
    fn a_deletion_and_an_empty_line_send_nothing() {
        let input = format!("\n(delete) {} refs/heads/x abc\nrefs/heads/y abc refs/heads/y def\n", s(ZERO));
        let refs = outgoing(input.as_bytes());
        assert_eq!(refs.len(), 1);
        assert_eq!((refs[0].local.as_slice(), refs[0].remote_sha.as_slice()), (&b"refs/heads/y"[..], &b"def"[..]));
    }
}
