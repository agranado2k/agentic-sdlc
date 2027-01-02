//! The LOW-RISK LANE (ADR-0047, ADR-0049): its holds, in ADR-0047 clause 4's
//! order, the escape of an earlier lane landing handled once, and the notice
//! of a red base. What leaves here is closed tokens, numbers and shas: never a
//! line the policy, the risk rule or the forge wrote (runtime/R102).

use super::forge::url_number;
use super::gate::{decisions, Moved, Verified};
use super::{hex, note, number, Land, Read, Step, Stop};
use crate::gate::{branch, gate_events, trace_lines};
use crate::idempotency;
use crate::json::Value;
use crate::policy;
use crate::requirement::path;
use crate::sibling::{areas, command, envelope, field, find, lines, run as ran, s, say_out};
use crate::stamp::{self, Scratch};
use std::path::Path;
use std::process::Command;

/// The program's own sources as it was built from them: `<blob>\t<path>` a
/// line, sorted (build.rs).
const SOURCES: &str = include_str!(concat!(env!("OUT_DIR"), "/sources.txt"));

/// The steps of an escape's answer in their idempotency keys, each followed by
/// the escaped PR's number: one run may handle several escapes.
const ESCAPE_REVERT: &str = "escape-revert";
const ESCAPE_FIX: &str = "escape-fix";
const ESCAPE_NOTICE: &str = "escape-notice";

/// The step of a red base's notice, followed by the landed PR's number.
const BASE_RED_NOTICE: &str = "base-red-notice";

/// The base's lane policy: the operator it names and the paths it holds.
struct Policy {
    operator: String,
    patterns: String,
}

/// A lane landing something went wrong with, and how the trace says so.
#[derive(Debug, PartialEq)]
struct Escape {
    pr: String,
    sha: String,
    how: String,
}

/// What answered an escape: a revert PR, a fix ticket, or neither.
enum Answer {
    Revert(String),
    Fix(String),
    Notified,
}

/// Why a revert was not pushed: it does not apply, or it could not be made.
enum NoRevert {
    Conflict(String),
    Failed(String),
}

/// 1 to 39 letters, digits and single inner hyphens: a forge login.
fn login(v: &str) -> bool {
    (1..=39).contains(&v.len())
        && !v.starts_with('-')
        && !v.ends_with('-')
        && !v.contains("--")
        && v.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-')
}

/// A hold pattern on a whole path: `*` is any run of bytes, `/` among them.
fn held(p: &[u8], v: &[u8]) -> bool {
    match p.split_first() {
        None => v.is_empty(),
        Some((b'*', rest)) => (0..=v.len()).any(|i| held(rest, &v[i..])),
        Some((c, rest)) => v.first() == Some(c) && held(rest, &v[1..]),
    }
}

/// Each lane landing a failed QA, a revert or a fix names and no lane.escape
/// answers, in the order first named; undone wins over the failed QA.
fn unhandled(landed: &[Vec<u8>], outcomes: &[Vec<u8>], done: &[Vec<u8>]) -> Vec<Escape> {
    fn pr(e: &[u8]) -> Option<&[u8]> {
        let n = field(e, "subject")?.strip_prefix(b"pr:#")?;
        (crate::sibling::digits(n) && n[0] != b'0').then_some(n)
    }
    let word = |e: &[u8], k: &str| s(field(e, k).unwrap_or_default());
    let mut found: Vec<Escape> = Vec::new();
    for l in outcomes {
        let e = envelope(l).0;
        let (Some(n), how) = (pr(e), word(e, "outcome")) else { continue };
        if !["qa-failed", "reverted", "fixed"].contains(&how.as_str()) {
            continue;
        }
        match found.iter_mut().find(|x| x.pr.as_bytes() == n) {
            Some(x) if how != "qa-failed" => x.how = how,
            Some(_) => {}
            None => found.push(Escape { pr: s(n), sha: String::new(), how }),
        }
    }
    for l in landed {
        let (e, m) = envelope(l);
        let sha = word(m, "merge_sha");
        if word(e, "outcome") != "landed" || word(m, "via") != "lane" || sha.len() != 40 || !hex(&sha) {
            continue;
        }
        if let Some(x) = found.iter_mut().find(|x| pr(e) == Some(x.pr.as_bytes())) {
            x.sha = sha;
        }
    }
    found.retain(|x| !x.sha.is_empty() && !done.iter().any(|l| pr(envelope(l).0) == Some(x.pr.as_bytes())));
    found
}

