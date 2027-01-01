//! The worker **Budget** as the agent dispatcher applies it (PRD-18, T-125;
//! the kit's ADR-0006): a task and a memory ceiling on a worker's whole
//! process tree, derived from this host now and applied down the strongest
//! rung it offers — a transient scope under the user service manager, else
//! rlimits, else a loud no-op.
//!
//! `scripts/budget.lib.sh` keeps the same rules as sh functions for its other
//! caller, the kit's test harness; nothing here sources it. `derive` is
//! its `budget_derive`, `Cell::command` its `budget_run` and `Cell::verdict`
//! its `budget_verdict`, each for a dispatch.

use crate::guards::{self, Policy};
use crate::requirement::{self as req, cat, chomp, env_nonempty, join, path, trim_with};
use crate::sibling::{digits, s, tool};
use crate::stamp::on_path;
use std::ffi::OsStr;
use std::os::unix::ffi::OsStrExt;
use std::process::{Command, Stdio};

/// One reason on stderr, exit 2.
pub fn refuse(why: &str) -> u8 {
    guards::say(&[b"x dispatch: ", why.as_bytes()]);
    2
}

/// A whole number from 1: 0 is no ceiling, timeout or depth, and a leading
/// zero is octal to a shell's arithmetic. The one validator for every flag,
/// environment and policy number a dispatch reads.
pub fn whole_number(what: &str, v: &[u8]) -> Result<(), u8> {
    let shown = s(v);
    if !digits(v) {
        return Err(refuse(&format!("{what} takes a whole number, got '{shown}'")));
    }
    if v == b"0" {
        return Err(refuse(&format!("{what} takes a whole number from 1, and 0 is not one. Leave it out for the default.")));
    }
    if v[0] == b'0' {
        return Err(refuse(&format!("{what} takes a whole number with no leading zero, got '{shown}'")));
    }
    Ok(())
}

/// Digits as a number, `None` past what one holds: a comparison that cannot
/// be made is never read as one that passed.
pub fn number(v: &[u8]) -> Option<i64> {
    s(v).parse().ok()
}

/// A policy value: the file's own, even an empty one, else the environment's.
pub fn policy_value(policy: &Policy, name: &str) -> Vec<u8> {
    match policy.assigned(name) {
        Some(v) => chomp(v.to_vec()),
        None => chomp(env_nonempty(name).unwrap_or_default()),
    }
}

/// A whole-number policy value, its default when unset or empty.
pub fn policy_number(policy: &Policy, name: &str, default: &str) -> Result<Vec<u8>, u8> {
    let v = Some(policy_value(policy, name)).filter(|v| !v.is_empty()).unwrap_or_else(|| default.into());
    whole_number(&format!("{name} in your agents config"), &v)?;
    Ok(v)
}

