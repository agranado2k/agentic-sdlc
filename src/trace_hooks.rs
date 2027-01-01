//! The Claude Code adapter's trace hooks and its two trace-side guards (PRD-18,
//! T-128): `session-start`, `session-end`, `subagent-stop`, `tool-pre` and
//! `tool-post` record, `spawn-guard` and `tool-pre-guard` refuse. Each hook's
//! file is the forward to its command, and its header is the contract; this
//! module is what they share, the port of the functions they took from
//! `hook.lib.sh`. The library itself stays sh for the root guard, until its
//! own ticket.
//!
//! AN OBSERVER NEVER FAILS A SESSION: it exits 0 whatever happened, and says
//! nothing on stdout but the behind note's one JSON object. The two guards
//! exit 2 to refuse a call, and 0 on every other path.
//!
//! The decision trace is asked as the hooks always asked it, through
//! `sh scripts/trace.sh` from the repository the hooks live in, and a
//! transcript or a tool payload is read by the Node readers beside them.

mod guard;
mod handed;
mod session;
mod stop;
mod tool;
mod usage;
mod wait;

use crate::policy;
use crate::requirement::{cat, chomp, env_nonempty, forward_dir_of, is_file, is_space, join, lines, os, path, physical, trim_start};
use crate::sibling::{base, digits, find, run as ran, Ran};
use std::io::Read;
use std::os::unix::ffi::OsStringExt;
use std::process::{Command, Stdio};

/// The agent harness's own name, on every event that says who wrote it.
const HARNESS: (&str, &[u8]) = ("harness", b"claude-code");

/// `agentic-sdlc <stem>` for one of the seven, its exit status.
pub fn run(stem: &str) -> u8 {
    let guard = matches!(stem, "spawn-guard" | "tool-pre-guard");
    let hook = match Hook::open(stem) {
        Ok(h) => h,
        // 2 is the agent harness's block status, and no observer's to give.
        Err(code) => return if guard { code } else { 1 },
    };
    match stem {
        "session-start" => session::start(hook.read()),
        "session-end" => session::end(hook.read()),
        "subagent-stop" => stop::stop(hook.read()),
        "tool-pre" => tool::pre(hook),
        "tool-post" => tool::post(hook),
        "spawn-guard" => return guard::spawn(&hook.read()),
        _ => return guard::command(&hook.read()),
    }
    0
}

/// One event's fields, `key=value` each, in the order they are written.
type Fields = Vec<Vec<u8>>;

/// The fields of `(key, value)` pairs.
fn fields(pairs: &[(&str, &[u8])]) -> Fields {
    pairs.iter().map(|(k, v)| crate::agent_dispatch::field(k, v)).collect()
}

/// A hook at work: where it lives, its payload, and the run its events carry
/// when that is not the environment's own answer.
#[derive(Clone)]
struct Hook {
    /// The hooks' own directory, the Node readers beside them.
    here: Vec<u8>,
    /// The repository they live in.
    repo: Vec<u8>,
    json: Vec<u8>,
    run: Option<Vec<u8>>,
    parent: Option<Vec<u8>>,
}

impl Hook {
    fn open(stem: &str) -> Result<Hook, u8> {
        let here = forward_dir_of(stem, &format!("the adapter's hooks/{stem}.sh"))?;
        let here = physical(&here).unwrap_or(here);
        let up = join(&here, "../../..");
        let repo = physical(&up).unwrap_or(up);
        Ok(Hook { here, repo, json: Vec::new(), run: None, parent: None })
    }

    /// The payload read, as `$(cat)` kept it.
    fn read(mut self) -> Hook {
        let mut text = Vec::new();
        let _ = std::io::stdin().read_to_end(&mut text);
        text.retain(|&c| c != 0);
        self.json = chomp(text);
        self
    }

