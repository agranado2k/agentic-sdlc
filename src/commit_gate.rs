//! `agentic-sdlc commit-msg <message-file>` — the commit gate (PRD-19 R10 to
//! R15, R24; the kit's ADR-0058), run by the `commit-msg` hook on every
//! commit, an agent-harness marker set or not.
//!
//! It reads the message's `Verified-by:` trailer, whose words are the
//! vocabulary checker's field `verified-by`, held to the vocabulary policy at
//! the base. Not `off`, it records one `commit.stamp` naming the tree being
//! committed: `stamped` or `unknown` with the words, or `missing`. A missing
//! stamp, a word outside the list, or a `suite` claim the trace does not back
//! is a would-block case handed to the gate's mode; any other commit is a
//! pass. A claim is backed when the latest `suite.run` on the commit's tree
//! passed, in the trace the base's trace policy names; no other word is
//! checked. Exit 0 through, 1 refused, 2 a caller error; the hook refuses the
//! commit on 1 alone.
//!
//! A commit on an unborn HEAD, a repository's first, is not judged: HEAD names
//! no commit yet, and bootstrapping a project ends in exactly that one, the
//! rule the pre-commit hook keeps too. Git runs no `commit-msg` hook for a
//! cherry-pick, a rebase's picks or a revert that opens no editor.

use std::path::Path;

use crate::{ere, gate, requirement, suite, trace, vocab};

const USAGE: &str = "usage: agentic-sdlc commit-msg <message-file>";
const GATE: &str = "commit-stamp";
const FIELD: &str = "verified-by";
/// The one word of the stamp that is checked against the trace.
const CHECKED: &str = "suite";
const STAMP_HINT: &str = "End the message with one `Verified-by:` trailer of what checked this commit; `none` always passes.";
const SUITE_HINT: &str = "Run `agentic-sdlc suite` with the working tree holding exactly what you commit, or claim only what checked it; `none` always passes.";
const VOCABULARY: &str = "scripts/vocab.config.sh";
/// The line git writes above the diff of `git commit -v`, its comment
/// character left out.
const SCISSORS: &[u8] = b" ------------------------ >8 ------------------------";

/// `commit-msg <argument…>` — the exit status.
pub fn run(args: &[String]) -> u8 {
    let [message] = args else {
        eprintln!("{USAGE}");
        return 2;
    };
    if trace::git(&["rev-parse", "--verify", "--quiet", "HEAD"]).is_none() || is_empty(message) {
        return 0;
    }
    let top = trace::toplevel();
    let mut call = gate::Call {
        gate: GATE.into(),
        subject: String::new(),
        branch: gate::branch_at(Path::new(".")),
        cause: String::new(),
        base: None,
    };
    let mode = gate::mode(top.as_deref(), &call);
    if mode == gate::Mode::Off {
        return 0;
    }
    let (Some(tree), Some(trailers)) = (trace::git(&["write-tree"]), trailers(message)) else {
        eprintln!("commit-msg: git could not give the commit's tree or its trailers, so nothing was recorded");
        return u8::from(mode == gate::Mode::Enforce);
    };
    call.subject = format!("tree:{tree}");

    let words = words(&trailers);
    let (outcome, blocked) = match refusal(top.as_deref(), &call, &words) {
        Some(why) if words.is_empty() => ("missing", Some(("missing", why, STAMP_HINT))),
        Some(why) => ("unknown", Some(("unknown", why, STAMP_HINT))),
        None => ("stamped", unbacked(top.as_deref(), &call, &words).map(|why| ("unbacked", why, SUITE_HINT))),
    };
    record(top.as_deref(), &call.subject, outcome, &words);
    let Some((cause, why, hint)) = blocked else {
        gate::passed(top.as_deref(), &call);
        return 0;
    };
    call.cause = cause.into();
    let status = gate::would_block(top.as_deref(), &call, mode);
    if status != 0 {
        eprintln!("{why}\n  {hint}");
    }
    status
}

/// Whether git is about to abort the commit for an empty message: it asks
/// this hook first, before it cleans the message up. To `git commit` a message
/// of `Signed-off-by:` lines alone is empty too, and to `git merge` it is not;
/// under `verbatim` both keep whatever the file holds.
fn is_empty(message: &str) -> bool {
    let Ok(text) = std::fs::read(message) else { return false };
    // Git hands a hook `GIT_EDITOR=:` when it opened no editor.
    let edited = std::env::var_os("GIT_EDITOR").is_none_or(|e| e != ":");
    let kept = if edited { above_scissors(&text) } else { &text };
    if kept.is_empty() {
        return true;
    }
    // Text every cleanup mode keeps: no need to ask which one git runs in.
    if !signed_off_alone(&stripped(kept, true)) {
        return false;
    }
    let asked = Asked::of(&ancestors(std::process::id(), &processes()));
    let mode = asked.cleanup.or_else(|| trace::git(&["config", "--get", "commit.cleanup"])).unwrap_or_default();
    let comments = match mode.as_str() {
        "verbatim" => return false,
        "strip" => true,
        "whitespace" | "scissors" => false,
        _ => edited,
    };
    let left = stripped(kept, comments);
    if asked.merge { left.is_empty() } else { signed_off_alone(&left) }
}

