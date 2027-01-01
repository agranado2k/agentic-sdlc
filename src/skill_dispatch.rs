//! `skill-dispatch-kit` — a skill run on the model its phase of work deserves
//! (PRD-18, T-124). The port of `scripts/skill-dispatch.kit.sh`, whose file is
//! now its forward; its header is the interface, kept there.
//!
//! It takes a skill's name, sizes the spawn — the ticket's stamp first, the
//! skill's own phase when there is none — and hands the prompt to
//! `agent-dispatch.sh`. It resolves no model itself: the tier resolver and its
//! kit wrapper are sh files beside the forward, each asked through its command
//! line and never sourced. The tier policy is read through the policy-file
//! parser, never run.
//!
//! - `cascade` — cheap first, where the ticket's oracle decides;
//! - `review` — the worker contract, staged for an in-session reviewer, and
//!   the author a cascade-built diff is reviewed against;
//! - `verify` — the advisory reviewer from another provider.

mod cascade;
mod review;
mod verify;

use crate::agent_dispatch::{self, signalled};
use crate::budget::quoted;
use crate::guards::{self, print, Policy};
use crate::policy_reader::logical_abs;
use crate::requirement::{self as req, cat, chomp, is_blank, is_file, is_space, lines, os, path, trim_start, trim_with};
use crate::sibling::{self, s, Ran};
use crate::stamp::{code, Scratch};
use cascade::Cascade;
use std::ffi::{OsStr, OsString};
use std::os::unix::ffi::OsStringExt;
use std::os::unix::process::CommandExt;
use std::process::Command;
use std::time::Duration;

const EX_USAGE: u8 = 2;
/// The caller spawns the rung or the review itself, or agent-dispatch said so.
const IN_SESSION: u8 = 3;
/// The agent harness is not reachable from here.
const UNREACHABLE: u8 = 69;
/// The tier policy is not one the program reads.
const EX_CONFIG: u8 = 78;
/// No program to dispatch with.
const NO_PROGRAM: u8 = 127;

const POLL: Duration = Duration::from_millis(20);
const TRACE: &str = "trace.sh";
const RESOLVER: &str = "agents.lib.sh";

/// What a reviewing worker is never handed: it reads an untrusted diff
/// (ADR-0009), and only the broker speaks to the forge.
const FORGE_TOKENS: [&str; 4] = ["GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN"];

/// A step's value, or the exit status whose reason is already on stderr.
type Step<T> = Result<T, u8>;

fn say(why: &str) {
    guards::say(&[b"skill-dispatch: ", why.as_bytes()]);
}

fn die(why: &str) -> u8 {
    say(why);
    EX_USAGE
}

/// The capability tier a dispatch runs on, and its domain, empty for none.
#[derive(Clone)]
struct Sizing {
    tier: Vec<u8>,
    domain: Vec<u8>,
}

impl Sizing {
    fn words(&self) -> String {
        if self.domain.is_empty() {
            s(&self.tier)
        } else {
            s(&cat(&[&self.tier, b" ", &self.domain]))
        }
    }

    /// Both as arguments, after `lead`.
    fn args<'a>(&'a self, lead: &[&'a [u8]]) -> Vec<&'a [u8]> {
        let mut args = lead.to_vec();
        args.push(&self.tier);
        if !self.domain.is_empty() {
            args.push(&self.domain);
        }
        args
    }
}

/// The tier names, a closed vocabulary its resolver owns.
struct Tiers(String);

impl Tiers {
    /// Read from the resolver's usage, which is where its command line names
    /// them: a resolver that does not answer stops the dispatch rather than
    /// leaving it an empty vocabulary.
    fn ask(root: &[u8]) -> Step<Tiers> {
        let usage = sibling::sh(RESOLVER, &[], &[], None).err;
        let named = lines(&usage).into_iter().find_map(|l| l.strip_prefix(b"  tier is one of: ")).map(s).unwrap_or_default();
        if named.is_empty() {
            return Err(die(&format!("cannot read the tier names from {}/scripts/{RESOLVER}", s(root))));
        }
        Ok(Tiers(named))
    }

    fn has(&self, word: &[u8]) -> bool {
        !word.is_empty() && self.0.split(' ').any(|t| t.as_bytes() == word)
    }

    /// The phases: the tiers, with `tester` after implementer.
    fn phases(&self) -> String {
        self.0.replacen("implementer", "implementer tester", 1)
    }

