//! `failure-signature` — the failure signature, and how many runs running
//! each one has come back (PRD-18, T-115). The port of
//! `scripts/failure-signature.sh`, whose file is now its forward: the same
//! arguments, standard input, lines and exit statuses.
//!
//! `sign <name> [<log>|-]` prints `<name>`, a tab and the log's first error
//! line — the first holding `error`, `fail`, `expected`, `assert` or `not ok`,
//! case aside, else its first non-blank line — with timestamps written
//! `<time>` and run ids `<id>`, trimmed and cut to 240 bytes. `streak
//! <state-file>` counts each signature on stdin against the state file and
//! rewrites it. Exit 2 a caller error, nothing on stdout.

use crate::requirement::{can, dirname, path, W_OK};
use std::ffi::OsString;
use std::io::{Read, Write};
use std::os::unix::ffi::OsStringExt;

const USAGE: &str = "usage: failure-signature.sh sign <name> [<log>|-] | streak <state-file>";

type Out = Result<Vec<u8>, String>;

/// `agentic-sdlc failure-signature <verb> …`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    let result = match args.first().map(Vec::as_slice) {
        None => Err(USAGE.to_string()),
        Some(b"sign") => sign(&args[1..]),
        Some(b"streak") => streak(&args[1..]),
        Some(verb) => Err(format!("unknown verb '{}' — {USAGE}", String::from_utf8_lossy(verb))),
    };
    match result {
        Ok(out) => {
            let mut o = std::io::stdout().lock();
            if o.write_all(&out).and_then(|()| o.flush()).is_err() {
                return 1;
            }
            0
        }
        Err(why) => {
            eprintln!("failure-signature.sh: {why}");
            2
        }
    }
}

fn lossy(b: &[u8]) -> String {
    String::from_utf8_lossy(b).into_owned()
}

fn sign(args: &[Vec<u8>]) -> Out {
    let Some(name) = args.first() else { return Err(format!("sign needs a name — {USAGE}")) };
    if name.is_empty() {
        return Err("the name is empty".into());
    }
    if name.iter().any(|&c| c == b'\t' || c == b'\n') {
        return Err("the name holds a tab or a newline".into());
    }
    let log: &[u8] = match args.get(1) {
        Some(l) if !l.is_empty() => l,
        _ => b"-",
    };
    let mut text = Vec::new();
    if log == b"-" {
        std::io::stdin().read_to_end(&mut text).map_err(|_| "cannot read the log: -".to_string())?;
    } else {
        let p = path(log);
        let ok = std::fs::metadata(p).is_ok_and(|m| m.is_file()) && can(log, crate::requirement::R_OK);
        if !ok || std::fs::File::open(p).and_then(|mut f| f.read_to_end(&mut text)).is_err() {
            return Err(format!("cannot read the log: {}", lossy(log)));
        }
    }
    let lines = crate::requirement::lines(&text);
    let first = lines.iter().find(|l| is_error_line(l));
    let blank = lines.iter().find(|l| !l.iter().all(|&c| c == b' ' || c == b'\t' || c == b'\r'));
    let mut out = name.clone();
    out.push(b'\t');
    if let Some(line) = first.or(blank) {
        out.extend_from_slice(&signature(line));
    }
    out.push(b'\n');
    Ok(out)
}

fn is_error_line(line: &[u8]) -> bool {
    let low = line.to_ascii_lowercase();
    [&b"error"[..], b"fail", b"expected", b"assert", b"not ok"]
        .iter()
        .any(|w| low.windows(w.len()).any(|x| x == *w))
}

/// One log line, normalised: the sh tool's `sig()`.
pub fn signature(line: &[u8]) -> Vec<u8> {
    let mut s = line.strip_suffix(b"\r").unwrap_or(line).to_vec();
    for pat in [date_time as Matcher, compact_time, date, clock] {
        s = replace_all(&s, pat, b"<time>");
    }
    s = ids(&s);
    let s = crate::requirement::trim_with(&s, |c| c == b' ' || c == b'\t');
    s[..s.len().min(240)].to_vec()
}

