//! `acceptance-guard` — a factory ticket's approved acceptance test files
//! held from the approval to the ticket's done, judged from the base, failing
//! closed (PRD-18, T-118; the kit's ADR-0046, ADR-0051). The port of
//! `scripts/acceptance-guard.sh`, whose file is now its forward; the contract
//! — `check`, `tests`, `held`, the `changed:` lines, `fail-closed <reason>
//! <path>` and exits 1 to 4 — is written in that file's header and in
//! `docs/specs/acceptance.md`.
//!
//! Every read at a ref goes through the policy reader beside the forward
//! (`scripts/policy.sh`) and every stamp line through the vocabulary checker
//! beside it (`scripts/vocab.sh`), as the sh tool ran them, in the C locale;
//! file content is compared from git's objects alone. Nothing read from a
//! ticket is printed but ticket ids, requirement ids, approval commits and
//! `Accept-test:` lines the checker accepted.

use crate::policy_reader::date_ok;
use crate::requirement::{self as req, cat, chomp, covers_ids, is_file, library_defines, os, physical};
use std::ffi::OsString;
use std::io::Write;
use std::os::unix::ffi::OsStringExt;
use std::process::{Command, Stdio};

const MANIFEST: &[u8] = b".factory/project.yaml";
const USAGE: &[u8] = b"usage: sh scripts/acceptance-guard.sh check <base> <head> | tests <ticket> --base <ref> | held --base <ref>";

/// How a run ends early: a caller error on stderr (2), or a line on stdout
/// with its status (a `fail-closed` line, 3).
enum End {
    Die(Vec<u8>),
    Closed(Vec<u8>),
}

type Step<T> = Result<T, End>;

fn closed(reason: &str, p: &[u8]) -> End {
    End::Closed(cat(&[b"fail-closed ", reason.as_bytes(), b" ", p]))
}

/// The first line of a reader's `fail-closed` answer, as `head -n 1` gives it.
fn first_line(v: &[u8]) -> Vec<u8> {
    v.split(|&c| c == b'\n').next().unwrap_or(b"").to_vec()
}

fn out(bytes: &[u8]) {
    let mut o = std::io::stdout().lock();
    let _ = o.write_all(bytes).and_then(|()| o.flush());
}

/// A child in the C locale, in the repository's top level, with no forward
/// of its own named.
fn child(program: &str, top: &[u8]) -> Command {
    let mut c = Command::new(program);
    c.env("LC_ALL", "C").env_remove("AGENTIC_SDLC_SCRIPT").stdin(Stdio::null());
    if !top.is_empty() {
        c.current_dir(req::path(top)).env("PWD", os(top));
    }
    c
}

/// A command's stdout as `$(…)` keeps it and its status; its stderr dropped.
fn quiet(mut c: Command) -> (Option<i32>, Vec<u8>) {
    match c.stderr(Stdio::null()).output() {
        Ok(o) => (o.status.code(), chomp(o.stdout)),
        Err(_) => (None, Vec::new()),
    }
}

struct Guard {
    top: Vec<u8>,
    reader: Vec<u8>,
    vocab: Vec<u8>,
    grammar: Vec<u8>,
    /// The ref every read is made at; empty for the working tree.
    at: Vec<u8>,
}

/// A ticket's front matter and stamp lines, as the sh tool's awk read them.
#[derive(Default, Debug, PartialEq)]
pub struct Ticket {
    pub stage: Vec<u8>,
    pub created: Vec<u8>,
    /// `none`, `yes` or `bad`.
    pub rec: &'static str,
    pub commit: Vec<u8>,
    pub by: Vec<u8>,
    pub at: Vec<u8>,
    /// The `Covers:`, `Test-tier:` and `Accept-test:` lines of the body.
    pub lines: Vec<Vec<u8>>,
}

fn blank(c: u8) -> bool {
    c == b' ' || c == b'\t'
}

fn trim_start_blanks(v: &[u8]) -> &[u8] {
    &v[v.iter().position(|&c| !blank(c)).unwrap_or(v.len())..]
}

fn trim_end_blanks(v: &[u8]) -> &[u8] {
    &v[..v.iter().rposition(|&c| !blank(c)).map_or(0, |i| i + 1)]
}

