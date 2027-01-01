//! The readers: `show`, `verify`, `summary` and `export`, and the event
//! reader they share (`trace.sh`'s TRACE_AWK_LIB and its scans), ported
//! line for line (PRD-18 wave 2, T-119).
//!
//! WHY A HAND-ROLLED READER IS SAFE HERE: every line was written by the
//! writer, which escapes each string value, so the only bare `"` in a line
//! are the envelope's own and `,"<key>":"` cannot occur inside a value. A
//! line that did not come from the writer is what `verify` is for, and
//! `export` refuses to run while verify fails.
//!
//! COST IS COMPUTED ON READ, NEVER ON WRITE (the kit's ADR-0008 clause 6):
//! `TRACE_PRICE_<MODEL>='<in>,<out>,<cache_write>,<cache_read>'`, USD per
//! million tokens, read from the policy when the read is made.

use super::record::dstr;
use super::sh::{byte_records, contains, die, find, first_line, out, outln, quiet, today, Sh};
use crate::gate::{self, TracePolicy};
use crate::{policy, policy_reader};
use std::collections::HashMap;
use std::fs;
use std::path::Path;
use std::process::{Command, Stdio};

/// The JSON check `verify` runs when node is on PATH, as `trace.sh` ran it.
const NODE_CHECK: &str = r#"
				const fs = require("fs"); let bad = 0;
				fs.readFileSync(process.argv[1], "utf8").split("\n").forEach((l, i) => {
					if (!l) return;
					try { JSON.parse(l); } catch (e) { console.log(process.argv[1] + ":" + (i + 1) + ": not JSON — " + e.message); bad = 1; }
				});
				process.exit(bad);"#;

const DATA: &[u8] = b",\"data\":{";

/// The schemas the readers judge (the kit's ADR-0064): a line says its own in
/// `v`, and the directory's SCHEMA names the newest it holds. The writer's is
/// the `TRACE_SCHEMA` table.
const SCHEMAS: [&str; 2] = ["1", "2"];

/// Why this trace is not these readers' to judge: its SCHEMA names a version
/// they do not read. None when it names one they do, or nothing.
pub(super) fn foreign_schema(sh: &Sh) -> Option<String> {
    let file = format!("{}/SCHEMA", sh.root);
    let schema = first_line(&file);
    (!schema.is_empty() && !SCHEMAS.contains(&schema.as_str())).then(|| {
        format!("{file} says schema {schema} and this script reads {} — a trace it does not know is not its to judge", SCHEMAS.join(" and "))
    })
}

/// Whether a line opens as the writer opens one, under a schema read here.
fn opens(line: &[u8]) -> bool {
    line.strip_prefix(b"{\"v\":").is_some_and(|l| {
        SCHEMAS.iter().any(|s| l.strip_prefix(s.as_bytes()).is_some_and(|l| l.starts_with(b",\"ts\":\"")))
    })
}

// ---- the event reader --------------------------------------------------------

/// `tr_env`: the line up to its open data map, or all of it.
pub fn envelope(line: &[u8]) -> &[u8] {
    crate::sibling::envelope(line).0
}

/// `tr_data`: the data map, its brace to the character before the line's
/// last, or nothing.
pub(super) fn data(line: &[u8]) -> &[u8] {
    match find(line, DATA) {
        Some(d) if line.len() > d + 8 => &line[d + 8..line.len() - 1],
        _ => b"",
    }
}

/// The data map from its brace to the line's end: `substr(line, d + 8)`.
fn data_tail(line: &[u8]) -> Option<&[u8]> {
    find(line, DATA).map(|d| &line[d + 8..])
}

/// awk's `match(s, /<prefix>[^"]*"/)`: the value of the first occurrence
/// of the prefix that a quote closes.
pub fn match_quoted<'a>(s: &'a [u8], prefix: &[u8]) -> Option<&'a [u8]> {
    let mut from = 0;
    while let Some(i) = find(&s[from..], prefix) {
        let start = from + i + prefix.len();
        if let Some(q) = s[start..].iter().position(|&c| c == b'"') {
            return Some(&s[start..start + q]);
        }
        from = from + i + 1;
    }
    None
}

/// awk's `match(s, /<prefix>[a-z.]+"/)` and its kin: the first occurrence of
/// the prefix followed by one or more bytes of the class, then a quote.
fn match_class<'a>(s: &'a [u8], prefix: &[u8], class: impl Fn(u8) -> bool) -> Option<&'a [u8]> {
    let mut from = 0;
    while let Some(i) = find(&s[from..], prefix) {
        let start = from + i + prefix.len();
        let n = s[start..].iter().take_while(|&&c| class(c)).count();
        if n > 0 && s.get(start + n) == Some(&b'"') {
            return Some(&s[start..start + n]);
        }
        from = from + i + 1;
    }
    None
}

/// Every `[{,]"<key>":"<value>"` in a data map, in order.
fn data_values<'a>(m: &'a [u8], key: &str) -> Vec<&'a [u8]> {
    let needle = format!("\"{key}\":\"");
    let mut found = Vec::new();
    let mut rest = m;
    loop {
        let mut hit = None;
        let mut from = 0;
        while let Some(i) = find(&rest[from..], needle.as_bytes()) {
            let at = from + i;
            if at > 0 && (rest[at - 1] == b'{' || rest[at - 1] == b',') {
                let start = at + needle.len();
                if let Some(q) = rest[start..].iter().position(|&c| c == b'"') {
                    hit = Some((start, start + q));
                    break;
                }
            }
            from = at + 1;
        }
        let Some((s, e)) = hit else { break };
        found.push(&rest[s..e]);
        rest = &rest[e + 1..];
    }
    found
}

