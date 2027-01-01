//! `agentic-sdlc lookup push|pr-open` — whether an outward action a skill
//! takes itself was already taken, asked before the action is retried (PRD-21,
//! T-144; `reliability/R1` to R4). It reads and never acts: the retry, and
//! what to do with the answer, are the skill's.
//!
//! The action is the checkout's: its branch and its HEAD, its remote `origin`,
//! its run's idempotency key (`idempotency`). A push was taken when the remote
//! branch holds HEAD's commit, at its tip or below it; an opening when a pull
//! request is open from the branch whose body opens with the key's marker.
//! Only the remote and the forge are asked, never the clone's own tracking ref
//! or the trace: both hold what this side believed (ADR-0063 clause 3).
//!
//! With no run there is no key, so the commit alone answers for a push and the
//! branch alone for an opening, and the answer's line says so.
//!
//! Exit 0 found, 1 not found, 2 a caller error, 69 `unknown-outcome`: the
//! remote or the forge did not answer, so nobody can tell.

use crate::idempotency::{self, UNKNOWN_OUTCOME};
use crate::requirement::{cat, lines};
use crate::sibling::{gh, git_here, s, say_out};
use crate::{gate, trace};
use std::path::Path;

const USAGE: &str = "usage: agentic-sdlc lookup push|pr-open";
const NOT_FOUND: u8 = 1;
const EX_USAGE: u8 = 2;
const EX_UNAVAILABLE: u8 = 69;

/// What the remote or the forge said of the action.
enum Answer {
    /// Taken: where its result is, a commit on a branch or a URL.
    Found(Vec<u8>),
    NotFound,
    Unanswered,
}

/// `lookup <argument…>` — the exit status.
pub fn run(args: &[String]) -> u8 {
    let step = match args {
        [step] if step == "push" || step == "pr-open" => step.as_str(),
        _ => return refused(USAGE),
    };
    let Some(top) = trace::toplevel() else {
        return refused("x lookup: not inside a git repository");
    };
    // The trace's script and a relative trace policy are named from the top.
    if std::env::set_current_dir(&top).is_err() {
        return refused("x lookup: cannot enter the checkout's top directory");
    }
    let (Some(branch), Some(head)) = (ask_git(&[b"symbolic-ref", b"--quiet", b"--short", b"HEAD"]), ask_git(&[b"rev-parse", b"--verify", b"--quiet", b"HEAD"])) else {
        return refused("x lookup: HEAD is on no branch with a commit, so there is no push or opening to look up");
    };
    let key = idempotency::run(&[]).map(|run| idempotency::key(&run, step));
    let (answer, by) = match step {
        "push" => (pushed(&branch, &head), cat(&[b"commit ", &head])),
        _ => (opened(&branch, key.as_deref()), cat(&[b"branch ", &branch])),
    };
    let named = match &key {
        Some(key) => key.clone(),
        None => cat(&[step.as_bytes(), b" with no run open, looked up by its ", &by, b" alone"]),
    };
    match answer {
        Answer::Found(at) => {
            say_out(&cat(&[b"found: ", &named, b" ", &at]));
            0
        }
        Answer::NotFound => {
            say_out(&cat(&[b"not-found: ", &named]));
            NOT_FOUND
        }
        Answer::Unanswered => {
            eprintln!("x lookup: {UNKNOWN_OUTCOME}: whether {} was already taken is not known; do nothing until the remote and the forge answer", s(&named));
            if let Some(key) = &key {
                record_unknown(&top, &branch, key);
            }
            EX_UNAVAILABLE
        }
    }
}

fn refused(why: &str) -> u8 {
    eprintln!("{why}");
    EX_USAGE
}

fn ask_git(args: &[&[u8]]) -> Option<Vec<u8>> {
    let ran = git_here(args);
    (ran.ok() && !ran.text().is_empty()).then(|| ran.text())
}

/// The note the run's retries are counted by, as the broker writes it; the
/// trace is never load-bearing, so its status is not this command's.
fn record_unknown(top: &Path, branch: &[u8], key: &[u8]) {
    let fields = [
        "kind=note".to_string(),
        format!("subject=branch:{}", s(branch)),
        format!("outcome={UNKNOWN_OUTCOME}"),
        "data.via=lookup".into(),
        format!("data.key={}", s(key)),
        "reason=the remote or the forge did not answer before this step, so nothing was done".into(),
    ];
    gate::emit(Some(top), &fields);
}

