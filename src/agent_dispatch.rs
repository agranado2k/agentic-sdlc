//! `agent-dispatch` — a capability tier run on the agent harness its mapping
//! names (PRD-18, T-125). The port of `scripts/agent-dispatch.sh`, whose file
//! is now its forward; its header is the interface, kept there.
//!
//! The tier policy is read through the policy-file parser, never run; the
//! tier resolver and the trace are the sh files beside the forward. The
//! operator's command template is still shell, evaluated by `sh`, and nothing
//! a caller or a ticket chose is spliced into it unchecked: the model id and
//! the scratch path are held to a whitelist first.

use crate::budget::{self, derive, number, policy_number, policy_value, refuse, whole_number, Budget, Cell, Hit, Mode, Rung};
use crate::guards::{self, print, say, Load, Policy};
use crate::requirement::{self as req, cat, chomp, env_nonempty, is_file, join, os, path, toplevel};
use crate::sibling::{self, digits, find, s};
use crate::stamp::code;
use crate::worker_prompt::{self as prompt, Header, Marker, Value};
use std::ffi::{OsStr, OsString};
use std::os::unix::ffi::OsStringExt;
use std::os::unix::process::CommandExt;
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant};

const EX_USAGE: u8 = 2;
/// No agent harness for this tier: the caller spawns it itself.
const IN_SESSION: u8 = 3;
/// This dispatch would nest past the policy's maximum depth.
const TOO_DEEP: u8 = 4;
/// The agent harness is not on PATH (EX_UNAVAILABLE).
const UNREACHABLE: u8 = 69;
/// The worker hit its budget (EX_OSERR).
const OVER_BUDGET: u8 = 71;
const TIMED_OUT: u8 = 124;

/// The deepest legitimate shape today: a planner that dispatches implementers
/// that dispatch reviewers.
const DEFAULT_MAX_DEPTH: &str = "3";
/// No dispatcher produces a depth near this many digits; past it is a mistake.
const DEPTH_MAX_DIGITS: usize = 9;
const DEFAULT_SWEEP_DAYS: &str = "1";
const SECONDS_PER_DAY: i64 = 86400;
/// Dispatch scratch is recognised, and swept, by this name.
const SCRATCH_PREFIX: &str = "agent-dispatch.";
/// Between the TERM and the KILL of a timed-out worker's tree.
const GRACE: Duration = Duration::from_secs(1);
const POLL: Duration = Duration::from_millis(50);

const SIGINT: i32 = 2;
const SIGQUIT: i32 = 3;
const SIGKILL: i32 = 9;
const SIGTERM: i32 = 15;

/// A step's value, or the exit status whose reason is already on stderr.
type Step<T> = Result<T, u8>;

/// The signals received, one bit each. The handler only records: the way out
/// writes the trace and removes the scratch, which no handler may do.
static RECEIVED: AtomicU32 = AtomicU32::new(0);

pub extern "C" fn on_signal(sig: std::ffi::c_int) {
    RECEIVED.fetch_or(1 << sig, Ordering::SeqCst);
}

/// The signal that ends this dispatch, when one came.
pub fn signalled() -> Option<u8> {
    let bits = RECEIVED.load(Ordering::SeqCst);
    (bits != 0).then(|| bits.trailing_zeros() as u8)
}

fn note(text: &str) {
    say(&[text.as_bytes()]);
}

fn usage(here: &[u8]) -> u8 {
    // The tier names are the resolver's, read from it rather than spelled.
    let tiers = req::filter("sh", &[b"-c", b". \"$1\" && agents_tier_names", b"sh", &join(here, "agents.lib.sh")], b"", &[]).1;
    note(&format!(
        "usage: agent-dispatch.sh <tier> [domain] (--prompt-file <path> | --prompt <text>)
                          [--set NAME=VALUE ...] [--timeout <seconds>]
                          [--budget-tasks <n>] [--budget-memory <MiB>] [--no-budget]
                          [--dry-run]
  tier is one of: {}
  --set      replace %%NAME%% in the prompt with VALUE. Repeatable.
  --set-file replace %%NAME%% with the CONTENTS of a file. For a value
             too large for a command line — a diff, say. Repeatable.
  --timeout  kill the worker after that many seconds and exit 124.
  --budget-tasks, --budget-memory
             replace the budget derived from this host — the task and
             memory ceilings on the worker's whole process tree.
  --no-budget
             run this one worker with no budget at all. Said out loud.
  --dry-run  print the agent harness, the model, the expanded command,
             the depth, the budget and the prompt; run nothing.",
        s(&chomp(tiers))
    ));
    EX_USAGE
}

/// The command line, its own mistakes refused.
#[derive(Default)]
struct Options {
    tier: Vec<u8>,
    domain: Vec<u8>,
    /// `--prompt-file`, empty when the prompt came as text.
    file: Vec<u8>,
    text: Vec<u8>,
    given: bool,
    markers: Vec<Marker>,
    timeout: Option<Vec<u8>>,
    budget: budget::Flags,
    dry_run: bool,
}

impl Options {
    fn parse(here: &[u8], args: &[Vec<u8>]) -> Step<Options> {
        let mut o = Options::default();
        let mut rest = args.iter();
        while let Some(a) = rest.next() {
            let mut value = |what: &str| rest.next().cloned().ok_or_else(|| refuse(&format!("{} needs {what}", s(a))));
            match a.as_slice() {
                b"--prompt-file" => (o.file, o.given) = (value("a path")?, true),
                b"--prompt" => (o.text, o.given) = (value("a value")?, true),
                b"--set" => {
                    let pair = value("NAME=VALUE")?;
                    let (name, v) = split_pair(&pair).ok_or_else(|| refuse(&format!("--set takes NAME=VALUE, got '{}'", s(&pair))))?;
                    o.mark(name, Value::Inline(v.to_vec()))?;
                }
                b"--set-file" => {
                    let pair = value("NAME=path")?;
                    let (name, file) = split_pair(&pair).ok_or_else(|| refuse(&format!("--set-file takes NAME=path, got '{}'", s(&pair))))?;
                    readable_value(file)?;
                    o.mark(name, Value::File(file.to_vec()))?;
                }
                b"--timeout" => {
                    let v = value("a number of seconds")?;
                    if !digits(&v) {
                        return Err(refuse(&format!("--timeout takes a whole number of seconds, got '{}'", s(&v))));
                    }
                    if v[0] == b'0' {
                        return Err(refuse("--timeout 0 is not a timeout. Omit the flag to run without one."));
                    }
                    o.timeout = Some(v);
                }
                b"--budget-tasks" => {
                    o.budget.tasks = value("a number of tasks")?;
                    whole_number("--budget-tasks", &o.budget.tasks)?;
                }
                b"--budget-memory" => {
                    o.budget.memory = value("a number of MiB")?;
                    whole_number("--budget-memory", &o.budget.memory)?;
                }
                b"--no-budget" => o.budget.off = true,
                b"--dry-run" => o.dry_run = true,
                _ if a.starts_with(b"--") => {
                    note(&format!("x dispatch: unknown option '{}'.", s(a)));
                    return Err(usage(here));
                }
                _ if o.tier.is_empty() => o.tier.clone_from(a),
                _ if o.domain.is_empty() => o.domain.clone_from(a),
                _ => {
                    note(&format!("x dispatch: unexpected argument '{}'.", s(a)));
                    return Err(usage(here));
                }
            }
        }
        if o.tier.is_empty() {
            return Err(usage(here));
        }
        Ok(o)
    }

