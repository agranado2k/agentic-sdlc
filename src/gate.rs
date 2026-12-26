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

use std::env;
use std::path::Path;
use std::process::Command;

use crate::{ere, json, trace};

const USAGE: &str =
    "usage: agentic-sdlc gate check <gate> --subject <type:ref> --branch <name> --reason <cause> [--base <ref>]";
const PASS_USAGE: &str = "usage: agentic-sdlc gate pass <gate> --subject <type:ref> --branch <name> [--base <ref>]";
/// The blocks in a row a gate refuses before its next attempt escapes.
const ESCAPE_AFTER: usize = 2;
const POLICY: &str = "scripts/gates.config.sh";

#[derive(Debug, PartialEq)]
pub enum Mode {
    Off,
    Observe,
    Enforce,
}

pub(crate) struct Call {
    gate: String,
    subject: String,
    branch: String,
    cause: String,
    base: Option<String>,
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
    let record = |kind: &str, outcome: &str, extra: &[String]| {
        let mut fields = fields(&call, kind, outcome);
        fields.push(format!("data.cause={}", call.cause));
        fields.extend_from_slice(extra);
        emit(top.as_deref(), &fields)
    };
    match mode(top.as_deref(), &call) {
        Mode::Off => 0,
        Mode::Observe => {
            record("gate.observe", "observed", &[]);
            0
        }
        Mode::Enforce => {
            let run = run_of_blocks(top.as_deref(), &call);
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
    if mode(top.as_deref(), &call) != Mode::Off && !run_of_blocks(top.as_deref(), &call).is_empty() {
        emit(top.as_deref(), &fields(&call, "gate.pass", "passed"));
    }
    0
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

/// The gate's mode at the base; a policy it cannot read is `enforce`, said.
fn mode(top: Option<&Path>, call: &Call) -> Mode {
    read_mode(top, call).unwrap_or_else(|why| {
        eprintln!("gate: {} runs enforce: {why}", call.gate);
        Mode::Enforce
    })
}

/// The ids of the gate's `gate.block` events on the branch since its last
/// `gate.pass` or `gate.escape` there, oldest first, from the checkout's
/// trace; none when the trace is unconfigured or unreadable.
fn run_of_blocks(top: Option<&Path>, call: &Call) -> Vec<String> {
    let Some(dir) = top.and_then(trace_dir) else { return Vec::new() };
    let Ok(entries) = std::fs::read_dir(dir.join("events")) else { return Vec::new() };
    let mut files: Vec<_> =
        entries.flatten().map(|e| e.path()).filter(|p| p.extension().is_some_and(|x| x == "jsonl")).collect();
    files.sort();
    let text: String = files.iter().filter_map(|f| std::fs::read_to_string(f).ok()).collect();
    run_in(&text, &call.gate, &call.branch)
}

/// The run of blocks in a trace's event lines, in the order written. A line
/// that names no gate kind is skipped unparsed: the trace grows with every
/// tool call, and a gate runs on each.
pub(crate) fn run_in(lines: &str, gate: &str, branch: &str) -> Vec<String> {
    let mut run = Vec::new();
    for event in lines.lines().filter(|l| l.contains(r#""kind":"gate."#)).filter_map(json::parse) {
        let data = event.get("data");
        let of = |k: &str| data.and_then(|d| d.get(k)).and_then(json::Value::as_str);
        if of("gate") != Some(gate) || of("branch") != Some(branch) {
            continue;
        }
        match event.get("kind").and_then(json::Value::as_str) {
            Some("gate.block") => run.extend(event.get("id").and_then(json::Value::as_str).map(str::to_string)),
            Some("gate.pass" | "gate.escape") => run.clear(),
            _ => {}
        }
    }
    run
}

/// The trace directory the checkout's `scripts/trace.sh dir` names, or none.
fn trace_dir(top: &Path) -> Option<std::path::PathBuf> {
    let writer = top.join("scripts/trace.sh");
    if !writer.is_file() {
        return None;
    }
    let out = scrubbed("sh").arg(&writer).arg("dir").current_dir(top).stderr(std::process::Stdio::null()).output().ok()?;
    let dir = String::from_utf8_lossy(&out.stdout).trim().to_string();
    (out.status.success() && !dir.is_empty()).then(|| dir.into())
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

/// The ERE the trace's `gate.block=<key>:` shape row holds a data key to, as
/// the program was built — one table, never a copy.
fn shape(key: &str) -> &'static str {
    let prefix = format!("gate.block={key}:");
    trace::table("TRACE_SHAPES").split(' ').find_map(|row| row.strip_prefix(prefix.as_str())).unwrap_or("")
}

fn shape_ok(key: &str, value: &str) -> bool {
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
    let base = match &call.base {
        Some(b) => b.clone(),
        None => default_base(top).ok_or("no base: no --base, no POLICY_BASE, and no origin/HEAD, main or master")?,
    };
    let reader = top.join("scripts/policy.sh");
    if !reader.is_file() {
        return Err("no policy reader at scripts/policy.sh".into());
    }
    let out = scrubbed("sh")
        .arg(&reader)
        .args(["read", POLICY, "--base", &base])
        .current_dir(top)
        .output()
        .map_err(|e| format!("cannot run the policy reader: {e}"))?;
    let said = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if !out.status.success() {
        let line = said.lines().next().unwrap_or("").to_string();
        return Err(if line.is_empty() { format!("the policy reader exited {}", out.status) } else { line });
    }
    mode_of(value(Path::new(&said), &variable(&call.gate))?.as_deref())
}

/// The policy copy's value for one variable, evaluated in a child sh as the
/// policy reader evaluates a shell judging file: `None` when it is unset.
fn value(copy: &Path, var: &str) -> Result<Option<String>, String> {
    let out = scrubbed("sh")
        .arg("-c")
        .arg(r#". "$1" >/dev/null 2>&1 || exit 3; eval "set -- \${$2+set} \"\${$2-}\""; printf '%s\n%s' "$1" "$2""#)
        .arg("sh")
        .arg(copy)
        .arg(var)
        .output()
        .map_err(|e| format!("cannot run sh: {e}"))?;
    if !out.status.success() {
        return Err(format!("the gates policy at the base cannot be sourced ({})", out.status));
    }
    let text = String::from_utf8_lossy(&out.stdout).to_string();
    let (set, val) = text.split_once('\n').unwrap_or((text.as_str(), ""));
    Ok((set == "set").then(|| val.to_string()))
}

/// POLICY_BASE, then origin/HEAD, then a local main, then master.
fn default_base(top: &Path) -> Option<String> {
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
