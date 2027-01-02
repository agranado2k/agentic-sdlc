//! Cheap first, where an oracle decides (PRD #580, ADR-0018). A mechanical
//! ticket runs on the policy's cascade model; the ticket's own oracle and the
//! pairing guard then run in its worktree, and their two exit codes alone say
//! whether the rung passed — the worker's report is never read. A red rung is
//! reset to the ticket's base and the ticket runs again on the tier's mapped
//! model, or the implementer tier's when that is the cascade model itself: an
//! escalation has to change the model.
//!
//! A rung whose model names no agent harness is HANDED BACK: exit 3, its
//! prompt and the cascade's state staged under `<git dir>/skill-cascade`. The
//! calling session spawns it and runs the same call again with `--rung-done`,
//! which judges what the rung committed and goes on from there. While that
//! state stands the rung has no verdict, so `--deliver` and a plain re-run are
//! refused, and only `--restart` starts over.
//!
//! A passed rung's model is recorded beside the state as the diff's author,
//! which is what its review is resolved against (ADR-0030).

use super::{
    commit_in, die, git, git_dir, git_loud, has_trace, hold_signals, is_run, quiet, remove, say, signalled, staged, tier_policy, tier_policy_file,
    tier_policy_text, wait, write, Dispatch, Step, EX_CONFIG, EX_USAGE, IN_SESSION, NO_PROGRAM, RESOLVER, TRACE, UNREACHABLE,
};
use crate::budget::policy_value;
use crate::policy_reader::logical_abs;
use crate::requirement::{cat, is_blank, is_file, join, lines, os, path, physical, trim_end, trim_start};
use crate::sibling::{self, find, s};
use crate::stamp::Scratch;
use std::fs::File;
use std::os::fd::AsFd;
use std::process::{Command, Stdio};

/// What a cascade leaves in the worktree's git directory: a rung handed back
/// and unjudged, and the author its passed verdict recorded.
pub(super) const STATE: &str = "skill-cascade";
pub(super) const AUTHOR: &str = "skill-cascade-author";

/// agent-dispatch's refusal to nest; its other refusals are the dispatcher's.
const TOO_DEEP: u8 = 4;
/// A red guard for a tree the rung left uncommitted, which the pairing guard,
/// reading commits only, would pass unseen.
const UNCOMMITTED: u8 = 3;

const CHEAP_MODEL: &str = "AGENT_CASCADE_MECHANICAL";
const WHOLE_SUITE: &[u8] = b"sh -c 'for t in tests/*.sh; do sh \"$t\" || exit 1; done'";

/// What an oracle line says before its command.
const ORACLE: &[u8] = b"the oracle: `";

/// The line that opens a ticket's Acceptance section, when it is an oracle
/// line. The section opens with a heading, or a bold lead at a line's start
/// whose own text, when it has any, is the section's first line (#759). An
/// oracle line anywhere else is prose.
fn oracle_line(ticket: &[u8]) -> Option<&[u8]> {
    let mut inside = false;
    for l in lines(ticket) {
        let hashes = l.iter().take_while(|&&c| c == b'#').count();
        if hashes > 0 && trim_end(trim_start(&l[hashes..], is_blank), is_blank) == b"Acceptance" {
            inside = true;
        } else if inside {
            if l.iter().all(|&c| is_blank(c)) {
                continue;
            }
            return find(l, ORACLE).map(|_| l);
        } else if let Some(lead) = l.strip_prefix(b"**Acceptance") {
            let Some(rest) = lead.strip_prefix(b".").unwrap_or(lead).strip_prefix(b"**") else { continue };
            let rest = trim_start(rest, is_blank);
            if rest.is_empty() {
                inside = true;
            } else if find(rest, ORACLE).is_some() {
                return Some(rest);
            }
        }
    }
    None
}

