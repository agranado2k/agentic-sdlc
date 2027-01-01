//! `task` — start and inspect a task-local lifecycle contract (PRD-18,
//! T-129). The port of `scripts/task.sh`, whose file is now its forward; the
//! contract's grammar and routes are scripts/task.md. A contract is data and
//! is never run.
//!
//! The state is one file in the worktree's own git directory, written once by
//! `start` and read back by `status`. The catalogue is asked through
//! `catalogue.sh` beside the forward, and git runs in the C locale.

use crate::requirement::{self as req, can, cat, is_file, lines, path, physical};
use crate::sibling::{self, fed, git, git_loud, say_err};
use std::ffi::OsString;
use std::io::Write;
use std::os::unix::ffi::OsStringExt;
use std::os::unix::fs::PermissionsExt;

type Step<T> = Result<T, u8>;

/// `die`: one stderr line, the refusal's status.
fn die(parts: &[&[u8]]) -> u8 {
    say_err(&cat(&[b"task: ", &parts.concat()]));
    2
}

/// The records a contract holds at most once; `acceptance` repeats.
const ONCE: [&[u8]; 10] =
    [b"kind", b"size", b"scope", b"phases", b"endpoint", b"authorization", b"provenance", b"baseline", b"exception", b"consequence"];
const PHASES: [&[u8]; 10] = [
    b"specification",
    b"decomposition",
    b"investigation",
    b"analysis",
    b"artifact",
    b"implementation",
    b"technical-verification",
    b"review",
    b"acceptance-qa",
    b"delivery",
];

/// A contract's records as read, each `(field, value)`.
struct Contract<'a>(Vec<(&'a [u8], &'a [u8])>);

impl<'a> Contract<'a> {
    fn read(text: &'a [u8]) -> Step<Contract<'a>> {
        let mut rows = lines(text).into_iter();
        match rows.next() {
            None => return Err(die(&[b"missing task schema"])),
            Some(first) if first != b"task|1" => return Err(die(&[b"first record must be task|1"])),
            Some(_) => {}
        }
        let mut seen: Vec<(&[u8], &[u8])> = Vec::new();
        for line in rows {
            let Some(bar) = line.iter().position(|&c| c == b'|') else {
                return Err(die(&[b"malformed contract record: ", line]));
            };
            let (field, value) = (&line[..bar], &line[bar + 1..]);
            if value.is_empty() {
                return Err(die(&[b"empty ", field]));
            }
            if value.iter().any(|c| b"|\t".contains(c)) {
                return Err(die(&[b"unsupported ", field, b" value"]));
            }
            if field != b"acceptance" {
                if !ONCE.contains(&field) {
                    return Err(die(&[b"unknown contract field: ", field]));
                }
                if seen.iter().any(|(f, _)| *f == field) {
                    return Err(die(&[b"duplicate ", field]));
                }
            }
            seen.push((field, value));
        }
        Ok(Contract(seen))
    }

    /// A field's value, empty when the contract has none.
    fn get(&self, field: &[u8]) -> &'a [u8] {
        self.0.iter().find(|(f, _)| *f == field).map_or(b"", |(_, v)| v)
    }

    fn has_phase(&self, phase: &[u8]) -> bool {
        self.get(b"phases").split(|&c| c == b' ').any(|p| p == phase)
    }

