//! The guards: the TDD pairing guard (`tdd-pairing-guard`), its CI caller
//! (`tdd-pairing-guard-ci`) and the guards policy every judge here reads
//! (PRD-18, T-118). The ports of `scripts/tdd-pairing-guard.sh`,
//! `scripts/tdd-pairing-guard-ci.sh` and the loader half of
//! `scripts/guards.lib.sh`; each sh file is now its forward, and the contract
//! — the arguments, the lines, the exit statuses — is written in its header.
//!
//! The guards policy is read through the policy-file parser, never sourced:
//! a line that is not a comment, a blank or an assignment fails with the
//! parser's one line and exit 78 (docs/specs/port.md, ruling 8), and a name
//! the file does not assign is not taken from the environment. Where it is
//! found is the library's resolution order, unchanged: `GUARDS_CONFIG`, then
//! the checkout's own `scripts/guards.config.sh` only when the checkout is
//! the guard's own, then the one beside the guard; with `POLICY_BASE` set,
//! the file as that ref has it, through the policy reader beside the guard.
//!
//! Patterns are matched by `grep -E`, as the sh tool matched them, so a
//! policy's expression means what it meant.

use crate::policy;
use crate::requirement::{self as req, cat, chomp, env_nonempty, grep, grep_q, is_file, os, physical, sort_u, toplevel};
use std::ffi::OsString;
use std::io::Write;
use std::os::unix::ffi::OsStringExt;
use std::process::Stdio;

/// One stderr line, the parts joined.
pub fn say(parts: &[&[u8]]) {
    let _ = std::io::stderr().write_all(&cat(&[&parts.concat(), b"\n"]));
}

/// Bytes on stdout, flushed, so a child's output that follows is in order.
pub fn print(bytes: &[u8]) {
    let mut o = std::io::stdout().lock();
    let _ = o.write_all(bytes).and_then(|()| o.flush());
}

/// What `policy_at_base` (scripts/guards.lib.sh) answers.
pub enum AtBase {
    Copy(Vec<u8>),
    /// An override outside the judging set: read as given.
    Outside,
    /// Fails closed, with the reader's `fail-closed` line when it gave one.
    Closed(Vec<u8>),
}

/// `policy_at_base`: the policy reader beside the judge (`here`) asked, in
/// `top`, for `default` — or for the override, when it names a file inside
/// `top` — at `base`. Every account goes through `say`.
pub fn policy_at_base(here: &[u8], top: &[u8], over: Option<&[u8]>, base: &[u8], default: &[u8], say: &dyn Fn(&[&[u8]])) -> AtBase {
    let path = match over {
        Some(o) => {
            let mut abs = if o.starts_with(b"/") {
                o.to_vec()
            } else {
                let cwd = std::env::current_dir().ok().and_then(|d| std::fs::canonicalize(d).ok()).unwrap_or_default();
                cat(&[&cwd.into_os_string().into_vec(), b"/", o])
            };
            if let Some(dir) = physical(&req::dirname(&abs)) {
                let name = abs.rsplit(|&c| c == b'/').next().unwrap_or(&[]).to_vec();
                abs = cat(&[&dir, b"/", &name]);
            }
            match abs.strip_prefix(cat(&[top, b"/"]).as_slice()) {
                Some(p) => p.to_vec(),
                None => return AtBase::Outside,
            }
        }
        None => default.to_vec(),
    };
    let reader = req::join(here, "policy.sh");
    if here.is_empty() || !is_file(&reader) {
        say(&[b"policy: POLICY_BASE is set but no policy reader sits beside the judge (", &reader, b"); the policy at ", base, b" cannot be read."]);
        return AtBase::Closed(Vec::new());
    }
    let out = crate::spawn::command("sh")
        .arg(os(&reader))
        .arg("read")
        .arg(os(&path))
        .arg("--base")
        .arg(os(base))
        .current_dir(req::path(top))
        .env_remove("AGENTIC_SDLC_SCRIPT")
        .stdin(Stdio::null())
        .output();
    let Ok(out) = out else {
        say(&[b"policy: the policy reader gave no answer for ", &path, b" at ", base, b" (exit 1)."]);
        return AtBase::Closed(Vec::new());
    };
    let copy = chomp(out.stdout);
    let why = chomp(out.stderr);
    let rc = out.status.code().unwrap_or(1);
    match rc {
        0 => {}
        2 => {
            if why.windows(18).any(|w| w == b"not a judging file") {
                return AtBase::Outside;
            }
            say(&[&why]);
            say(&[b"policy: the policy reader could not read ", &path, b" at ", base, b" (exit 2)."]);
            return AtBase::Closed(Vec::new());
        }
        _ => {
            if copy.starts_with(b"fail-closed ") {
                return AtBase::Closed(copy);
            }
            if !why.is_empty() {
                say(&[&why]);
            }
            say(&[b"policy: the policy reader gave no answer for ", &path, b" at ", base, format!(" (exit {rc}).").as_bytes()]);
            return AtBase::Closed(Vec::new());
        }
    }
    if !is_file(&copy) {
        say(&[b"policy: the policy reader named no readable copy of ", &path, b" at ", base, b"."]);
        return AtBase::Closed(Vec::new());
    }
    AtBase::Copy(copy)
}

