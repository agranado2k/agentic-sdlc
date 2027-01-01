//! `agentic-sdlc root-guard` — the PreToolUse hook that keeps an agent's edits
//! out of the root checkout (PRD-18, T-127). The port of the agent harness
//! adapter's `root-guard.sh`, whose file is now its forward; the contract —
//! what it refuses, what it lets through, its limits as a tripwire, exit 2 to
//! block and 0 to pass, nothing ever on stdout — is written in that file's
//! header.
//!
//! A call it cannot judge, for a payload it cannot parse, a root it cannot
//! resolve or a library it cannot load, goes to the gate `root-guard-open`
//! (open.rs; PRD-19 R16): let through or refused as its mode says. A tool it
//! does not know is exit 0. The root is the adapter library's `hook_root`,
//! asked of the library itself.

mod command;
mod open;
mod record;

use crate::checkout::{default_base, git_path, Checkout};
use crate::guards::say;
use crate::held::Guard;
use crate::json;
use crate::requirement::{cat, chomp, env_nonempty, forward_dir_of, is_space, join, lines, os, path, physical, toplevel, trim_start};
use crate::ruling::agent_marker;
use crate::sibling::{git, s};
use command::Step;
use std::io::Read;
use std::process::{Command, Stdio};

/// The links a path is followed through before it is taken as written.
const MAX_LINKS: usize = 8;

/// A refusal: the lines on stderr, a path in them byte for byte.
type Refusal = Vec<u8>;

/// `agentic-sdlc root-guard`, its exit status.
pub fn run() -> u8 {
    let here = match forward_dir_of("root-guard", "the adapter's hooks/root-guard.sh") {
        Ok(h) => h,
        Err(code) => return code,
    };
    // Git is asked of the directory named, whatever repository the caller's
    // environment selects.
    std::env::remove_var("GIT_DIR");
    std::env::remove_var("GIT_WORK_TREE");
    let gate = open::Gate::from(&here);
    let root = match hook_root(&here) {
        Ok(r) => r,
        Err(cause) => return gate.map_or(0, |g| g.case(cause)),
    };
    let marker = git_path(&root, b"--git-common-dir").map(|d| join(&d, "risk-switch-tripped"));
    let mut payload = Vec::new();
    if std::io::stdin().read_to_end(&mut payload).is_err() || unparsed(&payload) {
        return gate.map_or(0, |g| g.case("unparsed"));
    }
    let verdict = Judge { root, marker }.judge(&payload);
    // A call the guard read is no case of the gate, its own refusals included.
    if let Some(g) = gate {
        g.pass();
    }
    match verdict {
        Ok(()) => 0,
        Err(why) => {
            say(&[&why]);
            2
        }
    }
}

/// The root checkout, as `hook.lib.sh`'s `hook_root` beside the forward gives
/// it: the one derivation the adapter's hooks share until the library ports.
/// Else the gate's cause: `unloaded`, a library that is missing, does not
/// parse or defines no `hook_root`; `unresolved`, a root it cannot name.
fn hook_root(here: &[u8]) -> Result<Vec<u8>, &'static str> {
    let script = b". \"$1\" >/dev/null 2>&1 && command -v hook_root >/dev/null 2>&1 || exit 1; hook_root || exit 3";
    let out = Command::new("sh")
        // $0 is the hook's own file, which the library finds its repository from.
        .args([os(b"-c"), os(script), os(&join(here, "root-guard.sh")), os(&join(here, "hook.lib.sh"))])
        .env_remove("AGENTIC_SDLC_SCRIPT")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .map_err(|_| "unloaded")?;
    let root = chomp(out.stdout);
    match out.status.code() {
        Some(0) if !root.is_empty() => physical(&root).ok_or("unresolved"),
        Some(0 | 3) => Err("unresolved"),
        _ => Err("unloaded"),
    }
}

/// The payload's keys a call to one of the guard's tools is judged by, the
/// first that holds a value; none for a tool it does not judge.
fn judged_by(tool: &[u8]) -> &'static [&'static str] {
    match tool {
        b"Edit" | b"Write" | b"MultiEdit" | b"NotebookEdit" => &["file_path", "notebook_path"],
        b"Bash" => &["command"],
        _ => &[],
    }
}

