//! The commands a ported judge runs beside itself (PRD-18, T-120): git, and
//! the sh tools in the forward's own directory — the trace, the policy
//! reader, the stamp reader, the lens slicer and the vocabulary checker —
//! each run as the sh body ran it, in the C locale, with the forward's
//! `AGENTIC_SDLC_SCRIPT` taken out so a tool that forwards in turn names its
//! own file.

pub use crate::requirement::lines;
use crate::requirement::script_dir;
use std::ffi::OsStr;
use std::io::Write;
use std::os::unix::ffi::OsStrExt;
use std::path::PathBuf;
use std::process::{Command, Stdio};

/// What a command left: its exit status (`None` when it could not run or was
/// killed), its stdout and its stderr.
pub struct Ran {
    pub code: Option<i32>,
    pub out: Vec<u8>,
    pub err: Vec<u8>,
}

impl Ran {
    pub fn ok(&self) -> bool {
        self.code == Some(0)
    }
    /// The stdout as `$(…)` gives it: trailing newlines dropped.
    pub fn text(&self) -> Vec<u8> {
        let mut v = self.out.clone();
        while v.last() == Some(&b'\n') {
            v.pop();
        }
        v
    }
}

/// The path of a tool beside the forward.
pub fn tool(name: &str) -> PathBuf {
    let mut p = script_dir();
    p.push(b'/');
    p.extend_from_slice(name.as_bytes());
    PathBuf::from(OsStr::from_bytes(&p))
}

/// Whether a value is one or more ASCII digits.
pub fn digits(v: &[u8]) -> bool {
    !v.is_empty() && v.iter().all(u8::is_ascii_digit)
}

/// Bytes as text, for a message or an event field.
pub fn s(v: &[u8]) -> String {
    String::from_utf8_lossy(v).into_owned()
}

/// The commit a ref names here (`git rev-parse --verify --quiet <ref>^{commit}`).
pub fn commit(r: &[u8]) -> Option<Vec<u8>> {
    let mut spec = r.to_vec();
    spec.extend_from_slice(b"^{commit}");
    let out = git(&[b"rev-parse", b"--verify", b"--quiet", &spec]);
    out.ok().then(|| out.text())
}

/// Paths one a line, for the lens slicer's stdin.
pub fn paths_listing(paths: &[Vec<u8>]) -> Vec<u8> {
    let mut v = Vec::new();
    for p in paths {
        v.extend_from_slice(p);
        v.push(b'\n');
    }
    v
}

/// A command as a ported tool runs it: in the C locale, the forward's own
/// `AGENTIC_SDLC_SCRIPT` taken out.
pub fn command(program: &str) -> Command {
    let mut c = Command::new(program);
    c.env("LC_ALL", "C").env_remove("AGENTIC_SDLC_SCRIPT");
    c
}

/// A git command, its stderr kept from the caller's.
pub fn git(args: &[&[u8]]) -> Ran {
    let mut c = command("git");
    c.args(args.iter().map(|a| OsStr::from_bytes(a)));
    run(c, None)
}

/// A git command in the checkout the caller stands in, the
/// repository-selection variables a hook inherits scrubbed.
pub fn git_here(args: &[&[u8]]) -> Ran {
    let mut c = command("git");
    c.args(args.iter().map(|a| OsStr::from_bytes(a))).env_remove("GIT_DIR").env_remove("GIT_WORK_TREE");
    run(c, None)
}

/// A call of the forge's CLI, `input` on its stdin when given.
pub fn gh(args: &[&[u8]], input: Option<&[u8]>) -> Ran {
    let mut c = command("gh");
    c.args(args.iter().map(|a| OsStr::from_bytes(a)));
    run(c, input)
}

/// A program with `input` on its stdin, in the caller's checkout.
pub fn fed(program: &str, args: &[&[u8]], input: &[u8]) -> Ran {
    let mut c = command(program);
    c.args(args.iter().map(|a| OsStr::from_bytes(a)));
    run(c, Some(input))
}

/// `sh <file> <args…>`, a script named by its path.
pub fn sh_file(file: &std::path::Path, args: &[&[u8]]) -> Ran {
    let mut c = command("sh");
    c.arg(file).args(args.iter().map(|a| OsStr::from_bytes(a)));
    run(c, None)
}

