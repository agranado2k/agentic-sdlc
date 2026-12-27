//! What `scripts/trace.sh` was around the writer: the policy file, the
//! directory, the identity (the pointer file and the run stacks), the
//! open-run registry and the run verbs — `begin`, `end`, `stack`, `current`,
//! `runs`, `id`, `blob`, `dir` — and the dispatch of every subcommand
//! (PRD-18 wave 2, T-119). Each function is the sh function it is named
//! after, its lines, statuses and files kept: the kit's ADR-0024, the kit's
//! ADR-0026 and the kit's ADR-0028 are its records.
//!
//! A POLICY FILE IS READ, NEVER RUN: the policy-file parser (`policy.rs`)
//! reads it to the values sourcing it gave, and a line that is no
//! assignment is refused, the parser's line and exit 78 (port/R5, port/R6).
//! Discovery is anchored on where the forwarding `trace.sh` lives, never on
//! the caller's cwd: `$TRACE_CONFIG` (set and missing is exit 2), then
//! `<that file's repo root>/scripts/trace.config.sh`, then
//! `<that file's directory>/trace.config.sh`.

use super::{mktemp, now_secs, stamp, unconfigured_note, Policy, Tables};
use crate::policy;
use crate::requirement::{can, R_OK};
use std::env;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::os::unix::ffi::OsStrExt;
use std::ptr;
use std::sync::atomic::{AtomicPtr, Ordering};
use std::sync::Mutex;

pub const USAGE: &str = "usage: sh scripts/trace.sh emit kind=<kind> [subject=<type:ref>] [<field>=<value> …] [data.<key>=<value> …] [--blob <file>|-] [--dry-run]
       sh scripts/trace.sh blob <file>|-
       sh scripts/trace.sh begin <skill> [subject=<type:ref>] [<field>=<value> …]
       sh scripts/trace.sh begin --detached <skill> [subject=<type:ref>] [<field>=<value> …]
       sh scripts/trace.sh end <run> [outcome=<outcome>] [reason=<text>] [<field>=<value> …]
       sh scripts/trace.sh end --unregistered <run> reason=<text> [<field>=<value> …]
       sh scripts/trace.sh end --stale <run> reason=<text> [<field>=<value> …]
       sh scripts/trace.sh show <type:ref> [--since YYYY-MM-DD] [--kind <kind>]
       sh scripts/trace.sh show --kind <kind> [--since YYYY-MM-DD]
       sh scripts/trace.sh summary [--by kind|skill|model|session|tier|domain] [--since YYYY-MM-DD]
       sh scripts/trace.sh export [--since YYYY-MM-DD] [--csv]
       sh scripts/trace.sh verify [--since YYYY-MM-DD]
       sh scripts/trace.sh dir
       sh scripts/trace.sh stack <dir> [session=<id>]
       sh scripts/trace.sh stack <dir> --all
       sh scripts/trace.sh current
       sh scripts/trace.sh id [--check <id>]
       sh scripts/trace.sh runs [<id>]
       sh scripts/trace.sh record [--settled]
       sh scripts/trace.sh outcomes
         (a <dir> beginning with - or session= is refused: name it ./<dir>)";

/// A model or agent harness name the environment gave: one plain id.
const CONTEXT_CLASS: &[u8] = b"][ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._:/@+-";

/// Scratch this process holds — a staged payload, a staged stack or entry —
/// removed however it ends: on exit by `cleanup`, on HUP, INT or TERM by
/// `on_signal`, which reads the same paths from `SLOTS` (the sh body's
/// `trap trace_cleanup` and its 129, 130 and 143).
static STAGED: Mutex<Vec<PathBuf>> = Mutex::new(Vec::new());

/// The staged paths as the signal handler reads them: leaked C strings, null
/// when free. A process stages at most two files at once.
static SLOTS: [AtomicPtr<std::ffi::c_char>; 4] =
    [AtomicPtr::new(ptr::null_mut()), AtomicPtr::new(ptr::null_mut()), AtomicPtr::new(ptr::null_mut()), AtomicPtr::new(ptr::null_mut())];

extern "C" {
    fn _exit(status: std::ffi::c_int) -> !;
}

/// HUP, INT or TERM: every staged file goes, then exit 128 plus the signal.
/// Only async-signal-safe calls: atomic loads, unlink and _exit.
extern "C" fn on_signal(sig: std::ffi::c_int) {
    for slot in &SLOTS {
        let p = slot.load(Ordering::SeqCst);
        if !p.is_null() {
            // SAFETY: p is a CString leaked by `stage`, never freed.
            unsafe { crate::requirement::unlink(p) };
        }
    }
    // SAFETY: _exit ends the process at once, as the handler must.
    unsafe { _exit(128 + sig) }
}

pub fn stage(p: &Path) {
    static ONCE: std::sync::Once = std::sync::Once::new();
    ONCE.call_once(|| crate::requirement::on_terminating_signals(on_signal));
    STAGED.lock().unwrap_or_else(|e| e.into_inner()).push(p.to_path_buf());
    if let Ok(c) = std::ffi::CString::new(p.as_os_str().as_bytes()) {
        let raw = c.into_raw();
        if !SLOTS.iter().any(|s| s.compare_exchange(ptr::null_mut(), raw, Ordering::SeqCst, Ordering::SeqCst).is_ok()) {
            // SAFETY: raw came from into_raw just above and was stored nowhere.
            drop(unsafe { std::ffi::CString::from_raw(raw) });
        }
    }
}

pub fn unstage(p: &Path) {
    STAGED.lock().unwrap_or_else(|e| e.into_inner()).retain(|q| q != p);
    for slot in &SLOTS {
        let raw = slot.load(Ordering::SeqCst);
        // SAFETY: a non-null slot holds a CString leaked by `stage`.
        if !raw.is_null() && unsafe { std::ffi::CStr::from_ptr(raw) }.to_bytes() == p.as_os_str().as_bytes() {
            slot.store(ptr::null_mut(), Ordering::SeqCst);
        }
    }
}

fn cleanup() {
    for p in STAGED.lock().unwrap_or_else(|e| e.into_inner()).drain(..) {
        let _ = fs::remove_file(p);
    }
}

/// Leave with `code`, stdout flushed and scratch removed.
pub fn leave(code: u8) -> ! {
    let _ = io::stdout().flush();
    cleanup();
    std::process::exit(i32::from(code))
}

/// `die`: one `x trace:` line, exit 2.
pub fn die(why: impl AsRef<str>) -> ! {
    let _ = io::stdout().flush();
    eprintln!("x trace: {}", why.as_ref());
    leave(2)
}

pub fn usage() -> ! {
    let _ = io::stdout().flush();
    eprintln!("{USAGE}");
    leave(2)
}

pub fn out(bytes: &[u8]) {
    let mut o = io::stdout().lock();
    if o.write_all(bytes).is_err() {
        drop(o);
        leave(1);
    }
}

pub fn outln(s: &str) {
    out(format!("{s}\n").as_bytes());
}

