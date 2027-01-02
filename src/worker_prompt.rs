//! A dispatched worker's prompt, assembled (PRD-18, T-125): the editor's
//! header stripped, then the `%%NAME%%` markers filled in one pass, so a
//! value is data and is never read as a template.

use crate::requirement::{cat, chomp, lines, sort_u};
use crate::sibling::s;

/// A caller's marker: its name, and the value put in its place.
pub struct Marker {
    pub name: Vec<u8>,
    pub value: Value,
}

pub enum Value {
    Inline(Vec<u8>),
    /// A `--set-file` path, read when the prompt is filled: a diff is too
    /// large for a command line or an environment.
    File(Vec<u8>),
}

fn name_start(c: u8) -> bool {
    c.is_ascii_alphabetic() || c == b'_'
}

fn name_byte(c: u8) -> bool {
    c.is_ascii_alphanumeric() || c == b'_'
}

/// `[A-Za-z_][A-Za-z0-9_]*`, the whole of it.
fn is_name(v: &[u8]) -> bool {
    v.first().is_some_and(|&c| name_start(c)) && v.iter().all(|&c| name_byte(c))
}

/// Why a marker cannot take this name; each dispatcher prints it under its
/// own prefix.
pub fn check_name(name: &[u8]) -> Result<(), String> {
    if is_name(name) {
        return Ok(());
    }
    Err(format!("a marker NAME must match [A-Za-z_][A-Za-z0-9_]*, got '{}'", s(name)))
}

/// Why a name already given is refused: which of two values reached the
/// worker must never depend on argument order.
pub fn check_unset(markers: &[Marker], name: &[u8]) -> Result<(), String> {
    if markers.iter().all(|m| m.name != name) {
        return Ok(());
    }
    Err(format!("marker '{}' is set twice — a NAME may appear in one --set or --set-file only", s(name)))
}

/// What a prompt's opening lines are.
pub enum Header {
    /// No `<!--` on its first line: the prompt goes as it stands.
    Absent,
    /// Opened and never closed by a line that is `-->`: left in, since
    /// dropping it to the end would send nothing.
    Unclosed,
    /// The prompt after its header and the blank lines under it.
    Stripped(Vec<u8>),
}

/// What follows the editor's header at the very top, through the first line
/// that IS `-->`; `None` with no header, or one never closed.
pub fn past_header(prompt: &[u8]) -> Option<&[u8]> {
    let mut rest = prompt.strip_prefix(b"<!--\n")?;
    while !rest.is_empty() {
        let end = rest.iter().position(|&c| c == b'\n').unwrap_or(rest.len());
        let line = &rest[..end];
        rest = rest.get(end + 1..).unwrap_or_default();
        if line == b"-->" {
            return Some(rest);
        }
    }
    None
}

/// The editor's header, judged. A comment further down is content.
pub fn header(prompt: &[u8]) -> Header {
    if lines(prompt).first() != Some(&&b"<!--"[..]) {
        return Header::Absent;
    }
    let Some(body) = past_header(prompt) else { return Header::Unclosed };
    let body = lines(body).into_iter().skip_while(|l| l.is_empty());
    Header::Stripped(body.flat_map(|l| [l, &b"\n"[..]]).flatten().copied().collect())
}

/// The prompt with each marker's value in its place, one pass left to right:
/// a value's own `%%…%%` is never filled, whatever order the pairs came in.
pub fn fill(prompt: &[u8], markers: &[(Vec<u8>, Vec<u8>)]) -> Vec<u8> {
    let mut out = Vec::with_capacity(prompt.len());
    for line in lines(prompt) {
        let mut rest = line;
        while let Some(at) = rest.windows(2).position(|w| w == b"%%") {
            out.extend_from_slice(&rest[..at]);
            rest = &rest[at..];
            match markers.iter().find(|(k, _)| rest[2..].strip_prefix(k.as_slice()).is_some_and(|r| r.starts_with(b"%%"))) {
                Some((k, v)) => {
                    out.extend_from_slice(v);
                    rest = &rest[k.len() + 4..];
                }
                None => {
                    out.push(rest[0]);
                    rest = &rest[1..];
                }
            }
        }
        out.extend_from_slice(rest);
        out.push(b'\n');
    }
    out
}

/// The markers still in a prompt, sorted, one a line; empty when none is.
pub fn unfilled(prompt: &[u8]) -> Vec<u8> {
    let mut found: Vec<&[u8]> = Vec::new();
    for line in lines(prompt) {
        let mut rest = line;
        while let Some(at) = rest.windows(2).position(|w| w == b"%%") {
            rest = &rest[at..];
            let len = rest[2..].iter().take_while(|&&c| name_byte(c)).count();
            if is_name(&rest[2..2 + len]) && rest[2 + len..].starts_with(b"%%") {
                found.push(&rest[..len + 4]);
                rest = &rest[len + 4..];
            } else {
                rest = &rest[1..];
            }
        }
    }
    if found.is_empty() {
        return Vec::new();
    }
    sort_u(&chomp(found.iter().flat_map(|m| [m, &b"\n"[..]]).flatten().copied().collect()))
}

/// A file's text as a value: every line ended by a newline.
pub fn file_value(text: &[u8]) -> Vec<u8> {
    match text.last() {
        None | Some(b'\n') => text.to_vec(),
        Some(_) => cat(&[text, b"\n"]),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pairs(p: &[(&str, &str)]) -> Vec<(Vec<u8>, Vec<u8>)> {
        p.iter().map(|(k, v)| (k.as_bytes().to_vec(), v.as_bytes().to_vec())).collect()
    }

    #[test]
    fn a_value_is_never_read_as_a_template() {
        let p = pairs(&[("A", "[%%B%%]"), ("B", "bee")]);
        assert_eq!(fill(b"X: %%A%% %%B%% %%C%%", &p), b"X: [%%B%%] bee %%C%%\n");
        assert_eq!(fill(b"%%%A%%%%B%%\n\n%% %%", &p), b"%[%%B%%]bee\n\n%% %%\n");
    }

    #[test]
    fn a_header_closes_only_on_a_line_that_is_its_end() {
        let Header::Stripped(p) = header(b"<!--\na-->b\n-->\n\n\nReal\n\n<!--\nkept") else { panic!("not stripped") };
        assert_eq!(p, b"Real\n\n<!--\nkept\n");
        assert!(matches!(header(b"<!--\nopen"), Header::Unclosed));
        assert!(matches!(header(b"x\n<!--\n-->\n"), Header::Absent));
        assert!(matches!(header(b"<!-- one line -->\n"), Header::Absent));
        assert!(matches!(header(b"<!--\n-->\n\n"), Header::Stripped(p) if p.is_empty()));
        assert!(matches!(header(b"<!--\n-->"), Header::Stripped(p) if p.is_empty()));
        assert!(matches!(header(b"<!--"), Header::Unclosed));
        assert_eq!(past_header(b"<!--\na\n-->\n\nReal\n"), Some(&b"\nReal\n"[..]));
    }

    #[test]
    fn the_unfilled_markers_are_named_once() {
        assert_eq!(unfilled(b"%%B%% %%A%% %%B%%\n%%1X%% %%% %%"), b"%%A%%\n%%B%%");
        assert_eq!(unfilled(b"50%% off"), b"");
        assert_eq!(unfilled(b"%%%A%%"), b"%%A%%");
    }

    #[test]
    fn a_name_is_a_shell_name() {
        assert!(is_name(b"_a9") && is_name(b"T"));
        assert!(!is_name(b"") && !is_name(b"9a") && !is_name(b"a b"));
    }
}