/// The text as git cleans it up; as it stands when git cannot.
fn stripped(text: &[u8], comments: bool) -> Vec<u8> {
    let args: &[&[u8]] = if comments { &[b"stripspace", b"--strip-comments"] } else { &[b"stripspace"] };
    match requirement::filter("git", args, text, &[]) {
        (Some(0), left) => left,
        _ => text.to_vec(),
    }
}

/// Nothing but blank lines and sign-offs, the key spelled as git compares it.
fn signed_off_alone(text: &[u8]) -> bool {
    text.split(|&c| c == b'\n').all(|l| l.starts_with(b"Signed-off-by: ") || l.trim_ascii().is_empty())
}

/// What the git command that runs this hook was asked for. Git hands a hook
/// neither its subcommand nor its `--cleanup`, so they are read from the
/// command line of the nearest git above this process.
#[derive(Default)]
struct Asked {
    merge: bool,
    /// The last `--cleanup`, none when it was not given or taken back.
    cleanup: Option<String>,
}

impl Asked {
    /// `commands`: the command lines above this process, the nearest first.
    fn of(commands: &[&str]) -> Asked {
        let is_git = |c: &&&str| c.split(' ').next().is_some_and(|p| p.rsplit('/').next() == Some("git"));
        let mut words = commands.iter().find(is_git).map(|c| c.split_whitespace()).into_iter().flatten();
        let mut asked = Asked { merge: words.find(|w| matches!(*w, "commit" | "merge")) == Some("merge"), cleanup: None };
        while let Some(word) = words.next() {
            let (name, value) = word.split_once('=').map_or((word, None), |(n, v)| (n, Some(v)));
            if name == "--no-cleanup" {
                asked.cleanup = None;
            } else if name.starts_with("--cl") && "--cleanup".starts_with(name) {
                // Git takes an unambiguous abbreviation of an option.
                asked.cleanup = value.or_else(|| words.next()).map(str::to_string);
            }
        }
        asked
    }
}

