//! Whether a gate's run of blocks stands, without reading the whole trace
//! again (factory ticket T-259, the kit's ADR-0069). A gate asks it on every
//! change it lets through, and the root guard judges every edit and command.
//!
//! The answer comes from a **reading mark**, the file `gate-mark` in the trace
//! directory: how far into each event file a reader got, and which runs stood
//! there. A call reads only what was appended since, so nothing a writer does
//! has to keep the mark: an older program's events are read like any other's.
//! The mark is derived from the events alone and holds no fact of its own.
//! One that is missing, damaged, of another format, or whose files are not
//! the trace's beginning is set aside, and the trace is read whole again.
//!
//! Two readers at once each replace the mark by rename. Either mark is true
//! of the events before its place, so the one that lands last loses nothing.
//! The mark only says whether a run stands: an escape counts its blocks in
//! the whole trace, never here.

use crate::gate;
use crate::sha256::{self, Sha256};
use std::collections::BTreeSet;
use std::fs;
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};

const MARK: &str = "gate-mark";
/// The format and the way events are folded into it: a change to either is a
/// new word, and an older mark is then set aside.
const FORMAT: &str = "gate-mark 1";
/// The bytes before a mark's place that are read again, to know them.
const TAIL: u64 = 512;

/// The gate and branch of each run of blocks that stands.
type Runs = BTreeSet<(String, String)>;

/// One event file: its bytes read, and what tells it from another.
#[derive(Clone, PartialEq)]
struct Seen {
    name: String,
    inode: u64,
    modified: (i64, i64),
    size: u64,
}

/// How far the trace was read: each file in name order, the last one to the
/// end of its last whole line, and the runs standing there.
#[derive(Clone, Default, PartialEq)]
struct Mark {
    files: Vec<Seen>,
    /// The hash of the last file's last bytes before the mark's place.
    tail: String,
    runs: Runs,
}

/// Whether the gate's run of blocks on the branch stands in the trace at
/// `trace`; an error when what must be read of it cannot be.
pub(crate) fn stands(trace: &Path, gate: &str, branch: &str) -> io::Result<bool> {
    let events = trace.join("events");
    // The mark first: one another call keeps in between would be ahead of the
    // sizes, and a mark ahead of the trace is set aside.
    let held = fs::read_to_string(trace.join(MARK)).ok().and_then(|text| parse(&text)).unwrap_or_default();
    let files = event_files(&events)?;
    let (mark, runs) = match read_on(&events, held.clone(), &files)? {
        Some(read) => read,
        None => read_on(&events, Mark::default(), &files)?.unwrap_or_default(),
    };
    if mark != held {
        // A mark that cannot be kept is read for again by the next call.
        let _ = keep(trace, &mark);
    }
    Ok(runs.contains(&(gate.to_string(), branch.to_string())))
}

/// The trace's event files as they stand now, in the order they were written.
fn event_files(events: &Path) -> io::Result<Vec<Seen>> {
    let seen = |path: &PathBuf| {
        let meta = fs::metadata(path)?;
        let name = path.file_name().and_then(|n| n.to_str()).filter(|_| meta.is_file());
        let name = name.ok_or_else(|| io::Error::other("an event file that cannot be read"))?.to_string();
        Ok(Seen { name, inode: meta.ino(), modified: (meta.mtime(), meta.mtime_nsec()), size: meta.size() })
    };
    gate::event_paths(events)?.iter().map(seen).collect()
}

/// The mark moved to the end of the files, and the runs standing there: the
/// mark's, and those of a last line still without its newline, which the mark
/// stops before. None when the mark's files are not where these begin.
fn read_on(events: &Path, mut mark: Mark, files: &[Seen]) -> io::Result<Option<(Mark, Runs)>> {
    let last = mark.files.len().saturating_sub(1);
    if mark.files.len() > files.len() || mark.files[..last] != files[..last] {
        return Ok(None);
    }
    let mut runs = mark.runs.clone();
    for (n, file) in files.iter().enumerate().skip(last) {
        let at = match mark.files.get(n) {
            Some(held) if held == file => continue,
            Some(held) if held.inode == file.inode && held.size < file.size => held.size,
            Some(_) => return Ok(None),
            None => 0,
        };
        let again = at.min(TAIL);
        let bytes = read_from(&events.join(&file.name), at - again, file.size - at + again)?;
        let again = again as usize;
        if at > 0 && bytes.get(..again).map(hash).as_ref() != Some(&mark.tail) {
            return Ok(None);
        }
        // Only the last file can still be written to in the middle of a line.
        let whole = if n + 1 < files.len() { bytes.len() } else { bytes.iter().rposition(|b| *b == b'\n').map_or(0, |i| i + 1).max(again) };
        fold(&mut mark.runs, &bytes[again..whole]);
        runs = mark.runs.clone();
        fold(&mut runs, &bytes[whole..]);
        mark.tail = hash(&bytes[whole.saturating_sub(TAIL as usize)..whole]);
        mark.files.truncate(n);
        mark.files.push(Seen { size: at - again as u64 + whole as u64, ..file.clone() });
    }
    Ok(Some((mark, runs)))
}

