//! `worktree-cleanup` — prune the merged, clean worktrees under `worktree/`
//! and fast-forward the root checkout (PRD-18, T-129). The port of
//! `scripts/worktree-cleanup.sh`, whose file is now its forward; the
//! contract — what is removed, what is kept and why — is written in that
//! file's header.
//!
//! Nothing is ever force-removed, and every doubt keeps. Git runs in the
//! caller's locale and on the caller's streams, as it did; a git command that
//! fails where the sh tool stopped ends the run with git's own status.

use crate::behavior_delta::git;
use crate::guards::git_quiet;
use crate::requirement::{self as req, cat, chomp, dirname, env_nonempty, is_file, lines, path};
use crate::sibling::{gh, say_err, say_out, sh_file, status, through};
use std::ffi::OsString;
use std::os::unix::ffi::OsStringExt;

type Step<T> = Result<T, u8>;

/// `$(git …)` where the sh tool stopped on a failure: git's stdout, or its
/// status, its account already on stderr.
fn asked(args: &[&[u8]]) -> Step<Vec<u8>> {
    match git(args) {
        (Some(0), out) => Ok(out),
        (code, _) => Err(code.map_or(1, |c| c as u8)),
    }
}

/// The cleanup of one repository, standing in its root checkout.
struct Cleanup {
    dry: bool,
    root: Vec<u8>,
    /// The merge target, `origin/main`, and its last component, the branch.
    base: Vec<u8>,
    base_branch: Vec<u8>,
}

impl Cleanup {
    /// The repository the caller stands in, its root checkout found even from
    /// inside a linked worktree, and made the directory every command runs in.
    fn open(dry: bool) -> Step<Cleanup> {
        let Ok(common) = asked(&[b"rev-parse", b"--path-format=absolute", b"--git-common-dir"]) else {
            say_err(b"worktree-cleanup: not inside a git repository.");
            return Err(2);
        };
        let root = dirname(&common);
        if let Err(e) = std::env::set_current_dir(path(&root)) {
            say_err(&cat(&[b"worktree-cleanup: cannot enter ", &root, format!(": {e}").as_bytes()]));
            return Err(2);
        }
        let base = env_nonempty("WORKTREE_CLEANUP_BASE").unwrap_or_else(|| {
            let head = git_quiet(&[b"symbolic-ref", b"--quiet", b"refs/remotes/origin/HEAD"]);
            head.map_or(b"origin/main".to_vec(), |h| h.strip_prefix(b"refs/remotes/").unwrap_or(&h).to_vec())
        });
        let base_branch = base.rsplit(|&c| c == b'/').next().unwrap_or_default().to_vec();
        Ok(Cleanup { dry, root, base, base_branch })
    }

    /// A command that changes something: run, or under --dry-run only said.
    fn act(&self, words: &[&[u8]]) -> Step<()> {
        if self.dry {
            say_out(&cat(&[b"  [dry-run] ", &words.join(&b' ')]));
            return Ok(());
        }
        match status(&mut through(words[0], &words[1..])) {
            0 => Ok(()),
            code => Err(code),
        }
    }

    /// Fast-forward the root checkout's base branch; whether it moved, or
    /// under --dry-run would.
    ///
    /// Only TRACKED changes stop it: the linked worktrees live under
    /// `worktree/`, and a project that has not ignored that directory would
    /// otherwise look dirty for ever. `git merge --ff-only` refuses rather
    /// than overwrite an untracked file.
    fn fast_forward(&self) -> Step<bool> {
        let current = asked(&[b"branch", b"--show-current"])?;
        let unchanged = |args: &[&[u8]]| git(args).0 == Some(0);
        if !unchanged(&[b"diff", b"--quiet"]) || !unchanged(&[b"diff", b"--cached", b"--quiet"]) {
            say_out("!! Root checkout has uncommitted changes \u{2014} skipping fast-forward. Commit or stash first.".as_bytes());
            return Ok(false);
        }
        if current != self.base_branch {
            say_out(&cat(&[b"!! Root checkout is on '", &current, b"', not ", &self.base_branch, " \u{2014} skipping fast-forward.".as_bytes()]));
            return Ok(false);
        }
        if git(&[b"rev-parse", b"--verify", b"--quiet", &self.base]).0 != Some(0) {
            say_out(&cat(&[b"!! ", &self.base, " does not exist \u{2014} skipping fast-forward.".as_bytes()]));
            return Ok(false);
        }
        let before = asked(&[b"rev-parse", b"HEAD"])?;
        let after = asked(&[b"rev-parse", &self.base])?;
        let short = |commit: &[u8]| git(&[b"rev-parse", b"--short", commit]).1;
        if before == after {
            say_out(&cat(&[b"==> ", &self.base_branch, b" already up to date with ", &self.base, b" (", &short(b"HEAD"), b")"]));
            return Ok(false);
        }
        say_out(&cat(&[b"==> Fast-forwarding ", &self.base_branch, b": ", &short(&before), b" -> ", &short(&after)]));
        self.act(&[b"git", b"merge", b"--ff-only", &self.base])?;
        Ok(true)
    }

