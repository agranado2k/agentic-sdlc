//! The requirement grammar the ported coverage check and check-table reader
//! read (PRD-18, T-115): a PRD's requirement lines, a ticket's `Covers:`
//! value and the bounded id, and the markdown fence. The same grammar as
//! `scripts/requirement.lib.sh`, which stays sh for its remaining sh callers
//! until its own port (docs/specs/port.md, rulings 1 and 3); the two ported
//! tools still refuse when the library is missing beside them, as they did
//! when they sourced it, so a consumer's copy keeps its one contract.
//!
//! Everything here works on bytes, as the sh tools did under `LC_ALL=C`.

use std::ffi::OsStr;
use std::os::unix::ffi::OsStrExt;
use std::io::Write;
use std::path::Path;
use std::process::Stdio;

/// The area at most this many characters, the number at most `NUM_MAX` digits.
pub const AREA_MAX: usize = 32;
pub const NUM_MAX: usize = 6;

fn is_area_tail(c: u8) -> bool {
    c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-'
}

/// `[a-z][a-z0-9-]*`, whole.
fn is_area(s: &[u8]) -> bool {
    matches!(s.first(), Some(c) if c.is_ascii_lowercase()) && s[1..].iter().all(|&c| is_area_tail(c))
}

/// `R[1-9][0-9]*`, whole.
fn is_prd_num(s: &[u8]) -> bool {
    s.len() >= 2 && s[0] == b'R' && (b'1'..=b'9').contains(&s[1]) && s[2..].iter().all(u8::is_ascii_digit)
}

/// `(<area>/)?R<n>` whole, unbounded: the id shape of a PRD line and a row.
fn split_id(s: &[u8]) -> Option<(&[u8], &[u8])> {
    let (area, num) = match s.iter().position(|&c| c == b'/') {
        Some(i) => (&s[..i], &s[i + 1..]),
        None => (&s[..0], s),
    };
    let area_ok = area.is_empty() && !s.contains(&b'/') || is_area(area);
    (area_ok && is_prd_num(num)).then(|| (area, &num[1..]))
}

/// A bounded area, whole, as a PRD's `Area:` line names one.
pub fn is_bounded_area(s: &[u8]) -> bool {
    is_area(s) && s.len() <= AREA_MAX
}

/// A bounded requirement id, whole: the area at most `AREA_MAX` characters,
/// the number at most `NUM_MAX` digits.
pub fn is_bounded_id(s: &[u8]) -> bool {
    split_id(s).is_some_and(|(a, n)| a.len() <= AREA_MAX && n.len() <= NUM_MAX)
}

/// The lines of a text as awk reads its records: split on newline, a last
/// line without one still a line, and no line after a final newline.
pub fn lines(text: &[u8]) -> Vec<&[u8]> {
    if text.is_empty() {
        return Vec::new();
    }
    let body = text.strip_suffix(b"\n").unwrap_or(text);
    body.split(|&c| c == b'\n').collect()
}

/// A PRD body's requirement ids, in order, each once, bounded (`req_prd_ids`).
pub fn prd_ids(text: &[u8]) -> Vec<Vec<u8>> {
    let mut out: Vec<Vec<u8>> = Vec::new();
    for line in lines(text) {
        let line = line.strip_suffix(b"\r").unwrap_or(line);
        let Some(dot) = line.iter().position(|&c| c == b'.') else { continue };
        if !matches!(line.get(dot + 1), None | Some(b' ')) {
            continue;
        }
        let id = &line[..dot];
        let Some((area, num)) = split_id(id) else { continue };
        if area.len() > AREA_MAX || num.len() > NUM_MAX {
            continue;
        }
        if !out.iter().any(|r| r == id) {
            out.push(id.to_vec());
        }
    }
    out
}