/// The command an oracle line selects from the closed list /implement names.
/// The line is ticket text, untrusted: it chooses one of these, and supplies
/// none.
fn oracle(ticket: &[u8], worktree: &[u8]) -> Option<Vec<u8>> {
    let line = oracle_line(ticket)?;
    let named = (0..line.len()).rev().filter(|&i| line[i..].starts_with(ORACLE)).find_map(|i| {
        let text = &line[i + ORACLE.len()..];
        text.iter().position(|&c| c == b'`').map(|end| &text[..end])
    })?;
    match named {
        b"sh scripts/check.sh" | b"scripts/check.sh" => Some(b"sh scripts/check.sh".to_vec()),
        WHOLE_SUITE => Some(WHOLE_SUITE.to_vec()),
        _ => {
            let suite = named.strip_prefix(b"sh tests/")?.strip_suffix(b".sh")?;
            let plain = !suite.is_empty() && suite.iter().all(|c| c.is_ascii_alphanumeric() || b"._-".contains(c));
            (plain && is_file(&cat(&[worktree, b"/tests/", suite, b".sh"]))).then(|| named.to_vec())
        }
    }
}

fn ticket_text(d: &Dispatch) -> Vec<u8> {
    std::fs::read(path(&d.o.ticket_file)).unwrap_or_default()
}

/// Whether the ticket is one a cascade builds: the policy declares one, and
/// the oracle line selects a command.
pub(super) fn builds(d: &Dispatch) -> Step<bool> {
    Ok(!policy_value(&tier_policy(&d.root)?, CHEAP_MODEL).is_empty() && oracle(&ticket_text(d), d.o.checkout()).is_some())
}

/// The two exit codes that are a rung's verdict.
struct Judged {
    oracle: u8,
    guard: u8,
}

impl Judged {
    fn green(&self) -> bool {
        self.oracle == 0 && self.guard == 0
    }
}

/// How a rung's dispatch ended.
enum Rung {
    Judged(Judged),
    InSession,
    Unreachable,
    /// No worker ran — or one ended with a status the dispatcher keeps for
    /// saying so, and that is never judged as work.
    NoWork(u8),
}

/// How the cascade ended.
enum End {
    Status(u8),
    /// Refused the cheap rung: the ticket runs on the tier's mapped model.
    Plain,
}

/// A rung's number, the policy it runs under and where its stdout goes.
struct Attempt<'a> {
    n: u8,
    policy: &'a [u8],
    out: &'a [u8],
}

pub(super) struct Cascade {
    oracle: Vec<u8>,
    guard: &'static str,
    worktree: Vec<u8>,
    base: Vec<u8>,
    state: Vec<u8>,
    author: Vec<u8>,
    run: Vec<u8>,
    parent: Vec<u8>,
    /// The run is this cascade's to close: a hand-back leaves it open.
    open: bool,
}