/// `[{,]"<key>":"[^"]` — the key is there with a non-empty value.
fn data_has(m: &[u8], key: &str) -> bool {
    let needle = format!("\"{key}\":\"");
    let mut from = 0;
    while let Some(i) = find(&m[from..], needle.as_bytes()) {
        let at = from + i;
        let next = m.get(at + needle.len());
        if at > 0 && (m[at - 1] == b'{' || m[at - 1] == b',') && next.is_some_and(|&c| c != b'"') {
            return true;
        }
        from = at + 1;
    }
    false
}

/// `tr_str`: a string field, still escaped, or nothing.
pub fn tr_str(env: &[u8], key: &str) -> Vec<u8> {
    let needle = format!(",\"{key}\":\"");
    let Some(m) = find(env, needle.as_bytes()) else { return Vec::new() };
    let mut i = m + needle.len();
    let mut out = Vec::new();
    while i < env.len() {
        let c = env[i];
        if c == b'\\' {
            out.extend_from_slice(&env[i..(i + 2).min(env.len())]);
            i += 2;
            continue;
        }
        if c == b'"' {
            break;
        }
        out.push(c);
        i += 1;
    }
    out
}

/// `tr_num`: an integer field as text, or nothing.
pub fn tr_num(env: &[u8], key: &str) -> String {
    let a = format!(",\"{key}\":");
    let b = format!("{{\"{key}\":");
    let m = find(env, a.as_bytes()).map(|m| m + a.len()).or_else(|| find(env, b.as_bytes()).map(|m| m + b.len()));
    let Some(i) = m else { return String::new() };
    env[i..].iter().take_while(|c| c.is_ascii_digit()).map(|&c| c as char).collect()
}

fn num(s: &str) -> f64 {
    s.parse().unwrap_or(0.0)
}

/// `tr_unesc`: the value behind a JSON string body.
pub fn tr_unesc(s: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut i = 0;
    while i < s.len() {
        let c = s[i];
        if c == b'\\' && i + 1 < s.len() {
            out.push(match s[i + 1] {
                b't' => b'\t',
                b'n' => b'\n',
                b'r' => b'\r',
                o => o,
            });
            i += 2;
            continue;
        }
        out.push(c);
        i += 1;
    }
    out
}

/// `tr_csv`: one RFC 4180 field, quoted only when it has to be.
fn tr_csv(s: &[u8]) -> Vec<u8> {
    let special = s.iter().any(|c| matches!(c, b'"' | b',' | b'\n' | b'\r' | b'\t')) || s.first() == Some(&b' ') || s.last() == Some(&b' ');
    if !special {
        return s.to_vec();
    }
    let mut out = vec![b'"'];
    for &c in s {
        if c == b'"' {
            out.push(b'"');
        }
        out.push(c);
    }
    out.push(b'"');
    out
}

/// `tr_cost`: USD from four prices per million tokens.
fn tr_cost(prices: &str, a: f64, b: f64, c: f64, d: f64) -> f64 {
    let f: Vec<f64> = prices.split(',').map(num).collect();
    let p = |i: usize| f.get(i).copied().unwrap_or(0.0);
    a * p(0) / 1_000_000.0 + b * p(1) / 1_000_000.0 + c * p(2) / 1_000_000.0 + d * p(3) / 1_000_000.0
}

fn tokens(env: &[u8]) -> (f64, f64, f64, f64) {
    (num(&tr_num(env, "tok_in")), num(&tr_num(env, "tok_out")), num(&tr_num(env, "tok_cache_w")), num(&tr_num(env, "tok_cache_r")))
}

pub(super) fn lossy(b: &[u8]) -> String {
    String::from_utf8_lossy(b).into_owned()
}

fn lines_of(file: &str) -> Vec<Vec<u8>> {
    let bytes = fs::read(file).unwrap_or_default();
    byte_records(&bytes).into_iter().map(<[u8]>::to_vec).collect()
}

fn check_date(d: &str) {
    let b = d.as_bytes();
    let ok = b.len() == 10
        && b.iter().enumerate().all(|(i, c)| if i == 4 || i == 7 { *c == b'-' } else { c.is_ascii_digit() });
    if !ok {
        die(format!("'{d}' is not a YYYY-MM-DD date"));
    }
}

// ---- show --------------------------------------------------------------------

/// `trace_show`.
pub fn show(sh: &mut Sh, args: &[String]) -> u8 {
    if args.is_empty() {
        super::sh::usage();
    }
    let mut args = args.to_vec();
    let mut subject = String::new();
    if !args[0].starts_with("--") {
        subject = args.remove(0);
        if let Err(form) = sh.check_subject(&subject) {
            die(format!("subject '{subject}' is not {form} — the one spelling emit writes, so the only one worth asking for"));
        }
    }
    let run = match subject.split_once(':') {
        Some(("run", r)) => r.to_string(),
        _ => String::new(),
    };
    let mut since = String::new();
    let mut kind = String::new();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--since" => {
                let Some(v) = args.get(i + 1) else { super::sh::usage() };
                check_date(v);
                since = v.clone();
                i += 2;
            }
            "--kind" => {
                let Some(v) = args.get(i + 1) else { super::sh::usage() };
                if !super::is_kind(v, &sh.tables.kinds) {
                    die(format!("unknown kind '{v}'"));
                }
                kind = v.clone();
                i += 2;
            }
            _ => super::sh::usage(),
        }
    }
    if subject.is_empty() && kind.is_empty() {
        super::sh::usage();
    }
    if !sh.dir_or_note() {
        return 0;
    }
    let subj_q = format!("\"subject\":\"{subject}\"");
    let run_q = format!(",\"run\":\"{run}\"");
    let parent_q = format!(",\"parent\":\"{run}\"");
    let kind_q = format!("\"kind\":\"{kind}\"");
    // The sh reader ran awk once per file: a file awk cannot open said so on
    // stderr, and the last file's status was the reader's.
    let mut status = 0;
    for f in sh.files(&since) {
        let bytes = match fs::read(&f) {
            Ok(b) => {
                status = 0;
                b
            }
            Err(e) => {
                let why = if e.kind() == std::io::ErrorKind::PermissionDenied { "Permission denied".to_string() } else { e.to_string() };
                let _ = std::io::Write::flush(&mut std::io::stdout());
                eprintln!("awk: fatal: cannot open file `{f}' for reading: {why}");
                status = 2;
                continue;
            }
        };
        let mut text = Vec::new();
        for line in byte_records(&bytes).into_iter().map(<[u8]>::to_vec) {
            let env = envelope(&line);
            let mut hit = subject.is_empty() || contains(env, subj_q.as_bytes());
            if !hit {
                if let Some(r) = match_quoted(env, b"\"related\":\"") {
                    hit = r.split(|c| matches!(c, b' ' | b'\t' | b'\n')).any(|t| !t.is_empty() && t == subject.as_bytes());
                }
            }
            if !hit && !run.is_empty() {
                if contains(env, run_q.as_bytes())
                    || (contains(env, parent_q.as_bytes()) && (contains(env, b",\"kind\":\"run.start\"") || contains(env, b",\"kind\":\"run.end\"")))
                {
                    hit = true;
                }
            }
            if hit && (kind.is_empty() || contains(env, kind_q.as_bytes())) {
                text.extend_from_slice(&line);
                text.push(b'\n');
            }
        }
        out(&text);
    }
    status
}

