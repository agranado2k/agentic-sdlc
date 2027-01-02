//! The verifier (#941, #943; ADR-0044): an advisory reviewer from another
//! provider than the diff's author — or, on the walk's second rung, another
//! family — run on the head the kit's own review saw. The kit wrapper's walk
//! names its model, the author being `AGENT_SESSION_MODEL`.
//!
//! It works from files under `<git dir>/skill-verify`: the contract (its role,
//! then the review worker's), the head's diff, the ticket body, the check
//! table's passing rows with the text and the test each names, the findings
//! the kit's review raised at the head, and the walk's answer. The broker is
//! handed that directory and holds the report to it.
//!
//! No verifier is a fact, never a skip: one `verify.verdict
//! outcome=unavailable` is recorded, nothing stays staged, and the exit is 6.

use super::{
    die, git, has_trace, hold_signals, kit_resolver, remove, review, say, signalled, staged, tier_policy, tier_policy_text, wait, write, Dispatch, Step,
    EX_CONFIG, EX_USAGE, IN_SESSION, TRACE,
};
use crate::acceptance;
use crate::budget::policy_value;
use crate::check_table;
use crate::guards::print;
use crate::requirement::{self as req, cat, chomp, env_nonempty, is_file, join, lines, os, path, plain_line, spec_line};
use crate::sibling::{self, committed_in, digits, envelope, field, find, is_iso, s};
use crate::stamp::Scratch;
use crate::worker_prompt::past_header;
use std::ffi::OsStr;
use std::fs::File;
use std::io::Write;

/// No verifier ran, recorded: nothing for the broker.
const UNAVAILABLE: u8 = 6;

const STATE: &str = "skill-verify";
/// The model a failed spawn was re-resolved past: one re-resolve, no more.
const RETRIED: &str = "retried";

/// The role, read before the review worker's contract. It adds only the role,
/// one contract per task kind and never one per provider, so comparing two
/// vendors measures the models. It lives here because `.agents/prompts/` ships
/// to every consumer and the verifier is the kit's alone; the review replay
/// stages the same file.
const ROLE: &str = include_str!("verifier-role.txt");

/// The walk's answer.
struct Answer {
    rung: Vec<u8>,
    model: Vec<u8>,
    /// Empty for the session's own agent harness.
    harness: Vec<u8>,
    provider: Vec<u8>,
}

impl Answer {
    /// What a policy line maps.
    fn value(&self) -> Vec<u8> {
        if self.harness.is_empty() {
            self.model.clone()
        } else {
            cat(&[&self.harness, b":", &self.model])
        }
    }
}

struct Verifier<'a> {
    d: &'a Dispatch,
    /// Where its files are, or were, staged.
    state: Vec<u8>,
    unreachable: Vec<u8>,
    /// The model already re-resolved past, empty before the first failure.
    retried: Vec<u8>,
}

pub(super) fn verify(d: &Dispatch, args: &[Vec<u8>]) -> Step<u8> {
    if d.o.pr.is_empty() {
        return Err(die("a verifier dispatch needs --pr <N>: its verdict, unavailable included, is recorded on that pull request"));
    }
    let dir = super::checkout_git_dir(d.o.checkout())?;
    let Some(scratch) = Scratch::make(STATE) else { return Err(die("no scratch for the verifier")) };
    hold_signals();
    let v = Verifier {
        d,
        state: join(&dir, STATE),
        unreachable: env_nonempty("AGENT_UNREACHABLE_MODELS").unwrap_or_default(),
        retried: Vec::new(),
    };
    v.run(args, scratch.0.as_os_str().as_encoded_bytes())
}

