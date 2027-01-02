//! The refusals: a PR is green and mergeable, iterated and reviewed at its
//! head, and moves the shared layer only as a release or under a fragment of
//! its own — or nothing happens. And the line /implement leaves in its body.

use super::{factory_id, note, number, Land, Read, Step};
use crate::history::files_section;
use crate::sibling::{command, envelope, field, is_iso, run as ran, s};
use crate::{ere, sibling};

/// What the trace records at the head: merge.land's fields, and the
/// verifier's word for the lane.
pub(super) struct AtHead {
    pub fields: Vec<String>,
    pub verified: Verified,
}

/// The latest verify.verdict's outcome at the head, and its disputed pins.
pub(super) struct Verified {
    pub outcome: &'static str,
    pub disputed: String,
}

/// The paths the PR's own diff changes, and those the manifest names.
pub(super) struct Moved {
    pub paths: String,
    pub listed: Vec<String>,
}

/// The shared-layer value, only when it is a version: anything else is no
/// release and is never typed into a tag.
pub(super) fn layer_version(text: &str) -> &str {
    text.lines()
        .filter_map(|l| l.strip_prefix("shared-layer:"))
        .map(|v| v.trim_matches(' '))
        .find(|v| ere::matches(v, "[0-9]{1,6}[.][0-9]{1,6}[.][0-9]{1,6}"))
        .unwrap_or_default()
}

/// The new version, when the shared-layer line moved to one. A release's own
/// question too.
pub(super) fn bumped<'a>(before: &str, after: &'a str) -> Option<&'a str> {
    Some(layer_version(after)).filter(|v| !v.is_empty() && *v != layer_version(before))
}

/// The paths a fragment's `Moves:` lines name.
fn moves(fragment: &str) -> Vec<String> {
    let blank = |c: char| c.is_ascii_whitespace() || c == '\x0b';
    let clean = fragment.replace('\r', "");
    clean
        .lines()
        .filter_map(|l| l.strip_prefix("Moves:"))
        .map(|p| p.trim_matches(blank))
        .filter(|p| !p.is_empty() && !p.contains(blank))
        .map(str::to_string)
        .collect()
}

/// The handle and tier of the one landing line a body holds, of its one shape:
/// a second line opening with the marker, or a malformed one, leaves nothing.
fn line_of(body: &str) -> Option<(String, String)> {
    const SHAPE: &str = "<!-- implement: ticket=[#T][-0-9]{1,10} tier=[a-z][a-z0-9-]{0,31} -->";
    let clean = body.replace('\r', "");
    let mut marked = clean.lines().filter(|l| l.starts_with("<!-- implement:"));
    let line = marked.next().filter(|_| marked.next().is_none()).filter(|l| ere::matches(l, SHAPE))?;
    let (ticket, tier) = line.strip_prefix("<!-- implement: ticket=")?.strip_suffix(" -->")?.split_once(" tier=")?;
    let handle = match ticket.strip_prefix('#') {
        Some(n) => number(n) && n.len() <= 9,
        None => factory_id(ticket),
    };
    handle.then(|| (ticket.into(), tier.into()))
}

impl Land {
    /// Step 1: Green and mergeable. Right after a merge the forge recomputes the PRs
    /// left open and answers UNKNOWN: such an answer is read again, bounded,
    /// and the state then read is the one judged (T-197).
    pub(super) fn green(&mut self) -> Step<()> {
        self.read_state()?;
        let unknown = |l: &Land| l.field("state") != "MERGED" && (l.field("mergeStateStatus") == "UNKNOWN" || l.field("mergeable") == "UNKNOWN");
        let mut again = 0;
        while unknown(self) && again < self.tries {
            self.nap();
            again += 1;
            self.read_state()?;
        }
        let waited = match again {
            0 => String::new(),
            n => format!(" after it waited {}s ({n} reads again, {}s apart)", n * self.seconds, self.seconds),
        };
        let f = |n: &str| self.field(n);
        let state = f("state");
        if state == "MERGED" {
            self.merged = self.merged_by_this_run()?;
            if self.merged {
                return Ok(());
            }
        }
        if state != "OPEN" {
            return Err(self.refuse(&format!("it is {state}, not open")));
        }
        let f = |n: &str| self.field(n);
        if f("isDraft") != "false" {
            return Err(self.refuse("it is a draft"));
        }
        if f("reviewDecision") == "CHANGES_REQUESTED" {
            return Err(self.refuse("a human review requests changes"));
        }
        if f("mergeable") != "MERGEABLE" {
            return Err(self.refuse(&format!("it is not mergeable ({}){waited} — send it to /pr-iterate", f("mergeable"))));
        }
        let merge = f("mergeStateStatus");
        match merge.as_str() {
            "CLEAN" | "HAS_HOOKS" | "UNSTABLE" => {}
            "BEHIND" => return Err(self.refuse("it is behind its base — a train updates it through the forge first")),
            _ => return Err(self.refuse(&format!("its merge state is {merge}, not clean{waited}"))),
        }
        // A check that did not pass is excused only when its job never ran
        // (ADR-0057); UNSTABLE is clean on that excuse alone.
        let why = match self.gh(&["pr", "checks", &self.args.pr]).code {
            Some(0) if merge != "UNSTABLE" || self.checks_unrun_only() => return Ok(()),
            Some(0) => format!("its merge state is UNSTABLE, not clean{waited}"),
            Some(1) if self.checks_unrun_only() => return Ok(()),
            Some(8) => "its checks are still pending — not green yet".into(),
            _ => "its checks are not green".into(),
        };
        Err(self.refuse(&why))
    }

