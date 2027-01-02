//! What a spawning session hands its subagent on the opening lines of the
//! spawn prompt: the run its events join, `Trace-Run: <run id> [<parent run
//! id>]` (#474), and what the spawn served, `Trace-Spawn: tier=<tier>
//! domain=<domain|none> skill=<skill> ticket=<#N|T-<digits>|none>` (#583).
//!
//! One reader for the stop, which finds the prompt in the transcript, and for
//! the spawn guard, which finds it in the tool payload: the guard refuses
//! exactly the prompts whose stop would be `unattributed`. A line that does
//! not match exactly is no line. Each value is only ever a field on an event.

use super::{clip, id_ok, Hook};
use crate::requirement::{cat, chomp, path};
use crate::sibling::{digits, find, git_here};
use crate::trace::{factory_digits, is_agent_type, sh::run_id_in};
use std::io::{BufRead, BufReader};
use std::process::Stdio;

/// How much of a prompt either line is read from.
pub const PROMPT_BYTES: usize = 4096;
/// The prompt is written when the agent starts, ahead of everything it does.
const PROMPT_LINES: usize = 50;
/// Past any process id a host hands out.
const RUN_ID_MAX: usize = 64;
/// A domain or a skill, at most this long.
const WORD_MAX: usize = 32;

/// The four tiers the kit sizes work to (docs/capability-tiers.md).
const TIERS: [&[u8]; 4] = [b"planner", b"implementer", b"mechanical", b"reviewer"];

/// What a spawn served; with no `Trace-Spawn:` line, tier `unattributed`.
pub struct Served {
    pub tier: Vec<u8>,
    pub domain: Vec<u8>,
    pub skill: Vec<u8>,
    pub ticket: Vec<u8>,
}

impl Served {
    pub fn unattributed() -> Served {
        Served { tier: b"unattributed".to_vec(), domain: Vec::new(), skill: Vec::new(), ticket: Vec::new() }
    }
}

/// The opening of a transcript's first user record's prompt, as JSON-string
/// text; empty when there is none. One bounded read.
pub fn prompt_of(transcript: &[u8]) -> Vec<u8> {
    let Ok(file) = std::fs::File::open(path(transcript)) else { return Vec::new() };
    let mut from = BufReader::new(file);
    for _ in 0..PROMPT_LINES {
        let mut line = Vec::new();
        if !matches!(from.read_until(b'\n', &mut line), Ok(n) if n > 0) {
            break;
        }
        if !super::keyed(&line, "type").any(|v| v.starts_with(b"\"user\"")) {
            continue;
        }
        let line = chomp(line);
        let line = clip(&line, PROMPT_BYTES);
        // The message's own content, anchored on its role: one string, or
        // content blocks whose first is text.
        let after = |lead: &[u8]| find(line, lead).map(|i| line[i + lead.len()..].to_vec());
        return after(br#""role":"user","content":""#).or_else(|| after(br#""role":"user","content":[{"type":"text","text":""#)).unwrap_or_default();
    }
    Vec::new()
}

/// A line's text after `lead`, and the prompt past it: the line ends at the
/// string's next escape, which must be a newline, or at its close.
fn line_after<'a>(prompt: &'a [u8], lead: &[u8]) -> Option<(&'a [u8], &'a [u8])> {
    let rest = prompt.strip_prefix(lead)?;
    let end = rest.iter().position(|&c| c == b'\\' || c == b'"')?;
    let (line, after) = rest.split_at(end);
    match after.strip_prefix(br"\n") {
        Some(next) => Some((line, next)),
        None => after.starts_with(b"\"").then_some((line, b"")),
    }
}

impl Hook {
    /// The run and the parent a prompt's first line hands over, and the
    /// prompt past that line.
    fn run_line<'a>(&self, prompt: &'a [u8]) -> Option<(&'a [u8], &'a [u8], &'a [u8])> {
        let (line, rest) = line_after(prompt, b"Trace-Run: ")?;
        let ok = |id: &[u8]| !id.is_empty() && id.len() <= RUN_ID_MAX && run_id_in(&self.repo, id);
        let (run, parent) = match line.iter().position(|&c| c == b' ') {
            Some(i) => (&line[..i], Some(&line[i + 1..])),
            None => (line, None),
        };
        (parent.map_or(true, ok) && ok(run)).then(|| (run, parent.unwrap_or_default(), rest))
    }

    /// Carry the run the prompt hands over; whether one was, or the
    /// environment already named one, which wins.
    pub fn run_handed(&mut self, prompt: &[u8]) -> bool {
        if self.has_run() {
            return true;
        }
        let Some((run, parent, _)) = self.run_line(prompt) else { return false };
        self.carry(run.to_vec(), parent.to_vec());
        true
    }

    /// What the prompt says the spawn served: its second line under a
    /// well-formed run line, or its first when no run is handed.
    pub fn served(&self, prompt: &[u8]) -> Option<Served> {
        let prompt = self.run_line(prompt).map_or(prompt, |(_, _, rest)| rest);
        let (line, _) = line_after(prompt, b"Trace-Spawn: ")?;
        let parts: Vec<&[u8]> = line.split(|&c| c == b' ').collect();
        let [tier, domain, skill, ticket] = parts[..] else { return None };
        let (tier, domain) = (tier.strip_prefix(b"tier=")?, domain.strip_prefix(b"domain=")?);
        let (skill, ticket) = (skill.strip_prefix(b"skill=")?, ticket.strip_prefix(b"ticket=")?);
        if !TIERS.contains(&tier) || !is_word(domain) || !is_word(skill) || !is_ticket(ticket) {
            return None;
        }
        // `none` is a word of its own: it leaves the value empty.
        let some = |v: &[u8]| if v == b"none" { Vec::new() } else { v.to_vec() };
        Some(Served { tier: tier.to_vec(), domain: some(domain), skill: skill.to_vec(), ticket: some(ticket) })
    }

    /// Carry the run open on `session`'s stack in the checkout `dir` is in,
    /// when that checkout is this repository's (#421, #453, #472): none open
    /// there is no run, never the root checkout's. The trace reads the stack.
    /// Any other directory, and a run already named, leaves the trace's own
    /// answer. A relative `dir`, the empty one included, is under this
    /// process's own.
    pub fn run_open_in(&mut self, dir: &[u8], session: &[u8]) {
        if self.has_run() {
            return;
        }
        let here = || std::env::current_dir().map(|d| d.into_os_string().into_encoded_bytes()).unwrap_or_default();
        let dir = if dir.starts_with(b"/") { dir.to_vec() } else { cat(&[&here(), b"/", dir]) };
        let Some(common) = common_dir(&dir) else { return };
        if common_dir(&self.repo) != Some(common) {
            return;
        }
        let session = if id_ok(session) { cat(&[b"session=", session]) } else { Vec::new() };
        let mut args: Vec<&[u8]> = vec![b"stack", &dir];
        if !session.is_empty() {
            args.push(&session);
        }
        // An empty TRACE_SESSION is no session: a payload that names none reads
        // the checkout's own stack, never an inherited session's.
        let said = self.asking(&args).env("TRACE_SESSION", "").stderr(Stdio::inherit()).output().ok();
        let said = said.filter(|o| o.status.success()).map(|o| chomp(o.stdout)).unwrap_or_default();
        let mut named = said.split(|&c| c == b'\n').map(<[u8]>::to_vec);
        let run = named.next().unwrap_or_default();
        self.carry(run, named.next().unwrap_or_default());
    }
}