    /// Refuse a contract whose records, or whose route, scripts/task.md does
    /// not list.
    fn admit(&self) -> Step<()> {
        for field in [&b"kind"[..], b"size", b"scope", b"acceptance", b"phases", b"endpoint", b"authorization", b"provenance"] {
            if self.get(field).is_empty() {
                return Err(die(&[b"missing ", field]));
            }
        }
        if !matches!(self.get(b"baseline"), b"" | b"preserve") {
            return Err(die(&[b"baseline must be preserve"]));
        }
        let closed: [(&[u8], &[&[u8]]); 3] = [
            (b"kind", &[b"implementation", b"investigation", b"read-only", b"report-only"]),
            (b"size", &[b"small", b"wave"]),
            (b"endpoint", &[b"reviewed-pr", b"tickets", b"artifact", b"local-worktree"]),
        ];
        for (field, words) in closed {
            if !words.contains(&self.get(field)) {
                return Err(die(&[b"unknown ", field, b": ", self.get(field)]));
            }
        }
        let excepted = |field| !self.get(field).is_empty();
        if self.get(b"endpoint") != b"local-worktree" && (excepted(b"exception") || excepted(b"consequence")) {
            return Err(die(&[b"exception and consequence are only valid for a local-worktree endpoint"]));
        }
        self.admit_phases()?;
        self.admit_route()
    }

    fn admit_phases(&self) -> Step<()> {
        let phases: Vec<&[u8]> = self.get(b"phases").split(|&c| c == b' ').collect();
        if phases.iter().any(|p| p.is_empty()) {
            return Err(die(&[b"phases must be single-space-separated tokens"]));
        }
        for (i, phase) in phases.iter().enumerate() {
            if !PHASES.contains(phase) {
                return Err(die(&[b"unknown phase: ", phase]));
            }
            if phases[..i].contains(phase) {
                return Err(die(&[b"duplicate phase: ", phase]));
            }
        }
        Ok(())
    }

    /// The route of the contract's kind and size: where it may end, the
    /// phases it needs, and those it may not name.
    fn admit_route(&self) -> Step<()> {
        let (kind, size, endpoint) = (self.get(b"kind"), self.get(b"size"), self.get(b"endpoint"));
        let ends_at = |want: &[u8], why: &[&[u8]]| if endpoint == want { Ok(()) } else { Err(die(why)) };
        match (kind, size) {
            (b"implementation", b"small") => match endpoint {
                b"reviewed-pr" => self.route(&[b"implementation", b"technical-verification", b"review", b"delivery"], &[]),
                b"local-worktree" => {
                    if self.get(b"exception").is_empty() || self.get(b"consequence").is_empty() {
                        return Err(die(&[b"local-worktree endpoint requires exception and consequence"]));
                    }
                    self.route(&[b"implementation", b"technical-verification"], &[b"delivery"])
                }
                _ => Err(die(&[b"small implementation endpoint must be reviewed-pr or local-worktree"])),
            },
            (b"implementation", _) => {
                ends_at(b"tickets", &[b"wave implementation endpoint must be tickets"])?;
                self.route(&[b"specification", b"decomposition"], &[b"implementation", b"delivery"])
            }
            (b"investigation", b"small") => {
                ends_at(b"artifact", &[b"investigation endpoint must be artifact"])?;
                self.route(&[b"investigation", b"artifact"], &[b"implementation", b"delivery"])
            }
            (b"investigation", _) => {
                ends_at(b"tickets", &[b"wave investigation endpoint must be tickets"])?;
                self.route(&[b"specification", b"decomposition"], &[b"investigation", b"implementation", b"delivery"])
            }
            (_, b"small") => {
                ends_at(b"artifact", &[kind, b" endpoint must be artifact"])?;
                self.route(&[b"analysis", b"artifact"], &[b"implementation", b"review", b"delivery"])
            }
            _ => Err(die(&[kind, b" cannot have wave size"])),
        }
    }

    fn route(&self, needed: &[&[u8]], forbidden: &[&[u8]]) -> Step<()> {
        let (kind, size) = (self.get(b"kind"), self.get(b"size"));
        if let Some(p) = needed.iter().find(|p| !self.has_phase(p)) {
            return Err(die(&[b"missing required phase for ", kind, b"/", size, b": ", p]));
        }
        if let Some(p) = forbidden.iter().find(|p| self.has_phase(p)) {
            return Err(die(&[b"phase ", p, b" is not permitted for ", kind, b"/", size]));
        }
        Ok(())
    }
}

