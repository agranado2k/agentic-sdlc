//! How the program starts every other process: with the repository the
//! caller's environment names taken out, so git, and whatever runs git in its
//! turn, answers for the directory it stands in (T-236).
//!
//! Git hands a hook the repository and the index it works on in variables,
//! and a command run from that hook inherits them: the forge's CLI, a script
//! or an agent's worker reads another repository as git itself does. One
//! place takes them out, and `every_process_is_started_here` below fails on a
//! `Command::new` anywhere else in the sources.
//!
//! Three callers ask about the commit or push git is making, which those
//! variables alone name: the pre-commit and pre-push hooks keep them all
//! (`keep_what_git_names`), and the commit gate sets the commit's index again
//! on the one call that reads its tree.

use std::ffi::{OsStr, OsString};
use std::os::unix::ffi::OsStringExt;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};

/// The commit's index, as git names it to a hook.
pub const INDEX: &str = "GIT_INDEX_FILE";

/// The variables that select a repository, its objects or its index, and the
/// subdirectory git was called from. What bounds or configures git
/// (`GIT_CEILING_DIRECTORIES`, `GIT_CONFIG_*`) names none, and stays.
const REPOSITORY: [&str; 6] = ["GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY", INDEX, "GIT_PREFIX"];

/// The repository a hook vouches for to the programs it starts: the `GIT_DIR`
/// beside it is git's, no stray of a caller's, while the two are equal.
const VOUCHED: &str = "AGENTIC_SDLC_HOOK_GIT_DIR";

static KEPT: AtomicBool = AtomicBool::new(false);

/// From here on every process this one starts keeps the variables. For the
/// pre-commit and pre-push hooks alone, whose caller is git, naming the
/// repository it commits to or pushes from. Git run in a feature worktree with
/// `GIT_DIR` at the main checkout commits on main, and the hook has to judge
/// that commit, not its own directory.
///
/// An `agentic-sdlc` a hook starts, as each guard is, takes them out again and
/// finds the same repository from its directory. Where it would not, a work
/// tree with no `.git` of its own, the hook vouches for the repository git
/// named, and that process keeps it too.
pub fn keep_what_git_names() {
    let Some(named) = std::env::var_os("GIT_DIR") else { return KEPT.store(true, Ordering::Relaxed) };
    let found = said(&["--git-common-dir"]);
    KEPT.store(true, Ordering::Relaxed);
    if found.is_some() && found == said(&["--git-common-dir"]) {
        return;
    }
    let Some(top) = said(&["--show-toplevel"]) else { return };
    let dir = said(&["--git-dir"]).unwrap_or(named);
    std::env::set_var(VOUCHED, &dir);
    std::env::set_var("GIT_DIR", dir);
    std::env::set_var("GIT_WORK_TREE", top);
}

/// What `git rev-parse` says of the repository, its paths absolute.
fn said(args: &[&str]) -> Option<OsString> {
    let out = command("git").args(["rev-parse", "--path-format=absolute"]).args(args).stdin(Stdio::null()).stderr(Stdio::null()).output().ok()?;
    let line = out.stdout.strip_suffix(b"\n").unwrap_or(&out.stdout);
    (out.status.success() && !line.is_empty()).then(|| OsString::from_vec(line.to_vec()))
}

/// Whether a hook above vouches for the `GIT_DIR` this process was given.
fn vouched() -> bool {
    std::env::var_os(VOUCHED).is_some_and(|v| !v.is_empty() && std::env::var_os("GIT_DIR") == Some(v))
}

/// A process to start, the caller's repository variables taken out.
pub fn command(program: impl AsRef<OsStr>) -> Command {
    let mut c = Command::new(program);
    if !KEPT.load(Ordering::Relaxed) && !vouched() {
        for name in REPOSITORY {
            c.env_remove(name);
        }
    }
    c
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::{Path, PathBuf};

    #[test]
    fn a_process_is_handed_no_repository() {
        let c = command("git");
        let gone: Vec<_> = c.get_envs().filter(|(_, v)| v.is_none()).map(|(k, _)| k.to_owned()).collect();
        for name in REPOSITORY {
            assert!(gone.iter().any(|k| k == name), "{name} is handed on");
        }
    }

    /// The lines of a source that start a process some other way.
    fn round(source: &str) -> Vec<&str> {
        source.lines().filter(|l| !l.trim_start().starts_with("//") && l.contains("Command::new")).collect()
    }

    fn sources(dir: &Path, found: &mut Vec<PathBuf>) {
        for entry in std::fs::read_dir(dir).unwrap() {
            let path = entry.unwrap().path();
            if path.is_dir() {
                sources(&path, found);
            } else if path.extension().is_some_and(|e| e == "rs") {
                found.push(path);
            }
        }
    }

    /// The program's sources, its unit tests' own file left out: what a
    /// fixture there runs is no call of the program's.
    #[test]
    fn every_process_is_started_here() {
        assert_eq!(round("// Command::new(\"git\")\nlet c = std::process::Command::new(\"git\");\n").len(), 1);
        let src = Path::new(env!("CARGO_MANIFEST_DIR")).join("src");
        let mut files = Vec::new();
        sources(&src, &mut files);
        files.retain(|f| *f != src.join("spawn.rs") && !f.starts_with(src.join("tests")));
        assert!(files.len() > 50, "only {} sources found", files.len());
        for file in files {
            let text = std::fs::read_to_string(&file).unwrap();
            assert_eq!(round(&text), Vec::<&str>::new(), "{}: start it with spawn::command", file.display());
        }
    }
}
