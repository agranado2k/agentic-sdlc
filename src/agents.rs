//! `agents-lib` — the capability-tier resolver (PRD-18, T-126): which
//! execution model a tier runs on. The port of `scripts/agents.lib.sh`, whose
//! file is now its forward; its header is the interface, kept there.
//!
//! Every answer that could run a model is built here, its lines held until
//! the run ends, so the kit's wrapper (`kit`) asks the same resolver without a
//! child. An empty answer is a working one — the caller spawns with no model —
//! so whatever made it empty is on stderr.

pub mod kit;

use crate::budget::policy_value;
use crate::guards::{read_policy, Load, Policy};
use crate::requirement::{self as req, cat, env_nonempty, is_file, join, toplevel};
use crate::sibling::{digits, find, s};
use std::ffi::OsString;
use std::io::Write;
use std::os::unix::ffi::OsStringExt;

/// The closed tier vocabulary, in the manual's order.
pub const TIERS: &str = "planner implementer mechanical reviewer";
/// A task domain's and an agent harness's shape, as the messages spell it;
/// `is_token` holds it.
const SHAPE: &str = "[a-z][a-z0-9-]*";

const EX_USAGE: u8 = 2;

/// What a command line that is not the resolver's is told.
const USAGE: &str = "usage: agents.lib.sh [--model|--harness] <tier> [domain]
       agents.lib.sh --ids
  tier is one of: {tiers}
  domain is an optional {shape} token naming the medium of the work.
  --model    print the model id. The default, and what every caller got
             before the agent-harness axis existed.
  --harness  print the agent harness token instead, or nothing when the
             tier is mapped to a bare model id \u{2014} which means the caller's own.
  --ids      print every model id the policy maps, one per line, in --model's form.
       agents.lib.sh --session-cap <n>
  --session-cap  print the lower of <n>, a whole number of at least one, and the
             policy's AGENT_WINDOW_SESSIONS \u{2014} <n> itself when the policy states none.";

/// A step's answer, or the exit status whose reason is already said.
type Step<T> = Result<T, u8>;

/// The tier policy's file, first hit wins: the one `AGENTS_CONFIG` names, else
/// the kit's own, above or beside `here` — never the current directory's. An
/// empty `here` anchors nothing, so neither is looked for. `Err` is a named
/// file that is missing.
pub fn policy_file(named: &[u8], here: &[u8]) -> Result<Option<Vec<u8>>, ()> {
    if !named.is_empty() {
        return if is_file(named) { Ok(Some(named.to_vec())) } else { Err(()) };
    }
    if here.is_empty() {
        return Ok(None);
    }
    let above = toplevel(Some(here)).filter(|t| !t.is_empty()).map(|t| join(&t, "scripts/agents.config.sh"));
    Ok(above.into_iter().chain([join(here, "agents.config.sh")]).find(|f| is_file(f)))
}

/// Blank-separated words, as the shell splits an unquoted expansion.
fn words(v: &[u8]) -> Vec<Vec<u8>> {
    v.split(|c| b" \t\n".contains(c)).filter(|w| !w.is_empty()).map(<[u8]>::to_vec).collect()
}

/// A list's blanks made spaces.
fn on_one_line(v: &[u8]) -> Vec<u8> {
    v.iter().map(|&c| if c == b'\t' || c == b'\n' { b' ' } else { c }).collect()
}

/// `[a-z][a-z0-9-]*`, whole: what may name a policy variable.
fn is_token(v: &[u8]) -> bool {
    v.first().is_some_and(u8::is_ascii_lowercase) && v.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
}

/// A token as the policy's variable names spell it.
fn upper(token: &[u8]) -> String {
    s(token).to_uppercase().replace('-', "_")
}

/// A mapped value taken apart: the agent harness that runs it, empty for the
/// caller's own, and the model.
#[derive(Clone, Debug, PartialEq)]
struct Mapped {
    harness: Vec<u8>,
    model: Vec<u8>,
}

/// What the caller says of itself. A policy that assigns one of the names
/// answers in its place, as it did when it was sourced over them.
#[derive(Clone, Default)]
struct Caller {
    /// The model that wrote the diff, in the policy's words.
    session: Vec<u8>,
    unreachable: Vec<u8>,
    quiet: Vec<u8>,
}