/// The per-dispatch flags the derivation reads.
#[derive(Default)]
pub struct Flags {
    pub tasks: Vec<u8>,
    pub memory: Vec<u8>,
    pub off: bool,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Mode {
    /// `--no-budget`: the worker runs under the session's own ceilings.
    Disabled,
    /// Inside an outer dispatch's scope: its numbers, no scope of its own.
    Inherited,
    Derived,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Rung {
    /// A transient scope, both ceilings.
    Scope,
    /// A transient scope whose memory controller is not delegated.
    ScopeTasks,
    Rlimit,
    None,
}

impl Rung {
    pub fn word(self) -> &'static str {
        match self {
            Rung::Scope => "scope",
            Rung::ScopeTasks => "scope-tasks",
            Rung::Rlimit => "rlimit",
            Rung::None => "none",
        }
    }
    pub fn is_scope(self) -> bool {
        matches!(self, Rung::Scope | Rung::ScopeTasks)
    }
}

/// A Budget, and where each number came from.
pub struct Budget {
    pub mode: Mode,
    pub tasks: String,
    pub memory_mib: String,
    pub tasks_from: String,
    pub memory_from: String,
    pub rung: Rung,
    pub tasks_floor: String,
    pub tasks_ceiling: String,
    pub memory_floor: String,
    pub memory_ceiling: String,
    /// The ulimit option this host's sh sets the process count with, or empty.
    pub nproc_flag: String,
}

/// A host file, under AGENT_DISPATCH_HOST_ROOT when a suite names one.
fn host_file(name: &[u8]) -> Vec<u8> {
    let root = env_nonempty("AGENT_DISPATCH_HOST_ROOT").unwrap_or_default();
    std::fs::read(path(&cat(&[&root, name]))).unwrap_or_default()
}

/// This process's own cgroup, from the `0::` line; empty without cgroup v2.
fn own_cgroup() -> Vec<u8> {
    let text = host_file(b"/proc/self/cgroup");
    req::lines(&text).iter().find_map(|l| l.strip_prefix(b"0::")).unwrap_or_default().to_vec()
}

/// The smallest numeric pids.max from this process's cgroup up to the root,
/// and that cgroup's name: the task ceiling this session shares.
fn session_tasks() -> Option<(i64, String)> {
    let mut at = own_cgroup();
    if at.is_empty() {
        return None;
    }
    let mut best: Option<(i64, Vec<u8>)> = None;
    loop {
        let v = chomp(host_file(&cat(&[b"/sys/fs/cgroup", &at, b"/pids.max"])));
        if let Some(n) = number(&v).filter(|_| digits(&v)) {
            if best.as_ref().is_none_or(|(b, _)| n < *b) {
                best = Some((n, at.clone()));
            }
        }
        if at.is_empty() || at == b"/" {
            break;
        }
        at.truncate(at.iter().rposition(|&c| c == b'/').unwrap_or(0));
    }
    let (n, at) = best?;
    let name = at.rsplit(|&c| c == b'/').next().filter(|b| !b.is_empty()).unwrap_or(b"/");
    Some((n, s(name)))
}

/// Field `n` (1-based) of the first line opening with `key`.
fn host_field(file: &[u8], key: &[u8], n: usize) -> Option<Vec<u8>> {
    let text = host_file(file);
    let line = req::lines(&text).into_iter().find(|l| l.starts_with(key))?.to_vec();
    line.split(|&c| req::is_blank(c)).filter(|w| !w.is_empty()).nth(n - 1).map(<[u8]>::to_vec)
}

/// `value` held between the policy's floor and ceiling, with what was done:
/// a raise is said, being a host smaller than the percentage assumes.
fn clamp(value: i64, floor: i64, ceiling: i64) -> (i64, String) {
    if value < floor {
        (floor, format!(": {value} is below the floor {floor} — raised to the floor"))
    } else if value > ceiling {
        (ceiling, format!(": {value} is above the ceiling {ceiling} — held to the ceiling"))
    } else {
        (value, String::new())
    }
}

/// The ulimit option that sets the per-user process limit under this host's
/// sh (-u for bash, zsh and ksh, -p for dash), probed by setting the limit to
/// itself; empty when neither does.
fn nproc_flag() -> String {
    const PROBE: &str = "for f in -u -p; do if (ulimit \"$f\" \"$(ulimit \"$f\" 2>/dev/null)\") >/dev/null 2>&1; then printf '%s' \"$f\"; exit 0; fi; done";
    s(&req::filter("sh", &[b"-c", PROBE.as_bytes()], b"", &[]).1)
}

/// Whether a command answers 0, nothing of it shown.
fn answers(program: &str, args: &[&str]) -> bool {
    quiet(program, args).stdout(Stdio::null()).status().is_ok_and(|st| st.success())
}

fn quiet(program: &str, args: &[&str]) -> Command {
    let mut c = Command::new(program);
    c.args(args).stdin(Stdio::null()).stderr(Stdio::null()).env_remove("AGENTIC_SDLC_SCRIPT");
    c
}

/// The highest rung this host offers, probed rather than configured. A user
/// manager that answers is reachable, not necessarily able to bound, so the
/// controllers delegated to this process's cgroup are read too.
fn probe_rung(nproc_flag: &str) -> Rung {
    if on_path("systemd-run") && answers("systemctl", &["--user", "show", "--property=Version"]) {
        let listed = host_file(&cat(&[b"/sys/fs/cgroup", &own_cgroup(), b"/cgroup.controllers"]));
        let has = |w: &[u8]| listed.split(|&c| c == b' ' || c == b'\n').any(|l| l == w);
        if has(b"pids") {
            return if has(b"memory") { Rung::Scope } else { Rung::ScopeTasks };
        }
    }
    if nproc_flag.is_empty() {
        Rung::None
    } else {
        Rung::Rlimit
    }
}

/// The policy a budget is derived under, checked.
struct Limits {
    tasks_percent: i64,
    tasks_floor: Vec<u8>,
    tasks_ceiling: Vec<u8>,
    memory_percent: i64,
    memory_floor: Vec<u8>,
    memory_ceiling: Vec<u8>,
}

impl Limits {
    fn read(policy: &Policy) -> Result<Limits, u8> {
        let get = |suffix: &str, default: &str| policy_number(policy, &format!("AGENT_BUDGET_{suffix}"), default);
        let tasks_percent = get("TASKS_PERCENT", "25")?;
        let tasks_floor = get("TASKS_FLOOR", "256")?;
        let tasks_ceiling = get("TASKS_CEILING", "4096")?;
        let memory_percent = get("MEMORY_PERCENT", "50")?;
        let memory_floor = get("MEMORY_FLOOR_MIB", "512")?;
        let memory_ceiling = get("MEMORY_CEILING_MIB", "8192")?;
        let percent = |suffix: &str, v: &[u8]| {
            number(v).filter(|n| *n < 100).ok_or_else(|| {
                refuse(&format!(
                    "AGENT_BUDGET_{suffix} must be below 100 — the budget sits below the ceiling the session shares (the kit's ADR-0006), got {}",
                    s(v)
                ))
            })
        };
        let ordered = |low: &str, floor: &[u8], high: &str, ceiling: &[u8]| {
            if number(floor).zip(number(ceiling)).is_some_and(|(f, c)| f <= c) {
                return Ok(());
            }
            Err(refuse(&format!(
                "AGENT_BUDGET_{low} {} is above AGENT_BUDGET_{high} {} — a floor sits at or below its ceiling",
                s(floor),
                s(ceiling)
            )))
        };
        let limits = Limits {
            tasks_percent: percent("TASKS_PERCENT", &tasks_percent)?,
            memory_percent: percent("MEMORY_PERCENT", &memory_percent)?,
            tasks_floor,
            tasks_ceiling,
            memory_floor,
            memory_ceiling,
        };
        ordered("TASKS_FLOOR", &limits.tasks_floor, "TASKS_CEILING", &limits.tasks_ceiling)?;
        ordered("MEMORY_FLOOR_MIB", &limits.memory_floor, "MEMORY_CEILING_MIB", &limits.memory_ceiling)?;
        Ok(limits)
    }