impl Cascade {
    /// The cascade this call runs, `None` when it runs none; `--deliver`,
    /// `--dry-run` and `--restart` are answered here, before anything runs.
    pub(super) fn planned(d: &Dispatch) -> Step<Option<Cascade>> {
        let o = &d.o;
        let cascade = Cascade::possible(d)?;
        let none = cascade.is_none();
        if o.rung_done && none {
            return Err(die("--rung-done judges a rung a cascade handed back in-session, and this dispatch runs no cascade"));
        }
        if o.deliver && none {
            return Err(die("--deliver asks a cascade whether a rung it handed back awaits its verdict, and this dispatch runs no cascade"));
        }
        if o.deliver && o.rung_done {
            return Err(die("--deliver and --rung-done are two calls: --rung-done records the rung's verdict, then --deliver asks whether the PR may open"));
        }
        if o.restart && none {
            return Err(die("--restart starts a cascade over, and this dispatch runs no cascade"));
        }
        if o.restart && (o.rung_done || o.deliver) {
            return Err(die("--restart starts the cascade over; it is never the same call as --rung-done or --deliver"));
        }
        let Some(c) = cascade else { return Ok(None) };
        let unjudged = is_file(&join(&c.state, "rung")).then(|| s(&staged(&c.state, "rung")));
        let worktree = s(&c.worktree);
        if o.deliver {
            if let Some(n) = unjudged {
                return Err(die(&format!(
                    "--deliver refused — rung {n} was handed back in '{worktree}' and has no recorded verdict; the pull request does not open until it has one. Record it first: {}",
                    c.verdict_call(d)
                )));
            }
            say(&format!("no rung handed back in '{worktree}' awaits a verdict; deliver: push and open the pull request"));
            return Ok(None);
        }
        if o.dry_run() {
            say(&format!("cascade — rung 1 on the cascade model, judged by '{}' and the pairing guard; a red rung resets to {} and rung 2 runs on the tier's mapped model, or the implementer tier's when that is the cascade model itself. A dry run runs neither.", s(&c.oracle), s(&c.base)));
            return Ok(None);
        }
        if let Some(n) = unjudged.filter(|_| !o.rung_done) {
            if !o.restart {
                return Err(die(&format!(
                    "cascade refused — rung {n} was handed back in '{worktree}' and has no recorded verdict; re-running the cascade would discard it. Record its verdict: {} — or start over, ending its run, with the same call and --restart",
                    c.verdict_call(d)
                )));
            }
            let run = staged(&c.state, "run");
            if is_run(&run) {
                end_run(&run, "stopped", &format!("the cascade was restarted with rung {n} unjudged"));
                say(&format!("--restart — rung {n} was handed back unjudged; its run {} is ended, stopped, and the cascade starts over from rung 1", s(&run)));
            }
            remove(&c.state);
        }
        Ok(Some(c))
    }

    /// A mechanical ticket under a policy that declares a cascade, with an
    /// oracle to judge it by, in a linked worktree a red rung may be reset in
    /// and that carries a pairing guard.
    fn possible(d: &Dispatch) -> Step<Option<Cascade>> {
        if d.size.tier != b"mechanical" || policy_value(&tier_policy(&d.root)?, CHEAP_MODEL).is_empty() {
            return Ok(None);
        }
        let (ticket, wt) = (ticket_text(d), &d.o.worktree);
        if oracle_line(&ticket).is_none() {
            say("cascade refused — the ticket names no oracle command (its Acceptance section opens with none); running on the mechanical tier's mapped model");
            return Ok(None);
        }
        let Some(oracle) = oracle(&ticket, d.o.checkout()) else {
            say("cascade refused — the ticket's oracle line names no command on the closed list (the docs gate, one suite under tests/, the full suite); it is not run, and the ticket runs on the mechanical tier's mapped model");
            return Ok(None);
        };
        if wt.is_empty() || d.o.base.is_empty() {
            return Err(die("a cascade needs --worktree <the ticket's worktree> and --base <its base>: a red rung is reset to the base, in that worktree"));
        }
        let shown = s(wt);
        if !path(wt).is_dir() {
            return Err(die(&format!("--worktree '{shown}' is not a directory")));
        }
        let Some(dir) = git_dir(wt) else { return Err(die(&format!("--worktree '{shown}' is not a git working tree"))) };
        let common = git(wt, &[b"rev-parse", b"--git-common-dir"]).text();
        let common = if common.starts_with(b"/") { common } else { cat(&[wt, b"/", &common]) };
        if physical(&dir) == physical(&common) {
            return Err(die(&format!("--worktree '{shown}' is a main working tree; a cascade resets only a linked worktree, never a root checkout")));
        }
        let Some(base) = commit_in(wt, &d.o.base) else { return Err(die(&format!("--base names no commit in '{shown}'"))) };
        let guards = ["scripts/guards.kit.sh", "scripts/tdd-pairing-guard.sh"];
        let Some(guard) = guards.into_iter().find(|g| is_file(&join(wt, g))) else {
            say("cascade refused — the worktree carries no pairing guard to judge a rung by; running on the mechanical tier's mapped model");
            return Ok(None);
        };
        Ok(Some(Cascade {
            oracle,
            guard,
            worktree: wt.clone(),
            base,
            state: join(&dir, STATE),
            author: join(&dir, AUTHOR),
            run: Vec::new(),
            parent: Vec::new(),
            open: false,
        }))
    }