/// The awk program's `scalar`: a quoted value's inside, or a bare value with
/// a comment and its trailing blanks dropped.
fn scalar(v: &[u8]) -> Vec<u8> {
    let v = trim_start_blanks(v);
    for q in [b'"', b'\''] {
        if v.first() == Some(&q) {
            return match v[1..].iter().position(|&c| c == q) {
                Some(j) => v[1..1 + j].to_vec(),
                None => Vec::new(),
            };
        }
    }
    let cut = if v.first() == Some(&b'#') {
        0
    } else {
        (1..v.len()).find(|&i| v[i] == b'#' && blank(v[i - 1])).map_or(v.len(), |i| i - 1)
    };
    trim_end_blanks(&v[..cut]).to_vec()
}

/// `^---[ \t]*$`.
fn is_rule(l: &[u8]) -> bool {
    l.strip_prefix(b"---").is_some_and(|r| r.iter().all(|&c| blank(c)))
}

/// `^[ \t]+<key>[ \t]*:`, and what follows the colon.
fn nested<'a>(l: &'a [u8], key: &[u8]) -> Option<&'a [u8]> {
    let body = trim_start_blanks(l);
    if body.len() == l.len() {
        return None;
    }
    let rest = trim_start_blanks(body.strip_prefix(key)?);
    rest.strip_prefix(b":")
}

/// `(covers|test(-|[ \t_]+)tier|accept(-|[ \t_]+)test)[ \t]*:` at the start
/// of a lowercased line, its leading blanks dropped.
fn is_stamp_key(lower: &[u8]) -> bool {
    let k = trim_start_blanks(lower);
    let joined = |k: &[u8], a: &[u8], b: &[u8]| -> Option<usize> {
        let r = k.strip_prefix(a)?;
        let sep = if r.first() == Some(&b'-') { 1 } else { r.iter().take_while(|&&c| blank(c) || c == b'_').count() };
        if sep == 0 {
            return None;
        }
        r[sep..].strip_prefix(b).map(|t| k.len() - t.len())
    };
    let end = if k.starts_with(b"covers") {
        Some(6)
    } else {
        joined(k, b"test", b"tier").or_else(|| joined(k, b"accept", b"test"))
    };
    end.is_some_and(|e| trim_start_blanks(&k[e..]).first() == Some(&b':'))
}

/// Read a ticket file's text as the sh tool's awk program read it.
pub fn parse(text: &[u8]) -> Ticket {
    let mut t = Ticket::default();
    let (mut st, mut top) = (0u8, Vec::new());
    let (mut nt, mut nc, mut nb, mut na, mut bad, mut kids) = (0, 0, 0, 0, false, false);
    for (n, raw) in req::lines(text).into_iter().enumerate() {
        let line = raw.strip_suffix(b"\r").unwrap_or(raw);
        if n == 0 {
            if is_rule(line) {
                st = 1;
                continue;
            }
            st = 2;
        }
        if st == 1 && is_rule(line) {
            st = 2;
            continue;
        }
        if st == 1 && line.first().is_some_and(|&c| !blank(c) && c != b'#') {
            let key_end = (0..line.len()).find(|&i| line[i] == b':').map(|c| {
                // `[ \t]*:` matched leftmost: the blanks before the first colon go too.
                line[..c].iter().rposition(|&b| !blank(b)).map_or(0, |j| j + 1)
            });
            top = key_end.map_or(line.to_vec(), |e| line[..e].to_vec());
            let v = scalar(line.iter().position(|&c| c == b':').map_or(line, |c| &line[c + 1..]));
            match top.as_slice() {
                b"tests" => {
                    nt += 1;
                    bad |= !v.is_empty();
                }
                b"stage" => t.stage = v,
                b"created" => t.created = v,
                _ => {}
            }
            continue;
        }
        if st == 1 && top == b"tests" && line.first().is_some_and(|&c| blank(c)) && trim_start_blanks(line).first().is_some_and(|&c| c != b'#') {
            kids = true;
            if let Some(v) = nested(line, b"commit") {
                nc += 1;
                t.commit = scalar(v);
            } else if let Some(v) = nested(line, b"by") {
                nb += 1;
                t.by = scalar(v);
            } else if let Some(v) = nested(line, b"at") {
                na += 1;
                t.at = scalar(v);
            }
            continue;
        }
        if st == 2 && is_stamp_key(&line.to_ascii_lowercase()) {
            t.lines.push(line.to_vec());
        }
    }
    t.rec = if nt > 1 || nc > 1 || nb > 1 || na > 1 || bad {
        "bad"
    } else if nt > 0 && kids {
        "yes"
    } else {
        "none"
    };
    t
}