/// Whether a `gate.escape` in a trace's event lines names the branch. None
/// when a gate event there is no JSON.
fn names_branch(events: &str, branch: &str) -> Option<bool> {
    let events: Vec<Value> = gate_events(events).collect::<Option<_>>()?;
    Some(events.iter().any(|e| {
        e.get("kind").and_then(Value::as_str) == Some(Read::GateEscape.kind())
            && e.get("data").and_then(|d| d.get("branch")).and_then(Value::as_str) == Some(branch)
    }))
}

/// An escape's tokens, then each further line: a revert PR's body, a fix
/// ticket's or a notice's.
fn escape_body(e: &Escape, how: &str, areas: &str, more: &[String]) -> String {
    let mut b = format!("lane-escape: {how}\nescaped: pr:#{}\nmerge: {}\nareas: {areas}", e.pr, e.sha);
    for l in more {
        b += "\n";
        b += l;
    }
    b
}

impl Land {
    fn base_ref(&self) -> String {
        format!("refs/remotes/origin/{}", self.base)
    }

    /// A tool beside the forward, run from the kit's root.
    fn at_root(&self, name: &str, args: &[&str]) -> Command {
        let mut c = self.tool(name, args);
        c.current_dir(&self.root);
        c
    }

    /// Print the hold, record it once per PR, head and token, and exit 4. The
    /// verifier's reason follows its token (R104); a sweep holds no PR, so it
    /// records nothing (R101).
    fn hold(&self, token: &str, reason: Option<&str>) -> Stop {
        if !self.args.pr.is_empty() {
            let subject = self.pr_subject();
            let marks = [
                format!("\"subject\":\"{subject}\""),
                "\"outcome\":\"skipped\"".into(),
                "\"via\":\"lane\"".into(),
                format!("\"hold\":\"{token}\""),
                format!("\"head\":\"{}\"", self.head),
            ];
            let held = |l: &Vec<u8>| marks.iter().all(|m| find(l, m.as_bytes()).is_some());
            if !self.events(Some(&subject), Read::MergeLand).iter().any(held) {
                let mut ev = vec![format!("subject={subject}")];
                if !self.ticket.is_empty() {
                    ev.push(format!("related=ticket:{}", self.tref));
                }
                ev.extend(["outcome=skipped".into(), "data.via=lane".into(), format!("data.hold={token}")]);
                ev.extend(reason.map(|r| format!("data.reason={r}")));
                ev.push(format!("data.head={}", self.head));
                self.emit("merge.land", &ev, true);
            }
        }
        let reason = reason.map(|r| format!(" {r}")).unwrap_or_default();
        say_out(format!("lane: held {token}{reason}").as_bytes());
        Stop(4)
    }

    /// An escape the lane could not handle: nothing is recorded for it, the
    /// cause — this program's words and numbers only — goes to stderr, and this
    /// PR holds (R98).
    fn escape_failed(&self, cause: &str) -> Stop {
        note(&format!("lane escape: {cause} — nothing recorded for it; the next lane run tries again"));
        self.hold("escape", None)
    }

    /// `closed`: the lane is open only when the kit's twin of the lane policy,
    /// read at origin's base through the policy reader and the policy parser,
    /// never run, names a forge login (R83).
    fn open_policy(&self) -> Step<Policy> {
        self.lane_policy().ok_or_else(|| self.hold("closed", None))
    }

    fn lane_policy(&self) -> Option<Policy> {
        let r = ran(self.at_root("policy.sh", &["read", "scripts/lane.kit.config.sh", "--base", &self.base_ref()]), None);
        let copy = r.ok().then(|| r.text())?;
        let values = policy::parse(&std::fs::read(self.root.join(path(&copy))).ok()?).ok()?;
        let value = |n: &str| s(values.get(n).unwrap_or_default());
        let operator = value("LANE_OPERATOR").trim_end_matches('\n').to_string();
        login(&operator).then(|| Policy { operator, patterns: value("LANE_HOLD_PATTERNS") })
    }