impl Caller {
    fn from_env() -> Caller {
        let var = |name| env_nonempty(name).unwrap_or_default();
        Caller { session: var("AGENT_SESSION_MODEL"), unreachable: var("AGENT_UNREACHABLE_MODELS"), quiet: var("AGENTS_TIER_QUIET") }
    }
}

/// The warnings one process says once.
const UNMAPPED: &str = "unmapped";
const UNDECLARED: &str = "undeclared";
const NO_MODEL: &str = "no-model";
const DROPPED: &str = "dropped";

/// The reviewer's walk over its candidates.
struct Walk {
    /// The answer and its place on the walk.
    pick: Option<(Vec<u8>, usize)>,
    /// Each skipped candidate with its reason, as the messages list them.
    skips: Vec<String>,
    /// Every candidate's model half.
    seen: Vec<Vec<u8>>,
}

/// Which half of the answer was asked for.
enum Mode {
    /// A caller that may not know an agent harness can be named: told when
    /// one is dropped.
    Plain,
    Model,
    Harness,
}

pub struct Resolver {
    /// The file `AGENTS_CONFIG` names, empty for none.
    named: Vec<u8>,
    here: Vec<u8>,
    caller: Caller,
    policy: Policy,
    /// The policy's load, once it was tried: a refusal is said once.
    loaded: Option<Step<()>>,
    said: Vec<String>,
    /// The lines for stderr, in order.
    err: Vec<u8>,
}

impl Resolver {
    fn new(named: Vec<u8>, here: Vec<u8>, caller: Caller) -> Resolver {
        Resolver { named, here, caller, policy: Policy::default(), loaded: None, said: Vec::new(), err: Vec::new() }
    }

    fn say(&mut self, text: &str) {
        self.err.extend_from_slice(text.as_bytes());
        self.err.push(b'\n');
    }

    fn quiet(&self) -> bool {
        self.given("AGENTS_TIER_QUIET", &self.caller.quiet) == b"1"
    }

    /// Say a warning unless the caller asked for none.
    fn warn(&mut self, text: &str) {
        if !self.quiet() {
            self.say(text);
        }
    }

    /// The same for a warning one process says once.
    fn warn_once(&mut self, which: &str, text: &str) {
        if !self.quiet() && !self.said.iter().any(|w| w == which) {
            self.said.push(which.to_string());
            self.say(text);
        }
    }

    /// A policy value: the file's own, else the environment's.
    fn value(&self, name: &str) -> Vec<u8> {
        policy_value(&self.policy, name)
    }

    /// One of the caller's own inputs, the policy's assignment over it.
    fn given(&self, name: &str, own: &[u8]) -> Vec<u8> {
        self.policy.assigned(name).unwrap_or(own).to_vec()
    }

    /// Read the policy, once. None anywhere is a working state.
    fn load(&mut self) -> Step<()> {
        if let Some(done) = self.loaded {
            return done;
        }
        let Ok(file) = policy_file(&self.named, &self.here) else {
            // A caller's error, said on every call that meets it.
            self.say(&format!("x agents: AGENTS_CONFIG={} does not exist.", s(&self.named)));
            return Err(EX_USAGE);
        };
        let done = match file.map(|f| read_policy(&f)) {
            Some(Load::Loaded(p)) => {
                self.policy = p;
                Ok(())
            }
            Some(Load::Exit(status)) => Err(status),
            _ => Ok(()),
        };
        self.loaded = Some(done);
        done
    }

    fn usage(&mut self) -> u8 {
        self.say(&USAGE.replace("{tiers}", TIERS).replace("{shape}", SHAPE));
        EX_USAGE
    }

    /// `AGENT_HARNESSES`, which may be declared over several lines.
    fn declared(&self) -> Vec<u8> {
        on_one_line(&self.value("AGENT_HARNESSES"))
    }

    /// The one membership test: a prefix is an agent harness only when the
    /// policy declares it, since a colon is legal inside a model id.
    fn split(&self, value: &[u8]) -> Mapped {
        if let Some(at) = value.iter().position(|&c| c == b':') {
            let prefix = &value[..at];
            if is_token(prefix) && self.declared().split(|&c| c == b' ').any(|d| d == prefix) {
                return Mapped { harness: prefix.to_vec(), model: value[at + 1..].to_vec() };
            }
        }
        Mapped { harness: Vec::new(), model: value.to_vec() }
    }

