//! The two guards among the trace hooks. `spawn-guard` refuses a spawn whose
//! prompt carries no well-formed `Trace-Spawn:` line, whose stop would be
//! `unattributed` (#627), and a reviewer spawned on another agent type (#834).
//! `tool-pre-guard` refuses a spawned subagent's Bash call that signals
//! processes by name (#414), and anyone's loop that polls `pgrep -f`, which
//! matches its own shell and never ends (#849). Exit 2, the agent harness's
//! block status, is the only non-zero one; the stderr line is the reason the
//! caller is given, and one `note` the record.

use super::handed::PROMPT_BYTES;
use super::{clip, id_ok, Hook};
use crate::guards::say;
use crate::requirement::{cat, is_file, join, lines};
use crate::sibling::{self, find, run as ran};
use crate::stamp::on_path;
use crate::trace::is_agent_type;

/// The command out of a Bash call's payload: nothing for a payload that is no
/// JSON or holds no text there.
const COMMAND_JS: &str = r#"try { const c = JSON.parse(require("fs").readFileSync(0, "utf8")).tool_input?.command; if (typeof c === "string") process.stdout.write(c) } catch {}"#;

/// The PreToolUse hook on the spawn tool, its exit status.
pub fn spawn(hook: &Hook) -> u8 {
    if !matches!(&hook.field("tool_name")[..], b"Agent" | b"Task") {
        return 0;
    }
    // Tracing off, or a policy the trace refuses: no stop to attribute.
    if hook.dir(true).is_none() {
        return 0;
    }
    // Every quote inside a JSON string is escaped, so this is the key. A
    // payload with no prompt is not one to refuse.
    let lead = br#""prompt":""#;
    let Some(at) = find(&hook.json, lead) else { return 0 };
    let prompt = lines(&hook.json[at + lead.len()..]).first().map(|l| clip(l, PROMPT_BYTES)).unwrap_or_default();
    let Some(served) = hook.served(prompt) else {
        hook.deny("spawn-guard", b"spawn-guard refused a spawn whose prompt carries no well-formed Trace-Spawn line", &[]);
        say(&["spawn-guard: refused — this spawn's prompt carries no well-formed Trace-Spawn line (or its first line is a Trace-Run line that is not well-formed, which hides the line under it), so its subagent's stop would be unattributed. Open the prompt with: Trace-Spawn: tier=<planner|implementer|mechanical|reviewer> domain=<domain|none> skill=<skill> ticket=<#N|T-<digits>|none> — exactly four fields, one space apart, a skill and a domain [a-z][a-z0-9-]*; under a 'Trace-Run: <run id> [<parent run id>]' first line when you hand the subagent a run, as the first line itself when you have none.".as_bytes()]);
        return 2;
    };
    // Held only where the project wires the reviewer agent type.
    if served.tier != b"reviewer" || !is_file(&join(&hook.repo, ".claude/agents/reviewer.md")) {
        return 0;
    }
    let asked = hook.field("subagent_type");
    if asked == b"reviewer" {
        return 0;
    }
    let named = std::str::from_utf8(&asked).is_ok_and(is_agent_type);
    let named: &[(&str, &[u8])] = if named { &[("data.agent_type", &asked)] } else { &[] };
    hook.deny("spawn-guard", b"spawn-guard refused a tier=reviewer spawn on another agent type than reviewer", named);
    say(&[
        "spawn-guard: refused — a tier=reviewer spawn runs on the reviewer agent type (Read, Grep, Glob), and this one asked for '".as_bytes(),
        super::or(&asked, "the default"),
        "'. Spawn it as the reviewer agent type, handing it its inputs as files to read; it returns its findings as raise lines and you emit them (/review-pr's LENS-RETURN.md). Work that runs a skill or spawns — the review coordinator — is planner work: stamp it tier=planner.".as_bytes(),
    ]);
    2
}

