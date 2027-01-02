//! `land-kit`, and `land` — the landing script (PRD-18, T-121): one green
//! pull request landed by hand, by the train or by the low-risk lane, and
//! recorded. The port of `scripts/land.kit.sh`, whose file is now its forward;
//! its header is the interface and the reasons, kept there, and the step
//! numbers here are its own.
//!
//! The steps: `gate` refuses (1 to 1c), `lane` holds (1L) and handles escapes
//! (0L), this file merges and records (1d to 2, 4, 5), `after` tags, waits and
//! moves the root checkout (2b, 3, 6), and `forge` is how the forge is read.
//! Exit 0 landed or swept; 1 merged and not verified, or not merged by the
//! forge; 2 a caller error or a refusal; 4 the lane held it; 69 no forge CLI,
//! or the forge did not say whether this run already merged.
//!
//! Under a run, each merge, pull request and issue carries its **idempotency
//! key** (`idempotency`; PRD-21, T-143), asked of the forge before it is made:
//! one an earlier attempt of the run left is used, never made again.
//!
//! The policy reader, the risk rule, the check-table reader, the vocabulary
//! checker, the lens slicer and the trace run from beside the forward, never
//! from the current directory.

mod after;
mod forge;
mod gate;
mod lane;

use crate::idempotency::{self, UNKNOWN_OUTCOME};
use crate::requirement::{forward_dir, join, physical};
use crate::sibling::{self, command, digits, envelope, lines, run as ran, s, say_out, Ran};
use crate::{nudge, stamp, trace};
use std::ffi::OsString;
use std::io::{BufRead, IsTerminal};
use std::path::PathBuf;
use std::process::{Command, Stdio};

const USAGE: &str = "usage: sh scripts/land.kit.sh <PR#> [--ticket <N|T-NN>] [--unasked '<reason>'] [--no-iteration '<reason>'] [--no-review '<reason>'] [--train]
       sh scripts/land.kit.sh <PR#> --lane [--ticket <N|T-NN>]
       sh scripts/land.kit.sh --escapes
  <PR#>       the pull request to land — green, mergeable, clean against its base
  --ticket    the ticket the PR implemented, when the PR closes none: an issue number or a factory ticket id (T-07)
  --unasked   record the verdict as unasked, with this reason (the operator is not at the prompt)
  --no-iteration  land with no /pr-iterate iteration at the head commit, for this reason (recorded)
  --no-review     land with no /review-pr verdict at the head commit, for this reason (recorded)
  --train     /merge-train is landing it: merge.land says via=train, and the verdict is left to the train
  --lane      the low-risk lane, /pr-iterate's: land it only when the lane is open and its risk low, else hold it; takes none of the flags above but --ticket
  --escapes   with no PR: handle every lane escape not yet handled, as a lane run does, and land nothing
exit: 0 landed (or swept) · 1 merge rejected, a post-merge workflow failed, no merge commit named, or a release left untagged · 2 usage, the PR refused, or no base to sweep · 4 the lane held it (or stopped the sweep) · 69 no forge CLI, or unknown-outcome: the forge did not say whether this run already merged it";

/// The merge's step in its idempotency key.
const MERGE: &str = "merge";

/// What ends the body of a merge the lane made.
const BY_LANE: &str = "\n\nvia: lane";

/// The run is over, with this exit status; what it had to say is said.
struct Stop(u8);

type Step<T> = Result<T, Stop>;

fn note(why: &str) {
    eprintln!("land: {why}");
}

/// Every kind the landing script reads from the trace, each decided by
/// ADR-0019 or a record amending it: `Land::events` takes no other, and
/// tests/land.test.sh holds this table to the records. `gate.escape` alone is
/// read past `events`, by the gate's reader, which fails on a file it cannot
/// open (ADR-0067).
enum Read {
    GateEscape,
    LaneEscape,
    MergeLand,
    MergeOutcome,
    PrIterate,
    PrOpen,
    ReviewVerdict,
    TicketStart,
    VerifyVerdict,
}

