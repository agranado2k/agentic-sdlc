//! `agentic-sdlc pre-commit` — the pre-commit hook, `.githooks/pre-commit`'s
//! forward (PRD-18, T-127). The contract — an agent's commit refused from the
//! main working copy or on the default branch, and one that stages an approved
//! acceptance test at other than its approved content; the agent markers; the
//! loud bypass — is written in that file's header.

use crate::checkout::{default_base, Checkout};
use crate::guards::say;
use crate::held::Guard;
use crate::requirement::{cat, env_nonempty, path, toplevel};
use crate::ruling::agent_marker;
use crate::sibling::{git, lines};

/// `agentic-sdlc pre-commit`, its exit status.
pub fn run() -> u8 {
    crate::spawn::keep_what_git_names();
    let marker = agent_marker();
    if marker.is_some() {
        let held = held_staged();
        if !held.is_empty() {
            for (ticket, file) in held {
                say(&["x pre-commit: refused \u{2014} held: ".as_bytes(), &ticket, b" ", &file]);
            }
            say(&["  An approved acceptance test is the ticket's done: commit it only at its approved content. One that cannot pass unchanged is a stop \u{2014} leave it, and report the change it would need for the operator to approve again.".as_bytes()]);
            return 1;
        }
    }
    if env_nonempty("COMMIT_WITHOUT_WORKTREE").is_some_and(|v| v == b"1") {
        say(&["WARNING  COMMIT_WITHOUT_WORKTREE=1 \u{2014} worktree rule BYPASSED for this commit.".as_bytes()]);
        return 0;
    }
    // No marker: a human, let through.
    let Some(marker) = marker else { return 0 };
    // No HEAD yet: the root commit.
    if !git(&[b"rev-parse", b"-q", b"--verify", b"HEAD"]).ok() {
        return 0;
    }
    let Some(here) = Checkout::at(b".") else { return 1 };
    let why = if here.main {
        b"this is the main working copy, not a worktree".to_vec()
    } else if let Some(default) = here.on_default() {
        cat(&[b"the branch is ", default, b", the default branch"])
    } else {
        return 0;
    };
    say(&["x pre-commit: refused \u{2014} ".as_bytes(), &why, format!(", and {marker} says an agent is committing (hard rule 1, \"Worktree, always\").").as_bytes()]);
    say(&["  Commit from a worktree on a feature branch: git worktree add worktree/<slug> -b <type>/<slug>".as_bytes()]);
    say(&["  A commit from here is your operator's call: AGENTS.md, hard rule 1 and the row \"Keep work out of the root checkout\".".as_bytes()]);
    1
}

/// Each staged held file whose staged content is not its approval commit's, a
/// deletion included, with its ticket; none when the guard cannot answer.
fn held_staged() -> Vec<(Vec<u8>, Vec<u8>)> {
    asked().unwrap_or_default()
}

fn asked() -> Option<Vec<(Vec<u8>, Vec<u8>)>> {
    let base = default_base()?;
    let staged = git(&[b"diff", b"--cached", b"--name-only", b"--no-renames"]);
    let staged = lines(&staged.out);
    if staged.is_empty() {
        return None;
    }
    std::env::set_current_dir(path(&toplevel(None)?)).ok()?;
    let guard = Guard::for_paths(base, &staged)?;
    let object = |commit: &[u8], file: &[u8]| {
        let ran = git(&[b"rev-parse", b"-q", b"--verify", &cat(&[commit, b":", file])]);
        ran.ok().then(|| ran.text())
    };
    let changed = |(ticket, file): &(Vec<u8>, Vec<u8>)| {
        staged.contains(&file.as_slice())
            && guard.approval(ticket).is_some_and(|c| {
                let want = object(&c, file);
                want.is_none() || want != object(b"", file)
            })
    };
    Some(guard.held().into_iter().filter(changed).collect())
}