/// A file's bytes from one place, `len` of them or those it has.
fn read_from(path: &Path, at: u64, len: u64) -> io::Result<Vec<u8>> {
    let mut file = gate::open_events(path)?;
    file.seek(SeekFrom::Start(at))?;
    let mut bytes = Vec::new();
    file.take(len).read_to_end(&mut bytes)?;
    #[cfg(test)]
    tests::BYTES.with(|n| n.set(n.get() + bytes.len()));
    Ok(bytes)
}

/// The runs after more events: a block opens its gate's run on its branch, a
/// pass or an escape there ends it.
fn fold(runs: &mut Runs, lines: &[u8]) {
    for event in gate::gate_events(&String::from_utf8_lossy(lines)).flatten() {
        let Some(turn) = gate::turn(&event) else { continue };
        // No gate's call names a gate or a branch of any other character.
        if ![turn.gate, turn.branch].iter().all(|w| !w.is_empty() && w.bytes().all(|b| b.is_ascii_graphic())) {
            continue;
        }
        let run = (turn.gate.to_string(), turn.branch.to_string());
        match turn.block {
            Some(_) => runs.insert(run),
            None => runs.remove(&run),
        };
    }
}

fn hash(bytes: &[u8]) -> String {
    let mut sum = Sha256::new();
    sum.update(bytes);
    sha256::hex(&sum.finish())
}

/// The mark's text, its last line the hash of the lines above it.
fn write(mark: &Mark) -> String {
    let mut text = format!("{FORMAT}\ntail {}\n", mark.tail);
    for f in &mark.files {
        text += &format!("file {} {} {} {} {}\n", f.inode, f.modified.0, f.modified.1, f.size, f.name);
    }
    for (gate, branch) in &mark.runs {
        text += &format!("run {gate} {branch}\n");
    }
    let sum = hash(text.as_bytes());
    text + &format!("sum {sum}\n")
}

/// The mark a text holds; None for one damaged or of another format.
fn parse(text: &str) -> Option<Mark> {
    let (body, sum) = text.strip_suffix('\n')?.rsplit_once("\nsum ")?;
    let body = format!("{body}\n");
    if hash(body.as_bytes()) != sum {
        return None;
    }
    let mut lines = body.strip_prefix(FORMAT)?.strip_prefix('\n')?.lines();
    let mut mark = Mark { tail: lines.next()?.strip_prefix("tail ")?.to_string(), ..Mark::default() };
    for line in lines {
        if let Some(run) = line.strip_prefix("run ") {
            let (gate, branch) = run.split_once(' ')?;
            mark.runs.insert((gate.into(), branch.into()));
            continue;
        }
        let mut of = line.strip_prefix("file ")?.splitn(5, ' ');
        let mut next = || of.next();
        mark.files.push(Seen {
            inode: next()?.parse().ok()?,
            modified: (next()?.parse().ok()?, next()?.parse().ok()?),
            size: next()?.parse().ok()?,
            name: next()?.to_string(),
        });
    }
    Some(mark)
}