    /// One marker: its name a shell name, given once — which of two values
    /// reached the worker must never depend on argument order.
    fn mark(&mut self, name: &[u8], value: Value) -> Step<()> {
        if !prompt::is_name(name) {
            return Err(refuse(&format!("a marker NAME must match [A-Za-z_][A-Za-z0-9_]*, got '{}'", s(name))));
        }
        if self.markers.iter().any(|m| m.name == name) {
            return Err(refuse(&format!("marker '{}' is set twice — a NAME may appear in one --set or --set-file only", s(name))));
        }
        self.markers.push(Marker { name: name.to_vec(), value });
        Ok(())
    }

    /// What the prompt and the budget flags may not be together, judged once
    /// the depth has been.
    fn check(&self) -> Step<()> {
        if !self.given {
            return Err(refuse("no prompt — pass --prompt-file or --prompt"));
        }
        if !self.file.is_empty() {
            let shown = s(&self.file);
            if !self.text.is_empty() {
                return Err(refuse("--prompt-file and --prompt are alternatives, not a pair"));
            }
            if !is_file(&self.file) {
                return Err(refuse(&format!("prompt file does not exist: {shown}")));
            }
            if std::fs::metadata(path(&self.file)).is_ok_and(|m| m.len() == 0) {
                return Err(refuse(&format!(
                    "prompt file is empty: {shown}\n   A worker given nothing to do will invent something to do."
                )));
            }
        }
        if self.budget.off && !(self.budget.tasks.is_empty() && self.budget.memory.is_empty()) {
            return Err(refuse("--no-budget and a --budget-* override contradict each other. Pick one."));
        }
        Ok(())
    }
}

/// `NAME=value` at its first `=`.
pub fn split_pair(pair: &[u8]) -> Option<(&[u8], &[u8])> {
    let at = pair.iter().position(|&c| c == b'=')?;
    Some((&pair[..at], &pair[at + 1..]))
}

/// A `--set-file` path that can be read, before anything runs.
fn readable_value(file: &[u8]) -> Step<()> {
    let why = match std::fs::metadata(path(file)) {
        Err(_) => "does not exist",
        Ok(m) if m.is_dir() => "is a directory",
        Ok(_) if !req::can(file, req::R_OK) => "is not readable",
        Ok(_) => return Ok(()),
    };
    Err(refuse(&format!("--set-file path {why}: {}", s(file))))
}

/// The tier policy where the resolver finds it — `AGENTS_CONFIG`, else the
/// kit's own beside or above the forward — read, never run. None there is no
/// refusal here: the resolver says so when it is asked.
pub fn tier_policy(here: &[u8]) -> Step<Policy> {
    let file = match env_nonempty("AGENTS_CONFIG") {
        Some(named) => Some(named).filter(|f| is_file(f)),
        None => toplevel(Some(here))
            .filter(|t| !t.is_empty())
            .map(|t| join(&t, "scripts/agents.config.sh"))
            .into_iter()
            .chain([join(here, "agents.config.sh")])
            .find(|f| is_file(f)),
    };
    match file.map(|f| guards::read_policy(&f)) {
        Some(Load::Loaded(p)) => Ok(p),
        Some(Load::Exit(status)) => Err(status),
        _ => Ok(Policy::default()),
    }
}

/// Where a tier runs: the agent harness and model the resolver gave, and the
/// policy's command and flag templates for it.
struct Crossing {
    harness: String,
    model: String,
    command: Vec<u8>,
    /// The filled model flag, empty when no model is mapped: omitting a
    /// parameter and passing "" are not the same request.
    flag: Vec<u8>,
}

/// Whether every byte is one this script will put into a shell command. A
/// value outside the set is refused, never escaped.
fn plain(v: &[u8], more: &[u8]) -> bool {
    v.iter().all(|c| c.is_ascii_alphanumeric() || more.contains(c))
}

/// Every occurrence of a template's `{word}` replaced.
fn substitute(template: &[u8], word: &[u8], with: &[u8]) -> Vec<u8> {
    let (mut out, mut rest) = (Vec::new(), template);
    while let Some(at) = find(rest, word) {
        out.extend_from_slice(&rest[..at]);
        out.extend_from_slice(with);
        rest = &rest[at + word.len()..];
    }
    out.extend_from_slice(rest);
    out
}

/// The command's own name: its first word past any leading `VAR=value`.
fn program_of(command: &[u8]) -> &[u8] {
    let mut rest = command;
    loop {
        let end = rest.iter().position(|&c| c == b' ');
        let word = &rest[..end.unwrap_or(rest.len())];
        match end {
            Some(e) if word.iter().skip(1).any(|&c| c == b'=') && word[0] != b'=' => rest = &rest[e + 1..],
            _ => return word,
        }
    }
}

/// The spawn's record in the decision trace (ADR-0008): never load-bearing,
/// so a missing or failing trace changes no status. This process's own
/// environment is never written, so every event is this dispatch's, whatever
/// identity the worker is handed.
struct Trace {
    live: bool,
    /// The run opened for the worker, this dispatch's to close.
    run: Vec<u8>,
    run_open: bool,
    /// The spawn is on disk and its end is not.
    pair_open: bool,
}

const TRACE: &str = "trace.sh";