    /// Merged into the base, or the head of a merged pull request. Ancestry is
    /// exact for a merge commit or a rebase and wrong for a squash merge; the
    /// forge's answer covers that one, and a missing CLI answers nothing.
    fn is_merged(&self, branch: &[u8]) -> bool {
        if git_quiet(&[b"merge-base", b"--is-ancestor", branch, &self.base]).is_some() {
            return true;
        }
        let args: [&[u8]; 10] = [b"pr", b"list", b"--head", branch, b"--state", b"merged", b"--json", b"number", b"--jq", b".[0].number"];
        !gh(&args, None).text().is_empty()
    }

    /// The branch of a worktree to remove, or the line that says why it stays.
    fn judge(&self, wt: &[u8]) -> Step<Result<Vec<u8>, Vec<u8>>> {
        if !wt.starts_with(&cat(&[&self.root, b"/worktree/"])) {
            return Ok(Err(cat(&[wt, " \u{2014} outside worktree/, skipped".as_bytes()])));
        }
        let branch = asked(&[b"-C", wt, b"branch", b"--show-current"])?;
        if branch.is_empty() {
            return Ok(Err(cat(&[wt, " \u{2014} detached HEAD, skipped".as_bytes()])));
        }
        let why = if !git(&[b"-C", wt, b"status", b"--porcelain"]).1.is_empty() {
            b"uncommitted changes".to_vec()
        } else if is_fresh(&branch) {
            b"fresh: no commits of its own, nothing to merge".to_vec()
        } else if !self.is_merged(&branch) {
            cat(&[b"not merged into ", &self.base])
        } else if let Some(live) = self.live_reason(wt) {
            cat(&[b"live: ", &live])
        } else {
            return Ok(Ok(branch));
        };
        Ok(Err(cat(&[wt, b" (", &branch, ") \u{2014} ".as_bytes(), &why])))
    }

    /// Why a live session still holds a worktree, or None when nothing says
    /// one does. Two kinds of evidence, each answered by whoever owns it: an
    /// open run on the checkout's run stack, any session's, asked of the root
    /// checkout's trace; and a process whose current directory is inside the
    /// worktree, read from /proc where it exists. A trace that refuses to
    /// answer is doubt, and doubt keeps.
    fn live_reason(&self, wt: &[u8]) -> Option<Vec<u8>> {
        let trace = cat(&[&self.root, b"/scripts/trace.sh"]);
        if is_file(&trace) {
            let ran = sh_file(path(&trace), &[b"stack", wt, b"--all"]);
            if !ran.ok() {
                let code = ran.code.map_or("signal".into(), |c| c.to_string());
                return Some(format!("the trace could not answer for its run stack (exit {code}) \u{2014} kept until it can").into_bytes());
            }
            if let Some(run) = lines(&ran.text()).first() {
                return Some(cat(&[b"open run ", run]));
            }
        }
        working_in(wt).map(|pid| cat(&[b"process ", &pid, b" works in it"]))
    }

    /// The worktree, its branch and the branch's remote head, gone.
    fn remove(&self, wt: &[u8], branch: &[u8]) -> Step<()> {
        say_out(&cat(&[b"==> Removing merged worktree ", wt, b" (", branch, b")"]));
        self.act(&[b"git", b"worktree", b"remove", wt])?;
        self.act(&[b"git", b"branch", b"-D", branch])?;
        // Most forges delete the head branch on merge; catch one that survived.
        if git_quiet(&[b"ls-remote", b"--exit-code", b"--heads", b"origin", branch]).is_some() {
            self.act(&[b"git", b"push", b"origin", b"--delete", branch])?;
        }
        Ok(())
    }

    /// The project's own command, when the base branch moved.
    fn post_sync(&self) -> Step<()> {
        let Some(command) = env_nonempty("WORKTREE_CLEANUP_POST_SYNC") else {
            say_out(&cat(&[b"==> ", &self.base_branch, " moved \u{2014} reinstall dependencies if your project needs it".as_bytes()]));
            say_out(b"    (set WORKTREE_CLEANUP_POST_SYNC to do it automatically)");
            return Ok(());
        };
        say_out(&cat(&[b"==> ", &self.base_branch, " moved \u{2014} running WORKTREE_CLEANUP_POST_SYNC".as_bytes()]));
        self.act(&[b"sh", b"-c", &command])
    }