/// A ticket's `Covers:` value, trimmed: its ids, or none for
/// `none (prefactor|open-issue|release)`; `None` for any other value
/// (`req_covers_ids`).
pub fn covers_ids(value: &[u8]) -> Option<Vec<Vec<u8>>> {
    if [&b"none (prefactor)"[..], b"none (open-issue)", b"none (release)"].contains(&value) {
        return Some(Vec::new());
    }
    let mut ids = Vec::new();
    for piece in value.split(|&c| c == b',') {
        let id = trim_with(piece, |c| c == b' ');
        if !is_bounded_id(id) {
            return None;
        }
        ids.push(id.to_vec());
    }
    Some(ids)
}

/// The value of a `Covers:` line: the key and its blanks dropped, and the
/// line's trailing blanks (sed's `[[:space:]]`).
pub fn covers_value(line: &[u8]) -> &[u8] {
    let rest = line.strip_prefix(b"Covers:").unwrap_or(line);
    trim_with(rest, is_space)
}

/// The parts joined into one byte string.
pub fn cat(parts: &[&[u8]]) -> Vec<u8> {
    parts.concat()
}

/// Bytes as an argument or a path for a child process.
pub fn os(b: &[u8]) -> &OsStr {
    OsStr::from_bytes(b)
}

/// The sh tools' `$(…)`: every trailing newline dropped.
pub fn chomp(mut v: Vec<u8>) -> Vec<u8> {
    while v.last() == Some(&b'\n') {
        v.pop();
    }
    v
}

/// An environment variable's bytes, `None` when it is unset or empty: the
/// sh tools' `[ -n "${NAME:-}" ]`.
pub fn env_nonempty(name: &str) -> Option<Vec<u8>> {
    use std::os::unix::ffi::OsStringExt;
    std::env::var_os(name).map(std::ffi::OsString::into_vec).filter(|v| !v.is_empty())
}

/// `[ \t]`: a blank, as awk's and sed's bracket reads it.
pub fn is_blank(c: u8) -> bool {
    c == b' ' || c == b'\t'
}

/// `[[:space:]]` in the C locale.
pub fn is_space(c: u8) -> bool {
    matches!(c, b' ' | b'\t' | b'\n' | 0x0b | 0x0c | b'\r')
}

pub fn trim_with(s: &[u8], blank: impl Fn(u8) -> bool) -> &[u8] {
    let start = s.iter().position(|&c| !blank(c)).unwrap_or(s.len());
    let end = s.iter().rposition(|&c| !blank(c)).map_or(start, |i| i + 1);
    &s[start..end.max(start)]
}

/// The run of fence characters a line opens with once its indent is dropped.
fn fence_run(line: &[u8]) -> &[u8] {
    let s = trim_start(line, is_blank);
    let Some(&c) = s.first() else { return s };
    let n = s.iter().take_while(|&&d| d == c).count();
    &s[..n]
}

pub fn trim_start(s: &[u8], blank: impl Fn(u8) -> bool) -> &[u8] {
    &s[s.iter().position(|&c| !blank(c)).unwrap_or(s.len())..]
}

/// The string value a hook payload holds for `key`, as `cut` ends it: the last
/// `"key": "…"` on the first line that holds one. The key is matched with its
/// quotes and after a `{`, a `,` or a blank, so `transcript_path` never reads
/// `agent_transcript_path`, and a key quoted inside a string value, escaped,
/// never answers. `cut` takes what follows the opening quote.
pub fn keyed_string<'a>(text: &'a [u8], key: &str, cut: impl Fn(&'a [u8]) -> Option<&'a [u8]>) -> Option<&'a [u8]> {
    let quoted = format!("\"{key}\"");
    let on_line = |l: &'a [u8]| {
        (1..l.len()).rev().find_map(|i| {
            if !(matches!(l[i - 1], b'{' | b',') || is_space(l[i - 1])) {
                return None;
            }
            let rest = trim_start(l[i..].strip_prefix(quoted.as_bytes())?, is_space).strip_prefix(b":")?;
            cut(trim_start(rest, is_space).strip_prefix(b"\"")?)
        })
    };
    lines(text).into_iter().find_map(on_line)
}

