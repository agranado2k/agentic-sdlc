//! The outcome recorder, `outcomes` (the kit's ADR-0036): the
//! `merge.outcome` lines git and the trace prove, ported line for line from
//! `trace.sh`'s `trace_outcomes` and `trace_outcomes_qa` (PRD-18 wave 2,
//! T-119).
//!
//! A `reverted` against each landed PR whose lines a later `revert` landing
//! removed, a `fixed` against each whose lines a `fix` landing removed or
//! rewrote inside the fix window — git blame at that landing's first parent
//! naming the commit each line came from, mapped to a PR only through a
//! `merge.land` merge sha — and, in a repository holding `.factory/`, a
//! `qa-failed` against the PR each factory ticket whose QA failed links. It
//! reads nothing from a commit message but the type token and, for a revert
//! that removes no line, a 40-hex sha. A second run writes nothing.

use super::read::{envelope, tr_str};
use super::record::{data_of, fix_window, hex_value};
use super::sh::{byte_records, die, outln, Sh};
use std::fs;
use std::process::{Command, Stdio};

/// How long one `data.files` list may grow before the rest is left off.
const FILES_BYTES: usize = 2000;

fn s(b: Vec<u8>) -> String {
    String::from_utf8_lossy(&b).into_owned()
}

/// git in the caller's directory: (success, stdout with trailing newlines
/// dropped), stderr closed.
fn git(args: &[&str]) -> (bool, String) {
    match Command::new("git").args(args).stdin(Stdio::null()).stderr(Stdio::null()).output() {
        Ok(o) => (o.status.success(), String::from_utf8_lossy(&o.stdout).trim_end_matches('\n').to_string()),
        Err(_) => (false, String::new()),
    }
}

fn git_in(args: &[&str], input: &str) -> String {
    super::record::cmd_with("git", args, input).map(|(_, o)| String::from_utf8_lossy(&o).trim_end_matches('\n').to_string()).unwrap_or_default()
}

/// The 40-hex value of a data key, or nothing.
fn hex40(d: &[u8], key: &str) -> String {
    let v = hex_value(d, key);
    if v.len() == 40 {
        v
    } else {
        String::new()
    }
}

/// What the trace says: each landed merge sha's PR, each outcome recorded.
struct Events {
    landed: Vec<(String, String)>,
    recorded: Vec<(String, String, String)>,
    qa: Vec<(String, String)>,
}

impl Events {
    fn pr_of(&self, sha: &str) -> Option<&str> {
        self.landed.iter().find(|(s, _)| s == sha).map(|(_, p)| p.as_str())
    }

    fn sha_of(&self, pr: &str) -> Option<&str> {
        self.landed.iter().find(|(_, p)| p == pr).map(|(s, _)| s.as_str())
    }
}

fn is_pr_subject(s: &str) -> bool {
    s.strip_prefix("pr:#").is_some_and(|d| !d.is_empty() && d.bytes().all(|b| b.is_ascii_digit()))
}

fn read_events(sh: &Sh) -> Events {
    let mut ev = Events { landed: Vec::new(), recorded: Vec::new(), qa: Vec::new() };
    for f in sh.files("") {
        let bytes = fs::read(&f).unwrap_or_default();
        for line in byte_records(&bytes) {
            let e = envelope(line);
            let k = s(tr_str(e, "kind"));
            let subj = s(tr_str(e, "subject"));
            let d = data_of(line);
            let o = s(tr_str(e, "outcome"));
            if k == "merge.land" && o == "landed" && is_pr_subject(&subj) {
                let m = hex40(d, "merge_sha");
                if !m.is_empty() && !ev.landed.iter().any(|(x, _)| *x == m) {
                    ev.landed.push((m, subj.clone()));
                }
            }
            if k == "merge.outcome" && (o == "reverted" || o == "fixed") {
                let b = hex40(d, "by_sha");
                if !b.is_empty() {
                    ev.recorded.push((subj.clone(), b, o.clone()));
                }
            }
            if k == "merge.outcome" && o == "qa-failed" {
                if let Some(t) = ticket_value(d) {
                    ev.qa.push((subj.clone(), t));
                }
            }
        }
    }
    ev
}