pub fn quiet() -> bool {
    env::var("TRACE_QUIET").as_deref() == Ok("1")
}

/// git asked from `dir` (or the caller's directory), the inherited
/// repository-selection variables scrubbed, stderr closed: stdout with its
/// trailing newlines dropped, or None on a non-zero exit.
pub fn git_at(dir: Option<&Path>, args: &[&str], input: Option<&[u8]>) -> Option<String> {
    let mut c = Command::new("git");
    if let Some(d) = dir {
        c.arg("-C").arg(d);
    }
    c.args(args).env_remove("GIT_DIR").env_remove("GIT_WORK_TREE").stderr(Stdio::null());
    let o = run_with(c, input)?;
    o.0.then(|| String::from_utf8_lossy(&o.1).trim_end_matches('\n').to_string())
}

/// Run a command with `input` on its stdin (or none): (success, stdout).
pub fn run_with(mut c: Command, input: Option<&[u8]>) -> Option<(bool, Vec<u8>)> {
    c.stdin(if input.is_some() { Stdio::piped() } else { Stdio::null() }).stdout(Stdio::piped());
    let mut child = c.spawn().ok()?;
    if let Some(bytes) = input {
        let mut stdin = child.stdin.take()?;
        let bytes = bytes.to_vec();
        let feeder = std::thread::spawn(move || {
            let _ = stdin.write_all(&bytes);
        });
        let o = child.wait_with_output().ok()?;
        let _ = feeder.join();
        return Some((o.status.success(), o.stdout));
    }
    let o = child.wait_with_output().ok()?;
    Some((o.status.success(), o.stdout))
}

/// git's content hash of `bytes`, asked as `git hash-object --stdin`.
pub fn hash_bytes(bytes: &[u8]) -> String {
    git_at(None, &["hash-object", "--stdin"], Some(bytes)).unwrap_or_default()
}

/// `printf '%s\n' "$value" | grep -Eq "^($ere)$"`: some line of the value
/// matches whole.
pub fn matches(value: &str, ere: &str) -> bool {
    value.split('\n').any(|l| crate::ere::matches(l, ere))
}

pub fn is_file(p: &str) -> bool {
    fs::metadata(p).is_ok_and(|m| m.is_file())
}

pub fn is_dir(p: &str) -> bool {
    fs::metadata(p).is_ok_and(|m| m.is_dir())
}

pub fn exists(p: &str) -> bool {
    fs::metadata(p).is_ok()
}

pub fn readable(p: &str) -> bool {
    can(p.as_bytes(), R_OK)
}

fn searchable(p: &str) -> bool {
    can(p.as_bytes(), 1)
}

/// `sed -n 1p` of a file that is there, or nothing.
pub fn first_line(p: &str) -> String {
    if !is_file(p) {
        return String::new();
    }
    let bytes = fs::read(p).unwrap_or_default();
    let line = bytes.split(|&b| b == b'\n').next().unwrap_or(&[]);
    String::from_utf8_lossy(line).into_owned()
}

/// A glob `<dir>/*<suffix>`, sorted as a shell sorts it, dotfiles left out.
pub fn glob(dir: &str, suffix: &str) -> Vec<String> {
    let Ok(rd) = fs::read_dir(dir) else { return Vec::new() };
    let mut names: Vec<String> = rd
        .filter_map(Result::ok)
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .filter(|n| !n.starts_with('.') && n.ends_with(suffix) && n.len() >= suffix.len())
        .collect();
    names.sort();
    names.into_iter().map(|n| format!("{dir}/{n}")).collect()
}

/// UTC now, `2026-12-14T17:09:22Z`.
pub fn now_iso() -> String {
    stamp(now_secs(), true)
}

/// UTC today, asked of `date -u +%Y-%m-%d` as the sh reader asked it: the
/// command is the seam a suite pins the day at.
pub fn today() -> String {
    Command::new("date")
        .args(["-u", "+%Y-%m-%d"])
        .stderr(Stdio::null())
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|o| String::from_utf8_lossy(&o.stdout).trim_end_matches('\n').to_string())
        .unwrap_or_else(|| now_iso()[..10].to_string())
}

pub fn hostname() -> String {
    Command::new("uname")
        .arg("-n")
        .stderr(Stdio::null())
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim_end_matches('\n').to_string())
        .unwrap_or_default()
}

/// The run stack and its key for one checkout and session.
#[derive(Clone, Default)]
pub struct Key {
    pub toplevel: String,
    pub key: String,
    pub pointer: String,
    pub session: String,
    pub stack: String,
}

/// The identity an emit from here would stamp.
#[derive(Default)]
pub struct Identity {
    pub session: String,
    pub run: String,
    pub parent: String,
}

/// The state `trace.sh` kept while it ran.
pub struct Sh {
    pub here: String,
    pub tables: Tables,
    pub values: policy::Values,
    pub config_path: String,
    pub trace_dir: String,
    pub numbered: String,
    pub factory: String,
    pub root: String,
    pub key: Option<Key>,
    pub arg_session: String,
    pub stack_said: bool,
}

/// The names `trace.sh` emptied before it read the policy file: only the
/// policy may set them, never the environment.
const POLICY_ONLY: &[&str] = &["TRACE_NUMBERED_TYPES", "TRACE_FACTORY_IDS", "TRACE_AGENT_TYPES_DIR", "TRACE_FIX_WINDOW_DAYS"];

impl Sh {
    /// `trace_load_config`, and `_trace_here` before it.
    pub fn load() -> Sh {
        let script = env::var("AGENTIC_SDLC_SCRIPT").unwrap_or_default();
        let here = if script.is_empty() {
            super::toplevel().map(|t| t.join("scripts")).filter(|d| d.is_dir()).unwrap_or_else(|| PathBuf::from("."))
        } else {
            let d = crate::requirement::dirname(script.as_bytes());
            PathBuf::from(String::from_utf8_lossy(&d).into_owned())
        };
        let here = fs::canonicalize(&here).unwrap_or(here).to_string_lossy().into_owned();
        let tables = match fs::read_to_string(&script) {
            Ok(text) if !script.is_empty() => Tables::from_text(&text),
            _ => Tables::from_text(super::TRACE_SH),
        };
        let mut sh = Sh {
            here,
            tables,
            values: policy::Values::default(),
            config_path: String::new(),
            trace_dir: String::new(),
            numbered: String::new(),
            factory: String::new(),
            root: String::new(),
            key: None,
            arg_session: String::new(),
            stack_said: false,
        };
        sh.read_config();
        sh
    }