    /// The task ceiling and where it came from. With no host fact to take a
    /// percentage of, the policy ceiling stands in, never the floor, which
    /// answers a host known to be small.
    fn tasks(&self, flag: &[u8]) -> (String, String) {
        if !flag.is_empty() {
            return overridden("--budget-tasks", flag, &self.tasks_floor);
        }
        let share = |base: i64| self.share(base, self.tasks_percent, &self.tasks_floor, &self.tasks_ceiling);
        if let Some((base, cgroup)) = session_tasks() {
            let (n, note) = share(base);
            return (n.to_string(), format!("{}% of {base}, the pids.max of cgroup {cgroup}{note}", self.tasks_percent));
        }
        let limit = host_field(b"/proc/self/limits", b"Max processes", 3).unwrap_or_default();
        if let Some(base) = number(&limit).filter(|_| digits(&limit)) {
            let (n, note) = share(base);
            return (
                n.to_string(),
                format!("{}% of {base}, the per-user process limit (RLIMIT_NPROC — no cgroup on this session sets a task ceiling){note}", self.tasks_percent),
            );
        }
        let found = if limit.is_empty() { "unreadable".into() } else { s(&limit) };
        (
            s(&self.tasks_ceiling),
            format!("the policy ceiling — no cgroup on this session sets a task ceiling and the per-user process limit is {found}"),
        )
    }

