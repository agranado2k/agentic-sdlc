//! `agents-kit` — the kit's own tier resolver (PRD-18, T-126). The port of
//! `scripts/agents.kit.sh`, whose file is now its forward; its header is the
//! interface, kept there. Kit policy the shared resolver does not know: which
//! policy file this session's agent harness reads, the in-session spawn word,
//! the family bridge and the fence (ADR-0018, ADR-0020, ADR-0027), and the
//! verifier's walk (ADR-0044). Everything else is the resolver's answer.

use super::{answer_line, bytes, end, is_token, line, upper, words, Caller, Mapped, Resolver, Step, EX_USAGE};
use crate::requirement::{self as req, cat, env_nonempty, is_file};
use crate::sibling::s;
use std::ffi::OsString;

/// The harness this repository is usually driven from, whose policy is the
/// plain kit one.
const USUAL: &[u8] = b"claude-code";

/// The policy file for this session's agent harness, from the kit's root.
fn policy_name() -> Vec<u8> {
    env_nonempty("AGENT_HARNESS_SELF")
        .filter(|h| h != USUAL)
        .map(|h| cat(&[b"scripts/agents.kit.", &h, b".config.sh"]))
        .filter(|f| is_file(f))
        .unwrap_or_else(|| b"scripts/agents.kit.config.sh".to_vec())
}

/// The spawn word for a pinned id: the family segment, second of three or
/// more; an id with fewer is its own word.
fn fold(id: &[u8]) -> Vec<u8> {
    let mut parts = id.splitn(3, |&c| c == b'-');
    match (parts.next(), parts.next(), parts.next()) {
        (_, Some(family), Some(_)) => family.to_vec(),
        _ => id.to_vec(),
    }
}

/// `agentic-sdlc agents-kit …`.
pub fn run(args: &[OsString]) -> u8 {
    if let Err(status) = req::forward_dir_of("agents-kit", "scripts/agents.kit.sh") {
        return status;
    }
    let args = bytes(args);
    let policy = policy_name();
    if args.first().is_some_and(|a| a == b"--policy") {
        return req::emit(&line(&policy), 0);
    }
    let mut kit = Kit { r: Resolver::new(policy, Vec::new(), Caller::from_env()) };
    let out = kit.answer(&args);
    end(&kit.r.err, out)
}

struct Kit {
    r: Resolver,
}

/// Why a name is read: the bridge widens the two differently.
#[derive(PartialEq)]
enum Named {
    Session,
    Unreachable,
}

/// The reviewer policy's words the bridge folds over.
struct Family {
    /// Every mapped id that is spawned in session.
    ids: Vec<Vec<u8>>,
    candidates: Vec<Vec<u8>>,
}

impl Family {
    /// The mapped ids, other than the word, that fold to it.
    fn covers<'a>(&'a self, word: &'a [u8]) -> impl Iterator<Item = &'a Vec<u8>> {
        self.ids.iter().filter(move |id| *id != word && fold(id) == word)
    }

    /// The candidates `name` stands for, itself first, each once. A family
    /// word the policy maps stands for its whole family; an unmapped one only
    /// for the ids that fold to it, and only when it is named unreachable.
    fn of(&self, name: &[u8], named: Named) -> Vec<Vec<u8>> {
        let word = fold(name);
        let mut all = vec![name.to_vec()];
        if self.ids.contains(&word) {
            all.push(word.clone());
            all.extend(self.covers(&word).cloned());
        } else if named == Named::Unreachable && word == name {
            all.extend(self.covers(&word).cloned());
        }
        let mut found: Vec<Vec<u8>> = Vec::new();
        for id in all {
            if self.candidates.contains(&id) && !found.contains(&id) {
                found.push(id);
            }
        }
        found
    }
}

impl Kit {
    fn answer(&mut self, args: &[Vec<u8>]) -> Step<Vec<u8>> {
        let flagged = args.first().is_some_and(|a| a.starts_with(b"--"));
        let word = |n: usize| args.get(n + usize::from(flagged)).map_or(&[][..], Vec::as_slice);
        let (tier, domain) = (word(0), word(1));
        // A policy that is not there is the resolver's to refuse.
        if tier == b"reviewer" && is_file(&self.r.named) {
            let form = args[0].as_slice();
            if domain == b"cross-provider" && [&b"--model"[..], b"--harness", b"--alias", b"--rung", b"reviewer"].contains(&form) {
                return self.verifier(form);
            }
            let caller = &self.r.caller;
            let widen = domain != b"cross-provider" && !(caller.session.is_empty() && caller.unreachable.is_empty());
            if widen && !self.bridge(domain)? {
                return Ok(Vec::new());
            }
        }
        if args.first().is_some_and(|a| a == b"--alias") {
            return self.alias(&args[1..]);
        }
        self.ask(args)
    }