    /// A merge an earlier attempt of this run made has passed the lane's checks,
    /// so none holds it now: the operator its notice goes to, empty when the
    /// policy no longer names one.
    pub(super) fn judged_before(&self, rec: &mut Vec<String>) -> String {
        rec.push(self.decided());
        self.lane_policy().map(|p| p.operator).unwrap_or_default()
    }

    fn decided(&self) -> String {
        format!("data.decisions={}", decisions(&self.body().unwrap_or_default()))
    }

    /// `drift`: the landing script and the risk rule this run obeys are the
    /// base's, byte for byte (R84) — their files, and, in a kit that holds the
    /// program's sources, the program: the one running, which is the one on
    /// PATH the risk rule will run, was built from the base's sources.
    fn no_drift(&self) -> Step<()> {
        for f in ["land.kit.sh", "risk.sh"] {
            let base = self.git(&["show", &format!("{}:scripts/{f}", self.base_ref())]);
            let here = std::fs::read(self.root.join("scripts").join(f)).unwrap_or_default();
            if !base.ok() || base.text() != crate::requirement::chomp(here) {
                return Err(self.hold("drift", None));
            }
        }
        let built = || holds_sources(&self.root, &self.base_ref(), SOURCES) && the_program_on_path();
        // Either side holding the sources is enough: a checkout that lost its
        // Cargo.toml skips nothing.
        let sourced = self.root.join("Cargo.toml").exists()
            || !self.git(&["rev-list", "-1", &self.base_ref(), "--", "Cargo.toml"]).text().is_empty();
        if sourced && !built() {
            note("the agentic-sdlc program on PATH was not built from origin's base — build it there and put it on PATH; nothing merged");
            return Err(self.hold("drift", None));
        }
        Ok(())
    }

    /// `escape`: the outcome recorder run, then each escape with no
    /// lane.escape yet handled once (R92). Unconfigured, there is nothing to
    /// read.
    fn escapes(&self, op: &str) -> Step<()> {
        if !self.traced() {
            return Ok(());
        }
        let mut recorder = self.trace(&["outcomes"], true);
        recorder.current_dir(&self.root);
        if !ran(recorder, None).ok() {
            return Err(self.escape_failed("the outcome recorder failed"));
        }
        let landed = self.events(None, Read::MergeLand);
        let outcomes = self.events(None, Read::MergeOutcome);
        let done = self.events(None, Read::LaneEscape);
        unhandled(&landed, &outcomes, &done).iter().try_for_each(|e| self.handle(e, op))
    }

    /// One escape, to its one event. A failed QA gets a revert PR, or a fix
    /// ticket when the revert does not apply; one already undone gets neither,
    /// since reverting the original then would undo the fix (R96). Each gets
    /// one notice to the lane's operator, one lane.escape and one line.
    fn handle(&self, e: &Escape, op: &str) -> Step<()> {
        let diff = self.git(&["diff", "--name-only", "--no-renames", &format!("{}^1", e.sha), &e.sha]);
        let (_, hits) = areas(&ran(self.at_root("lens-slice.sh", &["--areas"]), Some(&diff.out)).out);
        let mut names: Vec<String> = Vec::new();
        for (a, _) in hits {
            let a = s(&a);
            if crate::ere::matches(&a, "[a-z][a-z0-9-]*") && !names.contains(&a) {
                names.push(a);
            }
        }
        if names.is_empty() {
            names.push("none".into());
        }
        let areas = names.join(" ");
        let answer = if e.how == "qa-failed" { self.undo(e, &areas)? } else { Answer::Notified };
        let held = |l: String| vec![l, "held: escape".to_string()];
        let (outcome, related, more) = match &answer {
            Answer::Revert(n) => ("revert", format!("pr:#{n}"), held(format!("revert: pr:#{n}"))),
            Answer::Fix(n) => ("fix", format!("ticket:#{n}"), held(format!("ticket: #{n}"))),
            Answer::Notified => ("notified", String::new(), Vec::new()),
        };
        let notice = self
            .file_issue(&e.pr, ESCAPE_NOTICE, &format!("lane escape: PR #{}", e.pr), &escape_body(e, &e.how, &areas, &more), Some(op))
            .ok_or_else(|| self.escape_failed(&format!("the forge did not file the notice for PR #{}", e.pr)))?;
        let mut ev = vec![format!("subject=pr:#{}", e.pr)];
        if !related.is_empty() {
            ev.push(format!("related={related}"));
        }
        ev.extend([
            format!("outcome={outcome}"),
            format!("data.from={}", e.how),
            format!("data.merge_sha={}", e.sha),
            format!("data.notice={notice}"),
            format!("data.areas={}", names.join(",")),
        ]);
        self.emit("lane.escape", &ev, true);
        say_out(format!("lane: escape pr:#{} {}", e.pr, format!("{outcome} {related}").trim_end()).as_bytes());
        Ok(())
    }