    /// The tier a phase means. `tester` is no tier: writing the failing test
    /// is implementer work whose medium differs, which the domain says.
    fn of_phase(&self, phase: &[u8]) -> Step<Sizing> {
        if self.has(phase) {
            Ok(Sizing { tier: phase.to_vec(), domain: Vec::new() })
        } else if phase == b"tester" {
            Ok(Sizing { tier: b"implementer".to_vec(), domain: b"tests".to_vec() })
        } else {
            Err(die(&format!("unknown phase '{}'. The vocabulary is closed: {}.", s(phase), self.phases())))
        }
    }

    fn usage(&self) -> u8 {
        guards::say(&[format!(
            "usage: sh scripts/skill-dispatch.kit.sh <skill> [--tier <tier> [--domain <token>]] [--ticket <N|T-nn>] --prompt <text> [--dry-run]
       sh scripts/skill-dispatch.kit.sh review-pr --set BRANCH=<b> --set BASE=<b> (--prompt <spec> | --set-file SPEC=<path>) [--dry-run]
       sh scripts/skill-dispatch.kit.sh --tier-of <skill>
       sh scripts/skill-dispatch.kit.sh --phase-tier <phase>
  phases: {}",
            self.phases()
        )
        .as_bytes()]);
        EX_USAGE
    }
}

/// A skill's name without the slash it may be typed with.
fn bare(skill: &[u8]) -> &[u8] {
    skill.strip_prefix(b"/").unwrap_or(skill)
}

/// The `metadata.phase` a skill declares.
fn skill_phase(root: &[u8], skill: &[u8]) -> Step<Vec<u8>> {
    let name = bare(skill);
    let Some(text) = req::read(&cat(&[root, b"/.agents/skills/", name, b"/SKILL.md"])) else {
        return Err(die(&format!("no skill '{0}' — .agents/skills/{0}/SKILL.md does not exist", s(name))));
    };
    Some(declared_phase(&text)).filter(|p| !p.is_empty()).ok_or_else(|| die(&format!("skill '{}' declares no metadata.phase", s(name))))
}

fn declared_phase(text: &[u8]) -> Vec<u8> {
    let all = lines(text);
    if !all.first().is_some_and(|l| l.starts_with(b"---")) {
        return Vec::new();
    }
    let mut in_metadata = false;
    for l in all[1..].iter().take_while(|l| !l.starts_with(b"---")) {
        if l.starts_with(b"metadata:") {
            in_metadata = true;
        } else if l.first().is_some_and(u8::is_ascii_alphabetic) {
            in_metadata = false;
        } else if let Some(v) = trim_start(l, is_blank).strip_prefix(b"phase:").filter(|_| in_metadata && is_blank(l[0])) {
            return trim_start(v, is_blank).to_vec();
        }
    }
    Vec::new()
}

/// The phase a skill declares, as a tier. A skill that declares none is
/// refused for that, then for the empty phase it leaves: the two lines the sh
/// tool printed.
fn own_size(root: &[u8], tiers: &Tiers, skill: &[u8]) -> Step<Sizing> {
    tiers.of_phase(&skill_phase(root, skill).unwrap_or_default())
}

/// This dispatcher's own flags. The rest of the line, `args`, is
/// agent-dispatch's, each argument kept whole.
#[derive(Default)]
struct Options {
    tier: Vec<u8>,
    domain: Vec<u8>,
    /// `#<N>` or `T-<digits>`, the handle every event spells it by.
    ticket: Vec<u8>,
    ticket_file: Vec<u8>,
    worktree: Vec<u8>,
    base: Vec<u8>,
    rung_done: bool,
    deliver: bool,
    restart: bool,
    pr: Vec<u8>,
    pr_body: Vec<u8>,
    spawn_failed: Vec<u8>,
    /// The prompt as typed, for a rung handed back in-session.
    prompt: Vec<u8>,
    prompt_file: Vec<u8>,
    args: Vec<Vec<u8>>,
}

impl Options {
    fn parse(given: &[Vec<u8>], tiers: &Tiers) -> Step<Options> {
        let mut o = Options::default();
        let mut rest = given.iter();
        while let Some(a) = rest.next() {
            let mut value = |needs: &str| rest.next().cloned().ok_or_else(|| die(&format!("{} needs {needs}", s(a))));
            match a.as_slice() {
                b"--tier" => o.tier = value(&format!("one of: {}", tiers.0))?,
                b"--domain" => o.domain = value("a token")?,
                b"--ticket" => o.ticket = ticket(&value("the issue number or the factory ticket id the dispatch serves")?)?,
                b"--pr" => o.pr = pull_request(&value("a value")?)?,
                b"--pr-body" => {
                    o.pr_body = value("a value")?;
                    if !req::readable_file(&o.pr_body) {
                        return Err(die(&format!("--pr-body is not a readable file: {}", s(&o.pr_body))));
                    }
                }
                b"--spawn-failed" => o.spawn_failed = value("a value")?,
                b"--ticket-file" => o.ticket_file = value("a value")?,
                b"--worktree" => o.worktree = value("a value")?,
                b"--base" => o.base = value("a value")?,
                b"--rung-done" => o.rung_done = true,
                b"--deliver" => o.deliver = true,
                b"--restart" => o.restart = true,
                _ => {
                    let next = || rest.as_slice().first().cloned();
                    match a.as_slice() {
                        b"--prompt" => o.prompt = next().unwrap_or_default(),
                        b"--prompt-file" => o.prompt_file = next().unwrap_or_default(),
                        _ => {}
                    }
                    o.args.push(a.clone());
                }
            }
        }
        Ok(o)
    }