    /// The call that records an unjudged rung's verdict: the one its hand-back
    /// saved, or this one when the state holds none.
    fn verdict_call(&self, d: &Dispatch) -> String {
        let saved = staged(&self.state, "call");
        format!("{} --rung-done", s(if saved.is_empty() { &d.call } else { &saved }))
    }

    /// Both rungs, to the cascade's own status. Its scratch goes first, then
    /// its run is closed, whatever ended it.
    pub(super) fn run(mut self, d: &Dispatch, args: &[Vec<u8>]) -> Step<u8> {
        let Some(scratch) = Scratch::make(STATE) else { return Err(die("no scratch for the cascade")) };
        hold_signals();
        let end = self.rungs(d, args, scratch.0.as_os_str().as_encoded_bytes());
        drop(scratch);
        match end {
            Ok(End::Plain) => {
                self.close(UNREACHABLE);
                // Waited on, not become: the caller may hold a scratch to remove.
                wait(d.worker(args))
            }
            Ok(End::Status(status)) | Err(status) => {
                self.close(status);
                Ok(status)
            }
        }
    }

    fn rungs(&mut self, d: &Dispatch, args: &[Vec<u8>], scratch: &[u8]) -> Step<End> {
        let (cheap, out) = (join(scratch, "cheap.config.sh"), join(scratch, "rung1.out"));
        stage_policy(d, format!("${CHEAP_MODEL}").as_bytes(), &cheap)?;
        let model = model_under(d, &cheap);
        if d.o.rung_done {
            return self.resume(d, args, scratch, &model);
        }
        // The run is the trace's own: minted and registered under the run
        // this dispatch is under, by this process's own child, so the
        // registry takes this dispatcher as the process it lives as long as.
        self.parent = d.id.run.clone();
        let subject = cat(&[b"subject=ticket:", &d.o.ticket]);
        let mut begin: Vec<&[u8]> = vec![b"begin", b"--detached", super::bare(&d.skill)];
        if !d.o.ticket.is_empty() {
            begin.push(&subject);
        }
        if has_trace() {
            let begun = sibling::sh_out(TRACE, &begin, &quiet());
            self.open = begun.ok() && !begun.text().is_empty();
            self.run = if self.open { begun.text() } else { Vec::new() };
        }
        remove(&self.state);
        let _ = std::fs::remove_file(path(&self.author));

        let first = Attempt { n: 1, policy: &cheap, out: &out };
        match self.rung(d, args, &first)? {
            Rung::Judged(v) => self.after_first(d, args, scratch, &model, &v),
            Rung::InSession => self.hand_back(d, &first),
            Rung::Unreachable => {
                self.emit(d, &model, "refused", 1, &[], "the cascade model names an agent harness that is not reachable from here; an oracle cannot judge work this process never ran");
                say(&format!("cascade refused — the cascade model's agent harness is not reachable from here (exit {UNREACHABLE}); running on the mechanical tier's mapped model"));
                Ok(End::Plain)
            }
            Rung::NoWork(status) => Ok(End::Status(pass_through(&out, status))),
        }
    }