    /// The same, a prefix that is no declared agent harness said once: a
    /// mistyped one would otherwise fail only when the worker starts.
    fn split_aloud(&mut self, value: &[u8]) -> Mapped {
        let mapped = self.split(value);
        let declared = self.declared();
        if let (Some(at), true, false) = (value.iter().position(|&c| c == b':'), mapped.harness.is_empty(), declared.is_empty()) {
            let (prefix, value) = (s(&value[..at]), s(value));
            let what = if is_token(prefix.as_bytes()) {
                format!("!  agents: '{prefix}' is not a declared agent harness, so '{value}' resolves as a MODEL ID.")
            } else {
                format!(
                    "!  agents: '{prefix}' is not a well-formed agent harness token, so '{value}'
   resolves as a MODEL ID. A token is a {SHAPE} \u{2014} lower case."
                )
            };
            let text = format!(
                "{what}
   Declared: {}
   If that prefix was meant as an agent harness, fix it and add it to AGENT_HARNESSES.",
                s(&declared)
            );
            self.warn_once(UNDECLARED, &text);
        }
        mapped
    }

    /// The run form's command line: its stdout, or its status.
    fn answer(&mut self, args: &[Vec<u8>]) -> Step<Vec<u8>> {
        match args.first().map(Vec::as_slice) {
            Some(b"--ids") => self.ids(&args[1..]),
            Some(b"--session-cap") => self.session_cap(&args[1..]),
            _ => self.tier(args),
        }
    }

    /// The caller's session count, held to the policy's usage window.
    fn session_cap(&mut self, args: &[Vec<u8>]) -> Step<Vec<u8>> {
        let whole = |v: &[u8]| digits(v) && v[0] != b'0';
        let [cap] = args else { return Err(self.usage()) };
        if !whole(cap) {
            self.say(&format!("x agents: --session-cap takes a whole number of at least one; got '{}'.", s(cap)));
            return Err(EX_USAGE);
        }
        self.load()?;
        let window = self.value("AGENT_WINDOW_SESSIONS");
        if !window.is_empty() && !whole(&window) {
            self.say(&format!("x agents: AGENT_WINDOW_SESSIONS is '{}' \u{2014} expected empty, or a whole number of at least one.", s(&window)));
            return Err(EX_USAGE);
        }
        // No leading zeros, so the shorter is the smaller.
        let lower = !window.is_empty() && (window.len(), &window) < (cap.len(), cap);
        Ok(line(if lower { &window } else { cap }))
    }

    /// Every model id the policy maps, sorted, in `--model`'s form.
    fn ids(&mut self, args: &[Vec<u8>]) -> Step<Vec<u8>> {
        if !args.is_empty() {
            return Err(self.usage());
        }
        self.load()?;
        let mut ids: Vec<Vec<u8>> = self.values().iter().map(|v| self.split(v).model).filter(|m| !m.is_empty()).collect();
        ids.sort();
        ids.dedup();
        Ok(ids.iter().flat_map(|id| line(id)).collect())
    }

