//! `agentic-sdlc gate check` — the mode switch every kit gate hands a change
//! it would block to (PRD-19 R1 to R6, the kit's ADR-0058) — and `gate pass`,
//! the call the same gate makes on a change it lets through (R7, R8).
//!
//! The gate's mode is its line in the gates policy, `scripts/gates.config.sh`,
//! read AS THE BASE HAS IT through the policy reader, `scripts/policy.sh`, of
//! the checkout the caller stands in — so no branch loosens the gate that
//! judges it. `off` lets the change through and records nothing; `observe`
//! lets it through and records one `gate.observe`; `enforce` refuses it,
//! exit 1, and records one `gate.block`. A readable policy with no line for
//! the gate is `off` (the gate is not adopted yet); a policy the reader
//! cannot give, a mode word outside the three, or no base at all is
//! `enforce`, said in one stderr line. The events are written through the
//! checkout's `scripts/trace.sh`, which reads the trace policy; an emit is
//! never load-bearing, so its status never reaches this command's.
//!
//! With no `--base`, the base is `POLICY_BASE`, then `origin/HEAD`, then a
//! local `main`, then `master` (operator ruling, 2026-12-15).
//!
//! The gate escape (R7, R8; ADR-0058 clause 8): in `enforce`, the switch
//! reads the gate's run of blocks on the branch from the trace — its
//! `gate.block` events since its last `gate.pass` or `gate.escape` there. With
//! two in the run, the third attempt is let through, exit 0, and records one
//! `gate.escape` naming both in place of a third block. `gate pass` records
//! one `gate.pass` only when a run of blocks stands, so a pass that ends none
//! writes nothing. The run is per clone's trace; an unconfigured trace holds
//! none, so nothing ever escapes there.
//!
//! The run is read from the trace directory THE BASE's trace policy names
//! (factory ticket T-228): an environment `TRACE_DIR` first, as the trace
//! script takes it; else the policy file `TRACE_CONFIG` names, or
//! `scripts/trace.config.sh` — read at the base through the policy reader
//! when it lies in the checkout, so a branch that points its trace policy at
//! forged blocks counts none of them. A trace policy the reader cannot give
//! is no run: a block stays a block.

use std::env;
use std::io::Read;
use std::path::{Component, Path, PathBuf};
use std::process::Command;

use crate::{ere, gate_standing, json, trace};

const USAGE: &str =
    "usage: agentic-sdlc gate check <gate> --subject <type:ref> --branch <name> --reason <cause> [--base <ref>]";
const PASS_USAGE: &str = "usage: agentic-sdlc gate pass <gate> --subject <type:ref> --branch <name> [--base <ref>]";
/// The blocks in a row a gate refuses before its next attempt escapes.
const ESCAPE_AFTER: usize = 2;
pub(crate) const POLICY: &str = "scripts/gates.config.sh";
/// The trace policy the trace script finds in a checkout when `TRACE_CONFIG`
/// names none.
const TRACE_POLICY: &str = "scripts/trace.config.sh";

#[derive(Debug, PartialEq)]
pub enum Mode {
    Off,
    Observe,
    Enforce,
}

pub(crate) struct Call {
    pub(crate) gate: String,
    pub(crate) subject: String,
    pub(crate) branch: String,
    pub(crate) cause: String,
    pub(crate) base: Option<String>,
}

/// `gate check <argument…>` — the exit status: 0 through, 1 blocked, 2 a
/// caller error.
pub fn check(args: &[String]) -> u8 {
    let call = match parse(args) {
        Ok(c) => c,
        Err(why) => {
            eprintln!("{why}");
            return 2;
        }
    };
    let top = trace::toplevel();
    let mode = mode(top.as_deref(), &call);
    would_block(top.as_deref(), &call, mode)
}