/// The committer date of a commit, in UTC ISO seconds; empty when git gives
/// none.
pub fn committed_at(commit: &[u8]) -> Vec<u8> {
    committed_in(b".", commit)
}

/// The same, asked of the checkout at `dir`.
pub fn committed_in(dir: &[u8], commit: &[u8]) -> Vec<u8> {
    let mut c = command("git");
    c.arg("-C").arg(OsStr::from_bytes(dir));
    c.env("TZ", "UTC").args(["show", "-s", "--date=format-local:%Y-%m-%dT%H:%M:%SZ", "--format=%cd"]);
    c.arg(OsStr::from_bytes(commit));
    run(c, None).text()
}

/// `sh <tool beside the forward> <args…>`, `env` set for it.
fn beside(name: &str, args: &[&[u8]], env: &[(&str, &OsStr)]) -> Command {
    let mut c = command("sh");
    c.arg(tool(name)).args(args.iter().map(|a| OsStr::from_bytes(a)));
    for (k, v) in env {
        c.env(k, v);
    }
    c
}

/// A tool beside the forward, its stderr kept from the caller's, `input` on
/// its stdin when given.
pub fn sh(name: &str, args: &[&[u8]], env: &[(&str, &OsStr)], input: Option<&[u8]>) -> Ran {
    run(beside(name, args, env), input)
}

/// A tool beside the forward, its stdout kept and its stderr the caller's own.
pub fn sh_out(name: &str, args: &[&[u8]], env: &[(&str, &OsStr)]) -> Ran {
    match beside(name, args, env).stdin(Stdio::null()).stderr(Stdio::inherit()).output() {
        Ok(o) => Ran { code: o.status.code(), out: o.stdout, err: Vec::new() },
        Err(_) => Ran { code: None, out: Vec::new(), err: Vec::new() },
    }
}

/// A tool beside the forward, its stdout and stderr the caller's own.
pub fn sh_through(name: &str, args: &[&[u8]], env: &[(&str, &OsStr)]) {
    let _ = beside(name, args, env).stdin(Stdio::null()).status();
}

/// The changed paths from `from` to `to`, one per entry, as the sh tools
/// listed them: NULs turned into newlines and the empty lines dropped.
pub fn changed_paths(from: &[u8], to: &[u8]) -> Vec<Vec<u8>> {
    let r = git(&[b"-c", b"core.quotePath=false", b"diff", b"--name-only", b"-z", b"--no-renames", from, to]);
    r.out.split(|&c| c == 0 || c == b'\n').filter(|l| !l.is_empty()).map(<[u8]>::to_vec).collect()
}

/// Run a command to its end, its stdout and stderr kept, `input` on its stdin
/// when given.
pub fn run(mut c: Command, input: Option<&[u8]>) -> Ran {
    let none = || Ran { code: None, out: Vec::new(), err: Vec::new() };
    c.stdout(Stdio::piped()).stderr(Stdio::piped());
    c.stdin(if input.is_some() { Stdio::piped() } else { Stdio::null() });
    let Ok(mut child) = c.spawn() else { return none() };
    if let (Some(data), Some(mut stdin)) = (input, child.stdin.take()) {
        let _ = stdin.write_all(data);
    }
    match child.wait_with_output() {
        Ok(o) => Ran { code: o.status.code(), out: o.stdout, err: o.stderr },
        Err(_) => none(),
    }
}

/// The forge's answer for a PR's head commit, a `name=value` line per field:
/// `oid` and `committedDate`; empty when it gave none.
pub fn forge_head(pr: &str) -> Vec<u8> {
    const JQ: &str = ".headRefOid as $h\n\t\t| {oid: $h, committedDate: ((.commits // []) | map(select(.oid == $h)) | last | .committedDate // \"\")}\n\t\t| to_entries[] | \"\\(.key)=\\(.value | tostring | gsub(\"[\\r\\n]\"; \" \"))\"";
    let args = ["pr", "view", pr, "--json", "headRefOid,commits", "--jq", JQ];
    let r = gh(&args.map(str::as_bytes), None);
    if r.ok() { r.out } else { Vec::new() }
}