/// `"ticket":"[A-Za-z0-9._-]+"` in a data map.
fn ticket_value(d: &[u8]) -> Option<String> {
    let needle = b"\"ticket\":\"";
    let mut from = 0;
    while let Some(i) = super::sh::find(&d[from..], needle) {
        let start = from + i + needle.len();
        let n = d[start..].iter().take_while(|c| c.is_ascii_alphanumeric() || matches!(c, b'.' | b'_' | b'-')).count();
        if n > 0 && d.get(start + n) == Some(&b'"') {
            return Some(String::from_utf8_lossy(&d[start..start + n]).into_owned());
        }
        from = from + i + 1;
    }
    None
}

/// The type a landing's message gives it: its first non-blank line not
/// opening `Merge `, read as `^(fix|revert)(\([^)]*\))?!?:`.
fn typed(message: &str) -> Option<&'static str> {
    let line = message.split('\n').find(|l| !l.trim_matches([' ', '\t']).is_empty() && !l.starts_with("Merge "))?;
    let (ty, rest) = if let Some(r) = line.strip_prefix("revert") {
        ("revert", r)
    } else if let Some(r) = line.strip_prefix("fix") {
        ("fix", r)
    } else {
        return None;
    };
    let rest = match rest.strip_prefix('(') {
        Some(r) => &r[r.find(')')? + 1..],
        None => rest,
    };
    let rest = rest.strip_prefix('!').unwrap_or(rest);
    rest.starts_with(':').then_some(ty)
}

/// The runs of lines a diff removed: (path, start, count).
fn removed_runs(diff: &str) -> Vec<(String, String, String)> {
    let mut runs = Vec::new();
    let mut hdr = false;
    let mut f = String::new();
    for l in diff.split('\n') {
        if l.starts_with("diff --git ") {
            hdr = true;
            f.clear();
            continue;
        }
        if hdr {
            if let Some(p) = l.strip_prefix("--- ") {
                let p = p.strip_suffix('\t').unwrap_or(p);
                f = if p == "/dev/null" { String::new() } else { p.strip_prefix("a/").unwrap_or(p).to_string() };
                continue;
            }
        }
        if l.starts_with("@@ -") {
            hdr = false;
            if f.is_empty() {
                continue;
            }
            let field = l.split_whitespace().nth(1).unwrap_or("");
            let mut parts = field.split(',');
            let first = parts.next().unwrap_or("");
            let st = lead_num(first.get(1..).unwrap_or(""));
            let c = match parts.next() {
                Some(c) => lead_num(c),
                None => 1,
            };
            if c > 0 {
                runs.push((f.clone(), st.to_string(), c.to_string()));
            }
        }
    }
    runs
}

/// awk's `<text> + 0`: its leading digits.
fn lead_num(s: &str) -> u64 {
    s.bytes().take_while(u8::is_ascii_digit).fold(0, |n, b| n * 10 + u64::from(b - b'0'))
}