    /// Each event of a kind on the PR stamped at or after the head commit's
    /// date: its outcome, and its data map's `key`. The subject, stamp and
    /// outcome are read from the envelope alone, so no data key reads as one.
    fn since_head(&self, kind: Read, key: &str) -> Vec<(String, String)> {
        let or_dash = |v: Option<&[u8]>| v.map_or_else(|| "-".into(), s);
        self.events_on(&self.pr_subject(), kind)
            .iter()
            .map(|l| envelope(l))
            .filter(|(e, _)| field(e, "ts").is_some_and(|ts| ts >= self.head_at.as_bytes()))
            .map(|(e, m)| (or_dash(field(e, "outcome")), or_dash(field(m, key))))
            .collect()
    }

    /// Step 1b: An iteration and a review at the head commit (#630, #673, ADR-0019).
    /// An iteration counts on any outcome; a review as an Axis-1 verdict on any
    /// but `blocked` (ADR-0032). What the verifier said rides along, recorded
    /// and never checked here (runtime/R214, R215).
    pub(super) fn at_head(&mut self) -> Step<AtHead> {
        self.read_head();
        let mut verified = Verified { outcome: "none", disputed: String::new() };
        if !self.traced() {
            note(&format!("the trace is unconfigured — whether /pr-iterate ran and /review-pr recorded a verdict at the head of PR #{} is not checked", self.args.pr));
            return Ok(AtHead { fields: Vec::new(), verified });
        }
        let (mut iterated, mut reviewed, mut blocked) = (false, false, false);
        if is_iso(self.head_at.as_bytes()) {
            iterated = !self.since_head(Read::PrIterate, "axis").is_empty();
            for (outcome, axis) in self.since_head(Read::ReviewVerdict, "axis") {
                reviewed |= axis == "1" && outcome != "blocked";
                blocked |= axis == "1" && outcome == "blocked";
            }
            if let Some((outcome, disputed)) = self.since_head(Read::VerifyVerdict, "disputed").pop() {
                verified.outcome = ["pass", "blocked", "unavailable"].into_iter().find(|o| *o == outcome).unwrap_or("none");
                verified.disputed = disputed;
            }
        } else {
            self.head_at = "<undated>".into();
        }
        // One refusal names every check that failed, so an operator learns both
        // overrides from one run.
        let a = &self.args;
        let mut missing = Vec::new();
        if !iterated && a.no_iteration.is_empty() {
            missing.push(format!("no /pr-iterate iteration — run /pr-iterate {}, or land it with --no-iteration '<reason>'", a.pr));
        }
        if !reviewed && a.no_review.is_empty() {
            let none = if blocked {
                "only a blocked /review-pr Axis-1 verdict, which is no review"
            } else {
                "no /review-pr Axis-1 verdict"
            };
            missing.push(format!("{none} — run /review-pr on it, or land it with --no-review '<reason>'"));
        }
        // Refusing a merge already made would leave it unrecorded.
        if !missing.is_empty() && !self.merged {
            return Err(self.refuse(&format!("at its head commit {} ({}) the trace records {}", self.head, self.head_at, missing.join("; "))));
        }
        let mut fields = Vec::new();
        for (seen, word, why, what, flag) in [
            (iterated, "iterated", &a.no_iteration, "/pr-iterate iteration", "--no-iteration"),
            (reviewed, "reviewed", &a.no_review, "/review-pr verdict", "--no-review"),
        ] {
            if seen {
                fields.push(format!("data.{word}=yes"));
                continue;
            }
            note(&format!("no {what} at the head commit {} — landing on {flag}, recorded", self.head));
            let why = if why.is_empty() { "the retry of a merge already made was not given the flag" } else { why };
            fields.push(format!("data.{word}=no"));
            fields.push(format!("data.{}={why}", flag.trim_start_matches('-').replace('-', "_")));
        }
        fields.push(format!("data.verified={}", verified.outcome));
        Ok(AtHead { fields, verified })
    }