/// The value of the first `<name>=<value>` line of an answer; empty when it
/// holds none.
pub fn named(answer: &[u8], name: &str) -> Vec<u8> {
    let key = format!("{name}=");
    lines(answer).into_iter().find_map(|l| l.strip_prefix(key.as_bytes())).unwrap_or_default().to_vec()
}

/// `"<key>":"<value>"`'s value at its first occurrence in `line`, as awk's
/// `match(line, "\"key\":\"[^\"]*\"")` lifts it.
pub fn field<'a>(line: &'a [u8], key: &str) -> Option<&'a [u8]> {
    let pat = format!("\"{key}\":\"");
    let at = find(line, pat.as_bytes())?;
    let rest = &line[at + pat.len()..];
    let end = rest.iter().position(|&c| c == b'"')?;
    Some(&rest[..end])
}

/// The first index of `needle` in `hay`.
pub fn find(hay: &[u8], needle: &[u8]) -> Option<usize> {
    if needle.is_empty() {
        return Some(0);
    }
    hay.windows(needle.len()).position(|w| w == needle)
}

/// A ticket file's stamp, read THROUGH the stamp reader, so its lift, bound
/// and checker apply. The reader fetches an issue by number: a stand-in `gh`
/// in the caller's scratch hands it the file as the tracker's answer.
pub fn stamp_of_file(scratch: &std::path::Path, issue: &[u8], file: &[u8]) -> std::io::Result<Ran> {
    use std::os::unix::fs::PermissionsExt;
    let gh = scratch.join("gh");
    std::fs::write(&gh, "#!/bin/sh\nexec cat \"$STAMP_TICKET_FILE\"\n")?;
    std::fs::set_permissions(&gh, std::fs::Permissions::from_mode(0o700))?;
    let mut path = scratch.as_os_str().to_os_string();
    path.push(":");
    path.push(std::env::var_os("PATH").unwrap_or_default());
    Ok(sh("stamp.sh", &[issue], &[("PATH", &path), ("STAMP_TICKET_FILE", OsStr::from_bytes(file))], None))
}

/// An event line split at its data map: the envelope before `,"data":{`,
/// and the map from there on (empty when it carries none).
pub fn envelope(line: &[u8]) -> (&[u8], &[u8]) {
    match find(line, b",\"data\":{") {
        Some(d) => (&line[..d], &line[d..]),
        None => (line, b""),
    }
}

/// The trace's events of one kind on a pull request, each line's subject
/// matched on its envelope; `None` when the trace cannot be read.
pub fn pr_events(pr: &str, kind: &str) -> Option<Vec<Vec<u8>>> {
    let subject = format!("pr:#{pr}");
    let r = sh("trace.sh", &[b"show", subject.as_bytes(), b"--kind", kind.as_bytes()], &[], None);
    let want = format!("\"subject\":\"{subject}\"");
    r.ok().then(|| lines(&r.out).into_iter().filter(|l| find(envelope(l).0, want.as_bytes()).is_some()).map(<[u8]>::to_vec).collect())
}

/// The review areas a diff touched: each `(area, path)`.
pub type Hits = Vec<(Vec<u8>, Vec<u8>)>;

/// A review-areas listing (`lens-slice.sh --areas`): the roster, the lines
/// with no path, in order; and each `(area, path)` the diff touched.
pub fn areas(listing: &[u8]) -> (Vec<Vec<u8>>, Hits) {
    let mut roster = Vec::new();
    let mut hits = Vec::new();
    for l in lines(listing) {
        let mut f = l.split(|&c| c == b'\t');
        let a = f.next().unwrap_or_default().to_vec();
        let p = f.next().unwrap_or_default().to_vec();
        if p.is_empty() {
            roster.push(a);
        } else {
            hits.push((a, p));
        }
    }
    (roster, hits)
}

