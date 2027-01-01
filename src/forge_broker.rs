//! `forge-broker-kit` — the forge broker (PRD-18, T-123): a dispatched
//! reviewer's report held to the worker contract, then landed on its pull
//! request as one review (event COMMENT, the findings inline) and one behavior
//! comment, and traced. The port of `scripts/forge-broker.kit.sh`, whose file
//! is now its forward; its header is the interface, kept there.
//!
//! The worker never holds the network or a credential (ADR-0009): this runs on
//! the host, and nothing in the report chooses the operation, the pull request
//! or the event. The allow-list is read through the policy-file parser, never
//! run. The trace and the vocabulary are the sh tools beside the forward.
//!
//! Exit 0 posted, already posted or valid; 2 usage; 65 a report that fails the
//! contract, contradicts `--commit`, or drifted without it; 69 no forge CLI, or
//! a forge call that failed; 75 the reviewed commit left the pull request; 78
//! the policy.

mod contract;
mod diff;
pub(crate) mod tally;

use crate::guards::{self, print, Load};
use crate::idempotency::{self, UNKNOWN_OUTCOME};
use crate::policy_reader::logical_abs;
use crate::requirement::{self as req, cat, chomp, lines};
use crate::sibling::{self, digits, find, s, Ran};
use crate::stamp::on_path;
use crate::trace::sh::hash_bytes;
use contract::{Finding, Judgments, Report, SEVERITIES};
use diff::{hunks, in_diff};
use tally::{agent_of, vocabulary, Confirm, ROSTER};
use std::ffi::OsString;
use std::os::unix::ffi::OsStringExt;

const EX_USAGE: u8 = 2;
const EX_DATAERR: u8 = 65;
const EX_UNAVAILABLE: u8 = 69;
const EX_TEMPFAIL: u8 = 75;
const EX_CONFIG: u8 = 78;

const USAGE: &str = "\
usage: sh scripts/forge-broker.kit.sh <PR> <report|-> [--dry-run] [--commit <sha>] [--model <id>] [--harness <name>]
                                     [--verifier --rung cross-provider|same-provider --provider <token> --staged <dir>]
       sh scripts/forge-broker.kit.sh <PR> <report|-> --validate [--commit <sha>] [--verifier …]
  <PR>       the pull request number the review lands on — the operator's, never the report's
  <report>   the dispatched reviewer's stdout, captured to a file; - reads standard input
  --dry-run  read the PR, print both payloads as they would be sent, post nothing
  --validate check the report against the contract only: no policy, no forge call, no trace event
  --commit   the sha the session recorded before dispatching; must equal the report's REVIEWED line.
             Optional when REVIEWED is the PR head; REQUIRED when it is behind the head
  --model, --harness   recorded on the trace event, nothing else
  --verifier the report is a verifier's: its own markers, V- ids, one verify.verdict;
             --rung and --provider are the resolver's answer for the run, required with it;
             --staged the directory the dispatcher staged the run's pins and findings in
exit: 0 posted (or already posted) · 2 usage · 65 report fails the contract, or drifted without --commit · 69 no forge CLI · 75 reviewed commit no longer in the PR · 78 policy";

/// The run's exit status, its reason already on stderr.
struct Stop(u8);
type Step<T> = Result<T, Stop>;

fn note(parts: &[&[u8]]) {
    guards::say(&[b"forge-broker: ", &parts.concat()]);
}

fn die(status: u8, parts: &[&[u8]]) -> Stop {
    note(parts);
    Stop(status)
}

fn usage() -> Stop {
    guards::say(&[USAGE.as_bytes()]);
    Stop(EX_USAGE)
}

/// A usage error with its reason first.
fn misused(parts: &[&[u8]]) -> Stop {
    note(parts);
    usage()
}

/// The report's or the forge's own lines, under the reason that names them.
fn quote(text: &[u8]) {
    let mut out = Vec::new();
    for l in text.split_inclusive(|&c| c == b'\n') {
        out.extend_from_slice(b"forge-broker:   ");
        out.extend_from_slice(l);
    }
    use std::io::Write;
    let _ = std::io::stderr().write_all(&out);
}

/// Every violation, under the reason nothing was posted for.
fn refused(why: &str, violations: &[Vec<u8>]) -> Stop {
    note(&[why.as_bytes()]);
    for v in violations {
        quote(&cat(&[v, b"\n"]));
    }
    Stop(EX_DATAERR)
}

/// `agentic-sdlc forge-broker-kit …`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    // The trace and the vocabulary run beside the forward, never from the
    // current directory, which may be the reviewed pull request's own tree.
    let here = match req::forward_dir("forge-broker.kit") {
        Ok(d) => d,
        Err(code) => return code,
    };
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    match broker(&logical_abs(&cat(&[&here, b"/.."])), &args) {
        Ok(()) => 0,
        Err(Stop(code)) => code,
    }
}

/// The verifier's run, as its dispatch names it.
struct Verifier {
    rung: Vec<u8>,
    provider: Vec<u8>,
    /// What the dispatcher staged for it: the files `pins` and `findings`.
    staged: Vec<u8>,
}

struct Options {
    pr: Vec<u8>,
    report: Vec<u8>,
    dry_run: bool,
    validate: bool,
    commit: Vec<u8>,
    model: Vec<u8>,
    harness: Vec<u8>,
    verifier: Option<Verifier>,
}

