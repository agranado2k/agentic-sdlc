//! `agentic-sdlc evidence crap --base <ref>` — the CRAP half of the evidence
//! wrapper (PRD-20, T-157; evidence/R1, evidence/R3, evidence/R7; the kit's
//! ADR-0065).
//!
//! It scores the change from the merge base of `<ref>` and HEAD to HEAD with
//! crapper, prints one line per function touched, `<namespace>#<function> <score>`
//! with ` over` after a score above the threshold, then `crap: <outcome>`, and
//! records one `evidence.crap` on `commit:<head>`. The caller's own
//! uncommitted edits are no part of it: the event names a commit.
//!
//! THE LIMITS are the evidence policy's, `scripts/evidence.config.sh`, read as
//! `<ref>` has it through the policy reader and then read, never run
//! (`policy-values`' parser). One that cannot be read there, or whose
//! threshold or pin is out of shape, is one `fail-closed` line: nothing runs
//! and nothing is recorded.
//!
//! crapper's `--changed` TAKES NO BASE: it selects what `git status` lists as
//! added or modified. So the change is put before it as an uncommitted one, in
//! a throwaway worktree of HEAD whose index and HEAD are the merge base; the
//! caller's checkout is only read. Any `.metrics` the commit carries is
//! removed there first, so a result found after the run is the run's own.
//!
//! WHAT THE TOOL SAYS IS DATA. Its `.metrics/crap.edn` is read into three
//! closed fields, namespace, function and score; a name that is not one
//! printable word is shown as `?`, its score still judged. Its stdout is read
//! for one fixed line and its stderr is dropped; neither is shown.
//!
//! COVERAGE is crapper's to run, by the project's own `coverage` script for
//! JavaScript. A tree that changes JavaScript and has no `package.json` is
//! offered one in the throwaway worktree, holding that script alone: Node's
//! built-in coverage, written as LCOV (T-156). npm, pip, uv and cargo are
//! told to stay offline; nothing else is kept off the network.
//!
//! It scores WHOLE FILES and names no line, so the functions it scored are
//! narrowed here to those the change added or gave another text (`touched`;
//! ADR-0070); one that cannot be told is judged. With none left the run is a
//! `pass` whose last line and whose event's reason say so.
//!
//! Exit 0 `pass`, 1 `over`, 69 `unavailable` (crapper is not on PATH, or its
//! run gave no result that can be read), 2 a caller error, 3 a fail-closed
//! policy. Only 0 is a pass.

mod edn;
mod touched;

use std::collections::HashMap;
use std::fs;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicI32, Ordering};

use crate::requirement as req;
use crate::sibling::{self, s, Ran};
use crate::stamp::{on_path, Scratch};
use crate::{gate, policy, trace};
use edn::Value;
use touched::Touched;

const USAGE: &str = "usage: agentic-sdlc evidence crap --base <ref>";
const POLICY: &str = "scripts/evidence.config.sh";
const CRAPPER: &str = "https://github.com/unclebob/crapper";
/// Where crapper writes its result, under the root it runs in.
const METRICS: &str = ".metrics";
const RESULT: &str = ".metrics/crap.edn";
/// The one line of crapper's stdout that is read: it selected no file, so it
/// wrote no result.
const NOTHING_SELECTED: &[u8] = b"No source files to analyze.";
/// What a tree with no `package.json` is offered, no dependency in it.
const COVERAGE_PACKAGE: &str = r#"{"private":true,"scripts":{"coverage":"mkdir -p coverage && node --test --experimental-test-coverage --test-reporter=lcov --test-reporter-destination=coverage/lcov.info"}}
"#;
/// What keeps the package managers crapper may start off the network.
const OFFLINE: [(&str, &str); 4] =
    [("npm_config_offline", "true"), ("PIP_NO_INDEX", "1"), ("UV_OFFLINE", "1"), ("CARGO_NET_OFFLINE", "true")];
/// The longest name shown or recorded as the tool gave it.
const NAME_MAX: usize = 120;
/// What a name that cannot be shown is shown as.
const UNREAD: &str = "?";
/// The longest list of scores kept on the event's line; a longer one is its
/// blob, so the line stays one write (ADR-0024 clause 5).
const INLINE_MAX: usize = 2800;

const OVER: u8 = 1;
const CALLER: u8 = 2;
const CLOSED: u8 = 3;
const SIGKILL: std::ffi::c_int = 9;
/// EX_UNAVAILABLE.
const UNAVAILABLE: u8 = 69;

