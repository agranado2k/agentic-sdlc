//! The one discard the root guard lets through (T-196, the kit's ADR-0060): a
//! factory item's record at the root that the local origin/main supersedes.
//! Unlike the rest of the guard it fails CLOSED, for it only ever narrows a
//! refusal: a record, a manifest or a ref that cannot be read, a date or a
//! stage that does not rank, and the discard is refused as every other is.
//! Nothing is fetched.

use crate::requirement::{cat, is_blank, lines, path, readable_file, trim_end, trim_start};
use crate::sibling::{find, git, s};

const MAIN: &[u8] = b"refs/remotes/origin/main";

/// Why `file`, at `rel` under `root`, is superseded: the item, the
/// origin/main commit and what makes it later. None for every other path.
pub fn superseded(root: &[u8], rel: &[u8], file: &[u8]) -> Option<String> {
    let item = item_of(rel)?;
    if !readable_file(file) || std::fs::symlink_metadata(path(file)).ok()?.file_type().is_symlink() {
        return None;
    }
    let ask = |args: &[&[u8]]| {
        let ran = git(&[&[&b"-C"[..], root], args].concat());
        ran.ok().then(|| ran.text())
    };
    let sha = ask(&[b"rev-parse", b"-q", b"--verify", b"--short", &cat(&[MAIN, b"^{commit}"])]).filter(|v| !v.is_empty())?;
    let blob = |p: &[u8]| ask(&[b"cat-file", b"blob", &cat(&[MAIN, b":", p])]);
    let theirs = blob(rel)?;
    let manifest = blob(b".factory/project.yaml")?;
    let why = later(item, &manifest, &theirs, &std::fs::read(path(file)).ok()?)?;
    let item = s(item);
    Some(format!("{item} on {}: origin/main {} holds {item} at {why}", s(rel), s(&sha)))
}

/// The item a record's path names: `.factory/items/<id>/<name>.md`, nothing
/// hidden and nothing deeper.
fn item_of(rel: &[u8]) -> Option<&[u8]> {
    let parts: Vec<&[u8]> = rel.strip_prefix(b".factory/items/")?.split(|&c| c == b'/').collect();
    let [item, name] = parts[..] else { return None };
    (!item.starts_with(b".") && !name.starts_with(b".") && name.ends_with(b".md")).then_some(item)
}

/// What makes origin/main's record later than the working tree's: its
/// `updated:`, or its latest stage by the manifest's order for its type. The
/// same stage supersedes only an edit no newer than origin/main's: a newer one
/// may be the operator's edit in progress.
fn later(item: &[u8], manifest: &[u8], theirs: &[u8], ours: &[u8]) -> Option<String> {
    let (theirs, ours) = (Record::read(theirs)?, Record::read(ours)?);
    if theirs.id != item || ours.id != item || theirs.kind.is_empty() || theirs.kind != ours.kind {
        return None;
    }
    if !dated(&theirs.updated) || !dated(&ours.updated) {
        return None;
    }
    let order = stages_of(manifest, &theirs.kind);
    let rank = |stage: &[u8]| order.iter().rev().find(|(_, k)| k == stage).map(|(at, _)| *at);
    let (main_rank, our_rank) = (rank(&theirs.stage)?, rank(&ours.stage)?);
    let (at, edit) = (s(&theirs.updated), s(&ours.updated));
    if theirs.updated > ours.updated {
        Some(format!("updated {at}, later than the edit's {edit}"))
    } else if main_rank > our_rank {
        Some(format!("stage {}, after the edit's {}", s(&theirs.stage), s(&ours.stage)))
    } else if main_rank == our_rank && ours.updated <= theirs.updated {
        Some(format!("stage {}, the edit's, updated {at}, no older than the edit's {edit}", s(&theirs.stage)))
    } else {
        None
    }
}

/// The manifest's `stages:` for an item type, each with its place in its list;
/// of a stage written twice the last is the one that counts.
fn stages_of(manifest: &[u8], kind: &[u8]) -> Vec<(usize, Vec<u8>)> {
    let mut within = false;
    let mut found = Vec::new();
    for line in lines(manifest) {
        if line.starts_with(b"stages:") {
            within = true;
        } else if !line.first().is_some_and(|&c| is_blank(c)) {
            within = false;
        } else if let Some((key, list)) = within.then(|| flow_list(line)).flatten() {
            if key == kind {
                found.extend(list.into_iter().enumerate());
            }
        }
    }
    found
}

/// `<blanks><key>:<blanks>[a, b, …]`: the key and the words.
fn flow_list(line: &[u8]) -> Option<(&[u8], Vec<Vec<u8>>)> {
    let body = trim_start(line, is_blank);
    let n = body.iter().take_while(|&&c| c.is_ascii_alphabetic() || c == b'_' || c == b'-').count();
    let list = trim_start(body[n..].strip_prefix(b":")?, is_blank).strip_prefix(b"[")?;
    let list = list.split(|&c| c == b']').next().unwrap_or(b"");
    // `[]` is no words, not one empty word a record with no stage would match.
    let words = list.split(|&c| c == b',').filter(|_| !list.is_empty()).map(|w| w.iter().copied().filter(|&c| !is_blank(c)).collect());
    (n > 0).then(|| (&body[..n], words.collect()))
}

/// A record's front matter, the lines the judgement reads.
#[derive(Default)]
struct Record {
    id: Vec<u8>,
    kind: Vec<u8>,
    updated: Vec<u8>,
    /// The last of its `stages:`.
    stage: Vec<u8>,
}

