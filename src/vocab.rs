//! `vocab` — the vocabulary checker (PRD-18, T-117). The port of
//! `scripts/vocab.sh`, whose file is now its forward.
//!
//! `vocab [check] [--writer <w>] [<line> …]` holds decision lines, from the
//! arguments or standard input, to the effective vocabularies: nothing
//! printed and exit 0 when every line is legal, one `x vocab:` stderr line
//! per violation and exit 2 when one is not. `vocab fields` prints the
//! effective vocabularies. The policy file is read through the policy-file
//! parser (`policy`), never run: a line it refuses is exit 78 (docs/specs/
//! port.md, ruling 8). Under `POLICY_BASE` the policy is the base's, read by
//! the policy reader beside the forward, failing closed with exit 3.
//!
//! Every message, and the order they come in, is the sh checker's byte for
//! byte; the comments name the sh function each piece ports.

use crate::policy;
use crate::requirement as req;
use std::collections::HashMap;
use std::ffi::{OsStr, OsString};
use std::io::{Read, Write};
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::process::{Command, Stdio};

const TOKEN_SHAPE: &str = "[a-z][a-z0-9-]*";
const TOKEN_MAX: usize = 64;
const QUERY_TERMS: usize = 8;
const PIN_MAX: usize = 200;
const RUNID_MAX: usize = 32;

/// The words that carry an answer (`vocab_neutral_ok`): a literal, never policy.
const ANSWER_WORDS: &[u8] = b" safe unsafe risky right wrong correct incorrect good bad best worst better worse ok okay recommended preferred obvious proper improper ";

/// The shipped vocabularies (`vocab_shipped_defaults`), read only when
/// discovery finds no policy file. `scripts/vocab.config.sh` restates them.
const DEFAULTS: &[(&str, &str)] = &[
    ("VOCAB_FIELDS", "tier label domain severity status action outcome confidence command-shaped author-kind targets class risk risk-confidence test-tier accept-test result scope surface finding-verdict edits runs"),
    ("VOCAB_OPEN", "domain class"),
    ("VOCAB_QUERY", "targets"),
    ("VOCAB_QUALIFIED", "risk"),
    ("VOCAB_KEYED", "test-tier accept-test"),
    ("VOCAB_PIN", "accept-test"),
    ("VOCAB_NAMED", "edits"),
    ("VOCAB_RUNID", "runs"),
    ("VOCAB_TIER", "planner implementer mechanical reviewer"),
    ("VOCAB_LABEL", "ready-for-agent none"),
    ("VOCAB_DOMAIN", "content code tests html-report self-implemented"),
    ("VOCAB_SEVERITY", "critical high medium low"),
    ("VOCAB_STATUS", "mixed-commit unspecified specified missing"),
    ("VOCAB_ACTION", "apply reply escalate"),
    ("VOCAB_OUTCOME", "pass fail paper-cut"),
    ("VOCAB_CONFIDENCE", "low medium high"),
    ("VOCAB_COMMAND_SHAPED", "yes no"),
    ("VOCAB_AUTHOR_KIND", "bot human"),
    ("VOCAB_RISK", "low high"),
    ("VOCAB_RISK_QUALIFIED", "high"),
    ("VOCAB_RISK_REASONS", "irreversible security invisible shared-layer unclear unlearned outward"),
    ("VOCAB_RISK_RESERVED", "unlearned outward"),
    ("VOCAB_RISK_CONFIDENCE", "low medium high"),
    ("VOCAB_TEST_TIER", "unit suite e2e manual"),
    ("VOCAB_RESULT", "pass fail skipped"),
    ("VOCAB_SCOPE", "inside outward"),
    ("VOCAB_SURFACE", "output-format flag exit-code agent-rule other"),
    ("VOCAB_FINDING_VERDICT", "confirmed disputed"),
    ("VOCAB_EDITS", "lens skill check policy"),
    ("VOCAB_BOUND", "8"),
    ("VOCAB_BOUNDS", "test-tier=32 accept-test=32"),
    ("VOCAB_RULES", "command-shaped=yes => action!=apply"),
];

const USAGE: &str = "usage: sh scripts/vocab.sh [check] [--writer <w>] [<line> …]
                                lines as arguments, or on stdin
       sh scripts/vocab.sh fields
                                print the effective vocabularies
  a line is `<Field>: <value>`; a field is one the policy file declares;
  <w> is planner (the default) or risk-rule — the one writer of a reason
  the policy reserves;
  the caller hands it bare `Field: value` lines: a markdown-wrapped line
  (`- Tier: …`, `**Tier:** …`) is not a decision line to it, and is ignored;
  a first argument with no colon is a subcommand, and only these two exist
";

/// How the run ends early: an exit status, its lines already written.
struct Exit(u8);

fn cat(parts: &[&[u8]]) -> Vec<u8> {
    parts.concat()
}

fn quoted(s: &[u8]) -> Vec<u8> {
    cat(&[b"'", s, b"'"])
}

/// The trailing newlines command substitution drops.
fn chomp(mut s: Vec<u8>) -> Vec<u8> {
    while s.last() == Some(&b'\n') {
        s.pop();
    }
    s
}

/// What `$(printf '%s' "$1" | sed …)` gives: the sed script run on each line,
/// then the trailing newlines command substitution drops.
fn per_line(s: &[u8], f: impl Fn(&[u8]) -> Vec<u8>) -> Vec<u8> {
    chomp(s.split(|&c| c == b'\n').map(f).collect::<Vec<_>>().join(&b'\n'))
}

/// `vocab_trim`.
fn trim(s: &[u8]) -> Vec<u8> {
    per_line(s, |l| req::trim_with(l, req::is_space).to_vec())
}

/// `vocab_field_key`: trimmed, each run of blanks and underscores one hyphen,
/// A-Z lowered.
fn field_key(s: &[u8]) -> Vec<u8> {
    per_line(s, |l| {
        let mut out = Vec::new();
        let mut run = false;
        for &c in req::trim_with(l, req::is_space) {
            if req::is_space(c) || c == b'_' {
                if !run {
                    out.push(b'-');
                }
                run = true;
            } else {
                out.push(c.to_ascii_lowercase());
                run = false;
            }
        }
        out
    })
}

/// An unquoted expansion's fields: split on the default IFS.
fn words(s: &[u8]) -> Vec<&[u8]> {
    s.split(|&c| c == b' ' || c == b'\t' || c == b'\n').filter(|w| !w.is_empty()).collect()
}

/// `vocab_in_list`: a padded-string match, a candidate holding a space never
/// a member.
fn in_list(list: &[u8], x: &[u8]) -> bool {
    if x.is_empty() || x.contains(&b' ') {
        return false;
    }
    in_padded(&cat(&[b" ", list, b" "]), x)
}

fn find(hay: &[u8], needle: &[u8]) -> Option<usize> {
    hay.windows(needle.len()).position(|w| w == needle)
}

/// `vocab_var`: VOCAB_ and the field, a-z upper-cased, hyphens folded.
fn var(field: &[u8]) -> Vec<u8> {
    let mut v = b"VOCAB_".to_vec();
    v.extend(field.iter().map(|&c| if c == b'-' { b'_' } else { c.to_ascii_uppercase() }));
    v
}

