//! `agentic-sdlc trace` — the decision trace, every subcommand of it (PRD-17
//! R21, the kit's ADR-0056; PRD-18 wave 2, T-119). `scripts/trace.sh` is a
//! forward to this command: its data tables and one line that runs it.
//!
//! This file is the WRITER, `trace emit`, which writes the event line, the
//! blob and the exit status the sh writer wrote. The readers, the run verbs
//! and the open-run registry are the modules under `trace/`.
//!
//! WHAT THE WRITER READS comes in a `Ctx`: the trace directory, the policy's
//! numbered types, factory ids and agent-types directory, the directory whose
//! `vocab.sh` and `agents.lib.sh` judge a severity, a surface and a spawn's
//! model, the session, run and parent, and the tables. Called through the
//! forward (`AGENTIC_SDLC_SCRIPT` set), `trace/sh.rs` builds it as `trace.sh`
//! did: the policy file read through the policy-file parser, the run stack,
//! the tables of the forwarding `trace.sh`. Called directly, `trace emit`
//! builds it from the environment, as the writer always has:
//!
//! - `TRACE_DIR` — the trace directory; empty or unset is the unconfigured
//!   no-op. A relative value resolves against the root checkout of the
//!   repository the caller stands in.
//! - `TRACE_NUMBERED_TYPES`, `TRACE_FACTORY_IDS`, `TRACE_AGENT_TYPES_DIR` —
//!   the policy's values (a relative agent-types directory resolves against
//!   the caller's checkout).
//! - `TRACE_SCRIPTS_DIR` — the checkers' directory; unset, the `scripts/` of
//!   the checkout the caller stands in. No checker there, and its rule is off.
//! - `TRACE_SESSION`, `TRACE_RUN`, `TRACE_PARENT` — the identity; a field on
//!   the line still wins.
//! - `TRACE_KINDS`, `TRACE_OUTCOMES`, `TRACE_SHAPES`, `TRACE_REQUIRED` — the
//!   tables, when set.
//!
//! THE TABLES nothing hands over are read from `scripts/trace.sh` as the
//! program was built: one table, never a copy to drift.

mod missing;
mod outcomes;
mod read;
mod record;
pub mod sh;

use crate::ere;
use std::env;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

static TRACE_SH: &str = include_str!("../scripts/trace.sh");

const USAGE: &str = "usage: agentic-sdlc trace emit kind=<kind> [subject=<type:ref>] [<field>=<value> …] [data.<key>=<value> …] [--blob <file>|-] [--dry-run]";

/// Why an emit stopped: a usage error, or a refusal said in one line. Both
/// are exit 2, the sh writer's caller error.
enum Stop {
    Usage,
    Die(String),
}

fn die<T>(why: impl Into<String>) -> Result<T, Stop> {
    Err(Stop::Die(why.into()))
}

/// `trace emit <argument…>`, called directly — the exit status. Its
/// context is the environment's.
pub fn emit(args: &[String]) -> u8 {
    match Policy::from_env() {
        Ok(policy) => emit_with(args, &policy),
        Err(stop) => said(stop),
    }
}

/// An emit with its context built — the exit status, a refusal said on
/// stderr.
pub fn emit_with(args: &[String], policy: &Policy) -> u8 {
    let mut staged = Staged(None);
    match run(args, policy, &mut staged) {
        Ok(()) => 0,
        Err(stop) => said(stop),
    }
}

fn said(stop: Stop) -> u8 {
    match stop {
        Stop::Usage => {
            eprintln!("{USAGE}");
            2
        }
        Stop::Die(why) => {
            eprintln!("x trace: {why}");
            2
        }
    }
}

/// The tables a line is held to, and the field lists, the cap and the
/// schema it is written with.
#[derive(Clone)]
pub struct Tables {
    pub kinds: String,
    pub outcomes: String,
    pub shapes: String,
    pub required: String,
    pub strings: String,
    pub tokens: String,
    pub cap: usize,
    pub schema: String,
    pub run_id_ere: String,
}

impl Tables {
    /// The tables of a `trace.sh` text, each one it does not carry the one
    /// the program was built with.
    pub fn from_text(text: &str) -> Tables {
        let get = |name: &str| table_in(text, name).map_or_else(|| table(name).to_string(), str::to_string);
        Tables {
            kinds: get("TRACE_KINDS"),
            outcomes: get("TRACE_OUTCOMES"),
            shapes: get("TRACE_SHAPES"),
            required: get("TRACE_REQUIRED"),
            strings: get("TRACE_STRING_FIELDS"),
            tokens: get("TRACE_TOKEN_FIELDS"),
            cap: get("TRACE_EVENT_CAP").parse().unwrap_or_else(|_| table("TRACE_EVENT_CAP").parse().expect("a number")),
            schema: get("TRACE_SCHEMA"),
            run_id_ere: get("TRACE_RUN_ID_ERE"),
        }
    }

