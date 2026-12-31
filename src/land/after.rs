//! After the merge: a release tagged before anything waits (2b), the base
//! branch's workflows watched to their end (3), and the root checkout
//! fast-forwarded (6).

use super::forge::End;
use super::gate::{bumped, layer_version};
use super::{note, Land};
use crate::ere;
use crate::requirement::{path, physical};
use crate::sibling::{command, run as ran, s, Ran};
use crate::trace::now_secs;
use std::collections::HashSet;
use std::ffi::OsString;
use std::os::unix::ffi::OsStrExt;
use std::process::Stdio;

/// A merge that moved the shared layer: its tag, and whether origin holds it
/// on the merge commit.
pub(super) struct Release {
    pub name: String,
    pub tagged: bool,
}

/// What the wait found.
pub(super) struct Wait {
    pub workflows: &'static str,
    pub failed: Vec<String>,
    pub reruns: usize,
    pub waited: u64,
}

/// Whether a workflow declares a push trigger: `push` in the top-level `on:`
/// value, or a `push` key under it. Its branch filters are not read: a wrong
/// `unknown` stops a train where a wrong `none` would call an unverified merge
/// verified.
fn on_push(text: &str) -> bool {
    let mut on = false;
    for l in text.lines() {
        let l = if l.starts_with('#') { "" } else { l };
        let l = l.find(" #").into_iter().chain(l.find("\t#")).min().map_or(l, |i| &l[..i]);
        if !l.is_empty() && !l.starts_with([' ', '\t']) {
            on = false;
        }
        if ere::matches(l, "[\"']?on[\"']?[ \t]*:.*") {
            let value = l.split_once(':').map_or("", |(_, v)| v);
            if ere::matches(value, "(.*[^A-Za-z0-9_-])?push([^A-Za-z0-9_-].*)?") {
                return true;
            }
            on = true;
        } else if on && ere::matches(l, "[ \t]+(-[ \t]+)?[\"']?push[\"']?[ \t]*(:.*)?") {
            return true;
        }
    }
    false
}

/// The first five of the paths, the rest counted.
fn five(paths: &[String]) -> String {
    let more = if paths.len() > 5 { format!(" and {} more", paths.len() - 5) } else { String::new() };
    paths[..paths.len().min(5)].join(", ") + &more
}

impl Land {
    /// The merge commit, which the forge can name a moment after the merge:
    /// asked again within the wait; empty when it never does.
    pub(super) fn merge_commit(&self) -> String {
        for _ in 0..self.tries {
            let sha = self.gh_text(&["pr", "view", &self.args.pr, "--json", "mergeCommit", "--jq", ".mergeCommit.oid // \"\""]);
            if let Some(sha) = sha.filter(|v| !v.is_empty()) {
                return sha;
            }
            self.nap();
        }
        String::new()
    }

    /// A git command whose own words are the operator's to read.
    fn git_said(&self, args: &[&str]) -> bool {
        let mut c = command("git");
        c.arg("-C").arg(&self.root).args(args).stdout(Stdio::from(std::io::stderr()));
        c.status().is_ok_and(|st| st.success())
    }