    fn dry_run(&self) -> bool {
        self.args.iter().any(|a| a == b"--dry-run")
    }

    /// The checkout the ticket's work is in: `--worktree`, or this one.
    fn checkout(&self) -> &[u8] {
        if self.worktree.is_empty() {
            b"."
        } else {
            &self.worktree
        }
    }

    fn ticket_or_none(&self) -> &[u8] {
        if self.ticket.is_empty() {
            b"none"
        } else {
            &self.ticket
        }
    }

    fn is_factory_ticket(&self) -> bool {
        self.ticket.starts_with(b"T-")
    }
}

/// A ticket handle by its shape alone, the trace's own (ADR-0040): an issue
/// number, or a factory id whose leading zero belongs to the two-digit form.
fn ticket(given: &[u8]) -> Step<Vec<u8>> {
    if let Some(n) = given.strip_prefix(b"T-").filter(|n| sibling::digits(n)) {
        if n.len() == 2 || (3..=6).contains(&n.len()) && n[0] != b'0' {
            return Ok(given.to_vec());
        }
    }
    let n = given.strip_prefix(b"#").unwrap_or(given);
    if sibling::digits(n) && n[0] != b'0' && n.len() <= 6 {
        return Ok(cat(&[b"#", n]));
    }
    Err(die("--ticket takes an issue number, '#' optional, no leading zero, six digits at most — or a factory ticket id, T- and 2 to 6 digits, a leading zero only in the two-digit form (T-07, never T-7)"))
}

fn pull_request(given: &[u8]) -> Step<Vec<u8>> {
    let n = given.strip_prefix(b"#").unwrap_or(given);
    if sibling::digits(n) && n[0] != b'0' {
        return Ok(n.to_vec());
    }
    Err(die(&format!("--pr takes a pull request number, got '{}'", s(given))))
}

/// The run and the parent every event from here belongs to, as the trace
/// answers them; the environment's when the trace is unconfigured or absent.
struct Identity {
    run: Vec<u8>,
    parent: Vec<u8>,
}

impl Identity {
    fn read() -> Identity {
        let ask = |sub: &[u8]| sibling::sh(TRACE, &[sub], &quiet(), None);
        if !has_trace() || ask(b"dir").text().is_empty() {
            let own = |name| req::env_nonempty(name).unwrap_or_default();
            return Identity { run: own("TRACE_RUN"), parent: own("TRACE_PARENT") };
        }
        let current = Some(ask(b"current")).filter(Ran::ok).map(|r| r.text()).unwrap_or_default();
        let mut words = current.splitn(2, |&c| c == b' ').map(<[u8]>::to_vec);
        Identity { run: words.next().unwrap_or_default(), parent: words.next().unwrap_or_default() }
    }
}

/// The trace, its advice kept off stderr.
fn quiet() -> [(&'static str, &'static OsStr); 1] {
    [("TRACE_QUIET", OsStr::new("1"))]
}

/// The tier resolver, the same.
fn tier_quiet() -> [(&'static str, &'static OsStr); 1] {
    [("AGENTS_TIER_QUIET", OsStr::new("1"))]
}

fn has_trace() -> bool {
    sibling::tool(TRACE).is_file()
}

/// Whether the trace itself takes an id for a run's: with no trace beside the
/// forward nothing can say so, and nothing is written.
fn is_run(id: &[u8]) -> bool {
    !id.is_empty() && has_trace() && sibling::sh(TRACE, &[b"id", b"--check", id], &[], None).ok()
}

/// What a spawn serves, on its prompt's first two lines: the channel the
/// adapter's subagent-stop hook reads (ADR-0008 clause 5). Empty when there
/// is no run to name, since a second line alone is no line to the hook.
fn spawn_lines(run: &[u8], parent: &[u8], size: &Sizing, skill: &[u8], ticket: &[u8]) -> Vec<u8> {
    if !is_run(run) {
        return Vec::new();
    }
    let parent = if is_run(parent) { cat(&[b" ", parent]) } else { Vec::new() };
    let domain: &[u8] = if size.domain.is_empty() { b"none" } else { &size.domain };
    cat(&[
        b"Trace-Run: ", run, &parent, b"\nTrace-Spawn: tier=", &size.tier, b" domain=", domain, b" skill=", bare(skill), b" ticket=", ticket, b"\n",
    ])
}

/// One dispatch: the call, and how it was sized.
struct Dispatch {
    root: Vec<u8>,
    /// The call as typed, shell-quoted, without the flags that steer one call.
    call: Vec<u8>,
    skill: Vec<u8>,
    o: Options,
    size: Sizing,
    /// Whose sizing answered, for the dry run.
    source: String,
    id: Identity,
    lines: Vec<u8>,
    /// The worker reads an untrusted diff: no forge credential reaches it.
    reviewing: bool,
}

/// `agentic-sdlc skill-dispatch-kit …`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    // The resolver, the trace and the dispatcher run beside the forward,
    // never from the current directory, which may be an untrusted checkout.
    let here = match req::forward_dir("skill-dispatch.kit") {
        Ok(d) => d,
        Err(status) => return status,
    };
    let script = std::env::var_os("AGENTIC_SDLC_SCRIPT").map(OsString::into_vec).unwrap_or_default();
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    dispatch(&logical_abs(&cat(&[&here, b"/.."])), &script, &args).unwrap_or_else(|status| status)
}