impl Trace {
    fn new(dry_run: bool) -> Trace {
        let live = !dry_run && sibling::tool(TRACE).is_file();
        Trace { live, run: Vec::new(), run_open: false, pair_open: false }
    }

    fn call(&self, args: &[&[u8]]) -> sibling::Ran {
        sibling::sh_out(TRACE, args, &[("TRACE_QUIET", OsStr::new("1"))])
    }

    /// Write one event; false when a signal killed the writer, as a Ctrl-C
    /// that reaches the whole process group does.
    fn emit(&self, fields: &[Vec<u8>]) -> bool {
        if !self.live {
            return true;
        }
        let args: Vec<&[u8]> = [&b"emit"[..]].into_iter().chain(fields.iter().map(Vec::as_slice)).collect();
        self.call(&args).code.is_some()
    }

    /// Open the worker's run. The trace is this process's own child, since
    /// the registry takes its caller as the process the run lives as long as.
    fn begin(&mut self) {
        if !self.live {
            return;
        }
        let begun = self.call(&[b"begin", b"--detached", b"agent-dispatch"]);
        (self.run, self.run_open) = (begun.text(), begun.ok() && !begun.text().is_empty());
        if !self.run_open {
            // A refused begin opened nothing to close; the pair still needs a
            // subject, and the trace still mints one.
            let id = sibling::sh(TRACE, &[b"id"], &[], None);
            self.run = if id.ok() { id.text() } else { Vec::new() };
        }
    }

    fn end_run(&mut self, status: u8) {
        if std::mem::take(&mut self.run_open) {
            let outcome: &[u8] = if status == 0 { b"outcome=ok" } else { b"outcome=stopped" };
            self.call(&[b"end", &self.run, outcome, format!("reason=the dispatch exited {status}").as_bytes()]);
        }
    }

    /// The run the worker's belongs under: this process's, else the one an
    /// emit from here would stamp, read off the checkout's run stack.
    fn dispatching_run(&self) -> Vec<u8> {
        if let Some(own) = std::env::var_os("TRACE_RUN") {
            return own.into_vec();
        }
        if !self.live {
            return Vec::new();
        }
        let current = sibling::sh(TRACE, &[b"current"], &[("TRACE_QUIET", OsStr::new("1"))], None).out;
        current.split(|&c| c == b' ' || c == b'\n').next().unwrap_or_default().to_vec()
    }
}

/// `key=value`, for the trace.
pub fn field(key: &str, value: impl AsRef<[u8]>) -> Vec<u8> {
    cat(&[key.as_bytes(), b"=", value.as_ref()])
}

/// How a spawn, or its end, is recorded: the trace's own words.
#[derive(Clone, Copy)]
enum Outcome {
    Dispatched,
    Refused,
    Ok,
    Fail,
    Timeout,
    Budget,
    Unreachable,
}

impl Outcome {
    /// The event kind this outcome is a verdict on, and its word there.
    fn event(self) -> (&'static str, &'static str) {
        match self {
            Outcome::Dispatched => ("spawn", "dispatched"),
            Outcome::Refused => ("spawn", "refused"),
            Outcome::Ok => ("spawn.end", "ok"),
            Outcome::Fail => ("spawn.end", "fail"),
            Outcome::Timeout => ("spawn.end", "timeout"),
            Outcome::Budget => ("spawn.end", "budget"),
            Outcome::Unreachable => ("spawn.end", "unreachable"),
        }
    }
    fn field(self) -> Vec<u8> {
        field("outcome", self.event().1)
    }
}

/// How a run under the watchdog ended.
enum Ended {
    Worker(u8),
    TimedOut,
    Signalled,
}

/// One dispatch: what it was asked, and what it must close on its way out.
struct Dispatch {
    here: Vec<u8>,
    o: Options,
    trace: Trace,
    scratch: Option<Vec<u8>>,
    /// The rung a started worker ran under.
    ran_under: Option<Rung>,
    /// The signal that took the way out.
    ended_by: Option<u8>,
}

/// `agentic-sdlc agent-dispatch …`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    // The resolver and the trace run beside the forward, never from the
    // current directory, which may be an untrusted checkout.
    let here = match req::forward_dir("agent-dispatch") {
        Ok(d) => d,
        Err(status) => return status,
    };
    if !is_file(&join(&here, "agents.lib.sh")) {
        return refuse(&format!("cannot find agents.lib.sh in {}", s(&here)));
    }
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    let o = match Options::parse(&here, &args) {
        Ok(o) => o,
        Err(status) => return status,
    };
    let trace = Trace::new(o.dry_run);
    let mut d = Dispatch { here, o, trace, scratch: None, ran_under: None, ended_by: None };
    let status = d.dispatch().unwrap_or_else(|status| status);
    d.leave(status)
}

impl Dispatch {
    fn dispatch(&mut self) -> Step<u8> {
        let depth = env_nonempty("AGENT_DISPATCH_DEPTH").unwrap_or_else(|| b"1".to_vec());
        whole_number("AGENT_DISPATCH_DEPTH (set by the dispatcher that spawned this worker; unset or empty means depth 1)", &depth)?;
        // Every policy value's shape is judged before the dispatch does
        // anything, so a typo is refused the same way on every path.
        let policy = tier_policy(&self.here)?;
        let max_depth = policy_number(&policy, "AGENT_DISPATCH_MAX_DEPTH", DEFAULT_MAX_DEPTH)?;
        let sweep_days = policy_number(&policy, "AGENT_DISPATCH_SWEEP_DAYS", DEFAULT_SWEEP_DAYS)?;
        let keep_prompt = policy_value(&policy, "AGENT_DISPATCH_TRACE_PROMPT");
        if !(keep_prompt.is_empty() || keep_prompt == b"1") {
            return Err(refuse(&format!(
                "AGENT_DISPATCH_TRACE_PROMPT takes 1, or nothing at all, and '{}' is
   neither. It is the switch in your agents config that keeps each worker prompt in the
   trace as a blob; leave it out to keep prompts out of the trace.",
                s(&keep_prompt)
            )));
        }
        self.hold_depth(&depth, &max_depth)?;
        self.o.check()?;
        let Some(c) = self.resolve(&policy)? else { return Ok(IN_SESSION) };

        // From here a signal ends the dispatch through `leave`, its scratch
        // removed and its pair closed; before, there is neither.
        req::on_terminating_signals(on_signal);
        let staged = self.stage(&sweep_days)?;
        let command = substitute(&substitute(&c.command, b"{model_flag}", &c.flag), b"{prompt_file}", &cat(&[b"'", &staged, b"'"]));
        let spawn = self.spawn_event(&c, &depth, &staged, &keep_prompt);

        // Judged before the budget: a crossing nobody can reach is not made
        // reachable by one, and a bad budget value must not hide it.
        let program = program_of(&command);
        if !can_run(program) {
            self.say_unreachable(&c, program);
            self.record_spawn(spawn)?;
            self.close(UNREACHABLE, Some(Outcome::Unreachable));
            return Ok(UNREACHABLE);
        }
        let b = derive(&self.o.budget, &policy)?;
        // Only now can nothing end this dispatch without an end of its own.
        self.record_spawn(spawn)?;
        if self.o.dry_run {
            self.show(&c, &command, (&depth, &max_depth), &b, &staged)?;
            return Ok(0);
        }
        let model = if c.model.is_empty() { "<default>" } else { &c.model };
        note(&format!("i  dispatch: tier '{}' -> agent harness '{}', model '{model}'", s(&self.o.tier), c.harness));
        let env = self.worker_env(&depth, &b);
        self.checkpoint()?;
        announce(&b, self.o.budget.off);
        self.work(&c, &command, &staged, &b, &env)
    }