/// `evidence <argument…>` — the exit status.
pub fn run(args: &[String]) -> u8 {
    let [tool, flag, base] = args else { return refuse(USAGE) };
    if tool != "crap" || flag != "--base" {
        return refuse(USAGE);
    }
    // A hook hands its children the caller's repository and index by name.
    // Every git call below names its own, crapper's too.
    for name in ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_PREFIX"] {
        std::env::remove_var(name);
    }
    match Change::since(base) {
        Ok(change) => crap(&change),
        Err(why) => refuse(&format!("evidence: {why}")),
    }
}

fn refuse(why: &str) -> u8 {
    eprintln!("{why}");
    CALLER
}

/// What is scored: the commits after `base` up to `head`.
struct Change {
    top: PathBuf,
    head: String,
    /// The merge base: the named base may have moved on since the branch left.
    base: String,
    /// The commit the named base is at, where the policy is read.
    policy_at: String,
}

impl Change {
    fn since(named: &str) -> Result<Change, String> {
        let top = trace::toplevel().ok_or("not inside a git repository")?;
        let commit = |r: &str| sibling::commit(r.as_bytes()).ok_or_else(|| format!("'{r}' names no commit here"));
        let (head, policy_at) = (commit("HEAD")?, commit(named)?);
        let fork = sibling::git(&[b"merge-base", &policy_at, &head]);
        if !fork.ok() {
            return Err(format!("HEAD and '{named}' share no commit in this clone"));
        }
        Ok(Change { top, head: s(&head), base: s(&fork.text()), policy_at: s(&policy_at) })
    }
}

/// The evidence policy's values this run uses.
struct Limits {
    /// As the policy spells it, for the event.
    threshold: String,
    crapper_pin: String,
}

impl Limits {
    /// The policy as one commit has it, or the line that says why it cannot
    /// be read.
    fn at(top: &Path, commit: &str) -> Result<Limits, String> {
        let invalid = |what: &str| format!("fail-closed invalid {POLICY} ({what})");
        let copy = gate::policy_copy(top, commit, POLICY)?;
        let text = fs::read(copy).map_err(|_| format!("fail-closed unreadable {POLICY}"))?;
        let values = policy::parse(&text).map_err(|line| invalid(&format!("line {line} is no assignment")))?;
        let value = |name: &str, ok: fn(&str) -> bool| {
            let v = values.get(name).map(s).unwrap_or_default();
            if ok(&v) { Ok(v) } else { Err(invalid(name)) }
        };
        Ok(Limits {
            threshold: value("EVIDENCE_CRAP_THRESHOLD", is_score)?,
            crapper_pin: value("EVIDENCE_CRAPPER_PIN", is_commit_id)?,
        })
    }
}

/// A plain decimal, `31` or `3.1`: no sign, no exponent, no `nan`.
fn is_score(v: &str) -> bool {
    let digits = |p: &str| sibling::digits(p.as_bytes());
    match v.split_once('.') {
        Some((whole, part)) => digits(whole) && digits(part),
        None => digits(v),
    }
}

/// A full commit id: both tools have no tag, no release and no checksum, so
/// nothing shorter is a pin (T-156).
fn is_commit_id(v: &str) -> bool {
    v.len() == 40 && v.bytes().all(|c| matches!(c, b'0'..=b'9' | b'a'..=b'f'))
}

fn crap(change: &Change) -> u8 {
    let limits = match Limits::at(&change.top, &change.policy_at) {
        Ok(l) => l,
        Err(why) => {
            eprintln!("evidence: {why}");
            return CLOSED;
        }
    };
    if on_path("crapper").is_none() {
        eprintln!("{}", install_hint(&limits.crapper_pin));
        return unavailable(change, &limits, "crapper is not on PATH");
    }
    let scored = scores_of(change);
    if let Some(sig) = signalled() {
        return 128 + sig;
    }
    match scored {
        Ok(functions) => judged(change, &limits, &functions),
        Err(why) => unavailable(change, &limits, &why),
    }
}

