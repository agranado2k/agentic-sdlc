//! `agentic-sdlc suite` — the suite runner (PRD-19 R21, R22; the kit's
//! ADR-0058 clause 6).
//!
//! Runs every `tests/*.sh` of the repository the caller stands in with sh,
//! from the repository's top, in name order, never stopping at a failure; a
//! script's own output passes through, and after each one line, `pass
//! tests/<name>.sh` or `fail tests/<name>.sh (exit <n>)`; the last line is
//! `suite: pass|fail tree:<id>`. It records one `suite.run` whose subject is
//! `tree:<id>` and whose outcome is `pass` or `fail`, through the checkout's
//! `scripts/trace.sh`; an emit is never load-bearing.
//!
//! The tree is taken once, before the first script runs, through a throwaway
//! copy of the index: every change and every untracked file git does not
//! ignore is added to the copy, and the copy's tree is the one named — the
//! index's own tree when the working tree matches it. The checkout's index is
//! never written. Exit 0 every script passed, 1 any failed, 2 a caller error
//! (an argument, no git repository, no `tests/`, no `*.sh` in it, or a tree
//! git could not write), with nothing run and nothing recorded.

use std::fs;
use std::os::unix::process::ExitStatusExt;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitStatus, Stdio};

use crate::{gate, json, trace};

const USAGE: &str = "usage: agentic-sdlc suite";

/// `suite <argument…>` — the exit status.
pub fn run(args: &[String]) -> u8 {
    match prepare(args) {
        Ok((top, scripts, tree)) => {
            let failed = scripts.iter().filter(|name| !run_one(&top, name)).count();
            let outcome = if failed == 0 { "pass" } else { "fail" };
            gate::emit(Some(&top), &["kind=suite.run".into(), format!("subject=tree:{tree}"), format!("outcome={outcome}")]);
            println!("suite: {outcome} tree:{tree}");
            u8::from(failed != 0)
        }
        Err(why) => {
            eprintln!("{why}");
            2
        }
    }
}

/// Whether the latest `suite.run` on `subject` among a trace's event lines, in
/// the order written, is a `pass`: a later fail on the same tree withdraws an
/// earlier pass. A line that names both and is not JSON counts as no pass.
pub(crate) fn last_passed(lines: &str, subject: &str) -> bool {
    let on = format!(r#""subject":"{subject}""#);
    lines
        .lines()
        .rfind(|l| l.contains(r#""kind":"suite.run""#) && l.contains(&on))
        .and_then(json::parse)
        .is_some_and(|e| e.get("outcome").and_then(json::Value::as_str) == Some("pass"))
}

/// The repository's top, its scripts and the tree they run on — or why there
/// is no suite to run.
fn prepare(args: &[String]) -> Result<(PathBuf, Vec<String>, String), String> {
    if !args.is_empty() {
        return Err(USAGE.into());
    }
    let top = trace::toplevel().ok_or("suite: not inside a git repository")?;
    let scripts = scripts(&top.join("tests"))?;
    let tree = tree(&top)?;
    Ok((top, scripts, tree))
}

/// The names of the `*.sh` files directly in `dir`, in byte order — the set
/// and the order `for t in tests/*.sh` takes in the C locale.
fn scripts(dir: &Path) -> Result<Vec<String>, String> {
    let entries = fs::read_dir(dir).map_err(|_| "suite: no tests/ directory".to_string())?;
    let mut names: Vec<String> = entries
        .filter_map(Result::ok)
        .filter(|e| e.path().is_file())
        .filter_map(|e| e.file_name().into_string().ok())
        .filter(|n| n.ends_with(".sh") && !n.starts_with('.'))
        .collect();
    if names.is_empty() {
        return Err("suite: no *.sh script in tests/".into());
    }
    names.sort();
    Ok(names)
}

/// The tree of the working tree's content, written from a throwaway copy of
/// the index, so the checkout's own index is never touched.
fn tree(top: &Path) -> Result<String, String> {
    let at = top.to_string_lossy();
    let index = trace::git(&["-C", &at, "rev-parse", "--path-format=absolute", "--git-path", "index"])
        .ok_or("suite: git cannot name this checkout's index")?;
    let copy = PathBuf::from(format!("{index}.suite-{}", std::process::id()));
    let named = copy_index(Path::new(&index), &copy).and_then(|()| {
        git_on(top, &copy, &["add", "-A", "--", "."])?;
        git_on(top, &copy, &["write-tree"])
    });
    let _ = fs::remove_file(&copy);
    named
}

/// The index copied, or no copy at all where a repository has no index yet.
fn copy_index(index: &Path, copy: &Path) -> Result<(), String> {
    match fs::copy(index, copy) {
        Ok(_) => Ok(()),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(e) => Err(format!("suite: cannot copy the index: {e}")),
    }
}

/// One git command at the top against the index copy; its trimmed stdout.
fn git_on(top: &Path, index: &Path, args: &[&str]) -> Result<String, String> {
    let out = Command::new("git")
        .args(args)
        .current_dir(top)
        .env_remove("GIT_DIR")
        .env_remove("GIT_WORK_TREE")
        .env("GIT_INDEX_FILE", index)
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("suite: cannot run git: {e}"))?;
    if !out.status.success() {
        let why = String::from_utf8_lossy(&out.stderr);
        return Err(format!("suite: git {} could not name the tree: {}", args[0], why.lines().next().unwrap_or("")));
    }
    Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
}

/// Run one script and print its line; whether it passed.
fn run_one(top: &Path, name: &str) -> bool {
    let path = format!("tests/{name}");
    match Command::new("sh").arg(&path).current_dir(top).status() {
        Ok(s) if s.success() => {
            println!("pass {path}");
            true
        }
        Ok(s) => {
            println!("fail {path} (exit {})", code(s));
            false
        }
        Err(e) => {
            println!("fail {path} (exit 127)");
            eprintln!("suite: cannot run sh {path}: {e}");
            false
        }
    }
}

/// The status as a shell reports it: a signal is 128 and its number.
fn code(s: ExitStatus) -> i32 {
    s.code().unwrap_or_else(|| 128 + s.signal().unwrap_or(0))
}
