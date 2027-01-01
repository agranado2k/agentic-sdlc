//! `/review-pr`, whose worker is offline (#266, PRD #261): it reads an
//! untrusted diff, so it holds no network and no forge credential, and is
//! sent the review worker's contract rather than "Run /review-pr.". The
//! caller's text fills the contract's `%%SPEC%%`.
//!
//! When the reviewer's model names no agent harness the review is handed back
//! (#880): exit 3, the model on stdout, and the contract staged under
//! `<git dir>/skill-review` with the branch's commit pinned and its diff
//! beside it, for a reviewer that reads files and runs no command.

use super::{
    cascade, commit_in, die, file_stamp, git_dir, git_loud, hold_signals, remove, say, wait, with_prompts, write, Cascade, Dispatch,
    Step, Tiers, IN_SESSION, RESOLVER,
};
use crate::agent_dispatch::split_pair;
use crate::guards::print;
use crate::requirement::{self as req, cat, chomp, is_file, join, lines, os, path};
use crate::sibling::{self, s};
use crate::stamp::Scratch;
use crate::worker_prompt::{self as prompt, Header, Marker, Value};
use std::process::Stdio;

pub(super) const CONTRACT: &str = ".agents/prompts/review-worker.md";

/// Name the author this review's reviewer is resolved against (ADR-0030).
///
/// A cascade's passed verdict recorded the model that wrote the diff, in the
/// worktree's git directory; whatever the session named, that is the author.
/// A cascade-built ticket with none recorded is refused, since the session's
/// own model is the wrong answer. A mechanical ticket no cascade ran for
/// (#881) is reviewed from the author the session names, and that is said.
pub(super) fn name_author(d: &Dispatch, tiers: &Tiers) -> Step<()> {
    let dir = git_dir(d.o.checkout());
    let record = dir.as_ref().map(|g| join(g, cascade::AUTHOR)).filter(|f| is_file(f));
    let ran = record.is_some() || dir.as_ref().is_some_and(|g| path(&join(g, cascade::STATE)).exists());
    let author = record.and_then(|f| {
        let text = std::fs::read(path(&f)).unwrap_or_default();
        let field = |key: &[u8]| lines(&text).into_iter().find_map(|l| l.strip_prefix(key)).unwrap_or_default().to_vec();
        // Another ticket's record, left in this worktree, names no author
        // for this review.
        (field(b"ticket=") == d.o.ticket_or_none()).then(|| field(b"model=")).filter(|m| !m.is_empty())
    });
    let mechanical = || -> Step<bool> {
        Ok(!d.o.ticket_file.is_empty() && file_stamp(&d.root, &d.o, tiers)?.is_some_and(|size| size.tier == b"mechanical"))
    };
    let built = ran && mechanical()? && cascade::builds(d)?;
    let checkout = s(d.o.checkout());
    if let Some(author) = author {
        say(&format!("the diff's author is '{}', the model its cascade's passed verdict recorded; the reviewer is resolved against that author, not the session", s(&author)));
        std::env::set_var("AGENT_SESSION_MODEL", os(&author));
    } else if built {
        let ticket = if d.o.ticket.is_empty() { String::new() } else { format!("{} ", s(&d.o.ticket)) };
        return Err(die(&format!("review refused — ticket {ticket}is cascade-built and '{checkout}' holds no rung author recorded for it; the reviewer is resolved from the author, never the session's own model. Judge the rung first — the cascade's own call with --rung-done records its verdict and its author — then dispatch the review again")));
    } else if !ran && mechanical()? {
        say(&format!("no cascade record in '{checkout}' — a mechanical ticket no cascade ran for is reviewed from the author the session names (AGENT_SESSION_MODEL); if a cascade built it, dispatch with its --worktree"));
    }
    Ok(())
}

/// The review on the contract: staged for an in-session reviewer, or sent to
/// the agent harness its tier names.
pub(super) fn dispatch(d: &Dispatch, cascade: Option<Cascade>, args: &[Vec<u8>]) -> Step<u8> {
    let file = cat(&[&d.root, b"/", CONTRACT.as_bytes()]);
    let Some(contract) = req::read(&file) else {
        return Err(die(&format!("no worker contract at {CONTRACT} — /review-pr cannot be dispatched without it")));
    };
    let dry_run = args.iter().any(|a| a == b"--dry-run");
    if !dry_run && sibling::sh(RESOLVER, &d.size.args(&[b"--harness"]), &super::tier_quiet(), None).text().is_empty() {
        return hand_back(d, &contract, args);
    }
    let mut args = with_prompts(args, |text| [b"--set".to_vec(), cat(&[b"SPEC=", text])])?;
    if d.lines.is_empty() {
        args.extend([b"--prompt-file".to_vec(), file]);
        return d.send(cascade, &args);
    }
    // The spawn's two lines open what the worker reads, so they go under the
    // contract's editor header, in a copy that is gone when the worker ends.
    let no_scratch = || die("cannot stage the worker contract");
    let scratch = Scratch::make("skill-dispatch").ok_or_else(no_scratch)?;
    hold_signals();
    let copy = join(scratch.0.as_os_str().as_encoded_bytes(), "contract.md");
    write(&copy, &under_header(&contract, &d.lines)).map_err(|_| no_scratch())?;
    args.extend([b"--prompt-file".to_vec(), copy]);
    match cascade {
        Some(c) => c.run(d, &args),
        None => wait(d.worker(&args)),
    }
}

