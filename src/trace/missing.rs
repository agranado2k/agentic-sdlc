//! Which of a window's spawns and sessions carry no usage (PRD-21, T-147,
//! T-251; `docs/specs/reliability.md`, "The cost summary's missing usage").
//!
//! A sub-agent's `agent.stop` and a session's `session.usage` name their own
//! subject. A `spawn` does not name the sub-agent it started, so the spawns
//! that recorded no ending are counted run by run: those in-session beyond
//! the sub-agents that stopped in the run, those dispatched beyond the
//! worker's own session there. The trace does not say which of a short run's
//! spawns they are, so every one is marked.

use super::read::{data, envelope, lines_of, lossy, tr_num, tr_str};
use super::record::dstr;
use super::sh::Sh;
use std::collections::{HashMap, HashSet};

/// An event's place in the window: its file, then its line.
type Place = (usize, usize);

pub struct Missing {
    /// The spawns and sessions counted, those with no usage among them.
    pub units: usize,
    pub count: usize,
    /// The events that should have carried the usage.
    marked: HashSet<Place>,
}

impl Missing {
    pub fn marks(&self, file: usize, line: usize) -> bool {
        self.marked.contains(&(file, line))
    }

    fn add(&mut self, n: usize, events: &[Place]) {
        self.units += n;
        self.count += n;
        self.marked.extend(events);
    }
}

/// A sub-agent or session that wrote a usage event.
#[derive(Default)]
struct Ended {
    read: bool,
    events: Vec<Place>,
}

/// A session that started, and whether its last word is an end. One started
/// in a dispatched spawn's run is that spawn's worker, counted as the spawn.
#[derive(Default)]
struct Started {
    ended: bool,
    events: Vec<Place>,
}

/// A run's spawns of one sort. Each event is kept but one holding its own
/// tokens, which is its usage.
#[derive(Default)]
struct Spawns {
    n: usize,
    read: usize,
    events: Vec<Place>,
}

impl Spawns {
    /// Of these spawns, those no usage event answers for though tokens on
    /// their own `spawn` or `spawn.end` do, and those nothing answers for.
    /// One may have both, so `answered` and the tokens are never added up.
    fn left(&self, answered: usize, ends_read: usize) -> (usize, usize) {
        let answered = answered.min(self.n);
        let read = (self.read + ends_read).clamp(answered, self.n);
        (read - answered, self.n - read)
    }
}

/// What one run recorded of the spawns in it.
#[derive(Default)]
struct Run {
    in_session: Spawns,
    dispatched: Spawns,
    ends: Vec<Place>,
    ends_read: usize,
    stopped: HashSet<Vec<u8>>,
    sessions: HashSet<Vec<u8>>,
    started: Vec<Vec<u8>>,
}

pub fn count(sh: &Sh, files: &[String]) -> Missing {
    let mut ended: HashMap<Vec<u8>, Ended> = HashMap::new();
    let mut started: HashMap<Vec<u8>, Started> = HashMap::new();
    let mut runs: HashMap<Vec<u8>, Run> = HashMap::new();
    for (f, file) in files.iter().enumerate() {
        for (l, line) in lines_of(file).iter().enumerate() {
            let env = envelope(line);
            let kind = tr_str(env, "kind");
            if !(kind.starts_with(b"spawn") || kind.starts_with(b"session.") || kind == b"agent.stop") {
                continue;
            }
            let at = (f, l);
            let has_tokens = sh.tables.tokens.split(' ').any(|t| !tr_num(env, t).is_empty());
            let subject = tr_str(env, "subject");
            // An event with no subject is a unit of its own.
            let unit = if subject.is_empty() { tr_str(env, "id") } else { subject.clone() };
            let run = runs.entry(tr_str(env, "run")).or_default();
            match kind.as_slice() {
                b"agent.stop" | b"session.usage" => {
                    if kind == b"agent.stop" { &mut run.stopped } else { &mut run.sessions }.insert(unit.clone());
                    let e = ended.entry(unit).or_default();
                    // `last_msg`, carried forward when nothing is new since a
                    // message an earlier event counted, is a usage read too.
                    e.read |= has_tokens || !dstr(data(line), "last_msg").is_empty();
                    e.events.push(at);
                }
                b"session.start" if !subject.is_empty() => {
                    run.started.push(unit.clone());
                    let s = started.entry(unit).or_default();
                    s.ended = false;
                    s.events.push(at);
                }
                b"session.end" => {
                    if let Some(s) = started.get_mut(&unit) {
                        s.ended = true;
                    }
                }
                b"spawn" => {
                    let spawns = match tr_str(env, "outcome").as_slice() {
                        // Never started, or a cascade's verdict on a rung
                        // whose spawn has its own event.
                        b"refused" | b"passed" | b"escalated" | b"failed" => continue,
                        b"dispatched" => &mut run.dispatched,
                        _ => &mut run.in_session,
                    };
                    spawns.n += 1;
                    if has_tokens {
                        spawns.read += 1;
                    } else {
                        spawns.events.push(at);
                    }
                }
                b"spawn.end" if has_tokens => run.ends_read += 1,
                b"spawn.end" => run.ends.push(at),
                _ => {}
            }
        }
    }

    let mut missing = Missing { units: 0, count: 0, marked: HashSet::new() };
    for e in ended.values() {
        if e.read {
            missing.units += 1;
        } else {
            missing.add(1, &e.events);
        }
    }
    for worker in runs.values().filter(|r| r.dispatched.n > 0).flat_map(|r| &r.started) {
        started.remove(worker);
    }
    for (subject, s) in &started {
        let id = subject.strip_prefix(b"session:").unwrap_or(subject);
        if !ended.contains_key(subject) && (s.ended || !sh.session_open(&lossy(id))) {
            missing.add(1, &s.events);
        }
    }
    for (id, run) in &runs {
        // A dispatched spawn's `spawn.end` is its worker's own.
        let its_own = run.ends_read.min(run.dispatched.n);
        let sorts = [
            (&run.dispatched, run.dispatched.left(run.sessions.len(), its_own)),
            (&run.in_session, run.in_session.left(run.stopped.len(), run.ends_read - its_own)),
        ];
        missing.units += sorts.iter().map(|(_, (read, _))| read).sum::<usize>();
        let short = sorts.iter().any(|(_, (_, short))| *short > 0);
        if !short || sh.run_open(&lossy(id)) {
            continue;
        }
        missing.add(0, &run.ends);
        for (spawns, (_, short)) in sorts {
            if short > 0 {
                missing.add(short, &spawns.events);
            }
        }
    }
    missing
}
