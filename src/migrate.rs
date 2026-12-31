//! `agentic-sdlc update --migrate` — each release's migration, on a review
//! branch (distribution/R18, R19).
//!
//! `update` runs it through the program it has just put in its own place, so
//! the migrations that run are the new release's code and the shared layers
//! they copy are the ones the new program carries (`history.rs`). Run by
//! hand, it migrates the project up to this program's own release.
//!
//! On a new branch `kit-update/v<this program's version>`, for each release
//! after the project's, oldest first: the files that release changed — a
//! file it ships whose bytes or bits differ from the release before it —
//! are each checked against the copy the release before it shipped. Any
//! that differs is named, its difference shown, and the migration stops
//! with nothing written and nothing committed, the branch keeping the
//! migrations before it. Otherwise the changed files and VERSION, which
//! carries no project content, are written, the release's own step runs, and
//! the migration is committed on its own. A file a release leaves as it was
//! is never touched, edited or not.

use crate::history::{self, History, Release, Shipped};
use std::cmp::Ordering;
use std::fs;
use std::io::Write;
use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

/// A release's own changes beyond copying its shared layer, as code: none
/// yet. A release that needs one adds its arm here.
fn own_step(_version: &[u64], _root: &Path) -> Result<(), String> {
    Ok(())
}

pub fn run(mine: &str, carried: &[u8]) -> ExitCode {
    migrate(mine, carried).unwrap_or_else(|why| {
        eprintln!("agentic-sdlc update --migrate: {why}");
        ExitCode::FAILURE
    })
}

fn migrate(mine: &str, carried: &[u8]) -> Result<ExitCode, String> {
    let own = history::parse_version(mine).ok_or("this program names no version")?;
    let history = history::decode(carried)?;
    let root = toplevel()?;
    let project = project_release(&root)?;
    if history::compare(&project, &own) == Ordering::Equal {
        println!("this project is at v{mine}, this program's release — no migration to run");
        return Ok(ExitCode::SUCCESS);
    }
    if history::compare(&project, &own) == Ordering::Greater {
        return Err(format!("this project is at v{}, newer than this program's v{mine}", history::show(&project)));
    }
    let start = history.release(&project).ok_or_else(|| missing_release(&project))?;
    let steps: Vec<&Release> = history.releases.iter().filter(|r| history::compare(&r.version, &project).is_gt() && history::compare(&r.version, &own).is_le()).collect();
    if !git(&root, &["status", "--porcelain", "--untracked-files=no"])?.trim().is_empty() {
        return Err("this project has uncommitted changes — commit or stash them, then run agentic-sdlc update --migrate".into());
    }
    let branch = format!("kit-update/v{mine}");
    if git(&root, &["rev-parse", "-q", "--verify", &format!("refs/heads/{branch}")]).is_ok() {
        return Err(format!("the branch {branch} already exists — review or delete it, then run agentic-sdlc update --migrate"));
    }
    git(&root, &["checkout", "-q", "-b", &branch])?;
    println!("migrating this project from v{} to v{mine} on the branch {branch}", history::show(&project));

    let mut before = start;
    for release in steps {
        let shown = history::show(&release.version);
        let changed: Vec<&Shipped> = release.files.iter().filter(|f| before.file(&f.path) != Some(*f)).collect();
        let edited: Vec<(&Shipped, Option<&Shipped>)> = changed
            .iter()
            .map(|f| (*f, before.file(&f.path)))
            .filter(|(f, old)| {
                // VERSION carries no project content, so its bytes are never
                // checked; that it is a plain file inside the project is.
                if f.path == history::VERSION_FILE {
                    !plain_inside(&root, &f.path)
                } else {
                    !holds(&root, &history, *old, f)
                }
            })
            .collect();
        if !edited.is_empty() {
            println!(
                "\nstopped before v{shown}'s migration: this project edited {} the migration would overwrite",
                if edited.len() == 1 { "a shared-layer file" } else { "shared-layer files" }
            );
            for (file, old) in &edited {
                println!("\n{} differs from the copy v{} shipped:", file.path, history::show(&before.version));
                print!("{}", difference(&root, &history, *old, &file.path));
            }
            println!(
                "\nnothing of v{shown}'s migration was written or committed; you are on {branch}, which keeps the \
                 migrations before it. To go on: on your own branch, put back the copy the release shipped (keep \
                 your change to re-apply after the update), delete {branch}, then run agentic-sdlc update --migrate"
            );
            return Ok(ExitCode::FAILURE);
        }
        for file in &changed {
            write(&root, &history, file).map_err(|e| format!("cannot write {}: {e}", file.path))?;
        }
        own_step(&release.version, &root)?;
        let mut add = vec!["add", "--"];
        add.extend(changed.iter().map(|f| f.path.as_str()));
        git(&root, &add)?;
        let subject = format!("chore(kit): migrate the shared layer to v{shown}");
        git(&root, &["commit", "-q", "-m", &subject, "-m", "Verified-by: none"])?;
        println!("committed v{shown}'s migration");
        before = release;
    }
    println!("\nthe migrations are on the branch {branch} — review it, then merge it");
    Ok(ExitCode::SUCCESS)
}