// ---- the advisory scans ------------------------------------------------------

/// What the scans read their tables from.
struct Scan {
    numbered: String,
    factory: String,
    outcomes: String,
    raise_re: String,
    lens_re: String,
    roster_re: String,
    model_on: bool,
    model_ids: String,
    required: String,
    sev_words: String,
}

/// One advisory a scan raised.
enum Finding {
    Spelled(&'static str, String),
    Outcome(String, String),
    Raise(String),
    Lens(&'static str, String),
    Model(String),
    Missing(String, String),
    Severity(String),
}

impl Scan {
    fn spelled_type(v: &str) -> &str {
        v.split(':').next().unwrap_or("")
    }

    fn spelled_ok(&self, v: &str) -> bool {
        let t = Scan::spelled_type(v);
        if !self.numbered.contains(&format!(" {t} ")) {
            return true;
        }
        let r = v.get(t.len() + 1..).unwrap_or("");
        if let Some(d) = r.strip_prefix('#') {
            if d == "0" || (!d.is_empty() && d.as_bytes()[0] != b'0' && d.bytes().all(|b| b.is_ascii_digit())) {
                return true;
            }
        }
        for w in self.factory.split_ascii_whitespace() {
            let Some(p) = w.strip_prefix(&format!("{t}=")) else { continue };
            let Some(d) = r.strip_prefix(&format!("{p}-")) else { continue };
            let digits = !d.is_empty() && d.bytes().all(|b| b.is_ascii_digit());
            if (d.len() == 2 && digits) || (digits && d.len() >= 2 && d.len() <= 6 && !d.starts_with('0')) {
                return true;
            }
        }
        false
    }

    fn spelled_form(&self, v: &str) -> String {
        let t = Scan::spelled_type(v);
        let mut f = format!("{t}:#<digits>");
        for w in self.factory.split_ascii_whitespace() {
            if let Some(p) = w.strip_prefix(&format!("{t}=")) {
                f.push_str(&format!(" or {t}:{p}-<digits>"));
            }
        }
        f
    }

    fn outcome_words(&self, k: &str) -> String {
        let needle = format!(" {k}=");
        match self.outcomes.find(&needle) {
            Some(i) => self.outcomes[i + needle.len()..].split(' ').next().unwrap_or("").to_string(),
            None => String::new(),
        }
    }

    fn outcome_ok(&self, k: &str, o: &str) -> bool {
        if o.contains('|') {
            return false;
        }
        let v = self.outcome_words(k);
        if v == "*" {
            let b = o.as_bytes();
            return !b.is_empty() && b[0].is_ascii_lowercase() && b.iter().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || *c == b'-');
        }
        if v.is_empty() {
            return false;
        }
        format!("|{v}|").contains(&format!("|{o}|"))
    }

    /// Every advisory one line raises, in the scans' order.
    fn line(&self, line: &[u8]) -> Vec<Finding> {
        let mut f = Vec::new();
        let env = envelope(line);
        // spelled_scan
        if let Some(s) = match_quoted(env, b",\"subject\":\"") {
            let s = lossy(s);
            if !self.spelled_ok(&s) {
                f.push(Finding::Spelled("subject", s));
            }
        }
        if let Some(r) = match_quoted(env, b",\"related\":\"") {
            for t in r.split(|c| matches!(c, b' ' | b'\t' | b'\n')).filter(|t| !t.is_empty()) {
                let t = lossy(t);
                if !self.spelled_ok(&t) {
                    f.push(Finding::Spelled("related token", t));
                }
            }
        }
        let kind = match_class(env, b",\"kind\":\"", |c| c.is_ascii_lowercase() || c == b'.').map(lossy);
        // outcome_scan
        if let Some(k) = &kind {
            if let Some(o) = match_quoted(env, b",\"outcome\":\"") {
                let o = lossy(o);
                if !self.outcome_ok(k, &o) {
                    f.push(Finding::Outcome(k.clone(), o));
                }
            }
        }
        // raise_scan and lens_scan
        if let Some(d) = find(line, DATA) {
            let head = &line[..=d];
            let m = &line[d + 8..];
            if contains(head, b",\"kind\":\"finding.raise\"") {
                for v in data_values(m, "id") {
                    let v = lossy(v);
                    if !crate::ere::matches(&v, &self.raise_re) {
                        f.push(Finding::Raise(v));
                    }
                }
            }
            if contains(head, b",\"kind\":\"review.verdict\"") {
                for (k, re) in [("lenses", &self.lens_re), ("roster", &self.roster_re)] {
                    for v in data_values(m, k) {
                        let v = lossy(v);
                        if !crate::ere::matches(&v, re) {
                            f.push(Finding::Lens(k, v));
                        }
                    }
                }
            }
        }
        // model_scan
        if self.model_on && contains(env, b",\"kind\":\"spawn\"") {
            if let Some(m) = match_quoted(env, b",\"model\":\"") {
                let m = lossy(m);
                if !m.is_empty() && (m.contains(' ') || !self.model_ids.contains(&format!(" {m} "))) {
                    f.push(Finding::Model(m));
                }
            }
        }
        // required_scan
        if let Some(k) = &kind {
            let m = data_tail(line).unwrap_or(b"");
            for e in self.required.split(' ').filter(|e| !e.is_empty()) {
                let Some(fld) = e.strip_prefix(&format!("{k}=")) else { continue };
                let present = if fld == "outcome" {
                    let mut from = 0;
                    let mut ok = false;
                    while let Some(i) = find(&env[from..], b",\"outcome\":\"") {
                        let at = from + i + 12;
                        if env.get(at).is_some_and(|&c| c != b'"') {
                            ok = true;
                            break;
                        }
                        from = from + i + 1;
                    }
                    ok
                } else {
                    data_has(m, fld.get(5..).unwrap_or(""))
                };
                if !present {
                    f.push(Finding::Missing(k.clone(), fld.to_string()));
                }
            }
            if k == "finding.raise" && !self.sev_words.is_empty() {
                for v in data_values(m, "severity") {
                    let v = lossy(v);
                    if !v.is_empty() && !self.sev_words.contains(&format!(" {v} ")) {
                        f.push(Finding::Severity(v));
                    }
                }
            }
        }
        f
    }

    fn say(&self, file: &str, nr: usize, finding: &Finding) -> String {
        let tail = "— written before the rule, kept as history; advisory, the verdict is unchanged";
        let what = match finding {
            Finding::Spelled(field, v) => format!("{field} {v} is not {}", self.spelled_form(v)),
            Finding::Outcome(k, o) => {
                let w = self.outcome_words(k);
                let w = if w.is_empty() {
                    "allowed — the kind carries no outcome".to_string()
                } else if w == "*" {
                    "one word".to_string()
                } else {
                    format!("one of {}", w.replace('|', " "))
                };
                format!("{k} outcome '{o}' is not {w}")
            }
            Finding::Raise(v) => format!("finding.raise data.id '{v}' is not {}", self.raise_re),
            Finding::Lens(k, v) => format!("review.verdict data.{k} '{v}' is not {}", if *k == "lenses" { &self.lens_re } else { &self.roster_re }),
            Finding::Model(v) => format!("spawn model '{v}' is not an id the agents policy maps"),
            Finding::Missing(k, fld) => format!("{k} {fld} is missing"),
            Finding::Severity(v) => {
                let w = self.sev_words.strip_prefix(' ').unwrap_or(&self.sev_words);
                let w = w.strip_suffix(' ').unwrap_or(w);
                format!("finding.raise data.severity '{v}' is not one of {w}")
            }
        };
        format!("!  trace: {file}:{nr}: {what} {tail}")
    }
}

/// `trace_shape_re`: the ERE a kind's unconditional row holds a key to.
fn shape_re(sh: &Sh, kind: &str, key: &str) -> String {
    let padded = format!(" {} ", sh.tables.shapes);
    let needle = format!(" {kind}={key}:");
    match padded.find(&needle) {
        Some(i) => padded[i + needle.len()..].split(' ').next().unwrap_or("").to_string(),
        None => die(format!("TRACE_SHAPES has no {kind}={key} row")),
    }
}

/// `trace_severity_words`: the checker's severity words, space-padded.
fn severity_words(sh: &Sh) -> String {
    let vocab = format!("{}/vocab.sh", sh.here);
    if !super::sh::is_file(&vocab) {
        return String::new();
    }
    let o = Command::new("sh").arg(&vocab).arg("fields").stdin(Stdio::null()).stderr(Stdio::null()).output();
    let text = o.map(|o| lossy(&o.stdout)).unwrap_or_default();
    let words: Vec<&str> = text.split('\n').filter_map(|l| l.strip_prefix("severity: ")).collect();
    let w = words.join("\n");
    if w.is_empty() {
        String::new()
    } else {
        format!(" {w} ")
    }
}

/// `trace_model_ids` and `trace_model_scan_args`: (on, " ids ").
fn model_scan_args(sh: &Sh, say: bool) -> (bool, String) {
    let lib = format!("{}/agents.lib.sh", sh.here);
    if !super::sh::is_file(&lib) {
        return (false, String::new());
    }
    let ask = || Command::new("sh").arg(&lib).arg("--ids").env("AGENTS_TIER_QUIET", "1").stdin(Stdio::null()).output();
    match ask() {
        Ok(o) if o.status.success() => {
            let ids = lossy(&o.stdout).trim_end_matches('\n').replace('\n', " ");
            (true, format!(" {ids} "))
        }
        _ => {
            if say {
                let err = ask().map(|o| lossy(&o.stderr).replace('\n', " ")).unwrap_or_default();
                eprintln!("!  trace: spawn models are not judged — the resolver could not list the agents policy's model ids: {err}");
            }
            (false, String::new())
        }
    }
}

fn scan_for(sh: &Sh, say_models: bool) -> Scan {
    let raise_re = shape_re(sh, "finding.raise", "id");
    let lens_re = shape_re(sh, "review.verdict", "lenses");
    let roster_re = shape_re(sh, "review.verdict", "roster");
    let sev_words = severity_words(sh);
    let (model_on, model_ids) = model_scan_args(sh, say_models);
    Scan {
        numbered: format!(" {} ", sh.numbered),
        factory: sh.factory.clone(),
        outcomes: format!(" {} ", sh.tables.outcomes),
        raise_re,
        lens_re,
        roster_re,
        model_on,
        model_ids,
        required: format!(" {} ", sh.tables.required),
        sev_words,
    }
}

// ---- verify -------------------------------------------------------------------

/// The structural fault of a line, or None.
fn fault(line: &[u8], kinds: &str) -> Option<String> {
    if !opens(line) {
        return Some("does not open with the schema version and a timestamp".into());
    }
    if line.last() != Some(&b'}') {
        return Some("does not close with }".into());
    }
    if !ts_ok(line) {
        return Some("timestamp is not UTC ISO seconds".into());
    }
    match match_class(line, b"\"kind\":\"", |c| c.is_ascii_lowercase() || c == b'.') {
        None => Some("carries no kind".into()),
        Some(k) => {
            let k = lossy(k);
            (!format!(" {kinds} ").contains(&format!(" {k} "))).then(|| format!("unknown kind {k}"))
        }
    }
}

fn ts_ok(line: &[u8]) -> bool {
    let pat = b"DDDD-DD-DDTDD:DD:DDZ";
    let mut from = 0;
    while let Some(i) = find(&line[from..], b"\"ts\":\"") {
        let start = from + i + 6;
        let v = &line[start..];
        if v.len() > pat.len()
            && pat.iter().zip(v).all(|(p, c)| if *p == b'D' { c.is_ascii_digit() } else { p == c })
            && v[pat.len()] == b'"'
        {
            return true;
        }
        from = from + i + 1;
    }
    false
}

/// `trace_verify`: the lines it prints on stdout, and its status. `list`
/// prints each advisory; otherwise they are counted elsewhere.
pub fn verify(sh: &mut Sh, since: &str, list: bool) -> (Vec<u8>, u8) {
    if let Some(why) = foreign_schema(sh) {
        eprintln!("x  trace: {why}; update the shared layer before reading this one.");
        return (Vec::new(), 3);
    }
    let node = Command::new("sh").args(["-c", "command -v node"]).stdout(Stdio::null()).stderr(Stdio::null()).status().is_ok_and(|s| s.success());
    let scan = scan_for(sh, list);
    let mut stdout = Vec::new();
    let mut bad = 0u8;
    for f in sh.files(since) {
        let mut n = 0;
        let mut advice = String::new();
        for (i, line) in lines_of(&f).iter().enumerate() {
            match fault(line, &sh.tables.kinds) {
                Some(why) => {
                    stdout.extend_from_slice(format!("{f}:{}: {why}\n", i + 1).as_bytes());
                    n += 1;
                }
                None if list => {
                    for finding in scan.line(line) {
                        advice.push_str(&scan.say(&f, i + 1, &finding));
                        advice.push('\n');
                    }
                }
                None => {}
            }
        }
        eprint!("{advice}");
        if n > 0 {
            bad = 1;
        }
        if node {
            match Command::new("node").arg("-e").arg(NODE_CHECK).arg(&f).stdin(Stdio::null()).output() {
                Ok(o) => {
                    stdout.extend_from_slice(&o.stdout);
                    eprint!("{}", lossy(&o.stderr));
                    if !o.status.success() {
                        bad = 1;
                    }
                }
                Err(_) => bad = 1,
            }
        }
    }
    if !node {
        eprintln!("i  trace: node is not on PATH — lines were checked structurally, not parsed");
    }
    (stdout, bad)
}

/// `verify [--since <date>]`.
pub fn verify_cmd(sh: &mut Sh, args: &[String]) -> u8 {
    let since = since_only(args);
    if !sh.dir_or_note() {
        return 0;
    }
    let (text, st) = verify(sh, &since, true);
    out(&text);
    st
}

fn since_only(args: &[String]) -> String {
    let mut since = String::new();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--since" => {
                let Some(v) = args.get(i + 1) else { super::sh::usage() };
                check_date(v);
                since = v.clone();
                i += 2;
            }
            _ => super::sh::usage(),
        }
    }
    since
}