impl Options {
    fn parse(args: &[Vec<u8>]) -> Step<Options> {
        let (mut pr, mut report) = (Vec::new(), Vec::new());
        let (mut dry_run, mut validate, mut verifier) = (false, false, false);
        let (mut commit, mut model, mut harness) = (Vec::new(), Vec::new(), Vec::new());
        let (mut rung, mut provider, mut staged) = (None, None, None);
        let mut rest = args.iter();
        while let Some(a) = rest.next() {
            let mut value = || rest.next().cloned().ok_or_else(usage);
            match a.as_slice() {
                b"--dry-run" => dry_run = true,
                b"--validate" => validate = true,
                b"--verifier" => verifier = true,
                b"--commit" => commit = value()?,
                b"--model" => model = value()?,
                b"--harness" => harness = value()?,
                b"--rung" => rung = Some(value()?),
                b"--provider" => provider = Some(value()?),
                b"--staged" => staged = Some(value()?),
                b"-h" | b"--help" => return Err(usage()),
                b"-" if pr.is_empty() => return Err(usage()),
                o if o.starts_with(b"-") && o != b"-" => return Err(misused(&[b"unknown option '", o, b"'"])),
                _ if pr.is_empty() => pr.clone_from(a),
                _ if report.is_empty() => report.clone_from(a),
                _ => return Err(usage()),
            }
        }
        if pr.is_empty() || report.is_empty() {
            return Err(usage());
        }
        if validate && dry_run {
            return Err(misused(&[b"--validate and --dry-run do not combine: one asks the forge nothing, the other reads it"]));
        }
        if !digits(&pr) {
            return Err(misused(&[b"'", &pr, b"' is not a pull request number"]));
        }
        if report != b"-" {
            if !req::is_file(&report) {
                return Err(misused(&[b"report '", &report, b"' does not exist or is not a file"]));
            }
            if !req::readable_file(&report) {
                return Err(misused(&[b"report '", &report, b"' is not readable"]));
            }
        }
        let verifier = if verifier {
            Some(Verifier::held(rung.unwrap_or_default(), provider.unwrap_or_default(), staged.unwrap_or_default())?)
        } else if rung.is_some() || provider.is_some() || staged.is_some() {
            return Err(misused(&[b"--rung, --provider and --staged describe a verifier's run; they need --verifier"]));
        } else {
            None
        };
        if !commit.is_empty() && !(commit.len() >= 7 && commit.iter().all(u8::is_ascii_hexdigit)) {
            return Err(die(EX_USAGE, &[b"--commit '", &commit, b"' is not a hex sha of at least seven characters"]));
        }
        commit.make_ascii_lowercase();
        Ok(Options { pr, report, dry_run, validate, commit, model, harness, verifier })
    }
}

impl Verifier {
    /// The run's rung (runtime/R227), provider and staged directory
    /// (runtime/R212, R220), each held to its shape.
    fn held(rung: Vec<u8>, provider: Vec<u8>, staged: Vec<u8>) -> Step<Verifier> {
        let refuse = |parts: &[&[u8]]| die(EX_DATAERR, &[&parts.concat(), " — nothing posted, nothing recorded".as_bytes()]);
        if rung.is_empty() {
            return Err(refuse(&[b"a verifier's report needs --rung, the rung the resolver named for its run (cross-provider or same-provider)"]));
        }
        if rung != b"cross-provider" && rung != b"same-provider" {
            return Err(refuse(&[b"--rung '", &rung, b"' is no rung: the resolver names cross-provider or same-provider"]));
        }
        let token = provider.first().is_some_and(u8::is_ascii_lowercase)
            && provider.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || b"._-".contains(&c));
        if !token {
            return Err(refuse(&[b"a verifier's report needs --provider, its model's provider as a token (a lowercase letter, then lowercase letters, digits, . _ or -)"]));
        }
        if staged.is_empty() || !["pins", "findings"].iter().all(|f| req::readable_file(&req::join(&staged, f))) {
            return Err(refuse(&[b"a verifier's report needs --staged <dir>, the directory its dispatch staged, holding a pins file and a findings file (either may be empty)"]));
        }
        Ok(Verifier { rung, provider, staged })
    }
}

/// The two endpoints the policy allows, the pull request's number in place.
struct Endpoints {
    review: Vec<u8>,
    comment: Vec<u8>,
}

impl Endpoints {
    /// The allow-list, anchored on the forward's own kit unless named: read
    /// through the policy-file parser, so a line that is no assignment is
    /// refused and nothing in it runs.
    fn allowed(root: &[u8], pr: &[u8]) -> Step<Endpoints> {
        let file = req::env_nonempty("BROKER_CONFIG").unwrap_or_else(|| cat(&[root, b"/scripts/forge-broker.kit.config.sh"]));
        if !req::is_file(&file) {
            return Err(die(EX_CONFIG, &[b"policy file '", &file, b"' does not exist"]));
        }
        let policy = match guards::read_policy(&file) {
            Load::Loaded(p) => p,
            Load::Exit(code) => return Err(Stop(code)),
            Load::Unconfigured | Load::Closed(_) => return Err(Stop(EX_CONFIG)),
        };
        let operations = policy.get("BROKER_OPERATIONS");
        for op in ["review", "comment"] {
            if !operations.split(|c| b" \t\n".contains(c)).any(|w| w == op.as_bytes()) {
                return Err(die(
                    EX_CONFIG,
                    &[
                        b"the policy '",
                        &file,
                        format!("' does not allow the '{op}' operation, and this broker performs it — nothing posted. BROKER_OPERATIONS is '").as_bytes(),
                        operations,
                        b"'.",
                    ],
                ));
            }
        }
        let endpoint = |op: &str, name: &str| {
            let v = policy.get(name);
            if v.is_empty() {
                return Err(die(EX_CONFIG, &[format!("the policy allows '{op}' but names no {name}").as_bytes()]));
            }
            Ok(cat(&[b"repos/{owner}/{repo}/", &with_pr(v, pr)]))
        };
        let review = endpoint("review", "BROKER_OP_REVIEW_ENDPOINT")?;
        let comment = endpoint("comment", "BROKER_OP_COMMENT_ENDPOINT")?;
        // The one value not taken on trust even from its own policy: any event
        // but COMMENT lets a worker's report approve or block a pull request.
        let event = policy.get("BROKER_OP_REVIEW_EVENT");
        if event != EVENT.as_bytes() {
            return Err(die(EX_CONFIG, &[b"BROKER_OP_REVIEW_EVENT is '", event, "'; the broker posts reviews with event COMMENT only — a review must never approve or block a PR on a worker's word (ADR-0009)".as_bytes()]));
        }
        Ok(Endpoints { review, comment })
    }
}

/// The one review event this broker posts.
const EVENT: &str = "COMMENT";