    /// The memory ceiling in MiB and where it came from.
    fn memory(&self, flag: &[u8]) -> (String, String) {
        if !flag.is_empty() {
            return overridden("--budget-memory", flag, &self.memory_floor);
        }
        let kb = host_field(b"/proc/meminfo", b"MemAvailable:", 2).unwrap_or_default();
        let Some(mib) = number(&kb).filter(|_| digits(&kb)).map(|n| n / 1024) else {
            return (s(&self.memory_ceiling), "the policy ceiling — /proc/meminfo has no MemAvailable to derive from".into());
        };
        let (n, note) = self.share(mib, self.memory_percent, &self.memory_floor, &self.memory_ceiling);
        (n.to_string(), format!("{}% of {mib} MiB MemAvailable{note}", self.memory_percent))
    }

    fn share(&self, base: i64, percent: i64, floor: &[u8], ceiling: &[u8]) -> (i64, String) {
        // Both were read as numbers when their order was checked.
        clamp(base.saturating_mul(percent) / 100, number(floor).unwrap_or(0), number(ceiling).unwrap_or(i64::MAX))
    }
}

/// An explicit `--budget-*` value: honoured as given, below the floor or not.
fn overridden(flag: &str, value: &[u8], floor: &[u8]) -> (String, String) {
    let below = number(value).zip(number(floor)).is_some_and(|(v, f)| v < f);
    let note = if below { format!("; below the floor {}, honoured as given", s(floor)) } else { String::new() };
    (s(value), format!("{flag}{note}"))
}

/// The Budget for this dispatch, or the refusal's status, already said.
pub fn derive(flags: &Flags, policy: &Policy) -> Result<Budget, u8> {
    let nproc_flag = nproc_flag();
    let limits = Limits::read(policy)?;
    let mut b = Budget {
        mode: Mode::Disabled,
        tasks: String::new(),
        memory_mib: String::new(),
        tasks_from: String::new(),
        memory_from: String::new(),
        rung: Rung::None,
        tasks_floor: s(&limits.tasks_floor),
        tasks_ceiling: s(&limits.tasks_ceiling),
        memory_floor: s(&limits.memory_floor),
        memory_ceiling: s(&limits.memory_ceiling),
        nproc_flag,
    };
    // Inherited before disabled: an inner dispatch is already inside the
    // outer scope's cgroup, and no flag can leave it (ADR-0006 clause 7).
    if let Some(tasks) = env_nonempty(TASKS_ENV) {
        whole_number("AGENT_DISPATCH_BUDGET_TASKS, inherited from the outer dispatch,", &tasks)?;
        let Some(memory) = env_nonempty(MEMORY_ENV) else {
            return Err(refuse(
                "AGENT_DISPATCH_BUDGET_TASKS is set and AGENT_DISPATCH_BUDGET_MEMORY_MIB is not — an outer dispatch exports both or neither",
            ));
        };
        whole_number("AGENT_DISPATCH_BUDGET_MEMORY_MIB, inherited from the outer dispatch,", &memory)?;
        (b.mode, b.tasks, b.memory_mib) = (Mode::Inherited, s(&tasks), s(&memory));
    } else if !flags.off {
        b.mode = Mode::Derived;
        (b.tasks, b.tasks_from) = limits.tasks(&flags.tasks);
        (b.memory_mib, b.memory_from) = limits.memory(&flags.memory);
        b.rung = probe_rung(&b.nproc_flag);
    }
    Ok(b)
}

/// The pair a nested dispatch inherits its budget through.
pub const TASKS_ENV: &str = "AGENT_DISPATCH_BUDGET_TASKS";
pub const MEMORY_ENV: &str = "AGENT_DISPATCH_BUDGET_MEMORY_MIB";

/// The properties a scope carries on a rung; the pre-flight and the spawn
/// open one with the same. OOMPolicy=continue leaves the wrapper alive to
/// read the counters after an OOM kill, and MemorySwapMax=0 makes the memory
/// ceiling bite at once.
fn scope_properties(rung: Rung, tasks: &str, memory: &str) -> Vec<String> {
    let mut p = vec![format!("TasksMax={tasks}")];
    if rung == Rung::Scope {
        p.push(format!("MemoryMax={memory}M"));
        p.push("MemorySwapMax=0".into());
    }
    p.push("OOMPolicy=continue".into());
    p.into_iter().flat_map(|v| ["-p".to_string(), v]).collect()
}

/// One word a shell `eval` reads back as itself.
fn quoted(word: &[u8]) -> Vec<u8> {
    let mut out = b"'".to_vec();
    for &c in &chomp(word.to_vec()) {
        if c == b'\'' {
            out.extend_from_slice(b"'\\''");
        } else {
            out.push(c);
        }
    }
    out.push(b'\'');
    out
}

/// What the scope runs: the started marker ($1), the command ($3) and then
/// its own cgroup's counters into the verdict file ($2), before the scope
/// empties. Builtins only, since at the task ceiling a fork of its own would
/// itself be refused; `-` is a counter that could not be read, never 0.
const WRAPPER: &str = r#"_read_events() {
	_pm=- _ok=-
	[ -n "$1" ] || return 0
	{ while read -r _k _v _rest; do case "$_k" in max) _pm=$_v ;; esac; done; } 2>/dev/null <"/sys/fs/cgroup$1/pids.events" || _pm=-
	{ while read -r _k _v _rest; do case "$_k" in oom_kill) _ok=$_v ;; esac; done; } 2>/dev/null <"/sys/fs/cgroup$1/memory.events" || _ok=-
}
_own=""
while IFS= read -r _l; do case "$_l" in 0::*) _own=${_l#0::} ;; esac; done </proc/self/cgroup 2>/dev/null
: >"$1"
eval "$3"
_st=$?
_read_events "$_own"
printf '%s %s %s\n' "$_pm" "$_ok" "$_st" >"$2"
exit "$_st""#;

/// The rlimit rung's shell: the process count under the flag this sh spells
/// it with ($1, $2), the data segment in KiB ($3; $4 is the same in MiB, for
/// the message), then the command. Weaker, per ADR-0006: RLIMIT_NPROC counts
/// the uid and RLIMIT_DATA is per process. A refused ulimit is heard and the
/// command still runs; `exec`, so the limits die with it.
///
/// The shell's own refusal names a script and a line. Both stay what the sh
/// dispatcher's stderr had — `RLIMITS_LINE` of the budget library, which
/// still holds this same rule there — so nothing that reads it moves.
const RLIMITS: &str = r#"ulimit "$1" "$2" ||
echo "!  dispatch: ulimit refused the task ceiling $2 — the rlimit rung applies no task bound" >&2
ulimit -d "$3" ||
echo "!  dispatch: ulimit -d refused the memory ceiling $4 MiB — the rlimit rung applies no memory bound" >&2
shift 4
exec "$@""#;

const RLIMITS_LINE: usize = 549;

/// The name a shell's refusal carries: the sourced library's under bash, the
/// running script's under any other sh.
fn refusal_name() -> std::path::PathBuf {
    let bash = req::filter("sh", &[b"-c", b"test -n \"${BASH_VERSION:-}\""], b"", &[]).0 == Some(0);
    tool(if bash { "budget.lib.sh" } else { "agent-dispatch.sh" })
}

/// Where a dispatch's budget runs: its scope's name and its verdict file.
pub struct Cell {
    /// The rung the worker runs under; a scope refused at its pre-flight
    /// lowers it.
    pub rung: Rung,
    pub unit: String,
    pub verdict: Vec<u8>,
}

/// The ceiling a run hit.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Hit {
    Tasks,
    Memory,
}