/// A change the gate would block, in the mode already read — the exit
/// status: 0 through, 1 blocked.
pub(crate) fn would_block(top: Option<&Path>, call: &Call, mode: Mode) -> u8 {
    let record = |kind: &str, outcome: &str, extra: &[String]| {
        let mut fields = fields(call, kind, outcome);
        fields.push(format!("data.cause={}", call.cause));
        fields.extend_from_slice(extra);
        emit(top, &fields)
    };
    match mode {
        Mode::Off => 0,
        Mode::Observe => {
            record("gate.observe", "observed", &[]);
            0
        }
        Mode::Enforce => {
            let run = run_of_blocks(top, call);
            // An escape is let through only once its record is written: an
            // unrecorded escape would leave the run standing, and every later
            // attempt would escape unrecorded too.
            let escape = |run: &[String]| {
                let blocks = run[run.len() - ESCAPE_AFTER..].join(",");
                record("gate.escape", "escaped", &[format!("data.blocks={blocks}")])
            };
            if run.len() >= ESCAPE_AFTER && escape(&run) {
                eprintln!("gate: {} escaped {} on {} after {ESCAPE_AFTER} blocks in a row", call.gate, call.cause, call.branch);
                return 0;
            }
            record("gate.block", "blocked", &[]);
            eprintln!("gate: {} blocked {} on {}", call.gate, call.cause, call.branch);
            1
        }
    }
}

/// `gate pass <argument…>` — always exit 0 but for a caller error, 2. A gate
/// not `off` records one `gate.pass` when its run of blocks on the branch
/// stands, ending it; otherwise nothing.
pub fn pass(args: &[String]) -> u8 {
    let call = match parse_pass(args) {
        Ok(c) => c,
        Err(why) => {
            eprintln!("{why}");
            return 2;
        }
    };
    let top = trace::toplevel();
    if mode(top.as_deref(), &call) != Mode::Off {
        passed(top.as_deref(), &call);
    }
    0
}

/// A change the gate, not `off`, lets through: one `gate.pass` when it ends a
/// run of blocks. Almost no change ends one, so the whole trace is read only
/// where the reading mark says a run stands (ADR-0069).
pub(crate) fn passed(top: Option<&Path>, call: &Call) {
    let stands = top.and_then(|t| trace_dir(t, call)).is_some_and(|d| gate_standing::stands(&d, &call.gate, &call.branch).unwrap_or(false));
    if stands && !run_of_blocks(top, call).is_empty() {
        emit(top, &fields(call, "gate.pass", "passed"));
    }
}

fn fields(call: &Call, kind: &str, outcome: &str) -> Vec<String> {
    vec![
        format!("kind={kind}"),
        format!("subject={}", call.subject),
        format!("outcome={outcome}"),
        format!("data.gate={}", call.gate),
        format!("data.branch={}", call.branch),
    ]
}

/// The branch the checkout at `dir` is on, for a gate's call.
pub(crate) fn branch_at(dir: &Path) -> String {
    branch(trace::git(&["-C", &dir.to_string_lossy(), "symbolic-ref", "--quiet", "--short", "HEAD"]))
}

/// The branch as the trace can hold it: each character outside printable
/// ASCII a `_`, so a block on such a branch is still recorded and counted.
/// `HEAD` where HEAD is detached.
pub(crate) fn branch(name: Option<String>) -> String {
    name.map_or_else(|| "HEAD".into(), |n| n.chars().map(|c| if c.is_ascii_graphic() { c } else { '_' }).collect())
}

/// The gate's mode at the base; a policy it cannot read is `enforce`, said.
pub(crate) fn mode(top: Option<&Path>, call: &Call) -> Mode {
    read_mode(top, call).unwrap_or_else(|why| {
        eprintln!("gate: {} runs enforce: {why}", call.gate);
        Mode::Enforce
    })
}

/// The ids of the gate's `gate.block` events on the branch since its last
/// `gate.pass` or `gate.escape` there, oldest first, from the trace the
/// base's trace policy names; none when that trace is unconfigured or
/// unreadable, or the policy cannot be read at the base.
fn run_of_blocks(top: Option<&Path>, call: &Call) -> Vec<String> {
    let Some(dir) = top.and_then(|t| trace_dir(t, call)) else { return Vec::new() };
    trace_lines(&dir).map_or_else(|_| Vec::new(), |lines| run_in(&lines, &call.gate, &call.branch))
}