/// The shared-layer release the project's VERSION names, read as the nudge
/// reads it: under its cap, a FIFO, a device or a huge file refused.
pub fn project_release(root: &Path) -> Result<Vec<u64>, String> {
    crate::nudge::shared_layer_at(root).ok_or_else(|| {
        "no project here — run update inside a project whose VERSION is a file naming its shared-layer version".into()
    })
}

/// `path` under `root` reaches its file through no symlinked directory, so a
/// write there stays inside the project.
fn no_linked_parent(root: &Path, path: &str) -> bool {
    let mut at = root.to_path_buf();
    let parts: Vec<&str> = path.split('/').collect();
    for part in &parts[..parts.len().saturating_sub(1)] {
        if part.is_empty() || *part == "." || *part == ".." {
            return false;
        }
        at.push(part);
        match fs::symlink_metadata(&at) {
            Ok(meta) if meta.file_type().is_symlink() => return false,
            _ => {}
        }
    }
    true
}

/// `path` under `root` is absent or a regular file, reached through no
/// symlinked directory: a write there stays inside the project.
pub fn plain_inside(root: &Path, path: &str) -> bool {
    no_linked_parent(root, path)
        && match fs::symlink_metadata(root.join(path)) {
            Ok(meta) => meta.is_file(),
            Err(_) => true,
        }
}

/// Why the carried history holds no copy of the project's release. From the
/// first release that ships the program on, the build read each release from
/// its tag, so a release missing is a tag the build's checkout lacked — as a
/// `cargo install --git … --tag` checkout lacks every tag but its own
/// (ADR-0059).
pub fn missing_release(project: &[u64]) -> String {
    let shown = history::show(project);
    if history::compare(project, &history::FIRST_PROGRAM_RELEASE).is_lt() {
        return format!(
            "this program carries no copy of v{shown}'s shared layer, so it cannot check what the project edited — nothing changed"
        );
    }
    format!(
        "this program was built from a checkout that held no tag v{shown}, so it carries no copy of v{shown}'s shared \
         layer and cannot check what the project edited — nothing changed. A program built with cargo install --git … \
         --tag carries its own release alone; install the ready-built program with install.sh, which carries every \
         release since v{}, and run agentic-sdlc update --migrate again",
        history::show(&history::FIRST_PROGRAM_RELEASE)
    )
}

/// The project's file at `file.path` is the copy `old` names (absent when
/// `old` is none), or already the copy `file` names; never a file reached
/// through a symlinked directory.
pub fn holds(root: &Path, history: &History, old: Option<&Shipped>, file: &Shipped) -> bool {
    if !no_linked_parent(root, &file.path) {
        return false;
    }
    let path = root.join(&file.path);
    let current = match fs::symlink_metadata(&path) {
        Ok(meta) if meta.is_file() => fs::read(&path).ok(),
        Ok(_) => return false,
        Err(_) => None,
    };
    let expected = old.and_then(|o| history.bytes(o));
    current.as_deref() == expected || current.as_deref() == history.bytes(file)
}