/// A lifted line's key folded as `key_lines` folds it.
fn folded_key(l: &[u8]) -> Vec<u8> {
    let k = l.split(|&c| c == b':').next().unwrap_or(b"");
    let k = trim_end_blanks(trim_start_blanks(k));
    let mut f = Vec::new();
    let mut i = 0;
    while i < k.len() {
        if blank(k[i]) || k[i] == b'_' {
            while i < k.len() && (blank(k[i]) || k[i] == b'_') {
                i += 1;
            }
            f.push(b'-');
        } else {
            f.push(k[i].to_ascii_lowercase());
            i += 1;
        }
    }
    f
}

fn key_lines<'a>(t: &'a Ticket, want: &[u8]) -> Vec<&'a [u8]> {
    t.lines.iter().map(Vec::as_slice).filter(|l| folded_key(l) == want).collect()
}

/// A stamp line's value, trimmed of sed's `[[:space:]]`.
pub fn value_of(l: &[u8]) -> &[u8] {
    let v = l.iter().position(|&c| c == b':').map_or(l, |i| &l[i + 1..]);
    req::trim_with(v, req::is_space)
}

/// `''`, `.`, `..`, or anything but letters, digits, `.`, `_` and `-` is no id.
pub fn ticket_id_ok(id: &[u8]) -> bool {
    !id.is_empty() && id != b"." && id != b".." && id.iter().all(|c| c.is_ascii_alphanumeric() || matches!(c, b'.' | b'_' | b'-'))
}

/// `^[0-9a-f]{4,64}$`.
fn hex_commit(v: &[u8]) -> bool {
    (4..=64).contains(&v.len()) && v.iter().all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(c))
}

impl Guard {
    fn git(&self, args: &[&[u8]]) -> (Option<i32>, Vec<u8>) {
        let mut c = child("git", &self.top);
        c.args(args.iter().map(|a| os(a)));
        quiet(c)
    }

    fn commit_of(&self, r: &[u8]) -> Option<Vec<u8>> {
        if r.is_empty() || r[0] == b'-' {
            return None;
        }
        let (st, v) = self.git(&[b"rev-parse", b"--verify", b"--quiet", &cat(&[r, b"^{commit}"])]);
        (st == Some(0)).then_some(v)
    }

    fn reader(&self, args: &[&[u8]]) -> (Option<i32>, Vec<u8>) {
        let mut c = child("sh", &self.top);
        c.arg(os(&self.reader)).args(args.iter().map(|a| os(a)));
        quiet(c)
    }

    /// A reader's answer that failed: its own `fail-closed` line, or ours.
    fn refused(answer: &[u8], reason: &str, p: &[u8]) -> End {
        if answer.starts_with(b"fail-closed ") {
            End::Closed(first_line(answer))
        } else {
            closed(reason, p)
        }
    }

    /// The manifest's adoption date: None outside a factory project, empty
    /// when unset.
    fn since(&self) -> Step<Option<Vec<u8>>> {
        let (st, v) = if self.at.is_empty() {
            self.reader(&[b"value", b"acceptance-tests-since"])
        } else {
            if self.commit_of(&self.at).is_none() {
                return Err(closed("no-base", MANIFEST));
            }
            self.reader(&[b"value", b"acceptance-tests-since", b"--base", &self.at])
        };
        match st {
            Some(0) => {}
            Some(3) => return Err(Self::refused(&v, "unreadable", MANIFEST)),
            _ => return Err(closed("unreadable", MANIFEST)),
        }
        if v.is_empty() {
            return Ok(None);
        }
        let v = v.strip_prefix(b"acceptance-tests-since ").map_or(v.clone(), <[u8]>::to_vec);
        Ok(Some(if v == b"unset" { Vec::new() } else { v }))
    }