/// A prompt with lines put under its editor header, or first without one.
fn under_header(text: &[u8], put: &[u8]) -> Vec<u8> {
    let at = prompt::past_header(text).map_or(0, |body| text.len() - body.len());
    cat(&[&text[..at], put, &text[at..]])
}

/// What to stage: under which name, the contract to fill, and how its
/// preamble opens.
pub(super) struct Plan<'a> {
    pub state: &'a str,
    pub contract: &'a [u8],
    pub lead: &'a str,
    /// Also stage the spec's text as a file of its own (runtime/R206).
    pub spec: bool,
}

/// A review staged as files: where, and the commit it pins.
pub(super) struct Staged {
    pub state: Vec<u8>,
    pub sha: Vec<u8>,
}

impl Staged {
    pub fn prompt(&self) -> Vec<u8> {
        join(&self.state, "prompt")
    }
}

/// The markers a review's own arguments fill, each named once.
fn markers(args: &[Vec<u8>]) -> Step<Vec<Marker>> {
    let mut found: Vec<Marker> = Vec::new();
    let mut rest = args.iter();
    while let Some(a) = rest.next() {
        if ![&b"--prompt"[..], b"--set", b"--set-file"].contains(&a.as_slice()) {
            continue;
        }
        let v = rest.next().ok_or_else(|| die(&format!("{} needs a value", s(a))))?;
        let (name, value) = if a == b"--prompt" {
            (&b"SPEC"[..], v.as_slice())
        } else {
            split_pair(v).ok_or_else(|| die(&format!("{} takes NAME=VALUE, got '{}'", s(a), s(v))))?
        };
        if !prompt::is_name(name) {
            return Err(die(&format!("a marker NAME must match [A-Za-z_][A-Za-z0-9_]*, got '{}'", s(name))));
        }
        let from_file = a == b"--set-file" && !value.is_empty();
        if from_file && !is_file(value) {
            return Err(die(&format!("--set-file path is not a readable file: {}", s(value))));
        }
        if found.iter().any(|m| m.name == name) {
            return Err(die(&format!("marker '{}' is set twice — a NAME may appear in one --set or --set-file only", s(name))));
        }
        let value = if from_file { Value::File(value.to_vec()) } else { Value::Inline(value.to_vec()) };
        found.push(Marker { name: name.to_vec(), value });
    }
    Ok(found)
}

/// The text a ref marker was given; one given as a file names no ref.
fn reference<'a>(markers: &'a [Marker], name: &[u8]) -> &'a [u8] {
    match markers.iter().find(|m| m.name == name).map(|m| &m.value) {
        Some(Value::Inline(v)) => v,
        _ => b"",
    }
}