/// A git command in the repository that must answer, its stdout as written.
fn answer(repository: &[u8], args: &[&[u8]], why: &[u8]) -> Step<Vec<u8>> {
    let ran = git_loud(&[&[&b"-C"[..], repository], args].concat());
    if ran.ok() {
        Ok(ran.out)
    } else {
        Err(die(&[why]))
    }
}

/// The identity of the catalogue's admission, as the one beside the forward
/// reports it.
fn catalogue_receipt(repository: &[u8]) -> Step<Vec<u8>> {
    let ran = sibling::sh("catalogue.sh", &[b"check", repository], &[], None);
    let said = cat(&[&req::chomp(cat(&[&ran.out, &ran.err])), b"\n"]);
    if !ran.ok() {
        let _ = std::io::stderr().write_all(&said);
        return Err(die(&[b"catalogue admission failed"]));
    }
    identity(&said, &[b"cannot hash the catalogue's admission"])
}

/// The git blob id of bytes held in memory.
fn identity(bytes: &[u8], why: &[&[u8]]) -> Step<Vec<u8>> {
    let ran = fed("git", &[b"hash-object", b"--stdin"], bytes);
    let _ = std::io::stderr().write_all(&ran.err);
    if ran.ok() {
        Ok(ran.text())
    } else {
        Err(die(why))
    }
}

fn branch_of(repository: &[u8]) -> Step<Vec<u8>> {
    let ran = git(&[b"-C", repository, b"symbolic-ref", b"--quiet", b"--short", b"HEAD"]);
    if ran.ok() {
        Ok(ran.text())
    } else {
        Err(die(&[b"task worktree has no branch"]))
    }
}

/// `status`: the state, when it is this worktree's, this branch's and the
/// catalogue's as it stands.
fn status(repository: &[u8], state: &[u8]) -> Step<u8> {
    if !is_file(state) {
        return Err(die(&[b"no task has started"]));
    }
    let Ok(text) = std::fs::read(path(state)) else { return Err(die(&[b"stored task state is malformed"])) };
    let stored = |key: &[u8]| lines(&text).into_iter().filter_map(|l| l.strip_prefix(key)).collect::<Vec<_>>().join(&b'\n');
    let (worktree, branch, catalogue) = (stored(b"worktree|"), stored(b"branch|"), stored(b"catalogue-receipt|"));
    if worktree.is_empty() || branch.is_empty() || catalogue.is_empty() {
        return Err(die(&[b"stored task state is malformed"]));
    }
    if worktree != repository {
        return Err(die(&[b"task belongs to worktree: ", &worktree]));
    }
    if branch != branch_of(repository)? {
        return Err(die(&[b"task belongs to branch: ", &branch]));
    }
    if catalogue != catalogue_receipt(repository)? {
        return Err(die(&[b"catalogue changed; start a new task contract"]));
    }
    Ok(req::emit(&text, 0))
}

/// The untracked files' receipt: one `untracked|<path>|<identity>` line each.
fn untracked_receipt(repository: &[u8]) -> Step<Vec<u8>> {
    let listed = answer(repository, &[b"-c", b"core.quotePath=true", b"ls-files", b"--others", b"--exclude-standard"], b"cannot list untracked baseline")?;
    let mut receipt = Vec::new();
    for name in lines(&listed) {
        if name.starts_with(b"\"") || name.contains(&b'|') {
            return Err(die(&[b"unsupported untracked path: ", name]));
        }
        let file = cat(&[repository, b"/", name]);
        if std::fs::symlink_metadata(path(&file)).is_ok_and(|m| m.is_symlink()) {
            return Err(die(&[b"unsupported untracked symlink: ", name]));
        }
        if !is_file(&file) {
            return Err(die(&[b"untracked path is not a file: ", name]));
        }
        let ran = git_loud(&[b"hash-object", b"--no-filters", b"--", &file]);
        if !ran.ok() {
            return Err(die(&[b"cannot hash untracked file: ", name]));
        }
        receipt.extend_from_slice(&cat(&[b"untracked|", name, b"|", &ran.text(), b"\n"]));
    }
    Ok(receipt)
}