/// `vocab_shape_ok`.
fn shape_ok(t: &[u8]) -> bool {
    let chars = String::from_utf8_lossy(t).chars().count();
    chars <= TOKEN_MAX
        && t.first().is_some_and(u8::is_ascii_lowercase)
        && t.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
}

/// `vocab_neutral_ok`: the answer word it found, if any.
fn answer_word(t: &[u8]) -> Option<Vec<u8>> {
    let mut rest = t;
    while !rest.is_empty() {
        let (word, next) = match rest.iter().position(|&c| c == b'-') {
            Some(i) => (&rest[..i], &rest[i + 1..]),
            None => (rest, &rest[rest.len()..]),
        };
        if in_padded(ANSWER_WORDS, word) {
            return Some(word.to_vec());
        }
        rest = next;
    }
    None
}

/// `case " list " in *" w "*`, the list already padded.
fn in_padded(padded: &[u8], w: &[u8]) -> bool {
    let needle = cat(&[b" ", w, b" "]);
    find(padded, &needle).is_some()
}

/// `vocab_count_ok`: 1 to 999, digits only.
fn count_ok(n: &[u8]) -> bool {
    !n.is_empty() && n[0] != b'0' && n.len() <= 3 && n.iter().all(u8::is_ascii_digit)
}

#[derive(Clone)]
struct Rule {
    af: Vec<u8>,
    av: Vec<u8>,
    cf: Vec<u8>,
    op: &'static str,
    cv: Vec<u8>,
}

impl Rule {
    /// The canonical spelling a refusal quotes.
    fn text(&self) -> Vec<u8> {
        cat(&[&self.af, b"=", &self.av, b" => ", &self.cf, self.op.as_bytes(), &self.cv])
    }
}

/// `vocab_rule_parts`.
fn rule_parts(r: &[u8]) -> Option<Rule> {
    let at = find(r, b"=>")?;
    let lhs = trim(&r[..at]);
    let rhs = trim(&r[at + 2..]);
    let eq = lhs.iter().position(|&c| c == b'=')?;
    let af = trim(&lhs[..eq]);
    let av = trim(&lhs[eq + 1..]);
    let (op, cf, cv) = if let Some(i) = find(&rhs, b"!=") {
        ("!=", trim(&rhs[..i]), trim(&rhs[i + 2..]))
    } else {
        let i = rhs.iter().position(|&c| c == b'=')?;
        ("=", trim(&rhs[..i]), trim(&rhs[i + 1..]))
    };
    if af.is_empty() || av.is_empty() || cf.is_empty() || cv.is_empty() {
        return None;
    }
    Some(Rule { af, av, cf, op, cv })
}

/// `vocab_conflicts`: the ways a group of rules cannot hold together. `ntok`
/// holds each closed field's token count, in `vocab_token_lines`' order.
fn conflicts(ntok: &[(Vec<u8>, usize)], rules: &[Rule], by_antecedent: bool) -> Vec<Vec<u8>> {
    type Key = (Vec<u8>, Vec<u8>);
    type NeKey = (Vec<u8>, Vec<u8>, Vec<u8>);
    let mut out = Vec::new();
    let mut eq: HashMap<Key, (Vec<u8>, Vec<u8>)> = HashMap::new();
    let mut ne: HashMap<NeKey, Vec<u8>> = HashMap::new();
    let mut nen: Vec<(Key, usize, Vec<u8>)> = Vec::new();
    let both = |a: &[u8], b: &[u8]| cat(&[b"policy contradiction: ", &quoted(a), b" and ", &quoted(b), b" cannot both hold"]);
    for rule in rules {
        let g = if by_antecedent { cat(&[&rule.af, b"=", &rule.av]) } else { Vec::new() };
        let r = rule.text();
        let gk = (g.clone(), rule.cf.clone());
        let nk = (g.clone(), rule.cf.clone(), rule.cv.clone());
        if rule.op == "=" {
            match eq.get(&gk) {
                Some((first, v)) => {
                    if *v != rule.cv {
                        out.push(both(first, &r));
                    }
                }
                None => {
                    eq.insert(gk.clone(), (r.clone(), rule.cv.clone()));
                }
            }
            if let Some(first) = ne.get(&nk) {
                out.push(both(first, &r));
            }
        } else {
            if let std::collections::hash_map::Entry::Vacant(slot) = ne.entry(nk) {
                slot.insert(r.clone());
                match nen.iter_mut().find(|(k, _, _)| *k == gk) {
                    Some(slot) => {
                        slot.1 += 1;
                        slot.2.extend_from_slice(b"; ");
                        slot.2.extend_from_slice(&r);
                    }
                    None => nen.push((gk.clone(), 1, r.clone())),
                }
            }
            if let Some((first, v)) = eq.get(&gk) {
                if *v == rule.cv {
                    out.push(both(first, &r));
                }
            }
        }
    }
    for ((_, f), n, list) in &nen {
        if let Some((_, count)) = ntok.iter().rev().find(|(name, _)| name == f) {
            if n >= count {
                out.push(cat(&[b"policy contradiction: the rules on ", f, b" exclude every one of its tokens: ", list]));
            }
        }
    }
    out
}

/// One run of the checker.
struct Checker {
    here: Vec<u8>,
    policy: HashMap<Vec<u8>, Vec<u8>>,
    bad: bool,
    writer: &'static str,
    keyed: Vec<(Vec<u8>, Vec<u8>, Vec<u8>)>,
    seen: HashMap<Vec<u8>, Vec<u8>>,
    req_loaded: bool,
}

impl Checker {
    /// `vocab_refuse`: one stderr line; the first flips the exit.
    fn refuse(&mut self, why: &[u8]) {
        self.bad = true;
        say_err(&[b"x vocab: ", why]);
    }

    fn get(&self, name: &[u8]) -> Vec<u8> {
        self.policy.get(name).cloned().unwrap_or_default()
    }

    fn tokens(&self, f: &[u8]) -> Vec<u8> {
        self.get(&var(f))
    }

    /// `vocab_sub`: VOCAB_<FIELD>_<PART>.
    fn sub(&self, f: &[u8], part: &str) -> Vec<u8> {
        self.get(&cat(&[&var(f), b"_", part.as_bytes()]))
    }

    fn list(&self, name: &str) -> Vec<u8> {
        self.get(name.as_bytes())
    }

    fn is(&self, kind: &str, f: &[u8]) -> bool {
        in_list(&self.list(kind), f)
    }

    fn is_field(&self, f: &[u8]) -> bool {
        self.is("VOCAB_FIELDS", f)
    }
    fn is_open(&self, f: &[u8]) -> bool {
        self.is("VOCAB_OPEN", f)
    }
    fn is_query(&self, f: &[u8]) -> bool {
        self.is("VOCAB_QUERY", f)
    }
    fn is_qualified(&self, f: &[u8]) -> bool {
        self.is("VOCAB_QUALIFIED", f)
    }
    fn is_keyed(&self, f: &[u8]) -> bool {
        self.is("VOCAB_KEYED", f)
    }
    fn is_pin(&self, f: &[u8]) -> bool {
        self.is("VOCAB_PIN", f)
    }
    fn is_named(&self, f: &[u8]) -> bool {
        self.is("VOCAB_NAMED", f)
    }
    fn is_runid(&self, f: &[u8]) -> bool {
        self.is("VOCAB_RUNID", f)
    }

