//! The worker contract the broker holds a report to before it asks the forge
//! anything (`.agents/prompts/review-worker.md`), and what a verifier's report
//! answers besides: the pins and the kit findings staged for its run. Pure
//! reading — every violation is returned, in the order the report shows them,
//! and nothing here posts, records or prints.
//!
//! The report is untrusted bytes, read as the sh broker's awk read them in
//! the C locale: a tag is an emoji, so a class of "not a letter or digit"
//! spans its bytes.

use crate::requirement::{cat, is_blank, lines, trim_end, trim_start, trim_with};
use crate::risk::num;
use crate::sibling::{digits, find};

/// The severity headings, in the order a report carries them.
pub const SEVERITIES: [&str; 4] = ["CRITICAL", "HIGH", "MEDIUM", "LOW"];

/// /review-pr's NO-LENS.md verdict: no lens ran. The forward's header names
/// it too, where tests/review-pr-output.test.sh reads it.
pub const NO_LENS_VERDICT: &str = "BLOCKED — no lens ran; this is not a review";

/// One standards finding, `**<id>** `<path>:<line>` — …`.
pub struct Finding {
    pub id: Vec<u8>,
    pub severity: &'static str,
    pub path: Vec<u8>,
    pub line: Vec<u8>,
    /// Its text, each line ended, the bullet it opened with dropped.
    pub body: Vec<u8>,
}

/// A report that meets the contract.
pub struct Report {
    /// The full sha its `REVIEWED:` line names, in lower case.
    pub reviewed: Vec<u8>,
    /// The `VERDICT:` line whole, and its sentence.
    pub verdict_line: Vec<u8>,
    pub verdict: Vec<u8>,
    /// The verdict's outcome word: `pass` or `blocked`.
    pub outcome: &'static str,
    pub no_lens: bool,
    pub findings: Vec<Finding>,
    /// The confirm-list's tagged lines, in order.
    pub behavior: Vec<Vec<u8>>,
}

/// What a violation says, one per entry.
pub type Violations = Vec<Vec<u8>>;

/// Where in the report a line sits.
#[derive(Clone, Copy, PartialEq)]
enum Section {
    Before,
    /// Under the severity heading of this index.
    Severity(usize),
    /// Under `## Axis 2`: findings are over, tags open.
    Behavior,
}

/// The line past the bytes that are neither letters nor digits.
fn past_marks(line: &[u8]) -> &[u8] {
    trim_start(line, |c| !c.is_ascii_alphanumeric())
}

/// The first 80 bytes, as a message quotes a line.
fn head80(line: &[u8]) -> &[u8] {
    &line[..line.len().min(80)]
}

/// `^[-*][ \t]+` dropped.
fn unbulleted(line: &[u8]) -> &[u8] {
    match line {
        [b'-' | b'*', c, ..] if is_blank(*c) => trim_start(&line[1..], is_blank),
        _ => line,
    }
}

/// `^##[ \t]+Axis[ \t]*<n>`.
fn is_axis(line: &[u8], n: u8) -> bool {
    line.strip_prefix(b"##")
        .filter(|r| r.first().is_some_and(|&c| is_blank(c)))
        .and_then(|r| trim_start(r, is_blank).strip_prefix(b"Axis"))
        .is_some_and(|r| trim_start(r, is_blank).first() == Some(&n))
}

/// The severity a `#### <NAME>` heading names.
fn severity_heading(line: &[u8]) -> Option<usize> {
    let name = trim_end(line.strip_prefix(b"#### ")?, is_blank);
    SEVERITIES.iter().position(|s| s.as_bytes() == name)
}

/// `[Nn]one found` after the line's marks.
fn states_absence(line: &[u8]) -> bool {
    let l = past_marks(line);
    l.starts_with(b"None found") || l.starts_with(b"none found")
}

/// The id and the text after it when a line opens a finding,
/// `**[CHML]-<n>**`, bulleted or not.
fn finding_id(line: &[u8]) -> Option<(&[u8], &[u8])> {
    let rest = unbulleted(line).strip_prefix(b"**")?;
    let end = find(rest, b"**")?;
    let id = &rest[..end];
    let ok = matches!(id, [b'C' | b'H' | b'M' | b'L', b'-', n @ ..] if digits(n));
    ok.then(|| (id, trim_start(&rest[end + 2..], is_blank)))
}