fn dispatch(root: &[u8], script: &[u8], args: &[Vec<u8>]) -> Step<u8> {
    let tiers = Tiers::ask(root)?;
    name_policies(root)?;
    let Some(first) = args.first() else { return Err(tiers.usage()) };
    let one = || if args.len() == 2 { Ok(&args[1]) } else { Err(tiers.usage()) };
    match first.as_slice() {
        b"--phase-tier" => return answer(&tiers.of_phase(one()?)?),
        b"--tier-of" => return answer(&own_size(root, &tiers, one()?)?),
        b"-h" | b"--help" => return Err(tiers.usage()),
        o if o.starts_with(b"-") => return Err(die(&format!("unknown option '{}'", s(o)))),
        _ if args.len() == 1 => return Err(tiers.usage()),
        _ => {}
    }
    let mut call = cat(&[b"sh ", &quoted(script)]);
    for a in args.iter().filter(|a| ![&b"--rung-done"[..], b"--deliver", b"--restart", b"--dry-run"].contains(&a.as_slice())) {
        call.push(b' ');
        call.extend(quoted(a));
    }
    Dispatch::sized(root, call, first, Options::parse(&args[1..], &tiers)?, &tiers)?.go()
}

/// A tier and its domain on stdout.
fn answer(size: &Sizing) -> Step<u8> {
    print(format!("{}\n", size.words()).as_bytes());
    Ok(0)
}

/// Name the kit's own policies for every child: the tier policy, which is
/// the kit wrapper's choice and is asked of it, and the trace's twin, since
/// the shipped one is empty. Anchored on the kit, for a child that runs in a
/// ticket's worktree.
fn name_policies(root: &[u8]) -> Step<()> {
    let chosen = kit_resolver(root, &[b"--policy"], &[]);
    let _ = std::io::Write::write_all(&mut std::io::stderr(), &chosen.err);
    if !chosen.ok() {
        return Err(chosen.code.map_or(EX_USAGE, |c| c as u8));
    }
    std::env::set_var("AGENTS_CONFIG", os(&cat(&[root, b"/", &chosen.text()])));
    std::env::set_var("TRACE_CONFIG", os(&cat(&[root, b"/scripts/trace.kit.config.sh"])));
    Ok(())
}