impl Verifier<'_> {
    fn run(mut self, args: &[Vec<u8>], scratch: &[u8]) -> Step<u8> {
        let d = self.d;
        let failed = &d.o.spawn_failed;
        if !failed.is_empty() {
            if is_file(&join(&self.state, RETRIED)) {
                return Err(self.unavailable(&format!("the verifier's spawn failed on '{}' after one re-resolve past '{}'", s(failed), s(&staged(&self.state, RETRIED)))));
            }
            self.past(failed);
        }
        let answer = match self.resolve()? {
            Ok(a) => a,
            Err(why) => return Err(self.unavailable(if why.is_empty() { "the walk named no verifier" } else { &why })),
        };
        if args.iter().any(|a| a == b"--dry-run") {
            let on = if answer.harness.is_empty() { String::new() } else { format!(" on '{}'", s(&answer.harness)) };
            say(&format!("the verifier — rung '{}', model '{}'{on}, provider '{}'; dry run, nothing staged", s(&answer.rung), s(&answer.model), s(&answer.provider)));
            return Ok(0);
        }
        let sha = self.stage(args, scratch)?;
        self.record(&answer)?;
        self.spawn(answer, &sha, args, scratch)
    }

    /// Name a model the walk must skip, and remember it was the one retried.
    fn past(&mut self, model: &[u8]) {
        self.unreachable = cat(&[&self.unreachable, b" ", model]);
        self.retried = model.to_vec();
    }

    /// The walk past every model named unreachable; its own reason when it
    /// names none, or one the policy gives no provider.
    fn resolve(&self) -> Step<Result<Answer, String>> {
        let root = &self.d.root;
        let ask = |form: &[u8]| {
            let env = [("AGENT_UNREACHABLE_MODELS", os(&self.unreachable)), ("AGENTS_TIER_QUIET", OsStr::new("1"))];
            // The rung alone is asked aloud: its stderr is the reason.
            let env = if form == b"--rung" { &env[..1] } else { &env[..] };
            kit_resolver(root, &[form, b"reviewer", b"cross-provider"], env)
        };
        let walk = ask(b"--rung");
        // A policy the walk refuses is no walk: the dispatch ends there, and
        // no verifier is recorded as looked for.
        if walk.code == Some(i32::from(EX_CONFIG)) {
            let _ = std::io::stderr().write_all(&walk.err);
            return Err(EX_CONFIG);
        }
        let rung = if walk.ok() { walk.text() } else { Vec::new() };
        if rung.is_empty() {
            let why = lines(&walk.err).into_iter().find_map(|l| l.strip_prefix("!  agents: no verifier — ".as_bytes())).unwrap_or_default();
            return Ok(Err(s(why.strip_suffix(b".").unwrap_or(why))));
        }
        let (model, harness) = (ask(b"--model").text(), ask(b"--harness").text());
        let on = if harness.is_empty() { env_nonempty("AGENT_HARNESS_SELF").unwrap_or_else(|| b"claude-code".to_vec()) } else { harness.clone() };
        let provider = policy_value(&tier_policy(root)?, &format!("AGENT_KIT_PROVIDER_{}", s(&on).to_uppercase().replace('-', "_")));
        let answer = Answer { rung, model, harness, provider: Some(provider).filter(|p| is_provider(p)).unwrap_or_default() };
        if answer.model.is_empty() || answer.provider.is_empty() {
            let why = format!("the walk named '{}' on the {} rung, but no model or no provider token could be read for it", s(&answer.value()), s(&answer.rung));
            return Ok(Err(why));
        }
        Ok(Ok(answer))
    }

    /// No verifier ran. The record is the run's whole outcome (runtime/R208),
    /// so one the trace refused is said, never reported as made.
    fn unavailable(&self, why: &str) -> u8 {
        remove(&self.state);
        // A signal that ended the walk's child ended this dispatch too: no
        // verifier was looked for to its end, so none is recorded absent.
        if let Some(sig) = signalled() {
            return 128 + sig;
        }
        let pr = s(&self.d.o.pr);
        let event = ["emit", "kind=verify.verdict", &format!("subject=pr:#{pr}"), "outcome=unavailable", "data.via=dispatcher", &format!("reason={why}")];
        let recorded = sibling::sh(TRACE, &event.map(str::as_bytes), &[], None);
        let said = if recorded.ok() {
            "Recorded verify.verdict outcome=unavailable".to_string()
        } else {
            let refusal = Some(s(&chomp(recorded.err))).filter(|e| !e.is_empty()).unwrap_or_else(|| "the trace refused it".into());
            format!("verify.verdict outcome=unavailable was NOT recorded: {refusal}")
        };
        say(&format!("no verifier ran on PR #{pr} — {why}. {said}; nothing to post (ADR-0044)."));
        UNAVAILABLE
    }

    /// A caller error once the run is staged: nothing is left for a broker.
    fn refuse(&self, why: &str) -> u8 {
        remove(&self.state);
        die(why)
    }

    /// Stage everything the verifier reads, and answer the head it pins.
    fn stage(&mut self, args: &[Vec<u8>], scratch: &[u8]) -> Step<Vec<u8>> {
        let d = self.d;
        let Some(worker) = req::read(&cat(&[&d.root, b"/", review::CONTRACT.as_bytes()])) else {
            return Err(die(&format!("the verifier contract needs {}", review::CONTRACT)));
        };
        let at = s(&self.state);
        let plan = review::Plan { state: STATE, lead: "The dispatcher ran git for you, and you hold no network.", spec: true };
        let staged = review::stage(d, &plan, args)?;
        let sha = staged.sha.clone();

        // The kit's findings are judged, so its Axis-1 verdict comes first
        // (runtime/R218) — at the head as the landing reads it (ADR-0032): an
        // event stamped at or after the head's committer date.
        let head_at = committed_in(d.o.checkout(), &sha);
        if !is_iso(&head_at) {
            return Err(self.unavailable(&format!("the head {} carries no committer date to read the kit's Axis-1 review.verdict against", s(&sha))));
        }
        if !self.at_head("review.verdict", &head_at).iter().any(|l| is_standards(l)) {
            return Err(self.unavailable(&format!("the kit's own Axis-1 review.verdict is not yet recorded at the head {} — run /review-pr first", s(&sha))));
        }
        let findings = kit_findings(&self.at_head("finding.raise", &head_at));
        if write(&join(&self.state, "findings"), &findings).is_err() {
            return Err(self.refuse(&format!("cannot stage the kit review's findings under '{at}'")));
        }
        let textless = self.stage_pins(&sha, scratch)?;
        // The role, then the worker's contract past its editor header: one
        // prompt, filled in one pass.
        let files = format!("The pins file is {at}/pins, its spec lines and pinned tests under {at}/pin/ as <n>.spec and <n>.test, <n> its line number. The findings file is {at}/findings. An empty file means there is nothing of that kind to judge, and no line of that kind to write.\n\n{}The review worker's contract follows.\n\n", no_text(&textless));
        staged.render(d, &cat(&[ROLE.as_bytes(), files.as_bytes(), past_header(&worker).unwrap_or(&worker)]))?;
        Ok(sha)
    }

    fn at_head(&self, kind: &str, head_at: &[u8]) -> Vec<Vec<u8>> {
        let mut events = if has_trace() { sibling::pr_events(&s(&self.d.o.pr), kind).unwrap_or_default() } else { Vec::new() };
        events.retain(|l| field(envelope(l).0, "ts").is_some_and(|ts| ts >= head_at));
        events
    }

    /// Each `pass` row of the PR body's check table (runtime/R207), once the
    /// check-table reader has held the table to its grammar: a broken table,
    /// and none, stage no pin. Beside each, the requirement's text at the head
    /// and the pinned test as it stood at its commit. Answers the ids no text
    /// was found for.
    fn stage_pins(&self, sha: &[u8], scratch: &[u8]) -> Step<Vec<Vec<u8>>> {
        let (o, pr) = (&self.d.o, s(&self.d.o.pr));
        let dir = join(&self.state, "pin");
        let unstaged = |_| self.refuse(&format!("cannot stage the verifier's pins under '{}'", s(&dir)));
        std::fs::create_dir_all(path(&dir)).map_err(unstaged)?;
        write(&join(&self.state, "pins"), b"").map_err(unstaged)?;
        let body = if o.pr_body.is_empty() {
            let asked = sibling::gh(&[b"pr", b"view", &o.pr, b"--json", b"body", b"--jq", b".body"], None);
            if !asked.ok() {
                return Err(self.refuse(&format!("the forge did not return the body of PR #{pr}, so its check table cannot be read — pass it as --pr-body <file>")));
            }
            asked.out
        } else {
            req::read(&o.pr_body).ok_or_else(|| self.refuse(&format!("cannot read --pr-body '{}'", s(&o.pr_body))))?
        };
        if ![&b"/scripts/check-table.sh"[..], b"/scripts/requirement.lib.sh"].iter().all(|f| is_file(&cat(&[&self.d.root, f]))) {
            return Err(self.refuse("the verifier reads the check table through scripts/check-table.sh and scripts/requirement.lib.sh — restore them"));
        }
        let copy = join(scratch, "body");
        write(&copy, &body).map_err(unstaged)?;
        match sibling::sh("check-table.sh", &[&copy, &join(&self.state, "spec")], &[], None).code {
            Some(0 | 1) => {}
            Some(3) => return Ok(Vec::new()),
            status => {
                let status = status.unwrap_or(super::NO_PROGRAM.into());
                say(&format!("the check-table reader refused PR #{pr}'s table (exit {status}) — no pin is staged; run it on the body to see why"));
                return Ok(Vec::new());
            }
        }
        let pins = check_table::pins(&body);
        let listed: Vec<Vec<u8>> = pins.iter().map(|p| cat(&[&[&p.id[..], &p.path, &p.test, &p.commit].join(&b'\t')[..], b"\n"])).collect();
        write(&join(&self.state, "pins"), &listed.concat()).map_err(unstaged)?;
        let shown = |commit: &[u8], file: &[u8]| git(o.checkout(), &[b"show", &cat(&[commit, b":", file])]).out;
        let spec_of = |area: &[u8]| shown(sha, &cat(&[b"docs/specs/", area, b".md"]));
        let prd = if pins.iter().any(|p| !p.id.contains(&b'/')) { self.prd(|file| shown(sha, file)) } else { Vec::new() };
        let mut textless = Vec::new();
        for (n, pin) in pins.iter().enumerate() {
            let line = match pin.id.iter().position(|&c| c == b'/') {
                Some(i) => spec_line(&spec_of(&pin.id[..i]), &pin.id[i + 1..]),
                None => plain_line(&prd, &pin.id, spec_of),
            };
            let spec = line.map(|l| cat(&[&l, b"\n"]));
            if spec.is_none() {
                textless.push(pin.id.clone());
            }
            let test = if pin.path == b"-" { Vec::new() } else { shown(&pin.commit, &pin.path) };
            write(&join(&dir, &format!("{}.spec", n + 1)), &spec.unwrap_or_default()).map_err(unstaged)?;
            write(&join(&dir, &format!("{}.test", n + 1)), &test).map_err(unstaged)?;
        }
        Ok(textless)
    }

    /// The PRD the dispatched factory ticket's `parent:` names, which says
    /// whose a plain id is; empty for a forge issue and a ticket under none.
    fn prd(&self, at_head: impl Fn(&[u8]) -> Vec<u8>) -> Vec<u8> {
        if !self.d.o.is_factory_ticket() {
            return Vec::new();
        }
        let parent = acceptance::parse(&at_head(&cat(&[b".factory/items/", &self.d.o.ticket, b"/ticket.md"]))).parent;
        if !parent.strip_prefix(b"PRD-").is_some_and(digits) {
            return Vec::new();
        }
        at_head(&cat(&[b".factory/items/", &parent, b"/prd.md"]))
    }

    /// The walk's answer and the one retry, staged for the broker and for a
    /// later `--spawn-failed`.
    fn record(&self, a: &Answer) -> Step<()> {
        for (name, value) in [("rung", &a.rung), ("provider", &a.provider), ("model", &a.model), ("harness", &a.harness), (RETRIED, &self.retried)] {
            if name != RETRIED || !value.is_empty() {
                write(&join(&self.state, name), &cat(&[value, b"\n"])).map_err(|_| self.refuse(&format!("cannot stage the walk's answer under '{}'", s(&self.state))))?;
            }
        }
        Ok(())
    }

    /// Run the staged verifier, re-resolving once past a spawn that failed.
    fn spawn(mut self, mut answer: Answer, sha: &[u8], args: &[Vec<u8>], scratch: &[u8]) -> Step<u8> {
        let (d, state, head) = (self.d, s(&self.state), s(sha));
        let (policy, out) = (join(scratch, "policy.sh"), join(scratch, "report"));
        let mut args = review::without_markers(args);
        args.extend([b"--prompt-file".to_vec(), join(&self.state, "prompt")]);
        loop {
            let value = answer.value();
            // agent-dispatch resolves a tier and a domain and knows no walk,
            // so the answer is mapped for this one call on a policy copy.
            let mapped = cat(&[&tier_policy_text()?, b"\nAGENT_TIER_REVIEWER_CROSS_PROVIDER='", &value, b"'\n"]);
            let no_scratch = |_| self.refuse("no scratch for the verifier");
            write(&policy, &mapped).map_err(no_scratch)?;
            let mut worker = d.worker(&args);
            worker.env("AGENTS_CONFIG", os(&policy)).stdout(File::create(path(&out)).map_err(no_scratch)?);
            let status = wait(worker)?;
            let report = chomp(std::fs::read(path(&out)).unwrap_or_default());
            let (rung, provider) = (s(&answer.rung), s(&answer.provider));
            let post = format!(
                "sh scripts/forge-broker.kit.sh {} <report file> --commit {head} --verifier --rung {rung} --provider {provider} --staged {state}",
                s(&d.o.pr)
            );
            match status {
                0 => {
                    print(&cat(&[&report, b"\n"]));
                    say(&format!("the verifier ran on the {rung} rung ('{}', provider {provider}). Post its report with: {post}", s(&value)));
                    return Ok(0);
                }
                IN_SESSION => {
                    let model = s(&report);
                    if !report.is_empty() {
                        print(&cat(&[&report, b"\n"]));
                    }
                    say(&format!("the verifier is yours to spawn in-session — agent type 'reviewer', model '{}', rung {rung}, its prompt verbatim from {state}/prompt (commit {head}; the diff and the ticket body beside it). Save its report to a file outside the working tree, then: {post}. If the spawn fails, run this same call again with --spawn-failed '{model}'.", if model.is_empty() { "none" } else { &model }));
                    return Ok(IN_SESSION);
                }
                // A refused call or policy, which no other model answers: not
                // a verifier that failed, so none is recorded.
                EX_USAGE | EX_CONFIG => {
                    remove(&self.state);
                    return Ok(status);
                }
                _ => {}
            }
            if !self.retried.is_empty() {
                return Err(self.unavailable(&format!("the verifier's spawn failed on '{}' (agent-dispatch exit {status}) after one re-resolve past '{}'", s(&value), s(&self.retried))));
            }
            say(&format!("the verifier's spawn on '{}' failed (agent-dispatch exit {status}); re-resolving once past it", s(&value)));
            self.past(&value);
            answer = match self.resolve()? {
                Ok(a) => a,
                Err(why) => {
                    let why = if why.is_empty() { "the walk is spent" } else { &why };
                    return Err(self.unavailable(&format!("the verifier's spawn failed on '{}' (agent-dispatch exit {status}), and the re-resolve past it named none: {why}", s(&value))));
                }
            };
            self.record(&answer)?;
        }
    }
}