/// `trace_outcomes`.
pub fn outcomes(sh: &mut Sh, args: &[String]) -> u8 {
    if !args.is_empty() {
        super::sh::usage();
    }
    if !sh.dir_or_note() {
        return 0;
    }
    if !git(&["rev-parse", "--git-dir"]).0 {
        die("outcomes: not inside a git repository — the recorder reads the landings from git");
    }
    let ev = read_events(sh);
    let input: String = ev.landed.iter().map(|(sha, _)| format!("{sha}\n")).collect();
    let input = if input.is_empty() { "\n".to_string() } else { input };
    let have: Vec<String> = git_in(&["cat-file", "--batch-check=%(objectname) %(objecttype)"], &input)
        .split('\n')
        .filter_map(|l| {
            let mut it = l.split_whitespace();
            match (it.next(), it.next()) {
                (Some(n), Some("commit")) => Some(n.to_string()),
                _ => None,
            }
        })
        .collect();
    let window = fix_window(sh);
    let mut typed_landings: Vec<(&'static str, String)> = Vec::new();
    if !have.is_empty() {
        let log = git_in(&["log", "--stdin", "--no-walk=unsorted", "--format=%x01%H%n%B"], &format!("{}\n", have.join("\n")));
        let mut c = String::new();
        let mut done = false;
        for l in log.split('\n') {
            if let Some(h) = l.strip_prefix('\u{1}').filter(|h| !h.is_empty() && h.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))) {
                c = h.to_string();
                done = false;
                continue;
            }
            if c.is_empty() || done || l.trim_matches([' ', '\t']).is_empty() || l.starts_with("Merge ") {
                continue;
            }
            done = true;
            if let Some(ty) = typed(l) {
                typed_landings.push((ty, c.clone()));
            }
        }
    }
    let mut written = 0usize;
    let mut lost = 0usize;
    for (ty, sha) in &typed_landings {
        let (ok, p) = git(&["rev-parse", "--verify", "-q", &format!("{sha}^1")]);
        if !ok {
            continue;
        }
        let by = ev.pr_of(sha).unwrap_or("").to_string();
        let fp: Vec<String> = git(&["rev-list", "--first-parent", &p]).1.split('\n').map(str::to_string).collect();
        let diff = git(&["-c", "core.quotePath=false", "diff", "-U0", "--no-color", "--no-ext-diff", "--no-renames", "--src-prefix=a/", "--dst-prefix=b/", &p, sha]).1;
        let runs = removed_runs(&diff);
        // <pr or -> <path> per attributed line.
        let mut hits: Vec<(String, String)> = Vec::new();
        if !runs.is_empty() {
            let mut blame: Vec<(String, String)> = Vec::new();
            for (f, st, n) in &runs {
                let range = format!("{st},+{n}");
                let out = git(&["blame", "--porcelain", "-L", &range, &p, "--", f]).1;
                for l in out.split('\n') {
                    if blame_header(l) {
                        blame.push((l.split(' ').next().unwrap_or("").to_string(), f.clone()));
                    }
                }
            }
            let mut commits: Vec<String> = blame.iter().map(|(c, _)| c.clone()).collect();
            commits.sort();
            commits.dedup();
            let map: Vec<(String, String)> = commits
                .into_iter()
                .map(|c| {
                    if fp.iter().any(|x| *x == c) {
                        (c.clone(), c)
                    } else {
                        let l = git(&["rev-list", "--first-parent", "--ancestry-path", &format!("{c}..{p}")]).1;
                        let last = l.split('\n').next_back().unwrap_or("").to_string();
                        (c, last)
                    }
                })
                .collect();
            for (c, f) in &blame {
                let landing = map.iter().find(|(x, _)| x == c).map(|(_, l)| l.as_str()).unwrap_or("");
                let pr = if landing.is_empty() { None } else { ev.pr_of(landing) };
                hits.push((pr.unwrap_or("-").to_string(), f.clone()));
            }
        } else if *ty == "revert" {
            let files = git(&["-c", "core.quotePath=false", "diff", "--name-only", "--no-renames", &p, sha]).1;
            let msg = git(&["log", "-1", "--format=%B", sha]).1;
            let mut named: Vec<String> = Vec::new();
            for l in msg.split('\n') {
                let cleaned: String = l.chars().map(|c| if c.is_ascii_alphanumeric() { c } else { ' ' }).collect();
                for w in cleaned.split_whitespace() {
                    if w.len() == 40 && w.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)) {
                        named.push(w.to_string());
                    }
                }
            }
            named.sort();
            named.dedup();
            for n in named {
                if !fp.iter().any(|x| *x == n) {
                    continue;
                }
                let Some(pr) = ev.pr_of(&n) else { continue };
                for f in files.split('\n').filter(|f| f.split_whitespace().next().is_some()) {
                    hits.push((pr.to_string(), f.to_string()));
                }
            }
        }
        lost += hits.iter().filter(|(p, _)| p == "-").count();
        let outcome = if *ty == "fix" { "fixed" } else { "reverted" };
        let at: i64 = if *ty == "fix" { git(&["log", "-1", "--format=%ct", sha]).1.parse().unwrap_or(0) } else { 0 };
        let mut prs: Vec<String> = hits.iter().filter(|(p, _)| p != "-").map(|(p, _)| p.clone()).collect();
        prs.sort();
        prs.dedup();
        for pr in prs {
            if pr == by {
                continue;
            }
            if ev.recorded.iter().any(|(p, b, o)| *p == pr && b == sha && o == outcome) {
                continue;
            }
            let mut days = 0i64;
            if *ty == "fix" {
                let from = ev.sha_of(&pr).unwrap_or("").to_string();
                let ct: i64 = git(&["log", "-1", "--format=%ct", &from]).1.parse().unwrap_or(0);
                days = (at - ct) / 86_400;
                if !(days >= 0 && days < window) {
                    continue;
                }
            }
            let mut files: Vec<String> = hits.iter().filter(|(p, _)| *p == pr).map(|(_, f)| f.clone()).collect();
            files.sort();
            files.dedup();
            let mut list = String::new();
            let mut cut = 0;
            for f in &files {
                if list.chars().count() + f.chars().count() + 1 > FILES_BYTES {
                    cut += 1;
                    continue;
                }
                if !list.is_empty() {
                    list.push(' ');
                }
                list.push_str(f);
            }
            if cut > 0 {
                eprintln!("trace: outcomes: {cut} file(s) left off {pr} data.files, past its {FILES_BYTES}-byte cap");
            }
            let mut line = vec![
                "kind=merge.outcome".to_string(),
                format!("subject={pr}"),
                format!("related={by}"),
                format!("outcome={outcome}"),
                format!("data.by_sha={sha}"),
                format!("data.files={list}"),
            ];
            if *ty == "fix" {
                line.push(format!("data.days={days}"));
                line.push("reason=outcome recorder: a fix landing inside the fix window removed or rewrote lines this PR introduced".to_string());
            } else {
                line.push("reason=outcome recorder: a revert landing removed lines this PR introduced".to_string());
            }
            if !emit(sh, line) {
                return 2;
            }
            written += 1;
        }
    }
    if !qa(sh, &ev, &mut written) {
        return 2;
    }
    if lost != 0 {
        eprintln!("trace: outcomes: {lost} line(s) a revert or a fix removed came from a landing no merge.land with a merge sha names — no outcome for them");
    }
    outln(&format!("trace: outcomes: {written} written"));
    0
}