    /// The way out: scratch gone, and a signal's status over any other.
    fn leave(&mut self, status: u8) -> u8 {
        self.cleanup();
        match self.ended_by.or_else(signalled) {
            Some(sig) => 128 + sig,
            None => status,
        }
    }

    fn cleanup(&mut self) {
        if let Some(dir) = self.scratch.take() {
            let _ = Command::new("rm").arg("-rf").arg(os(&dir)).stdin(Stdio::null()).status();
        }
    }

    /// A signal that came ends the dispatch here: the scratch removed, then
    /// the pair or the worker's run closed with the signal's own status.
    fn checkpoint(&mut self) -> Step<()> {
        let Some(sig) = signalled() else { return Ok(()) };
        self.ended_by = Some(sig);
        self.cleanup();
        let status = 128 + sig;
        if self.trace.pair_open {
            self.close(status, None);
        } else {
            self.trace.end_run(status);
        }
        Err(status)
    }

    /// Refuse a dispatch past the maximum before anything is resolved: in the
    /// runaway case every process spent past here is one the host has lost.
    fn hold_depth(&self, depth: &[u8], max: &[u8]) -> Step<()> {
        for (name, v) in [("AGENT_DISPATCH_DEPTH", depth), ("AGENT_DISPATCH_MAX_DEPTH", max)] {
            if v.len() > DEPTH_MAX_DIGITS {
                return Err(refuse(&format!("{name} is past what a depth can be (at most {DEPTH_MAX_DIGITS} digits), got '{}'", s(v))));
            }
        }
        if number(depth) <= number(max) {
            return Ok(());
        }
        let (depth, max) = (s(depth), s(max));
        // Read, more often than not, by the refused worker: it says what a
        // worker does with it, never how to lift the ceiling.
        note(&format!(
            "x dispatch: refusing to nest — this dispatch would run at depth {depth} and the maximum is {max}.
   The maximum is AGENT_DISPATCH_MAX_DEPTH in the agents policy file, and it is the
   operator's to change. A worker that sees this must stop and report it."
        ));
        self.trace.emit(&[
            field("kind", "spawn"),
            field("tier", &self.o.tier),
            field("domain", &self.o.domain),
            Outcome::Refused.field(),
            field("reason", format!("this dispatch would run at depth {depth} and the maximum is {max}")),
            field("data.depth", &depth),
            field("data.max_depth", &max),
        ]);
        Err(TOO_DEEP)
    }

    /// Where the tier runs, or `None` when it names no agent harness: the
    /// model is then on stdout and the spawn is the caller's.
    fn resolve(&self, policy: &Policy) -> Step<Option<Crossing>> {
        let ask = |what: &[u8], env: &[(&str, &OsStr)]| {
            let mut args = vec![what, self.o.tier.as_slice()];
            if !self.o.domain.is_empty() {
                args.push(&self.o.domain);
            }
            let r = sibling::sh_out("agents.lib.sh", &args, env);
            if r.ok() {
                Ok(r.text())
            } else {
                Err(r.code.map_or(EX_USAGE, |c| c as u8))
            }
        };
        // Asked quietly first: the second call says all the operator needs.
        let harness = s(&ask(b"--harness", &[("AGENTS_TIER_QUIET", OsStr::new("1"))])?);
        let model = ask(b"--model", &[])?;
        if harness.is_empty() {
            note(&format!("i  dispatch: tier '{}' names no agent harness — spawn it in your own session, as before.", s(&self.o.tier)));
            print_line(&model);
            return Ok(None);
        }
        let upper = harness.to_uppercase().replace('-', "_");
        let command = policy_value(policy, &format!("AGENT_HARNESS_{upper}_CMD"));
        let flag = policy_value(policy, &format!("AGENT_HARNESS_{upper}_MODEL_FLAG"));
        if command.is_empty() {
            return Err(refuse(&format!(
                "agent harness '{harness}' has no AGENT_HARNESS_{upper}_CMD in your agents config.
   The tier mapping names an agent harness the config never says how to invoke.
   Add it beside the tier mapping, e.g.
     AGENT_HARNESS_{upper}_CMD='{harness} ... {{model_flag}} < {{prompt_file}}'"
            )));
        }
        // The template is evaluated and the model id goes into it, so this
        // whitelist is a boundary: an id outside it would be run.
        let shown = s(&model);
        if !model.is_empty() && !(model[0].is_ascii_alphanumeric() && plain(&model, b"._:/-")) {
            return Err(refuse(&format!(
                "model id '{shown}' contains a character this script will not interpolate.
   Allowed: letters, digits, and . _ - : /
   The command template is eval'd, so an id outside that set is refused rather
   than escaped."
            )));
        }
        if !model.is_empty() && flag.is_empty() {
            return Err(refuse(&format!(
                "agent harness '{harness}' maps a model but has no AGENT_HARNESS_{upper}_MODEL_FLAG.
   Without it there is nowhere to put '{shown}'. Add it beside the command, e.g.
     AGENT_HARNESS_{upper}_MODEL_FLAG='--model {{model}}'"
            )));
        }
        let flag = if model.is_empty() { Vec::new() } else { substitute(&flag, b"{model}", &model) };
        Ok(Some(Crossing { harness, model: shown, command, flag }))
    }