/// The guards policy as read: each name the file assigns, its value.
#[derive(Default)]
pub struct Policy(policy::Values);

impl Policy {
    /// `${NAME:-}`: the value, empty when the file assigns none.
    pub fn get(&self, name: &str) -> &[u8] {
        self.0.get(name).unwrap_or_default()
    }
    /// The value of a name the file assigns, an empty one included.
    pub fn assigned(&self, name: &str) -> Option<&[u8]> {
        self.0.get(name)
    }
    /// Each name the file assigns and its value, in first-assignment order.
    pub fn pairs(&self) -> &[(String, Vec<u8>)] {
        self.0.pairs()
    }
}

/// What loading the guards policy gives.
pub enum Load {
    Loaded(Policy),
    /// No policy found: each judge decides what that means for it.
    Unconfigured,
    /// `POLICY_BASE` is set and the policy cannot be read there; the
    /// reader's `fail-closed` line, when it gave one, already on stderr.
    Closed(Vec<u8>),
    /// The run ends with this status; its account is on stderr.
    Exit(u8),
}

/// A policy file read through the policy-file parser.
pub fn read_policy(file: &[u8]) -> Load {
    let text = match std::fs::read(req::path(file)) {
        Ok(t) => t,
        Err(e) => {
            say(&[b"x ", file, format!(": cannot read it: {e}").as_bytes()]);
            return Load::Exit(2);
        }
    };
    match policy::parse(&text) {
        Ok(values) => Load::Loaded(Policy(values)),
        Err(line) => {
            say(&[b"x ", file, format!(":{line}: not a comment, a blank or an assignment \u{2014} a policy file is read, never run").as_bytes()]);
            Load::Exit(78)
        }
    }
}

/// `guards_load_config <here>`: the resolution order, the working tree's.
/// With no `here` to anchor it, only `GUARDS_CONFIG` is read.
fn load_config(here: &[u8]) -> Load {
    if let Some(named) = env_nonempty("GUARDS_CONFIG") {
        if !is_file(&named) {
            say(&[b"guards: GUARDS_CONFIG=", &named, b" does not exist."]);
            return Load::Exit(2);
        }
        return read_policy(&named);
    }
    if here.is_empty() {
        return Load::Unconfigured;
    }
    if let Some(root) = toplevel(None).filter(|r| !r.is_empty()) {
        let file = cat(&[&root, b"/scripts/guards.config.sh"]);
        if is_file(&file) {
            let own = toplevel(Some(here)).unwrap_or_default();
            if root == own {
                return read_policy(&file);
            }
            let own: &[u8] = if own.is_empty() { b"unknown" } else { &own };
            say(&[
                b"guards: refusing to source ",
                &file,
                " \u{2014} it belongs to the repository this process is standing in, not to the guard's own (".as_bytes(),
                own,
                b"). A config is code; set GUARDS_CONFIG to cross repositories on purpose.",
            ]);
            return Load::Unconfigured;
        }
    }
    let beside = req::join(here, "guards.config.sh");
    if is_file(&beside) {
        return read_policy(&beside);
    }
    Load::Unconfigured
}

/// The repository that owns `here`, as a refusal names it, when it is not
/// `top`; None when it is.
pub fn foreign_owner(here: &[u8], top: &[u8]) -> Option<Vec<u8>> {
    let own = toplevel(Some(here)).and_then(|o| physical(&o)).unwrap_or_default();
    (top != own).then(|| if own.is_empty() { b"unknown".to_vec() } else { own })
}