    /// A failed QA's answer: the revert PR an earlier run opened, one opened
    /// now, or — when the revert does not apply — the one fix ticket (R94, R95).
    fn undo(&self, e: &Escape, areas: &str) -> Step<Answer> {
        let n = &e.pr;
        let branch = format!("revert/lane-escape-pr-{n}");
        // The branch is this escape's alone, so it finds the PR of any run's
        // attempt, this run's among them.
        let step = format!("{ESCAPE_REVERT}-{n}");
        let open = self
            .gh_text(&["pr", "list", "--head", &branch, "--state", "all", "--limit", "1", "--json", "number", "--jq", ".[0].number // \"\""])
            .ok_or_else(|| {
                self.unknown(n, &step);
                self.escape_failed(&format!("the forge could not say whether PR #{n} has a revert PR"))
            })?;
        if number(&open) {
            return Ok(Answer::Revert(open));
        }
        let remote = format!("refs/heads/{branch}");
        let pushed = s(&self.git(&["ls-remote", "origin", &remote]).out).lines().any(|l| l.split('\t').nth(1) == Some(&remote));
        match if pushed { Ok(()) } else { self.push_revert(e, &branch) } {
            Err(NoRevert::Failed(why)) => return Err(self.escape_failed(&why)),
            Err(NoRevert::Conflict(why)) => {
                let ticket = self.fix_ticket(e, areas);
                return ticket
                    .map(Answer::Fix)
                    .ok_or_else(|| self.escape_failed(&format!("{why}, and its fix ticket could not be found or filed")));
            }
            Ok(()) => {}
        }
        let body = self.keyed(&step, &escape_body(e, "qa-failed", areas, &["held: escape".into()]));
        let title = format!("revert: lane escape of PR #{n}");
        let out = self.gh(&["pr", "create", "--base", &self.base, "--head", &branch, "--title", &title, "--body", &body]);
        url_number(&s(&out.out), "/pull/")
            .map(Answer::Revert)
            .ok_or_else(|| self.escape_failed(&format!("the forge did not open the revert PR for PR #{n}")))
    }

    /// The escaped merge commit reverted against its first parent in a
    /// throwaway worktree under the git directory, from the base, and pushed;
    /// the worktree is removed whatever happened.
    fn push_revert(&self, e: &Escape, branch: &str) -> Result<(), NoRevert> {
        let n = &e.pr;
        let no_tree = || NoRevert::Failed(format!("no throwaway worktree for the revert of PR #{n} could be made under the git directory"));
        let common = self.git(&["rev-parse", "--path-format=absolute", "--git-common-dir"]);
        let common = common.ok().then(|| common.text()).ok_or_else(no_tree)?;
        let tree = Scratch::make_in(path(&common), "lane-escape").ok_or_else(no_tree)?;
        let at = s(tree.0.as_os_str().as_encoded_bytes());
        let there = |args: &[&str]| {
            let mut c = command("git");
            c.arg("-C").arg(&tree.0).args(args);
            ran(c, None).ok()
        };
        let done = if !self.git(&["worktree", "add", "-q", "--detach", &at, &self.base_ref()]).ok() {
            Err(NoRevert::Failed(format!("no throwaway worktree for the revert of PR #{n} could be made from the base")))
        } else if !there(&["revert", "--no-commit", "-m", "1", &e.sha]) {
            Err(NoRevert::Conflict(format!("the revert of PR #{n}'s merge commit does not apply cleanly")))
        } else if !there(&["commit", "-q", "-m", &format!("revert: lane escape of PR #{n}")]) {
            Err(NoRevert::Failed(format!("the revert of PR #{n} could not be committed")))
        } else if !there(&["push", "-q", "origin", &format!("HEAD:refs/heads/{branch}")]) {
            Err(NoRevert::Failed(format!("the forge would not take the revert branch of PR #{n}")))
        } else {
            Ok(())
        };
        self.git(&["worktree", "remove", "--force", &at]);
        drop(tree);
        self.git(&["worktree", "prune"]);
        done
    }