    fn read_config(&mut self) {
        let env_dir = env::var("TRACE_DIR").ok();
        let explicit = env::var("TRACE_CONFIG").unwrap_or_default();
        let path = if !explicit.is_empty() {
            if !is_file(&explicit) {
                die(format!("TRACE_CONFIG={explicit} does not exist."));
            }
            explicit
        } else {
            let root = self.git(&["rev-parse", "--show-toplevel"]).unwrap_or_default();
            let anchored = format!("{root}/scripts/trace.config.sh");
            let beside = format!("{}/trace.config.sh", self.here);
            if !root.is_empty() && is_file(&anchored) {
                anchored
            } else if is_file(&beside) {
                beside
            } else {
                String::new()
            }
        };
        if !path.is_empty() {
            let text = fs::read(&path).unwrap_or_else(|e| die(format!("{path}: cannot read it: {e}")));
            match policy::parse(&text) {
                Ok(v) => self.values = v,
                Err(line) => {
                    let _ = io::stdout().flush();
                    eprintln!("x {path}:{line}: not a comment, a blank or an assignment — a policy file is read, never run");
                    leave(78);
                }
            }
        }
        self.config_path = path;
        self.numbered = self.var("TRACE_NUMBERED_TYPES");
        self.factory = self.var("TRACE_FACTORY_IDS");
        for w in self.numbered.split([' ', '\t', '\n']).filter(|w| !w.is_empty()) {
            if !w.bytes().all(|b| b.is_ascii_lowercase()) {
                die(format!("TRACE_NUMBERED_TYPES word '{w}' in {} is not a lowercase type", self.config_path));
            }
        }
        for w in self.factory.split([' ', '\t', '\n']).filter(|w| !w.is_empty()) {
            let (t, p) = w.split_once('=').unwrap_or((w, w));
            let ok = w.contains('=')
                && self.numbered.split([' ', '\t', '\n']).any(|n| n == t)
                && !t.is_empty()
                && t.bytes().all(|b| b.is_ascii_lowercase())
                && !p.is_empty()
                && p.len() <= 8
                && p.bytes().all(|b| b.is_ascii_uppercase());
            if !ok {
                die(format!(
                    "TRACE_FACTORY_IDS word '{w}' in {} is not <type>=<PREFIX> — a type TRACE_NUMBERED_TYPES names, then 1 to 8 uppercase letters",
                    self.config_path
                ));
            }
        }
        self.trace_dir = match env_dir {
            Some(d) => d,
            None => self.policy_value("TRACE_DIR").unwrap_or_default(),
        };
    }

    fn policy_value(&self, name: &str) -> Option<String> {
        self.values.pairs().iter().find(|(n, _)| n == name).map(|(_, v)| String::from_utf8_lossy(v).into_owned())
    }

    /// A variable as the shell held it once the policy file was read: the
    /// policy's value, else the environment's — save the policy-only names.
    pub fn var(&self, name: &str) -> String {
        if let Some(v) = self.policy_value(name) {
            return v;
        }
        if POLICY_ONLY.contains(&name) {
            return String::new();
        }
        env::var(name).unwrap_or_default()
    }

    pub fn git(&self, args: &[&str]) -> Option<String> {
        git_at(Some(Path::new(&self.here)), args, None)
    }

    /// `trace_dir`: the resolved directory, or false when tracing is off.
    pub fn dir(&mut self) -> bool {
        let d = self.trace_dir.clone();
        if d.is_empty() {
            return false;
        }
        if d.starts_with('/') {
            self.root = d;
            return true;
        }
        let base = match self.git(&["rev-parse", "--path-format=absolute", "--git-common-dir"]) {
            Some(common) if !common.is_empty() => String::from_utf8_lossy(&crate::requirement::dirname(common.as_bytes())).into_owned(),
            _ => parent_physical(&self.here),
        };
        self.root = format!("{base}/{d}");
        true
    }

    /// `dir || { note; return 0; }` — the unconfigured no-op.
    pub fn dir_or_note(&mut self) -> bool {
        if self.dir() {
            return true;
        }
        unconfigured_note();
        false
    }

    pub fn check_subject(&self, v: &str) -> Result<(), String> {
        let (numbered, factory) = Policy::pairs(&self.numbered, &self.factory, "").unwrap_or_default();
        let p = Policy {
            tables: self.tables.clone(),
            trace_dir: None,
            numbered,
            factory,
            agent_types: String::new(),
            scripts: None,
            session: String::new(),
            run: String::new(),
            parent: String::new(),
        };
        p.check_subject(v)
    }

    pub fn run_id_ok(&self, v: &str) -> bool {
        matches(v, &self.tables.run_id_ere)
    }

    // ---- identity --------------------------------------------------------

    /// `trace_arg_session`: the last non-empty `session=` among the arguments.
    pub fn arg_session(&mut self, args: &[String]) {
        for a in args {
            if let Some(s) = a.strip_prefix("session=").filter(|s| !s.is_empty()) {
                self.arg_session = s.to_string();
            }
        }
    }

    /// `trace_key`: answered once per process.
    pub fn key(&mut self, top: Option<&str>) -> bool {
        if self.key.is_some() {
            return true;
        }
        let top = match top.filter(|t| !t.is_empty()) {
            Some(t) => t.to_string(),
            None => self.git(&["rev-parse", "--show-toplevel"]).filter(|t| !t.is_empty()).unwrap_or_else(|| parent_physical(&self.here)),
        };
        let key = hash_bytes(top.as_bytes());
        if key.is_empty() {
            return false;
        }
        let pointer = format!("{}/current/{key}", self.root);
        let mut k = Key { toplevel: top, key, pointer, session: String::new(), stack: String::new() };
        k.session = if !self.arg_session.is_empty() {
            self.arg_session.clone()
        } else if let Ok(s) = env::var("TRACE_SESSION") {
            s
        } else {
            self.pointer_session(&k.pointer)
        };
        k.stack = if session_ok(&k.session) { self.stack_name(&k.key, &k.session) } else { self.stack_name(&k.key, "") };
        self.key = Some(k);
        true
    }

    pub fn k(&self) -> &Key {
        self.key.as_ref().expect("the key was asked for")
    }

    pub fn stack_name(&self, key: &str, session: &str) -> String {
        if session.is_empty() {
            format!("{}/current/{key}.runs", self.root)
        } else {
            format!("{}/current/{key}.{session}.runs", self.root)
        }
    }

    fn pointer_session(&self, pointer: &str) -> String {
        let v = first_line(pointer);
        if v.is_empty() {
            return v;
        }
        if self.check_subject(&format!("session:{v}")).is_ok() {
            v
        } else {
            eprintln!("!  trace: {pointer} names a session that show could never match ('{v}') — this event carries no session.");
            String::new()
        }
    }

    /// `trace_stack_readable`, its note said once.
    pub fn stack_readable(&mut self) -> bool {
        let stack = self.k().stack.clone();
        if !exists(&stack) || readable(&stack) {
            return true;
        }
        if !self.stack_said {
            eprintln!("x  trace: the run stack at {stack} exists and cannot be read.");
        }
        self.stack_said = true;
        false
    }

    /// `trace_stack top|below|pair` of a stack file.
    pub fn stack_of_file(stack: &str, want: &str) -> Option<String> {
        if !exists(stack) {
            return Some(String::new());
        }
        if !readable(stack) {
            return None;
        }
        let bytes = fs::read(stack).ok()?;
        let text = String::from_utf8_lossy(&bytes);
        let lines = records(&text);
        let top = lines.last().copied().unwrap_or("");
        let below = if lines.len() >= 2 { lines[lines.len() - 2] } else { "" };
        Some(match want {
            "top" => top.to_string(),
            "below" => below.to_string(),
            _ if lines.len() >= 2 => format!("{top}\n{below}"),
            _ => top.to_string(),
        })
    }