/// `sed "s/{pr}/$PR/g"`.
fn with_pr(endpoint: &[u8], pr: &[u8]) -> Vec<u8> {
    let (mut out, mut rest) = (Vec::new(), endpoint);
    while let Some(k) = find(rest, b"{pr}") {
        out.extend_from_slice(&rest[..k]);
        out.extend_from_slice(pr);
        rest = &rest[k + 4..];
    }
    out.extend_from_slice(rest);
    out
}

fn broker(root: &[u8], args: &[Vec<u8>]) -> Step<()> {
    let opts = Options::parse(args)?;
    let endpoints = if opts.validate {
        // --validate posts nothing, so it reads no policy and needs no forge.
        None
    } else {
        let e = Endpoints::allowed(root, &opts.pr)?;
        if !on_path("gh") {
            return Err(die(EX_UNAVAILABLE, &["the forge CLI 'gh' is not on PATH — the broker has no other way to reach the forge".as_bytes()]));
        }
        Some(e)
    };
    let text = read_report(&opts.report)?;
    let report = contract::read(&text).map_err(|bad| refused("the report fails the worker contract; nothing posted:", &bad))?;
    // --commit may be abbreviated; the REVIEWED sha is full.
    if !report.reviewed.starts_with(&opts.commit) {
        return Err(die(
            EX_DATAERR,
            &[b"the report says REVIEWED: ", &report.reviewed, b" but the session recorded --commit ", &opts.commit, "; the two must agree — nothing posted".as_bytes()],
        ));
    }
    let judged = match &opts.verifier {
        Some(v) => judgments(v, &text, &report.reviewed)?,
        None => Judgments::default(),
    };
    let Some(endpoints) = endpoints else {
        let staged = if opts.verifier.is_some() { " and answers what was staged" } else { "" };
        print(&cat(&[b"valid: the report at ", &report.reviewed, b" meets the worker contract", staged.as_bytes(), b"; nothing posted\n"]));
        return Ok(());
    };
    // The kit's own trace policy, unless the caller names one.
    let trace_config = req::env_nonempty("TRACE_CONFIG").unwrap_or_else(|| cat(&[root, b"/scripts/trace.kit.config.sh"]));
    let marker = Marker::of(&text, &report.reviewed, idempotency::run(&[("TRACE_CONFIG", req::os(&trace_config))]), opts.verifier.as_ref())?;
    let mut landing = Landing { trace_config, opts: &opts, report: &report, judged: &judged, drift: None, marker, endpoints };
    let read = drift_of(&opts, &report.reviewed).and_then(|drift| {
        let diff = reviewed_diff(&opts.pr, &report.reviewed, drift.is_some())?;
        Ok((drift, hunks(&diff)))
    });
    let (drift, hunks) = read.map_err(|stop| landing.unanswered(stop, REVIEW_STEP))?;
    landing.drift = drift;
    landing.land(&landing.place(&hunks))
}

/// The report's bytes, from its file or standard input; an empty one is
/// refused.
fn read_report(from: &[u8]) -> Step<Vec<u8>> {
    let mut text = Vec::new();
    if from == b"-" {
        use std::io::Read;
        let _ = std::io::stdin().read_to_end(&mut text);
    } else {
        text = req::read(from).unwrap_or_default();
    }
    if text.is_empty() {
        return Err(die(EX_DATAERR, &["the report is empty — nothing to validate, nothing posted".as_bytes()]));
    }
    Ok(text)
}

fn vocabulary_fields() -> Vec<u8> {
    sibling::sh("vocab.sh", &[b"fields"], &[], None).out
}

/// A verifier's answers, held to what was staged for its run, and each
/// finding verdict's span found on the line it cites at the reviewed commit —
/// or nothing posts and nothing records (runtime/R212, R220).
fn judgments(v: &Verifier, text: &[u8], reviewed: &[u8]) -> Step<Judgments> {
    let staged = |name| contract::staged_ids(&req::read(&req::join(&v.staged, name)).unwrap_or_default());
    let (pins, findings) = (staged("pins"), staged("findings"));
    let words = vocabulary(&vocabulary_fields(), "finding-verdict");
    let mut bad = Vec::new();
    if words.is_empty() && !findings.is_empty() {
        bad.push(b"the vocabulary declares no finding-verdict field, so no finding verdict can be read (scripts/vocab.config.sh)".to_vec());
    }
    let (got, off) = contract::judge(text, &pins, &findings, &words);
    bad.extend(off);
    if !got.findings.is_empty() {
        if sibling::git_here(&[b"cat-file", b"-e", &cat(&[reviewed, b"^{commit}"])]).ok() {
            for j in got.findings.iter().filter(|j| !quotes(j, reviewed)) {
                bad.push(cat(&[b"the finding verdict for ", &j.id, b" quotes a span not found on ", &j.path, b":", &j.line, b" at ", reviewed]));
            }
        } else {
            bad.push(cat(&[b"the reviewed commit ", reviewed, " is not in this checkout, so no finding verdict's span can be found — run the broker from the checkout that holds it".as_bytes()]));
        }
    }
    if !bad.is_empty() {
        return Err(refused("the verifier's judgments fail the contract; nothing posted, nothing recorded:", &bad));
    }
    Ok(got)
}

/// Whether the cited line at the commit holds the span, its tabs read as the
/// span's were, as spaces.
fn quotes(j: &contract::Judged, commit: &[u8]) -> bool {
    let shown = sibling::git_here(&[b"show", &cat(&[commit, b":", &j.path])]).out;
    let n = s(&j.line).parse::<usize>().unwrap_or(0);
    let Some(line) = n.checked_sub(1).and_then(|i| lines(&shown).get(i).map(|l| l.to_vec())) else { return false };
    let line: Vec<u8> = line.into_iter().map(|c| if c == b'\t' { b' ' } else { c }).collect();
    find(&line, &j.span).is_some()
}

/// A `gh` call: its answer, or its own words and the reason it was asked,
/// exit 69.
fn forge(args: &[&[u8]], body: Option<&[u8]>, failed: &[&[u8]]) -> Step<Vec<u8>> {
    let r: Ran = sibling::gh(args, body);
    if r.ok() {
        return Ok(r.out);
    }
    quote(&r.err);
    Err(die(EX_UNAVAILABLE, failed))
}