/// The transcript of the agent an event belongs to: the session's own when no
/// agent is named, else the subagent's, where the agent harness keeps it. None
/// for an agent that cannot be named, which never borrows its session's run.
pub fn agent_transcript(session: &[u8], agent: &[u8]) -> Option<Vec<u8>> {
    if session.is_empty() || agent.is_empty() {
        return Some(session.to_vec()).filter(|s| !s.is_empty());
    }
    let own = cat(&[b"/agent-", agent, b".jsonl"]);
    if !id_ok(agent) {
        return None;
    }
    if session.ends_with(&own) {
        return Some(session.to_vec());
    }
    session.strip_suffix(b".jsonl").map(|stem| cat(&[stem, b"/subagents", &own]))
}

/// Git's common directory for the checkout `dir` is in, whatever repository
/// the caller's environment selects.
pub fn common_dir(dir: &[u8]) -> Option<Vec<u8>> {
    let asked = git_here(&[b"-C", dir, b"rev-parse", b"--path-format=absolute", b"--git-common-dir"]);
    Some(asked.text()).filter(|d| asked.ok() && !d.is_empty())
}

/// `[a-z][a-z0-9-]*`, 32 characters at most.
fn is_word(v: &[u8]) -> bool {
    v.len() <= WORD_MAX && std::str::from_utf8(v).is_ok_and(is_agent_type)
}

/// `none`, `#<n>` of one to six digits with no leading zero, or a canonical
/// factory ticket id.
fn is_ticket(v: &[u8]) -> bool {
    if let Some(n) = v.strip_prefix(b"#") {
        return digits(n) && n.len() <= 6 && n[0] != b'0';
    }
    v == b"none" || v.strip_prefix(b"T-").and_then(|d| std::str::from_utf8(d).ok()).is_some_and(factory_digits)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read(line: &str) -> Option<Served> {
        let hook = Hook { here: Vec::new(), repo: env!("CARGO_MANIFEST_DIR").into(), json: Vec::new(), run: None, parent: None };
        hook.served(format!("Trace-Run: 20261007T104205Z-4242-0a1b2c3d\\n{line}\\nGo.\"").as_bytes())
    }

    // The suite's own check of the skills asks the sh library, which no hook
    // runs now: every line a skill spells is one the program reads.
    #[test]
    fn every_trace_spawn_line_a_skill_spells_is_read() {
        let skills = concat!(env!("CARGO_MANIFEST_DIR"), "/.agents/skills");
        let mut read_lines = 0;
        for skill in std::fs::read_dir(skills).unwrap().filter_map(|e| Some(e.ok()?.path())) {
            let text = std::fs::read_to_string(skill.join("SKILL.md")).unwrap_or_default();
            for rest in text.split("`Trace-Spawn: tier=").skip(1) {
                let line = format!("Trace-Spawn: tier={}", rest.split('`').next().unwrap());
                let filled = [("<tier>", "implementer"), ("<domain|none>", "none"), ("<#N|none>", "#587"), ("#<N>", "#587")];
                let filled = filled.iter().fold(line.clone(), |l, (mark, value)| l.replace(mark, value));
                let served = read(&filled).unwrap_or_else(|| panic!("not read: {line}"));
                assert_eq!(served.skill, skill.file_name().unwrap().as_encoded_bytes());
                read_lines += 1;
            }
        }
        assert!(read_lines >= 6, "{read_lines} lines found");
    }

    #[test]
    fn a_spawn_line_out_of_grammar_is_none() {
        assert!(read("Trace-Spawn: tier=implementer domain=none skill=implement ticket=T-128").is_some());
        for bad in ["tier=implementer skill=implement ticket=#587", "domain=none tier=implementer skill=implement ticket=#587", "tier=boss domain=none skill=implement ticket=#587", "tier=implementer domain=none skill=implement ticket=#0587"] {
            assert!(read(&format!("Trace-Spawn: {bad}")).is_none(), "{bad}");
        }
    }
}