/// The worktree's identity at the start, as the state's last seven records.
fn baseline(repository: &[u8], preserve: bool) -> Step<Vec<u8>> {
    let branch = branch_of(repository)?;
    if repository.contains(&b'|') {
        return Err(die(&[b"worktree path cannot contain a pipe"]));
    }
    let head = git(&[b"-C", repository, b"rev-parse", b"HEAD"]);
    if !head.ok() {
        return Err(die(&[b"task worktree has no HEAD commit"]));
    }
    let staged = answer(repository, &[b"diff", b"--cached", b"--binary", b"--no-ext-diff", b"HEAD", b"--"], b"cannot read staged baseline")?;
    let unstaged = answer(repository, &[b"diff", b"--binary", b"--no-ext-diff", b"--"], b"cannot read unstaged baseline")?;
    let index = identity(&staged, &[b"cannot hash staged baseline"])?;
    let worktree = identity(&unstaged, &[b"cannot hash unstaged baseline"])?;
    let untracked = identity(&untracked_receipt(repository)?, &[b"cannot hash untracked baseline"])?;
    let dirty = answer(repository, &[b"status", b"--porcelain", b"--untracked-files=all"], b"cannot read worktree status")?;
    if !dirty.is_empty() && !preserve {
        return Err(die(&[b"dirty baseline requires baseline|preserve; task start never resets or adopts prior work implicitly"]));
    }
    let catalogue = catalogue_receipt(repository)?;
    Ok(cat(&[
        &cat(&[b"worktree|", repository, b"\nbranch|", &branch, b"\nbaseline-head|", &head.text()]),
        &cat(&[b"\nbaseline-index|", &index, b"\nbaseline-worktree|", &worktree, b"\nbaseline-untracked|", &untracked]),
        &cat(&[b"\ncatalogue-receipt|", &catalogue, b"\n"]),
    ]))
}

/// The state file, readable by its owner alone, put in place whole.
fn write_state(dir: &[u8], state: &[u8], body: &[u8]) -> Step<()> {
    if std::fs::symlink_metadata(path(dir)).is_ok_and(|m| m.is_symlink()) {
        return Err(die(&[b"task state directory must not be a symlink: ", dir]));
    }
    if std::fs::create_dir_all(path(dir)).is_err() {
        return Err(die(&[b"cannot create task state directory: ", dir]));
    }
    let Ok((tmp, mut file)) = crate::trace::mktemp(path(dir), "task") else {
        return Err(die(&[b"cannot create temporary task state"]));
    };
    let written = file.set_permissions(std::fs::Permissions::from_mode(0o600)).and_then(|()| file.write_all(body));
    if written.and_then(|()| std::fs::rename(&tmp, path(state))).is_err() {
        let _ = std::fs::remove_file(&tmp);
        return Err(die(&[b"cannot write task state: ", state]));
    }
    Ok(())
}

/// `start`: the contract admitted, then the state written and announced.
fn start(repository: &[u8], dir: &[u8], state: &[u8], given: &[u8]) -> Step<u8> {
    if !is_file(given) {
        return Err(die(&[b"missing contract: ", given]));
    }
    if path(state).exists() {
        return Err(die(&[b"a task has already started in this worktree"]));
    }
    let Ok(mut text) = std::fs::read(path(given)) else { return Err(die(&[b"cannot snapshot task contract"])) };
    let contract = Contract::read(&text)?;
    contract.admit()?;
    let identity = baseline(repository, contract.get(b"baseline") == b"preserve")?;
    if !text.ends_with(b"\n") {
        text.push(b'\n');
    }
    write_state(dir, state, &cat(&[&text, &identity]))?;
    Ok(req::emit(b"started|1\n", 0))
}