/// The forge's sha: every blank and line end dropped, in lower case.
fn sha_of(out: &[u8]) -> Vec<u8> {
    out.iter().filter(|c| !b" \r\n".contains(c)).map(u8::to_ascii_lowercase).collect()
}

/// The head when the reviewed commit is behind it. The review is anchored to
/// the commit it reviewed, never to the head: the head posts as ever; a commit
/// still in the pull request's list posts anchored, once `--commit` vouches
/// for it; one no longer there is exit 75.
fn drift_of(opts: &Options, reviewed: &[u8]) -> Step<Option<Vec<u8>>> {
    let pr = &opts.pr;
    let head = sha_of(&forge(&[b"pr", b"view", pr, b"--json", b"headRefOid", b"--jq", b".headRefOid"], None, &[b"the forge did not answer for PR #", pr])?);
    if head.is_empty() {
        return Err(die(EX_UNAVAILABLE, &[b"the forge returned no head sha for PR #", pr]));
    }
    if head == reviewed {
        return Ok(None);
    }
    let list = cat(&[b"repos/{owner}/{repo}/pulls/", pr, b"/commits"]);
    let commits = forge(&[b"api", &list, b"--paginate", b"--jq", b".[].sha"], None, &[b"the forge did not list the commits of PR #", pr])?;
    if !lines(&commits).iter().any(|c| sha_of(c) == reviewed) {
        return Err(die(
            EX_TEMPFAIL,
            &[b"reviewed commit ", reviewed, b" is not in PR #", pr, b" (head is ", &head, ") — the branch was rewritten; re-run the review. Nothing posted".as_bytes()],
        ));
    }
    if opts.commit.is_empty() {
        return Err(die(
            EX_DATAERR,
            &[b"reviewed commit ", reviewed, b" is behind the head ", &head, b" of PR #", pr, ", and a drifted review needs --commit <sha> to vouch for it — nothing posted".as_bytes()],
        ));
    }
    Ok(Some(head))
}

/// The diff the worker saw: the pull request's, or on drift base...reviewed,
/// the base named by its commit.
fn reviewed_diff(pr: &[u8], reviewed: &[u8], drifted: bool) -> Step<Vec<u8>> {
    if !drifted {
        return forge(&[b"pr", b"diff", pr], None, &[b"the forge did not return the diff of PR #", pr]);
    }
    let base = sha_of(&forge(&[b"pr", b"view", pr, b"--json", b"baseRefOid", b"--jq", b".baseRefOid"], None, &[b"the forge did not name the base commit of PR #", pr])?);
    if base.is_empty() || !base.iter().all(u8::is_ascii_hexdigit) {
        return Err(die(EX_UNAVAILABLE, &[b"the forge returned no usable base commit for PR #", pr]));
    }
    let compare = cat(&[b"repos/{owner}/{repo}/compare/", &base, b"...", reviewed]);
    forge(
        &[b"api", b"-H", b"Accept: application/vnd.github.diff", &compare],
        None,
        &[b"the forge did not return the diff from ", &base, b" to ", reviewed],
    )
}

/// A text as the inside of a JSON string: backslash, quote, tab and carriage
/// return escaped, its lines joined with `\n`, every other control character
/// dropped. The bytes are otherwise the report's own.
fn json_str(text: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    for &c in text.strip_suffix(b"\n").unwrap_or(text) {
        match c {
            b'\\' => out.extend_from_slice(b"\\\\"),
            b'"' => out.extend_from_slice(b"\\\""),
            b'\t' => out.extend_from_slice(b"\\t"),
            b'\r' => out.extend_from_slice(b"\\r"),
            b'\n' => out.extend_from_slice(b"\\n"),
            0..=31 => {}
            _ => out.push(c),
        }
    }
    out
}

/// The two outward steps, as their idempotency keys name them.
const REVIEW_STEP: &str = "review-post";
const COMMENT_STEP: &str = "comment-post";

/// What opens every body a report leaves, and who the body says wrote it: the
/// report's content hash and, under a run, the step's idempotency key
/// (reliability/R1) beside the commit reviewed. A verifier's kind is its own
/// (runtime/R209, R210), so a lookup never reads one as the other.
struct Marker {
    kind: &'static str,
    hash: String,
    run: Option<Vec<u8>>,
    reviewed: Vec<u8>,
    who: Vec<u8>,
}

/// Whose body a marker opens: this very report's, or — the run's key on it,
/// its hash another's — an earlier report's of this run at this commit.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Whose {
    ThisReport,
    ThisRun,
}

impl Marker {
    fn of(report: &[u8], reviewed: &[u8], run: Option<Vec<u8>>, verifier: Option<&Verifier>) -> Step<Marker> {
        let hash = hash_bytes(report);
        if hash.is_empty() {
            return Err(die(1, &["git hash-object failed — git is required".as_bytes()]));
        }
        let (kind, who) = match verifier {
            Some(v) => (
                "forge-broker-verifier",
                cat(&[b"a verifier, an advisory reviewer from the run's ", &v.rung, b" rung (provider `", &v.provider, b"`), that ran offline and read-only"]),
            ),
            None => ("forge-broker", b"a dispatched reviewer that ran offline and read-only".to_vec()),
        };
        Ok(Marker { kind, hash, run, reviewed: reviewed.to_vec(), who })
    }

    /// The key of a step and the commit it is taken at. A run may review a
    /// pull request again once its head moves: that is another action, not a
    /// retry of the first, so the lookup reads the two together.
    fn key(&self, step: &str) -> Option<Vec<u8>> {
        self.run.as_ref().map(|run| cat(&[b"key=", &idempotency::key(run, step), b" commit=", &self.reviewed]))
    }

    fn text(&self, step: &str) -> Vec<u8> {
        let key = self.key(step).map(|k| cat(&[b" ", &k])).unwrap_or_default();
        cat(&[b"<!-- ", self.kind.as_bytes(), b": ", self.hash.as_bytes(), &key, b" -->"])
    }