    /// The ticket's text: read at the base through the reader, or the
    /// working tree's file.
    fn open(&self, p: &[u8]) -> Step<Vec<u8>> {
        let file = if self.at.is_empty() {
            let f = cat(&[&self.top, b"/", p]);
            if !is_file(&f) {
                return Err(closed("missing", p));
            }
            f
        } else {
            let (st, copy) = self.reader(&[b"read", p, b"--base", &self.at]);
            if st != Some(0) || !is_file(&copy) {
                return Err(Self::refused(&copy, "unreadable", p));
            }
            copy
        };
        std::fs::read(req::path(&file)).map_err(|_| closed("unreadable", p))
    }

    /// `vocab_ok`: true when the checker accepts every line.
    fn vocab_ok(&self, lines: &[&[u8]]) -> Step<bool> {
        if lines.is_empty() {
            return Ok(true);
        }
        let mut c = child("sh", &self.top);
        c.arg(os(&self.vocab)).stdin(Stdio::piped()).stdout(Stdio::null()).stderr(Stdio::null());
        let input = cat(&[&lines.join(&b'\n'), b"\n"]);
        let code = c.spawn().ok().and_then(|mut ch| {
            if let Some(mut s) = ch.stdin.take() {
                let _ = s.write_all(&input);
            }
            ch.wait().ok().and_then(|s| s.code())
        });
        match code {
            Some(0) => Ok(true),
            Some(2) => Ok(false),
            _ => Err(closed("unreadable", b"scripts/vocab.sh")),
        }
    }