impl Read {
    fn kind(self) -> &'static str {
        match self {
            Read::GateEscape => "gate.escape",
            Read::LaneEscape => "lane.escape",
            Read::MergeLand => "merge.land",
            Read::MergeOutcome => "merge.outcome",
            Read::PrIterate => "pr.iterate",
            Read::PrOpen => "pr.open",
            Read::ReviewVerdict => "review.verdict",
            Read::TicketStart => "ticket.start",
            Read::VerifyVerdict => "verify.verdict",
        }
    }
}

#[derive(Default)]
struct Args {
    pr: String,
    ticket: String,
    unasked: String,
    no_iteration: String,
    no_review: String,
    train: bool,
    lane: bool,
    escapes: bool,
}

struct Land {
    /// The kit the forward sits in, one directory above its own.
    root: PathBuf,
    trace_policy: OsString,
    args: Args,
    /// How many times, and how far apart in seconds, a read that waits on the
    /// forge is made again; the longest rate-limit wait; one read's tries.
    tries: i64,
    seconds: i64,
    rate_max: i64,
    job_reads: i64,
    /// The forge's own answer for the PR, a `name=value` line per field.
    state: Vec<u8>,
    base: String,
    /// The head commit and its date; empty until read, `<unnamed>` when the
    /// forge names none.
    head: String,
    head_at: String,
    /// The ticket, and as a subject spells it after `ticket:`.
    ticket: String,
    tref: String,
    /// Jobs excused because no runner took them (ADR-0057).
    unrun: usize,
    /// The run whose idempotency keys this landing's actions carry.
    run: Option<Vec<u8>>,
    /// The forge holds this run's merge of the PR, made by an earlier attempt.
    merged: bool,
}

/// A knob: a whole number, its default when unset or empty, 0 when it is no
/// number — the sh tool's test on it then failed, and it waited for nothing.
fn knob(name: &str, default: i64) -> i64 {
    match std::env::var(name) {
        Ok(v) if !v.is_empty() => v.parse().unwrap_or(0),
        _ => default,
    }
}

/// `T-`, then 2 to 6 digits, a leading zero only in the two-digit form.
fn factory_id(v: &str) -> bool {
    v.strip_prefix("T-").is_some_and(trace::factory_digits)
}

fn number(v: &str) -> bool {
    digits(v.as_bytes())
}

fn hex(v: &str) -> bool {
    !v.is_empty() && v.bytes().all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(&c))
}

fn usage() -> Stop {
    eprintln!("{USAGE}");
    Stop(2)
}

fn misused(why: &str) -> Stop {
    note(why);
    usage()
}

/// `agentic-sdlc land-kit …`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    let dir = match forward_dir("land.kit") {
        Ok(d) => d,
        Err(code) => return code,
    };
    let landed = Land::open(&dir, args).and_then(|mut l| if l.args.escapes { l.sweep() } else { l.land() });
    match landed {
        Ok(()) => 0,
        Err(Stop(code)) => code,
    }
}

fn parse(args: &[OsString]) -> Step<Args> {
    let mut a = Args::default();
    let mut rest = args.iter().map(|v| v.to_str().ok_or_else(|| misused("an argument is not valid UTF-8")));
    while let Some(arg) = rest.next() {
        let arg = arg?;
        match arg {
            "--ticket" => a.ticket = rest.next().ok_or_else(usage)??.into(),
            "--unasked" | "--no-iteration" | "--no-review" => {
                let why = rest.next().ok_or_else(usage)??;
                if why.is_empty() {
                    return Err(usage());
                }
                let slot = match arg {
                    "--unasked" => &mut a.unasked,
                    // The trace refuses a control character, and a reason it
                    // refused after the merge would leave the landing unrecorded.
                    _ if why.contains(char::is_control) => return Err(misused(&format!("{arg} takes a one-line reason"))),
                    "--no-review" => &mut a.no_review,
                    _ => &mut a.no_iteration,
                };
                *slot = why.into();
            }
            "--train" => a.train = true,
            "--lane" => a.lane = true,
            "--escapes" => a.escapes = true,
            "-h" | "--help" => return Err(usage()),
            _ if arg.starts_with('-') => return Err(misused(&format!("unknown option '{arg}'"))),
            _ if !a.pr.is_empty() => return Err(usage()),
            _ => a.pr = arg.into(),
        }
    }
    let overrides = !a.unasked.is_empty() || !a.no_iteration.is_empty() || !a.no_review.is_empty();
    if a.escapes {
        if !a.pr.is_empty() || !a.ticket.is_empty() || a.lane || a.train || overrides {
            return Err(misused("--escapes takes no PR and no other flag"));
        }
    } else if a.pr.is_empty() {
        return Err(usage());
    } else if !number(&a.pr) {
        return Err(misused(&format!("'{}' is not a pull request number", a.pr)));
    }
    if a.train && !a.unasked.is_empty() {
        return Err(misused("--train leaves the verdict to the train; drop --unasked"));
    }
    // Each override is an operator's call, and no operator is at a lane run.
    if a.lane && (a.train || overrides) {
        return Err(misused("--lane takes no --no-iteration, --no-review, --unasked or --train"));
    }
    if !a.ticket.is_empty() && !number(&a.ticket) && !factory_id(&a.ticket) {
        return Err(misused(&format!("--ticket '{}' is neither a ticket number nor a factory ticket id (T-07)", a.ticket)));
    }
    Ok(a)
}