    /// `--rung-done`: the oracle and the guard on what the rung handed back
    /// here committed, then on from that rung as if it had run here.
    fn resume(&mut self, d: &Dispatch, args: &[Vec<u8>], scratch: &[u8], model: &[u8]) -> Step<End> {
        if !["run", "rung", "base"].iter().all(|f| is_file(&join(&self.state, f))) {
            return Err(die(&format!("--rung-done: no rung was handed back in '{}' — run the dispatch without it first", s(&self.worktree))));
        }
        if staged(&self.state, "base") != self.base {
            return Err(die("--rung-done: the rung was handed back against another --base; judge it with that --base, or start over with the plain call and --restart"));
        }
        (self.run, self.parent) = (staged(&self.state, "run"), staged(&self.state, "parent"));
        self.open = is_run(&self.run);
        let rung = staged(&self.state, "rung");
        let v = self.judge()?;
        match rung.as_slice() {
            b"1" => self.after_first(d, args, scratch, model, &v),
            b"2" => {
                let policy = self.escalation(d, scratch, model, false)?;
                self.after_second(d, &policy, &v)
            }
            _ => Err(die("--rung-done: the hand-back state names no rung this cascade has")),
        }
    }

    /// Rung 1's verdict, then rung 2 on a red one.
    fn after_first(&mut self, d: &Dispatch, args: &[Vec<u8>], scratch: &[u8], model: &[u8], v: &Judged) -> Step<End> {
        if v.green() {
            self.verdict(d, 1, model, "passed", v, "the oracle and the pairing guard are green on the cascade model")?;
            remove(&self.state);
            return Ok(End::Status(pass_through(&join(scratch, "rung1.out"), 0)));
        }
        self.verdict(d, 1, model, "escalated", v, "the oracle or the pairing guard is red on the cascade model")?;
        say(&format!(
            "cascade escalated — oracle exit {}, pairing guard exit {} on the cascade model; resetting the worktree to {} and running the mechanical tier's mapped model",
            v.oracle,
            v.guard,
            s(&self.base)
        ));
        // A stop keeps the cheap rung's work: nothing is discarded for a rung
        // that will not run.
        if let Some(sig) = signalled() {
            return Err(128 + sig);
        }
        let reset = git_loud(&self.worktree, &[b"reset", b"-q", b"--hard", &self.base]).ok() && git_loud(&self.worktree, &[b"clean", b"-qfd"]).ok();
        if !reset {
            return Err(die(&format!("the reset of '{}' to {} failed; rung 2 does not run on a dirty tree", s(&self.worktree), s(&self.base))));
        }
        remove(&self.state);

        let (policy, out) = (self.escalation(d, scratch, model, true)?, join(scratch, "rung2.out"));
        let second = Attempt { n: 2, policy: &policy, out: &out };
        match self.rung(d, args, &second)? {
            Rung::Judged(v) => {
                pass_through(&out, 0);
                self.after_second(d, &policy, &v)
            }
            Rung::InSession => self.hand_back(d, &second),
            Rung::Unreachable => {
                self.emit(d, &model_under(d, &policy), "in-session", 2, &[], "the mapped model names an agent harness that is not reachable from here; the caller spawns it and holds the oracle");
                Ok(End::Status(pass_through(&out, UNREACHABLE)))
            }
            Rung::NoWork(status) => Ok(End::Status(pass_through(&out, status))),
        }
    }

    fn after_second(&mut self, d: &Dispatch, policy: &[u8], v: &Judged) -> Step<End> {
        let model = model_under(d, policy);
        remove(&self.state);
        if v.green() {
            self.verdict(d, 2, &model, "passed", v, "the oracle and the pairing guard are green on the mapped model")?;
            return Ok(End::Status(0));
        }
        self.verdict(d, 2, &model, "failed", v, "the oracle or the pairing guard is red on the mapped model too")?;
        say(&format!(
            "cascade failed — the mapped model's rung is red too (oracle exit {}, pairing guard exit {}); the ticket goes back to a human",
            v.oracle, v.guard
        ));
        Ok(End::Status(1))
    }