/// A finding's `` `<path>:<line>` ``; a range is its first line (T-212).
fn location(rest: &[u8]) -> Option<(Vec<u8>, Vec<u8>)> {
    let rest = rest.strip_prefix(b"`")?;
    let loc = &rest[..rest.iter().position(|&c| c == b'`')?];
    let colon = loc.iter().rposition(|&c| c == b':')?;
    let (path, at) = (&loc[..colon], &loc[colon + 1..]);
    let first = match at.iter().position(|&c| c == b'-') {
        Some(d) if digits(&at[..d]) && digits(&at[d + 1..]) => {
            if num(&at[d + 1..]) < num(&at[..d]) {
                return None;
            }
            &at[..d]
        }
        _ => at,
    };
    (!path.is_empty() && digits(first) && num(first) != 0.0).then(|| (path.to_vec(), first.to_vec()))
}

/// `fix:` and something after it, past the line's marks.
fn is_fix(line: &[u8]) -> bool {
    past_marks(line).strip_prefix(b"fix:").is_some_and(|r| !trim_start(r, is_blank).is_empty())
}

/// A confirm-list item: its tag right after the marks, bulleted or not.
fn is_tagged(line: &[u8]) -> bool {
    let opens = |l: &[u8]| {
        let l = trim_start(l, |c| !c.is_ascii_alphanumeric() && !b"#`*".contains(&c));
        [&b"UNSPECIFIED"[..], b"MISSING", b"MIXED COMMIT", b"SPECIFIED"]
            .iter()
            .any(|t| l.strip_prefix(*t).is_some_and(|r| r.first().is_none_or(|&c| is_blank(c))))
    };
    opens(line) || opens(unbulleted(line))
}

/// The report's `REVIEWED:` value, or why the first line is none.
fn reviewed_of(line: &[u8]) -> Result<Vec<u8>, Vec<u8>> {
    let sha = line.strip_prefix(b"REVIEWED:").map(|r| trim_with(r, is_blank)).unwrap_or_default();
    if sha.is_empty() || !sha.iter().all(u8::is_ascii_hexdigit) {
        return Err(cat(&["the first line is not REVIEWED: <sha> — it reads: ".as_bytes(), head80(line)]));
    }
    if sha.len() != 40 {
        let n = sha.len();
        return Err(cat(&[format!("the REVIEWED line carries {n} hex characters, not a full 40-character sha: ").as_bytes(), line]));
    }
    Ok(sha.to_ascii_lowercase())
}

/// The verdict sentence's opening, the contract's "blocking or not": the
/// outcome word it carries, if any.
fn outcome_of(verdict: &[u8]) -> Option<&'static str> {
    let v = verdict.to_ascii_lowercase();
    if [&b"not blocking"[..], b"no blocking", b"no findings"].iter().any(|w| v.starts_with(w)) {
        return Some("pass");
    }
    v.starts_with(b"blocking").then_some("blocked")
}