/// `guards_load_policy <here>`: the working tree's policy with `POLICY_BASE`
/// unset, else the base's, never falling back to the working tree's.
pub fn load_policy(here: &[u8]) -> Load {
    let Some(base) = env_nonempty("POLICY_BASE") else { return load_config(here) };
    let Some(top) = toplevel(None).and_then(|t| physical(&t)) else {
        say(&[b"guards: POLICY_BASE is set but this is not a git working tree."]);
        return Load::Closed(Vec::new());
    };
    let over = env_nonempty("GUARDS_CONFIG");
    if over.is_none() {
        let anchor: &[u8] = if here.is_empty() { b"/" } else { here };
        if let Some(own) = foreign_owner(anchor, &top) {
            say(&[
                b"guards: refusing to read ",
                &top,
                b"'s guards policy at ",
                &base,
                " \u{2014} it belongs to the repository this process is standing in, not to the guard's own (".as_bytes(),
                &own,
                b"). Set GUARDS_CONFIG to cross repositories on purpose.",
            ]);
            return Load::Closed(Vec::new());
        }
    }
    match policy_at_base(here, &top, over.as_deref(), &base, b"scripts/guards.config.sh", &say) {
        AtBase::Copy(copy) => read_policy(&copy),
        AtBase::Outside => load_config(here),
        AtBase::Closed(line) => {
            if !line.is_empty() {
                say(&[&line]);
            }
            Load::Closed(line)
        }
    }
}

/// A git command's stdout as `$(…)` keeps it, or None when it fails; its
/// stderr dropped.
pub fn git_quiet(args: &[&[u8]]) -> Option<Vec<u8>> {
    let o = crate::spawn::command("git").args(args.iter().map(|a| os(a))).stdin(Stdio::null()).stderr(Stdio::null()).output().ok()?;
    o.status.success().then(|| chomp(o.stdout))
}

/// `^[A-Za-z_][A-Za-z0-9_]*$`.
fn is_name(v: &[u8]) -> bool {
    matches!(v.first(), Some(c) if c.is_ascii_alphabetic() || *c == b'_') && v.iter().all(|c| c.is_ascii_alphanumeric() || *c == b'_')
}

/// `list_entries <rev>`: the list file at `rev` with the variable's one line
/// emptied in place, and the entries on that line, sorted as `sort -u` sorts
/// them. None unless the file holds exactly one such line.
fn list_entries(rev: &[u8], file: &[u8], var: &[u8]) -> Option<(Vec<u8>, Vec<Vec<u8>>)> {
    let blob = crate::spawn::command("git")
        .arg("show")
        .arg(os(&cat(&[rev, b":", file])))
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()
        .filter(|o| o.status.success())?
        .stdout;
    let lead = cat(&[var, b"="]);
    let rows = req::lines(&blob);
    let mut hit = rows.iter().filter(|l| l.starts_with(&lead));
    let line = *hit.next()?;
    if hit.next().is_some() {
        return None;
    }
    let mut rest: Vec<u8> = rows.iter().map(|l| if l.starts_with(&lead) { lead.clone() } else { l.to_vec() }).collect::<Vec<_>>().join(&b'\n');
    if blob.ends_with(b"\n") {
        rest.push(b'\n');
    }
    let value = &line[lead.len()..];
    let value = value.strip_prefix(b"\"").unwrap_or(value);
    let value = value.strip_suffix(b"\"").unwrap_or(value);
    let words: Vec<&[u8]> = value.split(|&c| c == b' ' || c == b'\t').filter(|w| !w.is_empty()).collect();
    let sorted = if words.is_empty() { Vec::new() } else { sort_u(&words.join(&b'\n')) };
    Some((rest, req::lines(&sorted).into_iter().map(<[u8]>::to_vec).collect()))
}

/// `list_only`: the entries the list file gained, when its only change is
/// entries the rule allows — none removed, at least one added, each matching
/// the entry pattern and naming a file the range adds.
fn list_only(base: &[u8], head: &[u8], file: &[u8], var: &[u8], entry_re: &[u8]) -> Option<Vec<Vec<u8>>> {
    let (old_rest, old) = list_entries(base, file, var)?;
    let (new_rest, new) = list_entries(head, file, var)?;
    if old_rest != new_rest || old.iter().any(|o| !new.contains(o)) {
        return None;
    }
    let added: Vec<Vec<u8>> = new.iter().filter(|n| !old.contains(n)).cloned().collect();
    let adds = git_quiet(&[b"diff", b"--name-only", b"--diff-filter=A", base, head]).unwrap_or_default();
    let adds = req::lines(&adds);
    let mut ok = !added.is_empty();
    // The sh loop read `$added` from a here-document: none is one empty line.
    let each: Vec<&[u8]> = if added.is_empty() { vec![b""] } else { added.iter().map(Vec::as_slice).collect() };
    for e in each {
        if !(grep_q(entry_re, e) && adds.contains(&e)) {
            ok = false;
        }
    }
    ok.then_some(added)
}

