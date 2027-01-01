//! The held-file tripwire the root guard and the pre-commit hook share
//! (PRD-14 acceptance/R38, R39; PRD-18, T-127): the acceptance guard run as
//! the default branch holds it, read from git's objects, never the working
//! tree's copy.
//!
//! A TRIPWIRE for an honest build, never the judge: every question here fails
//! open — no default branch, no guard there, a guard that errors or fails
//! closed — and CI's `check`, which fails closed, is behind it. A caller
//! stands in the checkout it asks about.

use crate::requirement::cat;
use crate::sibling::{fed, git, lines, sh_file, Ran};
use crate::stamp::Scratch;

/// The default branch's acceptance guard, unpacked outside the checkout.
pub struct Guard {
    base: &'static [u8],
    dir: Scratch,
}

impl Guard {
    /// The guard at `base`, unpacked only when an `Accept-test:` line there
    /// names one of `paths`: an ordinary edit or commit pays one `git grep`.
    pub fn for_paths(base: &'static [u8], paths: &[&[u8]]) -> Option<Guard> {
        let named: Vec<u8> = paths.iter().flat_map(|p| cat(&[b" ", p, b"::\n"])).collect();
        if !fed("git", &[b"grep", b"-q", b"-F", b"-f", b"-", base, b"--", b".factory/items/*/ticket.md"], &named).ok() {
            return None;
        }
        if !git(&[b"cat-file", b"-e", &cat(&[base, b":scripts/acceptance-guard.sh"])]).ok() {
            return None;
        }
        let dir = Scratch::make("held")?;
        let scripts = git(&[b"archive", base, b"scripts"]);
        let into = dir.0.as_os_str().as_encoded_bytes();
        let unpacked = fed("tar", &[b"-x", b"-C", into], &scripts.out).ok();
        // The guard's own policy reads are at `base`, whatever base a caller
        // exported.
        std::env::remove_var("POLICY_BASE");
        unpacked.then_some(Guard { base, dir })
    }

    fn ask(&self, args: &[&[u8]]) -> Ran {
        sh_file(&self.dir.0.join("scripts/acceptance-guard.sh"), &[args, &[b"--base", self.base]].concat())
    }

    /// Each held file, `(<ticket>, <path>)`; none when the guard gives no
    /// answer.
    pub fn held(&self) -> Vec<(Vec<u8>, Vec<u8>)> {
        let ran = self.ask(&[b"held"]);
        if !ran.ok() {
            return Vec::new();
        }
        lines(&ran.out)
            .into_iter()
            .filter_map(|l| {
                let sp = l.iter().position(|&c| c == b' ')?;
                Some((l[..sp].to_vec(), l[sp + 1..].to_vec()))
            })
            .collect()
    }

    /// The commit a ticket's tests were approved at.
    pub fn approval(&self, ticket: &[u8]) -> Option<Vec<u8>> {
        let ran = self.ask(&[b"tests", ticket]);
        let first = lines(&ran.out).first()?.to_vec();
        first.strip_prefix(b"approved ").map(<[u8]>::to_vec).filter(|c| !c.is_empty())
    }
}