/// The run that gave scores: its lines, its event and its exit status. Only
/// the functions the change touched are its.
fn judged(change: &Change, limits: &Limits, scored: &[Function]) -> u8 {
    let functions = touched_in(scored, &Touched::between(&change.base, &change.head));
    let over = functions.iter().filter(|f| f.is_over(&limits.threshold)).count();
    let (outcome, status) = if over == 0 { ("pass", 0) } else { ("over", OVER) };
    let scores: Vec<String> = functions.iter().map(|f| format!("{}={}", f.label(), f.score)).collect();
    let mut fields = event(change, limits, outcome);
    fields.push(format!("data.functions={}", functions.len()));
    fields.push(format!("data.over={over}"));
    let none = match (scored.is_empty(), functions.is_empty()) {
        (true, _) => Some("crapper scored no function"),
        (_, true) => Some("no function crapper scored was added or changed"),
        _ => None,
    };
    fields.extend(none.map(|why| format!("reason={why}")));
    record(change, fields, &scores.join(","));
    let line = |f: &Function| format!("{} {}{}\n", f.label(), f.score, if f.is_over(&limits.threshold) { " over" } else { "" });
    // After the event: a reader that closed the pipe early loses lines, never
    // the record or the exit status.
    let last = if none.is_some() { ", no function to judge" } else { "" };
    sibling::say_out(format!("{}crap: {outcome}{last}", functions.iter().map(|f| line(f)).collect::<String>()).as_bytes());
    status
}

/// The scored functions the change touched, in their order. Namesakes are
/// asked about together, in their own file where the namespace names one and
/// in every file where it does not. One whose name could not be read can be
/// matched with nothing, so it is touched.
fn touched_in<'a>(scored: &'a [Function], touched: &Touched) -> Vec<&'a Function> {
    let files: Vec<Option<&str>> = scored.iter().map(|f| touched.file_of(&f.namespace)).collect();
    let mut answers: HashMap<(&str, Option<&str>), bool> = HashMap::new();
    let mut is_touched = |f: &'a Function, file| {
        *answers.entry((f.name.as_str(), file)).or_insert_with(|| {
            let namesakes = scored.iter().zip(&files).filter(|(g, of)| g.name == f.name && (file.is_none() || **of == file)).count();
            f.name == UNREAD || touched.holds(&f.name, namesakes, file)
        })
    };
    scored.iter().zip(&files).filter(|(f, file)| is_touched(f, **file)).map(|(f, _)| f).collect()
}

/// No score was had, so the run is never a pass.
fn unavailable(change: &Change, limits: &Limits, why: &str) -> u8 {
    let mut fields = event(change, limits, "unavailable");
    fields.push(format!("reason={why}"));
    record(change, fields, "");
    eprintln!("evidence: no CRAP scores: {why}");
    sibling::say_out(b"crap: unavailable");
    UNAVAILABLE
}

/// The fields every `evidence.crap` carries.
fn event(change: &Change, limits: &Limits, outcome: &str) -> Vec<String> {
    vec![
        "kind=evidence.crap".into(),
        format!("subject=commit:{}", change.head),
        format!("outcome={outcome}"),
        format!("data.head={}", change.head),
        format!("data.base={}", change.base),
        format!("data.threshold={}", limits.threshold),
    ]
}

/// One event, its scores on the line or, past what a line holds, in its blob.
/// An emit is never load-bearing, so its status is not this run's.
fn record(change: &Change, mut fields: Vec<String>, scores: &str) {
    let mut blob = None;
    if trace::json_str(scores).is_some_and(|j| j.len() <= INLINE_MAX) {
        if !scores.is_empty() {
            fields.push(format!("data.scores={scores}"));
        }
    } else if let Some(dir) = Scratch::make("evidence-scores") {
        let file = dir.0.join("scores");
        if fs::write(&file, scores.replace(',', "\n") + "\n").is_ok() {
            fields.extend(["--blob".into(), file.to_string_lossy().into_owned()]);
        }
        blob = Some(dir);
    }
    gate::emit(Some(&change.top), &fields);
    drop(blob);
}

/// The command a person installs crapper with, at the base policy's pin. The
/// program never runs it.
fn install_hint(pin: &str) -> String {
    format!(
        "evidence: crapper is not on PATH. A person installs it at the version the evidence policy pins, then puts the directory on PATH and runs it there once, since its first run fetches its own dependencies:\n  \
         git clone {CRAPPER} ~/.local/share/crapper && git -C ~/.local/share/crapper checkout --detach {pin}"
    )
}

/// One function as crapper scored it.
#[derive(Debug, PartialEq)]
struct Function {
    namespace: String,
    name: String,
    score: String,
}

impl Function {
    fn label(&self) -> String {
        format!("{}#{}", self.namespace, self.name)
    }

    fn is_over(&self, threshold: &str) -> bool {
        let n = |v: &str| v.parse::<f64>().unwrap_or(f64::INFINITY);
        n(&self.score) > n(threshold)
    }
}