/// Whether the remote branch holds the commit. A tip that is not the commit
/// may sit on top of it, so its history is fetched: no ref of the clone moves.
fn pushed(branch: &[u8], head: &[u8]) -> Answer {
    let name = cat(&[b"refs/heads/", branch]);
    let listing = git_here(&[b"ls-remote", b"origin", &name]);
    if !listing.ok() {
        return Answer::Unanswered;
    }
    let found = || Answer::Found(cat(&[head, b" on origin/", branch]));
    let Some(tip) = tip_of(&listing.out, &name) else { return Answer::NotFound };
    if tip == head {
        return found();
    }
    if !git_here(&[b"fetch", b"--quiet", b"--no-tags", b"--refmap=", b"origin", &name]).ok() {
        return Answer::Unanswered;
    }
    match git_here(&[b"merge-base", b"--is-ancestor", head, tip]).code {
        Some(0) => found(),
        Some(1) => Answer::NotFound,
        _ => Answer::Unanswered,
    }
}

/// The commit a remote listing gives a ref, by its whole name: a pattern also
/// matches a longer ref that ends with it.
fn tip_of<'a>(listing: &'a [u8], name: &[u8]) -> Option<&'a [u8]> {
    lines(listing).into_iter().find_map(|l| {
        let tab = l.iter().position(|&c| c == b'\t')?;
        (&l[tab + 1..] == name).then_some(&l[..tab])
    })
}

/// The pull request open from the branch under the key, or the first open
/// there with no key. Anyone may open one from a public repository's branch,
/// so only an owner's, a member's or a collaborator's is read (ADR-0063
/// clause 6); and of each body only the first line, where the marker stands.
fn opened(branch: &[u8], key: Option<&[u8]>) -> Answer {
    // %3A, not a colon: the forge's CLI reads `:owner`, `:repo` and `:branch`
    // in an endpoint as placeholders.
    let endpoint = cat(&[b"repos/{owner}/{repo}/pulls?state=open&head={owner}%3A", &in_query(branch)]);
    let read = br#".[] | select(.author_association | IN("OWNER","MEMBER","COLLABORATOR")) | "\(.html_url)\t\((.body // "") | split("\n")[0])""#;
    let listing = gh(&[b"api", &endpoint, b"--jq", read], None);
    if !listing.ok() {
        return Answer::Unanswered;
    }
    match url_under(&listing.out, key) {
        Some(url) => Answer::Found(url.to_vec()),
        None => Answer::NotFound,
    }
}

/// The URL of the first listed pull request whose body opens with the key's
/// marker, or of the first listed with no key.
fn url_under<'a>(listing: &'a [u8], key: Option<&[u8]>) -> Option<&'a [u8]> {
    let marker = key.map(idempotency::marker).unwrap_or_default();
    lines(listing).into_iter().find_map(|l| {
        let tab = l.iter().position(|&c| c == b'\t')?;
        l[tab + 1..].starts_with(&marker).then_some(&l[..tab])
    })
}

/// A branch name as a query's value: a `#`, `&` or `+` in it is the name's.
fn in_query(branch: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    for &c in branch {
        if c.is_ascii_alphanumeric() || b"-._~/".contains(&c) {
            out.push(c);
        } else {
            out.extend(format!("%{c:02X}").bytes());
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_remote_tip_is_read_by_the_refs_whole_name() {
        let listing = b"aa\trefs/heads/x/refs/heads/b\nbb\trefs/heads/b\n";
        assert_eq!(tip_of(listing, b"refs/heads/b"), Some(&b"bb"[..]));
        assert_eq!(tip_of(listing, b"refs/heads/c"), None);
        assert_eq!(tip_of(b"", b"refs/heads/b"), None);
    }

    // reliability/R2, R3: the run's own marker, opening the body, and no other.
    #[test]
    fn an_opening_is_found_by_the_marker_its_body_opens_with() {
        let listing = b"u1\tSee <!-- idempotency: key=r1:pr-open -->\nu2\t<!-- idempotency: key=r11:pr-open -->\nu3\t<!-- idempotency: key=r1:pr-open -->\r\n";
        assert_eq!(url_under(listing, Some(b"r1:pr-open")), Some(&b"u3"[..]));
        assert_eq!(url_under(listing, Some(b"r2:pr-open")), None);
        assert_eq!(url_under(listing, None), Some(&b"u1"[..]));
        assert_eq!(url_under(b"", None), None);
    }

    #[test]
    fn a_branch_keeps_its_name_in_a_query() {
        assert_eq!(in_query(b"feat/t-1_a.b"), b"feat/t-1_a.b");
        assert_eq!(in_query(b"fix/a#b&c+d:e%"), b"fix/a%23b%26c%2Bd%3Ae%25");
    }
}