/// Pin the branch's commit and stage its diff and the filled contract under
/// `<git dir>/<state>`.
pub(super) fn stage(d: &Dispatch, plan: &Plan, args: &[Vec<u8>]) -> Step<Staged> {
    let markers = markers(args)?;
    let (branch, base) = (reference(&markers, b"BRANCH"), reference(&markers, b"BASE"));
    let missing: Vec<&str> =
        [(branch, "--set BRANCH=<branch>"), (base, "--set BASE=<base>")].iter().filter(|(v, _)| v.is_empty()).map(|(_, flag)| *flag).collect();
    if !missing.is_empty() {
        return Err(die(&format!("missing {}; an in-session review is handed back with its diff staged, so it needs both refs — repair the call and dispatch again", missing.join(" and "))));
    }
    for r in [branch, base] {
        if r.starts_with(b"-") {
            return Err(die(&format!("BRANCH and BASE name refs; '{}' opens with '-' and would read as an option", s(r))));
        }
    }
    let checkout = d.o.checkout();
    let Some(sha) = commit_in(checkout, branch) else {
        return Err(die(&format!("BRANCH '{}' names no commit in '{}' — the in-session review pins the commit it hands back", s(branch), s(checkout))));
    };
    if commit_in(checkout, base).is_none() {
        return Err(die(&format!("BASE '{}' names no commit in '{}'", s(base), s(checkout))));
    }
    let Some(dir) = git_dir(checkout) else { return Err(die(&format!("'{}' is no git checkout", s(checkout)))) };
    let state = join(&dir, plan.state);
    let at = s(&state);
    remove(&state);
    if std::fs::create_dir_all(path(&state)).is_err() {
        return Err(die(&format!("cannot stage the in-session review under '{at}'")));
    }
    // From here a refusal leaves nothing staged for a broker to read.
    let refused = |why: String| {
        remove(&state);
        die(&why)
    };
    let range = cat(&[base, b"...", &sha]);
    let diff = git_loud(checkout, &[b"diff", &range]);
    if !diff.ok() || write(&join(&state, "diff"), &diff.out).is_err() || write(&join(&state, "commit"), &cat(&[&sha, b"\n"])).is_err() {
        return Err(refused(format!("cannot stage the diff of '{}'", s(&range))));
    }
    let mut spec_note = String::new();
    if plan.spec {
        let text = match markers.iter().find(|m| m.name == b"SPEC").map(|m| &m.value) {
            Some(Value::File(f)) => std::fs::read(path(f)).map_err(|_| refused(format!("cannot read the ticket body '{}'", s(f))))?,
            Some(Value::Inline(v)) => cat(&[v, b"\n"]),
            None => Vec::new(),
        };
        if write(&join(&state, "spec"), &text).is_err() {
            return Err(refused(format!("cannot stage the ticket body under '{at}'")));
        }
        spec_note = format!(" The ticket body is staged at {at}/spec.");
    }
    let preamble = format!(
        "{} The commit to review is {sha} — `git rev-parse {}` when this review was handed back — and `git diff {}` is staged at {at}/diff.{spec_note} Wherever the text below tells you to run either command, read those instead, and report that sha as REVIEWED.\n\n",
        plan.lead,
        s(branch),
        s(&range),
        sha = s(&sha),
    );
    let staged = Staged { state: state.clone(), sha };
    let filled = filled(plan.contract, &markers).ok_or(());
    let written = filled.and_then(|text| write(&staged.prompt(), &cat(&[&d.lines, preamble.as_bytes(), &text])).map_err(|_| ()));
    written.map_err(|()| refused(format!("cannot render the worker contract into '{at}/prompt'")))?;
    Ok(staged)
}

/// The contract past its editor header, its markers filled; `None` when the
/// header never closes.
fn filled(contract: &[u8], markers: &[Marker]) -> Option<Vec<u8>> {
    let pairs: Vec<_> = markers
        .iter()
        .map(|m| {
            let value = match &m.value {
                Value::Inline(v) => v.clone(),
                Value::File(f) => prompt::file_value(&std::fs::read(path(f)).unwrap_or_default()),
            };
            (m.name.clone(), value)
        })
        .collect();
    match prompt::header(contract) {
        Header::Absent => Some(prompt::fill(contract, &pairs)),
        Header::Stripped(body) => Some(prompt::fill(&body, &pairs)),
        Header::Unclosed => None,
    }
}

/// The arguments agent-dispatch still takes once the markers are in the
/// staged prompt.
pub(super) fn without_markers(args: &[Vec<u8>]) -> Vec<Vec<u8>> {
    let mut out = Vec::new();
    let mut rest = args.iter();
    while let Some(a) = rest.next() {
        if [&b"--prompt"[..], b"--set", b"--set-file"].contains(&a.as_slice()) {
            rest.next();
        } else {
            out.push(a.clone());
        }
    }
    out
}

/// Stage the review and hand it to the calling session. agent-dispatch is
/// still asked, since the in-session answer is its to give: any other status
/// is passed on with nothing left staged.
fn hand_back(d: &Dispatch, contract: &[u8], args: &[Vec<u8>]) -> Step<u8> {
    let plan = Plan {
        state: "skill-review",
        contract,
        lead: "You run in this session, on an agent type that reads files and runs no command, so the dispatcher ran git for you.",
        spec: false,
    };
    let review = stage(d, &plan, args)?;
    let mut args = without_markers(args);
    args.extend([b"--prompt-file".to_vec(), review.prompt()]);
    let asked = d.worker(&args).stderr(Stdio::inherit()).output();
    let (status, model) = asked.map_or((super::NO_PROGRAM, Vec::new()), |o| (crate::stamp::code(o.status) as u8, chomp(o.stdout)));
    if status == IN_SESSION {
        let (state, sha) = (s(&review.state), s(&review.sha));
        let named = if model.is_empty() { "none: the spawn inherits".to_string() } else { s(&model) };
        say(&format!("the review is yours to spawn in-session — agent type '{}', model '{named}', its prompt verbatim from {state}/prompt (commit {sha}, its diff beside it). Save the report it returns to a file outside the working tree, then run the broker on that file with --commit {sha}: the broker validates and posts it.", s(&d.size.tier)));
    } else {
        remove(&review.state);
    }
    if !model.is_empty() {
        print(&cat(&[&model, b"\n"]));
    }
    Ok(status)
}