/// What the prompt says of the rows whose requirement text was not found, each
/// by its id alone; nothing when every row has one.
fn no_text(ids: &[Vec<u8>]) -> String {
    if ids.is_empty() {
        return String::new();
    }
    let rows: String = ids.iter().map(|id| format!("- no requirement text was found for {}\n", s(id))).collect();
    format!("A row named here has an empty .spec file because its text was not found. It still takes its pin line:\n\n{rows}\n")
}

/// A provider as the trace takes one: a lowercase letter, then lowercase
/// letters, digits and `._-`.
fn is_provider(v: &[u8]) -> bool {
    v.first().is_some_and(u8::is_ascii_lowercase) && v.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || b"._-".contains(&c))
}

/// Whether a `review.verdict` is the standards axis's.
fn is_standards(event: &[u8]) -> bool {
    let data = envelope(event).1;
    let data = &data[..data.iter().position(|&c| c == b'}').unwrap_or(data.len())];
    find(data, b"\"axis\":\"1\"").is_some()
}

/// The kit review's raises, one `<id>\t<severity>\t<where>\t<text>` line each,
/// the latest per id in the order first raised, the verifier's own left out
/// (runtime/R217).
fn kit_findings(events: &[Vec<u8>]) -> Vec<u8> {
    let mut rows: Vec<(Vec<u8>, Vec<u8>)> = Vec::new();
    for event in events {
        let (env, data) = envelope(event);
        let id = text_of(data, "id");
        let number = id.strip_prefix(b"C-").or(id.strip_prefix(b"H-")).or(id.strip_prefix(b"M-")).or(id.strip_prefix(b"L-"));
        if !number.is_some_and(digits) || text_of(data, "agent") == b"verifier" {
            continue;
        }
        let cells = [text_of(data, "severity"), text_of(data, "where"), text_of(env, "reason")].map(|v| if v.is_empty() { b"-".to_vec() } else { v });
        let row = cat(&[&id, b"\t", &cells.join(&b'\t'), b"\n"]);
        match rows.iter_mut().find(|(known, _)| *known == id) {
            Some(known) => known.1 = row,
            None => rows.push((id, row)),
        }
    }
    rows.into_iter().flat_map(|(_, row)| row).collect()
}