    pub fn stack(&self, want: &str) -> String {
        Sh::stack_of_file(&self.k().stack, want).unwrap_or_default()
    }

    /// `trace_identity`.
    pub fn identity(&mut self) -> Identity {
        let session_set = env::var("TRACE_SESSION").ok();
        let run_set = env::var("TRACE_RUN").ok();
        let parent_set = env::var("TRACE_PARENT").ok();
        let mut id = Identity {
            session: session_set.clone().unwrap_or_default(),
            run: run_set.clone().unwrap_or_default(),
            parent: parent_set.clone().unwrap_or_default(),
        };
        if self.root.is_empty() {
            return id;
        }
        if !id.run.is_empty() && parent_set.is_none() && self.run_id_ok(&id.run) {
            id.parent = reg_field(&format!("{}/runs/{}", self.root, id.run), "parent");
        }
        if !self.key(None) {
            return id;
        }
        if session_set.is_none() {
            id.session = self.k().session.clone();
        }
        if run_set.is_none() && self.stack_readable() {
            id.run = self.stack("top");
            if parent_set.is_none() {
                id.parent = self.stack("below");
            }
        }
        id
    }

    /// The context an emit from here is written with.
    pub fn policy(&self, id: &Identity, dir: Option<&str>) -> Policy {
        let (numbered, factory) = Policy::pairs(&self.numbered, &self.factory, "").unwrap_or_default();
        let types = self.var("TRACE_AGENT_TYPES_DIR");
        let agent_types = if types.is_empty() || types.starts_with('/') { types } else { format!("{}/../{types}", self.here) };
        Policy {
            tables: self.tables.clone(),
            trace_dir: dir.filter(|d| !d.is_empty()).map(PathBuf::from),
            numbered,
            factory,
            agent_types,
            scripts: Some(PathBuf::from(&self.here)),
            session: id.session.clone(),
            run: id.run.clone(),
            parent: id.parent.clone(),
        }
    }

    /// One event written through the writer, exiting with its status on a
    /// refusal: `trace_emit … || exit $?`.
    pub fn write(&mut self, args: Vec<String>) {
        let dir = if self.dir() { self.root.clone() } else { String::new() };
        self.arg_session(&args);
        let id = self.identity();
        let policy = self.policy(&id, Some(&dir));
        let code = super::emit_with(&args, &policy);
        if code != 0 {
            leave(code);
        }
    }

    /// `trace_push`: the stack replaced by rename.
    fn push(&self, run: &str) {
        let stack = &self.k().stack;
        let parent = parent_of(stack);
        if fs::create_dir_all(&parent).is_err() {
            die(format!("cannot create {parent}"));
        }
        let mut body = Vec::new();
        if exists(stack) {
            body = fs::read(stack).unwrap_or_else(|_| die(format!("cannot read the run stack at {stack}")));
        }
        body.extend_from_slice(run.as_bytes());
        body.push(b'\n');
        replace(stack, &body);
    }

    fn pop(&self) {
        let stack = &self.k().stack;
        let bytes = fs::read(stack).unwrap_or_else(|_| die(format!("cannot read the run stack at {stack}")));
        replace(stack, &drop_last_line(&bytes));
    }

    // ---- the open-run registry ---------------------------------------------

    /// `trace_register`.
    fn register(&self, run: &str, parent: &str, opened: &str, session: &str) {
        let dir = format!("{}/runs", self.root);
        let tmp = format!("{}/tmp", self.root);
        if fs::create_dir_all(&dir).is_err() || fs::create_dir_all(&tmp).is_err() {
            die(format!("cannot create the open-run registry under {}", self.root));
        }
        let toplevel = self.key.as_ref().map(|k| k.toplevel.clone()).unwrap_or_default();
        let ppid = std::os::unix::process::parent_id();
        let mut body = String::new();
        for v in [
            format!("run={run}"),
            format!("parent={parent}"),
            format!("session={session}"),
            format!("checkout={toplevel}"),
            format!("opened={opened}"),
            format!("pid={ppid}"),
            format!("host={}", hostname()),
            format!("started={}", now_iso()),
        ] {
            body.push_str(&v.replace('\n', " "));
            body.push('\n');
        }
        let (stage_path, mut f) =
            mktemp(Path::new(&tmp), "run").unwrap_or_else(|_| die(format!("cannot stage an open-run registry entry under {tmp}")));
        stage(&stage_path);
        set_private(&stage_path);
        if f.write_all(body.as_bytes()).is_err() {
            die(format!("cannot stage the registry entry for {run}"));
        }
        drop(f);
        let dest = format!("{dir}/{run}");
        if fs::rename(&stage_path, &dest).is_err() {
            die(format!("cannot land the registry entry at {dest}"));
        }
        unstage(&stage_path);
    }

    /// `trace_unregister`.
    pub fn unregister(&self, run: &str) {
        if !self.run_id_ok(run) {
            return;
        }
        let f = format!("{}/runs/{run}", self.root);
        if let Err(e) = fs::remove_file(&f) {
            if e.kind() != io::ErrorKind::NotFound {
                eprintln!("!  trace: closed {run}, but its open-run registry entry at {f} could not be removed — runs will list it until it is.");
            }
        }
    }

