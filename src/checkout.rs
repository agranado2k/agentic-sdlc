//! Where a directory stands for hard rule 1, "Worktree, always": the line the
//! pre-commit hook draws for a commit and the root guard for an edit, drawn
//! once (PRD-18, T-127). A linked worktree, git's own directory not its common
//! directory, on any branch but the default is an agent's to work in; the main
//! working copy and the default branch are not.

use crate::requirement::{cat, physical};
use crate::sibling::{commit, git};

/// The checkout holding a directory.
pub struct Checkout {
    /// Git's common directory, resolved.
    pub common: Vec<u8>,
    /// The main working copy, not a linked worktree.
    pub main: bool,
    branch: Vec<u8>,
    default: Vec<u8>,
}

impl Checkout {
    /// The checkout at `dir`; none when git does not answer.
    pub fn at(dir: &[u8]) -> Option<Checkout> {
        let common = git_path(dir, b"--git-common-dir")?;
        let main = git_path(dir, b"--git-dir")? == common;
        let short = |name: &[u8]| {
            let ran = git(&[b"-C", dir, b"symbolic-ref", b"-q", b"--short", name]);
            ran.ok().then(|| ran.text()).unwrap_or_default()
        };
        let default = short(b"refs/remotes/origin/HEAD");
        let default = default.strip_prefix(b"origin/").unwrap_or(&default);
        Some(Checkout { common, main, branch: short(b"HEAD"), default: if default.is_empty() { b"main".to_vec() } else { default.to_vec() } })
    }

    /// The default branch's name when it is checked out: the branch
    /// `origin/HEAD` names, or `main` where there is none.
    pub fn on_default(&self) -> Option<&[u8]> {
        (self.branch == self.default).then_some(&self.default)
    }
}

/// One of git's directories for the checkout at `dir`, resolved.
pub fn git_path(dir: &[u8], which: &[u8]) -> Option<Vec<u8>> {
    let ran = git(&[b"-C", dir, b"rev-parse", which]);
    let said = ran.text();
    if !ran.ok() || said.is_empty() {
        return None;
    }
    physical(&if said.starts_with(b"/") { said } else { cat(&[dir, b"/", &said]) })
}

/// The default branch as this clone last saw it: `origin/HEAD`, else
/// `origin/main`, else `main`; none when none is a commit.
pub fn default_base() -> Option<&'static [u8]> {
    [&b"refs/remotes/origin/HEAD"[..], b"refs/remotes/origin/main", b"refs/heads/main"].into_iter().find(|r| commit(r).is_some())
}