    fn has_token(&self, f: &[u8], v: &[u8]) -> bool {
        in_list(&self.tokens(f), v)
    }

    /// `vocab_each_rule`: every non-blank line of VOCAB_RULES, trimmed.
    fn rule_lines(&self) -> Vec<Vec<u8>> {
        self.list("VOCAB_RULES").split(|&c| c == b'\n').map(trim).filter(|l| !l.is_empty()).collect()
    }

    /// `vocab_token_lines`: each closed field's token count.
    fn token_counts(&self) -> Vec<(Vec<u8>, usize)> {
        let fields = self.list("VOCAB_FIELDS");
        let mut out = Vec::new();
        for f in words(&fields) {
            if self.is_open(f) || self.is_query(f) || self.is_qualified(f) || self.is_keyed(f) {
                continue;
            }
            out.push((f.to_vec(), words(&self.tokens(f)).len()));
        }
        out
    }

    /// `vocab_report_conflicts`.
    fn report_conflicts(&mut self, rules: &[Rule], by_antecedent: bool) {
        if rules.is_empty() {
            return;
        }
        let found = conflicts(&self.token_counts(), rules, by_antecedent);
        if found.is_empty() {
            return;
        }
        for line in found {
            say_err(&[b"x vocab: ", &line]);
        }
        self.bad = true;
    }

    // --- the policy, validated at load ------------------------------------

    /// `vocab_rule_side_ok`.
    fn rule_side_ok(&mut self, text: &[u8], f: &[u8], v: &[u8]) -> bool {
        let pre = cat(&[b"policy: rule ", &quoted(text), b" names "]);
        if !self.is_field(f) {
            self.refuse(&cat(&[&pre, &quoted(f), b", which is not a declared field"]));
            return false;
        }
        if self.is_query(f) {
            self.refuse(&cat(&[&pre, &quoted(f), b", a query field \xe2\x80\x94 a rule reads tokens, and a query has none"]));
            return false;
        }
        if self.is_qualified(f) || self.is_keyed(f) || self.is_named(f) || self.is_runid(f) {
            self.refuse(&cat(&[
                &pre,
                &quoted(f),
                b", a qualified, keyed, named or run-id field \xe2\x80\x94 a rule reads one token, and its value holds more",
            ]));
            return false;
        }
        if self.is_open(f) {
            if !shape_ok(v) {
                self.refuse(&cat(&[&pre, &quoted(v), b", which is not a well-formed token"]));
                return false;
            }
        } else if !self.has_token(f, v) {
            self.refuse(&cat(&[&pre, &quoted(v), b", which ", f, b" does not declare"]));
            return false;
        }
        true
    }