/// Hold a report to the contract: what it says, or every violation in it.
pub fn read(text: &[u8]) -> Result<Report, Violations> {
    let mut bad: Violations = Vec::new();
    let (mut reviewed, mut verdict_line) = (Vec::new(), None::<Vec<u8>>);
    let (mut axis1, mut axis2) = (false, false);
    let mut section = Section::Before;
    // The next severity heading expected; which were seen, which state absence.
    let (mut want, mut seen, mut absent) = (0, [false; 4], [false; 4]);
    let mut findings: Vec<Finding> = Vec::new();
    let mut fixed: Vec<bool> = Vec::new();
    let mut open = false;
    let mut behavior: Vec<Vec<u8>> = Vec::new();

    for (n, &line) in lines(text).iter().enumerate() {
        if n == 0 {
            match reviewed_of(line) {
                Ok(sha) => reviewed = sha,
                Err(why) => bad.push(why),
            }
        } else if verdict_line.is_none() && line.starts_with(b"VERDICT:") {
            verdict_line = Some(line.to_vec());
        } else if is_axis(line, b'1') {
            axis1 = true;
            open = false;
        } else if is_axis(line, b'2') {
            axis2 = true;
            section = Section::Behavior;
            open = false;
        } else if let Some(h) = severity_heading(line) {
            open = false;
            if want == 4 {
                bad.push(cat(&[b"a fifth severity heading: ", line]));
            } else if h != want {
                bad.push(
                    format!(
                        "severity heading out of order: found #### {} where #### {} was expected",
                        SEVERITIES[h], SEVERITIES[want]
                    )
                    .into_bytes(),
                );
            } else {
                want += 1;
                section = Section::Severity(h);
                seen[h] = true;
            }
        } else {
            if let Section::Severity(sev) = section {
                if !open && states_absence(line) {
                    absent[sev] = true;
                    continue;
                }
                if let Some((id, rest)) = finding_id(line) {
                    let shown = String::from_utf8_lossy(id);
                    let name = SEVERITIES[sev];
                    if id[0] != name.as_bytes()[0] {
                        bad.push(format!("finding {shown} sits under #### {name} — IDs are C-1, H-1, M-1, L-1 …, numbered from 1 within their own severity").into_bytes());
                    }
                    let at = location(rest);
                    if at.is_none() {
                        bad.push(format!("finding {shown} carries no readable `path:line` — the shape is **<ID>** `<file>:<line>` — <text>, and a location the broker cannot read is a finding it cannot anchor").into_bytes());
                    }
                    let (path, at) = at.unwrap_or_default();
                    findings.push(Finding { id: id.to_vec(), severity: name, path, line: at, body: cat(&[unbulleted(line), b"\n"]) });
                    fixed.push(false);
                    open = true;
                    continue;
                }
            }
            if open {
                if trim_start(line, is_blank).is_empty() {
                    open = false;
                } else if let (Some(f), Some(fix)) = (findings.last_mut(), fixed.last_mut()) {
                    *fix |= is_fix(line);
                    f.body.extend_from_slice(line);
                    f.body.push(b'\n');
                }
            } else if matches!(section, Section::Severity(3) | Section::Behavior) && is_tagged(line) {
                behavior.push(unbulleted(line).to_vec());
            }
        }
    }

    if verdict_line.is_none() {
        bad.push(b"no VERDICT: line".to_vec());
    }
    if want < 4 {
        bad.push(format!("the severity heading #### {} is missing — all four appear, in order, always", SEVERITIES[want]).into_bytes());
    }
    if !axis1 {
        bad.push("no `## Axis 1` heading — the standards axis opens with it".into());
    }
    if !axis2 {
        bad.push("no `## Axis 2` heading — the behavior confirm-list opens with it, and the broker never writes a confirm-list the worker did not".into());
    }
    for (i, name) in SEVERITIES.iter().enumerate() {
        if seen[i] && !absent[i] && !findings.iter().any(|f| f.severity == *name) {
            bad.push(format!("the #### {name} section holds no finding and does not state absence — an empty heading carries the line `— none found.`, so that absence is stated and never inferred").into_bytes());
        }
    }
    for (f, _) in findings.iter().zip(&fixed).filter(|(_, fix)| !**fix) {
        bad.push(cat(&[b"finding ", &f.id, " carries no `↳ fix:` line — a finding without the concrete change is half a finding".as_bytes()]));
    }
    if axis2 && behavior.is_empty() {
        bad.push("the `## Axis 2` section holds no item opening with its tag (⚠️ UNSPECIFIED, ❌ MISSING, 🔀 MIXED COMMIT, ✅ SPECIFIED) — a confirm-list the broker cannot read is not one it may publish as empty".into());
    }

    let verdict_line = verdict_line.unwrap_or_default();
    let verdict = trim_with(verdict_line.strip_prefix(b"VERDICT:").unwrap_or_default(), is_blank).to_vec();
    let mut outcome = outcome_of(&verdict);
    let mut no_lens = false;
    // The no-lens verdict (#817): a sentence whose first word is "blocked", in
    // any case, is that line exactly, over a report no lens raised anything in.
    if says_blocked(&verdict) {
        if verdict != NO_LENS_VERDICT.as_bytes() {
            bad.push(format!("a VERDICT opening with BLOCKED is the no-lens verdict, and its one shape is: VERDICT: {NO_LENS_VERDICT}").into_bytes());
        } else if !findings.is_empty() {
            bad.push("the verdict says no lens ran, yet the report carries a finding — no lens ran means no lens raised one".into());
        } else {
            no_lens = true;
            outcome = Some("blocked");
        }
    }
    // An opening that is none of the contract's words carries no outcome, and
    // the trace refuses a verdict without one (ADR-0034, #832).
    if outcome.is_none() && bad.is_empty() {
        bad.push(cat(&["the VERDICT line opens with none of the contract's words — not blocking, no blocking, no findings, blocking — so it carries no outcome: ".as_bytes(), &verdict_line]));
    }
    match outcome {
        Some(outcome) if bad.is_empty() => Ok(Report { reviewed, verdict_line, verdict, outcome, no_lens, findings, behavior }),
        _ => Err(bad),
    }
}