fn entered(args: &[Vec<u8>]) -> Step<u8> {
    let (command, given) = match args {
        [command, given, ..] => (command.as_slice(), given),
        _ => return Err(die(&[b"usage: sh scripts/task.sh start REPOSITORY CONTRACT | status REPOSITORY"])),
    };
    let contract = match (command, &args[2..]) {
        (b"start", [contract]) => Some(contract),
        (b"start", _) => return Err(die(&[b"usage: sh scripts/task.sh start REPOSITORY CONTRACT"])),
        (b"status", []) => None,
        (b"status", _) => return Err(die(&[b"usage: sh scripts/task.sh status REPOSITORY"])),
        _ => return Err(die(&[b"unknown command: ", command])),
    };
    const X_OK: i32 = 1;
    let Some(repository) = physical(given).filter(|p| path(p).is_dir() && can(p, X_OK)) else {
        // It names none: the sh tool's failed `$(cd …)` had emptied the name.
        return Err(die(&[b"cannot open repository: "]));
    };
    let git_dir = git(&[b"-C", &repository, b"rev-parse", b"--path-format=absolute", b"--git-dir"]);
    if !git_dir.ok() {
        return Err(die(&[b"not a git repository: ", &repository]));
    }
    let dir = cat(&[&git_dir.text(), b"/agentic-sdlc"]);
    let state = cat(&[&dir, b"/task"]);
    match contract {
        Some(contract) => start(&repository, &dir, &state, contract),
        None => status(&repository, &state),
    }
}

/// `agentic-sdlc task start <repository> <contract> | status <repository>`,
/// its exit status.
pub fn run(args: &[OsString]) -> u8 {
    match req::forward_dir("task") {
        Ok(_) => entered(&args.iter().map(|a| a.clone().into_vec()).collect::<Vec<_>>()).unwrap_or_else(|code| code),
        Err(code) => code,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn contract(kind: &str, size: &str, phases: &str, endpoint: &str) -> String {
        format!("task|1\nkind|{kind}\nsize|{size}\nscope|s\nacceptance|a\nacceptance|b\nphases|{phases}\nendpoint|{endpoint}\nauthorization|o\nprovenance|T-1")
    }

    fn admitted(text: &str) -> Step<()> {
        Contract::read(text.as_bytes())?.admit()
    }

    #[test]
    fn each_route_is_admitted_at_its_own_endpoint_alone() {
        let routes = [
            ("implementation", "small", "implementation technical-verification review delivery", "reviewed-pr"),
            ("implementation", "wave", "specification decomposition", "tickets"),
            ("investigation", "small", "investigation artifact", "artifact"),
            ("investigation", "wave", "specification decomposition", "tickets"),
            ("read-only", "small", "analysis artifact", "artifact"),
            ("report-only", "small", "analysis artifact", "artifact"),
        ];
        for (kind, size, phases, endpoint) in routes {
            for end in ["reviewed-pr", "tickets", "artifact", "local-worktree"] {
                let want = if end == endpoint { Ok(()) } else { Err(2) };
                assert_eq!(admitted(&contract(kind, size, phases, end)), want, "{kind}/{size} at {end}");
            }
        }
        assert_eq!(admitted(&contract("read-only", "wave", "analysis artifact", "artifact")), Err(2));
    }

    #[test]
    fn a_record_repeats_only_for_acceptance() {
        let valid = contract("read-only", "small", "analysis artifact", "artifact");
        assert_eq!(admitted(&valid), Ok(()));
        for extra in ["scope|again", "colour|blue", "baseline|reset", "exception|why", "baseline|", "baseline|a\tb", "no pipe", ""] {
            assert_eq!(admitted(&format!("{valid}\n{extra}\n")), Err(2), "{extra}");
        }
    }
}