    /// The policy rung 2 runs under: the tier's own, or — when that maps the
    /// cascade's own model — a copy that gives the tier the implementer's.
    fn escalation(&self, d: &Dispatch, scratch: &[u8], cheap: &[u8], loud: bool) -> Step<Vec<u8>> {
        let own = tier_policy_file();
        let harness = |policy: &[u8]| ask(policy, &d.size.args(&[b"--harness"])).unwrap_or_default();
        if cheap != model_under(d, &own) || harness(&join(scratch, "cheap.config.sh")) != harness(&own) {
            return Ok(own);
        }
        let implementer = super::Sizing { tier: b"implementer".to_vec(), domain: d.size.domain.clone() };
        let model = ask(&own, &implementer.args(&[])).unwrap_or_default();
        let harness = ask(&own, &implementer.args(&[b"--harness"])).unwrap_or_default();
        if model.is_empty() {
            return Ok(own);
        }
        let value = if harness.is_empty() { model.clone() } else { cat(&[&harness, b":", &model]) };
        if value.contains(&b'\'') {
            return Err(die("the implementer tier's value carries a quote; the cascade cannot stage its escalation"));
        }
        let policy = join(scratch, "escalate.config.sh");
        stage_policy(d, &cat(&[b"'", &value, b"'"]), &policy)?;
        if loud {
            say(&format!("the mechanical tier maps the cascade's own model ({}); rung 2 escalates to the implementer tier's model ({})", s(cheap), s(&model)));
        }
        Ok(policy)
    }

    /// One rung, run in the worktree and judged when a worker ran.
    fn rung(&self, d: &Dispatch, args: &[Vec<u8>], r: &Attempt) -> Step<Rung> {
        let out = File::create(path(r.out)).map_err(|_| die("no scratch for the cascade"))?;
        let mut c = d.worker(args);
        c.current_dir(path(&self.worktree)).stdout(out);
        c.env("TRACE_RUN", os(&self.run)).env("TRACE_PARENT", os(&self.parent)).env("AGENTS_CONFIG", os(r.policy));
        Ok(match wait(c)? {
            IN_SESSION => Rung::InSession,
            UNREACHABLE => Rung::Unreachable,
            status @ (EX_USAGE | TOO_DEEP | EX_CONFIG | NO_PROGRAM) => Rung::NoWork(status),
            _ => Rung::Judged(self.judge()?),
        })
    }

    /// The oracle and the pairing guard on what the worktree holds, their
    /// output on stderr: stdout is the rung's report's.
    fn judge(&self) -> Step<Judged> {
        let here = |args: &[&[u8]]| {
            let mut c = Command::new("sh");
            c.args(args.iter().map(|a| os(a))).current_dir(path(&self.worktree)).env_remove("AGENTIC_SDLC_SCRIPT");
            if let Ok(err) = std::io::stderr().as_fd().try_clone_to_owned() {
                c.stdout(Stdio::from(err));
            }
            wait(c)
        };
        let oracle = here(&[b"-c", &self.oracle])?;
        let mut guard = here(&[self.guard.as_bytes(), &self.base, b"HEAD"])?;
        if guard == 0 && !git(&self.worktree, &[b"status", b"--porcelain", b"--untracked-files=all"]).text().is_empty() {
            say(&format!("the rung left uncommitted work in '{}'; the pairing guard cannot judge it, so the guard counts red", s(&self.worktree)));
            guard = UNCOMMITTED;
        }
        Ok(Judged { oracle, guard })
    }

    /// Hand a rung to the calling session: its prompt and this cascade's state
    /// staged, its model on stdout, the run left open for `--rung-done`.
    fn hand_back(&mut self, d: &Dispatch, r: &Attempt) -> Step<End> {
        let state = s(&self.state);
        let worktree = logical_abs(&self.worktree);
        remove(&self.state);
        let rung = r.n.to_string();
        let files = [("run", &self.run[..]), ("parent", &self.parent), ("rung", rung.as_bytes()), ("base", &self.base), ("call", &d.call)];
        let written = std::fs::create_dir_all(path(&self.state))
            .and_then(|()| files.iter().try_for_each(|(name, v)| write(&join(&self.state, name), &cat(&[v, b"\n"]))))
            .and_then(|()| write(&join(&self.state, "prompt"), &self.rung_prompt(d, r.n, &worktree)?));
        if written.is_err() {
            return Err(die(&format!("cannot stage the in-session rung under '{state}'")));
        }
        let model = model_under(d, r.policy);
        self.emit(d, &model, "in-session", r.n, &[], "the model names no agent harness this dispatcher runs; the calling session spawns the rung, then runs the dispatch again with --rung-done");
        let named = if model.is_empty() { "none: the spawn inherits".to_string() } else { s(&model) };
        say(&format!(
            "rung {} is yours to spawn in-session — agent type '{}', model '{named}', its prompt verbatim from {state}/prompt. When the rung returns, run this same command again with --rung-done: the oracle and the pairing guard judge what it committed in {}.",
            r.n,
            s(&d.size.tier),
            s(&worktree)
        ));
        pass_through(r.out, 0);
        self.open = false;
        Ok(End::Status(IN_SESSION))
    }