    /// One resolver run as its own process was: the once-only warnings start
    /// over.
    fn ask(&mut self, args: &[Vec<u8>]) -> Step<Vec<u8>> {
        self.r.said.clear();
        self.r.answer(args)
    }

    /// The same, its stderr dropped.
    fn ask_quietly(&mut self, args: &[Vec<u8>]) -> Step<Vec<u8>> {
        let held = std::mem::take(&mut self.r.err);
        let out = self.ask(args);
        self.r.err = held;
        out
    }

    /// The word an in-session spawn takes, where `--model` prints the id a
    /// command line takes; nothing for a tier that crosses agent harnesses,
    /// which cannot be spawned in session at all.
    fn alias(&mut self, args: &[Vec<u8>]) -> Step<Vec<u8>> {
        if args.is_empty() {
            self.r.say("agents.kit.sh: --alias needs a tier");
            return Err(EX_USAGE);
        }
        let harness = [&[b"--harness".to_vec()], args].concat();
        match self.ask_quietly(&harness) {
            Err(_) => self.ask(args).map(|_| Vec::new()),
            Ok(harness) if !harness.is_empty() => Ok(Vec::new()),
            Ok(_) => {
                let model = req::chomp(self.ask(args)?);
                Ok(answer_line(&if model.is_empty() { model } else { fold(&model) }))
            }
        }
    }

    /// The reviewer walk's candidates, model halves, in the resolver's order:
    /// its answer for the domain, the plain reviewer, then the fallback when
    /// `whole`. A harness named with no model is no candidate the bridge or the
    /// fence can name. A malformed domain adds none: the resolver says why.
    fn candidates(&mut self, domain: &[u8], whole: bool) -> Vec<Vec<u8>> {
        let mut listed = Vec::new();
        if !domain.is_empty() {
            let caller = std::mem::take(&mut self.r.caller);
            listed = self.ask_quietly(&[b"--model".to_vec(), b"reviewer".to_vec(), domain.to_vec()]).unwrap_or_default();
            self.r.caller = caller;
        }
        let fallback = if whole { self.r.value("AGENT_TIER_REVIEWER_FALLBACK") } else { Vec::new() };
        let listed = cat(&[&listed, b" ", &self.r.value("AGENT_TIER_REVIEWER"), b" ", &fallback]);
        words(&listed).iter().map(|v| self.r.split(v).model).filter(|m| !m.is_empty()).collect()
    }

    /// The family bridge, then the fence: false when the walk is spent here.
    ///
    /// A session names itself, and a failed spawn its model, by the word it
    /// spawned with, and the resolver compares pinned ids exactly. So each
    /// name is widened to the reviewer candidates of its family before the
    /// resolver is asked. The session's first takes the one session slot and
    /// the rest are named unreachable.
    fn bridge(&mut self, domain: &[u8]) -> Step<bool> {
        self.r.load()?;
        let ids = self.r.values().into_iter().filter(|v| self.r.split(v).harness.is_empty()).collect();
        let family = Family { ids, candidates: self.candidates(domain, true) };
        let mut unreachable = Vec::new();
        for name in words(&self.r.caller.unreachable) {
            let stands_for = family.of(&name, Named::Unreachable);
            unreachable.extend(if stands_for.is_empty() { vec![name] } else { stands_for });
        }
        let session = self.r.caller.session.clone();
        let mut own = vec![session.clone()];
        if !session.is_empty() {
            let mut stands_for = family.of(&session, Named::Session).into_iter();
            if let Some(first) = stands_for.next() {
                own.push(first.clone());
                self.r.caller.session = first;
            }
            for other in stands_for {
                own.push(other.clone());
                unreachable.push(other);
            }
        }
        if !unreachable.is_empty() {
            self.r.caller.unreachable = unreachable.join(&b' ');
        }
        let serves = self.r.value("AGENT_KIT_REVIEWER_FALLBACK_SERVES");
        match serves.as_slice() {
            b"" | b"any" => Ok(true),
            b"own-family" => {
                let head = self.candidates(domain, false);
                Ok(head == family.candidates || !self.fenced(&head, &own, &unreachable))
            }
            // A misspelt fence would otherwise be no fence, in silence.
            _ => {
                let text = format!(
                    "x agents: AGENT_KIT_REVIEWER_FALLBACK_SERVES in {} is '{}' \u{2014} expected empty, 'any' or 'own-family'.",
                    s(&self.r.named),
                    s(&serves)
                );
                self.r.say(&text);
                Err(EX_USAGE)
            }
        }
    }