/// `trace_spelling_note`: one stderr line per kind of history a younger
/// rule would refuse, with its count.
fn spelling_note(sh: &mut Sh, since: &str) {
    let scan = scan_for(sh, true);
    let (mut n, mut o, mut r, mut m, mut l, mut k) = (0, 0, 0, 0, 0, 0);
    for f in sh.files(since) {
        for line in lines_of(&f) {
            if !opens(&line) {
                continue;
            }
            for finding in scan.line(&line) {
                match finding {
                    Finding::Spelled(..) => n += 1,
                    Finding::Outcome(..) => o += 1,
                    Finding::Raise(_) => r += 1,
                    Finding::Model(_) => m += 1,
                    Finding::Lens(..) => l += 1,
                    Finding::Missing(..) | Finding::Severity(_) => k += 1,
                }
            }
        }
    }
    let tail = "— kept as history; sh scripts/trace.sh verify names each with file and line";
    if n > 0 {
        eprintln!("!  trace: {n} numbered subject(s) in the trace are spelled the old way {tail}");
    }
    if o > 0 {
        eprintln!("!  trace: {o} outcome(s) in the trace are not a word their kind declares {tail}");
    }
    if r > 0 {
        eprintln!("!  trace: {r} finding.raise id(s) in the trace are not {} {tail}", scan.raise_re);
    }
    if l > 0 {
        eprintln!("!  trace: {l} review.verdict lens count(s) in the trace are not digits {tail}");
    }
    if k > 0 {
        eprintln!("!  trace: {k} event key(s) in the trace are missing where their kind requires one, or off the vocabulary's severity words {tail}");
    }
    if m > 0 {
        eprintln!("!  trace: {m} spawn model(s) in the trace are not an id the agents policy maps {tail}");
    }
}