    fn summary(&self, removed: &[Vec<u8>], kept: &[Vec<u8>]) {
        let head = git(&[b"rev-parse", b"--short", b"HEAD"]).1;
        let subject = git(&[b"log", b"-1", b"--format=%s", b"HEAD"]).1;
        let subject = chomp(req::filter("cut", &[b"-c1-80"], &cat(&[&subject, b"\n"]), &[]).1);
        say_out(b"");
        say_out(if self.dry { "== worktree-cleanup summary (dry-run \u{2014} nothing was changed)".as_bytes() } else { b"== worktree-cleanup summary" });
        say_out(&cat(&[&self.base_branch, b": ", &head, b" (", &subject, b")"]));
        for (what, list) in [("removed", removed), ("kept", kept)] {
            say_out(format!("{what} ({}):", list.len()).as_bytes());
            for line in list {
                say_out(&cat(&[b"  - ", line]));
            }
        }
        say_out(b"");
        say_out("Reminder: refresh the 'Active worktrees' row in docs/diary.md \u{2014} its update".as_bytes());
        say_out(b"protocol says the Current state block is edited in place, history is not.");
    }
}

/// A branch that has not moved since it was created has no commits of its own,
/// so nothing can have been merged from it, though ancestry reads it as merged.
/// The creation point is the oldest entry of the branch's own reflog. Every
/// miss here is a keep; a branch with no reflog falls through to the merged
/// tests.
fn is_fresh(branch: &[u8]) -> bool {
    let name = cat(&[b"refs/heads/", branch]);
    let log = git_quiet(&[b"reflog", b"show", b"--format=%H", &name, b"--"]).unwrap_or_default();
    lines(&log).last().is_some_and(|created| *created == git(&[b"rev-parse", &name]).1)
}

/// The first process, in /proc's listing order as text, standing in `dir` or
/// below it.
fn working_in(dir: &[u8]) -> Option<Vec<u8>> {
    let below = cat(&[dir, b"/"]);
    let mut pids: Vec<Vec<u8>> = std::fs::read_dir("/proc").ok()?.flatten().map(|e| e.file_name().into_vec()).collect();
    pids.retain(|p| p.first().is_some_and(u8::is_ascii_digit));
    pids.sort();
    pids.into_iter().find(|pid| {
        std::fs::read_link(path(&cat(&[b"/proc/", pid, b"/cwd"]))).is_ok_and(|cwd| {
            let cwd = cwd.into_os_string().into_vec();
            cwd == dir || cwd.starts_with(&below)
        })
    })
}

/// The worktrees git lists, the root checkout left out.
fn linked(root: &[u8]) -> Vec<Vec<u8>> {
    let listing = git(&[b"worktree", b"list", b"--porcelain"]).1;
    lines(&listing).into_iter().filter_map(|l| l.strip_prefix(b"worktree ")).filter(|w| !w.is_empty() && *w != root).map(<[u8]>::to_vec).collect()
}

fn cleaned(dry: bool) -> Step<()> {
    let c = Cleanup::open(dry)?;
    say_out(b"==> git fetch --prune origin");
    match status(&mut through(b"git", &[b"fetch", b"--prune", b"origin"])) {
        0 => {}
        code => return Err(code),
    }
    let moved = c.fast_forward()?;
    let (mut removed, mut kept) = (Vec::new(), Vec::new());
    for wt in linked(&c.root) {
        match c.judge(&wt)? {
            Ok(branch) => {
                c.remove(&wt, &branch)?;
                removed.push(cat(&[&wt, b" (", &branch, b")"]));
            }
            Err(why) => kept.push(why),
        }
    }
    if moved {
        c.post_sync()?;
    }
    c.summary(&removed, &kept);
    Ok(())
}

/// `agentic-sdlc worktree-cleanup [--dry-run]`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    if let Err(code) = req::forward_dir("worktree-cleanup") {
        return code;
    }
    let dry = match args.first().map(|a| a.clone().into_vec()).as_deref() {
        None | Some(b"") => false,
        Some(b"--dry-run") => true,
        Some(other) => {
            say_err(&cat(&[b"worktree-cleanup: unknown argument '", other, b"' (expected --dry-run)"]));
            return 2;
        }
    };
    cleaned(dry).err().unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_process_standing_in_a_directory_is_found_and_its_neighbour_is_not() {
        let here = std::env::current_dir().unwrap().into_os_string().into_vec();
        if std::path::Path::new("/proc/self").exists() {
            assert!(working_in(&here).is_some());
        }
        assert_eq!(working_in(&cat(&[&here, b"-no-such-neighbour"])), None);
    }
}