/// The PreToolUse hook on Bash, its exit status.
pub fn command(hook: &Hook) -> u8 {
    if hook.field("tool_name") != b"Bash" {
        return 0;
    }
    // The agent harness names a type on a spawned subagent's calls, and none
    // on the operator's own, which the wait rule alone holds: only a command
    // naming pgrep can break that one.
    let ty = hook.field("agent_type");
    let names = |word: &[u8]| find(&hook.json, word).is_some();
    if ty.is_empty() && !names(b"pgrep") {
        return 0;
    }
    let broken = if on_path("node").is_some() {
        let mut c = sibling::command("node");
        c.args(["-e", COMMAND_JS]);
        broken_rule(&ran(c, Some(&hook.json)).out, !ty.is_empty())
    } else if !ty.is_empty() && [&b"pkill"[..], b"killall", b"pgrep"].into_iter().any(names) {
        // Unread, and it names one of them: closed, for a subagent only.
        Some(Broken::Kill(b"node is not on PATH, so the command could not be read, and it names pkill, killall or pgrep".to_vec()))
    } else {
        None
    };
    let ty: &[u8] = if id_ok(&ty) || ty.is_empty() { &ty } else { b"unnamed" };
    let more: &[(&str, &[u8])] = if ty.is_empty() { &[] } else { &[("data.agent_type", ty)] };
    match broken {
        None => return 0,
        Some(Broken::Wait) => {
            hook.deny("wait-guard", &cat(&[b"wait-guard refused a Bash call: ", WAIT_WHY]), more);
            say(&["wait-guard: refused — ".as_bytes(), WAIT_WHY, b", so it never exits and holds its worktree live until somebody kills it. Bound the wait instead: run the command you are waiting on in the foreground under timeout <n> (timeout 30m gh pr checks <PR> --watch), or run it in the background and wait for the harness's notification when a background command ends."]);
        }
        Some(Broken::Kill(why)) => {
            hook.deny("kill-guard", &cat(&[b"kill-guard refused a spawned sub-agent's Bash call: ", &why]), more);
            say(&["kill-guard: refused — a spawned sub-agent (".as_bytes(), ty, b") may not signal processes by name: ", &why, b". Parallel sessions run the same suites on this machine, so a name match may be a sibling's run. Signal only what you started: a job (kill %1) or a pid you hold (kill $!)."]);
        }
    }
    2
}

const WAIT_WHY: &[u8] = b"a while or until loop polls pgrep -f, which matches the loop's own shell";

/// The rule a command breaks.
#[derive(Debug, PartialEq)]
enum Broken {
    /// It signals by name, and how.
    Kill(Vec<u8>),
    /// A while or until loop polls `pgrep -f`.
    Wait,
}

/// The first rule `command` breaks, the kill rule asked of a `subagent` alone.
/// A scan of the words outside quotes, not a shell: what it cannot see into,
/// an `sh -c '…'` or a script, walks past it.
fn broken_rule(command: &[u8], subagent: bool) -> Option<Broken> {
    let (mut loops, mut polled, mut killed, mut listed) = (Vec::new(), false, false, false);
    for segment in segments(&unquoted(command)) {
        let words: Vec<&[u8]> = segment.split(|&c| c == b' ' || c == b'\t').filter(|w| !w.is_empty()).collect();
        let (opened, at) = leading(&words);
        // `w`, a while or until; `f`, a for, which ends on its own.
        loops.extend(std::iter::repeat(b'w').take(opened));
        let Some(&word) = words.get(at) else { continue };
        let args = &words[at + 1..];
        match word.rsplit(|&c| c == b'/').next().unwrap_or_default() {
            b"for" | b"select" => loops.push(b'f'),
            b"done" => drop(loops.pop()),
            b"pgrep" => {
                polled |= loops.contains(&b'w') && args.iter().any(|a| is_full_match(a));
                listed = true;
            }
            name @ (b"pkill" | b"killall") if subagent => {
                return Some(Broken::Kill(cat(&[name, b" signals every process whose name matches"])));
            }
            b"kill" if subagent => {
                killed = true;
                if let Some(name) = signalled_name(args) {
                    return Some(Broken::Kill(cat(&[b"kill was handed a name, ", name, b", rather than a pid or a job"])));
                }
            }
            _ => {}
        }
    }
    if killed && listed {
        return Some(Broken::Kill(b"kill is fed by pgrep, which matches by name".to_vec()));
    }
    polled.then_some(Broken::Wait)
}

/// The command with its quoted text dropped, since that is literal to the
/// shell: a double-quoted segment stays when it holds a substitution. Read
/// left to right, so a quote inside the other kind is text.
fn unquoted(command: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut rest = command.iter().copied();
    while let Some(c) = rest.next() {
        match c {
            b'\'' => {
                if rest.any(|c| c == b'\'') {
                    out.push(b' ');
                }
            }
            b'"' => {
                let mut held = Vec::new();
                while let Some(c) = rest.next() {
                    if c == b'"' {
                        let runs = find(&held, b"$(").is_some() || held.contains(&b'`');
                        out.extend(cat(&[b" ", if runs { &held } else { b"" }, b" "]));
                        break;
                    }
                    held.push(c);
                    if c == b'\\' {
                        held.extend(rest.next());
                    }
                }
            }
            _ => out.push(c),
        }
    }
    out
}

/// The text between the shell's separators, `$(` among them.
fn segments(text: &[u8]) -> Vec<Vec<u8>> {
    let (mut out, mut segment) = (Vec::new(), Vec::new());
    for &c in text {
        if !b"`;&|(){}\n".contains(&c) {
            segment.push(c);
            continue;
        }
        if c == b'(' && segment.last() == Some(&b'$') {
            segment.pop();
        }
        out.push(std::mem::take(&mut segment));
    }
    out.push(segment);
    out
}