const LIB_USAGE: &[u8] = b"usage: agentic-sdlc guards-lib guards_load_config [<dir>] | guards_load_policy [<dir>] | policy_at_base <dir> <top> <override> <path> | policy_value <copy> <NAME>";

/// `agentic-sdlc guards-lib <function> …`: what `scripts/guards.lib.sh`'s
/// function forwards run. The status is the sh function's; what that function
/// left in the caller's variables is on stdout, since a child sets none.
pub fn lib_run(args: &[OsString]) -> u8 {
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    let args: Vec<&[u8]> = args.iter().map(Vec::as_slice).collect();
    let loaded = |load: Load| match load {
        Load::Loaded(p) => req::emit(&p.0.render(), 0),
        Load::Unconfigured => 1,
        Load::Closed(_) => 3,
        Load::Exit(code) => code,
    };
    let here = args.get(1).copied().unwrap_or_default();
    match args.as_slice() {
        [b"guards_load_config"] | [b"guards_load_config", _] => loaded(load_config(here)),
        [b"guards_load_policy"] | [b"guards_load_policy", _] => loaded(load_policy(here)),
        [b"policy_at_base", here, top, over, path] => {
            let base = env_nonempty("POLICY_BASE").unwrap_or_default();
            let (line, code) = match policy_at_base(here, top, Some(*over).filter(|o| !o.is_empty()), &base, path, &say) {
                AtBase::Copy(copy) => (copy, 0),
                AtBase::Outside => (Vec::new(), 1),
                AtBase::Closed(line) => (line, 3),
            };
            if line.is_empty() {
                return code;
            }
            req::emit(&cat(&[&line, b"\n"]), code)
        }
        [b"policy_value", copy, name] => match read_policy(copy) {
            Load::Loaded(p) => req::emit(p.get(&String::from_utf8_lossy(name)), 0),
            Load::Exit(code) => code,
            Load::Unconfigured | Load::Closed(_) => 2,
        },
        _ => {
            say(&[LIB_USAGE]);
            2
        }
    }
}

const PAIRING_USAGE: &[u8] = b"usage: tdd-pairing-guard.sh <base-ref> <head-ref> [--label <text>] [--hint <text>]";

/// `agentic-sdlc tdd-pairing-guard …`, its exit status.
pub fn pairing_run(args: &[OsString]) -> u8 {
    match req::forward_dir("tdd-pairing-guard") {
        Ok(here) => pairing(&here, &args.iter().map(|a| a.clone().into_vec()).collect::<Vec<_>>()),
        Err(code) => code,
    }
}