    /// `trace_reg_state`.
    fn reg_state(&self, entry: &str) -> &'static str {
        if reg_field(entry, "opened") == "stack" {
            let run = entry.rsplit('/').next().unwrap_or("");
            let co = reg_field(entry, "checkout");
            if !co.is_empty() && !exists(&co) {
                return "stale";
            }
            let mut state = "stale";
            for stk in glob(&format!("{}/current", self.root), ".runs") {
                if !is_file(&stk) {
                    continue;
                }
                if !readable(&stk) {
                    state = "unknown";
                    continue;
                }
                if holds(&stk, run) {
                    return "live";
                }
            }
            return state;
        }
        let pid = reg_field(entry, "pid");
        if pid.is_empty() || !pid.bytes().all(|b| b.is_ascii_digit()) {
            return "unknown";
        }
        if reg_field(entry, "host") != hostname() {
            return "unknown";
        }
        let alive = Command::new("sh")
            .args(["-c", "kill -0 \"$1\" 2>/dev/null", "sh", &pid])
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|s| s.success());
        if alive {
            "live"
        } else {
            "stale"
        }
    }

    // ---- the subcommands ---------------------------------------------------

    /// `trace_id_cmd`.
    fn id_cmd(&self, args: &[String]) -> u8 {
        match args.len() {
            0 => {
                outln(&mint());
                return 0;
            }
            2 if args[0] == "--check" => {}
            _ => usage(),
        }
        if args[1].contains('\n') {
            return 1;
        }
        u8::from(!matches(&args[1], &self.tables.run_id_ere))
    }

    /// `trace_current`.
    fn current(&mut self, args: &[String]) -> u8 {
        if !args.is_empty() {
            usage();
        }
        if !self.dir_or_note() {
            return 0;
        }
        if !self.key(None) {
            die("cannot name this working tree's run stack: git could not hash its path");
        }
        if env::var_os("TRACE_RUN").is_none() && !self.stack_readable() {
            die("cannot read this session's run stack in this working tree");
        }
        let id = self.identity();
        if id.run.is_empty() {
            return 0;
        }
        if id.parent.is_empty() {
            outln(&id.run);
        } else {
            outln(&format!("{} {}", id.run, id.parent));
        }
        0
    }

    /// `trace_runs`.
    fn runs(&mut self, args: &[String]) -> u8 {
        if args.len() > 1 {
            usage();
        }
        if args.first().is_some_and(|a| a.len() > 1 && a.starts_with('-')) {
            usage();
        }
        if let Some(id) = args.first() {
            if !self.dir_or_note() {
                return 1;
            }
            if !self.run_id_ok(id) {
                return 1;
            }
            let f = format!("{}/runs/{id}", self.root);
            if !is_file(&f) {
                return 1;
            }
            let body = fs::read(&f).unwrap_or_else(|_| die(format!("the open-run registry entry at {f} exists and cannot be read")));
            let body = String::from_utf8_lossy(&body);
            let state = self.reg_state(&f);
            outln(&format!("{}\nstate={state}", body.trim_end_matches('\n')));
            return 0;
        }
        if !self.dir_or_note() {
            return 0;
        }
        let dir = format!("{}/runs", self.root);
        if !is_dir(&dir) {
            return 0;
        }
        if !(readable(&dir) && searchable(&dir)) {
            die(format!("the open-run registry at {dir} cannot be listed"));
        }
        let mut text = String::new();
        for f in glob(&dir, "") {
            if !is_file(&f) {
                continue;
            }
            let name = f.rsplit('/').next().unwrap_or("").to_string();
            if !self.run_id_ok(&name) {
                continue;
            }
            if !readable(&f) {
                die(format!("the open-run registry entry at {f} exists and cannot be read"));
            }
            let parent = reg_field(&f, "parent");
            text.push_str(&format!(
                "{name} {} {} {} {}\n",
                reg_field(&f, "opened"),
                self.reg_state(&f),
                reg_field(&f, "started"),
                if parent.is_empty() { "-" } else { &parent }
            ));
        }
        out(text.as_bytes());
        0
    }

    /// `trace_blob`.
    fn blob(&mut self, args: &[String]) -> u8 {
        if args.len() != 1 {
            usage();
        }
        if args[0].len() > 1 && args[0].starts_with('-') {
            usage();
        }
        if !self.dir_or_note() {
            return 0;
        }
        let src = &args[0];
        let tmp = format!("{}/tmp", self.root);
        if fs::create_dir_all(&tmp).is_err() {
            die(format!("cannot create {tmp}"));
        }
        let (staged, mut f) = mktemp(Path::new(&tmp), "payload").unwrap_or_else(|_| die("cannot stage the payload"));
        stage(&staged);
        set_private(&staged);
        if src == "-" {
            if io::copy(&mut io::stdin().lock(), &mut f).is_err() {
                die("cannot stage the payload arriving on standard input");
            }
        } else {
            if !is_file(src) {
                die(format!("--blob {src}: no such file"));
            }
            let copied = fs::File::open(src).and_then(|mut i| io::copy(&mut i, &mut f));
            if copied.is_err() {
                die(format!("--blob {src}: cannot be read"));
            }
        }
        drop(f);
        let bytes = fs::read(&staged).unwrap_or_default();
        let hash = hash_bytes(&bytes);
        if hash.is_empty() {
            die("--blob: git could not hash the staged payload, and git's hash is the blob's name");
        }
        let dest = format!("{}/blobs/{}/{hash}", self.root, &hash[..2.min(hash.len())]);
        if is_file(&dest) {
            let _ = fs::remove_file(&staged);
            unstage(&staged);
        } else {
            let parent = parent_of(&dest);
            if fs::create_dir_all(&parent).is_err() {
                die(format!("cannot create the blob store under {}", self.root));
            }
            if fs::rename(&staged, &dest).is_err() {
                die(format!("cannot move the payload into {dest}"));
            }
            unstage(&staged);
        }
        outln(&format!("{hash} {}", bytes.len()));
        0
    }

    /// `trace_emit`: the writer, reached through the forward.
    fn emit(&mut self, args: &[String]) -> u8 {
        let mut dry = false;
        let mut skip = false;
        for a in args {
            if skip {
                skip = false;
                continue;
            }
            match a.as_str() {
                "--dry-run" => dry = true,
                "--blob" => skip = true,
                _ => {}
            }
        }
        let dir = if self.dir() {
            self.root.clone()
        } else if !dry {
            unconfigured_note();
            return 0;
        } else {
            String::new()
        };
        self.arg_session(args);
        let id = self.identity();
        let policy = self.policy(&id, Some(&dir));
        super::emit_with(args, &policy)
    }

    /// `trace_reject_owned`.
    fn reject_owned(cmd: &str, args: &[String]) {
        for a in args {
            if a.starts_with("kind=") || a.starts_with("run=") || a.starts_with("parent=") {
                die(format!("{cmd} sets {} itself — drop it", a.split('=').next().unwrap_or("")));
            } else if a.starts_with("data.kit=") {
                if cmd == "begin" {
                    die("begin sets data.kit itself, from VERSION — drop it");
                }
            } else if a.starts_with("skill=") {
                if cmd == "begin" {
                    die("begin sets skill itself — it is the positional argument — drop it");
                }
            } else if a.starts_with('-') {
                usage();
            }
        }
    }

    /// `trace_kit_version`.
    fn kit_version(&self) -> String {
        let f = format!("{}/../VERSION", self.here);
        if !is_file(&f) {
            return String::new();
        }
        let text = String::from_utf8_lossy(&fs::read(&f).unwrap_or_default()).into_owned();
        for l in text.split('\n') {
            let Some(rest) = l.strip_prefix("shared-layer:") else { continue };
            let v = rest.trim_matches([' ', '\t', '\r', '\x0b', '\x0c']);
            let b = v.as_bytes();
            let ok = b.len() >= 2
                && b[0].is_ascii_digit()
                && b[b.len() - 1].is_ascii_digit()
                && b.iter().all(|c| c.is_ascii_digit() || *c == b'.');
            if ok {
                return v.to_string();
            }
        }
        String::new()
    }

    /// `trace_begin`.
    fn begin(&mut self, args: &[String]) -> u8 {
        let mut args = args.to_vec();
        let detached = args.first().is_some_and(|a| a == "--detached");
        if detached {
            args.remove(0);
        }
        if args.is_empty() {
            usage();
        }
        let skill = args.remove(0);
        if skill.is_empty() || skill.starts_with('-') || skill.contains('=') {
            usage();
        }
        Sh::reject_owned("begin", &args);
        self.arg_session(&args);
        if !self.dir() {
            unconfigured_note();
            if detached {
                outln(&mint());
            }
            return 0;
        }
        if !self.key(None) {
            die("cannot name this working tree's run stack: git could not hash its path");
        }
        let run = mint();
        let kit = self.kit_version();
        if !kit.is_empty() {
            args.push(format!("data.kit={kit}"));
        }
        let named: Vec<String> =
            args.iter().filter(|a| a.starts_with("model=") || a.starts_with("harness=")).map(|a| a.split('=').next().unwrap_or("").to_string()).collect();
        for f in ["model", "harness"] {
            if named.iter().any(|n| n == f) {
                continue;
            }
            let v = env::var(if f == "model" { "TRACE_MODEL" } else { "TRACE_HARNESS" }).unwrap_or_default();
            if v.is_empty() {
                continue;
            }
            if context_ok(&v) {
                args.push(format!("{f}={v}"));
            } else if !quiet() {
                eprintln!("!  trace: the environment's {f} is not a plain id, so run.start leaves it out");
            }
        }
        let id = self.identity();
        let mut line = vec!["kind=run.start".to_string(), format!("skill={skill}"), format!("run={run}")];
        if !id.run.is_empty() {
            line.push(format!("parent={}", id.run));
        }
        line.extend(args);
        let policy = self.policy(&id, Some(&self.root.clone()));
        let code = super::emit_with(&line, &policy);
        if code != 0 {
            leave(code);
        }
        if detached {
            self.register(&run, &id.run, "detached", &id.session);
        } else {
            self.register(&run, &id.run, "stack", &id.session);
            self.push(&run);
        }
        outln(&run);
        0
    }

    /// `trace_end`.
    fn end(&mut self, args: &[String]) -> u8 {
        match args.first().map(String::as_str) {
            Some("--unregistered") => return self.end_unregistered(&args[1..]),
            Some("--stale") => return self.end_stale(&args[1..]),
            _ => {}
        }
        let mut args = args.to_vec();
        let mut want = String::new();
        let mut named = false;
        if let Some(a) = args.first() {
            let flagish = a.starts_with('-') || a.chars().skip(1).any(|c| c == '=');
            if !flagish {
                named = true;
                want = args.remove(0);
            }
        }
        Sh::reject_owned("end", &args);
        self.arg_session(&args);
        if !self.dir_or_note() {
            return 0;
        }
        if !named {
            die("end closes only the run it names — sh scripts/trace.sh end <run>, the id your begin printed; a bare end closes nothing (#769)");
        }
        if want.is_empty() {
            die("end was handed an empty run id — name the run your begin printed");
        }
        if !session_ok(&want) {
            usage();
        }
        if !self.key(None) {
            die("cannot name this working tree's run stack: git could not hash its path");
        }
        let entry = format!("{}/runs/{want}", self.root);
        if self.run_id_ok(&want) && reg_field(&entry, "opened") == "detached" {
            let parent = reg_field(&entry, "parent");
            let mut line = vec!["kind=run.end".to_string(), format!("run={want}")];
            if !parent.is_empty() {
                line.push(format!("parent={parent}"));
            }
            line.extend(args);
            self.write(line);
            self.unregister(&want);
            return 0;
        }
        if !self.stack_readable() {
            die("cannot close a run this working tree's stack will not answer for");
        }
        let run = self.stack("top");
        if run.is_empty() {
            die("no run is open for this session in this working tree — begin opens one, end closes it");
        }
        if want != run {
            die(format!(
                "the run open for this session in this working tree is {run}, not {want} — end <run> closes only the run it names, and a run nested in it ends first"
            ));
        }
        let parent = self.stack("below");
        let mut line = vec!["kind=run.end".to_string(), format!("run={run}")];
        if !parent.is_empty() {
            line.push(format!("parent={parent}"));
        }
        line.extend(args);
        self.write(line);
        self.pop();
        self.unregister(&run);
        0
    }

    /// The reason among the arguments of a closing form, refusing an outcome.
    fn closing_reason(form: &str, args: &[String]) -> String {
        let mut reason = String::new();
        for a in args {
            if a.starts_with("outcome=") {
                die(format!("end --{form} sets outcome itself — it is always stopped — drop it"));
            }
            if let Some(r) = a.strip_prefix("reason=") {
                reason = r.to_string();
            }
        }
        reason
    }

    /// `trace_end_unregistered`.
    fn end_unregistered(&mut self, args: &[String]) -> u8 {
        if args.is_empty() {
            usage();
        }
        let run = args[0].clone();
        let rest = &args[1..];
        if run.starts_with('-') || run.chars().skip(1).any(|c| c == '=') {
            usage();
        }
        let reason = Sh::closing_reason("unregistered", rest);
        Sh::reject_owned("end", rest);
        self.arg_session(rest);
        if reason.is_empty() {
            die("end --unregistered needs reason=<text> — why the run is closed by somebody other than its owner");
        }
        if !self.run_id_ok(&run) {
            die(format!("'{run}' is not a run id — sh scripts/trace.sh end --unregistered <run> reason=<text>"));
        }
        if !self.dir_or_note() {
            return 0;
        }
        if exists(&format!("{}/runs/{run}", self.root)) {
            die(format!(
                "{run} is in the open-run registry — its owner ends it by name, sh scripts/trace.sh end {run}; --unregistered closes only a run with no entry"
            ));
        }
        let log = self
            .run_ends(&run)
            .unwrap_or_else(|| die(format!("cannot read the event log under {}/events — no verdict on {run}", self.root)));
        if log.contains("end") {
            die(format!("{run} already has a run.end — it is closed"));
        }
        if !log.starts_with("start") {
            die(format!("no run.start names {run} — no run of that id was opened in this trace"));
        }
        let parent = log.trim_start_matches("start").trim_start_matches(' ').to_string();
        let live = self.live_stacks_holding(&run).unwrap_or_else(|| {
            die(format!("cannot tell whether {run} is on a live run stack — a stack or the worktree list will not answer"))
        });
        if !live.is_empty() {
            die(format!(
                "{run} is on a run stack of {live}, a checkout that still exists — end it there by name, sh scripts/trace.sh end {run}, with the session its stack is keyed on"
            ));
        }
        let mut line = vec!["kind=run.end".to_string(), format!("run={run}")];
        if !parent.is_empty() {
            line.push(format!("parent={parent}"));
        }
        line.push("outcome=stopped".to_string());
        line.extend(rest.iter().cloned());
        line.push("data.via=unregistered".to_string());
        self.write(line);
        0
    }

    /// `trace_end_stale`.
    fn end_stale(&mut self, args: &[String]) -> u8 {
        if args.is_empty() {
            usage();
        }
        let run = args[0].clone();
        let rest = &args[1..];
        if run.starts_with('-') || run.chars().skip(1).any(|c| c == '=') {
            usage();
        }
        let reason = Sh::closing_reason("stale", rest);
        Sh::reject_owned("end", rest);
        self.arg_session(rest);
        if reason.is_empty() {
            die("end --stale needs reason=<text> — why the run is closed by somebody other than its owner");
        }
        if !self.run_id_ok(&run) {
            die(format!("'{run}' is not a run id — sh scripts/trace.sh end --stale <run> reason=<text>"));
        }
        if !self.dir_or_note() {
            return 0;
        }
        let f = format!("{}/runs/{run}", self.root);
        if !exists(&f) {
            die(format!(
                "{run} has no open-run registry entry — end --stale closes only a registered run; one with a run.start and no entry closes with sh scripts/trace.sh end --unregistered {run} reason=<text>"
            ));
        }
        if !readable(&f) {
            die(format!("the open-run registry entry at {f} exists and cannot be read"));
        }
        if reg_field(&f, "opened") != "stack" {
            die(format!("{run} is a detached run — on no stack, it is ended by id from anywhere: sh scripts/trace.sh end {run}"));
        }
        let co = reg_field(&f, "checkout");
        if co.is_empty() {
            die(format!("the registry entry of {run} names no checkout — no verdict on whether it still exists"));
        }
        if exists(&co) {
            die(format!(
                "{run} was begun in {co}, a checkout that still exists — end it there by name, sh scripts/trace.sh end {run}, with the session its stack is keyed on"
            ));
        }
        let log = self
            .run_ends(&run)
            .unwrap_or_else(|| die(format!("cannot read the event log under {}/events — no verdict on {run}", self.root)));
        if log.contains("end") {
            die(format!("{run} already has a run.end — it is closed"));
        }
        let key = hash_bytes(co.as_bytes());
        if key.is_empty() {
            die(format!("cannot name the run stack of {co}: git could not hash its path"));
        }
        let mut stacks = Vec::new();
        let current = format!("{}/current", self.root);
        let mut candidates = vec![format!("{current}/{key}.runs")];
        candidates.extend(glob(&current, ".runs").into_iter().filter(|p| p.starts_with(&format!("{current}/{key}.")) && p != &format!("{current}/{key}.runs")));
        for stk in candidates {
            if !exists(&stk) {
                continue;
            }
            if !readable(&stk) {
                die(format!("the run stack at {stk} exists and cannot be read — no verdict on {run}"));
            }
            if holds(&stk, &run) {
                stacks.push(stk);
            }
        }
        let parent = reg_field(&f, "parent");
        let mut line = vec!["kind=run.end".to_string(), format!("run={run}")];
        if !parent.is_empty() {
            line.push(format!("parent={parent}"));
        }
        line.push("outcome=stopped".to_string());
        line.extend(rest.iter().cloned());
        line.push("data.via=stale".to_string());
        self.write(line);
        for stk in stacks {
            let bytes = fs::read(&stk).unwrap_or_else(|_| die(format!("cannot read the run stack at {stk}")));
            let text = String::from_utf8_lossy(&bytes);
            let kept: String = records(&text).into_iter().filter(|l| *l != run).map(|l| format!("{l}\n")).collect();
            replace(&stk, kept.as_bytes());
        }
        self.unregister(&run);
        0
    }

    /// `trace_run_ends`: `start [<parent>]`, ` end`, from the log's
    /// envelopes; None when an event file cannot be read.
    pub fn run_ends(&self, run: &str) -> Option<String> {
        let mut start: Option<String> = None;
        let mut has_start = false;
        let mut has_end = false;
        for f in self.files("") {
            if !readable(&f) {
                return None;
            }
            let bytes = fs::read(&f).ok()?;
            for line in byte_records(&bytes) {
                let env = super::read::envelope(line);
                if !contains(env, format!(",\"run\":\"{run}\"").as_bytes()) {
                    continue;
                }
                if contains(env, b",\"kind\":\"run.end\"") {
                    has_end = true;
                } else if contains(env, b",\"kind\":\"run.start\"") {
                    let p = super::read::match_quoted(env, b",\"parent\":\"").map(|v| String::from_utf8_lossy(v).into_owned()).unwrap_or_default();
                    if start.is_none() {
                        start = Some(p);
                    }
                    has_start = true;
                }
            }
        }
        let mut say = String::new();
        if has_start {
            say = "start".to_string();
            let p = start.unwrap_or_default();
            if !p.is_empty() {
                say.push(' ');
                say.push_str(&p);
            }
        }
        if has_end {
            if !say.is_empty() {
                say.push(' ');
            }
            say.push_str("end");
        }
        Some(say)
    }

    /// `trace_live_stacks_holding`.
    fn live_stacks_holding(&self, run: &str) -> Option<String> {
        let dir = format!("{}/current", self.root);
        if !is_dir(&dir) {
            return Some(String::new());
        }
        if !(readable(&dir) && searchable(&dir)) {
            return None;
        }
        let mut keys: Vec<String> = Vec::new();
        for stk in glob(&dir, ".runs") {
            if !is_file(&stk) {
                continue;
            }
            if !readable(&stk) {
                return None;
            }
            if !holds(&stk, run) {
                continue;
            }
            let base = stk.rsplit('/').next().unwrap_or("");
            keys.push(base.split('.').next().unwrap_or("").to_string());
        }
        if keys.is_empty() {
            return Some(String::new());
        }
        let list = self.git(&["worktree", "list", "--porcelain"])?;
        let mut outp = String::new();
        for wt in list.split('\n').filter_map(|l| l.strip_prefix("worktree ")) {
            if !is_dir(wt) {
                continue;
            }
            let Some(top) = git_at(Some(Path::new(wt)), &["rev-parse", "--show-toplevel"], None) else { continue };
            let key = hash_bytes(top.as_bytes());
            if keys.contains(&key) {
                outp.push_str(&top);
                outp.push('\n');
            }
        }
        Some(outp.trim_end_matches('\n').to_string())
    }

    /// `trace_stack_of`.
    fn stack_of(&mut self, args: &[String]) -> u8 {
        if args.is_empty() || args.len() > 2 {
            usage();
        }
        let dir = args[0].clone();
        if dir.is_empty() || dir.starts_with('-') || dir.starts_with("session=") {
            usage();
        }
        let mut all = false;
        match args.get(1).map(String::as_str).unwrap_or("session=") {
            "session=" => {}
            "--all" => all = true,
            s if s.starts_with("session=") => {
                if !session_ok(&s["session=".len()..]) {
                    usage();
                }
            }
            _ => usage(),
        }
        self.arg_session(&args[1..]);
        if !self.dir_or_note() {
            return 0;
        }
        let both = git_at(Some(Path::new(&dir)), &["rev-parse", "--path-format=absolute", "--git-common-dir", "--show-toplevel"], None).unwrap_or_default();
        let (common, top) = match both.split_once('\n') {
            Some((c, t)) => (c.to_string(), t.to_string()),
            None => (both.clone(), both.clone()),
        };
        let own = self.git(&["rev-parse", "--path-format=absolute", "--git-common-dir"]).unwrap_or_default();
        if common.is_empty() || common != own {
            die(format!("{dir} is not a checkout of the repository this script lives in — its run stack is not this trace's"));
        }
        if !self.key(Some(&top)) {
            die(format!("cannot name the run stack of {dir}: git could not hash its path"));
        }
        if all {
            self.stack_tops(&dir);
            return 0;
        }
        if !self.stack_readable() {
            die(format!("cannot read the run stack of {dir}"));
        }
        let pair = Sh::stack_of_file(&self.k().stack, "pair").unwrap_or_else(|| die(format!("cannot read the run stack of {dir}")));
        if !pair.is_empty() {
            outln(&pair);
        }
        0
    }

    /// `trace_stack_tops`.
    fn stack_tops(&mut self, dir: &str) {
        let key = self.k().key.clone();
        let own = self.stack_name(&key, "");
        let current = format!("{}/current", self.root);
        if is_dir(&current) && (!readable(&current) || !searchable(&current)) {
            die(format!("cannot list the run stacks of {dir}: {current} cannot be read"));
        }
        let mut stacks = vec![own.clone()];
        let prefix = format!("{}.", own.trim_end_matches(".runs"));
        stacks.extend(glob(&current, ".runs").into_iter().filter(|p| p.starts_with(&prefix) && *p != own));
        let mut text = String::new();
        for stk in stacks {
            if !exists(&stk) {
                continue;
            }
            if let Some(k) = self.key.as_mut() {
                k.stack = stk.clone();
            }
            if !self.stack_readable() {
                die(format!("cannot read the run stack of {dir}"));
            }
            let top = Sh::stack_of_file(&stk, "top").unwrap_or_else(|| die(format!("cannot read the run stack of {dir}")));
            if !top.is_empty() {
                text.push_str(&top);
                text.push('\n');
            }
        }
        out(text.as_bytes());
    }

    /// `trace_files [<since>]`: the event files, oldest first.
    pub fn files(&self, since: &str) -> Vec<String> {
        glob(&format!("{}/events", self.root), ".jsonl")
            .into_iter()
            .filter(|f| exists(f))
            .filter(|f| {
                let name = f.rsplit('/').next().unwrap_or("").trim_end_matches(".jsonl");
                since.is_empty() || name >= since
            })
            .collect()
    }
}