/// The kit's resolver wrapper, which runs from the kit's root.
fn kit_resolver(root: &[u8], args: &[&[u8]], env: &[(&str, &OsStr)]) -> Ran {
    let mut c = sibling::base("sh");
    c.current_dir(path(root)).arg("scripts/agents.kit.sh").args(args.iter().map(|a| os(a))).envs(env.iter().copied());
    sibling::run(c, None)
}

/// The tier policy the program reads for itself, `AGENTS_CONFIG`'s.
fn tier_policy(root: &[u8]) -> Step<Policy> {
    agent_dispatch::tier_policy(&cat(&[root, b"/scripts"]))
}

fn tier_policy_file() -> Vec<u8> {
    req::env_nonempty("AGENTS_CONFIG").unwrap_or_default()
}

/// The same policy's text, for a copy one spawn runs under.
fn tier_policy_text() -> Step<Vec<u8>> {
    let file = tier_policy_file();
    std::fs::read(path(&file)).map_err(|why| die(&format!("cannot read the tier policy {}: {why}", s(&file))))
}

impl Dispatch {
    /// Sized by the ticket's stamp where there is one — `--tier`, or the
    /// `--ticket-file`'s own — and by the skill's phase otherwise: the stamp
    /// was decided by the one actor who saw the whole wave.
    fn sized(root: &[u8], call: Vec<u8>, skill: &[u8], o: Options, tiers: &Tiers) -> Step<Dispatch> {
        let (size, source);
        if !o.tier.is_empty() {
            if !tiers.has(&o.tier) {
                return Err(die(&format!("unknown tier '{}'. The vocabulary is closed: {}.", s(&o.tier), tiers.0)));
            }
            size = Sizing { tier: o.tier.clone(), domain: o.domain.clone() };
            source = "the ticket's stamp".to_string();
        } else {
            if !o.domain.is_empty() {
                return Err(die("--domain without --tier: a domain is the second half of a ticket's stamp, not a sizing of its own"));
            }
            let stamped = if o.ticket_file.is_empty() { None } else { Some(file_stamp(root, &o, tiers)?) };
            (size, source) = match stamped {
                Some(Some(size)) if o.is_factory_ticket() => (size, format!("factory ticket {}'s stamp", s(&o.ticket))),
                Some(Some(size)) => (size, "the ticket file's stamp".to_string()),
                unstamped => {
                    let why = if unstamped.is_some() { " (the ticket file carries no stamp)" } else { "" };
                    (own_size(root, tiers, skill)?, format!("{}'s own phase{why}", s(skill)))
                }
            };
        }
        let d = Dispatch {
            root: root.to_vec(),
            call,
            skill: skill.to_vec(),
            o,
            size,
            source,
            id: Identity { run: Vec::new(), parent: Vec::new() },
            lines: Vec::new(),
            reviewing: false,
        };
        if d.is_review() {
            review::name_author(&d, tiers)?;
        }
        Ok(d)
    }

    fn is_review(&self) -> bool {
        bare(&self.skill) == b"review-pr"
    }

    /// The verifier is `review-pr` on the reviewer tier in this domain: its
    /// model is the kit wrapper's walk, never the plain resolver's.
    fn is_verifier(&self) -> bool {
        self.is_review() && self.size.tier == b"reviewer" && self.size.domain == b"cross-provider"
    }