/// `^blocked\([^A-Za-z]\|$\)`, in any case.
fn says_blocked(verdict: &[u8]) -> bool {
    let (word, rest) = verdict.split_at(verdict.len().min(7));
    word.eq_ignore_ascii_case(b"blocked") && rest.first().is_none_or(|c| !c.is_ascii_alphabetic())
}

/// A verifier's verdict on one staged kit finding.
pub struct Judged {
    pub id: Vec<u8>,
    pub word: Vec<u8>,
    pub path: Vec<u8>,
    pub line: Vec<u8>,
    /// The words it quotes from that line, tabs read as spaces.
    pub span: Vec<u8>,
}

/// What a verifier's report answers: each staged pin `(id, upheld|disputed)`
/// and each staged finding, in the order the report gives them.
#[derive(Default)]
pub struct Judgments {
    pub pins: Vec<(Vec<u8>, Vec<u8>)>,
    pub findings: Vec<Judged>,
}

impl Judgments {
    pub fn disputed(&self) -> usize {
        self.pins.iter().filter(|(_, w)| w == b"disputed").count()
    }
}

/// The ids a staged file names, one per line before its first tab, each once.
pub fn staged_ids(file: &[u8]) -> Vec<Vec<u8>> {
    let mut ids: Vec<Vec<u8>> = Vec::new();
    for l in lines(file) {
        let id = l.split(|&c| c == b'\t').next().unwrap_or_default();
        if !id.is_empty() && !ids.iter().any(|i| i == id) {
            ids.push(id.to_vec());
        }
    }
    ids
}

/// `<key>` lines, indented or bulleted: what follows the key.
fn answer<'a>(line: &'a [u8], key: &[u8]) -> Option<&'a [u8]> {
    let l = trim_start(line, is_blank);
    unbulleted(l).strip_prefix(key)
}

/// The text before the first ` — `, and the text after it; `None` when there
/// is no dash. A value is trimmed of blanks, its end of a carriage return too.
fn cut(x: &[u8]) -> (&[u8], &[u8]) {
    let dash = " — ".as_bytes();
    match find(x, dash) {
        Some(k) => (trimmed(&x[..k]), &x[k + dash.len()..]),
        None => (b"", b""),
    }
}

fn trimmed(x: &[u8]) -> &[u8] {
    trim_end(trim_start(x, is_blank), |c| is_blank(c) || c == b'\r')
}

/// `[a-z][a-z0-9-]*`: the only shape a verdict word may take into the trace,
/// whatever the vocabulary holds.
fn is_word(w: &[u8]) -> bool {
    w.first().is_some_and(u8::is_ascii_lowercase) && w.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
}

/// `<path>:<line>` in the plain set, the line from 1.
fn evidence(ev: &[u8]) -> Option<(&[u8], &[u8])> {
    let k = ev.iter().rposition(|&c| c == b':')?;
    let (path, line) = (&ev[..k], &ev[k + 1..]);
    let plain = path.first().is_some_and(|&c| c.is_ascii_alphanumeric() || c == b'.' || c == b'_')
        && path.iter().all(|&c| c.is_ascii_alphanumeric() || b"._/-".contains(&c));
    (plain && digits(line) && line[0] != b'0').then_some((path, line))
}