    /// The one fix ticket of an escape whose revert does not apply: the one
    /// this login filed for it before, found by its title, or a new one.
    fn fix_ticket(&self, e: &Escape, areas: &str) -> Option<String> {
        let title = format!("lane escape fix: PR #{}", e.pr);
        let search = format!("\"{title}\" in:title");
        let named = format!("map(select(.title == \"{title}\")) | .[0].number // \"\"");
        let found = self.gh_text(&[
            "issue", "list", "--author", "@me", "--state", "all", "--search", &search, "--limit", "20", "--json", "number,title", "--jq", &named,
        ]);
        let Some(found) = found else {
            self.unknown(&e.pr, &format!("{ESCAPE_FIX}-{}", e.pr));
            return None;
        };
        if number(&found) {
            return Some(found);
        }
        self.file_issue(&e.pr, ESCAPE_FIX, &title, &escape_body(e, "qa-failed", areas, &[String::new(), "Risk: high unclear".into()]), None)
    }

    /// A body opening with the marker of this run's step, when there is a run.
    fn keyed(&self, step: &str, body: &str) -> String {
        match self.key(step) {
            Some(key) => format!("{}\n{body}", s(&idempotency::marker(key.as_bytes()))),
            None => body.into(),
        }
    }

    /// An issue about a PR, its number: the one this login already filed under
    /// this run's key, else one filed now and assigned to the operator, when
    /// one is named. The listing is the forge's own, never its search, whose
    /// index lags what was just filed. None when it was not filed, or when the
    /// forge did not say whether it was.
    fn file_issue(&self, pr: &str, step: &str, title: &str, body: &str, assignee: Option<&str>) -> Option<String> {
        let step = format!("{step}-{pr}");
        if let Some(key) = self.key(&step) {
            let marker = s(&idempotency::marker(key.as_bytes()));
            let jq = format!("map(select((.body // \"\") | startswith(\"{marker}\"))) | .[0].number // \"\"");
            let Some(filed) = self.gh_text(&["issue", "list", "--author", "@me", "--state", "all", "--limit", "200", "--json", "number,body", "--jq", &jq]) else {
                self.unknown(pr, &step);
                return None;
            };
            if number(&filed) {
                return Some(filed);
            }
        }
        let body = self.keyed(&step, body);
        let mut args = vec!["issue", "create", "--title", title];
        args.extend(assignee.iter().flat_map(|a| ["--assignee", a]));
        args.extend(["--body", &body]);
        url_number(&s(&self.gh(&args).out), "/issues/")
    }

    /// Step 0S: The escape sweep, `--escapes` with no PR: what a lane run does
    /// before it judges one, on the forge's default branch (R101).
    pub(super) fn sweep(&mut self) -> Step<()> {
        let base = self.gh_text(&["repo", "view", "--json", "defaultBranchRef", "--jq", ".defaultBranchRef.name // \"\""]).unwrap_or_default();
        let plain = |c: u8| c.is_ascii_alphanumeric() || b"._/-".contains(&c);
        if base.is_empty() || base.starts_with('-') || base.contains("..") || !base.bytes().all(plain) {
            note("the forge did not name the default branch — nothing swept");
            return Err(Stop(2));
        }
        self.base = base;
        if !self.git(&["fetch", "-q", "origin", &self.base]).ok() {
            note(&format!("fetching origin {} failed — nothing swept", self.base));
            return Err(Stop(2));
        }
        let policy = self.open_policy()?;
        self.no_drift()?;
        self.escapes(&policy.operator)
    }