impl Record {
    /// The front matter, its first line `---` and ending at the next; none
    /// when it does not.
    fn read(text: &[u8]) -> Option<Record> {
        let rows = lines(text);
        let (first, rest) = rows.split_first()?;
        let end = rest.iter().position(|l| *l == b"---")?;
        if *first != b"---" {
            return None;
        }
        let mut r = Record::default();
        for &line in &rest[..end] {
            if line.starts_with(b"id:") {
                r.id = value(line);
            } else if line.starts_with(b"type:") {
                r.kind = value(line);
            } else if line.starts_with(b"updated:") {
                r.updated = value(line);
            } else if let Some(stage) = stage_entry(line) {
                r.stage = stage;
            }
        }
        Some(r)
    }
}

/// What follows a line's key, its blanks and one quote at each end dropped.
fn value(line: &[u8]) -> Vec<u8> {
    let v = line.iter().position(|&c| c == b':').map_or(line, |i| &line[i + 1..]);
    let v = trim_end(trim_start(v, is_blank), is_blank);
    let v = v.strip_prefix(b"\"").unwrap_or(v);
    v.strip_suffix(b"\"").unwrap_or(v).to_vec()
}

/// `<blanks>- {… stage: <word>, …}`: the word.
fn stage_entry(line: &[u8]) -> Option<Vec<u8>> {
    let body = trim_start(line, is_blank);
    if body.len() == line.len() {
        return None;
    }
    let map = trim_start(body.strip_prefix(b"-")?, is_blank).strip_prefix(b"{")?;
    let mut rest = &map[find(map, b"stage:")? + 6..];
    while let Some(i) = find(rest, b"stage:") {
        rest = &rest[i + 6..];
    }
    let word = trim_start(rest, is_blank);
    let word = match word.iter().position(|&c| c == b',' || c == b'}') {
        Some(end) => trim_end(&word[..end], is_blank),
        None => word,
    };
    Some(word.iter().copied().filter(|&c| c != b'"').collect())
}

/// Whether the value has a date's shape, `YYYY-MM-DD`: the two are only
/// ordered, never read against a calendar.
fn dated(v: &[u8]) -> bool {
    v.len() == 10 && v.iter().enumerate().all(|(i, c)| if i == 4 || i == 7 { *c == b'-' } else { c.is_ascii_digit() })
}

#[cfg(test)]
mod tests {
    use super::*;

    const MANIFEST: &[u8] = b"id: x\nstages:\n  prd: [draft, done]\n  ticket: [proposed, ready, build, done]\nother: 1\n  ticket: [done]\n";

    fn record(updated: &str, stage: &str) -> Vec<u8> {
        format!("---\nid: T-5\ntype: \"ticket\"\nupdated: {updated}\nstages:\n  - {{stage: proposed, at: x}}\n  - {{stage: {stage}, at: 2026-01-01}}\n---\nid: T-6\n").into_bytes()
    }

    fn judged(theirs: (&str, &str), ours: (&str, &str)) -> Option<String> {
        later(b"T-5", MANIFEST, &record(theirs.0, theirs.1), &record(ours.0, ours.1))
    }

    #[test]
    fn a_later_date_or_a_later_stage_supersedes_the_edit() {
        assert!(judged(("2026-02-02", "ready"), ("2026-02-01", "done")).unwrap().starts_with("updated 2026-02-02, later"));
        assert_eq!(judged(("2026-02-01", "build"), ("2026-02-02", "ready")).unwrap(), "stage build, after the edit's ready");
        assert!(judged(("2026-02-01", "ready"), ("2026-02-01", "ready")).is_some());
        // The shape is what is asked, as the sh hook asked it.
        assert!(judged(("2026-02-30", "ready"), ("2026-02-01", "ready")).is_some());
    }

    #[test]
    fn an_edit_as_far_on_and_newer_or_one_that_does_not_rank_is_kept() {
        assert_eq!(judged(("2026-02-01", "ready"), ("2026-02-02", "ready")), None);
        assert_eq!(judged(("2026-02-01", "ready"), ("2026-02-01", "build")), None);
        assert_eq!(judged(("2026-02-02", "nowhere"), ("2026-02-01", "ready")), None);
        assert_eq!(judged(("soon", "done"), ("2026-02-01", "ready")), None);
        assert_eq!(later(b"T-9", MANIFEST, &record("2026-02-02", "done"), &record("2026-02-01", "ready")), None);
        assert_eq!(later(b"T-5", MANIFEST, b"no front matter", &record("2026-02-01", "ready")), None);
    }

    #[test]
    fn an_empty_stage_list_ranks_nothing() {
        let bare = b"---\nid: T-5\ntype: ticket\nupdated: 2026-02-01\n---\n";
        assert_eq!(later(b"T-5", b"stages:\n  ticket: []\n", bare, bare), None);
    }

    #[test]
    fn a_record_is_one_file_of_one_item() {
        assert_eq!(item_of(b".factory/items/T-5/ticket.md"), Some(&b"T-5"[..]));
        for p in ["README.md", ".factory/items/T-5/a/b.md", ".factory/items/.x/t.md", ".factory/items/T-5/.t.md", ".factory/items/T-5/t.txt", ".factory/items/t.md"] {
            assert_eq!(item_of(p.as_bytes()), None, "{p}");
        }
    }
}