impl Land {
    fn open(dir: &[u8], args: &[OsString]) -> Step<Land> {
        let reads = std::env::var("LAND_JOB_READ_TRIES").ok().filter(|v| !v.is_empty()).unwrap_or_else(|| "3".into());
        if !number(&reads) || reads.starts_with('0') {
            note(&format!("LAND_JOB_READ_TRIES must be a positive whole number, not '{reads}' — nothing read, nothing merged"));
            return Err(Stop(2));
        }
        let args = parse(args)?;
        if stamp::on_path("gh").is_none() {
            note("no forge CLI (gh) on PATH");
            return Err(Stop(69));
        }
        let Some(root) = physical(&join(dir, "..")) else {
            note(&format!("no kit at {}", s(dir)));
            return Err(Stop(2));
        };
        let root = crate::requirement::path(&root).to_path_buf();
        let trace_policy = std::env::var_os("TRACE_CONFIG")
            .filter(|v| !v.is_empty())
            .unwrap_or_else(|| root.join("scripts/trace.kit.config.sh").into_os_string());
        let rate_max = std::env::var("LAND_RATE_WAIT_MAX").ok().and_then(|v| v.parse().ok()).filter(|n| *n >= 0);
        Ok(Land {
            root,
            ticket: args.ticket.clone(),
            args,
            tries: knob("LAND_POLL_TRIES", 12),
            seconds: knob("LAND_POLL_SECONDS", 10),
            rate_max: rate_max.unwrap_or(60),
            job_reads: reads.parse().unwrap_or(i64::MAX),
            state: Vec::new(),
            base: String::new(),
            head: String::new(),
            head_at: String::new(),
            tref: String::new(),
            unrun: 0,
            run: idempotency::run(&[("TRACE_CONFIG", &trace_policy)]),
            merged: false,
            trace_policy,
        })
    }

    /// The lane, whose caller reads closed tokens alone (runtime/R102): the
    /// forge's own chatter goes nowhere.
    fn hushed(&self) -> bool {
        self.args.lane || self.args.escapes
    }