    /// Step 2b: A merge that moves VERSION's shared-layer line is a release, and a
    /// release is not landed until its merge commit carries `v<version>` (hard
    /// rule 3): the tag is cut and pushed before the wait. An existing tag is
    /// never moved.
    pub(super) fn tag_release(&self, sha: &str) -> Option<Release> {
        if sha.is_empty() {
            return None;
        }
        let version = |at: String| self.git_text(&["show", &at]);
        let read = || {
            self.git(&["fetch", "-q", "origin", &self.base]).ok().then_some(())?;
            let after = version(format!("{sha}:VERSION"))?;
            Some((version(format!("{sha}^1:VERSION"))?, after))
        };
        let Some((before, after)) = read() else {
            note(&format!("could not read VERSION at {sha} and its parent — if the merge bumped the shared layer, tag it by hand: git tag -a v<version> {sha} && git push origin v<version>"));
            return None;
        };
        let Some(v) = bumped(&before, &after) else {
            if layer_version(&after).is_empty() && after.lines().any(|l| l.starts_with("shared-layer:")) {
                note(&format!("VERSION's shared-layer line at {sha} is not a version — nothing tagged"));
            }
            return None;
        };
        let name = format!("v{v}");
        let refs = format!("refs/tags/{name}");
        // The commit the forge's tag already names, peeled when it is annotated.
        let listed = s(&self.git(&["ls-remote", "--tags", "origin", &refs, &format!("{refs}^{{}}")]).out);
        let rows: Vec<(&str, &str)> = listed.lines().filter_map(|l| l.split_once('\t')).collect();
        let held = rows.iter().rev().find(|(_, r)| r.ends_with("^{}")).or(rows.first()).map(|(c, _)| *c);
        let tagged = match held {
            Some(c) if c == sha => {
                note(&format!("{name} already names {sha} on origin — nothing to cut"));
                true
            }
            Some(c) => {
                note(&format!("{name} already names {c} on origin, not the merge commit {sha} — a tag is never moved; this release is not landed"));
                false
            }
            None if !self.git_said(&["tag", "-a", &name, "-m", &format!("{name} — {}", self.title()), sha]) => {
                note(&format!("the tag {name} could not be cut — cut it by hand: git tag -a {name} {sha} && git push origin {name}"));
                false
            }
            None if !self.git_said(&["push", "origin", &refs]) => {
                note(&format!("the tag {name} was cut here (git tag -a {name} {sha}) but origin refused it — push it by hand: git push origin {name}"));
                false
            }
            None => {
                note(&format!("tagged the merge commit {sha} {name} and pushed it"));
                true
            }
        };
        Some(Release { name, tagged })
    }

    /// The workflow files the merge commit holds that declare a push trigger;
    /// `None` when the commit or one of them is not here to read.
    fn push_workflows(&self, sha: &str) -> Option<Vec<String>> {
        self.git(&["cat-file", "-e", &format!("{sha}^{{commit}}")]).ok().then_some(())?;
        let names = self.git_text(&["ls-tree", "--name-only", &format!("{sha}:.github/workflows")]).unwrap_or_default();
        let mut declared = Vec::new();
        for f in names.lines().filter(|f| f.ends_with(".yml") || f.ends_with(".yaml")) {
            if on_push(&self.git_text(&["show", &format!("{sha}:.github/workflows/{f}")])?) {
                declared.push(f.to_string());
            }
        }
        Some(declared)
    }

    /// Step 3: The base branch's workflows on the merge commit, each watched to its
    /// end; then a tagged release's failures re-run once.
    pub(super) fn wait_for_base(&mut self, sha: &str, release: Option<&Release>) -> Wait {
        let start = now_secs();
        let mut w = Wait { workflows: "success", failed: Vec::new(), reruns: 0, waited: 0 };
        if sha.is_empty() {
            w.workflows = "unknown";
            note(&format!("the forge never reported the merge commit of PR #{} — it merged; its workflows were not watched", self.args.pr));
        } else if !self.watch_all(sha, &mut w) {
            // A watch that outlived the wait: what it watched is unknown,
            // unless a run already failed (#850).
            if w.workflows != "failure" {
                w.workflows = "unknown";
            }
        } else if let Some(r) = release.filter(|r| r.tagged && !w.failed.is_empty()) {
            self.rerun_failed(&r.name, &mut w);
        }
        w.waited = now_secs().saturating_sub(start);
        w
    }

