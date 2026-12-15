//! `agentic-sdlc gate check` — the mode switch every kit gate hands a change
//! it would block to (PRD-19 R1 to R6, the kit's ADR-0058).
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

use std::env;
use std::path::{Path, PathBuf};
use std::process::Command;

use crate::trace;

const USAGE: &str =
    "usage: agentic-sdlc gate check <gate> --subject <type:ref> --branch <name> --reason <cause> [--base <ref>]";
const POLICY: &str = "scripts/gates.config.sh";

#[derive(Debug, PartialEq)]
pub enum Mode {
    Off,
    Observe,
    Enforce,
}

struct Call {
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
    let top = toplevel();
    let mode = match read_mode(top.as_deref(), &call) {
        Ok(m) => m,
        Err(why) => {
            eprintln!("gate: {} runs enforce: {why}", call.gate);
            Mode::Enforce
        }
    };
    match mode {
        Mode::Off => 0,
        Mode::Observe => {
            emit(
                top.as_deref(),
                &[
                    "kind=gate.observe".into(),
                    format!("subject={}", call.subject),
                    "outcome=observed".into(),
                    format!("data.gate={}", call.gate),
                    format!("data.branch={}", call.branch),
                    format!("data.cause={}", call.cause),
                ],
            );
            0
        }
        Mode::Enforce => {
            emit(
                top.as_deref(),
                &[
                    "kind=gate.block".into(),
                    format!("subject={}", call.subject),
                    "outcome=blocked".into(),
                    format!("data.gate={}", call.gate),
                    format!("data.branch={}", call.branch),
                    format!("data.cause={}", call.cause),
                ],
            );
            eprintln!("gate: {} blocked {} on {}", call.gate, call.cause, call.branch);
            1
        }
    }
}

fn parse(args: &[String]) -> Result<Call, String> {
    let mut it = args.iter();
    let gate = it.next().ok_or(USAGE)?.clone();
    let (mut subject, mut branch, mut cause, mut base) = (None, None, None, None);
    while let Some(flag) = it.next() {
        let slot = match flag.as_str() {
            "--subject" => &mut subject,
            "--branch" => &mut branch,
            "--reason" => &mut cause,
            "--base" => &mut base,
            _ => return Err(USAGE.into()),
        };
        if slot.is_some() {
            return Err(format!("gate: {flag} given twice"));
        }
        *slot = Some(it.next().ok_or(USAGE)?.clone());
    }
    let (subject, branch, cause) = match (subject, branch, cause) {
        (Some(s), Some(b), Some(c)) => (s, b, c),
        _ => return Err(USAGE.into()),
    };
    if !gate_name_ok(&gate) {
        return Err(format!("gate: the gate '{gate}' is not a lowercase word ([a-z][a-z0-9-]*)"));
    }
    if !subject_ok(&subject) {
        return Err(format!("gate: the subject '{subject}' is not <type>:<reference>"));
    }
    if branch.is_empty() || branch.bytes().any(|b| !(b'!'..=b'~').contains(&b)) {
        return Err(format!("gate: the branch '{branch}' is empty or holds a space or a non-ASCII byte"));
    }
    let causes = causes();
    if !causes.iter().any(|c| *c == cause) {
        return Err(format!("gate: the cause '{cause}' is not one of {}", causes.join(" ")));
    }
    if base.as_deref() == Some("") {
        return Err("gate: --base names no ref".into());
    }
    Ok(Call { gate, subject, branch, cause, base })
}

fn gate_name_ok(g: &str) -> bool {
    let mut b = g.bytes();
    matches!(b.next(), Some(b'a'..=b'z')) && b.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
}

/// `<type>:<reference>` as the trace writes it: a lowercase type, a
/// non-empty reference with no space, quote or backslash.
fn subject_ok(s: &str) -> bool {
    match s.split_once(':') {
        Some((t, r)) => {
            !t.is_empty()
                && t.bytes().all(|c| c.is_ascii_lowercase())
                && !r.is_empty()
                && !r.contains([' ', '"', '\\'])
        }
        None => false,
    }
}

/// The closed causes: the trace's own `gate.block=cause:` shape row, as the
/// program was built — one list, never a copy.
pub fn causes() -> Vec<&'static str> {
    trace::table("TRACE_SHAPES")
        .split(' ')
        .find_map(|row| row.strip_prefix("gate.block=cause:"))
        .map(|alt| alt.split('|').collect())
        .unwrap_or_default()
}

/// The gate's policy variable: `GATE_` and its name upper-cased, `-` as `_`.
pub fn variable(gate: &str) -> String {
    format!("GATE_{}", gate.to_ascii_uppercase().replace('-', "_"))
}

/// A mode word, or why it is none.
pub fn mode_of(word: Option<&str>) -> Result<Mode, String> {
    match word {
        None => Ok(Mode::Off),
        Some("off") => Ok(Mode::Off),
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
    let out = Command::new("sh")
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
    let out = Command::new("sh")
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
        .find(|r| {
            Command::new("git")
                .args(["rev-parse", "--verify", "--quiet", &format!("{r}^{{commit}}")])
                .current_dir(top)
                .output()
                .map(|o| o.status.success())
                .unwrap_or(false)
        })
        .map(str::to_string)
}

fn toplevel() -> Option<PathBuf> {
    let out = Command::new("git").args(["rev-parse", "--show-toplevel"]).output().ok()?;
    out.status.success().then(|| PathBuf::from(String::from_utf8_lossy(&out.stdout).trim_end()))
}

/// One event through the checkout's `scripts/trace.sh`; its status is never
/// this command's (an emit is not load-bearing).
fn emit(top: Option<&Path>, fields: &[String]) {
    let Some(top) = top else { return };
    let writer = top.join("scripts/trace.sh");
    if !writer.is_file() {
        return;
    }
    let _ = Command::new("sh")
        .arg(&writer)
        .arg("emit")
        .args(fields)
        .current_dir(top)
        .stdout(std::process::Stdio::null())
        .status();
}