    fn rung_prompt(&self, d: &Dispatch, n: u8, worktree: &[u8]) -> std::io::Result<Vec<u8>> {
        let asked = if d.o.prompt_file.is_empty() {
            cat(&[b"Run ", &d.skill, b". ", &d.o.prompt, b"\n"])
        } else {
            std::fs::read(path(&d.o.prompt_file))?
        };
        Ok(cat(&[
            &super::spawn_lines(&self.run, &self.parent, &d.size, &d.skill, d.o.ticket_or_none()),
            format!("You are rung {n} of a cheap-first cascade. Work only in the worktree {}, and commit your work there.\n", s(worktree)).as_bytes(),
            b"Stop before anything leaves that worktree: no push, no pull request, no review request, and never dispatch this ticket again.\n",
            b"Your report is never read: the ticket's oracle and the pairing guard judge what you committed.\n\n",
            &asked,
        ]))
    }

    /// A judged rung's record, its model named as the work's author. A passed
    /// one leaves that author beside the state, an unnamed model included: the
    /// record is also the evidence that a cascade ran (#881).
    fn verdict(&self, d: &Dispatch, n: u8, model: &[u8], outcome: &str, v: &Judged, reason: &str) -> Step<()> {
        let mut judged = vec![format!("data.oracle_exit={}", v.oracle).into_bytes(), format!("data.guard_exit={}", v.guard).into_bytes()];
        if !model.is_empty() {
            judged.push(cat(&[b"data.author=", model]));
        }
        self.emit(d, model, outcome, n, &judged, reason);
        if outcome == "passed" {
            write(&self.author, &cat(&[b"model=", model, b"\nticket=", d.o.ticket_or_none(), b"\n"]))
                .map_err(|_| die(&format!("cannot record the rung's author at '{}'; its review would be resolved from the wrong model", s(&self.author))))?;
        }
        Ok(())
    }

    /// One `spawn` under the cascade's run, or none.
    fn emit(&self, d: &Dispatch, model: &[u8], outcome: &str, n: u8, more: &[Vec<u8>], reason: &str) {
        if !has_trace() {
            return;
        }
        let mut event = vec![b"emit".to_vec(), b"kind=spawn".to_vec(), cat(&[b"subject=run:", &self.run]), b"tier=mechanical".to_vec()];
        if !d.size.domain.is_empty() {
            event.push(cat(&[b"domain=", &d.size.domain]));
        }
        event.push(cat(&[b"skill=", super::bare(&d.skill)]));
        event.push(cat(&[b"model=", model]));
        event.push(format!("outcome={outcome}").into_bytes());
        event.push(format!("data.rung={n}").into_bytes());
        event.extend_from_slice(more);
        event.push(format!("reason={reason}").into_bytes());
        let event: Vec<&[u8]> = event.iter().map(Vec::as_slice).collect();
        sibling::sh(TRACE, &event, &[("TRACE_RUN", os(&self.run)), ("TRACE_PARENT", os(&self.parent))], None);
    }