/// The parent of a directory, physically: `cd <dir>/.. && pwd -P`.
fn parent_physical(dir: &str) -> String {
    let p = format!("{dir}/..");
    fs::canonicalize(&p).map(|c| c.to_string_lossy().into_owned()).unwrap_or(p)
}

pub fn parent_of(p: &str) -> String {
    String::from_utf8_lossy(&crate::requirement::dirname(p.as_bytes())).into_owned()
}

/// `trace_reg_field`: the field's value, or nothing.
pub fn reg_field(entry: &str, field: &str) -> String {
    let Ok(bytes) = fs::read(entry) else { return String::new() };
    let text = String::from_utf8_lossy(&bytes);
    let prefix = format!("{field}=");
    text.split('\n').find_map(|l| l.strip_prefix(&prefix)).unwrap_or("").to_string()
}

/// `trace_session_ok`.
pub fn session_ok(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'.' || b == b'_' || b == b'-')
}

/// `trace_context_ok`.
fn context_ok(v: &str) -> bool {
    let b = v.as_bytes();
    !b.is_empty() && !v.contains('\n') && b[0].is_ascii_alphanumeric() && b.len() <= 128 && b[1..].iter().all(|c| CONTEXT_CLASS.contains(c))
}

/// `trace_id`: a fresh run id.
pub fn mint() -> String {
    super::run_id(now_secs())
}