    /// Step 1L: Hold, or go on to the merge: each check in turn, the first that
    /// applies holding. The operator the lane policy names.
    pub(super) fn judge(&self, moved: &Moved, verified: &Verified, rec: &mut Vec<String>) -> Step<String> {
        let hold = |token| Err(self.hold(token, None));
        let base = self.base_ref();
        let Policy { operator, patterns } = self.open_policy()?;
        self.no_drift()?;
        // escape: a PR a lane.escape names in related, or whose ticket one names.
        if self.traced() {
            self.escapes(&operator)?;
            let subject = self.pr_subject();
            let own = format!("\"subject\":\"{subject}\"");
            let named = self.events(Some(&subject), Read::LaneEscape).iter().any(|l| find(l, own.as_bytes()).is_none());
            if named || !self.ticket.is_empty() && !self.events(Some(&format!("ticket:{}", self.tref)), Read::LaneEscape).is_empty() {
                return hold("escape");
            }
            if self.gate_escaped() {
                return hold("gate-escape");
            }
        }
        // path: a file the manifest names, a judging file, or a path a hold
        // pattern selects — whatever the risk (R85). A pattern out of its
        // shape holds every PR.
        if !moved.listed.is_empty() || !ran(self.at_root("policy.sh", &["touched", &base, &self.head]), None).ok() {
            return hold("path");
        }
        let shaped = |c: u8| c.is_ascii_alphanumeric() || b"._/-* \t\n".contains(&c);
        let one = |p: &str| moved.paths.split('\n').any(|m| held(p.as_bytes(), m.as_bytes()));
        if !patterns.bytes().all(shaped) || patterns.split_ascii_whitespace().any(one) {
            return hold("path");
        }
        // base-red: the latest run of each workflow on the base's head commit,
        // every one a success (R86).
        const LATEST: &str = "group_by(.workflowName)[] | max_by(.createdAt) | if .status == \"completed\" then .conclusion else .status end";
        let tip = self.git_text(&["rev-parse", "--verify", "--quiet", &base]).filter(|t| hex(t));
        let runs = tip.and_then(|t| {
            let fields = "workflowName,status,conclusion,createdAt";
            self.gh_text(&["run", "list", "--branch", &self.base, "--commit", &t, "--limit", "200", "--json", fields, "--jq", LATEST])
        });
        if !runs.is_some_and(|r| r.lines().all(|l| l.is_empty() || l == "success")) {
            return hold("base-red");
        }
        if !self.table_passes() {
            return hold("check-table");
        }
        // verifier: a pass at the head, the one outcome the script acts on (R104).
        let why = match verified.outcome {
            "pass" => None,
            "blocked" if number(&verified.disputed) && verified.disputed != "0" => Some("disputed"),
            other => Some(other),
        };
        if why.is_some() {
            return Err(self.hold("verifier", why));
        }
        // switch, risk: the risk rule at the head, read for two lines only (R88).
        let mut args = vec![base.as_str(), &self.head, "--pr", &self.args.pr];
        if !self.ticket.is_empty() {
            args.extend(["--ticket", &self.ticket]);
        }
        let mut rule = self.at_root("risk.sh", &args);
        rule.env("TRACE_CONFIG", &self.trace_policy);
        let rule = ran(rule, None);
        let said = if rule.ok() { rule.out } else { Vec::new() };
        let first = |k: &[u8]| lines(&said).into_iter().find_map(|l| l.strip_prefix(k)).unwrap_or_default().to_vec();
        match first(b"switch: ").as_slice() {
            b"tripped" => return hold("switch"),
            b"on" if first(b"effective: ") == b"low" => {}
            _ => return hold("risk"),
        }
        rec.push(self.decided());
        Ok(operator)
    }

    /// gate-escape: a `gate.escape` names the PR's head branch, spelled as a
    /// gate spells one (gates/R9). A trace not read whole, or a branch the
    /// forge did not name, holds too: no escape found there proves none.
    fn gate_escaped(&self) -> bool {
        let dir = ran(self.trace(&["dir"], true), None).text();
        let head = Some(self.field("headRefName")).filter(|h| !h.is_empty());
        let named = head.and_then(|h| names_branch(&trace_lines(path(&dir)).ok()?, &branch(Some(h))));
        named.unwrap_or_else(|| {
            note("the PR's head branch or the trace's gate events could not be read — no gate escape is ruled out");
            true
        })
    }