/// A porcelain blame header line: a 40-hex commit and two or three numbers.
fn blame_header(l: &str) -> bool {
    let f: Vec<&str> = l.split(' ').collect();
    (f.len() == 3 || f.len() == 4)
        && f[0].len() == 40
        && f[0].bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
        && f[1..].iter().all(|n| !n.is_empty() && n.bytes().all(|b| b.is_ascii_digit()))
}

/// One outcome written through the writer, as `( trace_emit … )` was: a
/// refusal said, false.
fn emit(sh: &mut Sh, line: Vec<String>) -> bool {
    let dir = if sh.dir() { sh.root.clone() } else { String::new() };
    sh.arg_session(&line);
    let id = sh.identity();
    let policy = sh.policy(&id, Some(&dir));
    super::emit_with(&line, &policy) == 0
}

/// `trace_outcomes_repo`: `<owner>/<repo>` lower-cased, one `.git` dropped,
/// or nothing.
fn repo(v: &str) -> String {
    let r = v.strip_suffix(".git").unwrap_or(v);
    let parts: Vec<&str> = r.split('/').collect();
    if parts.len() != 2 || parts.iter().any(|p| p.is_empty()) {
        return String::new();
    }
    if !r.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'/' | b'-')) {
        return String::new();
    }
    r.to_ascii_lowercase()
}

/// A YAML scalar's value: quoted, or plain up to a comment.
fn scalar(v: &str) -> String {
    let v = v.trim_start_matches([' ', '\t']);
    for q in ['"', '\''] {
        if let Some(rest) = v.strip_prefix(q) {
            return match rest.find(q) {
                Some(e) => rest[..e].to_string(),
                None => String::new(),
            };
        }
    }
    let mut cut = v.len();
    let b = v.as_bytes();
    for (i, &c) in b.iter().enumerate() {
        if c == b'#' && (i == 0 || b[i - 1] == b' ' || b[i - 1] == b'\t') {
            cut = if i == 0 { 0 } else { i - 1 };
            break;
        }
    }
    v[..cut].trim_end_matches([' ', '\t']).to_string()
}