/// The mark written whole beside the events, then renamed into its place.
fn keep(trace: &Path, mark: &Mark) -> io::Result<()> {
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_nanos());
    let fresh: PathBuf = trace.join(format!("{MARK}.{}.{now}", std::process::id()));
    let mut file = fs::OpenOptions::new().write(true).create_new(true).open(&fresh)?;
    let kept = file.write_all(write(mark).as_bytes()).and_then(|()| fs::rename(&fresh, trace.join(MARK)));
    if kept.is_err() {
        let _ = fs::remove_file(&fresh);
    }
    kept
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::stamp::Scratch;

    thread_local!(pub(super) static BYTES: std::cell::Cell<usize> = const { std::cell::Cell::new(0) });

    fn event(id: &str, kind: &str, gate: &str, branch: &str) -> String {
        format!(r#"{{"v":1,"id":"{id}","kind":"{kind}","data":{{"gate":"{gate}","branch":"{branch}"}}}}"#) + "\n"
    }

    struct Trace(Scratch);

    impl Trace {
        fn new() -> Trace {
            let dir = Scratch::make("gate-standing").unwrap();
            fs::create_dir(dir.0.join("events")).unwrap();
            Trace(dir)
        }

        fn day(&self, day: &str) -> PathBuf {
            self.0 .0.join(format!("events/2026-12-{day}.jsonl"))
        }

        fn append(&self, day: &str, text: &str) {
            let mut file = fs::OpenOptions::new().create(true).append(true).open(self.day(day)).unwrap();
            file.write_all(text.as_bytes()).unwrap();
        }

        /// Whether the run of `g` on feat/x stands, and the event files
        /// opened to say so. Held to the whole trace's own answer.
        fn ask(&self) -> (bool, usize) {
            let before = gate::OPENED.with(std::cell::Cell::get);
            let said = stands(&self.0 .0, "g", "feat/x").unwrap();
            let opened = gate::OPENED.with(std::cell::Cell::get) - before;
            let whole = gate::trace_lines(&self.0 .0).unwrap();
            assert_eq!(said, !gate::run_in(&whole, "g", "feat/x").is_empty(), "not what the trace says");
            (said, opened)
        }

        fn mark(&self) -> PathBuf {
            self.0 .0.join(MARK)
        }
    }

    fn block(id: &str) -> String {
        event(id, "gate.block", "g", "feat/x")
    }

    fn pass(id: &str) -> String {
        event(id, "gate.pass", "g", "feat/x")
    }

    #[test]
    fn only_what_was_appended_is_read_whoever_appended_it() {
        let t = Trace::new();
        assert_eq!(t.ask(), (false, 0));
        t.append("01", &event("a", "gate.block", "h", "feat/x"));
        t.append("02", &event("b", "gate.block", "g", "feat/y"));
        assert_eq!(t.ask(), (false, 2));
        t.append("02", &block("c"));
        assert_eq!(t.ask(), (true, 1));
        assert_eq!(t.ask(), (true, 0));
        // A day ends between two calls: what it gained, then the new file.
        t.append("02", &pass("d"));
        t.append("03", &block("e"));
        assert_eq!(t.ask(), (true, 2));
        t.append("03", &event("f", "gate.escape", "g", "feat/x"));
        assert_eq!(t.ask(), (false, 1));
        assert!(stands(&t.0 .0, "h", "feat/x").unwrap() && stands(&t.0 .0, "g", "feat/y").unwrap());
    }

    #[test]
    fn the_newest_file_is_read_from_the_mark_and_not_from_its_start() {
        let t = Trace::new();
        t.append("01", &event("a", "tool.use", "", "").repeat(100));
        assert_eq!(t.ask(), (false, 1));
        let added = block("b");
        t.append("01", &added);
        let before = BYTES.with(std::cell::Cell::get);
        assert_eq!(t.ask(), (true, 1));
        assert_eq!(BYTES.with(std::cell::Cell::get) - before, TAIL as usize + added.len());
    }

    #[test]
    fn a_mark_that_is_missing_damaged_or_of_another_format_is_read_for_again() {
        let t = Trace::new();
        t.append("01", &block("a"));
        t.append("02", "{}\n");
        assert_eq!(t.ask(), (true, 2));
        let text = fs::read_to_string(t.mark()).unwrap();
        assert!(parse(&text).is_some());
        for end in 0..text.len() {
            assert!(parse(&text[..end]).is_none(), "cut at {end}");
        }
        let other = text.rsplit_once("sum ").unwrap().0.replace(FORMAT, "gate-mark 0");
        let other = format!("{other}sum {}\n", hash(other.as_bytes()));
        for bad in ["", "nonsense\n", &text[..text.len() / 2], &text.replace("run g", "run h"), &other] {
            fs::write(t.mark(), bad).unwrap();
            assert_eq!(t.ask(), (true, 2), "{bad}");
            assert_eq!(t.ask(), (true, 0), "kept again");
        }
        fs::remove_file(t.mark()).unwrap();
        assert_eq!(t.ask(), (true, 2));
    }

    #[test]
    fn an_older_mark_put_back_by_another_session_loses_no_event() {
        let t = Trace::new();
        t.append("01", &block("a"));
        assert_eq!(t.ask(), (true, 1));
        let older = fs::read(t.mark()).unwrap();
        t.append("01", &pass("b"));
        assert_eq!(t.ask(), (false, 1));
        fs::write(t.mark(), &older).unwrap();
        assert_eq!(t.ask(), (false, 1));
        t.append("02", &block("c"));
        fs::write(t.mark(), older).unwrap();
        assert_eq!(t.ask(), (true, 2));
    }

    #[test]
    fn a_trace_whose_beginning_changed_is_read_whole() {
        let t = Trace::new();
        for (day, text) in [("02", block("a")), ("03", pass("b")), ("04", "{}\n".into())] {
            t.append(day, &text);
        }
        assert_eq!(t.ask(), (false, 3));
        // The pass pruned with its day, and a day that comes before the rest.
        let pruned = fs::read(t.day("03")).unwrap();
        fs::remove_file(t.day("03")).unwrap();
        assert_eq!(t.ask(), (true, 2));
        t.append("01", "{}\n");
        assert_eq!(t.ask(), (true, 3));
        // An earlier day that grew, as an emit across midnight leaves it.
        fs::write(t.day("03"), pruned).unwrap();
        assert_eq!(t.ask(), (false, 4));
        t.append("03", &block("c"));
        assert_eq!(t.ask(), (true, 4));
        // The newest day gone; then another trace in this one's place.
        fs::remove_file(t.day("04")).unwrap();
        assert_eq!(t.ask(), (true, 3));
        fs::remove_dir_all(t.0 .0.join("events")).unwrap();
        fs::create_dir(t.0 .0.join("events")).unwrap();
        assert_eq!(t.ask(), (false, 0));
    }

    #[test]
    fn a_file_rewritten_in_place_is_read_whole() {
        let t = Trace::new();
        t.append("01", &block("a"));
        assert_eq!(t.ask(), (true, 1));
        // Longer than the mark's place, so its size alone says it only grew.
        fs::write(t.day("01"), pass("b") + &event("c", "tool.use", "", "") + "{}\n").unwrap();
        assert!(!t.ask().0);
        fs::write(t.day("01"), "{}\n").unwrap();
        assert!(!t.ask().0);
        // The same size again, at another time.
        fs::write(t.day("01"), block("a")).unwrap();
        assert!(t.ask().0);
        fs::write(t.day("01"), block("a").replace("block", "other")).unwrap();
        let later = std::time::SystemTime::now() + std::time::Duration::from_secs(5);
        fs::File::options().write(true).open(t.day("01")).unwrap().set_modified(later).unwrap();
        assert!(!t.ask().0);
    }

    #[test]
    fn a_file_put_in_the_newest_ones_place_is_read_whole() {
        let t = Trace::new();
        let filler = event("f", "tool.use", "", "").repeat(20);
        t.append("01", &(block("a") + &filler));
        assert_eq!(t.ask(), (true, 1));
        // Longer, and the same before the mark's place: only its inode tells.
        fs::write(t.day("other"), pass("aa") + &filler + "{}\n").unwrap();
        fs::rename(t.day("other"), t.day("01")).unwrap();
        assert!(!t.ask().0);
    }

    #[test]
    fn a_run_no_gate_can_name_is_left_out_of_the_mark() {
        let t = Trace::new();
        t.append("01", &event("a", "gate.block", "g", "x\\ny"));
        assert_eq!(t.ask(), (false, 1));
        assert_eq!(t.ask(), (false, 0));
    }

    #[test]
    fn a_line_without_its_newline_is_judged_and_read_again_once_whole() {
        let t = Trace::new();
        t.append("01", "{}\n");
        assert_eq!(t.ask(), (false, 1));
        let line = block("a");
        let (head, rest) = line.split_at(40);
        t.append("01", head);
        assert_eq!(t.ask(), (false, 1));
        t.append("01", rest.trim_end());
        assert_eq!(t.ask(), (true, 1));
        t.append("01", "\n");
        assert_eq!(t.ask(), (true, 1));
        assert_eq!(t.ask(), (true, 0));
        t.append("01", head);
        t.append("02", &pass("b"));
        assert_eq!(t.ask(), (false, 2));
        assert_eq!(t.ask(), (false, 0));
    }

    #[test]
    fn a_trace_read_in_part_is_no_answer_and_keeps_no_mark() {
        let t = Trace::new();
        t.append("02", &block("a"));
        assert!(t.ask().0);
        let held = fs::read(t.mark()).unwrap();
        // A directory named as an event file cannot be read, by root either.
        for day in ["01", "03"] {
            fs::create_dir(t.day(day)).unwrap();
            assert!(stands(&t.0 .0, "g", "feat/x").is_err());
            assert_eq!(fs::read(t.mark()).unwrap(), held);
            fs::remove_dir(t.day(day)).unwrap();
        }
        assert_eq!(t.ask(), (true, 0));
        let absent = t.0 .0.join("absent");
        assert!(stands(&absent, "g", "feat/x").is_err() && !absent.exists());
    }

    #[test]
    fn readers_at_once_each_answer_right_and_leave_a_whole_mark() {
        let t = Trace::new();
        let trace = &t.0 .0;
        std::thread::scope(|s| {
            for n in 0..4 {
                let t = &t;
                s.spawn(move || {
                    let branch = format!("feat/{n}");
                    for turn in 0..40 {
                        let (kind, want) = if turn % 2 == 0 { ("gate.block", true) } else { ("gate.pass", false) };
                        t.append("01", &event("a", kind, "g", &branch));
                        assert_eq!(stands(trace, "g", &branch).unwrap(), want, "{branch} {turn}");
                    }
                });
            }
        });
        assert!(parse(&fs::read_to_string(t.mark()).unwrap()).is_some());
        assert_eq!(fs::read_dir(trace).unwrap().count(), 2, "only the events and the mark are left");
    }
}