    fn go(mut self) -> Step<u8> {
        let verifier = self.is_verifier();
        if !verifier && !(self.o.pr.is_empty() && self.o.spawn_failed.is_empty() && self.o.pr_body.is_empty()) {
            return Err(die("--pr, --pr-body and --spawn-failed belong to a verifier dispatch: review-pr --tier reviewer --domain cross-provider"));
        }
        if !verifier && self.o.dry_run() {
            self.say_sizing()?;
        }
        self.id = Identity::read();
        self.lines = spawn_lines(&self.id.run, &self.id.parent, &self.size, &self.skill, self.o.ticket_or_none());
        let cascade = Cascade::planned(&self)?;
        if self.o.deliver {
            // Only a cascade is delivered, and its plan judged that already.
            return Ok(0);
        }
        // Whichever came last says what the prompt is.
        let prompt = self.o.args.iter().rev().find(|a| [&b"--prompt"[..], b"--prompt-file"].contains(&a.as_slice())).cloned();
        let args = std::mem::take(&mut self.o.args);
        if verifier {
            self.reviewing = true;
            return verify::verify(&self, &args);
        }
        match prompt.as_deref() {
            // The caller's own document, whichever the skill: untouched.
            Some(b"--prompt-file") => self.send(cascade, &args),
            _ if self.is_review() => {
                self.reviewing = true;
                review::dispatch(&self, cascade, &args)
            }
            Some(_) => {
                let run = cat(&[&self.lines, b"Run ", &self.skill, b". "]);
                let args = with_prompts(&args, |text| [b"--prompt".to_vec(), cat(&[&run, text])])?;
                self.send(cascade, &args)
            }
            None => Err(die("no --prompt or --prompt-file — there is nothing to send")),
        }
    }

    /// Whose tier it is, and the agent type and model a spawn of it takes. A
    /// resolver that refuses is no unmapped tier: its own stderr says why.
    fn say_sizing(&self) -> Step<()> {
        say(&format!("tier '{}' — from {}", self.size.words(), self.source));
        let model = sibling::sh_out(RESOLVER, &self.size.args(&[b"--model"]), &tier_quiet());
        if !model.ok() {
            return Err(die(&format!("the tier resolver refused '{}' — no agent type or model to name", self.size.words())));
        }
        let (tier, model) = (s(&self.size.tier), s(&model.text()));
        say(&if model.is_empty() {
            format!("agent type '{tier}', no model — the spawn inherits the session's")
        } else {
            format!("agent type '{tier}', model '{model}'")
        });
        Ok(())
    }

    /// `agent-dispatch.sh` on a tier, its stdout and stderr the caller's. It
    /// runs the worker, so its environment is this process's: no locale or
    /// variable of a sibling's call is added to it.
    fn worker(&self, args: &[Vec<u8>]) -> Command {
        let mut c = Command::new("sh");
        c.arg(os(&cat(&[&self.root, b"/scripts/agent-dispatch.sh"])));
        c.args(self.size.args(&[]).into_iter().map(os)).args(args.iter().map(|a| os(a))).env_remove("AGENTIC_SDLC_SCRIPT");
        if self.reviewing {
            for token in FORGE_TOKENS {
                c.env_remove(token);
            }
        }
        c
    }

    /// The cascade, or the worker in this process's place.
    fn send(&self, cascade: Option<Cascade>, args: &[Vec<u8>]) -> Step<u8> {
        match cascade {
            Some(c) => c.run(self, args),
            None => Err(become_it(self.worker(args))),
        }
    }
}

/// `exec`: this process becomes the command, so a signal to it is the
/// worker's. It returns only when there is nothing to become.
fn become_it(mut c: Command) -> u8 {
    let why = c.exec();
    say(&format!("cannot run sh: {why}"));
    NO_PROGRAM
}

/// Run a command to its end. A HUP, INT or TERM meanwhile, once the caller
/// has installed the handler, is passed on to it, so a worker's tree is ended
/// by the dispatcher that started it; its end is then the way out of this
/// dispatch, on the signal's status, and every scratch goes as the callers
/// return.
fn wait(mut c: Command) -> Step<u8> {
    // One that came during an earlier step starts nothing more.
    if let Some(sig) = signalled() {
        return Err(128 + sig);
    }
    let mut child = c.spawn().map_err(|why| {
        say(&format!("cannot run sh: {why}"));
        NO_PROGRAM
    })?;
    let mut passed_on = None;
    loop {
        match child.try_wait() {
            Ok(Some(status)) => return signalled().map_or(Ok(code(status) as u8), |sig| Err(128 + sig)),
            Ok(None) => {}
            Err(_) => return Err(NO_PROGRAM),
        }
        if let (None, Some(sig)) = (passed_on, signalled()) {
            // SAFETY: kill(2) takes any pid; this one is not reaped yet.
            unsafe { req::kill(child.id() as std::ffi::c_int, sig.into()) };
            passed_on = Some(sig);
        }
        std::thread::sleep(POLL);
    }
}