    /// The fence (ADR-0027): the fallback reviews only what the reviewer's own
    /// family wrote, so for any other author a spent head spends the walk.
    fn fenced(&mut self, head: &[Vec<u8>], own: &[Vec<u8>], unreachable: &[Vec<u8>]) -> bool {
        if head.iter().any(|m| own.contains(m) || !unreachable.contains(m)) {
            return false;
        }
        let skips: Vec<String> = head.iter().map(|m| format!("{} (named unreachable)", s(m))).collect();
        self.warn(&format!(
            "!  agents: every reviewer candidate was skipped \u{2014} {}.
   The reviewer's fallback reviews only a diff the reviewer's own family wrote
   (the kit's ADR-0027), and this author is of another family. Nothing is
   printed: here, spawn no review \u{2014} it waits for its reviewer; say so in your report.",
            skips.join(", ")
        ));
        true
    }

    /// A line of the wrapper's own, which only the caller can quiet.
    fn warn(&mut self, text: &str) {
        if self.r.caller.quiet != b"1" {
            self.r.say(text);
        }
    }

    /// `reviewer cross-provider`: the verifier's walk, kit policy no
    /// consumer's resolver reads. Every form names the rung on stderr, so a
    /// caller that reads the model reads it unchanged.
    fn verifier(&mut self, form: &[u8]) -> Step<Vec<u8>> {
        self.r.load()?;
        let (rung, value) = match self.rungs() {
            Ok(found) => found,
            Err(why) => {
                self.warn(&format!(
                    "!  agents: no verifier \u{2014} {why}.
   Nothing is printed: record verify.verdict outcome=unavailable, never inherit (ADR-0044)."
                ));
                return Ok(Vec::new());
            }
        };
        self.warn(&format!("   agents: verifier rung: {rung} ({})", s(&value)));
        let (harness, model) = match value.iter().position(|&c| c == b':') {
            Some(at) => (&value[..at], &value[at + 1..]),
            None => (&[][..], value.as_slice()),
        };
        Ok(match form {
            b"--harness" => line(harness),
            b"--rung" => line(rung.as_bytes()),
            b"--alias" if harness.is_empty() => line(&fold(model)),
            b"--alias" => Vec::new(),
            _ => line(model),
        })
    }

    /// The first candidate on the two rungs, or why there is none.
    fn rungs(&self) -> Result<(&'static str, Vec<u8>), String> {
        let author = self.r.given("AGENT_SESSION_MODEL", &self.r.caller.session);
        if author.is_empty() {
            return Err("no author is named: set AGENT_SESSION_MODEL to the diff's author".into());
        }
        let Some(provider) = self.provider(&author) else {
            return Err(format!(
                "the author '{}' has no declared provider (AGENT_KIT_PROVIDER_<HARNESS> in {})",
                s(&author),
                s(&self.r.named)
            ));
        };
        let family = fold(&self.r.split(&author).model);
        let dead = words(&self.r.given("AGENT_UNREACHABLE_MODELS", &self.r.caller.unreachable));
        let reachable = |v: &[u8]| {
            let Mapped { model, .. } = self.r.split(v);
            !dead.iter().any(|n| n == v || *n == model || *n == fold(&model))
        };
        let other_provider: Vec<_> = words(&self.r.value("AGENT_KIT_VERIFIER_CANDIDATES"))
            .into_iter()
            .filter(|v| self.provider(v).is_some_and(|p| p != provider))
            .collect();
        let listed = cat(&[&self.r.value("AGENT_TIER_REVIEWER"), b" ", &self.r.value("AGENT_TIER_REVIEWER_FALLBACK")]);
        let other_family: Vec<_> = words(&listed).into_iter().filter(|v| fold(&self.r.split(v).model) != family).collect();
        for (rung, listed) in [("cross-provider", &other_provider), ("same-provider", &other_family)] {
            if let Some(v) = listed.iter().find(|v| reachable(v)) {
                return Ok((rung, v.clone()));
            }
        }
        let skipped: String = other_provider.iter().chain(&other_family).map(|v| format!(" {}", s(v))).collect();
        Err(format!(
            "neither rung leaves a candidate for author '{}' (provider {}), skipped as unreachable:{}",
            s(&author),
            s(&provider),
            if skipped.is_empty() { " none" } else { &skipped }
        ))
    }

    /// The provider whose agent harness runs a value, the session's own for a
    /// bare model; `None` when the policy declares none.
    fn provider(&self, value: &[u8]) -> Option<Vec<u8>> {
        let Mapped { harness, .. } = self.r.split(value);
        if harness.is_empty() && value.contains(&b':') {
            return None;
        }
        let on = if harness.is_empty() { self.r.given("AGENT_HARNESS_SELF", &env_nonempty("AGENT_HARNESS_SELF").unwrap_or_default()) } else { harness };
        let on = if on.is_empty() { USUAL.to_vec() } else { on };
        is_token(&on).then(|| self.r.value(&format!("AGENT_KIT_PROVIDER_{}", upper(&on)))).filter(|p| !p.is_empty())
    }
}