/// The length of the pattern's match at the start of `s`, if any.
type Matcher = fn(&[u8]) -> Option<usize>;

fn replace_all(s: &[u8], m: Matcher, with: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(s.len());
    let mut i = 0;
    while i < s.len() {
        match m(&s[i..]) {
            Some(n) => {
                out.extend_from_slice(with);
                i += n;
            }
            None => {
                out.push(s[i]);
                i += 1;
            }
        }
    }
    out
}

/// `n` digits at the start of `s`.
fn digits(s: &[u8], n: usize) -> bool {
    s.len() >= n && s[..n].iter().all(u8::is_ascii_digit)
}

/// `(\.[0-9]+)?` at the start of `s`: its length.
fn fraction(s: &[u8]) -> usize {
    if s.first() == Some(&b'.') {
        let n = s[1..].iter().take_while(|c| c.is_ascii_digit()).count();
        if n > 0 {
            return n + 1;
        }
    }
    0
}

/// `[0-9]{4}-[0-9]{2}-[0-9]{2}`.
fn date(s: &[u8]) -> Option<usize> {
    (digits(s, 4) && s.get(4) == Some(&b'-') && digits(&s[5..], 2) && s.get(7) == Some(&b'-') && digits(&s[8..], 2))
        .then_some(10)
}

/// `[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?`.
fn clock(s: &[u8]) -> Option<usize> {
    let ok = digits(s, 2) && s.get(2) == Some(&b':') && digits(&s[3..], 2) && s.get(5) == Some(&b':') && digits(&s[6..], 2);
    ok.then(|| 8 + fraction(&s[8..]))
}

/// A date, `T` or a space, a clock, an optional `Z`.
fn date_time(s: &[u8]) -> Option<usize> {
    date(s)?;
    if !matches!(s.get(10), Some(b'T') | Some(b' ')) {
        return None;
    }
    let c = 11 + clock(&s[11..])?;
    Some(c + usize::from(s.get(c) == Some(&b'Z')))
}

/// `[0-9]{8}T[0-9]{6}Z?`.
fn compact_time(s: &[u8]) -> Option<usize> {
    (digits(s, 8) && s.get(8) == Some(&b'T') && digits(&s[9..], 6)).then(|| 15 + usize::from(s.get(15) == Some(&b'Z')))
}

/// Each maximal run of `[0-9a-f]` that is a run id written `<id>`: 6 or more
/// digits, or 7 or more holding a digit and a letter.
fn ids(s: &[u8]) -> Vec<u8> {
    let hex = |c: &u8| c.is_ascii_digit() || (b'a'..=b'f').contains(c);
    let mut out = Vec::with_capacity(s.len());
    let mut i = 0;
    while i < s.len() {
        if !hex(&s[i]) {
            out.push(s[i]);
            i += 1;
            continue;
        }
        let n = s[i..].iter().take_while(|c| hex(c)).count();
        let tok = &s[i..i + n];
        let digit = tok.iter().any(u8::is_ascii_digit);
        let letter = tok.iter().any(|c| c.is_ascii_lowercase());
        if (!letter && n >= 6) || (n >= 7 && digit && letter) {
            out.extend_from_slice(b"<id>");
        } else {
            out.extend_from_slice(tok);
        }
        i += n;
    }
    out
}