/// Whether a value is an ISO UTC second, `YYYY-MM-DDTHH:MM:SSZ`.
pub fn is_iso(v: &[u8]) -> bool {
    const SHAPE: &[u8] = b"dddd-dd-ddTdd:dd:ddZ";
    v.len() == SHAPE.len() && v.iter().zip(SHAPE).all(|(&c, &s)| if s == b'd' { c.is_ascii_digit() } else { c == s })
}

/// One stdout line, written as the sh tools' printf wrote it.
pub fn say_out(line: &[u8]) {
    let mut o = std::io::stdout().lock();
    let _ = o.write_all(line).and_then(|()| o.write_all(b"\n")).and_then(|()| o.flush());
}

/// One stderr line, as the sh tools' `echo … >&2` wrote it.
pub fn say_err(line: &[u8]) {
    crate::guards::say(&[line]);
}

/// A git command in the C locale, what it said on stderr passed on.
pub fn git_loud(args: &[&[u8]]) -> Ran {
    let ran = git(args);
    let _ = std::io::stderr().write_all(&ran.err);
    ran
}

/// A command on the caller's own streams and in the caller's locale, the
/// forward's name taken out of its environment.
pub fn through(program: &[u8], args: &[&[u8]]) -> Command {
    let mut c = Command::new(OsStr::from_bytes(program));
    c.args(args.iter().map(|a| OsStr::from_bytes(a))).env_remove("AGENTIC_SDLC_SCRIPT");
    c
}

/// Run a command to its end: its status as sh reports it, 127 or 126 with one
/// line on stderr when it cannot run.
pub fn status(c: &mut Command) -> u8 {
    match c.status() {
        Ok(st) => crate::stamp::code(st) as u8,
        Err(e) => {
            say_err(format!("{}: {e}", c.get_program().to_string_lossy()).as_bytes());
            if e.kind() == std::io::ErrorKind::NotFound { 127 } else { 126 }
        }
    }
}

/// A shell builtin's own refusal, which differs from one shell to the next
/// and names the tool's file and a line of it: `code`, run by sh as line
/// `line` of the forward's file. Its status.
pub fn shell_line(line: usize, code: &str, args: &[&[u8]]) -> u8 {
    let script = "\n".repeat(line - 1) + code;
    let mut c = through(b"sh", &[b"-c", script.as_bytes()]);
    c.arg(std::env::var_os("AGENTIC_SDLC_SCRIPT").unwrap_or_default());
    status(c.args(args.iter().map(|a| OsStr::from_bytes(a))))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_field_is_its_first_quoted_value() {
        let l = br#"{"ts":"2025-01-01T00:00:00Z","data":{"by":"operator","item":"A2-1"}}"#;
        assert_eq!(field(l, "by"), Some(&b"operator"[..]));
        assert_eq!(field(l, "head"), None);
        assert_eq!(field(br#""by":"open"#, "by"), None);
    }

    #[test]
    fn an_envelope_ends_where_the_data_map_starts() {
        let (e, m) = envelope(br#"{"kind":"x","data":{"axis":"2"}}"#);
        assert_eq!(e, br#"{"kind":"x""#);
        assert_eq!(m, br#","data":{"axis":"2"}}"#);
        assert_eq!(envelope(b"{}"), (&b"{}"[..], &b""[..]));
        assert_eq!(find(b"abc", b"c"), Some(2));
        assert_eq!(find(b"abc", b"d"), None);
    }

    #[test]
    fn the_areas_listing_splits_roster_from_hits() {
        let (roster, hits) = areas(b"security\t\npattern\t\npattern\tscripts/a.sh\n");
        assert_eq!(roster, vec![b"security".to_vec(), b"pattern".to_vec()]);
        assert_eq!(hits, vec![(b"pattern".to_vec(), b"scripts/a.sh".to_vec())]);
    }

    #[test]
    fn an_iso_second_is_the_whole_value() {
        assert!(is_iso(b"2025-01-01T00:00:00Z"));
        assert!(!is_iso(b"2025-01-01"));
        assert!(!is_iso(b"2025-01-01T00:00:00Z "));
        assert!(digits(b"0920") && !digits(b"") && !digits(b"9a"));
        assert_eq!(paths_listing(&[b"a".to_vec(), b"b".to_vec()]), b"a\nb\n");
    }
}