pub fn trim_end(s: &[u8], blank: impl Fn(u8) -> bool) -> &[u8] {
    &s[..s.iter().rposition(|&c| !blank(c)).map_or(0, |i| i + 1)]
}

/// `^[ \t]*(```|~~~)`.
fn opens_fence(line: &[u8]) -> bool {
    let s = trim_start(line, is_blank);
    s.starts_with(b"```") || s.starts_with(b"~~~")
}

/// `^[ \t]*(```+|~~~+)[ \t\r]*$`.
fn closes_fence(line: &[u8]) -> bool {
    let run = fence_run(line);
    let s = trim_start(line, is_blank);
    matches!(run.first(), Some(b'`') | Some(b'~'))
        && s[run.len()..].iter().all(|&c| c == b' ' || c == b'\t' || c == b'\r')
}

/// The lines outside every fence, the fence lines dropped (`fence_strip`):
/// CommonMark's pairing, a fence left open running to the end.
pub fn fence_strip(lines: &[&[u8]]) -> Vec<Vec<u8>> {
    let mut fence: Option<Vec<u8>> = None;
    let mut out = Vec::new();
    for &line in lines {
        match &fence {
            None if opens_fence(line) => fence = Some(fence_run(line).to_vec()),
            None => out.push(line.to_vec()),
            Some(open) => {
                if closes_fence(line) {
                    let run = fence_run(line);
                    if run[0] == open[0] && run.len() >= open.len() {
                        fence = None;
                    }
                }
            }
        }
    }
    out
}

/// A PRD's or a living spec's lines for a requirement, `<id>.` opening each
/// outside every fence, in order.
fn requirement_lines(text: &[u8], id: &[u8]) -> impl Iterator<Item = Vec<u8>> {
    let head = cat(&[id, b"."]);
    let carries = move |l: &Vec<u8>| l.strip_prefix(&head[..]).is_some_and(|r| r.first().map_or(true, |&c| b" \t\r".contains(&c)));
    fence_strip(&lines(text)).into_iter().filter(carries)
}

/// A living spec's line for a requirement; the first, `None` when there is
/// none.
pub fn spec_line(spec: &[u8], id: &[u8]) -> Option<Vec<u8>> {
    requirement_lines(spec, id).next()
}

/// A plain id's line, which is unique only with its PRD: the PRD's own. The
/// living spec of each area the PRD names, which `spec_of` reads, may hold
/// another PRD's requirement under the same number, or this one amended; so
/// where the texts differ, and where the PRD has no such line, there is none.
/// Nor is there one where an `Area:` line is not one bounded area: the living
/// spec it means cannot be asked.
pub fn plain_line(prd: &[u8], id: &[u8], spec_of: impl Fn(&[u8]) -> Vec<u8>) -> Option<Vec<u8>> {
    let mut found: Vec<Vec<u8>> = requirement_lines(prd, id).collect();
    let own = found.first()?.clone();
    for line in fence_strip(&lines(prd)) {
        let Some(area) = line.strip_prefix(b"Area:").map(|v| trim_with(v, is_space)) else { continue };
        if !is_bounded_area(area) {
            return None;
        }
        found.extend(requirement_lines(&spec_of(area), id));
    }
    found.iter().all(|l| trim_end(l, is_space) == trim_end(&own, is_space)).then_some(own)
}

/// The directory a ported tool's sh file sits in: the forward's `$0`, as
/// `AGENTIC_SDLC_SCRIPT` carries it, and `scripts` when the program is run
/// directly.
pub fn script_dir() -> Vec<u8> {
    match std::env::var_os("AGENTIC_SDLC_SCRIPT") {
        Some(p) => dirname(p.as_bytes()),
        None => b"scripts".to_vec(),
    }
}