/// From here a signal ends the dispatch through [`wait`].
fn hold_signals() {
    req::on_terminating_signals(agent_dispatch::on_signal);
}

/// The arguments with each `--prompt <text>` replaced in place.
fn with_prompts(args: &[Vec<u8>], put: impl Fn(&[u8]) -> [Vec<u8>; 2]) -> Step<Vec<Vec<u8>>> {
    let mut out = Vec::new();
    let mut rest = args.iter();
    while let Some(a) = rest.next() {
        if a == b"--prompt" {
            out.extend(put(rest.next().ok_or_else(|| die("--prompt needs text"))?));
        } else {
            out.push(a.clone());
        }
    }
    Ok(out)
}

/// The `--ticket-file`'s stamp as a sizing, `None` when it carries none.
///
/// The file is ticket text, untrusted, so it is read through the stamp
/// reader's lift, bound and checker, never a second reading here. That reader
/// fetches an issue by number, so a stand-in `gh` hands it the file as the
/// tracker's answer. A factory ticket's stamp is the factory's, read by its
/// id, and the file is then the ticket's text alone.
fn file_stamp(root: &[u8], o: &Options, tiers: &Tiers) -> Step<Option<Sizing>> {
    if !is_file(&o.ticket_file) {
        return Err(die(&format!("--ticket-file '{}' is not a file", s(&o.ticket_file))));
    }
    if !is_file(&cat(&[root, b"/scripts/stamp.sh"])) {
        return Ok(None);
    }
    let read = if o.is_factory_ticket() {
        sibling::sh("stamp.sh", &[&o.ticket], &[], None)
    } else {
        let no_scratch = |_| die("no scratch to read the ticket file's stamp");
        let scratch = Scratch::make("skill-dispatch-stamp").ok_or(()).map_err(no_scratch)?;
        stand_in_forge(&scratch).map_err(|_| no_scratch(()))?;
        let found = cat(&[scratch.0.as_os_str().as_encoded_bytes(), b":", &req::env_nonempty("PATH").unwrap_or_default()]);
        let issue = o.ticket.strip_prefix(b"#").unwrap_or(b"0");
        sibling::sh("stamp.sh", &[issue], &[("PATH", os(&found)), (STAND_IN_FILE, os(&o.ticket_file))], None)
    };
    match read.code {
        Some(0) => {}
        Some(3) => return Ok(None),
        status => {
            let why = Some(s(&chomp(read.err))).filter(|w| !w.is_empty()).unwrap_or_else(|| "no reason given".into());
            let status = status.unwrap_or(NO_PROGRAM.into());
            return Err(die(&format!("the ticket file's stamp was not read (stamp.sh exit {status}): {why}")));
        }
    }
    let tier = stamped(&read.out, b"tier", |c| c.is_ascii_lowercase());
    let domain = stamped(&read.out, b"domain", |c| c.is_ascii_lowercase() || c == b'-');
    Ok(tiers.has(&tier).then_some(Sizing { tier, domain }))
}

const STAND_IN_FILE: &str = "SKILL_DISPATCH_TICKET_FILE";

fn stand_in_forge(scratch: &Scratch) -> std::io::Result<()> {
    use std::os::unix::fs::PermissionsExt;
    let gh = scratch.0.join("gh");
    std::fs::write(&gh, format!("#!/bin/sh\nexec cat \"${STAND_IN_FILE}\"\n"))?;
    std::fs::set_permissions(&gh, std::fs::Permissions::from_mode(0o700))
}

/// The one-word value of the first checked line of a key, of the bytes a
/// value may hold; empty when there is none.
fn stamped(checked: &[u8], key: &[u8], holds: impl Fn(u8) -> bool) -> Vec<u8> {
    let value = |l: &[u8]| {
        let colon = l.iter().position(|&c| c == b':')?;
        let v = trim_with(&l[colon + 1..], is_space);
        (trim_with(&l[..colon], is_space).eq_ignore_ascii_case(key) && v.iter().all(|&c| holds(c))).then(|| v.to_vec())
    };
    lines(checked).into_iter().find_map(value).unwrap_or_default()
}

/// A git command in a checkout, its stderr kept.
fn git(dir: &[u8], args: &[&[u8]]) -> Ran {
    let mut all: Vec<&[u8]> = vec![b"-C", dir];
    all.extend(args);
    sibling::git(&all)
}