// ---- prices ---------------------------------------------------------------------

/// The models that spent tokens, and the price table read for them:
/// (model → prices, the models with no price).
struct Prices {
    table: Vec<(String, String)>,
    missing: Vec<String>,
}

impl Prices {
    fn get(&self, model: &str) -> Option<&str> {
        self.table.iter().find(|(m, _)| m == model).map(|(_, p)| p.as_str())
    }
}

fn price_var(model: &str) -> Option<String> {
    let tok: String = model.chars().map(|c| c.to_ascii_uppercase()).map(|c| if c.is_ascii_uppercase() || c.is_ascii_digit() { c } else { '_' }).collect();
    (!tok.is_empty()).then_some(tok)
}

fn check_price(tok: &str, v: &str) {
    if v.starts_with(',') || v.ends_with(',') || v.contains(",,") {
        die(format!(
            "TRACE_PRICE_{tok}='{v}' has an empty price field — give four values as <in>,<out>,<cache_write>,<cache_read>, with no leading, trailing or doubled comma"
        ));
    }
    let fields: Vec<&str> = if v.is_empty() { Vec::new() } else { v.split(',').collect() };
    for f in &fields {
        let bad = f.is_empty()
            || !f.bytes().all(|b| b.is_ascii_digit() || b == b'.')
            || f.matches('.').count() > 1
            || f.starts_with('.')
            || f.ends_with('.');
        if bad {
            die(format!(
                "TRACE_PRICE_{tok}='{v}' is not four prices — <in>,<out>,<cache_write>,<cache_read>, each a non-negative number of USD per million tokens"
            ));
        }
    }
    if fields.len() != 4 {
        die(format!("TRACE_PRICE_{tok}='{v}' carries {} field(s), not four — <in>,<out>,<cache_write>,<cache_read>, USD per million tokens", fields.len()));
    }
}