/// Hold a verifier's answers to what was staged for its run: each pin and
/// each finding answered once, in shape, with a word of its closed list
/// (`words`, the vocabulary's `finding-verdict` field). Violations are
/// returned beside the answers: the spans are the caller's to find.
pub fn judge(text: &[u8], pins: &[Vec<u8>], findings: &[Vec<u8>], words: &[Vec<u8>]) -> (Judgments, Violations) {
    let mut got = Judgments::default();
    let mut bad: Violations = Vec::new();
    for line in lines(text) {
        if let Some(x) = answer(line, b"pin:") {
            let (id, rest) = cut(x);
            let word = trimmed(rest);
            if id.is_empty() || word.is_empty() {
                bad.push(cat(&["a pin line not in the shape pin: <id> — <upheld|disputed>: ".as_bytes(), head80(line)]));
            } else if !pins.iter().any(|p| p == id) {
                bad.push(cat(&[b"a pin line for ", id, b", which is no pass row staged for this run"]));
            } else if word != b"upheld" && word != b"disputed" {
                bad.push(cat(&[b"the pin line for ", id, b" says \"", &word[..word.len().min(40)], "\" — a pin is upheld or disputed, no third word".as_bytes()]));
            } else if got.pins.iter().any(|(i, _)| i == id) {
                bad.push(cat(&[b"two pin lines for ", id, " — one per pass row".as_bytes()]));
            } else {
                got.pins.push((id.to_vec(), word.to_vec()));
            }
        } else if let Some(x) = answer(line, b"finding:") {
            let (id, x) = cut(x);
            let (word, x) = cut(x);
            let (ev, x) = cut(x);
            let span = trimmed(x);
            if [id, word, ev, span].iter().any(|v| v.is_empty()) {
                bad.push(cat(&["a finding verdict line not in the shape finding: <id> — <word> — <path>:<line> — <span>: ".as_bytes(), head80(line)]));
            } else if !findings.iter().any(|f| f == id) {
                bad.push(cat(&[b"a finding verdict for ", id, b", which is no kit finding staged for this run"]));
            } else if !is_word(word) || !words.iter().any(|w| w == word) {
                bad.push(cat(&[
                    b"the finding verdict for ",
                    id,
                    b" says \"",
                    &word[..word.len().min(40)],
                    "\" — the vocabulary's finding-verdict field holds ".as_bytes(),
                    &words.join(&b' '),
                    b" ",
                ]));
            } else if let Some((path, at)) = evidence(ev) {
                if got.findings.iter().any(|j| j.id == id) {
                    bad.push(cat(&[b"two finding verdicts for ", id, " — one per staged finding".as_bytes()]));
                } else {
                    let span = span.iter().map(|&c| if c == b'\t' { b' ' } else { c }).collect();
                    got.findings.push(Judged { id: id.to_vec(), word: word.to_vec(), path: path.to_vec(), line: at.to_vec(), span });
                }
            } else {
                bad.push(cat(&[b"the finding verdict for ", id, b" cites no readable <path>:<line> in the plain set: ", head80(ev)]));
            }
        }
    }
    for p in pins.iter().filter(|p| !got.pins.iter().any(|(i, _)| i == *p)) {
        bad.push(cat(&[b"no pin line for ", p, b", a pass row staged for this run"]));
    }
    for f in findings.iter().filter(|f| !got.findings.iter().any(|j| j.id == **f)) {
        bad.push(cat(&[b"no finding verdict for ", f, b", a kit finding staged for this run"]));
    }
    (got, bad)
}

#[cfg(test)]
mod tests {
    use super::*;

    const SHA: &str = "0123456789abcdef0123456789abcdef01234567";

    /// A report with these lines under HIGH and these on the confirm-list.
    fn report(verdict: &str, high: &str, list: &str) -> Vec<u8> {
        format!(
            "REVIEWED: {SHA}\nVERDICT: {verdict}\n\n## Axis 1 — Standards\n\n#### CRITICAL\n— none found.\n\n#### HIGH\n{high}\n\n\
             #### MEDIUM\n— none found.\n\n#### LOW\n— none found.\n\n## Axis 2 — Behavior\n\n{list}\n"
        )
        .into_bytes()
    }

    fn said(text: &[u8]) -> String {
        let bad = read(text).err().expect("the contract refuses it");
        String::from_utf8(bad.join(&b'\n')).unwrap()
    }

    #[test]
    fn a_finding_keeps_its_place_and_its_own_lines() {
        let r = read(&report("not blocking", "- **H-1** `a b/c.sh:7-9` — text\n↳ fix: change it.\n\nprose after a blank", "✅ SPECIFIED ok")).ok().unwrap();
        let f = &r.findings[0];
        assert_eq!((f.id.as_slice(), f.severity, f.path.as_slice(), f.line.as_slice()), (&b"H-1"[..], "HIGH", &b"a b/c.sh"[..], &b"7"[..]));
        assert_eq!(f.body, "**H-1** `a b/c.sh:7-9` — text\n↳ fix: change it.\n".as_bytes());
        assert_eq!((r.outcome, r.no_lens, r.findings.len()), ("pass", false, 1));
    }