/// A trace's event lines, in the order written; an error when any of its
/// event files cannot be read, so no caller judges on part of a trace. A file
/// cut off in its last line takes no line of the next file with it.
pub(crate) fn trace_lines(dir: &Path) -> std::io::Result<String> {
    let whole = |f: &PathBuf| {
        let mut bytes = Vec::new();
        open_events(f)?.read_to_end(&mut bytes)?;
        if bytes.last().is_some_and(|b| *b != b'\n') {
            bytes.push(b'\n');
        }
        Ok(String::from_utf8_lossy(&bytes).into_owned())
    };
    event_paths(&dir.join("events"))?.iter().map(whole).collect()
}

/// The event files of a trace's events directory, in the order written.
pub(crate) fn event_paths(events: &Path) -> std::io::Result<Vec<PathBuf>> {
    let entries = std::fs::read_dir(events)?.collect::<std::io::Result<Vec<_>>>()?;
    let mut files: Vec<_> = entries.iter().map(|e| e.path()).filter(|p| p.extension().is_some_and(|x| x == "jsonl")).collect();
    files.sort();
    Ok(files)
}

/// An event file opened for reading: the one place a gate opens any, so a
/// test can count them.
pub(crate) fn open_events(file: &Path) -> std::io::Result<std::fs::File> {
    #[cfg(test)]
    OPENED.with(|n| n.set(n.get() + 1));
    std::fs::File::open(file)
}

#[cfg(test)]
thread_local!(pub(crate) static OPENED: std::cell::Cell<usize> = const { std::cell::Cell::new(0) });

/// The gate events among a trace's lines, `None` for one that is not JSON. A
/// line that names no gate kind is skipped unparsed: the trace grows with
/// every tool call, and a gate runs on each.
pub(crate) fn gate_events(lines: &str) -> impl Iterator<Item = Option<json::Value>> + '_ {
    lines.lines().filter(|l| l.contains(r#""kind":"gate."#)).map(json::parse)
}

/// What an event does to its gate's run of blocks on its branch.
pub(crate) struct Turn<'a> {
    pub(crate) gate: &'a str,
    pub(crate) branch: &'a str,
    /// The id of a block, which the run gains; none for a pass or an escape,
    /// which end it.
    pub(crate) block: Option<&'a str>,
}

/// An event's turn, None for one that leaves every run as it was.
pub(crate) fn turn(event: &json::Value) -> Option<Turn<'_>> {
    fn of<'a>(v: &'a json::Value, key: &str) -> Option<&'a str> {
        v.get(key).and_then(json::Value::as_str)
    }
    let data = event.get("data")?;
    let block = match of(event, "kind")? {
        "gate.block" => Some(of(event, "id")?),
        "gate.pass" | "gate.escape" => None,
        _ => return None,
    };
    Some(Turn { gate: of(data, "gate")?, branch: of(data, "branch")?, block })
}

/// The run of blocks in a trace's event lines, in the order written.
pub(crate) fn run_in(lines: &str, gate: &str, branch: &str) -> Vec<String> {
    let mut run = Vec::new();
    for event in gate_events(lines).flatten() {
        match turn(&event).filter(|t| (t.gate, t.branch) == (gate, branch)) {
            Some(Turn { block: Some(id), .. }) => run.push(id.to_string()),
            Some(Turn { block: None, .. }) => run.clear(),
            None => {}
        }
    }
    run
}

/// The trace directory the run of blocks is read from, found as the trace
/// script finds it but never from the branch's working tree: the
/// environment's `TRACE_DIR`, else the trace policy's, read at the base. A
/// relative directory resolves against the root checkout, the parent of
/// git's common directory. None when the trace is off, or when the policy
/// cannot be read — the gate fails closed to no run.
pub(crate) fn trace_dir(top: &Path, call: &Call) -> Option<PathBuf> {
    let dir = match env::var_os("TRACE_DIR") {
        Some(d) => d.to_string_lossy().into_owned(),
        None => {
            let copy = match trace_policy(top)? {
                TracePolicy::InTree(rel) => policy_copy(top, &base_of(top, call).ok()?, &rel).ok()?,
                TracePolicy::Outside(path) => path,
            };
            value(&copy, "TRACE_DIR", "the trace policy").ok()??
        }
    };
    if dir.is_empty() {
        return None;
    }
    let dir = PathBuf::from(dir);
    if dir.is_absolute() {
        return Some(dir);
    }
    let common = trace::git(&["-C", &top.to_string_lossy(), "rev-parse", "--path-format=absolute", "--git-common-dir"])?;
    Some(Path::new(&common).parent()?.join(dir))
}