    /// Whose body this is, read off the marker that opens it.
    fn reads(&self, body: &[u8], step: &str) -> Option<Whose> {
        let inside = body.strip_prefix(cat(&[b"<!-- ", self.kind.as_bytes(), b": "]).as_slice())?;
        let inside = &inside[..find(inside, b" -->")?];
        let (hash, key) = inside.split_at(inside.iter().position(|&c| c == b' ').unwrap_or(inside.len()));
        if hash == self.hash.as_bytes() {
            return Some(Whose::ThisReport);
        }
        (self.key(step)? == key.strip_prefix(b" ")?).then_some(Whose::ThisRun)
    }
}

/// A body an earlier attempt left on the pull request.
struct Found {
    url: Vec<u8>,
    whose: Whose,
}

/// Where each finding went: posted inline, counted (a LOW), or withheld, its
/// line not in the reviewed diff; and the review body's four sections.
#[derive(Default)]
struct Placed<'a> {
    /// Each finding raised, in the body's order, and whether it is posted.
    raised: Vec<(&'a Finding, bool)>,
    dropped: Vec<Vec<u8>>,
    sections: Vec<u8>,
    /// The inline comments, as a JSON array's members.
    comments: Vec<u8>,
}

/// One landing: a valid report, its answers, and the forge's word on it.
struct Landing<'a> {
    /// The trace policy every read and write of the trace takes.
    trace_config: Vec<u8>,
    opts: &'a Options,
    report: &'a Report,
    judged: &'a Judgments,
    /// The head, when the reviewed commit is behind it.
    drift: Option<Vec<u8>>,
    marker: Marker,
    endpoints: Endpoints,
}