    fn via(&self) -> &'static str {
        match () {
            () if self.hushed() => "lane",
            () if self.args.train => "train",
            () => "land",
        }
    }

    fn refuse(&self, why: &str) -> Stop {
        note(&format!("refusing PR #{}: {why} — nothing merged, nothing recorded", self.args.pr));
        Stop(2)
    }

    /// The idempotency key of this run's step; none with no run.
    fn key(&self, step: &str) -> Option<String> {
        self.run.as_ref().map(|run| s(&idempotency::key(run, step)))
    }

    /// The forge did not say whether this run already took a step on a PR, so
    /// nobody can tell, and the step is not taken (`reliability/R4`). With no
    /// run there is no such question.
    fn unknown(&self, pr: &str, step: &str) {
        let Some(key) = self.key(step) else { return };
        note(&format!("{UNKNOWN_OUTCOME}: whether {key} was already taken is not known — it was not taken now; run this again, in the same run, when the forge answers"));
        let fields = [
            format!("subject=pr:#{pr}"),
            format!("outcome={UNKNOWN_OUTCOME}"),
            format!("data.via={}", self.via()),
            format!("data.key={key}"),
            "reason=the forge did not answer before this step, so nothing was done".into(),
        ];
        self.emit("note", &fields, true);
    }

    fn nap(&self) {
        forge::sleep(self.seconds);
    }

    // --- the commands -----------------------------------------------------

    /// A git command in the kit's repository.
    fn git(&self, args: &[&str]) -> Ran {
        let mut c = command("git");
        c.arg("-C").arg(&self.root).args(args);
        ran(c, None)
    }

    /// A git command's stdout as text, when it exits 0.
    fn git_text(&self, args: &[&str]) -> Option<String> {
        let r = self.git(args);
        r.ok().then(|| s(&r.text()))
    }

    /// A tool beside the forward.
    fn tool(&self, name: &str, args: &[&str]) -> Command {
        let mut c = command("sh");
        c.arg(self.root.join("scripts").join(name)).args(args);
        c
    }

    /// The trace's writer or reader, on the policy this run records through.
    fn trace(&self, args: &[&str], quiet: bool) -> Command {
        let mut c = self.tool("trace.sh", args);
        c.env("TRACE_CONFIG", &self.trace_policy);
        if quiet {
            c.env("TRACE_QUIET", "1");
        }
        c
    }

    fn traced(&self) -> bool {
        !ran(self.trace(&["dir"], true), None).text().is_empty()
    }

    /// `show`'s lines for a kind, on one subject or on every one.
    fn events(&self, subject: Option<&str>, kind: Read) -> Vec<Vec<u8>> {
        let mut args = vec!["show"];
        args.extend(subject);
        args.extend(["--kind", kind.kind()]);
        lines(&ran(self.trace(&args, true), None).out).into_iter().filter(|l| !l.is_empty()).map(<[u8]>::to_vec).collect()
    }

    /// The same, those whose own subject it is: a related event is not one.
    fn events_on(&self, subject: &str, kind: Read) -> Vec<Vec<u8>> {
        let want = format!("\"subject\":\"{subject}\"");
        let mut l = self.events(Some(subject), kind);
        l.retain(|e| sibling::find(envelope(e).0, want.as_bytes()).is_some());
        l
    }

    /// Record one event. `quiet` silences the unconfigured note, so an
    /// unconfigured run says it once; the trace never bears a landing's load.
    fn emit(&self, kind: &str, fields: &[String], quiet: bool) {
        let kind = format!("kind={kind}");
        let mut args = vec!["emit", kind.as_str()];
        args.extend(fields.iter().map(String::as_str));
        let _ = self.trace(&args, quiet).stdin(Stdio::null()).status();
    }

    // --- the landing --------------------------------------------------------

    fn pr_subject(&self) -> String {
        format!("pr:#{}", self.args.pr)
    }

    fn title(&self) -> String {
        self.field("title")
    }

    fn land(&mut self) -> Step<()> {
        self.green()?;
        let at_head = self.at_head()?;
        self.base = self.field("baseRefName");
        // What gates the merge is asked before one, never of one already made.
        let moved = if self.merged { None } else { Some(self.shared_layer()?) };
        let implement = self.landing_line();

        // merge.land's fields, joined as each step learns them.
        let mut rec: Vec<String> = Vec::new();
        if !self.ticket.is_empty() {
            rec.push(format!("related=ticket:{}", self.tref));
        }
        rec.extend(at_head.fields);
        let op = match &moved {
            Some(moved) if self.args.lane => self.judge(moved, &at_head.verified, &mut rec)?,
            None if self.args.lane => self.judged_before(&mut rec),
            _ => String::new(),
        };
        self.never_opened(&mut rec);

        // --- 2. the merge. The lane merges the head the risk rule judged, and
        // no other: a head that moved since is the forge's refusal (R89).
        let keyed = self.key(MERGE).map(|key| merge_body(&key, &self.title(), self.args.lane));
        let mut merge = vec!["pr", "merge", &self.args.pr, "--merge"];
        if self.args.lane {
            merge.extend(["--match-head-commit", &self.head]);
        }
        merge.extend(keyed.iter().flat_map(|b| ["--body", b]));
        let subject = format!("subject={}", self.pr_subject());
        if self.merged {
            note(&format!("this run already merged PR #{} — not merged again", self.args.pr));
        } else if !self.gh_ask(&merge) {
            note(&format!("the forge rejected the merge of PR #{} — re-read its state; nothing else was done", self.args.pr));
            let mut ev = vec![subject];
            ev.extend(rec);
            ev.extend(["outcome=stopped".into(), "data.method=merge".into(), format!("data.via={}", self.via())]);
            if !self.args.lane {
                ev.push("reason=the forge rejected the merge".into());
            }
            self.emit("merge.land", &ev, false);
            return Err(Stop(1));
        }
        let sha = self.merge_commit();
        let release = self.tag_release(&sha);
        // A landing the trace already holds is recorded once: its workflows are
        // judged again, but no failed run is re-run and nothing is recorded or
        // asked again (a stuck job is still re-run once).
        let recorded = self.merged && self.events_on(&self.pr_subject(), Read::MergeLand).iter().any(|e| sibling::field(envelope(e).0, "outcome") == Some(b"landed"));
        let wait = self.wait_for_base(&sha, release.as_ref().filter(|_| !recorded));
        let notice = if self.args.lane && wait.workflows == "failure" { self.base_red_notice(&op, &sha, &wait.failed) } else { None };

        // --- 4. the landing ------------------------------------------------
        let mut ev = vec![subject];
        ev.extend(rec);
        ev.extend([
            "outcome=landed".into(),
            "data.method=merge".into(),
            format!("data.waited={}", wait.waited),
            format!("data.workflows={}", wait.workflows),
            format!("data.via={}", self.via()),
        ]);
        if !self.args.lane {
            ev.push(format!("reason={}", self.title()));
        }
        ev.push(format!("data.implement={}", if implement.is_some() { "yes" } else { "no" }));
        ev.extend(implement.map(|tier| format!("data.implement_tier={tier}")));
        if !sha.is_empty() {
            ev.push(format!("data.merge_sha={sha}"));
        }
        ev.extend(notice.iter().map(|n| format!("data.notice={n}")));
        if self.unrun > 0 {
            ev.push(format!("data.unrun={}", self.unrun));
        }
        if let Some(r) = &release {
            ev.push(format!("data.release={}", r.name));
            ev.push(format!("data.tagged={}", if r.tagged { "yes" } else { "no" }));
            ev.push(format!("data.reruns={}", wait.reruns));
        }
        let verdict = if recorded {
            "not asked again — the trace already holds this landing".into()
        } else {
            self.emit("merge.land", &ev, false);
            self.verdict()
        };
        self.root_follows();
        // The release offer (distribution/R24): never on the lane.
        if !self.args.lane {
            nudge::after_merge(crate::VERSION);
        }
        self.told(&sha, &wait, release.as_ref(), &verdict, notice.as_deref())
    }

    /// 1d and 1e: a PR the trace never saw opened gets its `pr.open` (#638),
    /// and merge.land says when the trace holds no start of its ticket (#775).
    fn never_opened(&self, rec: &mut Vec<String>) {
        if !self.traced() {
            return;
        }
        let subject = self.pr_subject();
        if self.events_on(&subject, Read::PrOpen).is_empty() {
            // The lane records no forge text (R102): no branch, no title; and
            // only a ref of a bounded shape reaches the trace from any landing.
            let branch = self.field("headRefName");
            let mut related = Vec::new();
            if !self.ticket.is_empty() {
                related.push(format!("ticket:{}", self.tref));
            }
            if !self.args.lane && crate::ere::matches(&branch, "[A-Za-z0-9][A-Za-z0-9._/-]{0,99}") {
                related.push(format!("branch:{branch}"));
            }
            let mut ev = vec![format!("subject={subject}")];
            if !related.is_empty() {
                ev.push(format!("related={}", related.join(" ")));
            }
            ev.extend(["outcome=opened".into(), "data.via=land".into()]);
            if !self.args.lane {
                ev.push(format!("reason={}", self.title()));
            }
            self.emit("pr.open", &ev, true);
        }
        if !self.ticket.is_empty() && self.events_on(&format!("ticket:{}", self.tref), Read::TicketStart).is_empty() {
            rec.push("data.ticket_start=no".into());
        }
    }

    /// Step 5: The verdict, recorded on the ticket and related to the PR — the join
    /// to merge.land — or on the PR alone when no ticket is known. The train
    /// asks after the merge and records who answered, so its run records none.
    fn verdict(&self) -> String {
        if self.args.train {
            return "left to the train".into();
        }
        let (verdict, why) = if self.args.lane {
            ("unasked", String::new())
        } else if !self.args.unasked.is_empty() {
            ("unasked", self.args.unasked.clone())
        } else if std::io::stdin().is_terminal() {
            ask()
        } else {
            ("unasked", "no terminal at the prompt, so nobody was asked".into())
        };
        let mut ev = if self.ticket.is_empty() {
            vec![format!("subject={}", self.pr_subject())]
        } else {
            vec![format!("subject=ticket:{}", self.tref)]
        };
        ev.push(format!("outcome={verdict}"));
        if self.args.lane {
            ev.push("data.by=lane".into());
        }
        if !self.ticket.is_empty() {
            ev.push(format!("related={}", self.pr_subject()));
        }
        if !why.is_empty() {
            ev.push(format!("reason={why}"));
        }
        self.emit("feedback", &ev, true);
        verdict.into()
    }

    /// The stdout lines, and what an unverified or untagged landing exits.
    fn told(&self, sha: &str, wait: &after::Wait, release: Option<&after::Release>, verdict: &str, notice: Option<&str>) -> Step<()> {
        let tag = match release {
            Some(r) if r.tagged => format!(" · tagged {}", r.name),
            Some(r) => format!(" · {} NOT tagged", r.name),
            None => String::new(),
        };
        let shown = if sha.is_empty() { "<merge commit unknown>" } else { sha };
        say_out(format!("landed #{} {shown} (merge) · workflows {} · waited {}s{tag}", self.args.pr, wait.workflows, wait.waited).as_bytes());
        say_out(format!("feedback: {verdict}").as_bytes());
        if self.args.lane {
            say_out(b"lane: landed");
        }
        if let Some(n) = notice {
            say_out(format!("lane: base-red notice issue:#{n}").as_bytes());
        }
        let base = &self.base;
        match wait.workflows {
            "failure" => note(&format!("a post-merge workflow failed on {base} at {sha} — escalate with the run log; land nothing else")),
            "unknown" if sha.is_empty() => {
                note(&format!("find the merge commit of PR #{} and watch {base}'s workflows on it by hand", self.args.pr));
            }
            "unknown" => note(&format!(
                "no CI verified {sha} on {base} — run its workflows on it (or find why the forge made no run) before landing anything else"
            )),
            _ => match release {
                Some(r) if !r.tagged => note(&format!(
                    "{} merged but is not on origin as a tag naming {sha} — the release is not landed until it is; land nothing else",
                    r.name
                )),
                _ => return Ok(()),
            },
        }
        Err(Stop(1))
    }
}