/// `trace_load_prices`, then `trace_note_unpriced`.
fn load_prices(sh: &Sh, since: &str) -> Prices {
    let mut models: Vec<String> = Vec::new();
    for f in sh.files(since) {
        for line in lines_of(&f) {
            let env = envelope(&line);
            let (a, b, c, d) = tokens(env);
            if a + b + c + d > 0.0 {
                let m = lossy(&tr_unesc(&tr_str(env, "model")));
                if !m.is_empty() && !m.contains('\n') {
                    models.push(m);
                }
            }
        }
    }
    models.sort();
    models.dedup();
    let mut p = Prices { table: Vec::new(), missing: Vec::new() };
    for m in models {
        let val = price_var(&m).map(|t| (sh.var(&format!("TRACE_PRICE_{t}")), t));
        match val {
            Some((v, t)) if !v.is_empty() => {
                check_price(&t, &v);
                p.table.push((m, v));
            }
            _ => p.missing.push(m),
        }
    }
    if !p.missing.is_empty() {
        eprintln!(
            "!  trace: no price for: {} — set TRACE_PRICE_<MODEL> in the policy file; until then those tokens read 'unpriced', never 0.",
            p.missing.join(" ")
        );
    }
    p
}

/// `trace_days`: a date as a Julian day number.
pub fn days(date: &str) -> i64 {
    let mut it = date.splitn(3, '-').map(|s| s.parse::<i64>().unwrap_or(0));
    let (y, m, d) = (it.next().unwrap_or(0), it.next().unwrap_or(0), it.next().unwrap_or(0));
    let a = (14 - m) / 12;
    let yy = y + 4800 - a;
    let mm = m + 12 * a - 3;
    d + (153 * mm + 2) / 5 + 365 * yy + yy / 4 - yy / 100 + yy / 400 - 32045
}

/// `trace_note_stale_prices`.
fn note_stale_prices(sh: &Sh) {
    let win = sh.var("TRACE_PRICES_STALE_DAYS");
    if win.is_empty() {
        return;
    }
    if !win.bytes().all(|b| b.is_ascii_digit()) || win.chars().count() >= 8 {
        die(format!(
            "TRACE_PRICES_STALE_DAYS='{win}' is not a number of days — give a whole number of at most seven digits, or leave it empty for no window"
        ));
    }
    let path = &sh.config_path;
    if path.is_empty() || !super::sh::is_file(path) {
        return;
    }
    let text = lossy(&fs::read(path).unwrap_or_default());
    let date = text.split('\n').find_map(|l| {
        let i = l.rfind("Last checked:")?;
        let v = l[i + "Last checked:".len()..].trim_start_matches(' ');
        let b = v.as_bytes();
        let ok = b.len() >= 10 && b[..10].iter().enumerate().all(|(i, c)| if i == 4 || i == 7 { *c == b'-' } else { c.is_ascii_digit() });
        ok.then(|| v[..10].to_string())
    });
    let Some(date) = date else { return };
    let mon = &date[5..7];
    let day = &date[8..10];
    if !matches!(mon, "01" | "02" | "03" | "04" | "05" | "06" | "07" | "08" | "09" | "10" | "11" | "12") {
        die(format!("the price table's 'Last checked: {date}' in {path} is not a calendar date — the month must be 01 to 12"));
    }
    let dn: u32 = day.parse().unwrap_or(0);
    if !(1..=31).contains(&dn) {
        die(format!("the price table's 'Last checked: {date}' in {path} is not a calendar date — the day must be 01 to 31"));
    }
    let age = days(&today()) - days(&date);
    let w: i64 = win.parse().unwrap_or(0);
    if age <= w || quiet() {
        return;
    }
    eprintln!(
        "!  trace: the price table was last checked {date}, {age} days ago — past the {win}-day window TRACE_PRICES_STALE_DAYS sets in {path}. The costs below were priced from it anyway; re-check the table and replace the date. Nothing failed."
    );
}

// ---- summary --------------------------------------------------------------------

/// `printf '%d'` of a count summed in doubles.
fn d(x: f64) -> String {
    format!("{x:.0}")
}