    fn validate_policy(&mut self) {
        let fields = self.list("VOCAB_FIELDS");
        if fields.is_empty() {
            self.refuse(b"policy: VOCAB_FIELDS declares no field");
        }
        let qualified = self.list("VOCAB_QUALIFIED");
        'field: for f in words(&fields) {
            if !shape_ok(f) {
                self.refuse(&cat(&[
                    b"policy: field name ",
                    &quoted(f),
                    b" is not a well-formed token \xe2\x80\x94 a field is a ",
                    TOKEN_SHAPE.as_bytes(),
                    b" of at most 64 bytes",
                ]));
                continue;
            }
            const RESERVED: &[&[u8]] =
                &[b"fields", b"open", b"rules", b"token-shape", b"config", b"qualified", b"keyed", b"pin", b"named", b"runid", b"bound", b"bounds"];
            if RESERVED.contains(&f) {
                self.refuse(&cat(&[b"policy: field name ", &quoted(f), b" is reserved \xe2\x80\x94 ", &var(f), b" is the checker's own variable"]));
                continue;
            }
            for q in words(&qualified) {
                for part in [&b"-qualified"[..], b"-reasons", b"-reserved"] {
                    if f == cat(&[q, part]).as_slice() {
                        self.refuse(&cat(&[
                            b"policy: field name ",
                            &quoted(f),
                            b" is reserved \xe2\x80\x94 ",
                            &var(f),
                            b" is qualified field ",
                            &quoted(q),
                            b"'s own list",
                        ]));
                        continue 'field;
                    }
                }
            }
            let kinds = [self.is_open(f), self.is_query(f), self.is_qualified(f), self.is_keyed(f), self.is_named(f), self.is_runid(f)];
            if kinds.iter().filter(|&&k| k).count() > 1 {
                self.refuse(&cat(&[
                    b"policy: field ",
                    &quoted(f),
                    b" is declared more than one of open, query, qualified, keyed, named and run-id \xe2\x80\x94 one kind per field",
                ]));
            }
            let tokens = self.tokens(f);
            if self.is_query(f) {
                if !tokens.is_empty() {
                    self.refuse(&cat(&[
                        b"policy: field ",
                        &quoted(f),
                        b" is a query and declares tokens (",
                        &var(f),
                        b") \xe2\x80\x94 a query is held to its grammar, never to tokens",
                    ]));
                }
                continue;
            }
            if self.is_runid(f) {
                if !tokens.is_empty() {
                    self.refuse(&cat(&[
                        b"policy: field ",
                        &quoted(f),
                        b" is a run-id field and declares tokens (",
                        &var(f),
                        b") \xe2\x80\x94 run ids are held to the trace's shape, never to tokens",
                    ]));
                }
                continue;
            }
            if self.is_pin(f) {
                if !self.is_keyed(f) {
                    self.refuse(&cat(&[b"policy: VOCAB_PIN names ", &quoted(f), b", which is not a keyed field \xe2\x80\x94 a pin is a keyed field's value"]));
                }
                if !tokens.is_empty() {
                    self.refuse(&cat(&[
                        b"policy: field ",
                        &quoted(f),
                        b" is a pin and declares tokens (",
                        &var(f),
                        b") \xe2\x80\x94 a pin is held to its grammar, never to tokens",
                    ]));
                }
                continue;
            }
            if tokens.is_empty() && !self.is_open(f) {
                self.refuse(&cat(&[b"policy: field ", &quoted(f), b" declares no tokens (", &var(f), b" is empty)"]));
                continue;
            }
            for t in words(&tokens) {
                self.token_ok(f, "token", t);
            }
            if self.is_qualified(f) {
                self.validate_qualified(f);
            }
        }
        for list in ["QUERY", "QUALIFIED", "KEYED", "PIN", "NAMED", "RUNID"] {
            let name = format!("VOCAB_{list}");
            for q in words(&self.list(&name)) {
                if !self.is_field(q) {
                    self.refuse(&cat(&[b"policy: ", name.as_bytes(), b" names ", &quoted(q), b", which is not a declared field"]));
                }
            }
        }
        self.validate_bounds();
        let mut rules = Vec::new();
        for line in self.rule_lines() {
            let Some(rule) = rule_parts(&line) else {
                self.refuse(&cat(&[
                    b"policy: rule ",
                    &quoted(&line),
                    b" is malformed \xe2\x80\x94 expected '<field>=<value> => <field>=<value>' or '\xe2\x80\xa6 => <field>!=<value>'",
                ]));
                continue;
            };
            let text = rule.text();
            if !self.rule_side_ok(&text, &rule.af, &rule.av) || !self.rule_side_ok(&text, &rule.cf, &rule.cv) {
                continue;
            }
            rules.push(rule);
        }
        self.report_conflicts(&rules, true);
    }

    /// A token or a reason of the policy: the shape, then the neutral-name rule.
    fn token_ok(&mut self, f: &[u8], what: &str, t: &[u8]) {
        let pre = cat(&[b"policy: ", f, b" ", what.as_bytes(), b" ", &quoted(t)]);
        if !shape_ok(t) {
            self.refuse(&cat(&[&pre, b" is not a well-formed token \xe2\x80\x94 a token is a ", TOKEN_SHAPE.as_bytes(), b" of at most 64 bytes"]));
            return;
        }
        if let Some(w) = answer_word(t) {
            self.refuse(&cat(&[&pre, b" carries its answer in its spelling (", &quoted(&w), b") \xe2\x80\x94 tokens are neutral names"]));
        }
    }

    /// `vocab_validate_qualified`.
    fn validate_qualified(&mut self, f: &[u8]) {
        let levels = self.tokens(f);
        let reasons = self.sub(f, "REASONS");
        let quals = self.sub(f, "QUALIFIED");
        if quals.is_empty() {
            self.refuse(&cat(&[b"policy: qualified field ", &quoted(f), b" names no level that takes a reason (", &var(f), b"_QUALIFIED is empty)"]));
        }
        if reasons.is_empty() {
            self.refuse(&cat(&[b"policy: qualified field ", &quoted(f), b" declares no reasons (", &var(f), b"_REASONS is empty)"]));
        }
        for l in words(&quals) {
            if !in_list(&levels, l) {
                self.refuse(&cat(&[b"policy: ", f, b" qualifies ", &quoted(l), b", which is not one of its levels (", &levels, b")"]));
            }
        }
        for r in words(&reasons) {
            self.token_ok(f, "reason", r);
        }
        for r in words(&self.sub(f, "RESERVED")) {
            if !in_list(&reasons, r) {
                self.refuse(&cat(&[b"policy: ", f, b" reserves ", &quoted(r), b", which is not one of its reasons (", &reasons, b")"]));
            }
        }
    }

    /// `vocab_validate_bounds`.
    fn validate_bounds(&mut self) {
        let bound = self.list("VOCAB_BOUND");
        if !bound.is_empty() && !count_ok(&bound) {
            self.refuse(&cat(&[b"policy: VOCAB_BOUND ", &quoted(&bound), b" is not a count of lines \xe2\x80\x94 1 to 999"]));
        }
        for e in words(&self.list("VOCAB_BOUNDS")) {
            let Some(i) = e.iter().position(|&c| c == b'=') else {
                self.refuse(&cat(&[b"policy: VOCAB_BOUNDS entry ", &quoted(e), b" is not <field>=<count>"]));
                continue;
            };
            let (f, n) = (&e[..i], &e[i + 1..]);
            if !self.is_field(f) {
                self.refuse(&cat(&[b"policy: VOCAB_BOUNDS names ", &quoted(f), b", which is not a declared field"]));
                continue;
            }
            if !count_ok(n) {
                self.refuse(&cat(&[b"policy: VOCAB_BOUNDS gives ", f, b" ", &quoted(n), b", which is not a count of lines \xe2\x80\x94 1 to 999"]));
            }
        }
    }

    // --- checking values ----------------------------------------------------

    /// `vocab_query_ok`.
    fn query_ok(&mut self, f: &[u8], v: &[u8]) -> bool {
        let terms = words(v);
        if terms.len() > QUERY_TERMS {
            self.refuse(&cat(&[f, format!(": more than {QUERY_TERMS} terms \u{2014} a filter is bounded").as_bytes()]));
            return false;
        }
        let mut keys: Vec<&[u8]> = Vec::new();
        let mut kind = false;
        for t in terms {
            let Some(i) = t.iter().position(|&c| c == b'=') else {
                self.refuse(&cat(&[f, b": ", &quoted(t), b" is not a <key>=<value> term"]));
                return false;
            };
            let (k, val) = (&t[..i], &t[i + 1..]);
            let bare = k.strip_prefix(b"data.").unwrap_or(k);
            let key_ok = bare.first().is_some_and(u8::is_ascii_lowercase)
                && bare.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'_');
            if !key_ok {
                self.refuse(&cat(&[f, b": ", &quoted(k), b" is not a field name or data.<key> \xe2\x80\x94 a key is [a-z][a-z0-9_]*"]));
                return false;
            }
            let val_ok = val.first().is_some_and(|c| c.is_ascii_lowercase() || c.is_ascii_digit())
                && val.iter().all(|&c| c.is_ascii_lowercase() || c.is_ascii_digit() || b"._-".contains(&c));
            if !val_ok {
                self.refuse(&cat(&[f, b": the value of ", &quoted(k), b" is not [a-z0-9][a-z0-9._-]*"]));
                return false;
            }
            if val.len() > 64 {
                self.refuse(&cat(&[f, b": the value of ", &quoted(k), b" is longer than 64 characters"]));
                return false;
            }
            if keys.contains(&k) {
                self.refuse(&cat(&[f, b": the key ", &quoted(k), b" appears twice \xe2\x80\x94 one value per key"]));
                return false;
            }
            keys.push(k);
            kind |= k == b"kind";
        }
        if !kind {
            self.refuse(&cat(&[f, b": the filter names no kind= term \xe2\x80\x94 a filter is over one kind"]));
            return false;
        }
        true
    }

    /// `vocab_pin_ok`.
    fn pin_ok(&mut self, f: &[u8], pin: &[u8]) {
        let pre = cat(&[f, b": the test pin"]);
        if pin.iter().any(|&c| !(b' '..=b'~').contains(&c)) {
            self.refuse(&cat(&[&pre, b" holds a byte outside printable ASCII"]));
            return;
        }
        if pin.len() > PIN_MAX {
            self.refuse(&cat(&[&pre, format!(" is longer than {PIN_MAX} bytes").as_bytes()]));
            return;
        }
        if pin.contains(&b'|') {
            self.refuse(&cat(&[&pre, b" holds a |"]));
            return;
        }
        let Some(i) = find(pin, b"::") else {
            self.refuse(&cat(&[&pre, b" is not <path>::<test-name>"]));
            return;
        };
        let (path, name) = (&pin[..i], &pin[i + 2..]);
        let why: Option<&[u8]> = if path.is_empty() {
            Some(b"'s path is empty")
        } else if path.contains(&b' ') {
            Some(b"'s path holds a space")
        } else if path.starts_with(b"/") {
            Some(b"'s path starts with / \xe2\x80\x94 a path is relative to the repository")
        } else if path == b".." || path.starts_with(b"../") || path.ends_with(b"/..") || find(path, b"/../").is_some() {
            Some(b"'s path holds a .. segment")
        } else if name.is_empty() {
            Some(b"'s test name is empty")
        } else {
            None
        };
        if let Some(w) = why {
            self.refuse(&cat(&[&pre, w]));
        }
    }

    /// `vocab_req_id_ok`: Some(true|false), or None when the requirement
    /// library is missing beside the checker.
    fn req_id_ok(&mut self, id: &[u8]) -> Option<bool> {
        if !self.req_loaded {
            let lib = req::join(&self.here, "requirement.lib.sh");
            if !req::can(&lib, req::R_OK) || !library_has_ere(&lib) {
                return None;
            }
            self.req_loaded = true;
        }
        Some(!id.contains(&b'\n') && req::is_bounded_id(id))
    }

    fn id_refused(&mut self, f: &[u8], ok: Option<bool>) -> bool {
        match ok {
            Some(true) => false,
            None => {
                let lib = req::join(&self.here, "requirement.lib.sh");
                self.refuse(&cat(&[f, b": the requirement grammar ", &lib, b" is missing beside the checker \xe2\x80\x94 no id can be read"]));
                true
            }
            Some(false) => {
                self.refuse(&cat(&[
                    f,
                    b": the id is not a requirement id \xe2\x80\x94 R<n> or <area>/R<n>, the area at most 32 characters, n at most 6 digits",
                ]));
                true
            }
        }
    }

    /// `vocab_check_named`: the value with single blanks, when legal.
    fn check_named(&mut self, f: &[u8], v: &[u8]) -> Option<Vec<u8>> {
        let tokens = self.tokens(f);
        let w = words(v);
        if w.is_empty() {
            self.refuse(&cat(&[f, b": the value is empty; expected one of ", &tokens, b", then one name"]));
            return None;
        }
        if !in_list(&tokens, w[0]) {
            self.refuse(&cat(&[f, b": ", &quoted(w[0]), b" is not one of ", &tokens]));
            return None;
        }
        if w.len() != 2 {
            self.refuse(&cat(&[f, b": ", &quoted(w[0]), b" takes exactly one name, a ", TOKEN_SHAPE.as_bytes(), b" of at most 64 bytes"]));
            return None;
        }
        if !shape_ok(w[1]) {
            self.refuse(&cat(&[f, b": ", &quoted(w[1]), b" is not a well-formed name \xe2\x80\x94 a name is a ", TOKEN_SHAPE.as_bytes(), b" of at most 64 bytes"]));
            return None;
        }
        Some(cat(&[w[0], b" ", w[1]]))
    }

    /// `vocab_check_runids`.
    fn check_runids(&mut self, f: &[u8], v: &[u8]) -> Option<Vec<u8>> {
        let ids = words(v);
        if ids.is_empty() {
            self.refuse(&cat(&[f, b": the value is empty; expected one or more run ids"]));
            return None;
        }
        if ids.len() > RUNID_MAX {
            self.refuse(&cat(&[f, format!(": more than {RUNID_MAX} run ids \u{2014} the list is bounded").as_bytes()]));
            return None;
        }
        let trace = req::join(&self.here, "trace.sh");
        if !req::can(&trace, req::R_OK) {
            self.refuse(&cat(&[f, b": the trace ", &trace, b" is missing beside the checker \xe2\x80\x94 no run id can be read"]));
            return None;
        }
        for id in &ids {
            let ok = Command::new("sh")
                .arg(OsStr::from_bytes(&trace))
                .args(["id", "--check"])
                .arg(OsStr::from_bytes(id))
                .env_remove("AGENTIC_SDLC_SCRIPT")
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .is_ok_and(|s| s.success());
            if !ok {
                self.refuse(&cat(&[
                    f,
                    b": ",
                    &quoted(id),
                    b" is not a run id \xe2\x80\x94 the shape trace.sh mints, <UTC second>Z-<pid>-<8 hex digits>",
                ]));
                return None;
            }
        }
        Some(ids.join(&b' '))
    }

    /// `vocab_check_value`: a closed, open or query field's one value.
    fn check_value(&mut self, f: &[u8], v: &[u8]) -> bool {
        if v.is_empty() {
            let t = self.tokens(f);
            self.refuse(&cat(&[f, b": the value is empty; expected one of ", &t]));
            return false;
        }
        if self.is_query(f) {
            return self.query_ok(f, v);
        }
        if self.is_open(f) {
            if !shape_ok(v) {
                self.refuse(&cat(&[f, b": ", &quoted(v), b" is not a well-formed token \xe2\x80\x94 a token is a ", TOKEN_SHAPE.as_bytes(), b" of at most 64 bytes"]));
                return false;
            }
            return true;
        }
        if !self.has_token(f, v) {
            let t = self.tokens(f);
            self.refuse(&cat(&[f, b": ", &quoted(v), b" is not one of ", &t]));
            return false;
        }
        true
    }

    /// `vocab_check_qualified`.
    fn check_qualified(&mut self, f: &[u8], v: &[u8]) -> Option<Vec<u8>> {
        let levels = self.tokens(f);
        let reasons = self.sub(f, "REASONS");
        let w = words(v);
        if w.is_empty() {
            self.refuse(&cat(&[f, b": the value is empty; expected one of ", &levels]));
            return None;
        }
        if !in_list(&levels, w[0]) {
            self.refuse(&cat(&[f, b": ", &quoted(w[0]), b" is not one of ", &levels]));
            return None;
        }
        if !in_list(&self.sub(f, "QUALIFIED"), w[0]) {
            if w.len() != 1 {
                self.refuse(&cat(&[f, b": ", &quoted(w[0]), b" takes no reason \xe2\x80\x94 the level stands alone"]));
                return None;
            }
            return Some(w[0].to_vec());
        }
        if w.len() != 2 {
            self.refuse(&cat(&[f, b": ", &quoted(w[0]), b" takes exactly one reason, one of ", &reasons]));
            return None;
        }
        if !in_list(&reasons, w[1]) {
            self.refuse(&cat(&[f, b": ", &quoted(w[1]), b" is not one of ", &reasons]));
            return None;
        }
        if in_list(&self.sub(f, "RESERVED"), w[1]) && self.writer != "risk-rule" {
            let writer = self.writer;
            self.refuse(&cat(&[
                f,
                b": the reason ",
                &quoted(w[1]),
                b" is reserved for the risk rule \xe2\x80\x94 this caller writes as the ",
                writer.as_bytes(),
            ]));
            return None;
        }
        Some(cat(&[w[0], b" ", w[1]]))
    }

    /// `vocab_check_keyed`: one token per requirement id across the lines.
    fn check_keyed(&mut self, f: &[u8], v: &[u8]) {
        if self.is_pin(f) {
            self.check_pinned(f, v);
            return;
        }
        let tokens = self.tokens(f);
        let w = words(v);
        if w.len() != 2 {
            self.refuse(&cat(&[f, b": expected '<requirement id> <tier>', the tier one of ", &tokens]));
            return;
        }
        let ok = self.req_id_ok(w[0]);
        if self.id_refused(f, ok) {
            return;
        }
        if !in_list(&tokens, w[1]) {
            self.refuse(&cat(&[f, b": ", &quoted(w[1]), b" is not one of ", &tokens]));
            return;
        }
        let prev = self.keyed.iter().find(|(kf, k, _)| kf == f && k == w[0]).map(|(_, _, t)| t.clone());
        match prev {
            Some(p) if p == w[1] => {}
            Some(p) => self.refuse(&cat(&[
                f,
                b": ",
                &quoted(w[0]),
                b" is given two tiers, ",
                &quoted(w[1]),
                b" after ",
                &quoted(&p),
                b" \xe2\x80\x94 one per requirement id",
            ])),
            None => self.keyed.push((f.to_vec(), w[0].to_vec(), w[1].to_vec())),
        }
    }

    /// `vocab_check_pinned`: a requirement id, one space, a test pin.
    fn check_pinned(&mut self, f: &[u8], v: &[u8]) {
        let Some(sp) = v.iter().position(|&c| c == b' ') else {
            self.refuse(&cat(&[f, b": expected '<requirement id> <path>::<test-name>'"]));
            return;
        };
        let ok = self.req_id_ok(&v[..sp]);
        if self.id_refused(f, ok) {
            return;
        }
        self.pin_ok(f, &v[sp + 1..]);
    }

    /// `vocab_check_line`: a decision line, or not one.
    fn check_line(&mut self, line: &[u8]) {
        let Some(colon) = line.iter().position(|&c| c == b':') else { return };
        let key = field_key(&line[..colon]);
        if !self.is_field(&key) {
            return;
        }
        let value = trim(&line[colon + 1..]);
        if self.is_keyed(&key) {
            self.check_keyed(&key, &value);
            return;
        }
        let value = if self.is_qualified(&key) {
            self.check_qualified(&key, &value)
        } else if self.is_named(&key) {
            self.check_named(&key, &value)
        } else if self.is_runid(&key) {
            self.check_runids(&key, &value)
        } else if self.check_value(&key, &value) {
            Some(value)
        } else {
            None
        };
        let Some(value) = value else { return };
        if let Some(prev) = self.seen.get(&key).filter(|p| !p.is_empty()) {
            if *prev != value {
                let prev = prev.clone();
                self.refuse(&cat(&[
                    &key,
                    b": ",
                    &quoted(&value),
                    b" repeats the field, which already read ",
                    &quoted(&prev),
                    b" \xe2\x80\x94 one value per field",
                ]));
                return;
            }
        }
        self.seen.insert(key, value);
    }

    /// `vocab_check`.
    fn check(&mut self, mut args: &[Vec<u8>]) -> Result<u8, Exit> {
        if args.first().map(Vec::as_slice) == Some(b"--writer") {
            match args.get(1).map(Vec::as_slice) {
                Some(b"planner") => self.writer = "planner",
                Some(b"risk-rule") => self.writer = "risk-rule",
                _ => return Err(usage()),
            }
            args = &args[2..];
        }
        if args.is_empty() {
            let mut input = Vec::new();
            let _ = std::io::stdin().read_to_end(&mut input);
            if input.last() == Some(&b'\n') {
                input.pop();
            }
            if !input.is_empty() {
                for line in input.split(|&c| c == b'\n') {
                    self.check_line(line);
                }
            }
        } else {
            for line in args {
                self.check_line(line);
            }
        }
        let mut fired = Vec::new();
        for line in self.rule_lines() {
            let Some(rule) = rule_parts(&line) else { continue };
            let seen = |f: &[u8]| self.seen.get(f).cloned().unwrap_or_default();
            if seen(&rule.af) != rule.av {
                continue;
            }
            let v = seen(&rule.cf);
            fired.push(rule.clone());
            if v.is_empty() {
                continue;
            }
            let holds = if rule.op == "=" { v == rule.cv } else { v != rule.cv };
            if !holds {
                self.refuse(&cat(&[&rule.cf, b": ", &quoted(&v), b" is refused by the rule ", &rule.text()]));
            }
        }
        self.report_conflicts(&fired, false);
        Ok(if self.bad { 2 } else { 0 })
    }

    /// `vocab_fields`.
    fn fields(&self) -> Vec<u8> {
        let mut out = Vec::new();
        let fields = self.list("VOCAB_FIELDS");
        for f in words(&fields) {
            let t = self.tokens(f);
            let line = if self.is_query(f) {
                cat(&[f, b" (query):"])
            } else if self.is_open(f) {
                cat(&[f, b" (open): ", &t])
            } else if self.is_qualified(f) {
                let mut l = cat(&[f, b" (qualified): ", &t, b"; reasons for ", &self.sub(f, "QUALIFIED"), b": ", &self.sub(f, "REASONS")]);
                let reserved = self.sub(f, "RESERVED");
                if !reserved.is_empty() {
                    l.extend_from_slice(b"; reserved: ");
                    l.extend_from_slice(&reserved);
                }
                l
            } else if self.is_named(f) {
                cat(&[f, b" (named): ", &t])
            } else if self.is_runid(f) {
                cat(&[f, b" (run ids):"])
            } else if self.is_pin(f) {
                cat(&[f, b" (keyed pin):"])
            } else if self.is_keyed(f) {
                cat(&[f, b" (keyed): ", &t])
            } else {
                cat(&[f, b": ", &t])
            };
            out.extend_from_slice(&line);
            out.push(b'\n');
        }
        let bound = self.list("VOCAB_BOUND");
        if !bound.is_empty() {
            out.extend_from_slice(&cat(&[b"bound: ", &bound, b"\n"]));
        }
        for b in words(&self.list("VOCAB_BOUNDS")) {
            let (f, n) = match b.iter().position(|&c| c == b'=') {
                Some(i) => (&b[..i], &b[i + 1..]),
                None => (b, b),
            };
            out.extend_from_slice(&cat(&[b"bound ", f, b": ", n, b"\n"]));
        }
        for line in self.rule_lines() {
            if let Some(rule) = rule_parts(&line) {
                out.extend_from_slice(&cat(&[b"rule: ", &rule.text(), b"\n"]));
            }
        }
        out
    }
}