fn streak(args: &[Vec<u8>]) -> Out {
    let state = match args.first() {
        Some(s) if !s.is_empty() => s.clone(),
        _ => return Err(format!("streak needs a state file — {USAGE}")),
    };
    let dir = dirname(&state);
    if !std::fs::metadata(path(&dir)).is_ok_and(|m| m.is_dir()) || !can(&dir, W_OK) {
        return Err(format!("cannot write the state file's directory: {}", lossy(&dir)));
    }
    let mut prev = Vec::new();
    if std::fs::metadata(path(&state)).is_ok_and(|m| m.is_file())
        && std::fs::File::open(path(&state)).and_then(|mut f| f.read_to_end(&mut prev)).is_err()
    {
        return Err(format!("cannot read the state file: {}", lossy(&state)));
    }
    let mut counts: Vec<(Vec<u8>, f64)> = Vec::new();
    for line in crate::requirement::lines(&prev) {
        if let Some(t) = line.iter().position(|&c| c == b'\t') {
            let key = line[t + 1..].to_vec();
            let n = awk_number(&line[..t]);
            match counts.iter_mut().find(|(k, _)| *k == key) {
                Some(slot) => slot.1 = n,
                None => counts.push((key, n)),
            }
        }
    }
    let mut input = Vec::new();
    std::io::stdin().read_to_end(&mut input).map_err(|_| format!("cannot read the state file: {}", lossy(&state)))?;
    let mut seen: Vec<&[u8]> = Vec::new();
    let mut out = Vec::new();
    for line in crate::requirement::lines(&input) {
        if line.is_empty() || seen.contains(&line) {
            continue;
        }
        seen.push(line);
        let n = counts.iter().find(|(k, _)| k == line).map_or(0.0, |(_, n)| *n) + 1.0;
        out.extend_from_slice(format!("{}\t", n.trunc() as i64).as_bytes());
        out.extend_from_slice(line);
        out.push(b'\n');
    }
    write_state(&state, &out)?;
    Ok(out)
}

/// The state file rewritten through a temporary file beside it, as `mktemp`
/// and `mv` did: mode 0600.
fn write_state(state: &[u8], body: &[u8]) -> Result<(), String> {
    use std::os::unix::fs::OpenOptionsExt;
    let stamp = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.subsec_nanos());
    let mut seed = stamp ^ std::process::id().rotate_left(16);
    let mut file = None;
    let mut tmp = Vec::new();
    for _ in 0..16 {
        tmp = state.to_vec();
        tmp.push(b'.');
        for _ in 0..6 {
            seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345);
            let set = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
            tmp.push(set[(seed >> 16) as usize % set.len()]);
        }
        if let Ok(f) = std::fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(path(&tmp)) {
            file = Some(f);
            break;
        }
    }
    let Some(mut f) = file else { return Err(format!("cannot write beside the state file: {}", lossy(state))) };
    let written = f.write_all(body).and_then(|()| f.sync_all());
    drop(f);
    if written.is_err() || std::fs::rename(path(&tmp), path(state)).is_err() {
        let _ = std::fs::remove_file(path(&tmp));
        return Err(format!("cannot write the state file: {}", lossy(state)));
    }
    Ok(())
}

/// A string's numeric value as awk's `+ 0` reads it: its longest leading
/// decimal number, blanks before it skipped, 0 when there is none.
fn awk_number(s: &[u8]) -> f64 {
    let s = std::str::from_utf8(s).unwrap_or("");
    let t = s.trim_start_matches([' ', '\t', '\n', '\r', '\x0b', '\x0c']);
    let b = t.as_bytes();
    let mut i = usize::from(matches!(b.first(), Some(b'+') | Some(b'-')));
    let int = b[i..].iter().take_while(|c| c.is_ascii_digit()).count();
    i += int;
    let mut frac = 0;
    if b.get(i) == Some(&b'.') {
        frac = b[i + 1..].iter().take_while(|c| c.is_ascii_digit()).count();
        if int + frac > 0 {
            i += 1 + frac;
        }
    }
    if int + frac == 0 {
        return 0.0;
    }
    if matches!(b.get(i), Some(b'e') | Some(b'E')) {
        let mut j = i + 1 + usize::from(matches!(b.get(i + 1), Some(b'+') | Some(b'-')));
        let e = b.get(j..).map_or(0, |r| r.iter().take_while(|c| c.is_ascii_digit()).count());
        if e > 0 {
            j += e;
            i = j;
        }
    }
    t[..i].parse().unwrap_or(0.0)
}