/// One printed row of the summary.
fn row(key: &str, n: &str, a: &str, b: &str, c: &str, dd: &str, cost: &str) -> String {
    let pad = key.chars().count();
    let key = if pad < 30 { format!("{key}{}", " ".repeat(30 - pad)) } else { key.to_string() };
    format!("{key} {n:>8} {a:>13} {b:>13} {c:>13} {dd:>13} {cost:>13}\n")
}

/// The share of a window's spawns and sessions, in percent, that may carry no
/// usage before its cost is unknown, when the trace policy names none.
const USAGE_MISSING_PCT_DEFAULT: u64 = 5;

/// The trace policy's TRACE_USAGE_MISSING_PCT: at `POLICY_BASE` through the
/// policy reader when that is set, else as this process read the policy. Only
/// the policy sets it, never the environment.
fn usage_missing_pct(sh: &Sh) -> Result<u64, String> {
    let base = std::env::var("POLICY_BASE").unwrap_or_default();
    let mut at_base = None;
    if !base.is_empty() {
        let top = sh.git(&["rev-parse", "--show-toplevel"]).ok_or("not inside a git repository")?;
        let top = Path::new(&top);
        if let TracePolicy::InTree(rel) = gate::trace_policy(top).ok_or("TRACE_CONFIG names no file")? {
            let text = fs::read(gate::policy_copy(top, &base, &rel)?).map_err(|e| format!("{rel}: {e}"))?;
            at_base = Some(policy::parse(&text).map_err(|line| format!("{rel}:{line} at {base} is not an assignment"))?);
        }
    }
    if at_base.is_none() && sh.config_path.is_empty() {
        return Err("there is no trace policy file".into());
    }
    match at_base.as_ref().unwrap_or(&sh.values).get("TRACE_USAGE_MISSING_PCT") {
        None => Ok(USAGE_MISSING_PCT_DEFAULT),
        Some(v) if policy_reader::percent(v) => Ok(num(&lossy(v)) as u64),
        Some(v) => Err(format!("TRACE_USAGE_MISSING_PCT='{}' is not a whole percentage from 0 to 100", lossy(v))),
    }
}

/// Whether `missing` of `units` is too many to total the cost. A threshold
/// that cannot be read allows none.
fn cost_unknown(sh: &Sh, missing: usize, units: usize) -> bool {
    if missing == 0 {
        return false;
    }
    let pct = usage_missing_pct(sh).unwrap_or_else(|why| {
        eprintln!("x trace: the missing-usage threshold cannot be read ({why}) — with usage missing, the cost reads unknown.");
        0
    });
    missing as u64 * 100 > pct * units as u64
}

/// `trace_summary`.
pub fn summary(sh: &mut Sh, args: &[String]) -> u8 {
    let mut since = String::new();
    let mut by = "kind".to_string();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--since" => {
                let Some(v) = args.get(i + 1) else { super::sh::usage() };
                check_date(v);
                since = v.clone();
                i += 2;
            }
            "--by" => {
                let Some(v) = args.get(i + 1) else { super::sh::usage() };
                if !matches!(v.as_str(), "kind" | "skill" | "model" | "session" | "tier" | "domain") {
                    die(format!("--by '{v}' is not an axis — the axes are kind, skill, model, session, tier, domain"));
                }
                by = v.clone();
                i += 2;
            }
            _ => super::sh::usage(),
        }
    }
    if !sh.dir_or_note() {
        return 0;
    }
    let (bad, vst) = verify(sh, &since, false);
    if vst != 3 {
        spelling_note(sh, &since);
    }
    let mut head = String::new();
    if vst == 3 {
        head = format!("verify: UNSUPPORTED SCHEMA {}\n", first_line(&format!("{}/SCHEMA", sh.root)));
    } else if vst != 0 {
        let bad = lossy(&bad);
        let bad = bad.trim_end_matches('\n');
        if !bad.is_empty() {
            eprintln!("{bad}");
        }
        let mut pairs: Vec<String> = bad
            .split('\n')
            .map(|l| {
                let mut it = l.splitn(3, ':');
                match (it.next(), it.next()) {
                    (Some(a), Some(b)) => format!("{a}:{b}"),
                    (Some(a), None) => a.to_string(),
                    _ => String::new(),
                }
            })
            .filter(|p| !p.is_empty())
            .collect();
        pairs.sort();
        pairs.dedup();
        head = format!("verify: FAILED — {} bad line(s) on this selection; the totals below include them\n", pairs.len());
    }
    out(head.as_bytes());
    let prices = load_prices(sh, &since);
    note_stale_prices(sh);
    let files = sh.files(&since);
    if files.is_empty() {
        out(row(&by, "events", "tok_in", "tok_out", "tok_cache_w", "tok_cache_r", "cost_usd").as_bytes());
        out(row("TOTAL", "0", "0", "0", "0", "0", "0.000000").as_bytes());
        return 0;
    }
    struct G {
        n: f64,
        s: [f64; 4],
        cost: f64,
        miss: bool,
    }
    let mut groups: Vec<(Vec<u8>, G)> = Vec::new();
    // Each spawn (an `agent.stop` subject) and session (a `session.usage`
    // subject), and whether any of its events says its usage was read: a
    // token count, or the `last_msg` a hook carries forward when nothing is
    // new since a counted message. An event with no subject is its own unit.
    let mut units: HashMap<Vec<u8>, bool> = HashMap::new();
    for f in &files {
        for line in lines_of(f) {
            let env = envelope(&line);
            let key = tr_unesc(&tr_str(env, &by));
            let idx = match groups.iter().position(|(k, _)| *k == key) {
                Some(i) => i,
                None => {
                    groups.push((key, G { n: 0.0, s: [0.0; 4], cost: 0.0, miss: false }));
                    groups.len() - 1
                }
            };
            let g = &mut groups[idx].1;
            g.n += 1.0;
            let (a, b, c, dd) = tokens(env);
            if matches!(tr_str(env, "kind").as_slice(), b"agent.stop" | b"session.usage") {
                let unit = Some(tr_str(env, "subject")).filter(|u| !u.is_empty()).unwrap_or_else(|| tr_str(env, "id"));
                *units.entry(unit).or_default() |=
                    sh.tables.tokens.split(' ').any(|t| !tr_num(env, t).is_empty()) || !dstr(data(&line), "last_msg").is_empty();
            }
            g.s[0] += a;
            g.s[1] += b;
            g.s[2] += c;
            g.s[3] += dd;
            if a + b + c + dd > 0.0 {
                let m = lossy(&tr_unesc(&tr_str(env, "model")));
                match prices.get(&m).filter(|_| !m.is_empty()) {
                    Some(p) => g.cost += tr_cost(p, a, b, c, dd),
                    None => g.miss = true,
                }
            }
        }
    }
    groups.sort_by(|x, y| x.0.cmp(&y.0));
    let mut text = row(&by, "events", "tok_in", "tok_out", "tok_cache_w", "tok_cache_r", "cost_usd");
    let (mut n, mut s, mut total, mut miss) = (0.0, [0.0f64; 4], 0.0f64, false);
    for (k, g) in &groups {
        let key = if k.is_empty() { "(none)".to_string() } else { lossy(k) };
        let carried = (!g.miss).then(|| format!("{:.12}", g.cost));
        let cost = carried.as_ref().map_or_else(|| "unpriced".to_string(), |c| format!("{:.6}", num(c)));
        text.push_str(&row(&key, &d(g.n), &d(g.s[0]), &d(g.s[1]), &d(g.s[2]), &d(g.s[3]), &cost));
        n += g.n;
        for j in 0..4 {
            s[j] += g.s[j];
        }
        match carried {
            Some(c) => total += num(&c),
            None => miss = true,
        }
    }
    let missing = units.values().filter(|has| !**has).count();
    let cost = if cost_unknown(sh, missing, units.len()) {
        "unknown".to_string()
    } else if miss {
        "unpriced".to_string()
    } else {
        format!("{total:.6}")
    };
    text.push_str(&row("TOTAL", &d(n), &d(s[0]), &d(s[1]), &d(s[2]), &d(s[3]), &cost));
    if missing > 0 {
        text.push_str(&format!("cost: {cost} ({missing} missing)\n"));
    }
    out(text.as_bytes());
    0
}