/// crapper's result as functions, in its order; `None` for anything that is
/// not one map whose `:entries` each hold a score.
fn functions_in(text: &str) -> Option<Vec<Function>> {
    let result = edn::parse(text)?;
    let Value::Vector(entries) = result.get("entries")? else { return None };
    entries
        .iter()
        .map(|e| {
            let Value::Number(score) = e.get("crap")? else { return None };
            let word = |key: &str, not: &[u8]| match e.get(key) {
                Some(Value::Text(t)) if is_word(t, not) => t.clone(),
                _ => UNREAD.into(),
            };
            is_score(score).then(|| Function { namespace: word("namespace", b",#"), name: word("name", b","), score: score.clone() })
        })
        .collect()
}

/// One printable ASCII word holding none of the separators: a function's name,
/// never a sentence.
fn is_word(v: &str, separators: &[u8]) -> bool {
    (1..=NAME_MAX).contains(&v.len()) && v.bytes().all(|c| c.is_ascii_graphic() && !separators.contains(&c))
}

/// The change scored in its throwaway worktree, or why it has no scores.
fn scores_of(change: &Change) -> Result<Vec<Function>, String> {
    req::on_terminating_signals(on_signal);
    let tree = Throwaway::of(change).ok_or("git could not make the throwaway worktree")?;
    let result = tree.path.join(RESULT);
    let _ = fs::remove_dir_all(tree.path.join(METRICS));
    if fs::symlink_metadata(&result).is_ok() {
        return Err("an earlier result could not be removed".into());
    }
    offer_coverage(&tree.path, change).map_err(|_| "the coverage script could not be written")?;
    let ran = crapper(&tree.path)?;
    if !ran.ok() {
        return Err(ran.code.map_or("crapper was killed".into(), |c| format!("crapper exited {c}")));
    }
    match fs::read_to_string(&result) {
        Ok(text) => functions_in(&text).ok_or_else(|| "crapper's result could not be read".into()),
        Err(_) if sibling::lines(&ran.out).iter().any(|l| l.trim_ascii_end() == NOTHING_SELECTED) => Ok(Vec::new()),
        Err(_) => Err("crapper left no result".into()),
    }
}

/// Node's built-in coverage offered to a tree that changes JavaScript and has
/// no `package.json` of its own: crapper would fetch a coverage tool instead.
fn offer_coverage(tree: &Path, change: &Change) -> std::io::Result<()> {
    let package = tree.join("package.json");
    let changed = sibling::changed_paths(change.base.as_bytes(), change.head.as_bytes());
    let script = |p: &Vec<u8>| [&b".js"[..], b".mjs", b".cjs"].iter().any(|end| p.ends_with(end));
    if fs::symlink_metadata(&package).is_ok() || !changed.iter().any(script) {
        return Ok(());
    }
    fs::write(package, COVERAGE_PACKAGE)
}

/// crapper over the files `git status` lists at `root`, its stderr dropped.
/// No `--threshold`: the score is judged here, so a non-zero exit is a run
/// that failed.
fn crapper(root: &Path) -> Result<Ran, String> {
    let cannot = |_| "crapper could not be started".to_string();
    let child = Command::new("crapper")
        .arg("--changed")
        .envs(OFFLINE)
        .current_dir(root)
        // A group of its own: a signal ends the coverage run it started too.
        .process_group(0)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(cannot)?;
    CHILD.store(child.id() as i32, Ordering::SeqCst);
    // A signal that came before the id was kept found no child to end.
    if signalled().is_some() {
        end_group(child.id() as i32, SIGKILL);
    }
    let done = child.wait_with_output().map_err(cannot);
    CHILD.store(0, Ordering::SeqCst);
    done.map(|o| Ran { code: o.status.code(), out: o.stdout, err: Vec::new() })
}

/// A detached worktree of the change's head whose index and HEAD are its
/// base, so the whole change reads as an uncommitted one. Gone when dropped.
struct Throwaway<'a> {
    top: &'a Path,
    path: PathBuf,
    _dir: Scratch,
}

impl<'a> Throwaway<'a> {
    fn of(change: &'a Change) -> Option<Throwaway<'a>> {
        let dir = Scratch::make("evidence")?;
        let tree = Throwaway { top: &change.top, path: dir.0.join("tree"), _dir: dir };
        let path = tree.path.as_os_str().as_encoded_bytes();
        let added = git_in(tree.top, &[b"worktree", b"add", b"--quiet", b"--detach", path, change.head.as_bytes()]);
        let moved = added.ok() && git_in(&tree.path, &[b"reset", b"--quiet", b"--mixed", change.base.as_bytes()]).ok();
        (moved && list_ignored(&tree.path)).then_some(tree)
    }
}

impl Drop for Throwaway<'_> {
    fn drop(&mut self) {
        git_in(self.top, &[b"worktree", b"remove", b"--force", self.path.as_os_str().as_encoded_bytes()]);
    }
}