    /// Step 1c: The shared layer moves only as a release (#728, ADR-0025), or under
    /// a fragment the PR's own diff adds or changes (ADR-0053). A diff that
    /// cannot be read refuses: this vouches for nothing it did not see.
    pub(super) fn shared_layer(&self) -> Step<Moved> {
        const UNREAD: &str = "its diff could not be read to check the shared layer";
        let (base, head) = (&self.base, &self.head);
        let unread = |why: String| self.refuse(&format!("{why}, so {UNREAD}"));
        if head == "<unnamed>" {
            return Err(unread("the forge did not name its head commit".into()));
        }
        if !self.git(&["fetch", "-q", "origin", base, &format!("refs/pull/{}/head", self.args.pr)]).ok() {
            return Err(unread(format!("fetching origin {base} and the PR's head failed")));
        }
        let mb = self
            .git_text(&["merge-base", &format!("refs/remotes/origin/{base}"), head])
            .filter(|m| !m.is_empty())
            .ok_or_else(|| unread(format!("its head {head} has no merge base with origin/{base} here")))?;
        // quotePath off: a listed path git would print quoted must still match.
        let mut diff = command("git");
        diff.env("GIT_CONFIG_COUNT", "1").env("GIT_CONFIG_KEY_0", "core.quotePath").env("GIT_CONFIG_VALUE_0", "false");
        diff.arg("-C").arg(&self.root).args(["diff", "--name-only", "--no-renames", &mb, head]);
        let diff = ran(diff, None);
        if !diff.ok() {
            return Err(unread(format!("git could not diff {mb}..{head}")));
        }
        let paths = s(&diff.text());
        let version = |at: &str| {
            self.git_text(&["show", &format!("{at}:VERSION")])
                .ok_or_else(|| unread("VERSION could not be read at its merge base and head".into()))
        };
        let (before, after) = (version(&mb)?, version(head)?);
        // The list is read at both ends, so a file joining or leaving counts.
        let mut manifest = files_section(&before);
        manifest.extend(files_section(&after));
        if manifest.is_empty() {
            return Err(unread("VERSION's files: list reads empty at its merge base and head".into()));
        }
        let listed: Vec<String> = paths.lines().filter(|p| manifest.iter().any(|m| m == p)).map(str::to_string).collect();
        let bump = bumped(&before, &after);
        if bump.is_none() && listed.is_empty() {
            return Ok(Moved { paths, listed });
        }
        let tree = self
            .git_text(&["ls-tree", "--name-only", head, "--", ".unreleased/"])
            .ok_or_else(|| unread(format!("the fragments under .unreleased/ at its head {head} could not be listed")))?;
        let fragments: Vec<&str> = tree.lines().filter(|f| ere::matches(f, "[.]unreleased/[^/]+[.]md")).collect();
        let spaced = |v: &[&str]| v.iter().map(|p| format!("{p} ")).collect::<String>();
        if let Some(v) = bump {
            // A release folds every fragment on its base into its notes, so a
            // bump whose head holds one would ship a move its notes miss.
            if fragments.is_empty() {
                return Ok(Moved { paths, listed });
            }
            return Err(self.refuse(&format!("it bumps the shared layer to {v} while its head still holds fragments — {}— and a release folds every fragment into UPDATING.md and VERSION's history note, then deletes it (the kit's ADR-0053)", spaced(&fragments))));
        }
        let (mut vouched, mut bad) = (Vec::new(), String::new());
        for f in fragments.iter().filter(|f| paths.lines().any(|p| p == **f)) {
            let Some(text) = self.git_text(&["show", &format!("{head}:{f}")]) else {
                bad += &format!("fragment {f} could not be read at the head; ");
                continue;
            };
            for m in moves(&text) {
                if !manifest.contains(&m) {
                    bad += &format!("{f} names {m}, a path not on VERSION's files: list; ");
                }
                vouched.push(m);
            }
        }
        let unnamed: Vec<&str> = listed.iter().filter(|p| !vouched.contains(p)).map(String::as_str).collect();
        if unnamed.is_empty() && bad.is_empty() {
            return Ok(Moved { paths, listed });
        }
        let shown = |t: &str| Some(layer_version(t)).filter(|v| !v.is_empty()).unwrap_or("no version").to_string();
        let mut why = String::new();
        if !unnamed.is_empty() {
            why = format!(
                "it moves the shared layer — {}— with no new version on VERSION's shared-layer line ({} at its merge base, {} at its head) and no fragment of its own naming it; ",
                spaced(&unnamed),
                shown(&before),
                shown(&after)
            );
        }
        Err(self.refuse(&format!("{why}{bad}a shared-layer change is a release (AGENTS.md hard rule 3), taken once per wave: add .unreleased/<ticket id>.md with one 'Moves: <path>' line per listed path the PR moves (the kit's ADR-0053), or bump the minor in VERSION, record it in UPDATING.md, re-capture the pinned transcripts")))
    }