/// The merge commit's body under a key: the key's marker on its first line,
/// then the title the forge would have written, then the lane's line when the
/// lane merged it. A title is one line, so no merge the forge words by itself
/// opens like this.
fn merge_body(key: &str, title: &str, lane: bool) -> String {
    format!("{}\n\n{title}{}", s(&idempotency::marker(key.as_bytes())), if lane { BY_LANE } else { "" })
}

/// Whether the lane made the merge, when a merge commit's message has that
/// body under its headline; `None` when it has not.
fn merged_under(message: &str, key: &str) -> Option<bool> {
    let message = message.replace('\r', "");
    let (_, body) = message.split_once("\n\n")?;
    body.strip_prefix(&merge_body(key, "", false)).map(|title| title.trim_end().ends_with(BY_LANE))
}

/// One line from the terminal, its blanks trimmed as `read` trims them; `None`
/// when the operator closed it.
fn answer() -> Option<String> {
    let mut l = String::new();
    let n = std::io::stdin().lock().read_line(&mut l).ok()?;
    (n > 0 && l.ends_with('\n')).then(|| l.trim().to_string())
}

fn ask() -> (&'static str, String) {
    loop {
        eprint!("Did the slice hit its target? hit | adjusted | missed: ");
        let Some(a) = answer() else {
            return ("unasked", "the operator left the prompt without a verdict".into());
        };
        if let Some(v) = ["hit", "adjusted", "missed"].into_iter().find(|v| *v == a) {
            eprint!("One line: what it taught, or what gets re-cut: ");
            return (v, answer().unwrap_or_default());
        }
        note("answer hit, adjusted or missed");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_factory_id_has_one_spelling() {
        for ok in ["T-07", "T-90", "T-121", "T-123456"] {
            assert!(factory_id(ok), "{ok}");
        }
        for no in ["T-7", "T-012", "T-1234567", "T-0x", "121", "T-"] {
            assert!(!factory_id(no), "{no}");
        }
    }

    #[test]
    fn a_flag_that_contradicts_another_is_a_caller_error() {
        let p = |a: &[&str]| parse(&a.iter().map(OsString::from).collect::<Vec<_>>()).map_err(|Stop(c)| c);
        assert_eq!(p(&["7", "--no-review", "prose — only"]).ok().map(|a| a.no_review).as_deref(), Some("prose — only"));
        for bad in [&["7", "--no-review", "two\nlines"][..], &["7", "--lane", "--unasked", "x"], &["--escapes", "7"], &["7", "8"], &["7", "--unasked", ""]] {
            assert_eq!(p(bad).err(), Some(2), "{bad:?}");
        }
    }

    // reliability/R2: this run's own merge, and no other, whoever worded it.
    #[test]
    fn a_merge_is_found_by_the_marker_its_body_opens_with() {
        let of = |lane| format!("Merge pull request #7 from o/b\n\n{}", merge_body("r1:merge", "feat: x", lane));
        for lane in [true, false] {
            assert_eq!(merged_under(&of(lane), "r1:merge"), Some(lane));
            assert_eq!(merged_under(&of(lane).replace('\n', "\r\n"), "r1:merge"), Some(lane));
            assert_eq!(merged_under(&of(lane), "r11:merge"), None);
        }
        assert_eq!(merged_under("Merge pull request #7 from o/b\n\nfeat: x", "r1:merge"), None);
        // A title spelling the marker, merged by hand: one line, nothing under.
        assert_eq!(merged_under("Merge pull request #7 from o/b\n\n<!-- idempotency: key=r1:merge -->", "r1:merge"), None);
        // One spelling the lane's line is a title still.
        assert_eq!(merged_under(&format!("Merge x\n\n{}", merge_body("r1:merge", "via: lane", false)), "r1:merge"), Some(false));
    }

    /// The lines of `code`, its comments and unit tests aside, naming a shared
    /// helper that runs the trace: a read through one escapes the `Read` table
    /// that tests/land.test.sh holds to ADR-0019.
    fn reads_past_the_table(code: &str) -> Vec<&str> {
        let word = |l: &str, w: &str| l.split(|c: char| !c.is_alphanumeric() && c != '_').any(|t| t == w);
        code.lines()
            .take_while(|l| *l != "#[cfg(test)]")
            .filter(|l| !l.trim_start().starts_with("//"))
            .filter(|l| {
                ["pr_events", "sh_out", "sh_through"].iter().any(|w| word(l, w))
                    || l.contains("sibling::sh")
                    || l.replace("trace::now_secs", "").replace("trace::factory_digits", "").contains("trace::")
                    || (l.starts_with("use ") && word(l, "sh"))
            })
            .collect()
    }

    #[test]
    fn the_trace_is_read_through_the_table_alone() {
        let src = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("src");
        let mut files = vec![src.join("land.rs")];
        files.extend(std::fs::read_dir(src.join("land")).unwrap().map(|f| f.unwrap().path()));
        assert!(files.len() > 1);
        for f in files {
            let code = std::fs::read_to_string(&f).unwrap();
            assert_eq!(reads_past_the_table(&code), Vec::<&str>::new(), "{}", f.display());
        }
        for bait in [
            "let e = crate::sibling::pr_events(pr, \"feedback\");",
            "let r = sibling::sh(\"trace\", &[], &[], None);",
            "use crate::sibling::{s, sh, Ran};",
            "crate::trace::read::show(&args);",
        ] {
            assert_eq!(reads_past_the_table(bait), [bait]);
        }
    }
}