    /// The four tables `trace.sh` once handed over through the environment,
    /// the environment's when set, the rest as the program was built.
    fn from_env() -> Tables {
        let mut t = Tables::from_text(TRACE_SH);
        let handed = |name: &str, slot: &mut String| {
            if let Some(v) = env::var(name).ok().filter(|v| !v.is_empty()) {
                *slot = v;
            }
        };
        handed("TRACE_KINDS", &mut t.kinds);
        handed("TRACE_OUTCOMES", &mut t.outcomes);
        handed("TRACE_SHAPES", &mut t.shapes);
        handed("TRACE_REQUIRED", &mut t.required);
        t
    }
}

/// The value of a text's first `NAME='…'` (or `NAME=…`) line.
fn table_in<'a>(text: &'a str, name: &str) -> Option<&'a str> {
    let prefix = format!("{name}=");
    text.lines()
        .find_map(|l| l.strip_prefix(&prefix))
        .map(|v| v.strip_prefix('\'').and_then(|v| v.strip_suffix('\'')).unwrap_or(v))
}

/// One table of `scripts/trace.sh` as the program was built: the value of
/// its `NAME='…'` (or `NAME=…`) assignment line, the first one at the start
/// of a line.
pub fn table(name: &str) -> &'static str {
    table_in(TRACE_SH, name).unwrap_or_else(|| panic!("scripts/trace.sh carries no {name} table"))
}

/// A payload staged for a blob, removed however the emit ends unless it was
/// landed in the store.
struct Staged(Option<PathBuf>);

impl Drop for Staged {
    fn drop(&mut self) {
        if let Some(p) = self.0.take() {
            let _ = fs::remove_file(p);
        }
    }
}

#[derive(Default)]
struct Line {
    kind: String,
    strings: Vec<(String, String)>,
    tokens: Vec<(String, String)>,
    data: Vec<(String, String)>,
    dlines: Vec<(String, String)>,
    outcome: String,
    subject: String,
    model: String,
    tier: String,
}

impl Line {
    fn field(&self, name: &str) -> &str {
        self.strings.iter().find(|(k, _)| k == name).map_or("", |(_, v)| v)
    }

    fn set(list: &mut Vec<(String, String)>, key: &str, value: String) {
        match list.iter_mut().find(|(k, _)| k == key) {
            Some(slot) => slot.1 = value,
            None => list.push((key.to_string(), value)),
        }
    }

    /// The last value a data key was given, or "".
    fn last(&self, key: &str) -> &str {
        self.dlines.iter().rev().find(|(k, _)| k == key).map_or("", |(_, v)| v)
    }
}

/// Take one `--blob` argument, in either spelling: refuse a second blob, and
/// a missing file (`None`, or the empty `--blob=`).
fn set_blob(slot: &mut Option<String>, src: Option<String>) -> Result<(), Stop> {
    if slot.is_some() {
        return die("one blob per event: a second --blob has nowhere to go");
    }
    let Some(src) = src else {
        return die("--blob needs a file, or - to read the payload from standard input");
    };
    *slot = Some(src);
    Ok(())
}