/// A file the change adds and git ignores (one added with `--force`) is in no
/// `git status`, so crapper would skip it in silence: mark each as added.
fn list_ignored(tree: &Path) -> bool {
    let ignored = git_in(tree, &[b"ls-files", b"-z", b"--others", b"--ignored", b"--exclude-standard"]);
    let paths: Vec<&[u8]> = ignored.out.split(|&c| c == 0).filter(|p| !p.is_empty()).collect();
    let add: Vec<&[u8]> = [&b"--literal-pathspecs"[..], b"add", b"--force", b"--intent-to-add", b"--"].into_iter().chain(paths.iter().copied()).collect();
    ignored.ok() && (paths.is_empty() || git_in(tree, &add).ok())
}

/// A git command in one checkout, with no hook of the project's run by it.
fn git_in(dir: &Path, args: &[&[u8]]) -> Ran {
    let at: [&[u8]; 4] = [b"-C", dir.as_os_str().as_encoded_bytes(), b"-c", b"core.hooksPath=/dev/null"];
    sibling::git(&[&at, args].concat())
}

/// The signal received, and the crapper running: the handler records the one
/// and ends the other's group, and the way out removes the worktree.
static RECEIVED: AtomicI32 = AtomicI32::new(0);
static CHILD: AtomicI32 = AtomicI32::new(0);

extern "C" fn on_signal(sig: std::ffi::c_int) {
    RECEIVED.store(sig, Ordering::SeqCst);
    let child = CHILD.load(Ordering::SeqCst);
    if child > 0 {
        end_group(child, sig);
    }
}

/// Signal the process group a child of this process leads.
fn end_group(leader: i32, sig: std::ffi::c_int) {
    // SAFETY: kill(2) is async-signal-safe and takes any id; this one is this
    // process's own child's, not yet waited for.
    unsafe { req::kill(-leader, sig) };
}

fn signalled() -> Option<u8> {
    u8::try_from(RECEIVED.load(Ordering::SeqCst)).ok().filter(|&sig| sig != 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(fields: &str) -> Option<Vec<Function>> {
        functions_in(&format!("{{:entries [\n{{{fields}}}\n]}}"))
    }

    #[test]
    fn an_entry_is_read_into_three_closed_fields() {
        let read = entry(r#":name "place" :namespace "demo.Board" :complexity 3 :coverage 75.0 :crap 3.1 :note "free text""#);
        assert_eq!(read, Some(vec![Function { namespace: "demo.Board".into(), name: "place".into(), score: "3.1".into() }]));
    }

    #[test]
    fn a_name_that_is_no_word_is_shown_as_a_mark_and_its_score_kept() {
        for name in ["two words", "a,b", "", "line\\nbreak", "caf\u{e9}", &"x".repeat(NAME_MAX + 1)] {
            let read = entry(&format!(r#":name "{name}" :namespace "m" :crap 31"#)).unwrap();
            assert_eq!((read[0].label().as_str(), read[0].is_over("30")), ("m#?", true), "{name}");
        }
        assert_eq!(entry(":crap 2").unwrap()[0].label(), "?#?");
    }

    #[test]
    fn a_result_without_a_plain_score_is_no_result() {
        for bad in [":crap nil", ":crap \"30\"", ":crap ##NaN", ":crap -1", ":crap 1e9", ":name \"f\""] {
            assert_eq!(entry(bad), None, "{bad}");
        }
        for bad in ["", "{}", "{:entries {}}", "{:entries [1]}", "{:entries []} trailing", "{:entries [{:crap 1}"] {
            assert_eq!(functions_in(bad), None, "{bad}");
        }
        assert_eq!(functions_in("{:entries [\n]}\n"), Some(Vec::new()));
    }

    #[test]
    fn a_score_is_over_only_past_the_threshold() {
        let at = |score: &str| Function { namespace: "m".into(), name: "f".into(), score: score.into() };
        assert!(!at("30").is_over("30") && !at("30.0").is_over("30") && !at("9").is_over("30"));
        assert!(at("30.01").is_over("30") && at("31").is_over("30") && at("100").is_over("30"));
    }
}