/// Where the trace policy lies: a path in the checkout, read only at the
/// base, or a file outside it that the caller's environment named.
#[derive(Debug, PartialEq)]
pub(crate) enum TracePolicy {
    InTree(String),
    Outside(PathBuf),
}

/// The trace policy `TRACE_CONFIG` names, or the checkout's default. A
/// named path counts as in the checkout when it lies under the toplevel by
/// its spelling or once resolved, so neither a symlink the branch commits
/// nor an alias of the toplevel turns a branch file into an outside one.
/// None for an outside path that names no file, as the trace script refuses
/// one.
pub(crate) fn trace_policy(top: &Path) -> Option<TracePolicy> {
    let Some(named) = env::var_os("TRACE_CONFIG").filter(|v| !v.is_empty()) else {
        return Some(TracePolicy::InTree(TRACE_POLICY.into()));
    };
    let cwd = env::current_dir().ok()?;
    let path = cwd.join(&named);
    let mut spellings = vec![lexical(&path)];
    spellings.extend(cwd.canonicalize().ok().map(|c| lexical(&c.join(&named))));
    spellings.extend(path.canonicalize().ok());
    let tops: Vec<PathBuf> = std::iter::once(top.to_path_buf()).chain(top.canonicalize().ok()).collect();
    in_tree(&spellings, &tops).or_else(|| path.is_file().then_some(TracePolicy::Outside(path)))
}

/// The first spelling under one of the toplevels, as a repository-relative
/// path with `/` separators.
pub(crate) fn in_tree(spellings: &[PathBuf], tops: &[PathBuf]) -> Option<TracePolicy> {
    spellings.iter().flat_map(|s| tops.iter().filter_map(move |t| s.strip_prefix(t).ok())).next().map(|rel| {
        TracePolicy::InTree(rel.components().map(|c| c.as_os_str().to_string_lossy()).collect::<Vec<_>>().join("/"))
    })
}

/// A path with its `.` and `..` components folded by spelling alone,
/// following no symlink.
pub(crate) fn lexical(path: &Path) -> PathBuf {
    let mut out = PathBuf::new();
    for c in path.components() {
        match c {
            Component::CurDir => {}
            Component::ParentDir => {
                out.pop();
            }
            other => out.push(other),
        }
    }
    out
}

pub(crate) fn parse(args: &[String]) -> Result<Call, String> {
    parse_with(args, true)
}

pub(crate) fn parse_pass(args: &[String]) -> Result<Call, String> {
    parse_with(args, false)
}

/// The arguments of `gate check` (with `--reason`) or `gate pass` (without).
fn parse_with(args: &[String], with_reason: bool) -> Result<Call, String> {
    let usage = if with_reason { USAGE } else { PASS_USAGE };
    let mut it = args.iter();
    let gate = it.next().ok_or(usage)?.clone();
    let (mut subject, mut branch, mut cause, mut base) = (None, None, None, None);
    while let Some(flag) = it.next() {
        let slot = match flag.as_str() {
            "--subject" => &mut subject,
            "--branch" => &mut branch,
            "--reason" if with_reason => &mut cause,
            "--base" => &mut base,
            _ => return Err(usage.into()),
        };
        if slot.is_some() {
            return Err(format!("gate: {flag} given twice"));
        }
        *slot = Some(it.next().ok_or(usage)?.clone());
    }
    if !with_reason {
        cause = Some(String::new());
    }
    let (subject, branch, cause) = match (subject, branch, cause) {
        (Some(s), Some(b), Some(c)) => (s, b, c),
        _ => return Err(usage.into()),
    };
    if !shape_ok("gate", &gate) {
        return Err(format!("gate: the gate '{gate}' is not {}", shape("gate")));
    }
    if !trace::subject_form(&subject) {
        return Err(format!("gate: the subject '{subject}' is not <type>:<reference>"));
    }
    if !shape_ok("branch", &branch) {
        return Err(format!("gate: the branch '{branch}' is not {}", shape("branch")));
    }
    let causes = causes();
    if with_reason && !causes.iter().any(|c| *c == cause) {
        return Err(format!("gate: the cause '{cause}' is not one of {}", causes.join(" ")));
    }
    if base.as_deref() == Some("") {
        return Err("gate: --base names no ref".into());
    }
    Ok(Call { gate, subject, branch, cause, base })
}