/// awk's records of a text: its lines, a final newline closing the last.
pub fn records(text: &str) -> Vec<&str> {
    let t = text.strip_suffix('\n').unwrap_or(text);
    if t.is_empty() && text.is_empty() {
        return Vec::new();
    }
    t.split('\n').collect()
}

pub fn byte_records(bytes: &[u8]) -> Vec<&[u8]> {
    if bytes.is_empty() {
        return Vec::new();
    }
    let t = bytes.strip_suffix(b"\n").unwrap_or(bytes);
    t.split(|&b| b == b'\n').collect()
}

pub fn contains(hay: &[u8], needle: &[u8]) -> bool {
    find(hay, needle).is_some()
}

pub fn find(hay: &[u8], needle: &[u8]) -> Option<usize> {
    if needle.is_empty() {
        return Some(0);
    }
    hay.windows(needle.len()).position(|w| w == needle)
}

/// `grep -qxF -- <run> <stack>`.
fn holds(stack: &str, run: &str) -> bool {
    let Ok(bytes) = fs::read(stack) else { return false };
    String::from_utf8_lossy(&bytes).split('\n').any(|l| l == run)
}

fn drop_last_line(bytes: &[u8]) -> Vec<u8> {
    let recs = byte_records(bytes);
    let mut out = Vec::new();
    for r in recs.iter().take(recs.len().saturating_sub(1)) {
        out.extend_from_slice(r);
        out.push(b'\n');
    }
    out
}

