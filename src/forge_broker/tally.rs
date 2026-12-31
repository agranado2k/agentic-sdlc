//! What the trace is told of a landed report, lifted by shape or mapped onto a
//! closed list, never the report's own spelling: the lens each finding names,
//! and the confirm-list counted by tag.

use crate::requirement::{is_blank, lines, trim_end, trim_start};
use crate::sibling::{find, s};

/// `/review-pr` §3's roster: each lens's token and its title.
pub const ROSTER: [(&str, &str); 6] = [
    ("security", "Security Sentinel"),
    ("api-crud", "API & CRUD Contract Manager"),
    ("pattern", "Pattern & Refactor Enforcer"),
    ("simplicity", "Simplicity Advocate"),
    ("reuse-dry", "Reuse & DRY Auditor"),
    ("test-hygiene", "Test Hygiene Inspector"),
];

/// The vocabulary's `<field>: …` words, none when it declares no such field.
pub fn vocabulary(fields: &[u8], field: &str) -> Vec<Vec<u8>> {
    let key = format!("{field}:");
    lines(fields)
        .iter()
        .filter_map(|l| l.strip_prefix(key.as_bytes()))
        .flat_map(|v| v.split(|&c| c == b' '))
        .filter(|w| !w.is_empty())
        .map(<[u8]>::to_vec)
        .collect()
}

/// The roster token of the lens a finding names: its `lens:` line's when it
/// has one, else the one sub-agent the text names by title or number; anything
/// else `unattributed`, never the report's own spelling.
pub fn agent_of(body: &[u8]) -> &'static str {
    let mut hits = [false; ROSTER.len()];
    for l in lines(body) {
        let mark = trim_start(l, |c| !c.is_ascii_alphanumeric());
        if let Some(v) = mark.strip_prefix(b"lens:").or_else(|| mark.strip_prefix(b"Lens:")) {
            let v: Vec<u8> = v.iter().filter(|c| !b"`*\r".contains(c)).map(u8::to_ascii_lowercase).collect();
            let v = trim_start(&v, is_blank);
            let end = v.iter().position(|&c| !(c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')).unwrap_or(v.len());
            return ROSTER.iter().find(|(t, _)| t.as_bytes() == &v[..end]).map_or("unattributed", |(t, _)| t);
        }
        for (k, (_, title)) in ROSTER.iter().enumerate() {
            hits[k] |= find(l, title.as_bytes()).is_some() || names_agent(l, k + 1);
        }
    }
    let mut named = ROSTER.iter().zip(hits).filter(|(_, hit)| *hit);
    match (named.next(), named.next()) {
        (Some(((token, _), _)), None) => token,
        _ => "unattributed",
    }
}

/// `Agent <k>` followed by no digit.
fn names_agent(line: &[u8], k: usize) -> bool {
    let name = format!("Agent {k}");
    line.windows(name.len()).enumerate().any(|(i, w)| w == name.as_bytes() && !line.get(i + name.len()).is_some_and(u8::is_ascii_digit))
}

/// The confirm-list, counted.
#[derive(Default)]
pub struct Confirm {
    pub unspecified: usize,
    pub mixed: usize,
    pub missing: usize,
    /// Of the missing, the approved acceptance tests the diff changed
    /// (acceptance/R33).
    pub approved_changed: usize,
    /// The unspecified items read as outward, `A2-<n>:<surface>`, `n` the
    /// item's place in the list from 1 (runtime/R142).
    pub outward: Vec<String>,
}

impl Confirm {
    /// An unspecified item is outward unless its scope is `inside`, a word the
    /// vocabulary's `scope` field holds: a missing or unknown scope fails
    /// closed to the operator (ADR-0038). Its surface is the token right after
    /// the scope when the vocabulary holds it, else `other` (process/R148).
    pub fn of(items: &[Vec<u8>], fields: &[u8]) -> Confirm {
        let has_inside = vocabulary(fields, "scope").iter().any(|w| w == b"inside");
        let surfaces = vocabulary(fields, "surface");
        let mut c = Confirm::default();
        for (n, item) in items.iter().enumerate() {
            let tag = trim_start(item, |c| !c.is_ascii_alphanumeric());
            if let Some(rest) = tag.strip_prefix(b"UNSPECIFIED") {
                c.unspecified += 1;
                let (scope, rest) = keyed_word(trim_start(rest, is_blank), b"scope:", false);
                if has_inside && scope == b"inside" {
                    continue;
                }
                let (surface, _) = keyed_word(rest, b"surface:", true);
                let surface = if surfaces.iter().any(|w| w == surface) { s(surface) } else { "other".into() };
                c.outward.push(format!("A2-{}:{surface}", n + 1));
            } else if tag.starts_with(b"MIXED COMMIT") {
                c.mixed += 1;
            } else if let Some(rest) = tag.strip_prefix(b"MISSING") {
                c.missing += 1;
                c.approved_changed += usize::from(trim_end(rest, is_blank).ends_with("— approved test changed".as_bytes()));
            }
        }
        c
    }
}

/// `<key>[ \t]*<word>` at the start: the word, lowercase letters and hyphens
/// (digits too when asked), and the text after it, its blanks dropped. With
/// no key, no word and the text whole.
fn keyed_word<'a>(text: &'a [u8], key: &[u8], with_digits: bool) -> (&'a [u8], &'a [u8]) {
    let Some(rest) = text.strip_prefix(key) else { return (b"", text) };
    let rest = trim_start(rest, is_blank);
    let end = rest.iter().position(|&c| !(c.is_ascii_lowercase() || c == b'-' || with_digits && c.is_ascii_digit())).unwrap_or(rest.len());
    (&rest[..end], trim_start(&rest[end..], is_blank))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_raises_agent_is_a_roster_token_or_unattributed() {
        assert_eq!(agent_of("**H-1** — Security Sentinel\n↳ Lens: `Simplicity`, mostly\n".as_bytes()), "simplicity");
        assert_eq!(agent_of("Security Sentinel\n↳ lens: vibes\n".as_bytes()), "unattributed");
        assert_eq!(agent_of(b"raised by Agent 5.\n"), "reuse-dry");
        assert_eq!(agent_of(b"raised by Agent 55.\n"), "unattributed");
        assert_eq!(agent_of(b"Agent 1 and Agent 2 agree\n"), "unattributed");
    }

    #[test]
    fn an_item_is_outward_unless_the_vocabulary_says_inside() {
        let items: Vec<Vec<u8>> = [
            "⚠️ UNSPECIFIED  scope: inside surface: flag a",
            "⚠️ UNSPECIFIED  scope: outward surface: exit-code b",
            "⚠️ UNSPECIFIED  surface: nosuch c",
            "❌ MISSING R1 — approved test changed ",
            "🔀 MIXED COMMIT d",
            "✅ SPECIFIED e",
        ]
        .iter()
        .map(|l| l.as_bytes().to_vec())
        .collect();
        let c = Confirm::of(&items, b"scope: outward inside\nsurface: flag exit-code\n");
        assert_eq!((c.unspecified, c.mixed, c.missing, c.approved_changed), (3, 1, 1, 1));
        assert_eq!(c.outward, ["A2-2:exit-code", "A2-3:other"]);
        assert_eq!(Confirm::of(&items, b"").outward, ["A2-1:other", "A2-2:other", "A2-3:other"]);
    }
}