    /// The payload's top-level string value for `key`, its escapes kept, or
    /// empty: the last one on the first line that holds one. The key is
    /// matched with its quotes and after a `{`, a `,` or a blank, so
    /// `transcript_path` never reads `agent_transcript_path`, and a key quoted
    /// inside a string value, escaped, never answers.
    fn field(&self, key: &str) -> Vec<u8> {
        let quoted = format!("\"{key}\"");
        let on_line = |l: &[u8]| {
            (1..l.len()).rev().find_map(|i| {
                if !(matches!(l[i - 1], b'{' | b',') || is_space(l[i - 1])) {
                    return None;
                }
                let rest = trim_start(l[i..].strip_prefix(quoted.as_bytes())?, is_space).strip_prefix(b":")?;
                let value = trim_start(rest, is_space).strip_prefix(b"\"")?;
                value.iter().position(|&c| c == b'"').map(|end| value[..end].to_vec())
            })
        };
        lines(&self.json).into_iter().find_map(on_line).unwrap_or_default()
    }

    /// `sh scripts/trace.sh <args…>` from the repository, so a relative
    /// TRACE_CONFIG resolves against it; its stdout kept, and its stderr the
    /// caller's unless `hushed`.
    fn trace(&self, args: &[&[u8]], hushed: bool) -> Ran {
        let mut c = self.asking(args);
        c.stderr(if hushed { Stdio::null() } else { Stdio::inherit() });
        match c.output() {
            Ok(o) => Ran { code: o.status.code(), out: o.stdout, err: Vec::new() },
            Err(_) => Ran { code: None, out: Vec::new(), err: Vec::new() },
        }
    }

    fn asking(&self, args: &[&[u8]]) -> Command {
        let mut c = base("sh");
        c.arg("scripts/trace.sh").args(args.iter().map(|a| os(a))).current_dir(path(&self.repo)).env("TRACE_QUIET", "1").stdin(Stdio::null());
        for (name, value) in [("TRACE_RUN", &self.run), ("TRACE_PARENT", &self.parent)] {
            if let Some(v) = value {
                c.env(name, os(v));
            }
        }
        c
    }

    /// One event: `own`'s fields, then `shared`'s. A refusal is the trace's
    /// own stderr line and nothing more.
    fn emit(&self, own: &[(&str, &[u8])], shared: &[Vec<u8>]) {
        let own = fields(own);
        let args: Vec<&[u8]> = [&b"emit"[..]].into_iter().chain(own.iter().chain(shared).map(Vec::as_slice)).collect();
        self.trace(&args, false);
    }

    /// The trace directory, or none when tracing is off or the ask failed. A
    /// policy file the trace refuses is said on stderr by the ask itself,
    /// unless `hushed`: the hooks that run on every call stay silent, since
    /// the session hooks have said it. Asked ONCE per hook.
    fn dir(&self, hushed: bool) -> Option<Vec<u8>> {
        let asked = self.trace(&[b"dir"], hushed);
        Some(asked.text()).filter(|d| asked.ok() && !d.is_empty())
    }

    /// A trace policy value a hook reads for itself: the environment's, an
    /// empty one included, else the policy file's. A file that is missing or
    /// that the parser refuses names none; the trace, asked for its directory,
    /// is what says a refused one.
    fn setting(&self, name: &str) -> Vec<u8> {
        if let Some(v) = std::env::var_os(name) {
            return v.into_vec();
        }
        let file = match env_nonempty("TRACE_CONFIG") {
            Some(f) if f.starts_with(b"/") => f,
            Some(f) => cat(&[&self.repo, b"/", &f]),
            None => join(&self.repo, "scripts/trace.config.sh"),
        };
        if is_file(&file) { assigned(&std::fs::read(path(&file)).unwrap_or_default(), name) } else { Vec::new() }
    }

    /// Whether tool capture is asked for, TRACE_TOOLS.
    fn tools_on(&self) -> bool {
        !self.setting("TRACE_TOOLS").is_empty()
    }

    /// Whether the environment, or an earlier answer, already names a run.
    fn has_run(&self) -> bool {
        self.run.is_some() || std::env::var_os("TRACE_RUN").is_some()
    }

    /// Carry `run` from here on, and `parent` unless one is already named.
    fn carry(&mut self, run: Vec<u8>, parent: Vec<u8>) {
        self.run = Some(run);
        if self.parent.is_none() && std::env::var_os("TRACE_PARENT").is_none() {
            self.parent = Some(parent);
        }
    }