/// The pairing rule on a range, judged from `here`, the guard's directory.
pub fn pairing(here: &[u8], args: &[Vec<u8>]) -> u8 {
    let usage = || {
        say(&[PAIRING_USAGE]);
        2
    };
    let mut label = b"tdd-pairing-guard".to_vec();
    let mut hint = b"Write the failing test first.".to_vec();
    let (mut base, mut head) = (Vec::new(), Vec::new());
    let mut i = 0;
    while i < args.len() {
        match args[i].as_slice() {
            b"--label" | b"--hint" => {
                let Some(v) = args.get(i + 1) else { return usage() };
                if args[i] == b"--label" {
                    label = v.clone();
                } else {
                    hint = v.clone();
                }
                i += 2;
            }
            a if a.starts_with(b"-") => return usage(),
            a => {
                if base.is_empty() {
                    base = a.to_vec();
                } else if head.is_empty() {
                    head = a.to_vec();
                } else {
                    return usage();
                }
                i += 1;
            }
        }
    }
    if base.is_empty() || head.is_empty() {
        return usage();
    }

    let policy = match load_policy(here) {
        Load::Loaded(p) => p,
        Load::Unconfigured => Policy::default(),
        Load::Closed(_) => {
            let at = env_nonempty("POLICY_BASE").unwrap_or_default();
            say(&[b"x ", &label, b": the guards policy at POLICY_BASE=", &at, " cannot be read \u{2014} failing closed, never passing.".as_bytes()]);
            return 3;
        }
        Load::Exit(code) => return code,
    };
    let source_re = policy.get("GUARD_SOURCE_RE");
    let exclude_re = policy.get("GUARD_SOURCE_EXCLUDE_RE");
    let test_re = policy.get("GUARD_TEST_RE");

    if source_re.is_empty() {
        if std::env::var_os("TDD_PAIRING_GUARD_QUIET").is_none_or(|q| q != "1") {
            say(&[b"!  ", &label, ": TDD pairing guard is INACTIVE \u{2014} no source patterns configured.".as_bytes()]);
            say(&[b"   Set GUARD_SOURCE_RE in scripts/guards.config.sh to turn it on."]);
            say(&[b"   Until then source changes can land with no test changes and nothing will say so."]);
        }
        return 0;
    }
    if test_re.is_empty() {
        say(&[b"x ", &label, b": GUARD_TEST_RE is empty in scripts/guards.config.sh."]);
        say(&[b"  With no way to recognise a test file the guard would fail every source change."]);
        return 2;
    }

    let Some(changed) = git_quiet(&[b"diff", b"--name-only", b"--diff-filter=ACM", &base, &head]) else {
        say(&[b"x ", &label, b": cannot diff ", &base, b"..", &head, b" (TDD pairing guard)."]);
        return 2;
    };
    if changed.is_empty() {
        return 0;
    }

    // Tests are subtracted from source first: the pairing question is asked
    // about production files only.
    let mut src = grep("-Ev", test_re, &grep("-E", source_re, &changed));
    if !exclude_re.is_empty() {
        src = grep("-Ev", exclude_re, &src);
    }
    let tests = grep("-E", test_re, &changed);

    let list_file = policy.get("GUARD_LIST_FILE");
    let list_var = policy.get("GUARD_LIST_VAR");
    let entry_re = policy.get("GUARD_LIST_ENTRY_RE");
    if !list_file.is_empty() && !entry_re.is_empty() && is_name(list_var) && req::lines(&src).contains(&list_file) {
        if let Some(added) = list_only(&base, &head, list_file, list_var, entry_re) {
            src = req::lines(&src).into_iter().filter(|l| *l != list_file).collect::<Vec<_>>().join(&b'\n');
            say(&[
                "\u{b7} ".as_bytes(),
                &label,
                b": ",
                list_file,
                b" changes only ",
                list_var,
                b" entries for files this range adds, not counted as source: ",
                &added.join(&b' '),
            ]);
        }
    }

    if !src.is_empty() && tests.is_empty() {
        say(&[b""]);
        say(&[b"x ", &label, b": source changes with no test changes (TDD pairing guard):"]);
        for l in req::lines(&src) {
            say(&[b"    ", l]);
        }
        say(&[b"  ", &hint]);
        return 1;
    }
    0
}

const EXEMPT_LABEL: &str = "tdd-exempt";

/// The label lookup the sh caller ran, by node itself: an absent, unreadable
/// or unparseable payload, or no node, is not exempt.
const LABEL_JS: &str = r#"
  const fs = require("node:fs");
  const payload = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
  const labels = payload?.pull_request?.labels ?? [];
  process.exit(labels.some((l) => l?.name === process.argv[2]) ? 0 : 1);
"#;

fn exempt() -> bool {
    let Some(event) = env_nonempty("GITHUB_EVENT_PATH") else { return false };
    if !is_file(&event) {
        return false;
    }
    crate::spawn::command("node")
        .arg("-e")
        .arg(LABEL_JS)
        .arg(os(&event))
        .arg(EXEMPT_LABEL)
        .stdin(Stdio::inherit())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

/// `agentic-sdlc tdd-pairing-guard-ci`: the pull request's merge-base range
/// judged by the pairing rule, the exemption label read from the event.
pub fn ci_run(_args: &[OsString]) -> u8 {
    let here = match req::forward_dir("tdd-pairing-guard-ci") {
        Ok(h) => h,
        Err(code) => return code,
    };
    let (Some(base_sha), Some(head_sha)) = (env_nonempty("BASE_SHA"), env_nonempty("HEAD_SHA")) else {
        say(&[b"x ci: BASE_SHA and HEAD_SHA must be set (the PR's base/head commits)."]);
        return 2;
    };
    if exempt() {
        print(format!("::notice title=TDD pairing guard::Skipped \u{2014} this PR carries the `{EXEMPT_LABEL}` label. The source-changes-need-test-changes rule was NOT enforced here; the label is the record of that choice.\n").as_bytes());
        return 0;
    }
    let Some(base) = git_quiet(&[b"merge-base", &base_sha, &head_sha]).filter(|b| !b.is_empty()) else {
        say(&[
            b"x ci: cannot find the merge base of ",
            &base_sha,
            b" and ",
            &head_sha,
            b" (is the checkout shallow? this job needs fetch-depth: 0).",
        ]);
        return 2;
    };
    let hint = format!("Write the failing test first, or label this PR `{EXEMPT_LABEL}` to override the gate on the record.");
    pairing(&here, &[base, head_sha, b"--label".to_vec(), b"ci".to_vec(), b"--hint".to_vec(), hint.into_bytes()])
}