/// Every process as `<pid> <parent> <command line>`; nothing where `ps` cannot
/// say, which leaves the configuration to name the cleanup mode.
fn processes() -> String {
    let listed = std::process::Command::new("ps")
        .args(["-A", "-ww", "-o", "pid=", "-o", "ppid=", "-o", "args="])
        .stdin(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .output();
    String::from_utf8_lossy(&listed.map(|o| o.stdout).unwrap_or_default()).into_owned()
}

/// The command lines above `pid`, its parent's first.
fn ancestors(pid: u32, listed: &str) -> Vec<&str> {
    let mut rows = std::collections::HashMap::new();
    for line in listed.lines() {
        let mut cells = line.trim_start().splitn(2, ' ');
        let (Some(Ok(own)), Some(rest)) = (cells.next().map(str::parse::<u32>), cells.next()) else { continue };
        let (parent, command) = rest.trim_start().split_once(' ').unwrap_or((rest, ""));
        if let Ok(parent) = parent.parse::<u32>() {
            rows.insert(own, (parent, command));
        }
    }
    // Each row is taken out as it is walked, so no cycle holds the walk.
    let mut at = rows.remove(&pid).map(|(parent, _)| parent);
    let mut above = Vec::new();
    while let Some((parent, command)) = at.and_then(|p| rows.remove(&p)) {
        above.push(command);
        at = Some(parent);
    }
    above
}

fn above_scissors(text: &[u8]) -> &[u8] {
    let mut at = 0;
    for line in text.split_inclusive(|&c| c == b'\n') {
        if line.trim_ascii_end().ends_with(SCISSORS) {
            return &text[..at];
        }
        at += line.len();
    }
    text
}

/// Why the stamp would be blocked: no word at all, or the checker's refusal
/// of the first word outside the list. `none` passes whatever the list holds
/// (gates/R14).
fn refusal(top: Option<&Path>, call: &gate::Call, words: &[String]) -> Option<String> {
    if words.is_empty() {
        return Some("x commit-msg: the commit message carries no `Verified-by:` stamp".into());
    }
    let policy = top.and_then(|t| gate::policy_copy(t, &gate::base_of(t, call).ok()?, VOCABULARY).ok());
    words.iter().filter(|w| *w != "none").find_map(|w| vocab::refusal_under(policy.as_deref(), FIELD, w))
}

/// Why a `suite` claim would be blocked (gates/R13): the trace holds no
/// passing run as the tree's latest. A trace that is unconfigured or cannot be
/// read holds none. Nothing when the stamp claims no suite, or it is backed.
fn unbacked(top: Option<&Path>, call: &gate::Call, words: &[String]) -> Option<String> {
    if !words.iter().any(|w| w == CHECKED) {
        return None;
    }
    let held = match top.and_then(|t| gate::trace_dir(t, call)) {
        None => "the trace is unconfigured, or its policy cannot be read at the base, so it holds".to_string(),
        Some(dir) => match gate::trace_lines(&dir) {
            Ok(lines) if suite::last_passed(&lines, &call.subject) => return None,
            _ => format!("the trace at {} holds", dir.display()),
        },
    };
    Some(format!("x commit-msg: the stamp claims `suite`, and {held} no passing suite run as the latest on {}", call.subject))
}

/// One `commit.stamp`, its words left out when the trace's shape for them
/// would refuse the event: the outcome is still recorded.
fn record(top: Option<&Path>, subject: &str, outcome: &str, words: &[String]) {
    let mut fields = vec!["kind=commit.stamp".into(), format!("subject={subject}"), format!("outcome={outcome}")];
    let words = words.join(",");
    if ere::matches(&words, gate::shape_of("commit.stamp", "words")) {
        fields.push(format!("data.words={words}"));
    }
    gate::emit(top, &fields);
}

/// The message's trailers as git reads them, one `Key: value` a line, the
/// comments and the diff `git commit -v` adds left out. None when git cannot.
fn trailers(message: &str) -> Option<String> {
    let out = std::process::Command::new("git")
        .args(["-c", "trailer.separators=:", "interpret-trailers", "--parse", "--no-divider", message])
        .stdin(std::process::Stdio::null())
        .output()
        .ok()?;
    out.status.success().then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}

/// Every word of the `Verified-by:` trailer, split at commas and blanks; a
/// repeated trailer adds its words.
fn words(trailers: &str) -> Vec<String> {
    trailers
        .lines()
        .filter_map(|l| l.split_once(':'))
        .filter(|(key, _)| key.trim().eq_ignore_ascii_case(FIELD))
        .flat_map(|(_, value)| value.split(|c: char| c == ',' || c.is_whitespace()))
        .filter(|w| !w.is_empty())
        .map(str::to_string)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_words_are_split_at_commas_and_blanks_whatever_the_keys_case() {
        assert_eq!(words("Verified-by: suite, review\nCo-Authored-By: none\n"), ["suite", "review"]);
        assert_eq!(words("verified-by: suite acceptance\nVerified-By: manual"), ["suite", "acceptance", "manual"]);
        assert!(words("Verified-by:\nReviewed-by: suite").is_empty());
    }

    #[test]
    fn the_diff_below_the_scissors_line_is_no_message() {
        let text = b"\n# note\n# ------------------------ >8 ------------------------\n# below\ndiff --git a b\n";
        assert_eq!(above_scissors(text), b"\n# note\n");
        assert_eq!(above_scissors(b"feat: x\n"), b"feat: x\n");
    }

    #[test]
    fn the_nearest_git_says_which_command_and_cleanup_it_was_given() {
        let asked = |line: &str| {
            let a = Asked::of(&["/bin/sh .githooks/commit-msg f", line, "git commit --cleanup=strip"]);
            (a.merge, a.cleanup)
        };
        let mode = |m: &str| Some(m.to_string());
        assert_eq!(asked("git commit -s"), (false, None));
        assert_eq!(asked("/usr/lib/git-core/git commit --cleanup=verbatim -s"), (false, mode("verbatim")));
        assert_eq!(asked("git -C /r merge --clean whitespace side"), (true, mode("whitespace")));
        assert_eq!(asked("git commit --cleanup=verbatim --cleanup=strip"), (false, mode("strip")));
        assert_eq!(asked("git commit --cleanup=verbatim --no-cleanup"), (false, None));
        assert_eq!(asked("git -c commit.cleanup=verbatim commit --close"), (false, None));
        let none = Asked::of(&["sh -c x"]);
        assert_eq!((none.merge, none.cleanup), (false, None));
    }

    #[test]
    fn the_command_lines_above_a_process_end_where_the_listing_does() {
        let listed = "    1     0 init\n  30    20 agentic-sdlc commit-msg f\n  20    10 /bin/sh hook\n  10     7 git commit -m a\nb 2 c\n";
        assert_eq!(ancestors(30, listed), ["/bin/sh hook", "git commit -m a"]);
        assert_eq!(ancestors(5, "5 6 a\n6 5 b\n"), ["b"]);
        assert!(ancestors(30, "").is_empty());
    }

    #[test]
    fn a_message_of_sign_offs_is_told_from_one_with_text() {
        assert!(signed_off_alone(b"\n\nSigned-off-by: A <a@x>\nSigned-off-by: B <b@x>\n"));
        assert!(!signed_off_alone(b"signed-off-by: A <a@x>\n"));
        assert!(!signed_off_alone(b"Signed-off-by: A <a@x>\nVerified-by: none\n"));
    }

    #[test]
    fn a_word_is_held_to_the_shipped_list_when_no_policy_declares_the_field() {
        assert_eq!(vocab::refusal_under(None, FIELD, "none"), None);
        assert!(vocab::refusal_under(None, FIELD, "tested").is_some_and(|w| w.contains("verified-by")));
    }
}