thread_local! {
    /// The stderr of an in-process check (`refusal`), in place of the stream.
    static CAPTURE: std::cell::RefCell<Option<Vec<u8>>> = const { std::cell::RefCell::new(None) };
}

fn capturing() -> bool {
    CAPTURE.with(|c| c.borrow().is_some())
}

/// Every stderr line goes through here: to the stream, or to the capture.
fn to_stderr(bytes: &[u8]) {
    CAPTURE.with(|c| match c.borrow_mut().as_mut() {
        Some(buf) => buf.extend_from_slice(bytes),
        None => {
            let _ = std::io::stderr().write_all(bytes);
        }
    });
}

/// The checker beside the trace, asked in process when its file is the
/// forward — the trace writer is the program, so a second program would be a
/// second call — or run by sh when it is an sh body. None when it accepts
/// `line`, else its stderr, trailing newlines dropped.
pub fn refusal(vocab: &std::path::Path, line: &str) -> Option<String> {
    let forward = std::fs::read(vocab).is_ok_and(|t| find(&t, b"exec agentic-sdlc vocab").is_some());
    let (ok, err) = if forward {
        let dir = req::dirname(vocab.as_os_str().as_bytes());
        let here = physical(&dir).unwrap_or(dir);
        CAPTURE.with(|c| *c.borrow_mut() = Some(Vec::new()));
        let code = match run_in(&here, &[line.as_bytes().to_vec()]) {
            Ok(code) | Err(Exit(code)) => code,
        };
        let err = CAPTURE.with(|c| c.borrow_mut().take()).unwrap_or_default();
        (code == 0, err)
    } else {
        let out = Command::new("sh").arg(vocab).arg(line).stdout(Stdio::null()).stderr(Stdio::piped()).output().ok()?;
        (out.status.success(), out.stderr)
    };
    if ok {
        return None;
    }
    Some(String::from_utf8_lossy(&chomp(err)).into_owned())
}