// ---- export ---------------------------------------------------------------------

/// `trace_export`.
pub fn export(sh: &mut Sh, args: &[String]) -> u8 {
    let mut since = String::new();
    let mut csv = false;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--since" => {
                let Some(v) = args.get(i + 1) else { super::sh::usage() };
                check_date(v);
                since = v.clone();
                i += 2;
            }
            "--csv" => {
                csv = true;
                i += 1;
            }
            _ => super::sh::usage(),
        }
    }
    if !sh.dir_or_note() {
        return 0;
    }
    let (bad, vst) = verify(sh, &since, false);
    if vst != 3 {
        spelling_note(sh, &since);
    }
    if vst == 3 {
        eprintln!("x trace: export refused — the schema of this trace is not this reader's, so nothing here can honestly be exported. Nothing was printed; verify's own line above names both versions.");
        return 3;
    }
    if vst != 0 {
        let bad = lossy(&bad);
        let bad = bad.trim_end_matches('\n');
        if !bad.is_empty() {
            eprintln!("{bad}");
        }
        eprintln!("x trace: export refused — verify fails on this selection. Nothing was printed; a correction is a new event, never an edit to a file.");
        return vst;
    }
    let prices = if csv {
        let p = load_prices(sh, &since);
        note_stale_prices(sh);
        p
    } else {
        Prices { table: Vec::new(), missing: Vec::new() }
    };
    let cols_s = format!("v ts id kind {} {} cost_usd priced_at price_src data", sh.tables.strings, sh.tables.tokens);
    let cols: Vec<&str> = cols_s.split(' ').filter(|c| !c.is_empty()).collect();
    let files = sh.files(&since);
    if files.is_empty() {
        if csv {
            outln(&cols_s.replace(' ', ","));
        }
        return 0;
    }
    let nums: Vec<String> = std::iter::once("v".to_string()).chain(sh.tables.tokens.split(' ').map(str::to_string)).collect();
    let at = super::sh::now_iso();
    let src = if sh.config_path.is_empty() { "none".to_string() } else { sh.config_path.clone() };
    let mut text: Vec<u8> = Vec::new();
    if csv {
        let head: Vec<Vec<u8>> = cols.iter().map(|c| tr_csv(c.as_bytes())).collect();
        text.extend_from_slice(&head.join(&b","[..]));
        text.push(b'\n');
    }
    for f in &files {
        for line in lines_of(f) {
            if !csv {
                text.extend_from_slice(&line);
                text.push(b'\n');
                continue;
            }
            let env = envelope(&line);
            let (a, b, c, dd) = tokens(env);
            let m = lossy(&tr_unesc(&tr_str(env, "model")));
            let cost = if a + b + c + dd == 0.0 {
                format!("{:.6}", 0.0)
            } else {
                match prices.get(&m).filter(|_| !m.is_empty()) {
                    Some(p) => format!("{:.6}", tr_cost(p, a, b, c, dd)),
                    None => "unpriced".to_string(),
                }
            };
            let mut fields: Vec<Vec<u8>> = Vec::new();
            for k in &cols {
                let v: Vec<u8> = match *k {
                    "cost_usd" => cost.clone().into_bytes(),
                    "priced_at" => at.clone().into_bytes(),
                    "price_src" => src.clone().into_bytes(),
                    "data" => data(&line).to_vec(),
                    k if nums.iter().any(|n| n == k) => tr_num(env, k).into_bytes(),
                    k => tr_unesc(&tr_str(env, k)),
                };
                fields.push(tr_csv(&v));
            }
            text.extend_from_slice(&fields.join(&b","[..]));
            text.push(b'\n');
        }
    }
    out(&text);
    0
}