impl Landing<'_> {
    /// Each finding's place, and the sections that say so: a severity states
    /// its absence only where the report did, and what was withheld is counted.
    fn place(&self, hunks: &[Vec<u8>]) -> Placed<'_> {
        let mut p = Placed::default();
        let (in_log, in_body): (Vec<u8>, &str) = match self.drift {
            None => (cat(&[b"the diff of PR #", &self.opts.pr]), "this PR diff"),
            Some(_) => (cat(&[b"the diff from the base to reviewed commit ", &self.report.reviewed]), "the diff at the reviewed commit"),
        };
        for sev in SEVERITIES {
            p.sections.extend_from_slice(format!("\n#### {sev}\n").as_bytes());
            let (mut low, mut posted, mut withheld) = (0, 0, 0);
            for f in self.report.findings.iter().filter(|f| f.severity == sev) {
                let at = cat(&[&f.path, b":", &f.line]);
                if sev == "LOW" {
                    // /review-pr §5's band rule: a LOW is counted and traced,
                    // never posted by an agent path.
                    low += 1;
                    p.raised.push((f, false));
                } else if in_diff(hunks, f) {
                    posted += 1;
                    p.raised.push((f, true));
                    p.sections.extend(cat(&[b"**", &f.id, b"** `", &at, "` — inline below.\n".as_bytes()]));
                    if !p.comments.is_empty() {
                        p.comments.push(b',');
                    }
                    p.comments.extend(cat(&[
                        b"{\"path\":\"",
                        &json_str(&f.path),
                        b"\",\"line\":",
                        &f.line,
                        b",\"side\":\"RIGHT\",\"body\":\"",
                        &json_str(&f.body),
                        b"\"}",
                    ]));
                } else {
                    withheld += 1;
                    note(&[b"dropped ", &f.id, b": ", &at, b" is not in ", &in_log, " — the forge would refuse the whole review for it".as_bytes()]);
                    p.dropped.push(cat(&[&f.id, b" (", &at, b" not in diff)"]));
                }
            }
            let line = if low > 0 {
                format!("— {low} found; counted, not posted (a LOW is never posted by an agent: /review-pr §5).\n")
            } else if posted > 0 {
                String::new()
            } else if withheld > 0 {
                format!("— {withheld} finding(s) withheld: their locations are not in {in_body}; see the broker log.\n")
            } else {
                "— none found.\n".into()
            };
            p.sections.extend_from_slice(line.as_bytes());
        }
        p
    }

    /// The review's JSON payload, one line.
    fn review(&self, placed: &Placed) -> Vec<u8> {
        let r = self.report;
        // The drift line shares the marker's line: the marker opens the body,
        // where a retry finds it, and a reader meets the drift first.
        let mut body = self.marker.text(REVIEW_STEP);
        if let Some(head) = &self.drift {
            body.extend(cat(&[b" Reviewed at ", &r.reviewed, b"; the head has since moved to ", head, b", so comments on lines changed since show as outdated."]));
        }
        body.extend(cat(&[b"\n", &r.verdict_line, "\n\n## Axis 1 — Standards\n".as_bytes(), &placed.sections]));
        body.extend(cat(&[
            b"\n---\n_Standards axis of a review by ",
            &self.marker.who,
            b"; landed by the forge broker (`scripts/forge-broker.kit.sh`) at ",
            &r.reviewed,
        ]));
        for (before, v) in [(", model `", &self.opts.model), (" on `", &self.opts.harness)] {
            if !v.is_empty() {
                body.extend(cat(&[before.as_bytes(), v, b"`"]));
            }
        }
        body.extend_from_slice(". Event: COMMENT, by policy — this review never approves or blocks._\n".as_bytes());
        cat(&[
            b"{\"commit_id\":\"",
            &r.reviewed,
            format!("\",\"event\":\"{EVENT}\",\"body\":\"").as_bytes(),
            &json_str(&body),
            b"\",\"comments\":[",
            &placed.comments,
            b"]}\n",
        ])
    }

    /// The behavior comment's JSON payload, one line: the confirm-list, then
    /// what a verifier judged.
    fn comment(&self) -> Vec<u8> {
        let mut body = cat(&[&self.marker.text(COMMENT_STEP), "\n## Axis 2 — Behavior (for a human)\n\n".as_bytes()]);
        for l in &self.report.behavior {
            body.extend(cat(&[l, b"\n"]));
        }
        if !self.judged.pins.is_empty() {
            body.extend_from_slice(b"\n### Check-table rows, judged\n\n");
            for (id, word) in &self.judged.pins {
                body.extend(cat(&[b"- `", id, "` — ".as_bytes(), word, b"\n"]));
            }
        }
        if !self.judged.findings.is_empty() {
            body.extend_from_slice(b"\n### The kit review's findings, judged\n\n");
            for j in &self.judged.findings {
                body.extend(cat(&[b"- **", &j.id, "** — ".as_bytes(), &j.word, " — `".as_bytes(), &j.path, b":", &j.line, "` — quoting: ".as_bytes(), &j.span, b"\n"]));
            }
        }
        if self.opts.verifier.is_some() {
            body.extend_from_slice("\n---\n_The verifier is advisory: this is not the review a landing requires, and it decides nothing (ADR-0044)._\n".as_bytes());
        }
        body.extend_from_slice("\n---\n_Behavior axis of the same dispatched review; a confirm-list for a human, never resolved by an agent (shared invariant §5)._\n".as_bytes());
        cat(&[b"{\"body\":\"", &json_str(&body), b"\"}\n"])
    }

    /// The dropped and drift lines, on stdout after the answer.
    fn aside(&self, placed: &Placed) -> Vec<u8> {
        let mut out = Vec::new();
        if !placed.dropped.is_empty() {
            out.extend(cat(&[format!("dropped {} finding(s): ", placed.dropped.len()).as_bytes(), &placed.dropped.join(&b", "[..]), b"\n"]));
        }
        if let Some(head) = &self.drift {
            out.extend(cat(&[b"drift: reviewed ", &self.report.reviewed, b", head ", head, b"\n"]));
        }
        out
    }

    /// The two operations, once each: a body an earlier run of this report, or
    /// an earlier attempt of this run, left is named, never posted again
    /// (reliability/R2, R3). Then the trace.
    fn land(&self, placed: &Placed) -> Step<()> {
        let (review, comment) = (self.review(placed), self.comment());
        let at = &self.endpoints;
        if self.opts.dry_run {
            print(&cat(&[b"POST ", &at.review, b"\n", &review, b"POST ", &at.comment, b"\n", &comment, &self.aside(placed)]));
            note(&["dry run — nothing posted, nothing traced".as_bytes()]);
            return Ok(());
        }
        let pr = &self.opts.pr;
        let old_review = self.existing(&at.review, "reviews", REVIEW_STEP)?;
        let old_comment = self.existing(&at.comment, "comments", COMMENT_STEP)?;
        let earlier = Earlier { review: old_review.as_ref().map(|f| f.whose), comment: old_comment.as_ref().map(|f| f.whose) };
        let review_url = post(&at.review, old_review, &review, "the review", &[b"the forge refused the review on PR #", pr, b"; the behavior comment was not attempted"])?;
        let comment_url = post(
            &at.comment,
            old_comment,
            &comment,
            "the behavior comment",
            &[b"the forge refused the behavior comment on PR #", pr, b"; the review is at ", &review_url],
        )?;
        print(&cat(&[&review_url, b"\n", &comment_url, b"\n", &self.aside(placed)]));
        self.record(placed, earlier, &review_url, &comment_url);
        Ok(())
    }

    /// The body an earlier run of this report, or this run's key, left there.
    /// A listing that failed is not an empty listing: it stops the run before
    /// either write, and under a run its outcome is unknown (reliability/R4).
    fn existing(&self, endpoint: &[u8], what: &str, step: &str) -> Step<Option<Found>> {
        // A posted key names the run in public, so under a run a stranger could
        // write the next one first: only a body by someone who may write to the
        // repository is read. And of each only the first line, the marker's: a
        // worker's own text, posted under the operator's name, could carry one.
        let read: &[u8] = match self.marker.run {
            Some(_) => br#".[] | select(.author_association | IN("OWNER","MEMBER","COLLABORATOR")) | "\(.html_url)\t\(.body | split("\n")[0])""#,
            None => br#".[] | "\(.html_url)\t\(.body)""#,
        };
        let listing = forge(
            &[b"api", endpoint, b"--paginate", b"--jq", read],
            None,
            &[
                format!("the forge did not list the {what} of PR #").as_bytes(),
                &self.opts.pr,
                ", so an absent marker cannot be told from an unread one — nothing posted; re-run when the forge answers".as_bytes(),
            ],
        )
        .map_err(|stop| self.unanswered(stop, step))?;
        let mut left: Vec<Found> = lines(&listing)
            .into_iter()
            .filter_map(|l| {
                let tab = l.iter().position(|&c| c == b'\t')?;
                Some(Found { url: l[..tab].to_vec(), whose: self.marker.reads(&l[tab + 1..], step)? })
            })
            .collect();
        let at = left.iter().position(|f| f.whose == Whose::ThisReport).unwrap_or(0);
        Ok((!left.is_empty()).then(|| left.swap_remove(at)))
    }

    /// A read before either post that stopped the run. When the forge did not
    /// answer it, nobody knows whether the step was already taken: under a run
    /// that is the outcome its caller counts as a retry (reliability/R4). A
    /// dry run would have posted nothing, so it records nothing.
    fn unanswered(&self, stop: Stop, step: &str) -> Stop {
        if let (EX_UNAVAILABLE, false, Some(run)) = (stop.0, self.opts.dry_run, &self.marker.run) {
            let key = idempotency::key(run, step);
            note(&[UNKNOWN_OUTCOME.as_bytes(), b": whether ", &key, b" was already taken is not known"]);
            let mut e = self.event("note");
            e.extend([kv("outcome", UNKNOWN_OUTCOME), kv("data.via", "broker"), kv("data.key", &key)]);
            e.push(b"reason=the forge did not answer before this step, so nothing was posted".to_vec());
            self.emit(false, e);
        }
        stop
    }

    /// The trace: never load-bearing, the review landed whatever it says
    /// (ADR-0008 clause 4). `quiet` silences the unconfigured note, said once.
    fn emit(&self, quiet: bool, mut fields: Vec<Vec<u8>>) {
        for (key, v) in [("model=", &self.opts.model), ("harness=", &self.opts.harness)] {
            if !v.is_empty() {
                fields.push(cat(&[key.as_bytes(), v]));
            }
        }
        let mut env = vec![("TRACE_CONFIG", req::os(&self.trace_config))];
        if quiet {
            env.push(("TRACE_QUIET", "1".as_ref()));
        }
        let mut args: Vec<&[u8]> = vec![b"emit"];
        args.extend(fields.iter().map(Vec::as_slice));
        sibling::sh_through("trace.sh", &args, &env);
    }

    fn event(&self, kind: &str) -> Vec<Vec<u8>> {
        vec![cat(&[b"kind=", kind.as_bytes()]), cat(&[b"subject=pr:#", &self.opts.pr])]
    }

    /// What the trace already says of the two bodies on the pull request:
    /// whether any event names the review, whether a verdict does, and whether
    /// any names the comment. A trace that could not be read counts as naming
    /// all of it: a second set of raises would double what the first one said.
    fn traced(&self, review_url: &[u8], comment_url: &[u8]) -> Traced {
        let subject = cat(&[b"pr:#", &self.opts.pr]);
        let r = sibling::sh("trace.sh", &[b"show", &subject], &[("TRACE_CONFIG", req::os(&self.trace_config))], None);
        if !r.ok() {
            return Traced { review: true, verdict: true, comment: true };
        }
        let mut t = Traced::default();
        for (envelope, data) in lines(&r.out).into_iter().map(sibling::envelope) {
            let names = |key, url| sibling::field(data, key) == Some(url);
            if names("review", review_url) {
                t.review = true;
                t.verdict |= sibling::field(envelope, "kind").is_some_and(|k| k.ends_with(b".verdict"));
            }
            t.comment |= names("comment", comment_url);
        }
        t
    }

    /// What landed: one raise per finding placed, then the verdicts — a
    /// verifier's its own kind and nothing else. Each axis is recorded when its
    /// body on the pull request is this report's and no attempt recorded it
    /// yet; one of another report is not — recorded, it would vouch for a body
    /// nobody can read there. What is left out is said in one note, which
    /// repeats no URL the trace already names (reliability/R2).
    fn record(&self, placed: &Placed, earlier: Earlier, review_url: &[u8], comment_url: &[u8]) {
        let landed = [kv("data.review", review_url), kv("data.comment", comment_url)];
        let retry = earlier.review.is_some() || earlier.comment.is_some();
        let another = [earlier.review, earlier.comment].contains(&Some(Whose::ThisRun));
        // Only a run's retry asks the trace; without one a retry is known by
        // its report alone, and both its bodies found mean its first run got
        // past both posts, and so traced them.
        let told = if self.marker.run.is_some() {
            if retry { self.traced(review_url, comment_url) } else { Traced::default() }
        } else {
            let both = earlier.review.is_some() && earlier.comment.is_some();
            Traced { review: false, verdict: both, comment: false }
        };
        let mut review_due = earlier.review != Some(Whose::ThisRun) && !told.verdict;
        let mut comment_due = earlier.comment != Some(Whose::ThisRun) && !told.comment && !(self.marker.run.is_none() && told.verdict);
        if self.opts.verifier.is_some() {
            // Its one verdict judges both bodies, so it is due for both or not
            // at all.
            review_due &= !another;
            comment_due = false;
        }
        if another || !(review_due || comment_due) {
            let mut e = self.event("note");
            e.extend([kv("outcome", "retry"), kv("data.via", "broker")]);
            let [review, comment] = &landed;
            e.extend((!told.review && !review_due).then(|| review.clone()));
            e.extend((!told.comment && !review_due).then(|| comment.clone()));
            e.push(kv(
                "reason",
                if another {
                    note(&["this run already posted another report at this commit; what of this one is not on the pull request is not recorded — review again under a new run to land it".as_bytes()]);
                    "this run's key was found on a body of another report, so what of this report is not on the pull request is not recorded"
                } else {
                    "the review already landed with this report's marker; its raises and verdicts are the first run's"
                },
            ));
            self.emit(false, e);
        }
        if review_due {
            self.record_review(placed, landed);
        }
        if comment_due {
            self.confirm_list();
        }
    }

    /// The review's events: its raises, then a verifier's verdict or the kit's
    /// Axis-1 one.
    fn record_review(&self, placed: &Placed, landed: [Vec<u8>; 2]) {
        for (f, posted) in &placed.raised {
            self.raise(f, *posted);
        }
        let dropped = kv("data.dropped", placed.dropped.len().to_string().as_bytes());
        let reason = kv("reason", if self.report.no_lens { b"no lens ran".as_slice() } else { &self.report.verdict });
        if let Some(v) = &self.opts.verifier {
            for j in &self.judged.findings {
                let mut e = self.event("finding.verify");
                e.extend([kv("outcome", &j.word), kv("data.id", &j.id), cat(&[b"data.where=", &j.path, b":", &j.line])]);
                e.extend([
                    kv("data.agent", "verifier"),
                    kv("data.via", "broker"),
                    kv("reason", "the verifier's verdict on a finding of the kit's review, its evidence on the posted comment"),
                ]);
                self.emit(true, e);
            }
            // Blocked on a CRITICAL or HIGH the report holds, posted or
            // withheld, on a disputed check-table row, or on no lens at all.
            let disputed = self.judged.disputed();
            let blocked = self.report.no_lens
                || disputed > 0
                || self.report.findings.iter().any(|f| f.severity == "CRITICAL" || f.severity == "HIGH");
            let mut e = self.event("verify.verdict");
            e.extend([kv("outcome", if blocked { "blocked" } else { "pass" }), reason, kv("data.via", "broker")]);
            e.extend([
                kv("data.reviewed", &self.report.reviewed),
                kv("data.provider", &v.provider),
                kv("data.rung", &v.rung),
                kv("data.disputed", disputed.to_string().as_bytes()),
            ]);
            e.extend(landed);
            e.push(dropped);
            return self.emit(false, e);
        }
        let mut e = self.event("review.verdict");
        e.extend([kv("outcome", self.report.outcome.as_bytes()), reason, kv("data.axis", "1")]);
        if self.report.no_lens {
            // As /review-pr's NO-LENS.md records it in session.
            e.extend([kv("data.lenses", "0"), kv("data.roster", ROSTER.len().to_string().as_bytes())]);
        }
        e.push(kv("data.via", "broker"));
        e.extend(landed);
        e.extend([kv("data.reviewed", &self.report.reviewed), dropped]);
        self.emit(false, e);
    }

    fn raise(&self, f: &Finding, posted: bool) {
        let mut at = cat(&[&f.path, b":", &f.line]);
        let mut why = if posted {
            "posted inline by the forge broker".to_string()
        } else {
            "a LOW, counted in the review body and never posted (/review-pr §5)".into()
        };
        if !at.iter().all(|&c| c.is_ascii_alphanumeric() || b"./_:-".contains(&c)) {
            at = b"unsafe-path".to_vec();
            why.push_str("; its path is outside the plain set, so data.where says unsafe-path");
        }
        let verifier = self.opts.verifier.is_some();
        let (id, agent) = if verifier { (cat(&[b"V-", &f.id]), "verifier") } else { (f.id.clone(), agent_of(&f.body)) };
        let mut e = self.event("finding.raise");
        e.extend([kv("outcome", "raised"), kv("data.id", &id), kv("data.severity", f.severity.to_ascii_lowercase().as_bytes())]);
        e.extend([kv("data.agent", agent.as_bytes()), kv("data.where", &at), kv("data.via", "broker")]);
        e.extend([kv("data.posted", if posted { "yes" } else { "no" }), kv("reason", why.as_bytes())]);
        self.emit(true, e);
    }

    /// Axis 2 counted by tag, as /review-pr §5b records it.
    fn confirm_list(&self) {
        let c = Confirm::of(&self.report.behavior, &vocabulary_fields());
        let n = |k, v: usize| kv(k, v.to_string().as_bytes());
        let mut e = self.event("review.verdict");
        e.push(kv("outcome", if c.unspecified + c.mixed + c.missing == 0 { "pass" } else { "confirm" }));
        e.extend([kv("data.axis", "2"), kv("data.via", "broker"), n("data.unspecified", c.unspecified), n("data.outward", c.outward.len())]);
        if !c.outward.is_empty() {
            e.push(kv("data.outward_items", c.outward.join(",").as_bytes()));
        }
        e.extend([n("data.mixed", c.mixed), n("data.missing", c.missing), n("data.approved_changed", c.approved_changed)]);
        e.push(b"reason=the confirm-list counted by tag; the items are on the PR comment".to_vec());
        self.emit(true, e);
    }
}

