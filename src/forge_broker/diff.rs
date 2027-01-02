//! Which lines of the reviewed diff a review may cite: the forge refuses a
//! whole review for one line outside it.

use super::contract::Finding;
use crate::requirement::{cat, is_blank, lines};
use crate::risk::num;

/// The right-hand side of every hunk, `<path>\t<first>\t<last>`: a finding's
/// line must sit inside one of its file's. The path is the whole rest of the
/// `+++` line, unquoted when git quoted it, so a name with spaces or bytes
/// outside ASCII keeps its findings. git ends the line with a tab when the
/// name holds a space, after the closing quote of a quoted one; it quotes a
/// name that holds a tab, so that last tab is never the name's.
pub fn hunks(diff: &[u8]) -> Vec<Vec<u8>> {
    let mut out = Vec::new();
    let mut path = Vec::new();
    for l in lines(diff) {
        if let Some(p) = l.strip_prefix(b"+++ ") {
            let p = p.strip_suffix(b"\r").unwrap_or(p);
            let p = p.strip_suffix(b"\t").unwrap_or(p);
            let p = if p.first() == Some(&b'"') { unquote(p) } else { p.to_vec() };
            path = if p == b"/dev/null" { Vec::new() } else { p.strip_prefix(b"b/").unwrap_or(&p).to_vec() };
        } else if l.starts_with(b"@@ ") && !path.is_empty() {
            let right = l.split(|&c| is_blank(c)).filter(|w| !w.is_empty()).nth(2).unwrap_or_default();
            let right = right.strip_prefix(b"+").unwrap_or(right);
            let mut span = right.split(|&c| c == b',');
            let first = num(span.next().unwrap_or_default());
            let count = span.next().filter(|c| !c.is_empty()).map_or(1.0, num);
            if count > 0.0 {
                out.push(cat(&[&path, format!("\t{first}\t{}", first + count - 1.0).as_bytes()]));
            }
        }
    }
    out
}

/// git's C-style quoted name (core.quotePath), its escapes undone.
fn unquote(p: &[u8]) -> Vec<u8> {
    let inner = p.get(1..p.len().saturating_sub(1)).unwrap_or_default();
    let mut out = Vec::new();
    let mut i = 0;
    while i < inner.len() {
        let c = inner[i];
        i += 1;
        if c != b'\\' {
            out.push(c);
            continue;
        }
        let Some(&e) = inner.get(i) else { break };
        i += 1;
        out.push(match e {
            b'n' => b'\n',
            b't' => b'\t',
            b'r' => b'\r',
            b'a' => 7,
            b'b' => 8,
            b'f' => 12,
            b'v' => 11,
            b'0'..=b'7' => {
                let mut v = u32::from(e - b'0');
                for _ in 0..2 {
                    match inner.get(i) {
                        Some(&d @ b'0'..=b'7') => v = v * 8 + u32::from(d - b'0'),
                        _ => break,
                    }
                    i += 1;
                }
                v as u8
            }
            other => other,
        });
    }
    out
}

/// Whether a finding's line sits inside a hunk of its file.
pub fn in_diff(hunks: &[Vec<u8>], f: &Finding) -> bool {
    let at = num(&f.line);
    hunks.iter().any(|h| {
        let mut field = h.split(|&c| c == b'\t');
        let mut next = || field.next().unwrap_or_default();
        next() == f.path && num(next()) <= at && at <= num(next())
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(path: &str, line: &str) -> Finding {
        Finding { id: b"H-1".to_vec(), severity: "HIGH", path: path.into(), line: line.into(), body: Vec::new() }
    }

    #[test]
    fn a_line_is_in_the_diff_only_inside_its_files_hunks() {
        let h = hunks(b"+++ b/a.sh\n@@ -1,2 +3,4 @@ x\n@@ -9 +20 @@\n+++ /dev/null\n@@ -1 +1 @@\n+++ b/gone.sh\n@@ -1,3 +0,0 @@\n");
        for (path, line, want) in [("a.sh", "3", true), ("a.sh", "6", true), ("a.sh", "7", false), ("a.sh", "20", true), ("b.sh", "3", false), ("gone.sh", "0", false)] {
            assert_eq!(in_diff(&h, &at(path, line)), want, "{path}:{line}");
        }
    }

    #[test]
    fn a_quoted_name_is_unquoted_whole() {
        assert_eq!(unquote(br#""b/w\303\251ird\t\"x\\.md""#), "b/w\u{e9}ird\t\"x\\.md".as_bytes());
        let h = hunks(b"+++ \"b/w\\303\\251.md\"\r\n@@ -1 +1,2 @@\n");
        assert!(in_diff(&h, &at("w\u{e9}.md", "2")));
    }

    #[test]
    fn the_tab_git_ends_a_spaced_name_with_is_not_the_names() {
        let h = hunks(b"+++ b/a b.md\t\n@@ -1 +1,2 @@\n+++ \"b/w\\303\\251 c.md\"\t\r\n@@ -1 +4,2 @@\n");
        assert!(in_diff(&h, &at("a b.md", "2")));
        assert!(in_diff(&h, &at("w\u{e9} c.md", "5")));
    }
}