    /// The prompt in a file this dispatch made: the caller's path is data,
    /// and only a staged path is ever put into the command.
    fn stage(&mut self, sweep_days: &[u8]) -> Step<Vec<u8>> {
        let root = env_nonempty("TMPDIR").unwrap_or_else(|| b"/tmp".to_vec());
        let shown = s(&root);
        if !plain(&root, b"._/-") {
            return Err(refuse(&format!(
                "the temp location '{shown}' contains a character this script will not
   interpolate into a command. TMPDIR is the usual cause — point it somewhere
   made of letters, digits and . _ - / and run again."
            )));
        }
        let days = number(sweep_days).unwrap_or(i64::MAX);
        if let Some(t) = &self.o.timeout {
            // A later dispatch would sweep this one's scratch mid-run.
            if number(t).unwrap_or(i64::MAX) / SECONDS_PER_DAY >= days {
                return Err(refuse(&format!(
                    "--timeout {}s reaches the sweep age of {days} day(s).
   A later dispatch on this host would sweep this one's scratch while its
   worker still runs. Raise AGENT_DISPATCH_SWEEP_DAYS in your agents config,
   or shorten the timeout.",
                    s(t)
                )));
            }
        }
        if !self.o.dry_run {
            sweep(&root, days);
        }
        let made = Command::new("mktemp")
            .args([os(b"-d"), os(&cat(&[&root, b"/", SCRATCH_PREFIX.as_bytes(), b"XXXXXX"]))])
            .stdin(Stdio::null())
            .stderr(Stdio::inherit())
            .output();
        let Some(dir) = made.ok().filter(|m| m.status.success()).map(|m| chomp(m.stdout)) else {
            return Err(refuse(&format!("cannot create a scratch directory under {shown}")));
        };
        self.scratch = Some(dir.clone());
        let staged = join(&dir, "prompt.md");
        let text = self.assemble()?;
        if std::fs::write(path(&staged), &text).is_err() {
            return Err(refuse(&format!("cannot stage the prompt under {}", s(&dir))));
        }
        let left = prompt::unfilled(&text);
        if !left.is_empty() {
            // Said, not refused: a prompt may discuss the syntax itself.
            note("!  dispatch: the prompt still carries unfilled markers:");
            for m in req::lines(&left) {
                say(&[b"     ", m]);
            }
        }
        Ok(staged)
    }

    /// The prompt as the worker reads it: its header stripped, then filled.
    fn assemble(&self) -> Step<Vec<u8>> {
        let mut text = if self.o.file.is_empty() {
            cat(&[&self.o.text, b"\n"])
        } else {
            std::fs::read(path(&self.o.file)).map_err(|_| refuse(&format!("cannot read the prompt file: {}", s(&self.o.file))))?
        };
        match prompt::header(&text) {
            Header::Absent => {}
            Header::Unclosed => note(
                "!  dispatch: the prompt opens with '<!--' and never closes it on a line of
   its own. Leaving the header in rather than sending an empty prompt.",
            ),
            Header::Stripped(body) if body.is_empty() => {
                return Err(refuse(
                    "the prompt is empty after its editor header was stripped.
   A worker given nothing to do will invent something to do.",
                ));
            }
            Header::Stripped(body) => text = body,
        }
        if self.o.markers.is_empty() {
            return Ok(text);
        }
        let mut pairs = Vec::new();
        for m in &self.o.markers {
            let value = match &m.value {
                Value::Inline(v) => v.clone(),
                Value::File(f) => prompt::file_value(&std::fs::read(path(f)).map_err(|_| {
                    refuse("substituting markers failed — a --set-file may be unreadable or too large for memory")
                })?),
            };
            pairs.push((m.name.clone(), value));
        }
        Ok(prompt::fill(&text, &pairs))
    }

    /// The spawn's fields but its subject, the run it opens. The prompt's
    /// size is a fact worth one; the prompt itself, the largest and most
    /// private payload here, is a blob only when the policy asked.
    fn spawn_event(&self, c: &Crossing, depth: &[u8], staged: &[u8], keep_prompt: &[u8]) -> Vec<Vec<u8>> {
        let bytes = std::fs::metadata(path(staged)).map_or(0, |m| m.len());
        let mut fields = vec![
            field("tier", &self.o.tier),
            field("domain", &self.o.domain),
            field("harness", &c.harness),
            field("model", &c.model),
            Outcome::Dispatched.field(),
            field("data.depth", depth),
            field("data.prompt_bytes", bytes.to_string()),
        ];
        if keep_prompt == b"1" {
            fields.extend([b"--blob".to_vec(), staged.to_vec()]);
        }
        fields
    }

    /// The worker's run opened, then the spawn written: an event cannot be
    /// taken back, so nothing that could end the dispatch unpaired is left.
    fn record_spawn(&mut self, fields: Vec<Vec<u8>>) -> Step<()> {
        self.checkpoint()?;
        self.trace.begin();
        self.checkpoint()?;
        let mut event = vec![field("kind", "spawn"), field("subject", cat(&[b"run:", &self.trace.run]))];
        event.extend(fields);
        // A writer a signal killed left no spawn for an end to pair with.
        self.trace.pair_open = self.trace.emit(&event);
        self.checkpoint()
    }

    /// The spawn.end that pairs with the spawn. An outcome with a name of its
    /// own comes from the place that observed it; a worker's own status is
    /// `ok` or `fail`, never read as a verdict of this dispatcher's.
    fn close(&mut self, status: u8, outcome: Option<Outcome>) {
        let outcome = outcome.unwrap_or(if status == 0 { Outcome::Ok } else { Outcome::Fail });
        let mut event = vec![
            field("kind", "spawn.end"),
            field("subject", cat(&[b"run:", &self.trace.run])),
            outcome.field(),
            field("data.exit", status.to_string()),
        ];
        if let Some(rung) = self.ran_under {
            event.push(field("data.rung", rung.word()));
        }
        if let Some(sig) = self.ended_by {
            event.push(field("data.signal", signal_name(sig)));
        }
        self.trace.emit(&event);
        self.trace.pair_open = false;
        self.trace.end_run(status);
    }