/// Whether the payload is a call the guard cannot parse: it is no JSON value,
/// and what the guard judges by cannot be read from it either. A truncated
/// payload whose tool and target are whole is still judged.
fn unparsed(payload: &[u8]) -> bool {
    let tool = field(payload, "tool_name");
    let keys = judged_by(&tool);
    let read = !tool.is_empty() && (keys.is_empty() || keys.iter().any(|k| !field(payload, k).is_empty()));
    !read && json::parse(&s(payload)).is_none()
}

/// The payload's string value for `key`, its JSON escapes undone: the last
/// `"key": "…"` on the first line that holds one. The key is matched with its
/// quotes and after `{`, `,` or a blank, so a key quoted inside a string value
/// (escaped, so after a backslash) never answers.
fn field(payload: &[u8], key: &str) -> Vec<u8> {
    let quoted = format!("\"{key}\"");
    let text: Vec<u8> = payload.iter().copied().filter(|&c| c != 0).collect();
    let raw = lines(&text).into_iter().find_map(|l| {
        (1..l.len()).rev().find_map(|i| {
            if !(matches!(l[i - 1], b'{' | b',') || is_space(l[i - 1])) {
                return None;
            }
            let rest = trim_start(l[i..].strip_prefix(quoted.as_bytes())?, is_space).strip_prefix(b":")?;
            string_body(trim_start(rest, is_space).strip_prefix(b"\"")?)
        })
    });
    chomp(unescaped(raw.unwrap_or_default()))
}

/// A JSON string's body up to its closing quote, its escapes kept.
fn string_body(rest: &[u8]) -> Option<&[u8]> {
    let mut i = 0;
    while i < rest.len() {
        match rest[i] {
            b'"' => return Some(&rest[..i]),
            b'\\' => i += 2,
            _ => i += 1,
        }
    }
    None
}

fn unescaped(raw: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut i = 0;
    while i < raw.len() {
        if raw[i] == b'\\' && i + 1 < raw.len() {
            i += 1;
            match raw[i] {
                b'n' => out.push(b'\n'),
                b't' => out.push(b'\t'),
                b'r' => {}
                c => out.push(c),
            }
        } else {
            out.push(raw[i]);
        }
        i += 1;
    }
    out
}

fn is_dir(p: &[u8]) -> bool {
    std::fs::metadata(path(p)).is_ok_and(|m| m.is_dir())
}

/// A path without its last component.
fn parent(p: &[u8]) -> &[u8] {
    p.iter().rposition(|&c| c == b'/').map_or(p, |i| &p[..i])
}

/// The nearest existing directory at or above an absolute path.
fn nearest_dir(p: &[u8]) -> &[u8] {
    let mut d = p;
    while !d.is_empty() && !is_dir(d) {
        d = parent(d);
    }
    if d.is_empty() { b"/" } else { d }
}

/// A path made absolute against `base`, `.` and `..` folded, symlinks resolved
/// for every component that exists but the last; empty for `/` itself.
fn resolve_dir(p: &[u8], base: &[u8]) -> Vec<u8> {
    let home = || env_nonempty("HOME").unwrap_or_default();
    let whole = match p {
        b"~" => cat(&[&home(), b"/"]),
        _ if p.starts_with(b"~/") => cat(&[&home(), &p[1..]]),
        _ if p.starts_with(b"/") => p.to_vec(),
        _ => cat(&[base, b"/", p]),
    };
    let mut parts: Vec<&[u8]> = Vec::new();
    for part in whole.split(|&c| c == b'/') {
        match part {
            b"" | b"." => {}
            b".." => drop(parts.pop()),
            _ => parts.push(part),
        }
    }
    let folded: Vec<u8> = parts.iter().flat_map(|part| cat(&[b"/", part])).collect();
    let dir = nearest_dir(&folded);
    let rest = if dir == b"/" { &folded[..] } else { &folded[dir.len()..] };
    let dir = physical(dir).unwrap_or_default();
    cat(&[if dir == b"/" { b"" } else { &dir }, rest])
}