fn run(args: &[String], policy: &Policy, staged: &mut Staged) -> Result<(), Stop> {
    let string_fields: Vec<&str> = policy.tables.strings.split(' ').collect();
    let token_fields: Vec<&str> = policy.tables.tokens.split(' ').collect();
    let mut line = Line::default();
    let mut dry = false;
    let mut blob_src: Option<String> = None;

    let mut it = args.iter();
    while let Some(arg) = it.next() {
        if arg == "--dry-run" {
            dry = true;
        } else if arg == "--blob" {
            set_blob(&mut blob_src, it.next().cloned())?;
        } else if let Some(src) = arg.strip_prefix("--blob=") {
            set_blob(&mut blob_src, Some(src).filter(|s| !s.is_empty()).map(str::to_string))?;
        } else if arg.starts_with("--") {
            return Err(Stop::Usage);
        } else if let Some((key, val)) = arg.split_once('=') {
            take(&mut line, key, val, policy, &string_fields, &token_fields)?;
        } else {
            return Err(Stop::Usage);
        }
    }
    if line.kind.is_empty() {
        return die("emit needs kind=<kind>");
    }
    check(&mut line, policy)?;

    let root = policy.trace_dir.clone();

    // Identity, least specific last: a field given on the line stands, and
    // anything it left empty is the environment's answer.
    for f in ["session", "run", "parent"] {
        if !line.field(f).is_empty() {
            continue;
        }
        let v = policy.identity(f);
        if v.is_empty() {
            continue;
        }
        let esc = json_str(&v).ok_or_else(|| Stop::Die(format!("the {f} id carries a control character: '{v}'")))?;
        Line::set(&mut line.strings, f, esc);
    }

    // A blob is read only when something will come of it: a dry run needs
    // its name, an unconfigured emit nothing (ADR-0024 clause 4).
    let mut blob: Option<(String, u64)> = None;
    if let Some(src) = &blob_src {
        if dry {
            blob = Some(stage_blob(src, &env::temp_dir(), "trace-blob", staged)?);
        } else if let Some(root) = &root {
            let tmp = root.join("tmp");
            fs::create_dir_all(&tmp).map_err(|_| Stop::Die(format!("cannot create {}", tmp.display())))?;
            blob = Some(stage_blob(src, &tmp, "payload", staged)?);
        }
    }

    let now = now_secs();
    let mut out = format!(r#"{{"v":1,"ts":"{}","id":"{}","kind":"{}""#, stamp(now, true), run_id(now), line.kind);
    for f in &string_fields {
        let v = line.field(f);
        if !v.is_empty() {
            out.push_str(&format!(r#","{f}":"{v}""#));
        }
    }
    for f in &token_fields {
        if let Some((_, v)) = line.tokens.iter().find(|(k, _)| k == f) {
            out.push_str(&format!(r#","{f}":{v}"#));
        }
    }
    if let Some((hash, bytes)) = &blob {
        out.push_str(&format!(r#","blob":"{hash}","blob_bytes":{bytes}"#));
    }
    if !line.data.is_empty() {
        let body: Vec<String> = line.data.iter().map(|(k, v)| format!(r#""{k}":"{v}""#)).collect();
        out.push_str(&format!(r#","data":{{{}}}"#, body.join(",")));
    }
    out.push('}');

    // The cap is one write made checkable (ADR-0024 clause 5): over it, the
    // answer is a blob, never a truncated field and never two writes.
    let cap = policy.tables.cap;
    let bytes = out.len() + 1;
    if bytes > cap {
        return die(format!(
            "the event is {bytes} bytes and the cap is {cap}, so it would not be one write — move the payload into a blob: --blob <file> stores it once by content hash and the event carries the hash."
        ));
    }

    if dry {
        println!("{out}");
        return Ok(());
    }
    let Some(root) = root else {
        unconfigured_note();
        return Ok(());
    };
    if let Some((hash, _)) = &blob {
        store_blob(&root, hash, staged)?;
    }
    let events = root.join("events");
    fs::create_dir_all(&events).map_err(|_| Stop::Die(format!("cannot create {}", events.display())))?;
    write_schema(&root, &policy.tables.schema)?;
    let file = events.join(format!("{}.jsonl", &stamp(now, true)[..10]));
    let mut f = OpenOptions::new()
        .create(true)
        .append(true)
        .open(&file)
        .map_err(|_| Stop::Die(format!("cannot append to {}", file.display())))?;
    out.push('\n');
    f.write_all(out.as_bytes()).map_err(|_| Stop::Die(format!("cannot append to {}", file.display())))
}

/// One `<key>=<value>` argument, checked and kept, in the sh writer's order.
fn take(line: &mut Line, key: &str, val: &str, policy: &Policy, strings: &[&str], tokens: &[&str]) -> Result<(), Stop> {
    match key.strip_prefix("data.") {
        Some(sub) if !is_token(sub) => return die(format!("data key '{sub}' is not [a-z][a-z0-9_]*")),
        None if !is_token(key) => return die(format!("field name '{key}' is not [a-z][a-z0-9_]*")),
        _ => {}
    }
    if key == "kind" {
        if !is_kind(val, &policy.tables.kinds) {
            return die(format!("unknown kind '{val}' — the vocabulary is closed: {}", policy.tables.kinds));
        }
        line.kind = val.to_string();
    } else if let Some(sub) = key.strip_prefix("data.") {
        let Some(esc) = json_str(val) else {
            return die(format!(
                "data.{sub} carries a control character; a multi-line value is a blob, not a field, and --blob is a later slice."
            ));
        };
        line.data.push((sub.to_string(), esc));
        line.dlines.push((sub.to_string(), val.to_string()));
    } else if strings.contains(&key) {
        if key == "subject" && !val.is_empty() {
            if let Err(form) = policy.check_subject(val) {
                return die(format!("subject '{val}' is not {form}"));
            }
        }
        if key == "related" {
            for tok in val.split([' ', '\t', '\n']).filter(|t| !t.is_empty()) {
                if let Err(form) = policy.check_subject(tok) {
                    return die(format!("related token '{tok}' is not {form}"));
                }
            }
        }
        let Some(esc) = json_str(val) else {
            return die(format!(
                "{key} carries a control character; a multi-line value is a blob, not a field, and --blob is a later slice."
            ));
        };
        Line::set(&mut line.strings, key, esc);
        match key {
            "outcome" => line.outcome = val.to_string(),
            "model" => line.model = val.to_string(),
            "subject" => line.subject = val.to_string(),
            "tier" => line.tier = val.to_string(),
            _ => {}
        }
    } else if tokens.contains(&key) {
        if !plain_digits(val) {
            return die(format!("{key}='{val}' is not a JSON integer — digits only, no leading zero"));
        }
        Line::set(&mut line.tokens, key, val.to_string());
    } else if key == "blob" || key == "blob_bytes" {
        return die(format!(
            "{key} is set by --blob <file>, never as a field — a blob's name is git's hash of what was stored, not the caller's claim"
        ));
    } else {
        return die(format!("unknown field '{key}' — a free key belongs under data.<key>"));
    }
    Ok(())
}

/// The checks that wait for the whole line: the outcome, the shapes, the
/// required keys, a raise's severity, a ruling's surfaces, a spawn's model
/// and its tool list.
fn check(line: &mut Line, policy: &Policy) -> Result<(), Stop> {
    let kind = line.kind.clone();
    if !line.outcome.is_empty() {
        check_outcome(&kind, &line.outcome, &policy.tables.outcomes).or_else(die)?;
    }
    check_shapes(line, &policy.tables.shapes).or_else(die)?;
    check_required(line, &policy.tables.required)?;
    if kind == "finding.raise" {
        check_severity(line, policy).or_else(die)?;
    }
    if kind == "ruling" || kind == "review.verdict" {
        check_ruling(line, policy).or_else(die)?;
    }
    if kind == "spawn" {
        if !line.model.is_empty() {
            check_spawn_model(&line.model, policy).or_else(die)?;
        }
        // runtime/R30: a spawn carries the tool list of the agent type it ran as.
        let mut ty = line.last("agent_type").to_string();
        if !ty.is_empty() {
            if !is_agent_type(&ty) {
                return die(format!("data.agent_type '{ty}' is not [a-z][a-z0-9-]*"));
            }
        } else {
            ty = line.tier.clone();
        }
        // A spawn on another agent harness ran as no type of this one's.
        if !line.field("harness").is_empty() {
            ty.clear();
        }
        if !line.dlines.iter().any(|(k, _)| k == "tools") {
            line.data.push(("tools".into(), policy.agent_tools(&ty)));
        }
    }
    Ok(())
}

fn is_token(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b[0].is_ascii_lowercase() && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'_')
}

pub(crate) fn is_agent_type(s: &str) -> bool {
    let b = s.as_bytes();
    !b.is_empty() && b[0].is_ascii_lowercase() && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'-')
}

pub(crate) fn is_kind(v: &str, kinds: &str) -> bool {
    !v.is_empty() && !v.contains(' ') && kinds.split(' ').any(|k| k == v)
}

/// The kind's own outcome vocabulary, read from TRACE_OUTCOMES.
pub(crate) fn check_outcome(kind: &str, value: &str, outcomes: &str) -> Result<(), String> {
    let Some(words) = outcomes.split(' ').find_map(|e| e.strip_prefix(kind).and_then(|r| r.strip_prefix('='))) else {
        return Err(format!("{kind} has no row in TRACE_OUTCOMES — the table and the kind list have drifted"));
    };
    match words {
        "*" => {
            if is_agent_type(value) {
                Ok(())
            } else {
                Err(format!("{kind}: outcome '{value}' is not one word — {kind}'s outcome is open, held to [a-z][a-z0-9-]*"))
            }
        }
        "" => Err(format!("{kind}: outcome '{value}' — {kind} carries no outcome; drop it")),
        _ if !value.contains('|') && words.split('|').any(|w| w == value) => Ok(()),
        _ => Err(format!("{kind}: outcome '{value}' is not one of {}", words.replace('|', " "))),
    }
}

/// Every TRACE_SHAPES row for the kind, in order, the first refusal the answer.
fn check_shapes(line: &Line, shapes: &str) -> Result<(), String> {
    for row in shapes.split(' ') {
        let Some((head, rest)) = row.split_once('=') else { continue };
        let when = if head == line.kind {
            None
        } else if let Some(w) = head.strip_prefix(&line.kind).and_then(|h| h.strip_prefix('/')) {
            Some(w)
        } else {
            continue;
        };
        let Some((key, re)) = rest.split_once(':') else { continue };
        let mut said = String::new();
        if let Some(w) = when {
            if !shape_holds(w, line)? {
                continue;
            }
            let (field, cond) = w.split_once('~').unwrap_or((w, w));
            said = format!(" when {field} is {cond}");
        }
        let (key, required) = match key.strip_suffix('!') {
            Some(k) => (k, true),
            None => (key, false),
        };
        let mut seen = false;
        for (k, v) in &line.dlines {
            if k != key {
                continue;
            }
            seen = true;
            if !ere::matches(v, re) {
                return Err(format!("{}: data.{key} '{v}' is not {re}{said}", line.kind));
            }
        }
        if required && !seen {
            return Err(format!("{}: data.{key} is missing — required{said}, {re}", line.kind));
        }
    }
    Ok(())
}

/// A shape row's condition: the outcome, or any occurrence of the data key,
/// matches whole. A condition naming neither is a table error.
fn shape_holds(when: &str, line: &Line) -> Result<bool, String> {
    let (field, re) = when.split_once('~').unwrap_or((when, ""));
    if field == "outcome" {
        return Ok(!line.outcome.is_empty() && ere::matches(&line.outcome, re));
    }
    match field.strip_prefix("data.") {
        Some(k) => Ok(line.dlines.iter().any(|(dk, v)| dk == k && ere::matches(v, re))),
        None => Err(format!("TRACE_SHAPES: unknown condition '{when}' — a row's condition is outcome~ or data.<key>~")),
    }
}

/// Every TRACE_REQUIRED entry for the kind is on the line, non-empty.
fn check_required(line: &Line, required: &str) -> Result<(), Stop> {
    for entry in required.split(' ') {
        let Some(f) = entry.strip_prefix(&line.kind).and_then(|r| r.strip_prefix('=')) else { continue };
        let present = if f == "outcome" {
            !line.outcome.is_empty()
        } else if let Some(k) = f.strip_prefix("data.") {
            line.dlines.iter().any(|(dk, v)| dk == k && !v.is_empty())
        } else {
            return die(format!("TRACE_REQUIRED: '{entry}' names neither outcome nor a data key"));
        };
        if !present {
            return die(format!("{}: {f} is missing — every {} carries one (the kit's ADR-0034)", line.kind, line.kind));
        }
    }
    Ok(())
}

/// Every data.severity on a raise is a severity word the vocabulary checker
/// declares, asked of the checker itself.
fn check_severity(line: &Line, policy: &Policy) -> Result<(), String> {
    let Some(vocab) = policy.checker("vocab.sh") else { return Ok(()) };
    for (k, v) in &line.dlines {
        if k != "severity" {
            continue;
        }
        if v.chars().any(|c| c.is_ascii_whitespace() || c == '\x0b') {
            return Err(format!("finding.raise: data.severity '{v}' is not one word"));
        }
        if let Some(why) = refusal(&vocab, &format!("Severity: {v}")) {
            return Err(format!("finding.raise: data.severity — {}", why.strip_prefix("x vocab: ").unwrap_or(&why)));
        }
    }
    Ok(())
}

/// The checks a shape row cannot hold (ADR-0048 clause 7): a ruling's
/// subject is pr:#<N> and its surfaces vocabulary words; an Axis-2 verdict's
/// outward_items holds one entry per outward item, each surface a word.
fn check_ruling(line: &Line, policy: &Policy) -> Result<(), String> {
    let kind = &line.kind;
    let surfaces: Vec<String> = if kind == "ruling" {
        if !ere::matches(&line.subject, "pr:#[0-9]+") {
            return Err(format!("ruling: subject '{}' is not pr:#<N> — a ruling names the PR it rules on", line.subject));
        }
        line.dlines.iter().filter(|(k, _)| k == "surface").map(|(_, v)| v.clone()).collect()
    } else {
        let list = line.last("outward_items");
        if list.is_empty() {
            return Ok(());
        }
        let axis = line.last("axis");
        if axis != "2" {
            return Err(format!("review.verdict: data.outward_items sits on an Axis-2 verdict only, not data.axis '{axis}'"));
        }
        let outward = line.last("outward");
        let n = list.split(',').filter(|p| !p.is_empty()).count();
        if n.to_string() != outward {
            return Err(format!(
                "review.verdict: data.outward_items holds {n} entries, data.outward is '{outward}' — one entry per outward item"
            ));
        }
        list.split(',').map(|p| p.split_once(':').map_or(p, |(_, s)| s).to_string()).collect()
    };
    let Some(vocab) = policy.checker("vocab.sh") else { return Ok(()) };
    for word in surfaces.iter().flat_map(|s| s.split_ascii_whitespace()) {
        if let Some(why) = refusal(&vocab, &format!("Surface: {word}")) {
            return Err(format!("{kind}: surface — {}", why.strip_prefix("x vocab: ").unwrap_or(&why)));
        }
    }
    Ok(())
}

/// The checker's refusal of one `Field: value` line — its stderr, the
/// trailing newlines dropped — or None when it accepts the line.
fn refusal(vocab: &Path, line: &str) -> Option<String> {
    crate::vocab::refusal(vocab, line)
}

/// A spawn's present model is one id the agents policy maps, as the resolver
/// beside the trace lists them (`agents.lib.sh --ids`). No resolver: the rule
/// is off.
fn check_spawn_model(model: &str, policy: &Policy) -> Result<(), String> {
    let Some(resolver) = policy.checker("agents.lib.sh") else { return Ok(()) };
    let ask = || Command::new("sh").arg(&resolver).arg("--ids").env("AGENTS_TIER_QUIET", "1").output();
    let ids = match ask() {
        Ok(out) if out.status.success() => String::from_utf8_lossy(&out.stdout).trim_end_matches('\n').replace('\n', " "),
        other => {
            let err = other.map(|o| String::from_utf8_lossy(&o.stderr).replace('\n', " ")).unwrap_or_else(|e| e.to_string());
            return Err(format!(
                "spawn: model '{model}' cannot be judged — the resolver could not list the agents policy's model ids: {err}"
            ));
        }
    };
    if ids.is_empty() {
        return Err(format!(
            "spawn: model '{model}' — the agents policy maps no model, so the resolver printed nothing and the spawn inherited its session's model; an inherited spawn carries no model"
        ));
    }
    if !model.contains(' ') && ids.split(' ').any(|id| id == model) {
        return Ok(());
    }
    Err(format!(
        "spawn: model '{model}' is not a model id the agents policy maps ({}) — record the resolver's answer, sh scripts/agents.lib.sh <tier> [domain], never the spawn word",
        ids.strip_suffix(' ').unwrap_or(&ids)
    ))
}

/// An emit's context: the policy's values, the tables, the checkers'
/// directory and the identity.
pub struct Policy {
    pub tables: Tables,
    pub trace_dir: Option<PathBuf>,
    pub numbered: Vec<String>,
    pub factory: Vec<(String, String)>,
    pub agent_types: String,
    pub scripts: Option<PathBuf>,
    pub session: String,
    pub run: String,
    pub parent: String,
}

impl Policy {
    fn identity(&self, field: &str) -> &str {
        match field {
            "session" => &self.session,
            "run" => &self.run,
            _ => &self.parent,
        }
    }

    fn from_env() -> Result<Policy, Stop> {
        let var = |n: &str| env::var(n).unwrap_or_default();
        let (numbered, factory) = Policy::pairs(&var("TRACE_NUMBERED_TYPES"), &var("TRACE_FACTORY_IDS"), "in the environment")
            .map_err(Stop::Die)?;
        let dir = var("TRACE_DIR");
        let trace_dir = if dir.is_empty() {
            None
        } else if dir.starts_with('/') {
            Some(PathBuf::from(dir))
        } else {
            Some(root_checkout().join(dir))
        };
        let scripts = match env::var_os("TRACE_SCRIPTS_DIR").filter(|v| !v.is_empty()) {
            Some(d) => Some(PathBuf::from(d)),
            None => toplevel().map(|t| t.join("scripts")),
        };
        Ok(Policy {
            tables: Tables::from_env(),
            trace_dir,
            numbered,
            factory,
            agent_types: var("TRACE_AGENT_TYPES_DIR"),
            scripts,
            session: var("TRACE_SESSION"),
            run: var("TRACE_RUN"),
            parent: var("TRACE_PARENT"),
        })
    }

    /// The numbered types and the factory-id pairings, each word checked;
    /// a refusal names where the words came from.
    #[allow(clippy::type_complexity)]
    pub fn pairs(numbered: &str, factory_ids: &str, from: &str) -> Result<(Vec<String>, Vec<(String, String)>), String> {
        let numbered: Vec<String> = numbered.split_ascii_whitespace().map(str::to_string).collect();
        for w in &numbered {
            if !w.bytes().all(|b| b.is_ascii_lowercase()) {
                return Err(format!("TRACE_NUMBERED_TYPES word '{w}' {from} is not a lowercase type"));
            }
        }
        let mut factory = Vec::new();
        for w in factory_ids.split_ascii_whitespace() {
            let ok = w.split_once('=').filter(|(t, p)| {
                !t.is_empty()
                    && numbered.iter().any(|n| n == t)
                    && !p.is_empty()
                    && p.len() <= 8
                    && p.bytes().all(|b| b.is_ascii_uppercase())
            });
            let Some((t, p)) = ok else {
                return Err(format!(
                    "TRACE_FACTORY_IDS word '{w}' {from} is not <type>=<PREFIX> — a type TRACE_NUMBERED_TYPES names, then 1 to 8 uppercase letters"
                ));
            };
            factory.push((t.to_string(), p.to_string()));
        }
        Ok((numbered, factory))
    }

    fn checker(&self, name: &str) -> Option<PathBuf> {
        self.scripts.as_ref().map(|d| d.join(name)).filter(|p| p.is_file())
    }

    /// `<type>:<reference>`; a numbered type's reference `#<digits>`, or a
    /// paired factory id. Err carries the form the value should have taken.
    pub fn check_subject(&self, v: &str) -> Result<(), String> {
        let mut form = String::from("<type>:<reference>");
        if !subject_form(v) {
            return Err(form);
        }
        let Some((ty, rf)) = v.split_once(':') else { return Err(form) };
        if !self.numbered.iter().any(|n| n == ty) {
            return Ok(());
        }
        form = format!("{ty}:#<digits> (no leading zero)");
        if let Some(d) = rf.strip_prefix('#') {
            if plain_digits(d) {
                return Ok(());
            }
        }
        for (t, p) in &self.factory {
            if t != ty {
                continue;
            }
            form.push_str(&format!(" or {ty}:{p}-<digits> (2 to 6 digits, a leading zero only in the two-digit form)"));
            if rf.strip_prefix(p.as_str()).and_then(|r| r.strip_prefix('-')).is_some_and(factory_digits) {
                return Ok(());
            }
        }
        Err(form)
    }

    /// The agent type's tool list, from its file's front matter, or
    /// `undeclared`.
    fn agent_tools(&self, ty: &str) -> String {
        let undeclared = || "undeclared".to_string();
        if !is_agent_type(ty) || self.agent_types.is_empty() {
            return undeclared();
        }
        let dir = if self.agent_types.starts_with('/') {
            PathBuf::from(&self.agent_types)
        } else {
            toplevel().unwrap_or_else(|| PathBuf::from(".")).join(&self.agent_types)
        };
        let Ok(text) = fs::read_to_string(dir.join(format!("{ty}.md"))) else { return undeclared() };
        let mut lines = text.split('\n');
        if lines.next() != Some("---") {
            return undeclared();
        }
        for l in lines {
            if l.strip_prefix("---").is_some_and(|r| r.trim_start_matches(char::is_whitespace).is_empty()) {
                break;
            }
            if let Some(list) = l.strip_prefix("tools:") {
                let list: String = list.chars().filter(|c| !c.is_whitespace()).collect();
                return if ere::matches(&list, "[A-Za-z0-9_,*:.()-]+") { list } else { undeclared() };
            }
        }
        undeclared()
    }
}

/// Digits with no leading zero, `0` itself allowed.
fn plain_digits(d: &str) -> bool {
    crate::sibling::digits(d.as_bytes()) && !(d.len() > 1 && d.starts_with('0'))
}

/// A canonical factory id's number: 2 to 6 digits, a leading zero only in
/// the two-digit form.
pub(crate) fn factory_digits(d: &str) -> bool {
    let digits = d.bytes().all(|b| b.is_ascii_digit());
    match d.len() {
        2 => digits,
        3..=6 => digits && !d.starts_with('0'),
        _ => false,
    }
}

/// The JSON string body: backslash, quote and tab escaped; None for a value
/// carrying any other control character, a newline included.
pub fn json_str(v: &str) -> Option<String> {
    if v.chars().any(|c| (c < ' ' && c != '\t') || c == '\x7f') {
        return None;
    }
    Some(v.replace('\\', "\\\\").replace('"', "\\\"").replace('\t', "\\t"))
}

pub(crate) fn unconfigured_note() {
    if env::var("TRACE_QUIET").as_deref() != Ok("1") {
        eprintln!("!  trace: unconfigured — set TRACE_DIR in scripts/trace.config.sh to record decisions; nothing was written.");
    }
}

/// A subject's plain form, `<type>:<reference>`: a lowercase type, a colon,
/// then a non-empty reference with no space, quote or backslash. What a
/// numbered type adds is the policy's, checked by `Policy::check_subject`.
pub(crate) fn subject_form(v: &str) -> bool {
    if v.is_empty() || v.contains([' ', '"', '\\']) {
        return false;
    }
    match v.split_once(':') {
        Some((ty, rf)) => !rf.is_empty() && !ty.is_empty() && ty.bytes().all(|b| b.is_ascii_lowercase()),
        None => false,
    }
}

/// git asked from where the caller stands, with the repository-selection
/// variables a hook inherits scrubbed.
pub(crate) fn git(args: &[&str]) -> Option<String> {
    let out = Command::new("git").args(args).env_remove("GIT_DIR").env_remove("GIT_WORK_TREE").stderr(Stdio::null()).output().ok()?;
    let s = String::from_utf8(out.stdout).ok()?.trim_end_matches('\n').to_string();
    (out.status.success() && !s.is_empty()).then_some(s)
}

pub(crate) fn toplevel() -> Option<PathBuf> {
    git(&["rev-parse", "--show-toplevel"]).map(PathBuf::from)
}

/// The root checkout a relative TRACE_DIR resolves against: the parent of
/// git's common directory, or the current directory outside a repository.
fn root_checkout() -> PathBuf {
    git(&["rev-parse", "--path-format=absolute", "--git-common-dir"])
        .and_then(|d| Path::new(&d).parent().map(Path::to_path_buf))
        .unwrap_or_else(|| env::current_dir().unwrap_or_else(|_| PathBuf::from(".")))
}

/// Stage the payload, then name it by git's hash of the staged bytes — the
/// stored copy is what is hashed and counted, so the name is the content's.
fn stage_blob(src: &str, dir: &Path, prefix: &str, staged: &mut Staged) -> Result<(String, u64), Stop> {
    let (path, file) = mktemp(dir, prefix).map_err(|_| Stop::Die("cannot stage the payload".into()))?;
    staged.0 = Some(path.clone());
    fill_blob(src, &path, file)
}

/// The payload copied into its staged file: git's hash of it, and its bytes.
fn fill_blob(src: &str, path: &Path, mut file: File) -> Result<(String, u64), Stop> {
    if src == "-" {
        io::copy(&mut io::stdin().lock(), &mut file).map_err(|_| Stop::Die("cannot stage the payload arriving on standard input".into()))?;
    } else {
        if !Path::new(src).is_file() {
            return die(format!("--blob {src}: no such file"));
        }
        let mut input = File::open(src).map_err(|_| Stop::Die(format!("--blob {src}: cannot be read")))?;
        io::copy(&mut input, &mut file).map_err(|_| Stop::Die(format!("--blob {src}: cannot be read")))?;
    }
    drop(file);
    let hash = Command::new("git")
        .args(["hash-object", "--stdin"])
        .env_remove("GIT_DIR")
        .env_remove("GIT_WORK_TREE")
        .stdin(File::open(path).map_err(|_| Stop::Die("cannot stage the payload".into()))?)
        .stderr(Stdio::null())
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .filter(|h| !h.is_empty());
    let Some(hash) = hash else {
        return die("--blob: git could not hash the staged payload, and git's hash is the blob's name");
    };
    let bytes = fs::metadata(path).map(|m| m.len()).unwrap_or(0);
    Ok((hash, bytes))
}

/// Land the staged payload at blobs/<first two>/<hash>, once: a payload
/// already stored is left exactly as it is, and the landing is a rename.
fn store_blob(root: &Path, hash: &str, staged: &mut Staged) -> Result<(), Stop> {
    let dest = root.join("blobs").join(&hash[..2]).join(hash);
    if dest.is_file() {
        return Ok(());
    }
    let parent = dest.parent().expect("a blob path has a parent");
    fs::create_dir_all(parent).map_err(|_| Stop::Die(format!("cannot create the blob store under {}", root.display())))?;
    let src = staged.0.take().expect("a stored blob was staged");
    fs::rename(&src, &dest).map_err(|_| {
        staged.0 = Some(src);
        Stop::Die(format!("cannot move the payload into {}", dest.display()))
    })
}

/// The trace directory says which schema its lines are: written once, by
/// rename, and repaired when a first write left it naming nothing.
fn write_schema(root: &Path, schema: &str) -> Result<(), Stop> {
    let file = root.join("SCHEMA");
    if fs::read_to_string(&file).is_ok_and(|t| !t.lines().next().unwrap_or("").is_empty()) {
        return Ok(());
    }
    let cannot = || Stop::Die(format!("cannot write {}", file.display()));
    let (stage, mut f) = mktemp(root, "SCHEMA").map_err(|_| Stop::Die(format!("cannot stage {}", file.display())))?;
    let landed = writeln!(f, "{schema}").is_ok() && fs::rename(&stage, &file).is_ok();
    if !landed {
        let _ = fs::remove_file(&stage);
        return Err(cannot());
    }
    Ok(())
}

/// A new file `<dir>/<prefix>.XXXXXX`, created exclusively.
pub(crate) fn mktemp(dir: &Path, prefix: &str) -> io::Result<(PathBuf, File)> {
    for _ in 0..100 {
        let p = dir.join(format!("{prefix}.{}", &hex(random())[..6]));
        match OpenOptions::new().write(true).create_new(true).open(&p) {
            Ok(f) => return Ok((p, f)),
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(e) => return Err(e),
        }
    }
    Err(io::Error::other("no free name"))
}

pub(crate) fn random() -> u32 {
    let mut b = [0u8; 4];
    if File::open("/dev/urandom").and_then(|mut f| f.read_exact(&mut b)).is_ok() {
        return u32::from_be_bytes(b);
    }
    let n = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.subsec_nanos()).unwrap_or(0);
    n ^ std::process::id().rotate_left(16)
}

fn hex(n: u32) -> String {
    format!("{n:08x}")
}

pub(crate) fn now_secs() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

/// A run id: the UTC second, this process's id, eight hex digits — the shape
/// `trace.sh id` mints.
pub(crate) fn run_id(secs: u64) -> String {
    format!("{}-{}-{}", stamp(secs, false), std::process::id(), hex(random()))
}

/// A UTC second, `2026-12-14T17:09:22Z` (extended) or `20261214T170922Z`.
pub fn stamp(secs: u64, extended: bool) -> String {
    let (y, m, d) = civil(secs / 86_400);
    let t = secs % 86_400;
    let (hh, mm, ss) = (t / 3600, t % 3600 / 60, t % 60);
    if extended {
        format!("{y:04}-{m:02}-{d:02}T{hh:02}:{mm:02}:{ss:02}Z")
    } else {
        format!("{y:04}{m:02}{d:02}T{hh:02}{mm:02}{ss:02}Z")
    }
}

/// Days since 1970-01-01 to a proleptic Gregorian date (Howard Hinnant's
/// civil_from_days).
fn civil(days: u64) -> (u64, u64, u64) {
    let z = days + 719_468;
    let era = z / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + u64::from(m <= 2);
    (y, m, d)
}