impl Cell {
    fn started(&self) -> Vec<u8> {
        cat(&[&self.verdict, b".started"])
    }

    /// Open an empty scope with the real properties and close it: systemd-run
    /// can refuse after the probe passed, and a refusal falls to the weaker
    /// rung, loudly, before anything ran — after the spawn nothing is retried.
    pub fn preflight(&mut self, b: &Budget) {
        if !self.rung.is_scope() {
            return;
        }
        let mut c = Command::new("systemd-run");
        c.args(["--user", "--scope"]).args(scope_properties(self.rung, &b.tasks, &b.memory_mib)).args(["--quiet", "true"]);
        let said = match c.env_remove("AGENTIC_SDLC_SCRIPT").stdin(Stdio::null()).output() {
            Ok(o) if o.status.success() => return,
            Ok(o) => chomp(o.stderr),
            Err(e) => e.to_string().into_bytes(),
        };
        let said: &[u8] = if said.is_empty() { b"(no message)" } else { &said };
        guards::say(&[
            "!  dispatch: the transient scope cannot open — systemd-run refused after the probe passed:\n   ".as_bytes(),
            said,
            b"\n   Running the worker under the weaker rlimit rung instead.",
        ]);
        self.rung = if b.nproc_flag.is_empty() { Rung::None } else { Rung::Rlimit };
    }