/// The same, the last component resolved too, link after link: a link
/// anywhere that names a root file is that file. Past the bound, a loop, the
/// path stays the link's own.
fn resolve(p: &[u8], base: &[u8]) -> Vec<u8> {
    let mut at = resolve_dir(p, base);
    for _ in 0..MAX_LINKS {
        let Ok(to) = std::fs::read_link(path(&at)) else { break };
        at = resolve_dir(to.as_os_str().as_encoded_bytes(), parent(&at));
    }
    at
}

struct Judge {
    root: Vec<u8>,
    /// The kill switch's trip marker; none when git does not answer, which
    /// guards no marker.
    marker: Option<Vec<u8>>,
}

impl Judge {
    fn judge(&self, payload: &[u8]) -> Result<(), Refusal> {
        let tool = s(&field(payload, "tool_name"));
        let cwd = Some(field(payload, "cwd")).filter(|c| !c.is_empty()).unwrap_or_else(|| self.root.clone());
        match tool.as_str() {
            "Edit" | "Write" | "MultiEdit" | "NotebookEdit" => self.edit(&tool, payload, &cwd),
            "Bash" => self.bash(&field(payload, "command"), cwd),
            _ => Ok(()),
        }
    }

    fn edit(&self, tool: &str, payload: &[u8], cwd: &[u8]) -> Result<(), Refusal> {
        let target = judged_by(tool.as_bytes()).iter().map(|k| field(payload, k)).find(|t| !t.is_empty());
        let Some(target) = target else { return Ok(()) };
        self.keep_marker(tool, &target, cwd, false)?;
        let at = resolve(&target, cwd);
        if self.guarded(&at) {
            return Err(self.refusal(tool, &at));
        }
        match self.held(&at) {
            Some(line) => Err(cat(&[
                format!("x root-guard: {tool} refused \u{2014} held: ").as_bytes(),
                &line,
                "\n  An approved acceptance test is the ticket's done, never edited while it is built. One that cannot pass unchanged is a stop: leave it, and report the change it would need for the operator to approve again.".as_bytes(),
            ])),
            None => Ok(()),
        }
    }

    fn bash(&self, command: &[u8], mut cwd: Vec<u8>) -> Result<(), Refusal> {
        let (mut recorder, mut unmarked) = (false, false);
        for step in command::steps(command) {
            match step {
                Step::Cd(to) if to == b"-" => {}
                Step::Cd(to) => cwd = resolve(&to, &cwd),
                Step::Write(p) if p.starts_with(b"/dev/") => {}
                Step::Write(p) => {
                    self.keep_marker("Bash (an overwrite)", &p, &cwd, false)?;
                    let at = resolve(&p, &cwd);
                    if self.guarded(&at) && self.tracked(&at) {
                        return Err(self.refusal("Bash", &at));
                    }
                }
                Step::GitWrite { dir, path, operands } => {
                    let at = resolve(&path, &resolve(&dir, &cwd));
                    if self.guarded(&at) && self.holds_tracked(&at) {
                        // The one exception: the discard's one operand is a
                        // factory record origin/main supersedes.
                        match (operands == 1).then(|| record::superseded(&self.root, self.relative(&at), &at)).flatten() {
                            Some(why) => say(&[format!("root-guard: discard allowed \u{2014} {why}").as_bytes()]),
                            None => return Err(self.refusal("Bash", &at)),
                        }
                    }
                }
                Step::Remove(p) => self.keep_marker("Bash (a deletion)", &p, &cwd, true)?,
                Step::Move(p) => {
                    self.keep_marker("Bash (a move)", &p, &cwd, true)?;
                    let at = resolve(&p, &cwd);
                    if self.guarded(&at) && self.holds_tracked(&at) {
                        return Err(self.refusal("Bash", &at));
                    }
                }
                Step::Discard(dir) => self.git_at("Bash (a discard of working changes)", &dir, &cwd)?,
                Step::Around(dir) => self.git_at("Bash (a way around the commit guard)", &dir, &cwd)?,
                Step::Rules(text) if agent_marker().is_some() => {
                    return Err(cat(&[
                        "x root-guard: Bash refused \u{2014} `".as_bytes(),
                        &text,
                        "` would change the forge's branch rules (a ruleset or branch protection). Changing the rules is the operator's act, never an agent's.\n  Leave the rules as they are, and report the change you would make for the operator to apply from their own shell.".as_bytes(),
                    ]));
                }
                Step::Rules(_) => {}
                Step::Ruling => recorder = true,
                Step::Unmark => unmarked = true,
            }
        }
        // The recorder takes its `by` from the markers: an agent's call that
        // runs it while clearing one would record a false `operator`.
        if recorder && unmarked && agent_marker().is_some() {
            return Err("x root-guard: Bash runs the ruling recorder with an agent-harness marker cleared or overridden \u{2014} a ruling recorded by=operator is the operator's own act, never an agent's.\n  Run it with the markers as the agent harness set them; it records by=session.".into());
        }
        Ok(())
    }