    /// check-table: the check-table reader passes the PR's body against the
    /// ticket's — an issue's from the tracker, a factory ticket's its file at
    /// the base; no ticket, or an empty body, is none (R87).
    fn table_passes(&self) -> bool {
        let Some(tmp) = Scratch::make("land-lane") else { return false };
        if self.ticket.is_empty() {
            return false;
        }
        let Some(pr) = self.body() else { return false };
        let ticket = if self.ticket.starts_with("T-") {
            self.git(&["show", &format!("{}:.factory/items/{}/ticket.md", self.base_ref(), self.ticket)])
        } else {
            self.gh(&["issue", "view", &self.ticket, "--json", "body", "--jq", ".body // \"\""])
        };
        if !ticket.ok() || ticket.out.iter().all(|&c| crate::requirement::is_space(c)) {
            return false;
        }
        let (a, b) = (tmp.0.join("pr"), tmp.0.join("ticket"));
        if std::fs::write(&a, pr).is_err() || std::fs::write(&b, &ticket.out).is_err() {
            return false;
        }
        let mut c = self.tool("check-table.sh", &[]);
        c.arg(&a).arg(&b);
        ran(c, None).ok()
    }

    /// Step 3L: A base-branch workflow that failed after a lane landing — a job that
    /// ran and failed, or was cancelled after it started; a job cancelled
    /// before a runner took it is no failure (ADR-0057) — files one notice to
    /// the lane's operator: its number, or its want said on stderr (R100).
    pub(super) fn base_red_notice(&self, op: &str, sha: &str, failed: &[String]) -> Option<String> {
        let pr = &self.args.pr;
        let mut body = format!("lane-base-red: failure\nlanded: pr:#{pr}\nmerge: {sha}");
        for id in failed.iter().filter(|id| number(id)) {
            body += &format!("\nrun: {id}");
        }
        let filed = self.file_issue(pr, BASE_RED_NOTICE, &format!("lane base red: PR #{pr}"), &body, Some(op).filter(|o| !o.is_empty()));
        if filed.is_none() {
            note(&format!("the forge did not file the base-red notice for PR #{pr} — tell {} by hand", if op.is_empty() { "the operator" } else { op }));
        }
        filed
    }
}

/// Whether a ref holds exactly `sources` as the program's sources and build.
fn holds_sources(root: &Path, at: &str, sources: &str) -> bool {
    let mut c = command("git");
    c.arg("-C").arg(root).args(["ls-tree", "-r", "-z", at, "--", "src", ".cargo", "scripts/trace.sh", "build.rs", "Cargo.toml", "Cargo.lock", "rust-toolchain", "rust-toolchain.toml"]);
    let r = ran(c, None);
    let mut held: Vec<String> = s(&r.out)
        .split('\0')
        .filter_map(|l| l.split_once('\t'))
        .map(|(meta, path)| format!("{}\t{path}", meta.rsplit(' ').next().unwrap_or_default()))
        .collect();
    held.sort();
    r.ok() && !held.is_empty() && held.iter().map(String::as_str).eq(sources.lines())
}