    /// The command that runs `sh -c <worker>` under this cell's rung.
    pub fn command(&self, b: &Budget, worker: &[u8]) -> Command {
        let os = OsStr::from_bytes;
        match self.rung {
            Rung::Scope | Rung::ScopeTasks => {
                let words = cat(&[&quoted(b"sh"), b" ", &quoted(b"-c"), b" ", &quoted(worker)]);
                let mut c = Command::new("systemd-run");
                c.args(["--user", "--scope"]).arg(format!("--unit={}", self.unit));
                c.args(scope_properties(self.rung, &b.tasks, &b.memory_mib));
                c.args(["--quiet", "sh", "-c", WRAPPER, "budget-run"]);
                c.args([os(&self.started()), os(&self.verdict), os(&words)]);
                c
            }
            Rung::Rlimit => {
                let kib = number(b.memory_mib.as_bytes()).unwrap_or(i64::MAX).saturating_mul(1024).to_string();
                let mut c = Command::new("sh");
                c.arg("-c").arg("\n".repeat(RLIMITS_LINE - 1) + RLIMITS).arg(refusal_name());
                c.args([&b.nproc_flag, &b.tasks, &kib, &b.memory_mib, "sh", "-c"]).arg(os(worker));
                c
            }
            Rung::None => {
                let mut c = Command::new("sh");
                c.arg("-c").arg(os(worker));
                c
            }
        }
    }

    /// Signal the scope's whole cgroup, a double-forked orphan included;
    /// nothing off the scope rungs, and nothing said when it is gone.
    pub fn kill(&self, signal: &str) {
        if self.rung.is_scope() {
            answers("systemctl", &["--user", "kill", "-s", signal, &self.unit]);
        }
    }

    /// While the scope lives and its wrapper wrote nothing, record its
    /// counters from outside: before a timeout is signalled, since an empty
    /// scope's counters are gone, and for a wrapper that died before its tree.
    pub fn record_from_outside(&self, status: &str) {
        if !self.rung.is_scope() || req::is_file(&self.verdict) {
            return;
        }
        let shown = quiet("systemctl", &["--user", "show", "-p", "ControlGroup", "--value", &self.unit]).output();
        let cgroup = shown.map(|o| chomp(o.stdout)).unwrap_or_default();
        if cgroup.is_empty() {
            return;
        }
        let counter = |file: &str, key: &[u8]| {
            let at = join(&cat(&[b"/sys/fs/cgroup", &cgroup]), file);
            let Ok(text) = std::fs::read(path(&at)) else { return "-".to_string() };
            let line = req::lines(&text).into_iter().find_map(|l| l.strip_prefix(key).and_then(|r| r.strip_prefix(b" ")));
            line.map_or("-".to_string(), s)
        };
        let record = format!("{} {} {status}\n", counter("pids.events", b"max"), counter("memory.events", b"oom_kill"));
        let _ = std::fs::write(path(&self.verdict), record);
    }

    /// The ceiling the run hit, from the counters it left; `None` off the
    /// scope rungs, where there is no counter. A verdict that cannot be read
    /// is its own outcome, the reason in `Err`, never a silent zero.
    pub fn verdict(&self) -> Result<Option<Hit>, String> {
        if !self.rung.is_scope() {
            return Ok(None);
        }
        self.record_from_outside("-");
        if !req::is_file(&self.started()) {
            return Err("the scope's started marker is missing after the spawn — the scope was torn\n   down before the worker started, or this dispatch's scratch was removed under it.".into());
        }
        let Ok(text) = std::fs::read(path(&self.verdict)) else {
            return Err("the scope's verdict file is missing — the wrapper did not survive to write it\n   (the scope was torn down, or a pressure kill took the wrapper with the worker).".into());
        };
        read_verdict(&text, self.rung)
    }
}