fn usage() -> Exit {
    to_stderr(USAGE.as_bytes());
    Exit(2)
}

/// Sourcing the requirement library defines a non-empty REQ_BOUNDED_ID_ERE.
fn library_has_ere(lib: &[u8]) -> bool {
    Command::new("sh")
        .arg("-c")
        .arg(". \"$1\" >/dev/null 2>&1; [ -n \"${REQ_BOUNDED_ID_ERE:-}\" ]")
        .arg("sh")
        .arg(OsStr::from_bytes(lib))
        .env_remove("AGENTIC_SDLC_SCRIPT")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

fn env_nonempty(name: &str) -> Option<Vec<u8>> {
    std::env::var_os(name).map(OsString::into_vec).filter(|v| !v.is_empty())
}

fn is_file(p: &[u8]) -> bool {
    std::fs::metadata(req::path(p)).is_ok_and(|m| m.is_file())
}

/// `pwd -P` of a directory, when it can be entered.
fn physical(p: &[u8]) -> Option<Vec<u8>> {
    std::fs::canonicalize(req::path(p)).ok().map(|p| p.into_os_string().into_vec())
}

/// `git rev-parse --show-toplevel`, from `dir` with the git environment
/// scrubbed, or from the cwd with it kept.
fn toplevel(dir: Option<&[u8]>) -> Option<Vec<u8>> {
    let mut cmd = Command::new("git");
    if let Some(d) = dir {
        cmd.arg("-C").arg(OsStr::from_bytes(d)).env_remove("GIT_DIR").env_remove("GIT_WORK_TREE");
    }
    let out = cmd.args(["rev-parse", "--show-toplevel"]).stdin(Stdio::null()).stderr(Stdio::null()).output().ok()?;
    if !out.status.success() {
        return None;
    }
    Some(chomp(out.stdout))
}

/// What a policy file assigns, read through the policy-file parser; a line
/// it refuses ends the run with exit 78 (ruling 8).
fn read_policy(file: &[u8]) -> Result<HashMap<Vec<u8>, Vec<u8>>, Exit> {
    let text = std::fs::read(req::path(file)).unwrap_or_default();
    match policy::parse(&text) {
        Ok(values) => Ok(values.into_pairs().into_iter().map(|(n, v)| (n.into_bytes(), v)).collect()),
        Err(line) => {
            let mut e = cat(&[b"x ", file]);
            e.extend_from_slice(format!(":{line}: not a comment, a blank or an assignment \u{2014} a policy file is read, never run\n").as_bytes());
            to_stderr(&e);
            Err(Exit(78))
        }
    }
}

fn defaults() -> HashMap<Vec<u8>, Vec<u8>> {
    DEFAULTS.iter().map(|(n, v)| (n.as_bytes().to_vec(), v.as_bytes().to_vec())).collect()
}

/// `vocab_fail_closed`: the reader's line on stdout, the refusal, exit 3.
fn fail_closed(line: &[u8], base: &[u8]) -> Exit {
    if !line.is_empty() && !capturing() {
        let _ = std::io::stdout().write_all(&cat(&[line, b"\n"]));
        let _ = std::io::stdout().flush();
    }
    to_stderr(&cat(&[
        b"x vocab: the vocabulary policy at POLICY_BASE=",
        base,
        b" cannot be read \xe2\x80\x94 failing closed.\n",
    ]));
    Exit(3)
}

/// What `policy_at_base` (scripts/guards.lib.sh) answers.
enum AtBase {
    Copy(Vec<u8>),
    /// An override outside the judging set: read as given.
    Outside,
    /// Fails closed, with the reader's `fail-closed` line when it gave one.
    Closed(Vec<u8>),
}

fn say_err(parts: &[&[u8]]) {
    let mut e = parts.concat();
    e.push(b'\n');
    to_stderr(&e);
}

/// `policy_at_base`: the policy reader beside the checker asked for `path`
/// (or the override, when it names a file inside `top`) at the base.
fn policy_at_base(here: &[u8], top: &[u8], over: Option<&[u8]>, base: &[u8]) -> AtBase {
    let path = match over {
        Some(o) => {
            let mut abs = if o.starts_with(b"/") {
                o.to_vec()
            } else {
                let cwd = std::env::current_dir().ok().and_then(|d| std::fs::canonicalize(d).ok()).unwrap_or_default();
                cat(&[cwd.as_os_str().as_bytes(), b"/", o])
            };
            if let Some(dir) = physical(&req::dirname(&abs)) {
                let name = abs.rsplit(|&c| c == b'/').next().unwrap_or(&[]).to_vec();
                abs = cat(&[&dir, b"/", &name]);
            }
            match abs.strip_prefix(cat(&[top, b"/"]).as_slice()) {
                Some(p) => p.to_vec(),
                None => return AtBase::Outside,
            }
        }
        None => b"scripts/vocab.config.sh".to_vec(),
    };
    let reader = req::join(here, "policy.sh");
    if here.is_empty() || !is_file(&reader) {
        say_err(&[b"policy: POLICY_BASE is set but no policy reader sits beside the judge (", &reader, b"); the policy at ", base, b" cannot be read."]);
        return AtBase::Closed(Vec::new());
    }
    let out = Command::new("sh")
        .arg(OsStr::from_bytes(&reader))
        .arg("read")
        .arg(OsStr::from_bytes(&path))
        .arg("--base")
        .arg(OsStr::from_bytes(base))
        .current_dir(req::path(top))
        .env_remove("AGENTIC_SDLC_SCRIPT")
        .stdin(Stdio::null())
        .output();
    let Ok(out) = out else {
        say_err(&[b"policy: the policy reader gave no answer for ", &path, b" at ", base, b" (exit 1)."]);
        return AtBase::Closed(Vec::new());
    };
    let copy = chomp(out.stdout);
    let why = chomp(out.stderr);
    let rc = out.status.code().unwrap_or(1);
    match rc {
        0 => {}
        2 => {
            if find(&why, b"not a judging file").is_some() {
                return AtBase::Outside;
            }
            say_err(&[&why]);
            say_err(&[b"policy: the policy reader could not read ", &path, b" at ", base, b" (exit 2)."]);
            return AtBase::Closed(Vec::new());
        }
        _ => {
            if copy.starts_with(b"fail-closed ") {
                return AtBase::Closed(copy);
            }
            if !why.is_empty() {
                say_err(&[&why]);
            }
            say_err(&[b"policy: the policy reader gave no answer for ", &path, b" at ", base, format!(" (exit {rc}).").as_bytes()]);
            return AtBase::Closed(Vec::new());
        }
    }
    if !is_file(&copy) {
        say_err(&[b"policy: the policy reader named no readable copy of ", &path, b" at ", base, b"."]);
        return AtBase::Closed(Vec::new());
    }
    AtBase::Copy(copy)
}

/// `vocab_load_at_base`: Ok(None) when the caller reads the policy as given.
fn load_at_base(here: &[u8], base: &[u8]) -> Result<Option<Vec<u8>>, Exit> {
    let over = env_nonempty("VOCAB_CONFIG");
    let Some(root) = toplevel(Some(here)).and_then(|r| physical(&r)) else {
        // Outside any repository: a checker extracted from a commit reads the
        // policy beside it, or fails closed.
        if over.is_some() {
            return Ok(None);
        }
        let beside = req::join(here, "vocab.config.sh");
        if !is_file(&beside) {
            return Err(fail_closed(b"", base));
        }
        return Ok(Some(beside));
    };
    let cwd = toplevel(None).and_then(|r| physical(&r)).unwrap_or_default();
    let top = if over.is_some() {
        if cwd.is_empty() {
            return Ok(None);
        }
        cwd
    } else if cwd != root {
        return Ok(None);
    } else {
        root
    };
    if !is_file(&req::join(here, "guards.lib.sh")) {
        say_err(&[b"x vocab: POLICY_BASE is set but guards.lib.sh, the base read, is missing beside this checker."]);
        return Err(fail_closed(b"", base));
    }
    match policy_at_base(here, &top, over.as_deref(), base) {
        AtBase::Copy(c) => Ok(Some(c)),
        AtBase::Outside => Ok(None),
        AtBase::Closed(line) => Err(fail_closed(&line, base)),
    }
}

/// `vocab_load_config`: the policy file found is the whole policy.
fn load(here: &[u8]) -> Result<HashMap<Vec<u8>, Vec<u8>>, Exit> {
    if let Some(base) = env_nonempty("POLICY_BASE") {
        if let Some(file) = load_at_base(here, &base)? {
            return read_policy(&file);
        }
    }
    if let Some(named) = env_nonempty("VOCAB_CONFIG") {
        if !is_file(&named) {
            say_err(&[b"x vocab: VOCAB_CONFIG=", &named, b" does not exist."]);
            return Err(Exit(2));
        }
        return read_policy(&named);
    }
    if let Some(root) = toplevel(Some(here)) {
        let file = cat(&[&root, b"/scripts/vocab.config.sh"]);
        if is_file(&file) {
            return read_policy(&file);
        }
    }
    let beside = req::join(here, "vocab.config.sh");
    if is_file(&beside) {
        return read_policy(&beside);
    }
    Ok(defaults())
}

/// `agentic-sdlc vocab [check] [--writer <w>] [<line> …] | fields`, its exit
/// status.
pub fn run(args: &[OsString]) -> u8 {
    let args: Vec<Vec<u8>> = args.iter().map(|a| a.clone().into_vec()).collect();
    match run_with(&args) {
        Ok(code) | Err(Exit(code)) => code,
    }
}

fn run_with(args: &[Vec<u8>]) -> Result<u8, Exit> {
    let dir = req::script_dir();
    run_in(&physical(&dir).unwrap_or(dir), args)
}

/// The checker run from `here`, the directory its forward sits in.
fn run_in(here: &[u8], args: &[Vec<u8>]) -> Result<u8, Exit> {
    let here = here.to_vec();
    let policy = load(&here)?;
    let mut c = Checker {
        here,
        policy,
        bad: false,
        writer: "planner",
        keyed: Vec::new(),
        seen: HashMap::new(),
        req_loaded: false,
    };
    c.validate_policy();
    if c.bad {
        return Ok(2);
    }
    let first = args.first().map(Vec::as_slice).unwrap_or(b"");
    match first {
        b"" | b"check" => c.check(if args.is_empty() { args } else { &args[1..] }),
        b"fields" => {
            if args.len() != 1 {
                return Err(usage());
            }
            Ok(req::emit(&c.fields(), 0))
        }
        b"--writer" => c.check(args),
        f if f.starts_with(b"-") => Err(usage()),
        f if f.contains(&b':') => c.check(args),
        _ => Err(usage()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rule(s: &str) -> Rule {
        rule_parts(s.as_bytes()).expect("a rule")
    }

    #[test]
    fn a_rule_is_read_to_its_canonical_spelling() {
        assert_eq!(rule("  a = b  =>  c != d ").text(), b"a=b => c!=d");
        assert_eq!(rule("a=b=>c=d").text(), b"a=b => c=d");
        assert!(rule_parts(b"a b => c=d").is_none());
        assert!(rule_parts(b"a=b").is_none());
        assert!(rule_parts(b"a= => c=d").is_none());
    }

    #[test]
    fn membership_is_a_padded_match_and_a_spaced_candidate_never_a_member() {
        assert!(in_list(b"planner implementer", b"planner"));
        assert!(!in_list(b"planner implementer", b"planner implementer"));
        assert!(!in_list(b"planner", b""));
        assert!(!in_list(b"planner\timplementer", b"planner"));
    }

    #[test]
    fn an_answer_word_is_any_hyphen_separated_word_of_the_deny_list() {
        assert_eq!(answer_word(b"safe-to-apply"), Some(b"safe".to_vec()));
        assert_eq!(answer_word(b"best-effort"), Some(b"best".to_vec()));
        assert_eq!(answer_word(b"high"), None);
        assert_eq!(answer_word(b"a--b"), None);
    }

    #[test]
    fn a_key_folds_case_blanks_and_underscores() {
        assert_eq!(field_key(b"  Command shaped "), b"command-shaped");
        assert_eq!(field_key(b"command__ shaped"), b"command-shaped");
        assert_eq!(trim(b" x \r"), b"x");
    }

    #[test]
    fn a_count_is_one_to_three_digits_with_no_leading_zero() {
        assert!(count_ok(b"8") && count_ok(b"999"));
        assert!(!count_ok(b"0") && !count_ok(b"08") && !count_ok(b"1000") && !count_ok(b"many") && !count_ok(b""));
    }

    #[test]
    fn rules_that_cannot_hold_together_are_each_named() {
        let ntok = vec![(b"label".to_vec(), 1)];
        let found = conflicts(&ntok, &[rule("tier=planner => label!=none")], true);
        assert_eq!(found, vec![b"policy contradiction: the rules on label exclude every one of its tokens: tier=planner => label!=none".to_vec()]);
        let found = conflicts(&[], &[rule("a=b => c=d"), rule("a=b => c=e")], false);
        assert_eq!(found, vec![b"policy contradiction: 'a=b => c=d' and 'a=b => c=e' cannot both hold".to_vec()]);
        let found = conflicts(&[], &[rule("a=b => c=d"), rule("x=y => c=e")], true);
        assert!(found.is_empty());
    }
}