    /// The record a guard leaves of a refusal: one `note`, `outcome=denied`,
    /// on the session and the call the payload names, when each is an id.
    fn deny(&self, rule: &str, why: &[u8], more: &[(&str, &[u8])]) {
        let mut all = vec![("kind", &b"note"[..]), HARNESS, ("outcome", b"denied"), ("data.rule", rule.as_bytes())];
        all.extend_from_slice(more);
        let (sid, call) = (self.field("session_id"), self.field("tool_use_id"));
        let subject = cat(&[b"session:", &sid]);
        if id_ok(&sid) {
            all.extend([("subject", &subject[..]), ("session", &sid)]);
        }
        if id_ok(&call) {
            all.push(("data.tool_use_id", &call));
        }
        all.push(("reason", why));
        self.emit(&all, &[]);
    }
}

/// Whether a payload's value is an identifier a hook may use: letters, digits,
/// dot, dash and underscore. It is queryable, since the trace matches a subject
/// exactly, and it is safe in a path and in the file the agent harness sources.
fn id_ok(v: &[u8]) -> bool {
    !v.is_empty() && v.iter().all(|&c| c.is_ascii_alphanumeric() || b"._-".contains(&c))
}

/// A path whose leading `~` is the home directory.
fn expand(p: Vec<u8>) -> Vec<u8> {
    let home = || env_nonempty("HOME").unwrap_or_else(|| b"~".to_vec());
    match p.strip_prefix(b"~") {
        Some(rest) if rest.is_empty() || rest.starts_with(b"/") => cat(&[&home(), rest]),
        _ => p,
    }
}

/// The first `n` bytes.
fn clip(v: &[u8], n: usize) -> &[u8] {
    &v[..v.len().min(n)]
}

/// What a policy file's text assigns to `name`; nothing when it does not, and
/// nothing from a file the parser refuses, which is never run.
fn assigned(text: &[u8], name: &str) -> Vec<u8> {
    policy::parse(text).ok().and_then(|v| v.get(name).map(<[u8]>::to_vec)).unwrap_or_default()
}

/// A policy's whole number of at most five digits with no leading zero: none
/// for an empty value, `Err` with what a refusal may quote of any other, one
/// line of at most 60 bytes.
fn whole_number(v: &[u8]) -> Result<Option<i64>, Vec<u8>> {
    if v.is_empty() {
        return Ok(None);
    }
    if digits(v) && v.len() <= 5 && (v == b"0" || v[0] != b'0') {
        return Ok(crate::budget::number(v));
    }
    let line: Vec<u8> = v.iter().copied().filter(|&c| c != b'\n').collect();
    Err(clip(&line, 60).to_vec())
}

/// A Node reader beside the hooks, `input` on its stdin: what it left.
fn reader(hook: &Hook, name: &str, args: &[&[u8]], input: &[u8]) -> Ran {
    let mut c = base("node");
    c.arg(os(&join(&hook.here, name))).args(args.iter().map(|a| os(a)));
    ran(c, Some(input))
}

/// Why a reader refused: its own line, opening with `x <name>:`, over a
/// runtime's chatter before it, else the first line; 300 bytes at most.
fn why_of(err: &[u8], name: &str) -> Vec<u8> {
    let own = format!("x {name}:");
    let all = lines(err);
    let line = all.iter().find(|l| l.starts_with(own.as_bytes())).or(all.first());
    line.map(|l| clip(l, 300).to_vec()).unwrap_or_default()
}

/// `said`, or `fallback` when it is empty.
fn or<'a>(said: &'a [u8], fallback: &'a str) -> &'a [u8] {
    if said.is_empty() { fallback.as_bytes() } else { said }
}