    /// A git act refused where git acts at the root.
    fn git_at(&self, what: &str, dir: &[u8], cwd: &[u8]) -> Result<(), Refusal> {
        let at = resolve(dir, cwd);
        if self.guarded(&at) { Err(self.refusal(what, &at)) } else { Ok(()) }
    }

    fn refusal(&self, what: &str, at: &[u8]) -> Refusal {
        cat(&[
            format!("x root-guard: {what} on ").as_bytes(),
            self.relative(at),
            " \u{2014} the root checkout is not for in-progress work (hard rule 1, \"Worktree, always\").\n  Open a worktree and work there: git worktree add worktree/<slug> -b <type>/<slug>".as_bytes(),
        ])
    }

    /// The path under the root, or the path itself.
    fn relative<'a>(&self, at: &'a [u8]) -> &'a [u8] {
        at.strip_prefix(&self.root[..]).and_then(|r| r.strip_prefix(b"/")).unwrap_or(at)
    }

    /// Refuse an agent's act on the kill switch's trip marker while it exists,
    /// a link to nowhere included, or on a directory `holding` it. The last
    /// component is compared as written, so a marker that is a link is the
    /// link.
    fn keep_marker(&self, what: &str, p: &[u8], cwd: &[u8], holding: bool) -> Result<(), Refusal> {
        let Some(marker) = self.marker.as_ref().filter(|m| std::fs::symlink_metadata(path(m)).is_ok()) else { return Ok(()) };
        if agent_marker().is_none() {
            return Ok(());
        }
        let at = resolve_dir(p, cwd);
        if at != *marker && !(holding && marker.starts_with(&cat(&[&at, b"/"]))) {
            return Ok(());
        }
        Err(cat(&[
            format!("x root-guard: {what} on the kill switch's trip marker (").as_bytes(),
            self.relative(marker),
            ") \u{2014} the switch is tripped, and resetting it is the operator's, never an agent's.\n  Leave the marker in place; the operator deletes it from their own shell when the switch may reset.".as_bytes(),
        ]))
    }

    /// Whether the path is the root's own, the place the rule forbids an
    /// edit: not a runtime directory sessions write there, and not in a
    /// checkout an agent may work in.
    fn guarded(&self, at: &[u8]) -> bool {
        let under = |dir: &[u8]| at.strip_prefix(dir).is_some_and(|r| r.is_empty() || r[0] == b'/');
        under(&self.root) && !under(&join(&self.root, ".trace")) && !under(&join(&self.root, ".retro")) && !self.open_worktree(at)
    }

    /// Whether the checkout holding the path is one an agent may work in: a
    /// linked worktree of this repository, wherever it lives, on any branch
    /// but the default. Asked of the nearest existing directory, so a file not
    /// yet written answers for where it will be. Git not answering is open.
    fn open_worktree(&self, at: &[u8]) -> bool {
        Checkout::at(nearest_dir(at)).is_none_or(|c| !c.main && parent(&c.common) == self.root && c.on_default().is_none())
    }

    /// The root's index entries at or under the path.
    fn indexed(&self, at: &[u8]) -> Vec<u8> {
        let rel: &[u8] = if at == self.root { b"." } else { self.relative(at) };
        git(&[b"--literal-pathspecs", b"-C", &self.root, b"ls-files", b"-z", b"--", rel]).out
    }

    /// Whether the root's index holds exactly the path.
    fn tracked(&self, at: &[u8]) -> bool {
        self.indexed(at).split(|&c| c == 0).next() == Some(self.relative(at))
    }

    /// Whether the root's index holds the path, or a file under it.
    fn holds_tracked(&self, at: &[u8]) -> bool {
        !self.indexed(at).is_empty()
    }

    /// `<ticket> <path>` when the acceptance guard at the default branch lists
    /// the path as held, in any checkout of this repository; none whenever it
    /// cannot answer.
    fn held(&self, at: &[u8]) -> Option<Vec<u8>> {
        let dir = nearest_dir(at);
        if parent(&git_path(dir, b"--git-common-dir")?) != self.root {
            return None;
        }
        let top = physical(&toplevel(Some(dir))?)?;
        let rel = at.strip_prefix(&top[..])?.strip_prefix(b"/")?;
        std::env::set_current_dir(path(&top)).ok()?;
        let held = Guard::for_paths(default_base()?, &[rel])?.held();
        held.into_iter().find(|(_, file)| file == rel).map(|(ticket, file)| cat(&[&ticket, b" ", &file]))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_field_is_read_past_its_escapes_and_never_from_inside_a_value() {
        let p = br#"{"tool_name":"Bash","tool_input":{"command":"echo \"a\\b\" {\"cwd\": \"/x\"}\n\tls\r","description":"d"},"cwd" : "/w"}"#;
        assert_eq!(field(p, "command"), b"echo \"a\\b\" {\"cwd\": \"/x\"}\n\tls");
        assert_eq!(field(p, "cwd"), b"/w");
        assert_eq!(field(p, "file_path"), b"");
        assert_eq!(field(b"{\"cwd\":\"/open", "cwd"), b"");
    }

    #[test]
    fn a_payload_is_unparsed_only_when_it_is_no_json_and_the_guard_cannot_judge_it() {
        let cut = |p: &str| unparsed(p.as_bytes());
        assert!(cut("") && cut("not json") && cut(r#"{"tool_name":"Wri"#));
        assert!(cut(r#"{"tool_name":"Write","tool_input":{"file_path":"/r/REA"#));
        assert!(cut(r#"{"tool_name":"Bash","tool_input":{"command":"rm"#));
        assert!(!cut(r#"{"tool_name":"Write","tool_input":{"file_path":"/r/README.md""#));
        assert!(!cut(r#"{"tool_name":"Read","tool_input":{"file_pa"#));
        assert!(!cut(r#"{"tool_name":"Bash","tool_input":{}}"#));
        assert!(!cut("{}"));
    }

    #[test]
    fn a_path_is_folded_against_its_base() {
        assert_eq!(resolve_dir(b"../no-such/./f", b"/no-such-top/a"), b"/no-such-top/no-such/f");
        assert_eq!(resolve_dir(b"/..", b"/x"), b"");
        assert_eq!(resolve_dir(b"no-such-f", b""), b"/no-such-f");
    }

    #[test]
    fn the_root_is_guarded_but_for_its_runtime_directories_and_a_sibling_name_is_outside() {
        let dir = crate::stamp::Scratch::make("root-guard-test").unwrap();
        let root = physical(dir.0.as_os_str().as_encoded_bytes()).unwrap();
        assert!(git(&[b"init", b"-q", &root]).ok());
        let j = Judge { root: root.clone(), marker: None };
        let guarded = |p: &str| j.guarded(&cat(&[&root, p.as_bytes()]));
        assert!(guarded("") && guarded("/f") && guarded("/.tracery"));
        for p in ["/.trace/x", "/.trace", "/.retro", "x/f"] {
            assert!(!guarded(p), "{p}");
        }
        assert_eq!(j.relative(&cat(&[&root, b"/a/b"])), b"a/b");
        assert_eq!(j.relative(b"/else"), b"/else");
    }
}