    #[test]
    fn a_location_is_a_path_and_a_line_from_one() {
        let at = |l: &str| location(l.as_bytes()).map(|(p, n)| (String::from_utf8(p).unwrap(), String::from_utf8(n).unwrap()));
        assert_eq!(at("`a:b.sh:3` — x"), Some(("a:b.sh".into(), "3".into())));
        for bad in ["`a.sh:0`", "`a.sh:9-7`", "`a.sh`", "`:3`", "a.sh:3", "`a.sh:3-`", "`a.sh:3"] {
            assert_eq!(at(bad), None, "{bad}");
        }
    }

    #[test]
    fn a_broken_report_names_every_violation() {
        let out = said(&report("sure", "**M-1** `a.sh` — no line, no change", "nothing tagged"));
        for want in ["finding M-1 sits under #### HIGH", "M-1 carries no readable `path:line`", "M-1 carries no `↳ fix:` line", "no item opening with its tag"] {
            assert!(out.contains(want), "lacks {want}: {out}");
        }
        assert!(!out.contains("carries no outcome"), "the verdict is judged only once the rest holds");
        assert!(said(&report("sure", "— none found.", "✅ SPECIFIED x")).contains("carries no outcome: VERDICT: sure"));
    }

    #[test]
    fn the_no_lens_verdict_is_one_line_over_no_finding() {
        let r = read(&report(NO_LENS_VERDICT, "— none found.", "✅ SPECIFIED x")).ok().unwrap();
        assert_eq!((r.outcome, r.no_lens), ("blocked", true));
        assert!(said(&report("Blocked: later", "— none found.", "✅ SPECIFIED x")).contains("its one shape is"));
        assert!(said(&report(NO_LENS_VERDICT, "**H-1** `a:1` — x\nfix: y", "✅ SPECIFIED x")).contains("yet the report carries a finding"));
        assert!(!says_blocked(b"blockedness is fine"));
    }

    // The forward's header spells the verdict too, where
    // tests/review-pr-output.test.sh holds it to /review-pr's NO-LENS.md.
    #[test]
    fn the_forward_spells_the_no_lens_verdict_as_the_program_does() {
        let header = include_str!("../../scripts/forge-broker.kit.sh");
        assert!(header.contains(&format!("NO_LENS_VERDICT='{NO_LENS_VERDICT}'")));
    }

    #[test]
    fn a_judgment_answers_each_staged_id_once() {
        let ids = |l: &[&str]| l.iter().map(|i| i.as_bytes().to_vec()).collect::<Vec<_>>();
        let (pins, finds, words) = (ids(&["a/R1", "a/R2"]), ids(&["H-1"]), ids(&["confirmed", "disputed"]));
        let text = "- pin: a/R1 — disputed\npin: a/R2 — upheld\r\nfinding: H-1 — confirmed — a.sh:3 — x\ty — z\n";
        let (got, bad) = judge(text.as_bytes(), &pins, &finds, &words);
        assert!(bad.is_empty());
        assert_eq!((got.disputed(), got.findings[0].span.as_slice()), (1, "x y — z".as_bytes()));
        let text = "pin: a/R1 — maybe\npin: a/R2 — upheld\npin: a/R2 — upheld\nfinding: H-1 — confirmed — /etc/x:3 — y\n";
        let (_, bad) = judge(text.as_bytes(), &pins, &finds, &words);
        let bad = String::from_utf8(bad.join(&b'\n')).unwrap();
        for want in ["no third word", "two pin lines for a/R2", "no readable <path>:<line>", "no pin line for a/R1", "no finding verdict for H-1"] {
            assert!(bad.contains(want), "lacks {want}: {bad}");
        }
        let odd = ids(&["Con_firmed"]);
        let (_, bad) = judge(b"finding: H-1 \xe2\x80\x94 Con_firmed \xe2\x80\x94 a.sh:3 \xe2\x80\x94 y", &[], &finds, &odd);
        assert!(bad[0].starts_with(b"the finding verdict for H-1 says"), "a word off the shape is refused even when the vocabulary holds it");
        assert_eq!(staged_ids(b"a/R1\tx\n\na/R1\ty\nb\n"), ids(&["a/R1", "b"]));
    }
}