/// A file replaced by rename: staged beside it, then moved over it.
fn replace(target: &str, body: &[u8]) {
    let dir = parent_of(target);
    let name = target.rsplit('/').next().unwrap_or("stack");
    let (staged, mut f) = mktemp(Path::new(&dir), name).unwrap_or_else(|_| die(format!("cannot stage the run stack beside {target}")));
    stage(&staged);
    set_private(&staged);
    if f.write_all(body).is_err() {
        die(format!("cannot stage the run stack at {}", staged.display()));
    }
    drop(f);
    if fs::rename(&staged, target).is_err() {
        die(format!("cannot replace the run stack at {target}"));
    }
    unstage(&staged);
}

/// mktemp's mode, 0600.
fn set_private(p: &Path) {
    use std::os::unix::fs::PermissionsExt;
    let _ = fs::set_permissions(p, fs::Permissions::from_mode(0o600));
}

/// `agentic-sdlc trace <subcommand> …`, reached through the forward.
pub fn main(args: &[String]) -> u8 {
    if args.is_empty() {
        usage();
    }
    let cmd = args[0].as_str();
    let rest = &args[1..];
    let mut sh = Sh::load();
    let code = match cmd {
        "emit" => sh.emit(rest),
        "blob" => sh.blob(rest),
        "begin" => sh.begin(rest),
        "end" => sh.end(rest),
        "show" => super::read::show(&mut sh, rest),
        "summary" => super::read::summary(&mut sh, rest),
        "export" => super::read::export(&mut sh, rest),
        "verify" => super::read::verify_cmd(&mut sh, rest),
        "dir" => {
            if sh.dir() {
                outln(&sh.root);
            }
            0
        }
        "stack" => sh.stack_of(rest),
        "current" => sh.current(rest),
        "id" => sh.id_cmd(rest),
        "runs" => sh.runs(rest),
        "record" => super::record::record(&mut sh, rest),
        "outcomes" => super::outcomes::outcomes(&mut sh, rest),
        _ => usage(),
    };
    leave(code)
}
