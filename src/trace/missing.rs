//! Which of a window's spawns and sessions carry no usage (PRD-21, T-147,
//! T-251; `docs/specs/reliability.md`, "The cost summary's missing usage").
//!
//! A sub-agent's `agent.stop` and a session's `session.usage` name their own
//! subject. A `spawn` does not name the sub-agent it started, so the spawns
//! that recorded no ending are counted run by run: those in-session beyond
//! the sub-agents that stopped in the run, those dispatched beyond the
//! sessions in the run opened for the worker, which their subject names. The
//! trace does not say which of a short run's spawns they are, so every one is
//! marked.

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
/// in the run a dispatched spawn opened, with no usage, is counted as the spawn.
#[derive(Default)]
struct Started {
    ended: bool,
    events: Vec<Place>,
}

/// A run's spawns of one sort: the events holding no tokens, and how many of
/// its `spawn` and of its `spawn.end` hold the usage themselves.
#[derive(Default)]
struct Spawns {
    n: usize,
    read: usize,
    ends_read: usize,
    events: Vec<Place>,
}

impl Spawns {
    /// Of these spawns, those no usage event answers for though tokens on
    /// their own `spawn` or `spawn.end` do, and those nothing answers for.
    /// One may have several of these and nothing pairs them, so the most
    /// numerous counts and they are never added up.
    fn left(&self, answered: usize) -> (usize, usize) {
        let answered = answered.min(self.n);
        let read = self.read.max(self.ends_read).clamp(answered, self.n);
        (read - answered, self.n - read)
    }
}

/// What one run recorded of the spawns in it.
#[derive(Default)]
struct Run {
    in_session: Spawns,
    dispatched: Spawns,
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
            let run_id = tr_str(env, "run");
            // The agent dispatcher's two events are in the run it was called
            // from, and their subject is the run it opened for the worker.
            let worker_run = subject.strip_prefix(b"run:").map(<[u8]>::to_vec);
            match kind.as_slice() {
                b"agent.stop" | b"session.usage" => {
                    let run = runs.entry(run_id).or_default();
                    if kind == b"agent.stop" { &mut run.stopped } else { &mut run.sessions }.insert(unit.clone());
                    let e = ended.entry(unit).or_default();
                    // `last_msg`, carried forward when nothing is new since a
                    // message an earlier event counted, is a usage read too.
                    e.read |= has_tokens || !dstr(data(line), "last_msg").is_empty();
                    e.events.push(at);
                }
                b"session.start" if !subject.is_empty() => {
                    runs.entry(run_id).or_default().started.push(unit.clone());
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
                    let spawns = match (tr_str(env, "outcome").as_slice(), worker_run) {
                        // Never started, or a cascade's verdict on a rung
                        // whose spawn has its own event.
                        (b"refused" | b"passed" | b"escalated" | b"failed", _) => continue,
                        (b"dispatched", Some(worker)) => &mut runs.entry(worker).or_default().dispatched,
                        // A skill's record of a dispatch the agent dispatcher
                        // recorded too.
                        (b"dispatched", None) => continue,
                        _ => &mut runs.entry(run_id).or_default().in_session,
                    };
                    spawns.n += 1;
                    if has_tokens {
                        spawns.read += 1;
                    } else {
                        spawns.events.push(at);
                    }
                }
                b"spawn.end" => {
                    let spawns = match worker_run {
                        Some(worker) => &mut runs.entry(worker).or_default().dispatched,
                        None => &mut runs.entry(run_id).or_default().in_session,
                    };
                    if has_tokens {
                        spawns.ends_read += 1;
                    } else {
                        spawns.events.push(at);
                    }
                }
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
        for (spawns, answered) in [(&run.dispatched, run.sessions.len()), (&run.in_session, run.stopped.len())] {
            let (read, short) = spawns.left(answered);
            missing.units += read;
            if short > 0 && !sh.run_open(&lossy(id)) {
                missing.add(short, &spawns.events);
            }
        }
    }
    missing
}