/// POSIX `dirname`.
pub fn dirname(p: &[u8]) -> Vec<u8> {
    let s = p.strip_suffix(b"/").map_or(p, |_| trim_end_slashes(p));
    if s.is_empty() {
        return if p.is_empty() { b".".to_vec() } else { b"/".to_vec() };
    }
    match s.iter().rposition(|&c| c == b'/') {
        None => b".".to_vec(),
        Some(i) => {
            let d = trim_end_slashes(&s[..i]);
            if d.is_empty() {
                b"/".to_vec()
            } else {
                d.to_vec()
            }
        }
    }
}

fn trim_end_slashes(s: &[u8]) -> &[u8] {
    let end = s.iter().rposition(|&c| c != b'/').map_or(0, |i| i + 1);
    &s[..end]
}

pub fn join(dir: &[u8], name: &str) -> Vec<u8> {
    let mut p = dir.to_vec();
    p.push(b'/');
    p.extend_from_slice(name.as_bytes());
    p
}

pub fn path(p: &[u8]) -> &Path {
    Path::new(OsStr::from_bytes(p))
}

extern "C" {
    fn access(path: *const std::ffi::c_char, mode: std::ffi::c_int) -> std::ffi::c_int;
    /// signal(2): a handler's address, SIG_DFL or SIG_IGN, and the one before.
    pub fn signal(sig: std::ffi::c_int, handler: usize) -> usize;
    pub fn kill(pid: std::ffi::c_int, sig: std::ffi::c_int) -> std::ffi::c_int;
    pub fn unlink(path: *const std::ffi::c_char) -> std::ffi::c_int;
}

pub const SIG_DFL: usize = 0;
pub const SIG_IGN: usize = 1;

/// Install `handler` for HUP, INT and TERM — the signals the sh tools trapped.
/// One the caller started this process ignoring stays ignored, as a shell's
/// `trap` leaves it.
pub fn on_terminating_signals(handler: extern "C" fn(std::ffi::c_int)) {
    for sig in [1, 2, 15] {
        // SAFETY: handler is an extern "C" fn(c_int), the shape signal(2)
        // takes, and SIG_IGN is the value it documents.
        unsafe {
            if signal(sig, handler as *const () as usize) == SIG_IGN {
                signal(sig, SIG_IGN);
            }
        }
    }
}

/// `test -r` / `test -w`: access(2) for the real user.
pub fn can(p: &[u8], mode: i32) -> bool {
    let Ok(c) = std::ffi::CString::new(p) else { return false };
    // SAFETY: `c` is a valid NUL-terminated path that outlives the call.
    unsafe { access(c.as_ptr(), mode) == 0 }
}

pub const R_OK: i32 = 4;
pub const W_OK: i32 = 2;

/// `[ -f p ] && [ -r p ]`.
pub fn readable_file(p: &[u8]) -> bool {
    std::fs::metadata(path(p)).is_ok_and(|m| m.is_file()) && can(p, R_OK)
}

/// What sourcing the requirement library beside a tool gives: `Ok` when it
/// is readable and defines each function named, else the first missing
/// function's name (`Err(Some)`), or `Err(None)` when it is unreadable. The
/// library is sourced by sh, as the sh tool sourced it, so a copy that no
/// longer defines a function is refused the same way.
pub fn library_defines(lib: &[u8], fns: &[&str]) -> Result<(), Option<String>> {
    if !can(lib, R_OK) {
        return Err(None);
    }
    let script = "LC_ALL=C; export LC_ALL; . \"$1\"; shift; for fn; do command -v \"$fn\" >/dev/null 2>&1 || { printf '%s' \"$fn\"; exit 0; }; done";
    let out = crate::spawn::command("sh")
        .arg("-c")
        .arg(script)
        .arg("sh")
        .arg(OsStr::from_bytes(lib))
        .args(fns)
        .env_remove("AGENTIC_SDLC_SCRIPT")
        .stdin(Stdio::null())
        .stderr(Stdio::inherit())
        .output();
    match out {
        Ok(o) if o.status.success() && o.stdout.is_empty() => Ok(()),
        Ok(o) if o.status.success() => Err(Some(String::from_utf8_lossy(&o.stdout).into_owned())),
        _ => Err(Some(fns[0].to_string())),
    }
}