fn kv(key: &str, value: impl AsRef<[u8]>) -> Vec<u8> {
    cat(&[key.as_bytes(), b"=", value.as_ref()])
}

/// Whose body each step had found on the pull request before this attempt
/// posted; none where it posted its own.
#[derive(Clone, Copy)]
struct Earlier {
    review: Option<Whose>,
    comment: Option<Whose>,
}

/// What the trace names already of the bodies on the pull request.
#[derive(Default)]
struct Traced {
    review: bool,
    verdict: bool,
    comment: bool,
}

/// One POST, unless an earlier attempt's body is `already` there: its URL.
/// Never retried here: the caller is the one layer that retries.
fn post(endpoint: &[u8], already: Option<Found>, payload: &[u8], what: &str, failed: &[&[u8]]) -> Step<Vec<u8>> {
    if let Some(Found { url, whose }) = already {
        let of = match whose {
            Whose::ThisReport => "for this report",
            Whose::ThisRun => "of another report under this run's key",
        };
        note(&[what.as_bytes(), b" ", of.as_bytes(), b" already landed: ", &url]);
        return Ok(url);
    }
    forge(&[b"api", b"--method", b"POST", endpoint, b"--input", b"-", b"--jq", b".html_url"], Some(payload), failed).map(chomp)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_json_string_holds_one_line_and_no_control_character() {
        assert_eq!(json_str(b"a\"b\\\n\tc\r\x07\x00\n"), br#"a\"b\\\n\tc\r"#);
        assert_eq!(json_str(b""), b"");
    }

    #[test]
    fn an_endpoint_takes_the_operators_number_everywhere() {
        assert_eq!(with_pr(b"pulls/{pr}/x/{pr}", b"12"), b"pulls/12/x/12");
    }

    // reliability/R1, R2: the marker carries the step's key, and reads back
    // whose body it opens; another run, step or commit is nobody's.
    #[test]
    fn a_marker_reads_its_own_report_and_its_own_runs_key() {
        let of = |hash: &str, run: Option<&[u8]>, reviewed: &[u8]| Marker {
            kind: "forge-broker",
            hash: hash.into(),
            run: run.map(<[u8]>::to_vec),
            reviewed: reviewed.to_vec(),
            who: Vec::new(),
        };
        let mine = of("aa", Some(b"r1"), b"c1");
        let body = |m: &Marker, step| cat(&[&m.text(step), b" Reviewed at"]);
        assert_eq!(mine.text(REVIEW_STEP), b"<!-- forge-broker: aa key=r1:review-post commit=c1 -->");
        assert_eq!(of("aa", None, b"c1").text(REVIEW_STEP), b"<!-- forge-broker: aa -->");
        assert_eq!(mine.reads(&body(&of("aa", None, b"c1"), REVIEW_STEP), REVIEW_STEP), Some(Whose::ThisReport));
        assert_eq!(mine.reads(&body(&of("bb", Some(b"r1"), b"c1"), REVIEW_STEP), REVIEW_STEP), Some(Whose::ThisRun));
        for other in [of("bb", Some(b"r2"), b"c1"), of("bb", Some(b"r1"), b"c2"), of("bb", None, b"c1")] {
            assert_eq!(mine.reads(&body(&other, REVIEW_STEP), REVIEW_STEP), None);
        }
        assert_eq!(mine.reads(&body(&of("bb", Some(b"r1"), b"c1"), COMMENT_STEP), REVIEW_STEP), None);
        assert_eq!(of("aa", None, b"c1").reads(&body(&of("bb", None, b"c1"), REVIEW_STEP), REVIEW_STEP), None);
        assert_eq!(mine.reads(b"<!-- forge-broker-verifier: aa -->", REVIEW_STEP), None);
    }
}