/// A JSON string field's text, lifted by shape: an escape gives the character
/// after its backslash, and a tab or a line end, which would break the row it
/// goes in, gives a space.
fn text_of(json: &[u8], key: &str) -> Vec<u8> {
    let Some(at) = find(json, format!("\"{key}\":\"").as_bytes()) else { return Vec::new() };
    let mut out = Vec::new();
    let mut rest = json[at + key.len() + 4..].iter();
    while let Some(&c) = rest.next() {
        match c {
            b'"' => break,
            b'\\' => out.extend(rest.next()),
            b'\t' | b'\r' | b'\n' => out.push(b' '),
            _ => out.push(c),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_kits_findings_are_the_latest_per_id_and_never_the_verifiers() {
        let raise = |id: &str, agent: &str, reason: &str| {
            format!(r#"{{"ts":"2026-01-01T00:00:00Z","kind":"finding.raise","reason":"{reason}","data":{{"id":"{id}","severity":"high","agent":"{agent}"}}}}"#).into_bytes()
        };
        let events = [raise("H-1", "security", "old"), raise("M-2", "reuse", ""), raise("V-H-1", "security", "no"), raise("L-3", "verifier", "no"), raise("H-1", "security", r#"a \"b\""#)];
        assert_eq!(s(&kit_findings(&events)), "H-1\thigh\t-\ta \"b\"\nM-2\thigh\t-\t-\n");
    }

    #[test]
    fn only_an_axis_one_verdict_is_the_standards_review() {
        assert!(is_standards(br#"{"kind":"review.verdict","data":{"agent":"c","axis":"1"}}"#));
        assert!(!is_standards(br#"{"kind":"review.verdict","data":{"axis":"2"}}"#));
        assert!(!is_standards(br#"{"kind":"review.verdict","axis":"1"}"#));
    }

    #[test]
    fn a_provider_is_a_token() {
        assert!(is_provider(b"open-ai.2"));
        for bad in [&b""[..], b"2x", b"Open", b"a b", b"a'"] {
            assert!(!is_provider(bad));
        }
    }
}