/// What stands before a segment's command: how many while and until words are
/// among it, and the command's place. Assignments, the words that run another
/// command, options and their values, and durations.
fn leading(words: &[&[u8]]) -> (usize, usize) {
    const RUNS_ANOTHER: [&[u8]; 16] =
        [b"sudo", b"xargs", b"exec", b"nohup", b"env", b"command", b"time", b"timeout", b"nice", b"then", b"do", b"else", b"if", b"while", b"until", b"!"];
    let (mut loops, mut at) = (0, 0);
    while let Some(&w) = words.get(at) {
        if !(RUNS_ANOTHER.contains(&w) || is_assignment(w) || w[0] == b'-' || is_duration(w)) {
            break;
        }
        loops += usize::from(w == b"while" || w == b"until");
        // sudo -u <user>, sudo -g <group>: the option takes the next word.
        if w.len() == 2 && w[0] == b'-' && b"ugCDhpRrTt".contains(&w[1]) {
            at += 1;
        }
        at += 1;
    }
    (loops, at)
}

/// `NAME=…`.
fn is_assignment(w: &[u8]) -> bool {
    let name = w.iter().take_while(|&&c| c.is_ascii_alphanumeric() || c == b'_').count();
    name > 0 && !w[0].is_ascii_digit() && w.get(name) == Some(&b'=')
}

/// `30`, `1.5`, `30m`.
fn is_duration(w: &[u8]) -> bool {
    let n = match w.split_last() {
        Some((b's' | b'm' | b'h' | b'd', n)) => n,
        _ => w,
    };
    !n.is_empty() && n.iter().all(|&c| c.is_ascii_digit() || c == b'.')
}

/// `--full`, or `f` in a cluster of short options.
fn is_full_match(w: &[u8]) -> bool {
    let cluster = |o: &[u8]| o.iter().take_while(|c| c.is_ascii_alphabetic()).any(|&c| c == b'f');
    w == b"--full" || w.strip_prefix(b"-").is_some_and(cluster)
}

/// The first argument of a `kill` that is no pid, job or expansion. A
/// redirection is no argument, a bare one takes the next word, and a comment
/// ends the command.
fn signalled_name<'a>(args: &[&'a [u8]]) -> Option<&'a [u8]> {
    let mut rest = args.iter();
    while let Some(&w) = rest.next() {
        let past_digits = &w[w.iter().take_while(|c| c.is_ascii_digit()).count()..];
        match w[0] {
            b'#' => return None,
            _ if matches!(past_digits.first(), Some(b'<' | b'>')) => {
                if past_digits.iter().all(|c| b"<>".contains(c)) {
                    rest.next();
                }
            }
            b'-' => {
                if matches!(w, b"-s" | b"-n" | b"--signal") {
                    rest.next();
                }
            }
            b'%' | b'$' => {}
            _ if past_digits.is_empty() => {}
            _ => return Some(w),
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sibling::s;

    fn broken(command: &str) -> Option<String> {
        broken_rule(command.as_bytes(), true).map(|b| match b {
            Broken::Kill(why) => s(&why),
            Broken::Wait => "wait".into(),
        })
    }

    #[test]
    fn a_kill_by_name_is_found_wherever_a_command_can_stand() {
        for c in ["sudo -u x pkill node", "FOO=1 nohup /usr/bin/pkill x", "echo \"$(pkill node)\"", "a\n\tpkill \"a\\\"b\"", "if x; then pkill y; fi"] {
            assert!(broken(c).is_some_and(|w| w.starts_with("pkill signals")), "{c}");
        }
        assert_eq!(broken("kill $(pgrep -f suite)").unwrap(), "kill is fed by pgrep, which matches by name");
        // Both rules broken: the kill rule alone answers.
        assert_eq!(broken("while true; do kill $(pgrep -f x); done").unwrap(), "kill is fed by pgrep, which matches by name");
        assert_eq!(broken("kill -s TERM suite").unwrap(), "kill was handed a name, suite, rather than a pid or a job");
    }

    #[test]
    fn what_the_caller_started_may_be_signalled() {
        for c in ["kill %1", "kill -9 $! 12345", "kill $pid 2>/dev/null # suite", "kill 1 > suite", "kill 1 2>> suite", "rg 'pkill' \"a 'killall' b\"", "pgrep x"] {
            assert_eq!(broken(c), None, "{c}");
        }
        assert_eq!(broken_rule(b"pkill -f node", false), None);
    }

    #[test]
    fn a_loop_on_pgrep_f_never_ends() {
        for c in ["until ! pgrep -f x; do :; done", "while pgrep -af x; do :; done", "timeout 5 true; while true; do pgrep --full x; done", "for i in 1; do while pgrep -f x; do :; done; done"] {
            assert_eq!(broken_rule(c.as_bytes(), false), Some(Broken::Wait), "{c}");
        }
        for c in ["for i in 1 2; do pgrep -f x; done", "until pgrep node; do :; done", "timeout 9 sh -c 'until pgrep -f x; do :; done'", "while x; do :; done; pgrep -f x"] {
            assert_eq!(broken_rule(c.as_bytes(), false), None, "{c}");
        }
    }
}