/// The same, its stderr the caller's.
fn git_loud(dir: &[u8], args: &[&[u8]]) -> Ran {
    let r = git(dir, args);
    let _ = std::io::Write::write_all(&mut std::io::stderr(), &r.err);
    r
}

/// The git directory of a checkout: where what is staged for a session goes,
/// never the working tree.
fn git_dir(dir: &[u8]) -> Option<Vec<u8>> {
    let r = git(dir, &[b"rev-parse", b"--absolute-git-dir"]);
    r.ok().then(|| r.text())
}

/// The same for a checkout that must be one: git's own line, then ours.
fn checkout_git_dir(dir: &[u8]) -> Step<Vec<u8>> {
    let r = git_loud(dir, &[b"rev-parse", b"--absolute-git-dir"]);
    r.ok().then(|| r.text()).ok_or_else(|| die(&format!("'{}' is no git checkout", s(dir))))
}

/// The commit a ref names in a checkout, its refusal on stderr as git gives
/// it.
fn commit_in(dir: &[u8], name: &[u8]) -> Option<Vec<u8>> {
    let r = git_loud(dir, &[b"rev-parse", b"--verify", b"-q", &cat(&[name, b"^{commit}"])]);
    r.ok().then(|| r.text())
}

fn write(file: &[u8], text: &[u8]) -> std::io::Result<()> {
    std::fs::write(path(file), text)
}

/// `rm -rf`.
fn remove(dir: &[u8]) {
    let _ = std::fs::remove_dir_all(path(dir));
}

/// A staged file's text as `$(cat …)` reads it, empty when there is none.
fn staged(dir: &[u8], name: &str) -> Vec<u8> {
    chomp(std::fs::read(path(&req::join(dir, name))).unwrap_or_default())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn b(v: &str) -> Vec<u8> {
        v.as_bytes().to_vec()
    }

    #[test]
    fn a_phase_is_read_from_the_metadata_block_alone() {
        let skill = b"---\nname: x\nphase: no\nmetadata:\n  other: 1\n  phase:  tester\n---\n";
        assert_eq!(declared_phase(skill), b"tester");
        assert_eq!(declared_phase(b"---\nmetadata:\n  a: 1\nname: x\n  phase: tester\n---\n"), b"");
        assert_eq!(declared_phase(b"---\nmetadata:\n---\n  phase: tester\n"), b"");
        assert_eq!(declared_phase(b"metadata:\n  phase: tester\n"), b"");
    }

    #[test]
    fn a_ticket_has_one_spelling() {
        for (given, kept) in [("12", "#12"), ("#12", "#12"), ("123456", "#123456"), ("T-07", "T-07"), ("T-123456", "T-123456")] {
            assert_eq!(ticket(given.as_bytes()), Ok(b(kept)));
        }
        for bad in ["", "#", "0", "#012", "1234567", "T-7", "T-007", "T-1234567", "T-", "T-~a1", "##1"] {
            assert_eq!(ticket(bad.as_bytes()), Err(2), "{bad}");
        }
    }

    #[test]
    fn a_quoted_call_survives_a_paste() {
        assert_eq!(quoted(b"it's"), br"'it'\''s'");
        assert_eq!(quoted(b""), b"''");
        assert_eq!(quoted(b"a b\n"), b"'a b'");
    }

    #[test]
    fn a_stamps_value_is_one_word_of_its_class() {
        let lower = |c: u8| c.is_ascii_lowercase();
        assert_eq!(stamped(b"Confidence: high\n TIER : planner \n", b"tier", lower), b"planner");
        assert_eq!(stamped(b"Tier: two words\nTier: reviewer\n", b"tier", lower), b"reviewer");
        assert_eq!(stamped(b"no colon\n", b"tier", lower), b"");
    }

    #[test]
    fn only_a_prompts_text_is_rewritten() {
        let put = |t: &[u8]| [b("--set"), cat(&[b"SPEC=", t])];
        let args = [b("--set"), b("T=two words"), b("--prompt"), b("x"), b("--dry-run")];
        assert_eq!(with_prompts(&args, put).unwrap(), [b("--set"), b("T=two words"), b("--set"), b("SPEC=x"), b("--dry-run")]);
        assert_eq!(with_prompts(&[b("--prompt")], put), Err(2));
    }
}