/// `[ -f f ] && [ -r f ]`, then its bytes.
pub fn read(p: &[u8]) -> Option<Vec<u8>> {
    if !readable_file(p) {
        return None;
    }
    std::fs::read(path(p)).ok()
}

/// A body's lines that open with `key`, every carriage return dropped first.
pub fn keyed_lines(body: &[u8], key: &[u8]) -> Vec<Vec<u8>> {
    let clean: Vec<u8> = body.iter().copied().filter(|&c| c != b'\r').collect();
    lines(&clean).into_iter().filter(|l| l.starts_with(key)).map(<[u8]>::to_vec).collect()
}

/// The requirement library beside the forward, refused as the sh tool
/// refused it: the reason, through `say`, and its exit status.
pub fn require_library(fns: &[&str], say: fn(&str) -> u8) -> Result<(), u8> {
    match library_defines(&join(&script_dir(), "requirement.lib.sh"), fns) {
        Ok(()) => Ok(()),
        Err(None) => Err(say(
            "scripts/requirement.lib.sh, the requirement grammar, is missing beside this script — restore it from the kit",
        )),
        Err(Some(f)) => Err(say(&format!("scripts/requirement.lib.sh defines no {f} — restore it from the kit"))),
    }
}

/// The answer on stdout; exit status `ok`, or 1 when it cannot be written.
pub fn emit(out: &[u8], ok: u8) -> u8 {
    let mut o = std::io::stdout().lock();
    if o.write_all(out).and_then(|()| o.flush()).is_err() {
        return 1;
    }
    ok
}

/// `[ -f p ]`: a regular file, symlinks followed.
pub fn is_file(p: &[u8]) -> bool {
    std::fs::metadata(path(p)).is_ok_and(|m| m.is_file())
}

/// `pwd -P` of a directory, when it can be entered.
pub fn physical(p: &[u8]) -> Option<Vec<u8>> {
    use std::os::unix::ffi::OsStringExt;
    std::fs::canonicalize(path(p)).ok().map(|p| p.into_os_string().into_vec())
}

/// `git rev-parse --show-toplevel`, from `dir` or from the cwd.
pub fn toplevel(dir: Option<&[u8]>) -> Option<Vec<u8>> {
    let mut cmd = crate::spawn::command("git");
    if let Some(d) = dir {
        cmd.arg("-C").arg(OsStr::from_bytes(d));
    }
    let out = cmd.args(["rev-parse", "--show-toplevel"]).stdin(Stdio::null()).stderr(Stdio::null()).output().ok()?;
    if !out.status.success() {
        return None;
    }
    Some(chomp(out.stdout))
}

/// The directory of the forward that ran this tool, or the refusal: run with
/// no forward (`AGENTIC_SDLC_SCRIPT` unset or empty) there is no kit to name,
/// and a `scripts/` under the current directory is never run in its place.
pub fn forward_dir(stem: &str) -> Result<Vec<u8>, u8> {
    forward_dir_of(stem, &format!("scripts/{stem}.sh"))
}

/// The same for a forward kept outside `scripts/`, its file named.
pub fn forward_dir_of(stem: &str, file: &str) -> Result<Vec<u8>, u8> {
    match std::env::var_os("AGENTIC_SDLC_SCRIPT").filter(|s| !s.is_empty()) {
        Some(p) => Ok(dirname(p.as_bytes())),
        None => {
            let line = format!(
                "x {stem}: run it through {file} - AGENTIC_SDLC_SCRIPT names no kit, and the current directory's scripts are never run\n"
            );
            let _ = std::io::stderr().write_all(line.as_bytes());
            Err(2)
        }
    }
}