    fn close(&mut self, status: u8) {
        if std::mem::take(&mut self.open) {
            end_run(&self.run, if status == 0 { "ok" } else { "stopped" }, &format!("the cascade exited {status}"));
        }
    }
}

fn end_run(run: &[u8], outcome: &str, reason: &str) {
    sibling::sh(TRACE, &[b"end", run, format!("outcome={outcome}").as_bytes(), format!("reason={reason}").as_bytes()], &quiet(), None);
}

/// A rung's stdout as this dispatcher's, and the status it ends with.
fn pass_through(out: &[u8], status: u8) -> u8 {
    crate::guards::print(&std::fs::read(path(out)).unwrap_or_default());
    status
}

/// The tier policy with the mechanical tier mapped to `value` for one rung: a
/// copy with assignments after it, since a policy file is read and never run.
/// An empty domain value is an unmapped one.
fn stage_policy(d: &Dispatch, value: &[u8], file: &[u8]) -> Step<()> {
    let mut text = cat(&[&tier_policy_text()?, b"\nAGENT_TIER_MECHANICAL=", value, b"\n"]);
    if !d.size.domain.is_empty() {
        let name = s(&d.size.domain).to_uppercase().replace('-', "_");
        text.extend_from_slice(format!("AGENT_TIER_MECHANICAL_{name}=''\n").as_bytes());
    }
    write(file, &text).map_err(|_| die("no scratch for the cascade"))
}

/// The resolver under a policy, `None` when it refuses; its stderr dropped.
fn ask(policy: &[u8], args: &[&[u8]]) -> Option<Vec<u8>> {
    let r = sibling::sh(RESOLVER, args, &[("AGENTS_CONFIG", os(policy))], None);
    r.ok().then(|| r.text())
}

/// The model this dispatch's tier resolves to under a policy.
fn model_under(d: &Dispatch, policy: &[u8]) -> Vec<u8> {
    ask(policy, &d.size.args(&[])).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_oracle_line_opens_the_acceptance_section() {
        let line = |t: &str| oracle_line(t.as_bytes()).map(s);
        let named = Some("the oracle: `x`".to_string());
        assert_eq!(line("### Acceptance \n\n \t\nthe oracle: `x`\n"), named);
        assert_eq!(line("**Acceptance.**  the oracle: `x`\n"), named);
        assert_eq!(line("**Acceptance**\n\nthe oracle: `x`\n"), named);
        // A lead with prose after it opens nothing; a heading below still can.
        assert_eq!(line("**Acceptance.** is below\n## Acceptance\nthe oracle: `x`\n"), named);
        for prose in ["the oracle: `x`\n", "## Acceptance\n- done\nthe oracle: `x`\n", "## Acceptance tests\nthe oracle: `x`\n", "Acceptance\nthe oracle: `x`\n"] {
            assert_eq!(line(prose), None, "{prose}");
        }
    }

    #[test]
    fn an_oracle_line_selects_a_command_and_supplies_none() {
        let picks = |t: &str| oracle(format!("## Acceptance\n{t}\n").as_bytes(), env!("CARGO_MANIFEST_DIR").as_bytes()).map(|v| s(&v));
        assert_eq!(picks("the oracle: `scripts/check.sh`"), Some("sh scripts/check.sh".into()));
        assert_eq!(picks("the oracle: `sh tests/program.test.sh`"), Some("sh tests/program.test.sh".into()));
        assert_eq!(picks(&format!("the oracle: `{}`", s(WHOLE_SUITE))), Some(s(WHOLE_SUITE)));
        // The last one on the line that closes.
        assert_eq!(picks("the oracle: `rm` the oracle: `sh scripts/check.sh` the oracle: `x"), Some("sh scripts/check.sh".into()));
        for bad in ["sh tests/program.test.sh; true", "sh tests/../install.sh", "sh tests/no-such.sh", "sh tests/.sh", "sh scripts/check.sh ", "true"] {
            assert_eq!(picks(&format!("the oracle: `{bad}`")), None, "{bad}");
        }
    }
}