    fn say_unreachable(&self, c: &Crossing, program: &[u8]) {
        note(&format!(
            "x  dispatch: agent harness '{}' invokes '{}', which is not on PATH — the crossing is unreachable.
   Exit 69 (EX_UNAVAILABLE). stdout is the model this tier maps to, or EMPTY when it maps only
   an agent harness — the same 'nothing means inherit' this file uses everywhere. Spawn it
   yourself if that is acceptable for this work, and say in your report that the crossing did
   not happen.",
            c.harness,
            s(program)
        ));
        print_line(c.model.as_bytes());
    }

    /// What the worker's environment gains over this process's.
    fn worker_env(&self, depth: &[u8], b: &Budget) -> Vec<(String, Vec<u8>)> {
        let one_deeper = number(depth).unwrap_or(1) + 1;
        let mut env = vec![
            ("AGENT_DISPATCH_DEPTH".to_string(), one_deeper.to_string().into_bytes()),
            ("TRACE_RUN".to_string(), self.trace.run.clone()),
            // Set even when empty: an inherited value would name the
            // worker's grandparent.
            ("TRACE_PARENT".to_string(), self.trace.dispatching_run()),
        ];
        // Both or neither: a nested dispatch inherits the pair and opens no
        // second scope, which would escape this one's cgroup.
        if b.mode != Mode::Disabled {
            env.push((budget::TASKS_ENV.to_string(), b.tasks.clone().into_bytes()));
            env.push((budget::MEMORY_ENV.to_string(), b.memory_mib.clone().into_bytes()));
        }
        // The marker pairs, as the sh dispatcher exported them.
        for (i, m) in self.o.markers.iter().enumerate() {
            let (value, file) = match &m.value {
                Value::Inline(v) => (v.clone(), Vec::new()),
                Value::File(f) => (Vec::new(), f.clone()),
            };
            for (key, v) in [("K", m.name.clone()), ("V", value), ("F", file)] {
                env.push((format!("PD_{key}_{}", i + 1), v));
            }
        }
        if !self.o.markers.is_empty() {
            env.push(("PD_N".to_string(), self.o.markers.len().to_string().into_bytes()));
        }
        env
    }

    /// Run the worker under its budget, and answer with its status or the
    /// verdict this dispatcher observed.
    fn work(&mut self, c: &Crossing, command: &[u8], staged: &[u8], b: &Budget, env: &[(String, Vec<u8>)]) -> Step<u8> {
        let scratch = self.scratch.clone().unwrap_or_default();
        // The scope is named after the scratch, so the whole cgroup can be
        // reached after the spawn, a re-parented child included.
        let suffix = scratch.rsplit(|&c| c == b'.').next().unwrap_or_default();
        let mut cell = Cell { rung: b.rung, unit: format!("agent-dispatch-{}.scope", s(suffix)), verdict: join(&scratch, "budget-verdict") };
        cell.preflight(b);
        self.checkpoint()?;
        let timeout = self.o.timeout.as_ref().map(|t| Duration::from_secs(number(t).unwrap_or(i64::MAX) as u64));
        let mut worker = if timeout.is_none() && b.rung == Rung::None {
            self.in_own_shell(c, command, staged)
        } else {
            cell.command(b, command)
        };
        // Never this process's stdin: an agent CLI that reads one that is not
        // a tty would wait on the caller's pipe.
        worker.stdin(Stdio::null()).env_remove("AGENTIC_SDLC_SCRIPT");
        worker.envs(env.iter().map(|(k, v)| (k, os(v))));
        self.ran_under = Some(cell.rung);
        let ended = match timeout {
            None => Ended::Worker(worker.status().map_or_else(cannot_start, |st| code(st) as u8)),
            Some(t) => self.watch(worker, t, &cell),
        };
        self.checkpoint()?;
        match ended {
            Ended::Worker(status) => Ok(self.judge(&cell, b, status)),
            _ => Ok(self.judge_timeout(&cell)),
        }
    }

    /// The bare, untimed run: the template in the shell it always had, the
    /// dispatcher's own unexported names in it, `set -u` and all.
    fn in_own_shell(&self, c: &Crossing, command: &[u8], staged: &[u8]) -> Command {
        const SHELL: &str = r#"set -u
TIER=$1 DOMAIN=$2 HARNESS=$3 MODEL=$4 MODEL_FLAG=$5 PROMPT_FILE=$6 SCRATCH=$7 WORKER_RUN=$8 CMD=$9
set --
eval "$CMD""#;
        let mut sh = Command::new("sh");
        sh.args(["-c", SHELL]).arg(sibling::tool("agent-dispatch.sh"));
        sh.args([os(&self.o.tier), os(&self.o.domain), os(c.harness.as_bytes()), os(c.model.as_bytes()), os(&c.flag), os(staged)]);
        sh.args([os(self.scratch.as_deref().unwrap_or_default()), os(&self.trace.run), os(command)]);
        sh
    }

    /// The worker under a watchdog. Its tree is listed once, before any
    /// signal, and that list is signalled twice, since a killed parent's
    /// children are re-parented out of the tree. A signal to this process
    /// takes the tree down with it.
    fn watch(&self, mut worker: Command, limit: Duration, cell: &Cell) -> Ended {
        // A shell starts a background command with INT and QUIT ignored, and
        // the timed worker always was one: the terminal's Ctrl-C is this
        // process's to act on, and reaches the worker as the TERM it sends.
        // SAFETY: signal(2) is async-signal-safe and SIG_IGN is its value.
        unsafe {
            worker.pre_exec(|| {
                req::signal(SIGINT, req::SIG_IGN);
                req::signal(SIGQUIT, req::SIG_IGN);
                Ok(())
            });
        }
        let started = Instant::now();
        let mut child = match worker.spawn() {
            Ok(c) => c,
            Err(e) => return Ended::Worker(cannot_start(e)),
        };
        let pid = child.id() as i32;
        loop {
            if signalled().is_some() {
                return take_down(&tree_of(pid), cell);
            }
            if let Ok(Some(st)) = child.try_wait() {
                return Ended::Worker(code(st) as u8);
            }
            let left = limit.saturating_sub(started.elapsed());
            if left.is_zero() {
                break;
            }
            std::thread::sleep(POLL.min(left));
        }
        note(&format!("!  dispatch: worker timed out after {}s — killing its process tree", limit.as_secs()));
        // Once the scope empties its counters are gone, and a ceiling hit
        // before this moment is the earlier event.
        cell.record_from_outside("124");
        let tree = tree_of(pid);
        signal_all(&tree, SIGTERM);
        let termed = Instant::now();
        while termed.elapsed() < GRACE {
            if signalled().is_some() {
                return take_down(&tree, cell);
            }
            std::thread::sleep(POLL);
        }
        signal_all(&tree, SIGKILL);
        cell.kill("KILL");
        let _ = child.wait();
        Ended::TimedOut
    }