/// The shape a gate's own data keys are held to, its `gate.block` rows.
fn shape(key: &str) -> &'static str {
    shape_of("gate.block", key)
}

/// The ERE the trace's `<kind>=<key>:` shape row holds a data key to, as the
/// program was built — one table, never a copy; empty when it has none.
pub(crate) fn shape_of(kind: &str, key: &str) -> &'static str {
    let prefix = format!("{kind}={key}:");
    trace::table("TRACE_SHAPES").split(' ').find_map(|row| row.strip_prefix(prefix.as_str())).unwrap_or("")
}

pub(crate) fn shape_ok(key: &str, value: &str) -> bool {
    let ere = shape(key);
    !ere.is_empty() && ere::matches(value, ere)
}

/// The closed causes: the trace's own `gate.block=cause:` shape row, as the
/// program was built — one list, never a copy.
pub fn causes() -> Vec<&'static str> {
    shape("cause").split('|').filter(|c| !c.is_empty()).collect()
}

/// The gate's policy variable: `GATE_` and its name upper-cased, `-` as `_`.
pub fn variable(gate: &str) -> String {
    format!("GATE_{}", gate.to_ascii_uppercase().replace('-', "_"))
}

/// A mode word, or why it is none.
pub fn mode_of(word: Option<&str>) -> Result<Mode, String> {
    match word {
        None | Some("off") => Ok(Mode::Off),
        Some("observe") => Ok(Mode::Observe),
        Some("enforce") => Ok(Mode::Enforce),
        Some(w) => Err(format!("the gates policy names the mode '{w}', not off, observe or enforce")),
    }
}

fn read_mode(top: Option<&Path>, call: &Call) -> Result<Mode, String> {
    let top = top.ok_or("not inside a git repository")?;
    mode_at(top, &base_of(top, call)?, &call.gate)
}

/// The gate's mode in the gates policy as one ref has it, or why it has none.
pub(crate) fn mode_at(top: &Path, at: &str, gate: &str) -> Result<Mode, String> {
    let copy = policy_copy(top, at, POLICY)?;
    mode_of(value(&copy, &variable(gate), "the gates policy")?.as_deref())
}

/// The base the call judges at: its `--base`, else the default base.
pub(crate) fn base_of(top: &Path, call: &Call) -> Result<String, String> {
    match &call.base {
        Some(b) => Ok(b.clone()),
        None => default_base(top).ok_or_else(|| "no base: no --base, no POLICY_BASE, and no origin/HEAD, main or master".into()),
    }
}

/// The policy reader's copy of one judging file as the base has it, or the
/// reader's fail-closed line.
pub(crate) fn policy_copy(top: &Path, base: &str, path: &str) -> Result<PathBuf, String> {
    let reader = top.join("scripts/policy.sh");
    if !reader.is_file() {
        return Err("no policy reader at scripts/policy.sh".into());
    }
    let out = scrubbed("sh")
        .arg(&reader)
        .args(["read", path, "--base", base])
        .current_dir(top)
        .output()
        .map_err(|e| format!("cannot run the policy reader: {e}"))?;
    let said = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if !out.status.success() {
        let line = said.lines().next().unwrap_or("").to_string();
        return Err(if line.is_empty() { format!("the policy reader exited {}", out.status) } else { line });
    }
    Ok(PathBuf::from(said))
}