/// The project's file against the copy `old` names, as a unified diff:
/// `-` the release's lines, `+` the project's. The checkout is untrusted: a
/// path that is not a regular file is named and never read, git's output is
/// read under a cap, and its control characters are dropped, as update drops
/// them from release notes.
pub fn difference(root: &Path, history: &History, old: Option<&Shipped>, path: &str) -> String {
    let ours = root.join(path);
    let header = format!("--- the copy the release shipped\n+++ this project's {path}\n");
    let ours = match fs::symlink_metadata(&ours) {
        Ok(meta) if meta.is_file() && no_linked_parent(root, path) => ours,
        Ok(_) => return format!("{header}{path} is not a regular file inside the project\n"),
        Err(_) => PathBuf::from("/dev/null"),
    };
    let nanos = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_nanos());
    let name = format!("agentic-sdlc-migrate.{}.{nanos}", std::process::id());
    let copy = old
        .and_then(|o| history.bytes(o))
        .and_then(|bytes| PrivateCopy::create_in(&std::env::temp_dir(), &name, bytes).ok());
    let shipped = copy.as_ref().map_or_else(|| PathBuf::from("/dev/null"), |c| c.path().to_path_buf());
    let mut git = Command::new("git");
    git.args(["diff", "--no-index", "--no-color", "--no-ext-diff", "--"]).arg(&shipped).arg(&ours);
    let mut out = Vec::new();
    // git exits 1 when the two differ, so its status says nothing here; what
    // it printed within the cap is the difference.
    crate::update::copy_capped(git, DIFF_CAP, &mut out);
    drop(copy);
    let text = crate::update::printable(&String::from_utf8_lossy(&out));
    // git's own header names the scratch copy; the hunks are what matters.
    let hunks: String = text.lines().skip_while(|l| !l.starts_with("@@")).map(|l| format!("{l}\n")).collect();
    format!("{header}{hunks}")
}

/// The most of one file's difference a stop prints.
const DIFF_CAP: u64 = 1 << 20;

/// A release's copy of a file, written for `git diff` into a directory of
/// its own: created fresh with mode 0700, so a path planted in a shared
/// temporary directory is refused rather than followed, and the file inside
/// created exclusively. Removed, directory and all, when dropped.
pub struct PrivateCopy {
    dir: PathBuf,
    file: PathBuf,
}

impl PrivateCopy {
    pub fn create_in(parent: &Path, name: &str, bytes: &[u8]) -> std::io::Result<PrivateCopy> {
        let dir = parent.join(name);
        fs::DirBuilder::new().mode(0o700).create(&dir)?;
        let copy = PrivateCopy { file: dir.join("shipped"), dir };
        fs::OpenOptions::new().write(true).create_new(true).open(&copy.file)?.write_all(bytes)?;
        Ok(copy)
    }

    pub fn path(&self) -> &Path {
        &self.file
    }
}

impl Drop for PrivateCopy {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.dir);
    }
}

pub fn write(root: &Path, history: &History, file: &Shipped) -> std::io::Result<()> {
    if !plain_inside(root, &file.path) {
        return Err(std::io::Error::other("it is not a plain file inside the project"));
    }
    let path = root.join(&file.path);
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let bytes = history.bytes(file).ok_or_else(|| std::io::Error::other("no bytes carried"))?;
    let mut out = fs::File::create(&path)?;
    out.write_all(bytes)?;
    fs::set_permissions(&path, fs::Permissions::from_mode(file.mode))
}

fn toplevel() -> Result<PathBuf, String> {
    crate::trace::toplevel().ok_or_else(|| "not inside a git repository".into())
}

/// git run in `root`, with the repository-selection variables a hook
/// inherits scrubbed, as the trace's own git is.
pub fn git_command(root: &Path, args: &[&str]) -> Command {
    let mut cmd = Command::new("git");
    cmd.arg("-C").arg(root).args(args).env_remove("GIT_DIR").env_remove("GIT_WORK_TREE").stdin(Stdio::null());
    cmd
}

fn git(root: &Path, args: &[&str]) -> Result<String, String> {
    let out = git_command(root, args).output().map_err(|e| format!("cannot run git: {e}"))?;
    if !out.status.success() {
        return Err(format!("git {} failed: {}", args.join(" "), String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}