/// A ticket's front matter: (qa outcome, links.pr).
fn front_matter(text: &str) -> (String, String) {
    let mut qa = String::new();
    let mut pr = String::new();
    let mut top = String::new();
    for (n, l) in text.split('\n').enumerate() {
        let dashes = l.strip_prefix("---").is_some_and(|r| r.trim_matches([' ', '\t']).is_empty());
        if n == 0 {
            if !dashes {
                break;
            }
            continue;
        }
        if dashes {
            break;
        }
        if l.starts_with(|c: char| c != ' ' && c != '\t' && c != '#') {
            top = l.split(':').next().unwrap_or("").to_string();
            continue;
        }
        let body = l.trim_start_matches([' ', '\t']);
        if body.len() == l.len() {
            continue;
        }
        if top == "qa" {
            if let Some(o) = body.strip_prefix("outcome:") {
                qa = scalar(o);
            }
        }
        if top == "links" {
            if let Some(p) = body.strip_prefix("pr:") {
                pr = scalar(p);
            }
        }
    }
    (qa, pr)
}

/// `trace_outcomes_qa`.
fn qa(sh: &mut Sh, ev: &Events, written: &mut usize) -> bool {
    let (ok, top) = git(&["rev-parse", "--show-toplevel"]);
    if !ok || !super::sh::is_dir(&format!("{top}/.factory")) {
        return true;
    }
    let mut bad = String::new();
    let mut odd = 0usize;
    let origin = Command::new("git")
        .args(["-C", &top, "remote", "get-url", "origin"])
        .stderr(Stdio::null())
        .output()
        .ok()
        .filter(|o| o.status.success())
        .map(|o| String::from_utf8_lossy(&o.stdout).trim_end_matches('\n').to_string())
        .unwrap_or_default();
    let origin = ["git@github.com:", "ssh://git@github.com/", "https://github.com/"]
        .iter()
        .find_map(|p| origin.strip_prefix(p))
        .map(repo)
        .unwrap_or_default();
    let items = format!("{top}/.factory/items");
    let mut dirs: Vec<String> = fs::read_dir(&items)
        .map(|rd| rd.filter_map(Result::ok).map(|e| e.file_name().to_string_lossy().into_owned()).filter(|n| !n.starts_with('.')).collect())
        .unwrap_or_default();
    dirs.sort();
    for id in dirs {
        let f = format!("{items}/{id}/ticket.md");
        if !super::sh::is_file(&f) {
            continue;
        }
        if id.is_empty() || !id.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-')) {
            odd += 1;
            continue;
        }
        let text = String::from_utf8_lossy(&fs::read(&f).unwrap_or_default()).into_owned();
        let (qa, mut pr) = front_matter(&text);
        if qa != "fail" {
            continue;
        }
        if let Some(u) = pr.strip_prefix("https://github.com/") {
            if let Some(i) = pr.rfind("/pull/") {
                let n = pr[i + "/pull/".len()..].to_string();
                let owner = u.rfind("/pull/").map(|j| &u[..j]).unwrap_or(u);
                let owner = repo(owner);
                if !origin.is_empty() && owner == origin {
                    pr = format!("#{n}");
                }
            }
        }
        let digits = pr.strip_prefix('#').is_some_and(|d| !d.is_empty() && d.bytes().all(|b| b.is_ascii_digit()));
        if !digits {
            bad.push(' ');
            bad.push_str(&id);
            continue;
        }
        let subj = format!("pr:{pr}");
        if ev.sha_of(&subj).is_none() {
            bad.push(' ');
            bad.push_str(&id);
            continue;
        }
        if ev.qa.iter().any(|(p, t)| *p == subj && *t == id) {
            continue;
        }
        let line = vec![
            "kind=merge.outcome".to_string(),
            format!("subject={subj}"),
            "outcome=qa-failed".to_string(),
            format!("data.ticket={id}"),
            "reason=outcome recorder: the factory ticket that links this PR failed QA".to_string(),
        ];
        if !emit(sh, line) {
            return false;
        }
        *written += 1;
    }
    if !bad.is_empty() {
        eprintln!("trace: outcomes: factory ticket(s){bad} failed QA, but links.pr is not #<digits> or https://github.com/<owner>/<repo>/pull/<digits> for origin's repository, or names a PR with no merge.land — no outcome for them");
    }
    if odd != 0 {
        eprintln!("trace: outcomes: {odd} factory item folder(s) whose name is not a ticket id — not read");
    }
    true
}