    /// Every run the base shows for the commit, listed until nothing new
    /// appears; false when a watch outlived the wait.
    fn watch_all(&mut self, sha: &str, w: &mut Wait) -> bool {
        let mut watched: Vec<String> = Vec::new();
        let mut looks = 0;
        while looks < self.tries {
            let r = self.gh(&["run", "list", "--branch", &self.base, "--commit", sha, "--json", "databaseId", "--jq", ".[].databaseId"]);
            let new: Vec<String> =
                s(&r.out).split_ascii_whitespace().filter(|id| !watched.iter().any(|w| w == id)).map(str::to_string).collect();
            if new.is_empty() && !watched.is_empty() {
                return true;
            }
            looks += i64::from(new.is_empty());
            for id in new {
                match self.watch(&id) {
                    End::Green => {}
                    End::Red => {
                        w.workflows = "failure";
                        w.failed.push(id.clone());
                    }
                    End::Stalled => return false,
                }
                watched.push(id);
            }
            self.nap();
        }
        if !watched.is_empty() {
            return true;
        }
        // No run is a verdict only when none was due (#688).
        let base = &self.base;
        w.workflows = "unknown";
        match self.push_workflows(sha) {
            None => note(&format!("no workflow ran on {base} at {sha} within the wait, and its workflows could not be read here — the merge is unverified")),
            Some(e) if !e.is_empty() => note(&format!(
                "no workflow ran on {base} at {sha} within the wait, though these declare a push trigger: {} — the merge is unverified",
                e.join(" ")
            )),
            Some(_) => {
                w.workflows = "none";
                note(&format!("no workflow ran on {base} at {sha} within the wait, and none of its workflows declares a push trigger — nothing to watch"));
            }
        }
        true
    }

    /// Each run that failed before the tag was on origin, re-run once — its
    /// failed jobs only — and its second end judged. A re-run refused because
    /// the run is already running is no verdict: that run's end is (#661).
    fn rerun_failed(&mut self, tag: &str, w: &mut Wait) {
        note(&format!("re-running, once, what failed before {tag} was on origin: {}", w.failed.join(" ")));
        w.workflows = "success";
        for id in w.failed.clone() {
            let out = command("gh").args(["run", "rerun", &id, "--failed"]).stdin(Stdio::null()).output();
            let (ok, said) = out.map_or((false, String::new()), |o| (o.status.success(), s(&o.stdout) + &s(&o.stderr)));
            let said = said.trim_end_matches('\n');
            if !said.is_empty() && !self.hushed() {
                eprintln!("{said}");
            }
            if ok {
                w.reruns += 1;
                // The new attempt leaves `completed` a beat after it is asked.
                for _ in 0..self.tries {
                    if self.gh_text(&["run", "view", &id, "--json", "status", "--jq", ".status"]).as_deref() != Some("completed") {
                        break;
                    }
                    self.nap();
                }
            } else if said.contains("already running") {
                note(&format!("run {id} is already running — the re-run was refused; waiting for that run's end instead"));
            } else {
                note(&format!("the forge refused to re-run run {id} — judged a failure"));
                w.workflows = "failure";
                continue;
            }
            match self.watch(&id) {
                End::Green => {}
                End::Red => w.workflows = "failure",
                End::Stalled => {
                    if w.workflows != "failure" {
                        w.workflows = "unknown";
                    }
                    return;
                }
            }
        }
    }