/// `<pids.events max> <memory.events oom_kill> <status>`, judged for a rung:
/// only the full scope's memory count is a ceiling hit.
fn read_verdict(text: &[u8], rung: Rung) -> Result<Option<Hit>, String> {
    let line = text.split(|&c| c == b'\n').next().unwrap_or_default();
    let mut rest = trim_with(line, req::is_blank);
    let mut word = || {
        let end = rest.iter().position(|&c| req::is_blank(c)).unwrap_or(rest.len());
        let (w, after) = rest.split_at(end);
        rest = req::trim_start(after, req::is_blank);
        w
    };
    let (tasks, memory) = (word(), word());
    let malformed = || Err(format!("the scope's verdict file is malformed ('{} {} {}').", s(tasks), s(memory), s(rest)));
    if tasks == b"-" {
        return Err("the pids.events counter could not be read inside the scope.".into());
    }
    if !digits(tasks) {
        return malformed();
    }
    if memory == b"-" {
        if rung == Rung::Scope {
            return Err("the memory.events counter could not be read inside the scope.".into());
        }
    } else if !digits(memory) {
        return malformed();
    }
    let above_zero = |v: &[u8]| v.iter().any(|&c| c != b'0');
    Ok(if above_zero(tasks) {
        Some(Hit::Tasks)
    } else if rung == Rung::Scope && above_zero(memory) {
        Some(Hit::Memory)
    } else {
        None
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_share_is_held_between_its_floor_and_its_ceiling() {
        assert_eq!(clamp(100, 256, 4096), (256, ": 100 is below the floor 256 — raised to the floor".into()));
        assert_eq!(clamp(256, 256, 4096), (256, String::new()));
        assert_eq!(clamp(4096, 256, 4096), (4096, String::new()));
        assert_eq!(clamp(4097, 256, 4096), (4096, ": 4097 is above the ceiling 4096 — held to the ceiling".into()));
    }

    #[test]
    fn a_word_is_quoted_for_one_eval() {
        assert_eq!(quoted(b"a 'b' $c\n\n"), br"'a '\''b'\'' $c'");
        assert_eq!(quoted(b""), b"''");
    }

    #[test]
    fn a_verdict_names_the_ceiling_or_says_why_it_cannot() {
        assert_eq!(read_verdict(b"3 5 0\n", Rung::Scope), Ok(Some(Hit::Tasks)));
        assert_eq!(read_verdict(b"0 5 137\n", Rung::Scope), Ok(Some(Hit::Memory)));
        assert_eq!(read_verdict(b"0 5 137\n", Rung::ScopeTasks), Ok(None));
        assert_eq!(read_verdict(b"0 0 9", Rung::Scope), Ok(None));
        assert_eq!(read_verdict(b"0 - 0\n", Rung::ScopeTasks), Ok(None));
        assert!(read_verdict(b"0 - 0\n", Rung::Scope).unwrap_err().contains("memory.events"));
        assert!(read_verdict(b"- - 0\n", Rung::ScopeTasks).unwrap_err().contains("pids.events"));
        assert_eq!(read_verdict(b"garbage\n", Rung::Scope), Err("the scope's verdict file is malformed ('garbage  ').".into()));
        assert_eq!(read_verdict(b"0 x 1  2 \n", Rung::Scope), Err("the scope's verdict file is malformed ('0 x 1  2').".into()));
        assert!(read_verdict(b"", Rung::Scope).is_err());
    }

    /// The line an rlimit refusal names is the budget library's own rule.
    #[test]
    fn a_refused_ulimit_names_the_librarys_line() {
        let lib = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/scripts/budget.lib.sh")).unwrap();
        let line = |n: usize| lib.lines().nth(n - 1).unwrap().trim().to_string();
        assert!(line(RLIMITS_LINE).starts_with("ulimit \"$_brun_nf\""), "{}", line(RLIMITS_LINE));
        assert!(line(RLIMITS_LINE + 2).starts_with("ulimit -d "), "{}", line(RLIMITS_LINE + 2));
    }

    #[test]
    fn a_scope_carries_memory_only_where_it_can() {
        assert_eq!(scope_properties(Rung::Scope, "9", "8").join(" "), "-p TasksMax=9 -p MemoryMax=8M -p MemorySwapMax=0 -p OOMPolicy=continue");
        assert_eq!(scope_properties(Rung::ScopeTasks, "9", "8").join(" "), "-p TasksMax=9 -p OOMPolicy=continue");
    }
}