/// `printf '%s' "$input" | <program> <args…>`: its exit status (None when it
/// could not run) and its stdout, its stderr the caller's. The input is
/// written from a thread, so a long list cannot fill both pipes at once.
pub fn filter(program: &str, args: &[&[u8]], input: &[u8], env: &[(&str, &[u8])]) -> (Option<i32>, Vec<u8>) {
    let mut cmd = crate::spawn::command(program);
    cmd.args(args.iter().map(|a| OsStr::from_bytes(a))).stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::inherit());
    for (k, v) in env {
        cmd.env(k, OsStr::from_bytes(v));
    }
    let Ok(mut child) = cmd.spawn() else { return (None, Vec::new()) };
    let mut stdin = child.stdin.take();
    let feed = input.to_vec();
    let writer = std::thread::spawn(move || {
        if let Some(s) = stdin.as_mut() {
            let _ = s.write_all(&feed);
        }
        drop(stdin);
    });
    let out = child.wait_with_output();
    let _ = writer.join();
    match out {
        Ok(o) => (o.status.code(), o.stdout),
        Err(_) => (None, Vec::new()),
    }
}

/// `printf '%s\n' "$text" | grep <flag> "$re"`, its output as `$(…)` keeps it.
pub fn grep(flag: &str, re: &[u8], text: &[u8]) -> Vec<u8> {
    chomp(filter("grep", &[flag.as_bytes(), re], &cat(&[text, b"\n"]), &[]).1)
}

/// `printf '%s\n' "$text" | grep -Eq "$re"`.
pub fn grep_q(re: &[u8], text: &[u8]) -> bool {
    filter("grep", &[b"-Eq", re], &cat(&[text, b"\n"]), &[]).0 == Some(0)
}

/// `printf '%s\n' "$text" | sort -u`, in the caller's locale as sh ran it.
pub fn sort_u(text: &[u8]) -> Vec<u8> {
    chomp(filter("sort", &[b"-u"], &cat(&[text, b"\n"]), &[]).1)
}

#[cfg(test)]
mod tests {
    use super::*;

    extern "C" fn nothing(_: std::ffi::c_int) {}

    #[test]
    fn a_requirement_is_found_by_its_own_line() {
        let spec = b"```\nR1. fenced\n```\nR1.5 no\nR10. ten\nR1. one\nR1. two\n";
        assert_eq!(spec_line(spec, b"R1"), Some(b"R1. one".to_vec()));
        assert_eq!(spec_line(spec, b"R2"), None);
    }

    #[test]
    fn a_plain_id_is_its_prds_line_unless_another_text_answers() {
        let line = |prd: &str, spec: &str| {
            plain_line(prd.as_bytes(), b"R1", |area| if area == b"ledger" { spec.as_bytes().to_vec() } else { Vec::new() })
        };
        let one = Some(b"R1. one".to_vec());
        assert_eq!(line("Area: ledger\nR1. one\n", "R1. one \r\n"), one);
        assert_eq!(line("Area: ledger\nR1. one\n", "R2. two\n"), one);
        assert_eq!(line("R1. one\n", "R1. two\n"), one, "no area, no living spec to ask");
        assert_eq!(line("Area: ledger\nR1. one\n", "R1. two\n"), None, "the spec says another");
        assert_eq!(line("R1. one\nR1. two\n", ""), None, "the PRD says two");
        assert_eq!(line("Area: ledger\nR2. two\n", "R1. one\n"), None, "the PRD says none");
        assert_eq!(line("Area: ledger. It ends at R9\nR1. one\n", ""), None, "no bounded area, so no living spec to ask");
    }

    /// A caller's `nohup` or `&` outlives the program's own handlers.
    #[test]
    fn a_signal_ignored_at_entry_stays_ignored() {
        // SAFETY: both values are ones signal(2) documents.
        unsafe {
            signal(1, SIG_IGN);
            signal(15, SIG_DFL);
            on_terminating_signals(nothing);
            assert_eq!(signal(1, SIG_DFL), SIG_IGN);
            assert_eq!(signal(15, SIG_DFL), nothing as *const () as usize);
            signal(2, SIG_DFL);
        }
    }
}