    /// The ticket, and the tier when /implement opened the PR (#480). The body
    /// is untrusted text: matched against one fixed shape, never spliced into
    /// an event. An issue number on the line names no ticket; a factory id
    /// names the ticket of a PR that closes none (runtime/R243).
    pub(super) fn landing_line(&mut self) -> Option<String> {
        let line = self.body().and_then(|b| line_of(&s(&b))).filter(|(_, tier)| {
            // One argument, one bounded line, never the body.
            ran(self.tool("vocab.sh", &[&format!("Tier: {tier}")]), None).ok()
        });
        if self.ticket.is_empty() {
            self.ticket = self.field("ticket");
        }
        if let (true, Some((t, _))) = (self.ticket.is_empty(), &line) {
            if factory_id(t) {
                self.ticket.clone_from(t);
            }
        }
        self.tref = if self.ticket.is_empty() || self.ticket.starts_with("T-") { self.ticket.clone() } else { format!("#{}", self.ticket) };
        line.filter(|(t, _)| self.ticket.is_empty() || *t == self.tref).map(|(_, tier)| tier)
    }
}

/// The decision-log ids in a PR body, struck rows counted and a fenced log no
/// log (the kit's ADR-0038): a count, never a cell.
pub(super) fn decisions(body: &[u8]) -> usize {
    let clean: Vec<u8> = body.iter().copied().filter(|&c| c != b'\r').collect();
    let mut table = false;
    let mut n = 0;
    for l in crate::requirement::fence_strip(&sibling::lines(&clean)) {
        if l == b"<!-- decision-log -->" {
            table = true;
            continue;
        }
        table &= l.first() == Some(&b'|');
        if table {
            let id: Vec<u8> = l.split(|&c| c == b'|').nth(1).unwrap_or_default().iter().copied().filter(|c| !b" ~".contains(c)).collect();
            n += usize::from(id.strip_prefix(b"D-").is_some_and(sibling::digits));
        }
    }
    n
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_bump_is_a_new_version_and_nothing_else() {
        assert_eq!(bumped("shared-layer: 0.1.0\n", "# n\nshared-layer: 0.2.0 \n"), Some("0.2.0"));
        assert_eq!(bumped("shared-layer: 0.1.0\n", "shared-layer: 0.1.0\n"), None);
        assert_eq!(bumped("shared-layer: 0.1.0\n", "shared-layer: next\n"), None);
    }

    #[test]
    fn the_landing_line_is_one_line_of_one_shape() {
        let l = "<!-- implement: ticket=T-121 tier=implementer -->";
        assert_eq!(line_of(&format!("x\r\n{l}\r\n")), Some(("T-121".into(), "implementer".into())));
        assert_eq!(line_of(&format!("{l}\n{l}\n")), None);
        assert_eq!(line_of("<!-- implement: ticket=#7; tier=implementer -->"), None);
        assert_eq!(line_of("<!-- implement: ticket=#1234567890 tier=implementer -->"), None);
    }

    #[test]
    fn a_fragments_moves_are_whole_single_paths() {
        assert_eq!(moves("Moves: a.sh\r\nMoves: b c\nMoves:\nmoves: d\nMoves:\te.sh \n"), ["a.sh", "e.sh"]);
    }

    #[test]
    fn a_struck_decision_counts_and_a_fenced_log_does_not() {
        let log = "<!-- decision-log -->\n| Decision | x |\n| --- | --- |\n| ~~D-1~~ | a |\n| D-2 | b |\n\n| D-3 | out |\n";
        assert_eq!(decisions(log.as_bytes()), 2);
        assert_eq!(decisions(format!("```\n{log}```\n").as_bytes()), 0);
    }
}