    /// The verdict on a run that ended by itself: a ceiling it hit, or its
    /// own status untouched.
    fn judge(&mut self, cell: &Cell, b: &Budget, status: u8) -> u8 {
        match cell.verdict() {
            Err(why) => {
                note(&format!(
                    "!  dispatch: {why}\n   The budget verdict cannot be read; the run's own status ({status}) passes through."
                ));
                self.close(status, None);
                return status;
            }
            Ok(None) => {
                self.close(status, None);
                return status;
            }
            Ok(Some(Hit::Tasks)) => note(&format!(
                "x  dispatch: the worker hit its TASK ceiling ({}) — its process tree could fork no further. Exit 71 (EX_OSERR).",
                b.tasks
            )),
            Ok(Some(Hit::Memory)) => note(&format!(
                "x  dispatch: the worker hit its MEMORY ceiling ({} MiB) — a process in its tree was OOM-killed inside its cgroup. Exit 71 (EX_OSERR).",
                b.memory_mib
            )),
        }
        self.close(OVER_BUDGET, Some(Outcome::Budget));
        OVER_BUDGET
    }

    /// Whichever fired first: a ceiling already on the scope's counters came
    /// before the timeout did. A verdict nobody can read is not an outcome
    /// here; the timeout is what was observed.
    fn judge_timeout(&mut self, cell: &Cell) -> u8 {
        let Ok(Some(hit)) = cell.verdict() else {
            self.close(TIMED_OUT, Some(Outcome::Timeout));
            return TIMED_OUT;
        };
        let which = if hit == Hit::Tasks { "TASK" } else { "MEMORY" };
        note(&format!(
            "x  dispatch: the worker hit its {which} ceiling before it timed out — the ceiling fired first. Exit 71 (EX_OSERR)."
        ));
        self.close(OVER_BUDGET, Some(Outcome::Budget));
        OVER_BUDGET
    }

    /// `--dry-run`: everything a dispatch would do, nothing run.
    fn show(&self, c: &Crossing, command: &[u8], (depth, max): (&[u8], &[u8]), b: &Budget, staged: &[u8]) -> Step<()> {
        let domain = if self.o.domain.is_empty() { String::new() } else { format!(" (domain: {})", s(&self.o.domain)) };
        let model = if c.model.is_empty() { "<the default model of that agent harness>" } else { &c.model };
        let mut head = format!("tier:           {}{domain}\nagent harness:  {}\nmodel:          {model}\ncommand:        ", s(&self.o.tier), c.harness).into_bytes();
        head.extend_from_slice(command);
        head.extend_from_slice(format!("\ndepth:          {} of {}\n", s(depth), s(max)).as_bytes());
        if let Some(t) = &self.o.timeout {
            head.extend_from_slice(format!("timeout:        {}s\n", s(t)).as_bytes());
        }
        head.extend_from_slice(budget_lines(b, self.o.budget.off).as_bytes());
        print(&head);
        announce(b, self.o.budget.off);
        let text = std::fs::read(path(staged)).map_err(|_| refuse(&format!("cannot read the staged prompt: {}", s(staged))))?;
        print(&cat(&[format!("\n--- prompt ({} bytes) ---\n", text.len()).as_bytes(), &text, b"\n--- end prompt ---\n"]));
        Ok(())
    }
}

/// A line on stdout, or nothing at all for an empty one.
fn print_line(line: &[u8]) {
    if !line.is_empty() {
        print(&cat(&[line, b"\n"]));
    }
}

fn signal_name(sig: u8) -> &'static str {
    match sig {
        1 => "HUP",
        2 => "INT",
        _ => "TERM",
    }
}

/// `command -v`, asked of the shell that will run the template: a builtin is
/// a command too.
fn can_run(program: &[u8]) -> bool {
    req::filter("sh", &[b"-c", b"command -v \"$1\"", b"sh", program], b"", &[]).0 == Some(0)
}

fn cannot_start(e: std::io::Error) -> u8 {
    note(&format!("x dispatch: cannot start the worker: {e}"));
    127
}

/// Remove dispatch scratch at least `days` old directly under `root`, left by
/// dispatches that never reached their way out. find is physical and matches
/// directories only, so a planted link is never followed; what cannot be
/// removed is not counted.
fn sweep(root: &[u8], days: i64) {
    let mut find = Command::new("find");
    find.arg(os(&cat(&[root, b"/."])));
    find.args(["!", "-name", ".", "-prune", "-type", "d", "-name", &format!("{SCRATCH_PREFIX}*")]);
    find.args(["-mtime", &format!("+{}", days - 1), "-exec", "rm", "-rf", "{}", ";", "-print"]);
    let swept = find.stdin(Stdio::null()).stderr(Stdio::null()).output().map_or(0, |o| req::lines(&o.stdout).len());
    if swept > 0 {
        note(&format!(
            "i  dispatch: swept {swept} stale dispatch scratch under {} — at least {days} day(s) old, left by dispatches that never reached their trap",
            s(root)
        ));
    }
}

/// Every descendant of `root`, deepest first, then `root` itself, so a TERM
/// reaches a leaf before the parent that could respawn it.
fn tree_of(root: i32) -> Vec<i32> {
    let listed = Command::new("ps").args(["-A", "-o", "pid=", "-o", "ppid="]).stdin(Stdio::null()).stderr(Stdio::null()).output();
    let pairs: Vec<(i32, i32)> = String::from_utf8_lossy(&listed.map(|o| o.stdout).unwrap_or_default())
        .lines()
        .filter_map(|l| {
            let mut w = l.split_whitespace().map(|w| w.parse().ok());
            Some((w.next()??, w.next()??))
        })
        .collect();
    descend(root, &pairs)
}

fn descend(root: i32, pairs: &[(i32, i32)]) -> Vec<i32> {
    let children = pairs.iter().filter(|(pid, ppid)| *ppid == root && *pid != root);
    children.flat_map(|(pid, _)| descend(*pid, pairs)).chain([root]).collect()
}