    /// Every value the policy maps, word by word, a harness's prefix still on:
    /// the one enumeration `--ids` and the kit wrapper's bridge both read. A
    /// name only the environment holds counts, as it does for a tier; a value
    /// over several lines counts by its first.
    fn values(&self) -> Vec<Vec<u8>> {
        let maps = |name: &str| {
            ["AGENT_TIER_", "AGENT_CASCADE_"]
                .iter()
                .any(|p| name.strip_prefix(p).is_some_and(|r| r.bytes().all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == b'_')))
        };
        let mut found: Vec<&[u8]> = self.policy.pairs().iter().filter(|(n, _)| maps(n)).map(|(_, v)| v.as_slice()).collect();
        let exported: Vec<Vec<u8>> = std::env::vars_os()
            .filter(|(n, _)| n.to_str().is_some_and(|n| maps(n) && self.policy.assigned(n).is_none()))
            .map(|(_, v)| v.into_vec())
            .collect();
        found.extend(exported.iter().map(Vec::as_slice));
        found.iter().flat_map(|v| words(v.split(|&c| c == b'\n').next().unwrap_or_default())).collect()
    }

    /// `[--model|--harness] <tier> [domain]`.
    fn tier(&mut self, args: &[Vec<u8>]) -> Step<Vec<u8>> {
        let (mode, args) = match args.first().map(Vec::as_slice) {
            Some(b"--model") => (Mode::Model, &args[1..]),
            Some(b"--harness") => (Mode::Harness, &args[1..]),
            Some(flag) if flag.starts_with(b"--") => {
                self.say(&format!("x agents: unknown option '{}'.", s(flag)));
                return Err(self.usage());
            }
            _ => (Mode::Plain, args),
        };
        let (tier, domain) = match args {
            [tier] if !tier.is_empty() => (tier, None),
            [tier, domain] if !tier.is_empty() => (tier, Some(domain)),
            _ => return Err(self.usage()),
        };
        // Both are held to their shape before either names a variable.
        if !(is_token(tier) && TIERS.split(' ').any(|t| t.as_bytes() == tier)) {
            self.say(&format!(
                "x agents: unknown capability tier '{}'.
  The vocabulary is closed: {TIERS}.
  It is defined in the manual layer; a ticket that needs another word needs a manual change first.",
                s(tier)
            ));
            return Err(EX_USAGE);
        }
        if let Some(domain) = domain.filter(|d| !is_token(d)) {
            self.say(&format!(
                "x agents: malformed task domain '{}'.
  A domain is a {SHAPE} token \u{2014} e.g. code, content, html-report.
  The vocabulary is open (it is your project's policy); the token's shape is not,
  because it is interpolated into the variable name this resolver reads.",
                s(domain)
            ));
            return Err(EX_USAGE);
        }
        self.load()?;

        let plain = format!("AGENT_TIER_{}", upper(tier));
        let of_domain = domain.map(|d| self.value(&format!("{plain}_{}", upper(d))));
        let mut value = of_domain.filter(|v| !v.is_empty()).unwrap_or_else(|| self.value(&plain));
        if value.is_empty() {
            self.warn_once(
                UNMAPPED,
                &format!(
                    "!  agents: capability tier '{}' is UNMAPPED \u{2014} no model configured.
   Set {plain} in scripts/agents.config.sh to map it.
   Until then every tier runs on the session's own model, and the planner's
   cost/benefit decision has no effect on what anything actually costs.",
                    s(tier)
                ),
            );
            return Ok(Vec::new());
        }
        if tier == b"reviewer" {
            let Some(pick) = self.reviewer(value, domain.map_or(&[], Vec::as_slice)) else { return Ok(Vec::new()) };
            value = pick;
        }
        let Mapped { harness, model } = self.split_aloud(&value);
        if let Mode::Harness = mode {
            return Ok(answer_line(&harness));
        }
        if !harness.is_empty() {
            let on = s(&harness);
            if model.is_empty() {
                self.warn_once(
                    NO_MODEL,
                    &format!(
                        "!  agents: agent harness '{on}' is named with no model, so this tier runs
   on that agent harness's OWN DEFAULT. The tier is still a decision about
   the work; it is no longer a decision about the cost."
                    ),
                );
            }
            if let Mode::Plain = mode {
                self.warn_once(
                    DROPPED,
                    &format!(
                        "!  agents: this tier names agent harness '{on}', and the caller asked only
   for a model, so the agent harness is being DROPPED \u{2014} the spawn will run wherever
   the caller already is. Ask for it with --harness."
                    ),
                );
            }
        }
        Ok(answer_line(&model))
    }

    /// The reviewer is never the model that wrote the diff (the kit's
    /// ADR-0007, ADR-0013): with a session or an unreachable model named, the
    /// first of the answer, the plain reviewer and the policy's fallback that
    /// is neither. `None` is a spent walk. Names compare exactly, on the model
    /// half; the whole value moves, so a pick keeps its own agent harness.
    fn reviewer(&mut self, value: Vec<u8>, domain: &[u8]) -> Option<Vec<u8>> {
        let session = self.given("AGENT_SESSION_MODEL", &self.caller.session);
        let unreachable = on_one_line(&self.given("AGENT_UNREACHABLE_MODELS", &self.caller.unreachable));
        if session.is_empty() && unreachable.is_empty() {
            return Some(value);
        }
        let fallback = self.value("AGENT_TIER_REVIEWER_FALLBACK");
        let listed = cat(&[&value, b" ", &self.value("AGENT_TIER_REVIEWER"), b" ", &fallback]);
        let walk = self.walk(&words(&listed), &session, &unreachable);
        for name in words(&unreachable).iter().filter(|n| !walk.seen.contains(n)) {
            self.warn(&format!(
                "!  agents: AGENT_UNREACHABLE_MODELS names '{}', which matches no reviewer
   candidate, so it skips nothing. Name the model in the policy file's own
   words \u{2014} compared exactly, on the model half.",
                s(name)
            ));
        }
        let (who, own, skips) = (s(domain), s(&session), walk.skips.join(", "));
        let who = if who.is_empty() { who } else { format!(" {who}") };
        // Neither a list nor an unreachable name: ADR-0007's two outcomes, in
        // the words a caller that predates the walk reads.
        let plain = fallback.is_empty() && unreachable.is_empty();
        match &walk.pick {
            Some(_) if walk.skips.is_empty() => {}
            Some(_) if plain => self.warn(&format!(
                "!  agents: reviewer{who} resolves to the session's own model
   ({own}); falling back to the reviewer tier. A review by the
   model that wrote the diff is an editorial pass wearing a second hat."
            )),
            None if plain => self.warn(&format!(
                "!  agents: no reviewer model differs from the session's own
   ({own}) \u{2014} the review will share the author's model. Nothing
   is printed, so the spawn inherits the session; say so in your report."
            )),
            Some((pick, at)) => self.warn(&format!(
                "!  agents: reviewer{who} skipped {skips};
   answering {}, candidate {at} on the walk.",
                s(pick)
            )),
            None => self.warn(&format!(
                "!  agents: every reviewer candidate was skipped \u{2014} {skips}.
   Nothing is printed, so the spawn inherits the session and the review will
   share the author's model; say so in your report."
            )),
        }
        walk.pick.map(|(value, _)| value)
    }

    /// The candidates in order, each once. Past the pick the rest are read
    /// only to know which unreachable names match a candidate at all.
    fn walk(&mut self, listed: &[Vec<u8>], session: &[u8], unreachable: &[u8]) -> Walk {
        // Compared as text, as the sh walk did: a harness named with no model
        // reads as unreachable when the list is empty.
        let dead = cat(&[b" ", unreachable, b" "]);
        let mut w = Walk { pick: None, skips: Vec::new(), seen: Vec::new() };
        let mut tried: Vec<&[u8]> = Vec::new();
        for value in listed {
            if tried.contains(&value.as_slice()) {
                continue;
            }
            tried.push(value);
            let model = self.split_aloud(value).model;
            let why = if !session.is_empty() && model == session {
                Some("the session's own model")
            } else {
                find(&dead, &cat(&[b" ", &model, b" "])).map(|_| "named unreachable")
            };
            w.seen.push(model);
            if w.pick.is_some() {
                if unreachable.is_empty() {
                    break;
                }
                continue;
            }
            match why {
                Some(why) => w.skips.push(format!("{} ({why})", s(value))),
                None => w.pick = Some((value.clone(), tried.len())),
            }
        }
        w
    }
}