    /// `approved`: the record held to its shape — its checked `Accept-test:`
    /// lines and its sorted `(id, path)` pairs.
    fn approved<'a>(&self, t: &'a Ticket, p: &[u8]) -> Step<(Vec<&'a [u8]>, Vec<(Vec<u8>, Vec<u8>)>)> {
        let invalid = || closed("invalid", p);
        if t.rec != "yes" || t.by.is_empty() || t.at.is_empty() || !hex_commit(&t.commit) || self.commit_of(&t.commit).is_none() {
            return Err(invalid());
        }
        let accept = key_lines(t, b"accept-test");
        if !self.vocab_ok(&accept)? {
            return Err(invalid());
        }
        let mut pairs: Vec<(Vec<u8>, Vec<u8>)> = accept
            .iter()
            .map(|l| {
                let v = value_of(l);
                let sp = v.iter().position(|&c| c == b' ');
                let id = sp.map_or(v, |i| &v[..i]);
                let pin = sp.map_or(v, |i| &v[i + 1..]);
                let file = (0..pin.len()).find(|&i| pin[i..].starts_with(b"::")).map_or(pin, |i| &pin[..i]);
                (id.to_vec(), file.to_vec())
            })
            .collect();
        pairs.sort_by(|a, b| cat(&[&a.0, b"\t", &a.1]).cmp(&cat(&[&b.0, b"\t", &b.1])));
        pairs.dedup();
        for (_, file) in &pairs {
            let (_, kind) = self.git(&[b"cat-file", b"-t", &cat(&[&t.commit, b":", file])]);
            if kind != b"blob" {
                return Err(invalid());
            }
        }
        Ok((accept, pairs))
    }

    /// `tests <ticket>`: the answer and its status.
    fn tests(&self, want: &[u8], since: &[u8]) -> Step<(Vec<u8>, u8)> {
        let p = cat(&[b".factory/items/", want, b"/ticket.md"]);
        let t = parse(&self.open(&p)?);
        if t.rec != "none" {
            let (accept, _) = self.approved(&t, &p)?;
            let mut s = cat(&[b"approved ", &t.commit, b"\n"]);
            for l in accept {
                s.extend_from_slice(&cat(&[l, b"\n"]));
            }
            return Ok((s, 0));
        }
        let none = |why: &[u8]| Ok((cat(&[b"no-tests ", want, b" ", why, b"\n"]), 0));
        if since.is_empty() {
            return none(b"no-adoption-date");
        }
        if date_ok(&t.created) && t.created.as_slice() < since {
            return none(b"created-before-adoption");
        }
        // Owed only for a covered id stamped with a tier other than manual.
        let covers = key_lines(&t, b"covers");
        let tiers = key_lines(&t, b"test-tier");
        if !self.vocab_ok(&tiers)? {
            return Err(closed("invalid", &p));
        }
        let mut ids = Vec::new();
        if !covers.is_empty() {
            if library_defines(&self.grammar, &["req_covers_ids"]).is_err() {
                return Err(closed("invalid", &self.grammar));
            }
            let mut values: Vec<&[u8]> = covers.iter().map(|l| value_of(l)).collect();
            values.sort_unstable();
            values.dedup();
            if values.len() != 1 {
                return Err(closed("invalid", &p));
            }
            ids = covers_ids(values[0]).ok_or_else(|| closed("invalid", &p))?;
        }
        let auto: Vec<&[u8]> = tiers
            .iter()
            .filter_map(|l| {
                let v = value_of(l);
                let sp = v.iter().position(|&c| c == b' ');
                let tier = sp.map_or(v, |i| &v[i + 1..]);
                (tier != b"manual").then(|| sp.map_or(v, |i| &v[..i]))
            })
            .collect();
        if ids.iter().any(|id| auto.contains(&id.as_slice())) {
            return Ok((cat(&[b"owed ", want, b"\n"]), 4));
        }
        none(b"no-automated-id")
    }

    /// Every ticket file, repository-relative, in the order the sh tool read
    /// them: git's at a ref, the glob's in the working tree.
    fn tickets(&self) -> Vec<Vec<u8>> {
        if !self.at.is_empty() {
            let commit = self.commit_of(&self.at).unwrap_or_default();
            let listing = self.git(&[b"ls-tree", b"-r", b"-z", b"--name-only", &commit, b"--", b".factory/items"]).1;
            return listing
                .split(|&c| c == 0 || c == b'\n')
                .filter(|p| p.strip_prefix(b".factory/items/").and_then(|r| r.strip_suffix(b"/ticket.md")).is_some_and(|d| !d.is_empty() && !d.contains(&b'/')))
                .map(<[u8]>::to_vec)
                .collect();
        }
        let dir = cat(&[&self.top, b"/.factory/items"]);
        let mut names: Vec<Vec<u8>> = std::fs::read_dir(req::path(&dir))
            .map(|rd| rd.filter_map(|e| e.ok()).map(|e| e.file_name().into_vec()).filter(|n| !n.starts_with(b".")).collect())
            .unwrap_or_default();
        names.sort();
        names
            .into_iter()
            .map(|n| cat(&[b".factory/items/", &n, b"/ticket.md"]))
            .filter(|p| is_file(&cat(&[&self.top, b"/", p])))
            .collect()
    }

    /// `check` and `held`: every held ticket's lines, unsorted.
    fn scan(&self, check: Option<(&[u8], &[u8])>) -> Step<Vec<Vec<u8>>> {
        let mut lines = Vec::new();
        for p in self.tickets() {
            let id = &p[b".factory/items/".len()..p.len() - b"/ticket.md".len()];
            if !ticket_id_ok(id) {
                let _ = std::io::stderr().write_all("acceptance-guard: a factory item folder whose name is not a ticket id \u{2014} not read\n".as_bytes());
                continue;
            }
            let t = parse(&self.open(&p)?);
            if t.rec == "none" || t.stage == b"done" {
                continue;
            }
            let (_, pairs) = self.approved(&t, &p)?;
            for (rid, file) in pairs {
                let Some((basec, head)) = check else {
                    lines.push(cat(&[id, b" ", &file]));
                    continue;
                };
                // Changed only when the head differs from the approval AND
                // from the base: the pull request itself moved the file.
                let obj = |c: &[u8]| {
                    let (st, v) = self.git(&[b"rev-parse", b"--verify", b"--quiet", &cat(&[c, b":", &file])]);
                    if st == Some(0) { v } else { Vec::new() }
                };
                let have = obj(head);
                if obj(&t.commit) != have && obj(basec) != have {
                    lines.push(cat(&[b"changed: ", id, b" ", &rid, b" ", &file]));
                }
            }
        }
        Ok(lines)
    }
}