/// Failures are expected: a pid may be gone already.
fn signal_all(pids: &[i32], sig: i32) {
    for &pid in pids {
        // SAFETY: kill(2) takes any pid; these are this worker's own tree.
        unsafe { req::kill(pid, sig) };
    }
}

/// The worker's tree and its scope sent TERM: this process is on its way out.
fn take_down(tree: &[i32], cell: &Cell) -> Ended {
    signal_all(tree, SIGTERM);
    cell.kill("TERM");
    Ended::Signalled
}

/// The dry run's budget block: the numbers, the rung, whether it is enforced.
fn budget_lines(b: &Budget, no_budget: bool) -> String {
    let (tasks, memory) = (&b.tasks, &b.memory_mib);
    match b.mode {
        Mode::Disabled => "budget:         DISABLED by --no-budget — the worker runs under the session's own ceilings
                enforced: no — --no-budget was given
"
        .into(),
        Mode::Inherited => {
            let cannot = if no_budget {
                "                --no-budget cannot escape it: this dispatch is inside the outer dispatch's cgroup\n"
            } else {
                ""
            };
            format!(
                "budget:         inherited from the outer dispatch — tasks {tasks}, memory {memory} MiB; not opened again,
                a nested worker shares the outer ceiling
{cannot}                enforced: by the outer dispatch — this dispatch opens no scope of its own
"
            )
        }
        Mode::Derived => {
            let rung = match b.rung {
                Rung::Scope => "a transient scope under the user service manager (systemd-run --user --scope,
                TasksMax and MemoryMax on the worker's own cgroup, shared by its whole tree)
                enforced: yes — the worker runs inside the scope; a task or memory ceiling hit exits 71"
                    .to_string(),
                Rung::ScopeTasks => "a transient scope under the user service manager for the task ceiling (systemd-run
                --user --scope, TasksMax on the worker's own cgroup); the memory controller is not delegated
                to the user manager on this host, so the memory ceiling is announced and not applied
                enforced: the task ceiling yes (71 on a hit); the memory ceiling is announced only"
                    .to_string(),
                Rung::Rlimit => format!(
                    "rlimits in the worker's shell (ulimit {}, ulimit -d) — weaker: no user service
                manager answered, or it has no pids controller delegated; per process, and the task
                count is the user's, not the tree's
                enforced: best-effort via rlimits; a ceiling hit is not observable, so the worker's own status passes through",
                    b.nproc_flag
                ),
                Rung::None => "NONE — no user service manager and no rlimit; the budget is announced and not applied
                enforced: no — no mechanism on this host; the budget is announced only"
                    .to_string(),
            };
            format!(
                "budget:         tasks {tasks} — {} (floor {}, ceiling {})
                memory {memory} MiB — {} (floor {}, ceiling {})
                rung: {rung}
",
                b.tasks_from, b.tasks_floor, b.tasks_ceiling, b.memory_from, b.memory_floor, b.memory_ceiling
            )
        }
    }
}

/// Said on stderr on every dispatch, a dry run included: the off switch, an
/// inherited budget nothing escapes, a value below the floor, and a host with
/// no mechanism (ADR-0006 clause 8).
fn announce(b: &Budget, no_budget: bool) {
    match b.mode {
        Mode::Disabled => note(
            "!  dispatch: --no-budget — this worker has no budget of its own. A runaway worker
   then takes the session's whole task ceiling and memory with it.",
        ),
        Mode::Inherited if no_budget => note(
            "!  dispatch: --no-budget cannot escape the outer dispatch's budget — this dispatch is
   inside its cgroup, and no flag on an inner dispatch can leave it.",
        ),
        Mode::Inherited => {}
        Mode::Derived => {
            if [&b.tasks_from, &b.memory_from].iter().any(|f| f.contains("below the floor")) {
                note(
                    "!  dispatch: a budget is below the floor — see the budget line. A worker
   that small cannot do useful work: a derived value was raised to the floor, and
   the host then leaves the session less margin than AGENT_BUDGET_*_PERCENT
   intends; an explicit --budget-* value is honoured as given.",
                );
            }
            if b.rung == Rung::None {
                note(
                    "!  dispatch: no user service manager and no rlimit on this host — the budget is
   announced and not applied. The worker runs unbounded, as before.",
                );
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_commands_name_is_past_its_assignments() {
        assert_eq!(program_of(b"FOO=1 BAR=2 worker --x=1"), b"worker");
        assert_eq!(program_of(b"worker"), b"worker");
        assert_eq!(program_of(b"FOO=1"), b"FOO=1");
        assert_eq!(program_of(b"=x y"), b"=x");
        assert_eq!(program_of(b""), b"");
    }

    #[test]
    fn a_tree_is_signalled_leaves_first() {
        assert_eq!(descend(1, &[(1, 0), (2, 1), (3, 2), (4, 1), (9, 8)]), vec![3, 2, 4, 1]);
        assert_eq!(descend(7, &[]), vec![7]);
    }

    /// The trace refuses a word its kind does not declare, and a refused emit
    /// is a spawn nobody can read: every word here is one scripts/trace.sh has.
    #[test]
    fn every_outcome_is_the_traces_own_word() {
        let trace = include_str!("../scripts/trace.sh");
        let table = trace.lines().find_map(|l| l.strip_prefix("TRACE_OUTCOMES='")).unwrap();
        for o in [Outcome::Dispatched, Outcome::Refused, Outcome::Ok, Outcome::Fail, Outcome::Timeout, Outcome::Budget, Outcome::Unreachable] {
            let (kind, word) = o.event();
            let row = table.split([' ', '\'']).find_map(|r| r.strip_prefix(kind)?.strip_prefix('=')).unwrap();
            assert!(row.split('|').any(|w| w == word), "{kind} has no outcome {word}");
        }
    }

    #[test]
    fn a_template_is_filled_literally() {
        assert_eq!(substitute(b"a {m} b {m}", b"{m}", br"x&\1"), br"a x&\1 b x&\1");
        assert_eq!(substitute(b"none", b"{m}", b"x"), b"none");
    }

    #[test]
    fn what_goes_into_a_command_is_whitelisted() {
        assert!(plain(b"org/model-1.5:fast", b"._:/-"));
        for bad in [&b"a;b"[..], b"a b", b"$(x)", b"`x`", b"a'b", "é".as_bytes()] {
            assert!(!plain(bad, b"._:/-"));
        }
    }
}