/// A value as one stdout line.
fn line(v: &[u8]) -> Vec<u8> {
    cat(&[v, b"\n"])
}

/// An answer's line, nothing for the empty one.
fn answer_line(v: &[u8]) -> Vec<u8> {
    if v.is_empty() { Vec::new() } else { line(v) }
}

/// The streams of a finished run, and its status.
fn end(err: &[u8], out: Step<Vec<u8>>) -> u8 {
    let _ = std::io::stderr().write_all(err);
    match out {
        Ok(out) => req::emit(&out, 0),
        Err(status) => status,
    }
}

fn bytes(args: &[OsString]) -> Vec<Vec<u8>> {
    args.iter().map(|a| a.clone().into_vec()).collect()
}

/// `agentic-sdlc agents-lib …`: the run form through the forward, or one of
/// the sourced file's functions, which name no script
/// (`AGENTIC_SDLC_SCRIPT` set and empty).
pub fn run(args: &[OsString]) -> u8 {
    let args = bytes(args);
    let named = env_nonempty("AGENTS_CONFIG").unwrap_or_default();
    if std::env::var_os("AGENTIC_SDLC_SCRIPT").is_some_and(|v| v.is_empty()) {
        return sourced(named, &args);
    }
    let here = match req::forward_dir_of("agents-lib", "scripts/agents.lib.sh") {
        Ok(here) => here,
        Err(status) => return status,
    };
    let mut r = Resolver::new(named, here, Caller::from_env());
    let out = r.answer(&args);
    end(&r.err, out)
}

