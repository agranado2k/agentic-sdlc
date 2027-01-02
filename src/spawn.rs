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

use std::ffi::OsStr;
use std::process::Command;
use std::sync::atomic::{AtomicBool, Ordering};

/// The commit's index, as git names it to a hook.
pub const INDEX: &str = "GIT_INDEX_FILE";

/// The variables that select a repository, its objects or its index, and the
/// subdirectory git was called from. What bounds or configures git
/// (`GIT_CEILING_DIRECTORIES`, `GIT_CONFIG_*`) names none, and stays.
const REPOSITORY: [&str; 6] = ["GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY", INDEX, "GIT_PREFIX"];

static KEPT: AtomicBool = AtomicBool::new(false);

/// From here on every process this one starts keeps the variables; an
/// `agentic-sdlc` that one of them starts in turn takes them out again. For
/// the pre-commit and pre-push hooks alone, whose caller is git, naming the
/// repository it commits to or pushes from. Git run in a feature worktree with
/// `GIT_DIR` at the main checkout commits on main, and the hook has to judge
/// that commit, not its own directory.
pub fn keep_what_git_names() {
    KEPT.store(true, Ordering::Relaxed);
}

/// A process to start, the caller's repository variables taken out.
pub fn command(program: impl AsRef<OsStr>) -> Command {
    let mut c = Command::new(program);
    if !KEPT.load(Ordering::Relaxed) {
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