/// `agentic-sdlc acceptance-guard …`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    let here = match req::forward_dir("acceptance-guard") {
        Ok(h) => physical(&h).unwrap_or_default(),
        Err(code) => return code,
    };
    let a: Vec<Vec<u8>> = args.iter().map(|x| x.clone().into_vec()).collect();
    match judge(&here, &a) {
        Ok((answer, code)) => {
            out(&answer);
            code
        }
        Err(End::Die(why)) => {
            let _ = std::io::stderr().write_all(&cat(&[b"acceptance-guard: ", &why, b"\n"]));
            2
        }
        Err(End::Closed(line)) => {
            out(&cat(&[&line, b"\n"]));
            3
        }
    }
}

fn judge(here: &[u8], a: &[Vec<u8>]) -> Step<(Vec<u8>, u8)> {
    let mut g = Guard {
        top: Vec::new(),
        reader: req::join(here, "policy.sh"),
        vocab: req::join(here, "vocab.sh"),
        grammar: req::join(here, "requirement.lib.sh"),
        at: Vec::new(),
    };
    if g.git(&[b"rev-parse", b"--git-dir"]).0 != Some(0) {
        return Err(End::Die(b"not inside a git repository".to_vec()));
    }
    let usage = || End::Die(USAGE.to_vec());
    let cmd = a.first().map_or(&b""[..], Vec::as_slice);
    let mut range = None;
    let mut want = Vec::new();
    match cmd {
        b"check" => {
            if a.len() != 3 {
                return Err(usage());
            }
            let basec = g.commit_of(&a[1]).ok_or_else(|| End::Die(cat(&[b"the base ref names no commit: ", &a[1]])))?;
            let head = g.commit_of(&a[2]).ok_or_else(|| End::Die(cat(&[b"the head ref names no commit: ", &a[2]])))?;
            range = Some((basec, head));
            g.at = std::env::var_os("POLICY_BASE").map(OsString::into_vec).unwrap_or_default();
        }
        b"tests" => {
            if a.len() != 4 || a[2] != b"--base" {
                return Err(usage());
            }
            if !ticket_id_ok(&a[1]) {
                return Err(End::Die(b"not a ticket id: letters, digits, '.', '_' and '-' only".to_vec()));
            }
            want = a[1].clone();
            g.at = a[3].clone();
        }
        b"held" => {
            if a.len() != 3 || a[1] != b"--base" {
                return Err(usage());
            }
            g.at = a[2].clone();
        }
        _ => return Err(usage()),
    }

    let (st, top) = g.git(&[b"rev-parse", b"--show-toplevel"]);
    if st != Some(0) {
        return Err(End::Die(b"no working tree".to_vec()));
    }
    if std::env::set_current_dir(req::path(&top)).is_err() {
        return Err(End::Die(cat(&[b"cannot enter ", &top])));
    }
    g.top = top;
    for h in [&g.reader, &g.vocab, &g.grammar] {
        if !is_file(h) {
            let name = h.rsplit(|&c| c == b'/').next().unwrap_or(b"");
            return Err(closed("missing", &cat(&[b"scripts/", name])));
        }
    }

    let Some(since) = g.since()? else { return Ok((Vec::new(), 0)) };
    if !g.at.is_empty() {
        let (st, v) = g.reader(&[b"read", b"scripts/guards.config.sh", b"--base", &g.at]);
        if st != Some(0) {
            return Err(Guard::refused(&v, "unreadable", b"scripts/guards.config.sh"));
        }
    }

    if cmd == b"tests" {
        return g.tests(&want, &since);
    }
    let mut lines = g.scan(range.as_ref().map(|(b, h)| (b.as_slice(), h.as_slice())))?;
    lines.sort();
    lines.dedup();
    let found = !lines.is_empty();
    let answer = lines.iter().flat_map(|l| [l.as_slice(), b"\n"]).flatten().copied().collect();
    Ok((answer, u8::from(cmd == b"check" && found)))
}