/// A function of the sourced file. A child can set nothing in its caller, so
/// stdout is the warnings said so far, one blank, then the answer; the
/// function takes the two apart.
fn sourced(named: Vec<u8>, args: &[Vec<u8>]) -> u8 {
    let here = env_nonempty("_agents_here").unwrap_or_default();
    let mut r = Resolver::new(named, here, Caller::from_env());
    r.said = s(&env_nonempty("_agents_said").unwrap_or_default()).split(',').filter(|w| !w.is_empty()).map(str::to_string).collect();
    let (out, status) = match args {
        [name] if name == b"agents_tier_names" => return req::emit(TIERS.as_bytes(), 0),
        // The split reads the caller's own declaration, never a policy file.
        [name, value, ..] if name == b"agents_split_harness" => (r.split_aloud(value).harness, 0),
        [name, rest @ ..] if name == b"resolve_tier" => match r.tier(rest) {
            Ok(out) => (out, 0),
            Err(status) => (Vec::new(), status),
        },
        _ => {
            r.say("usage: agentic-sdlc agents-lib resolve_tier [--model|--harness] <tier> [domain] | agents_tier_names | agents_split_harness <value>");
            return end(&r.err, Err(EX_USAGE));
        }
    };
    let _ = std::io::stderr().write_all(&r.err);
    req::emit(&cat(&[r.said.join(",").as_bytes(), b" ", &out]), status)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A resolver over a policy file of this text, its caller's words given.
    fn over(name: &str, text: &str, session: &str, unreachable: &str) -> Resolver {
        let file = std::env::temp_dir().join(format!("agents-{}-{name}.sh", std::process::id()));
        std::fs::write(&file, text).unwrap();
        let caller = Caller { session: session.into(), unreachable: unreachable.into(), quiet: Vec::new() };
        let mut r = Resolver::new(file.clone().into_os_string().into_vec(), Vec::new(), caller);
        r.load().unwrap();
        std::fs::remove_file(file).unwrap();
        r
    }

    fn asked(r: &mut Resolver, line: &str) -> Step<String> {
        let args: Vec<Vec<u8>> = line.split(' ').map(|w| w.as_bytes().to_vec()).collect();
        r.answer(&args).map(|out| s(&out))
    }

    #[test]
    fn the_walk_never_answers_the_author() {
        let policy = "AGENT_HARNESSES='far'\nAGENT_TIER_REVIEWER=one\nAGENT_TIER_REVIEWER_FALLBACK='far:two three'\n";
        let mut r = over("walk", policy, "one", "");
        assert_eq!(asked(&mut r, "--harness reviewer"), Ok("far\n".into()));
        let mut r = over("walk-dead", policy, "one", "two");
        assert_eq!(asked(&mut r, "--model reviewer"), Ok("three\n".into()));
        let mut r = over("walk-spent", policy, "one", "two three");
        assert_eq!(asked(&mut r, "--model reviewer"), Ok(String::new()));
        assert!(s(&r.err).contains("every reviewer candidate was skipped"));
    }

    #[test]
    fn only_a_declared_prefix_is_an_agent_harness() {
        let r = over("split", "AGENT_HARNESSES='far\n\tBad near'\n", "", "");
        assert_eq!(r.split(b"near:m:7"), Mapped { harness: b"near".to_vec(), model: b"m:7".to_vec() });
        for whole in [&b"local:7"[..], b"Bad:m", b"m", b":m"] {
            assert_eq!(r.split(whole), Mapped { harness: Vec::new(), model: whole.to_vec() });
        }
    }

    #[test]
    fn a_session_cap_is_compared_as_a_number_of_any_length() {
        let mut r = over("cap", "AGENT_WINDOW_SESSIONS=9\n", "", "");
        assert_eq!(asked(&mut r, "--session-cap 10"), Ok("9\n".into()));
        assert_eq!(asked(&mut r, "--session-cap 8"), Ok("8\n".into()));
        assert_eq!(asked(&mut r, "--session-cap 99999999999999999999999"), Ok("9\n".into()));
        assert_eq!(asked(&mut r, "--session-cap 08"), Err(EX_USAGE));
    }
}