    /// Step 6: The root checkout follows the landing (#636): fast-forwarded to
    /// origin's base only when it is on that branch, with nothing staged, no
    /// unstaged edit the fast-forward would overwrite (#1026), and nothing of
    /// its own origin lacks; any other root is left as it was, and named. The
    /// hooks run from it. No event, no exit status.
    pub(super) fn root_follows(&self) {
        let base = &self.base;
        let rc: OsString = std::env::var_os("LAND_ROOT_CHECKOUT").filter(|v| !v.is_empty()).unwrap_or_else(|| {
            let list = self.git(&["worktree", "list", "--porcelain"]).out;
            let first = list.split(|&c| c == b'\n').next().and_then(|l| l.strip_prefix(b"worktree "));
            path(first.unwrap_or_default()).as_os_str().to_owned()
        });
        let shown = s(rc.as_bytes());
        let git = |args: &[&str]| -> Ran {
            let mut c = command("git");
            c.arg("-C").arg(&rc).args(args);
            ran(c, None)
        };
        let text = |args: &[&str]| Some(git(args)).filter(Ran::ok).map(|r| s(&r.text()));
        let leave = |why: &str| note(&format!("left the root checkout {shown} alone: {why} — fast-forward it by hand when it is clean and on {base}"));

        let top = git(&["rev-parse", "--show-toplevel"]);
        if rc.is_empty() || !top.ok() || Some(top.text()) != physical(rc.as_bytes()) {
            let named = if rc.is_empty() { "<none found>" } else { &shown };
            return note(&format!("the root checkout {named} is not a checkout — no root fast-forwarded"));
        }
        match text(&["symbolic-ref", "-q", "--short", "HEAD"]) {
            None => return leave(&format!("its HEAD is detached, not on {base}")),
            Some(b) if b != *base => return leave(&format!("it is on {b}, not {base}")),
            Some(_) => {}
        }
        if !git(&["diff", "--cached", "--quiet"]).ok() {
            return leave("it has uncommitted changes staged");
        }
        if !git(&["fetch", "-q", "origin", base]).ok() {
            return leave(&format!("fetching origin {base} there failed"));
        }
        let Some(to) = text(&["rev-parse", "-q", "--verify", &format!("refs/remotes/origin/{base}^{{commit}}")]) else {
            return leave(&format!("it has no origin/{base} to follow"));
        };
        if text(&["rev-parse", "HEAD"]).as_ref() == Some(&to) {
            return note(&format!("the root checkout {shown} is already at origin/{base} ({to})"));
        }
        if !git(&["merge-base", "--is-ancestor", "HEAD", &to]).ok() {
            return leave(&format!("its {base} has diverged from origin/{base} (it holds commits origin lacks)"));
        }
        // The stat refresh first, so a file merely touched is no edit.
        git(&["update-index", "-q", "--refresh"]);
        let named = |args: &[&str]| s(&git(&[&["-c", "core.quotePath=false"], args].concat()).out);
        let moved = named(&["diff-tree", "-r", "--name-only", "HEAD", &to]);
        let moved: HashSet<&str> = moved.lines().collect();
        let mut edited: Vec<String> = named(&["diff-files", "--name-only"]).lines().map(str::to_string).collect();
        edited.dedup();
        edited.retain(|p| moved.contains(p.as_str()));
        if !edited.is_empty() {
            let behind = text(&["rev-list", "--count", &format!("HEAD..{to}")]).unwrap_or_else(|| "?".into());
            let plural = if behind == "1" { "" } else { "s" };
            return leave(&format!(
                "its uncommitted edits would be overwritten by the fast-forward: {}; it is {behind} commit{plural} behind origin/{base}",
                five(&edited)
            ));
        }
        // The feed off: the root's post-merge hook would offer the release this
        // landing offers itself.
        let mut ff = command("git");
        ff.env("AGENTIC_SDLC_FEED", "off").arg("-C").arg(&rc).args(["merge", "--ff-only", "-q", &to]);
        ff.stdout(Stdio::from(std::io::stderr()));
        if !ff.status().is_ok_and(|st| st.success()) {
            return leave(&format!("the fast-forward to origin/{base} failed"));
        }
        note(&format!("fast-forwarded the root checkout {shown} to origin/{base} ({to})"));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_push_trigger_is_read_from_the_top_level_on_alone() {
        for yes in ["on: push\n", "on: [pull_request, push]\n", "'on':\n  push:\n    branches: [main]\n", "on:\n  - push\n"] {
            assert!(on_push(yes), "{yes}");
        }
        for no in ["on: pull_request # push\n", "on:\n  push-tag:\n", "on:\n  pull_request:\njobs:\n  push:\n", "# on: push\n", "on: [no-push]\n"] {
            assert!(!on_push(no), "{no}");
        }
    }

    #[test]
    fn more_than_five_paths_are_counted() {
        let p: Vec<String> = (1..=7).map(|n| n.to_string()).collect();
        assert_eq!(five(&p), "1, 2, 3, 4, 5 and 2 more");
        assert_eq!(five(&p[..2]), "1, 2");
    }
}
