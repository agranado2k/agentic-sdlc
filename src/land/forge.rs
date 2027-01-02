//! How the landing script reads the forge: the PR's named fields, one job or
//! one run at a time with a bounded retry, and a run watched to its end.

use super::{hex, merged_under, note, number, Land, Step, Stop, MERGE};
use crate::ere;
use crate::sibling::{command, forge_head, gh, named, s, Ran};
use std::io::Write;
use std::process::Stdio;

/// The PR's state, one `name=value` line per field, every value folded onto
/// one line and read back by its name (#684).
const STATE: &str = r#"{state, isDraft, mergeable, mergeStateStatus, reviewDecision: (.reviewDecision // ""), baseRefName,
			ticket: ((.closingIssuesReferences // []) | map(.number|tostring) | first // ""), headRefName: (.headRefName // ""), title,
			url: (.url // "")}
			| to_entries[] | "\(.key)=\(.value | tostring | gsub("[\r\n]"; " "))""#;

/// A job is UNRUN when the forge cancelled it before a runner took it: its
/// conclusion is cancelled and it recorded no step (ADR-0057). WORD judges one
/// job record with a fixed word — `pass`, `unrun`, `red`, or nothing for a
/// skipped or neutral job — and never prints the job's name, which the
/// workflow's author writes; NAME reads it apart, each control character and
/// backslash a space, so no name forges a word or reaches the terminal raw.
const UNRUN_IS: &str = r#"(.conclusion == "cancelled" and ((.steps // []) | length) == 0)"#;

fn word() -> String {
    format!(
        "if .conclusion == \"success\" then \"pass\"\n\telif .conclusion == \"skipped\" or .conclusion == \"neutral\" then empty\n\telif {UNRUN_IS} then \"unrun\"\n\telse \"red\" end"
    )
}

fn name() -> String {
    format!(r#"select({UNRUN_IS}) | .name | gsub("[[:cntrl:]\\\\]"; " ")"#)
}

/// One job record, printed `<id> <name>` when it is stuck in progress after
/// it, or its run, ended; `$s` is the run's status.
const STUCK: &str =
    r#"select(.status != "completed" and ($s == "completed" or (.conclusion // "") != "")) | "\(.id) \(.name)""#;

/// Jobs a page of a run's list: never the whole list at once, which on a
/// 73-job run the forge answered with HTTP 502 for over an hour (#1091).
const JOB_PAGE: i64 = 20;

pub(super) fn sleep(seconds: i64) {
    if let Ok(n @ 1..) = u64::try_from(seconds) {
        std::thread::sleep(std::time::Duration::from_secs(n));
    }
}

/// How a run ended: `Stalled` when its watch outlived the wait.
#[derive(Clone, Copy, PartialEq)]
pub(super) enum End {
    Green,
    Red,
    Stalled,
}

/// The digits after the last `marker` of the last line that ends in them:
/// the number in a URL the forge printed.
pub(super) fn url_number(out: &str, marker: &str) -> Option<String> {
    out.lines().rev().find_map(|l| l.rsplit_once(marker).map(|(_, n)| n).filter(|n| number(n))).map(str::to_string)
}

/// A rate-limited answer (T-216): its code, the seconds to wait and why.
#[derive(Debug, PartialEq)]
struct Limited {
    code: String,
    wait: i64,
    why: String,
}

/// The wait a 4xx answer asks for when it is a rate limit — a 429, or a 403
/// with a Retry-After, no requests remaining, or the words "rate limit" — else
/// `None`, since another read will not change any other 4xx. The Retry-After
/// it names, or a backoff doubling `seconds` each read, at most `max`.
fn limited(answer: &str, err: &str, read: i64, seconds: i64, max: i64) -> Option<Limited> {
    let clean = answer.replace('\r', "");
    let mut head = clean.lines();
    let status = head.next().filter(|l| l.starts_with("HTTP/"));
    let headers: Vec<(String, &str)> = match status {
        None => Vec::new(),
        Some(_) => head
            .take_while(|l| !l.is_empty())
            .filter_map(|l| l.split_once(':').map(|(k, v)| (k.to_ascii_lowercase(), v.trim())))
            .collect(),
    };
    let header = |k: &str| headers.iter().find(|(n, v)| n == k && number(v)).map(|(_, v)| *v);
    let code = status
        .and_then(|l| l.split(' ').nth(1))
        .and_then(|c| c.get(..3))
        .filter(|c| number(c))
        .or_else(|| err.lines().find_map(client_error))?;
    let after = header("retry-after");
    let said = || format!("{answer}\n{err}").to_ascii_lowercase().contains("rate limit");
    let limit = code == "429" || code == "403" && (after.is_some() || header("x-ratelimit-remaining") == Some("0") || said());
    if !limit {
        return None;
    }
    let (wait, why) = match after {
        Some(a) => {
            let n: i64 = a.parse().unwrap_or(i64::MAX);
            (n.min(max), if n <= max { "Retry-After".into() } else { format!("Retry-After {a}s, capped") })
        }
        None => {
            let doubled = u32::try_from(read - 1).ok().and_then(|n| 2i64.checked_pow(n)).and_then(|f| seconds.checked_mul(f));
            (doubled.unwrap_or(i64::MAX).min(max), "backoff".into())
        }
    };
    Some(Limited { code: code.into(), wait, why })
}

/// The status of the last `HTTP 4xx` a stderr line names.
fn client_error(l: &str) -> Option<&str> {
    l.match_indices("HTTP 4").filter_map(|(i, _)| l.get(i + 5..i + 8)).filter(|c| number(c)).last()
}

/// An answer's body: its status line and headers, asked for with `-i`, cut.
fn body(answer: &str) -> &str {
    if !answer.starts_with("HTTP/") {
        return answer;
    }
    let mut rest = answer;
    while let Some((l, after)) = rest.split_once('\n') {
        rest = after;
        if l.is_empty() || l == "\r" {
            return rest;
        }
    }
    ""
}

impl Land {
    /// The forge CLI, its stdout and stderr read.
    pub(super) fn gh(&self, args: &[&str]) -> Ran {
        gh(&args.iter().map(|a| a.as_bytes()).collect::<Vec<_>>(), None)
    }

    /// The same as text, when it exits 0.
    pub(super) fn gh_text(&self, args: &[&str]) -> Option<String> {
        let r = self.gh(args);
        r.ok().then(|| s(&r.text()))
    }

    /// The forge CLI asked to act or to watch, its own chatter on stderr for
    /// the operator and nowhere in the lane.
    fn gh_said(&self, args: &[&str]) -> std::process::Command {
        let mut c = command("gh");
        c.args(args);
        if self.hushed() {
            c.stdout(Stdio::null()).stderr(Stdio::null());
        } else {
            c.stdout(Stdio::from(std::io::stderr()));
        }
        c
    }

    pub(super) fn gh_ask(&self, args: &[&str]) -> bool {
        self.gh_said(args).status().is_ok_and(|st| st.success())
    }

    pub(super) fn read_state(&mut self) -> Step<()> {
        const FIELDS: &str =
            "state,isDraft,mergeable,mergeStateStatus,reviewDecision,baseRefName,closingIssuesReferences,headRefName,title,url";
        // The forge's own reason reaches stderr: this is the first call made.
        let r = self.gh(&["pr", "view", &self.args.pr, "--json", FIELDS, "--jq", STATE]);
        let _ = std::io::stderr().write_all(&r.err);
        if !r.ok() {
            return Err(if self.run.is_some() { self.unknown_merge() } else { self.refuse("the forge did not answer for it") });
        }
        self.state = r.out;
        Ok(())
    }

    fn unknown_merge(&self) -> Stop {
        self.unknown(&self.args.pr, MERGE);
        Stop(69)
    }

    /// Whether the merge of a PR the forge says is merged is this run's own,
    /// made by an attempt that was told it failed: its merge commit's body
    /// opens with this run's key. The forge alone is asked (ADR-0063 clause 3).
    pub(super) fn merged_by_this_run(&mut self) -> Step<bool> {
        let Some(key) = self.key(MERGE) else { return Ok(false) };
        let sha = self.merge_commit();
        let path = format!("repos/{{owner}}/{{repo}}/commits/{sha}");
        let message = hex(&sha).then(|| self.api(&format!("merge commit {sha}"), "its key is not read", &path, ".commit.message")).flatten();
        // The head is what the trace's iteration and review are read at.
        self.read_head();
        match message.filter(|_| hex(&self.head)) {
            Some(m) => match merged_under(&m, &key) {
                Some(lane) if lane != self.args.lane => {
                    let (made, again) = if lane { ("the lane", "with") } else { ("a landing that was not the lane's", "without") };
                    Err(self.refuse(&format!("{made} merged it in this run — land it again {again} --lane to finish and record it")))
                }
                found => Ok(found.is_some()),
            },
            None => Err(self.unknown_merge()),
        }
    }

    pub(super) fn field(&self, name: &str) -> String {
        s(&named(&self.state, name))
    }

    /// The PR's head commit and its date, read once.
    pub(super) fn read_head(&mut self) {
        if !self.head.is_empty() {
            return;
        }
        let f = forge_head(&self.args.pr);
        self.head = Some(s(&named(&f, "oid"))).filter(|h| hex(h)).unwrap_or_else(|| "<unnamed>".into());
        self.head_at = s(&named(&f, "committedDate"));
    }

    pub(super) fn body(&self) -> Option<Vec<u8>> {
        let r = self.gh(&["pr", "view", &self.args.pr, "--json", "body", "--jq", ".body // \"\""]);
        r.ok().then_some(r.out)
    }

    /// One read of the forge's REST API: the program's lines. A failed read is
    /// made again, `job_reads` reads in all, unless the forge answered a 4xx
    /// that is no rate limit; then `None`, the read and what follows named.
    fn api(&self, what: &str, consequence: &str, path: &str, jq: &str) -> Option<String> {
        let mut n = 0;
        loop {
            n += 1;
            let r = self.gh(&["api", path, "-i", "--jq", jq]);
            let (ok, out, err) = (r.ok(), s(&r.out), s(&r.err));
            if ok {
                return Some(body(&out).trim_end_matches(['\n', '\r']).to_string());
            }
            let mut wait = self.seconds;
            let refused = err.lines().any(|l| client_error(l).is_some());
            let limit = if refused { limited(&out, &err, n, self.seconds, self.rate_max) } else { None };
            if (refused && limit.is_none()) || n >= self.job_reads {
                note(&format!("could not read {what} after {n} read(s) — {consequence}"));
                return None;
            }
            if let Some(l) = limit {
                note(&format!("{what}: rate-limited (HTTP {}) — reading again in {}s ({})", l.code, l.wait, l.why));
                wait = l.wait;
            }
            sleep(wait);
        }
    }

    /// Whether a cancelled check's job never ran, and its name: read by its id
    /// as a job of that run and of a run for the PR's head alone (T-211).
    fn unrun_job(&self, run: &str, job: &str) -> Option<String> {
        let jq = format!(
            "if .run_id != {run} or .head_sha != \"{}\" then \"red\" else ({}), ({}) end",
            self.head,
            word(),
            name()
        );
        let path = format!("repos/{{owner}}/{{repo}}/actions/jobs/{job}");
        let out = self.api(&format!("job {job} of run {run}"), "its cancelled check stays red", &path, &jq)?;
        let mut l = out.lines();
        (l.next() == Some("unrun")).then(|| l.next().unwrap_or_default().to_string())
    }

    /// A program's lines for every job of a run, read a page at a time.
    fn run_jobs(&self, run: &str, jq: &str, consequence: &str) -> Option<Vec<String>> {
        let mut all = Vec::new();
        for page in 1.. {
            let path = format!("repos/{{owner}}/{{repo}}/actions/runs/{run}/jobs?per_page={JOB_PAGE}&page={page}");
            let out = self.api(&format!("page {page} of run {run}'s jobs"), consequence, &path, &format!(".total_count, (.jobs[] | {jq})"))?;
            let mut l = out.lines();
            let Some(total) = l.next().filter(|t| number(t)).and_then(|t| t.parse::<i64>().ok()) else {
                note(&format!("run {run}'s jobs answered no count of its jobs — {consequence}"));
                return None;
            };
            all.extend(l.filter(|l| !l.is_empty()).map(str::to_string));
            if page * JOB_PAGE >= total {
                break;
            }
        }
        Some(all)
    }

    /// Whether these job words hold no red, an unrun and a pass: the unrun are
    /// then excused, counted and named on stderr. Any other mix is not.
    fn excused(&mut self, what: &str, words: &[&str], names: &[&str]) -> bool {
        let n = words.iter().filter(|w| **w == "unrun").count();
        if n == 0 || !words.contains(&"pass") || words.iter().any(|w| !["pass", "unrun"].contains(w)) {
            return false;
        }
        self.unrun += n;
        if names.is_empty() {
            note(&format!("{what}: {n} job(s) cancelled before a runner took them — read as neutral, not red (ADR-0057)"));
        }
        for j in names {
            note(&format!("{what}: job '{j}' was cancelled before a runner took it — read as neutral, not red (ADR-0057)"));
        }
        true
    }

    /// Whether every check of the PR that did not pass is skipped, or cancelled
    /// with its job unrun, and one passed. A check run's link is its author's
    /// to write, so a cancelled check is read only through a link naming this
    /// repository's own Actions run and job, nothing after (T-211).
    pub(super) fn checks_unrun_only(&mut self) -> bool {
        let Some(checks) =
            self.gh_text(&["pr", "checks", &self.args.pr, "--json", "bucket,link", "--jq", r#".[] | "\(.bucket) \(.link)""#])
        else {
            return false;
        };
        const PR_URL: &str = "https://[A-Za-z0-9.-]*/[A-Za-z0-9._-]*/[A-Za-z0-9._-]*/pull/[0-9]+";
        let url = self.field("url");
        let runs = ere::matches(&url, PR_URL)
            .then(|| url.rsplit_once("/pull/").map(|(repo, _)| format!("{repo}/actions/runs/")))
            .flatten();
        let (mut words, mut names) = (Vec::new(), Vec::new());
        for l in checks.lines() {
            let l = l.trim();
            let (bucket, link) = l.split_once(' ').unwrap_or((l, ""));
            match bucket {
                "pass" => words.push("pass"),
                "skipping" | "" => {}
                "cancel" => {
                    let ids = runs
                        .as_ref()
                        .and_then(|r| link.trim().strip_prefix(r.as_str())?.split_once("/job/"))
                        .filter(|(run, job)| number(run) && number(job));
                    let unrun = ids.and_then(|(run, job)| {
                        self.read_head();
                        hex(&self.head).then(|| self.unrun_job(run, job)).flatten()
                    });
                    words.push(if unrun.is_some() { "unrun" } else { "red" });
                    names.extend(unrun);
                }
                _ => words.push("red"),
            }
        }
        let names: Vec<&str> = names.iter().map(String::as_str).filter(|n| !n.is_empty()).collect();
        self.excused(&format!("PR #{}'s checks", self.args.pr), &words, &names)
    }

    /// A run watched to its end and judged. A run can end with one job record
    /// still "in progress", which the forge's watch never returns on (#850), so
    /// the job records are read here: each stuck job is re-run once, and the
    /// same job stuck again is a stop, judged red. Records it cannot read leave
    /// for the forge's watch, bounded by the wait.
    pub(super) fn watch(&mut self, run: &str) -> End {
        const LEFT: &str = "left to the forge's watch";
        let (mut asked, mut names, mut tries) = (Vec::new(), Vec::new(), 0);
        loop {
            let path = format!("repos/{{owner}}/{{repo}}/actions/runs/{run}");
            let status = self
                .api(&format!("run {run}'s status"), LEFT, &path, ".status")
                .filter(|st| !st.is_empty() && st.bytes().all(|c| c.is_ascii_lowercase() || c == b'_'));
            let Some(status) = status else { return self.bounded_watch(run) };
            let Some(stuck) = self.run_jobs(run, &format!("\"{status}\" as $s | {STUCK}"), LEFT) else {
                return self.bounded_watch(run);
            };
            if let Some(first) = stuck.first() {
                let (job, name) = first.split_once(' ').unwrap_or((first, first));
                if !number(job) {
                    return self.bounded_watch(run);
                }
                if asked.iter().any(|j| j == job) {
                    // The re-run was asked; the forge has not replaced the record yet.
                    tries += 1;
                    if tries >= self.tries {
                        note(&format!("run {run}'s job '{name}' is still stuck in progress after its re-run — stopped, judged a failure"));
                        return End::Red;
                    }
                } else if names.iter().any(|n| n == name) {
                    note(&format!("run {run}'s job '{name}' is stuck again in progress after its one re-run — stopped, judged a failure"));
                    return End::Red;
                } else {
                    note(&format!("run {run}'s job '{name}' (job {job}) is stuck in progress after it ended — re-running that job, once"));
                    if !self.gh_ask(&["run", "rerun", "--job", job]) {
                        note(&format!("the forge refused to re-run job '{name}' of run {run} — judged a failure"));
                        return End::Red;
                    }
                    asked.push(job.to_string());
                    names.push(name.to_string());
                    tries = 0;
                }
            } else if status == "completed" {
                break;
            }
            self.nap();
        }
        // Completed with no job stuck: the watch returns at once with the verdict.
        if self.gh_ask(&["run", "watch", run, "--exit-status"]) {
            return End::Green;
        }
        let both = format!(r#"(({}) | "w \(.)"), (({}) | "n \(.)")"#, word(), name());
        let Some(jobs) = self.run_jobs(run, &both, "its red verdict stands") else { return End::Red };
        let tagged = |t: &str| jobs.iter().filter_map(|l| l.strip_prefix(t)).filter(|v| !v.is_empty()).collect::<Vec<_>>();
        if self.excused(&format!("run {run}"), &tagged("w "), &tagged("n ")) { End::Green } else { End::Red }
    }

    /// The forge's watch, checked `tries` times, `seconds` apart — one at
    /// least, so a zero-second suite still gives it time — then stopped.
    fn bounded_watch(&self, run: &str) -> End {
        let Ok(mut child) = self.gh_said(&["run", "watch", run, "--exit-status"]).spawn() else { return End::Red };
        let nap = self.seconds.max(1);
        let mut n = 0;
        loop {
            match child.try_wait() {
                Ok(Some(st)) => return if st.success() { End::Green } else { End::Red },
                Ok(None) if n < self.tries => {}
                _ => {
                    let _ = child.kill();
                    let _ = child.wait();
                    note(&format!(
                        "run {run}'s watch did not end within the wait ({} checks, {nap}s apart) — stopped; its workflows are unknown",
                        self.tries
                    ));
                    return End::Stalled;
                }
            }
            n += 1;
            sleep(nap);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_rate_limit_is_read_again() {
        let wait = |a: &str, e: &str, n| limited(a, e, n, 10, 60).map(|l| (l.code, l.wait, l.why));
        let is = |c: &str, w, y: &str| Some((c.to_string(), w, y.to_string()));
        assert_eq!(wait("HTTP/2.0 429 Too Many\r\nRetry-After: 7\r\n\r\n{}", "", 1), is("429", 7, "Retry-After"));
        assert_eq!(wait("HTTP/2.0 429 Too Many\r\nRetry-After: 900\r\n\r\n", "", 1), is("429", 60, "Retry-After 900s, capped"));
        assert_eq!(wait("HTTP/2.0 403 Forbidden\r\nX-Ratelimit-Remaining: 0\r\n\r\n", "", 2), is("403", 20, "backoff"));
        assert_eq!(wait("", "gh: API rate limit exceeded (HTTP 403)", 4), is("403", 60, "backoff"));
        assert_eq!(wait("HTTP/2.0 403 Forbidden\r\nX-Ratelimit-Remaining: 10\r\n\r\n", "no (HTTP 403)", 1), None);
        assert_eq!(wait("", "gh: Not Found (HTTP 404)", 1), None);
    }

    #[test]
    fn an_answers_headers_are_cut() {
        assert_eq!(body("HTTP/2.0 200 OK\nA: b\r\n\r\ncompleted\n"), "completed\n");
        assert_eq!(body("completed\n"), "completed\n");
        assert_eq!(body("HTTP/2.0 200 OK\n"), "");
    }

    #[test]
    fn a_urls_number_is_the_last_lines() {
        assert_eq!(url_number("x\nhttps://h/o/r/issues/12\n", "/issues/").as_deref(), Some("12"));
        assert_eq!(url_number("https://h/o/r/issues/12?x\n", "/issues/"), None);
    }
}