/// Whether the program the forwards find on PATH is the one running.
fn the_program_on_path() -> bool {
    let me = std::env::current_exe().and_then(std::fs::canonicalize);
    let theirs = stamp::on_path("agentic-sdlc").and_then(|p| std::fs::canonicalize(path(&p)).ok());
    me.is_ok_and(|m| theirs == Some(m))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_login_is_a_forge_login() {
        for ok in ["octocat", "a-b", "A1"] {
            assert!(login(ok), "{ok}");
        }
        for no in ["", "-a", "a-", "a--b", "octo cat", "a.b", &"a".repeat(40)] {
            assert!(!login(no), "{no}");
        }
    }

    #[test]
    fn a_hold_patterns_star_crosses_a_slash() {
        assert!(held(b"src/*", b"src/land/lane.rs"));
        assert!(held(b"docs/*.md", b"docs/a/b.md"));
        assert!(!held(b"src/*", b"scripts/src/x"));
        assert!(!held(b"Cargo.toml", b"Cargo.toml.bak"));
        assert!(held(b"*", b""));
    }

    #[test]
    fn an_undone_escape_is_never_reverted_and_a_handled_one_is_done() {
        let sha = "e5ca9ee5ca9ee5ca9ee5ca9ee5ca9ee5ca9ee5ca";
        let l = |t: String| t.into_bytes();
        let land = |n: u32, via: &str| l(format!(r#"{{"subject":"pr:#{n}","outcome":"landed","data":{{"via":"{via}","merge_sha":"{sha}"}}}}"#));
        let out = |n: u32, o: &str| l(format!(r#"{{"subject":"pr:#{n}","outcome":"{o}","data":{{}}}}"#));
        let landed = [land(1, "lane"), land(2, "lane"), land(3, "land"), land(4, "lane")];
        let outcomes = [out(2, "qa-failed"), out(1, "qa-failed"), out(2, "fixed"), out(3, "reverted"), out(4, "qa-failed")];
        let done = [l(r#"{"subject":"pr:#4","outcome":"revert","data":{}}"#.into())];
        let found: Vec<(String, String)> = unhandled(&landed, &outcomes, &done).into_iter().map(|e| (e.pr, e.how)).collect();
        assert_eq!(found, [("2".into(), "fixed".into()), ("1".into(), "qa-failed".into())]);
    }

    #[test]
    fn a_gate_escape_names_its_branch_whole_and_a_torn_gate_event_reads_as_no_answer() {
        let l = |kind: &str, b: &str| format!(r#"{{"kind":"{kind}","data":{{"gate":"g","branch":"{b}"}}}}"#);
        let trace = [l("gate.escape", "feat/a"), l("gate.block", "feat/b"), l("merge.land", "feat/c")].join("\n");
        for (b, named) in [("feat/a", true), ("feat/a-too", false), ("feat", false), ("feat/b", false), ("feat/c", false)] {
            assert_eq!(names_branch(&trace, b), Some(named), "{b}");
        }
        assert_eq!(names_branch("", "feat/a"), Some(false));
        assert_eq!(names_branch(&format!("{trace}\n{{\"kind\":\"gate.escape\",\"da"), "feat/a"), None);
    }

    /// The program judges for the lane only when it was built from what the
    /// base holds: one source changed, added or gone, or no such ref, and it
    /// was not (T-121).
    #[test]
    fn a_program_not_built_from_the_base_is_drift() {
        let tmp = Scratch::make("land-sources").unwrap();
        let git = |args: &[&str]| {
            let mut c = command("git");
            c.arg("-C").arg(&tmp.0).args(["-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false"]);
            c.args(args);
            let r = ran(c, None);
            assert!(r.ok(), "git {args:?}");
            s(&r.text())
        };
        git(&["init", "-q", "-b", "main"]);
        std::fs::create_dir_all(tmp.0.join("src/land")).unwrap();
        for f in ["Cargo.toml", "Cargo.lock", "build.rs", "src/main.rs", "src/land/lane.rs", "README.md"] {
            std::fs::write(tmp.0.join(f), f).unwrap();
        }
        git(&["add", "-A"]);
        git(&["commit", "-q", "-m", "x"]);
        let listing = |files: &[&str]| {
            let mut l: Vec<String> = files.iter().map(|f| format!("{}\t{f}\n", git(&["hash-object", f]))).collect();
            l.sort();
            l.concat()
        };
        let all = ["Cargo.toml", "Cargo.lock", "build.rs", "src/main.rs", "src/land/lane.rs"];
        let built = listing(&all);
        assert!(holds_sources(&tmp.0, "main", &built));
        assert!(!holds_sources(&tmp.0, "main", &listing(&all[..4])));
        assert!(!holds_sources(&tmp.0, "main", ""));
        assert!(!holds_sources(&tmp.0, "refs/remotes/origin/main", &built));
        for (at, f) in [("config", ".cargo/config.toml"), ("chain", "rust-toolchain.toml")] {
            git(&["checkout", "-q", "-b", at, "main"]);
            std::fs::create_dir_all(tmp.0.join(".cargo")).unwrap();
            std::fs::write(tmp.0.join(f), f).unwrap();
            git(&["add", f]);
            git(&["commit", "-q", "-m", f]);
            assert!(!holds_sources(&tmp.0, at, &built), "{f}");
            assert!(holds_sources(&tmp.0, at, &listing(&[&all[..], &[f]].concat())), "{f}");
        }
        git(&["checkout", "-q", "main"]);
        std::fs::write(tmp.0.join("src/land/lane.rs"), "changed").unwrap();
        assert!(!holds_sources(&tmp.0, "main", &listing(&all)));
        // `src/trace.rs` compiles the trace's tables in from its sh file.
        assert!(SOURCES.contains("\tscripts/trace.sh\n"));
        assert!(SOURCES.lines().any(|l| l.ends_with("\tsrc/land/lane.rs")) && !SOURCES.contains("README.md"));
    }
}