/// The policy copy's value for one variable, evaluated in a child sh as the
/// policy reader evaluates a shell judging file: `None` when it is unset.
fn value(copy: &Path, var: &str, what: &str) -> Result<Option<String>, String> {
    let out = scrubbed("sh")
        .arg("-c")
        .arg(r#". "$1" >/dev/null 2>&1 || exit 3; eval "set -- \${$2+set} \"\${$2-}\""; printf '%s\n%s' "$1" "$2""#)
        .arg("sh")
        .arg(copy)
        .arg(var)
        .output()
        .map_err(|e| format!("cannot run sh: {e}"))?;
    if !out.status.success() {
        return Err(format!("{what} at the base cannot be sourced ({})", out.status));
    }
    let text = String::from_utf8_lossy(&out.stdout).to_string();
    let (set, val) = text.split_once('\n').unwrap_or((text.as_str(), ""));
    Ok((set == "set").then(|| val.to_string()))
}

/// POLICY_BASE, then origin/HEAD, then a local main, then master.
pub(crate) fn default_base(top: &Path) -> Option<String> {
    if let Ok(b) = env::var("POLICY_BASE") {
        if !b.is_empty() {
            return Some(b);
        }
    }
    ["refs/remotes/origin/HEAD", "refs/heads/main", "refs/heads/master"]
        .into_iter()
        .find(|r| trace::git(&["-C", &top.to_string_lossy(), "rev-parse", "--verify", "--quiet", &format!("{r}^{{commit}}")]).is_some())
        .map(str::to_string)
}

/// A child command with the repository-selection variables a hook inherits
/// scrubbed, as the trace's own git calls are: the gate judges the checkout
/// it stands in, never a repository an inherited GIT_DIR names.
fn scrubbed(program: &str) -> Command {
    let mut cmd = Command::new(program);
    cmd.env_remove("GIT_DIR").env_remove("GIT_WORK_TREE");
    cmd
}

/// One event through the checkout's `scripts/trace.sh`: whether the writer
/// ran and succeeded. Its status is never this command's (an emit is not
/// load-bearing) — save for the escape, which is let through only when its
/// record was written.
pub(crate) fn emit(top: Option<&Path>, fields: &[String]) -> bool {
    let Some(top) = top else { return false };
    let writer = top.join("scripts/trace.sh");
    if !writer.is_file() {
        return false;
    }
    scrubbed("sh")
        .arg(&writer)
        .arg("emit")
        .args(fields)
        .current_dir(top)
        .stdout(std::process::Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

#[cfg(test)]
mod trace_policy_tests {
    use super::*;

    #[test]
    fn a_branch_the_trace_cannot_hold_is_spelled_in_ascii() {
        assert_eq!(branch(Some("feat/café".into())), "feat/caf_");
        assert_eq!(branch(None), "HEAD");
    }

    #[test]
    fn lexical_folds_dots_without_following_links() {
        assert_eq!(lexical(Path::new("/r/scripts/./d/../trace.kit.config.sh")), PathBuf::from("/r/scripts/trace.kit.config.sh"));
    }

    #[test]
    fn a_path_in_the_tree_by_spelling_stays_in_it_whatever_it_resolves_to() {
        // A branch-committed symlink resolves outside; the spelling keeps it in.
        let spellings = [PathBuf::from("/r/scripts/trace.kit.config.sh"), PathBuf::from("/tmp/forged.sh")];
        assert_eq!(
            in_tree(&spellings, &[PathBuf::from("/r")]),
            Some(TracePolicy::InTree("scripts/trace.kit.config.sh".into()))
        );
    }

    #[test]
    fn an_alias_of_the_toplevel_is_still_the_tree() {
        let spellings = [PathBuf::from("/alias/scripts/x.config.sh"), PathBuf::from("/real/scripts/x.config.sh")];
        let tops = [PathBuf::from("/alias-not"), PathBuf::from("/real")];
        assert_eq!(in_tree(&spellings, &tops), Some(TracePolicy::InTree("scripts/x.config.sh".into())));
    }

    #[test]
    fn a_path_outside_every_toplevel_is_none() {
        assert_eq!(in_tree(&[PathBuf::from("/tmp/p.sh")], &[PathBuf::from("/r")]), None);
    }
}