/// What a line says of a JSON key: the text after each `"key":`, blanks
/// around the colon allowed.
fn keyed<'a>(line: &'a [u8], key: &str) -> impl Iterator<Item = &'a [u8]> {
    let quoted = format!("\"{key}\"").into_bytes();
    let mut rest = line;
    std::iter::from_fn(move || loop {
        let at = find(rest, &quoted)?;
        rest = &rest[at + quoted.len()..];
        if let Some(value) = trim_start(rest, is_space).strip_prefix(b":") {
            return Some(trim_start(value, is_space));
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn payload(json: &[u8]) -> Hook {
        Hook { here: Vec::new(), repo: Vec::new(), json: json.to_vec(), run: None, parent: None }
    }

    #[test]
    fn a_field_is_read_by_its_quoted_key() {
        let h = payload(br#"{"agent_transcript_path":"/b","transcript_path":"/a","note":"\"agent_id\":\"x\"","agent_id": "y"}"#);
        assert_eq!(h.field("transcript_path"), b"/a");
        assert_eq!(h.field("agent_id"), b"y");
        assert_eq!(h.field("cwd"), b"");
        assert_eq!(payload(b"{\n  \"cwd\": \"/r\",\n  \"cwd\": \"/s\"\n}").field("cwd"), b"/r");
        assert_eq!(payload(br#"{"cwd":"unclosed"#).field("cwd"), b"");
    }

    #[test]
    fn a_policy_number_is_short_with_no_leading_zero() {
        assert_eq!(whole_number(b""), Ok(None));
        assert_eq!(whole_number(b"0"), Ok(Some(0)));
        assert_eq!(whole_number(b"99999"), Ok(Some(99999)));
        for bad in [&b"0100"[..], b"1s", b"123456", b"-5"] {
            assert_eq!(whole_number(bad), Err(bad.to_vec()));
        }
        assert_eq!(whole_number(&[b'x'; 90]).unwrap_err().len(), 60);
    }

    #[test]
    fn a_policy_file_is_read_and_never_run() {
        assert_eq!(assigned(b"# c\nTRACE_TOOLS=1\nTRACE_AGENT_WAIT_MS='250'\n", "TRACE_AGENT_WAIT_MS"), b"250");
        assert_eq!(assigned(b"TRACE_TOOLS=1\n", "TRACE_BEHIND_WARN"), b"");
        assert_eq!(assigned(b"TRACE_TOOLS=1\ntouch ran\n", "TRACE_TOOLS"), b"");
    }

    // The suite's own scan of what the hooks write reads their sh files, which
    // are forwards: each word a module writes as an outcome is held here, for
    // every kind that module writes one on, to the trace's own table.
    #[test]
    fn every_outcome_the_hooks_write_is_declared_for_its_kind() {
        let modules: [(&str, &[&str], usize); 5] = [
            (include_str!("trace_hooks.rs"), &["note"], 1),
            (include_str!("trace_hooks/session.rs"), &["session.start"], 1),
            (include_str!("trace_hooks/stop.rs"), &["agent.stop"], 2),
            (include_str!("trace_hooks/usage.rs"), &["agent.stop", "session.usage"], 3),
            (include_str!("trace_hooks/tool.rs"), &["tool.use"], 4),
        ];
        let declared = crate::trace::Tables::from_text(include_str!("../scripts/trace.sh")).outcomes;
        for (text, kinds, count) in modules {
            let code = text.split("#[cfg(test)]").next().unwrap();
            let words: Vec<&str> = code.lines().filter(|l| !l.trim_start().starts_with("//")).flat_map(outcomes_on).collect();
            assert_eq!(words.len(), count, "{kinds:?}: {words:?}");
            for (kind, word) in kinds.iter().flat_map(|k| words.iter().map(move |w| (k, w))) {
                assert_eq!(crate::trace::check_outcome(kind, word, &declared), Ok(()));
            }
        }
    }

    /// The one-word byte strings a line of code writes as its `outcome`, the
    /// field after it left out.
    fn outcomes_on(line: &str) -> Vec<&str> {
        let after = line.split_once("outcome").map_or("", |(_, rest)| rest);
        let after = after.split("(\"").next().unwrap_or_default();
        let literals = after.split("b\"").skip(1).filter_map(|r| r.split('"').next());
        literals.filter(|w| !w.is_empty() && w.bytes().all(|c| c.is_ascii_lowercase())).collect()
    }

    #[test]
    fn a_reader_is_quoted_over_its_runtime() {
        assert_eq!(why_of(b"(node:1) Warning\nx tool-payload: no\n", "tool-payload"), b"x tool-payload: no");
        assert_eq!(why_of(b"node: bad option\nmore\n", "tool-payload"), b"node: bad option");
        assert_eq!(why_of(b"", "tool-payload"), b"");
    }

    #[test]
    fn a_home_path_expands_and_no_other() {
        std::env::var_os("HOME").expect("a home directory");
        assert!(expand(b"~/a".to_vec()).ends_with(b"/a") && !expand(b"~/a".to_vec()).starts_with(b"~"));
        assert_eq!(expand(b"~x/a".to_vec()), b"~x/a");
    }
}
