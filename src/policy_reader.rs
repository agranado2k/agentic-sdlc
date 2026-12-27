//! `policy` — the policy reader: a judging file as the base branch has it,
//! never as the pull request left it, failing closed when it cannot say
//! (PRD-18, T-116). The port of `scripts/policy.sh`, whose file is now its
//! forward; the contract — the judging set, `read`, `touched`, `thresholds`,
//! `value` and the one `fail-closed <reason> <path>` line with exit 3 — is
//! written in that file's header and in `docs/specs/policy.md`.
//!
//! It reads git's objects only (`value` with no `--base` aside), through
//! `git` itself. A shell judging file is still evaluated only in a child
//! `sh`, the same script the sh tool ran, so the risk policy's thresholds and
//! extra paths are read exactly as sourcing gives them, and nothing the file
//! sets reaches this process.

use crate::requirement::{cat, chomp, is_blank, os, path};
use std::ffi::{OsStr, OsString};
use std::io::Write;
use std::os::unix::ffi::OsStringExt;
use std::process::{Command, Stdio};

const RISK_POLICY: &str = "scripts/risk.config.sh";
const MANIFEST: &str = ".factory/project.yaml";
const USAGE: &str = "usage: sh scripts/policy.sh read <path> --base <ref> | touched <base> <head> | thresholds --base <ref> | value <name> [--base <ref>]";

/// Why an answer stops short: a fail-closed reason, or a caller error.
enum Stop {
    Closed(&'static str),
    Die(Vec<u8>),
}

fn die(why: impl AsRef<[u8]>) -> u8 {
    let mut line = b"policy: ".to_vec();
    line.extend_from_slice(why.as_ref());
    line.push(b'\n');
    let _ = std::io::stderr().write_all(&line);
    2
}

/// The fail-closed line on stdout, exit 3.
fn closed(reason: &str, p: &[u8]) -> u8 {
    out(&cat(&[b"fail-closed ", reason.as_bytes(), b" ", p, b"\n"]));
    3
}

fn out(bytes: &[u8]) {
    let mut o = std::io::stdout().lock();
    let _ = o.write_all(bytes).and_then(|()| o.flush());
}

fn stop(s: Stop, p: &[u8]) -> u8 {
    match s {
        Stop::Closed(r) => closed(r, p),
        Stop::Die(why) => die(why),
    }
}

fn git() -> Command {
    let mut c = Command::new("git");
    c.env_remove("AGENTIC_SDLC_SCRIPT");
    c
}

/// A git command's stdout with `$(…)`'s trailing newlines dropped, or `None`
/// when it fails; its stderr dropped.
fn git_out(args: &[&OsStr]) -> Option<Vec<u8>> {
    let o = git().args(args).stdin(Stdio::null()).stderr(Stdio::null()).output().ok()?;
    o.status.success().then(|| chomp(o.stdout))
}

fn git_ok(args: &[&OsStr]) -> bool {
    git().args(args).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).status().is_ok_and(|s| s.success())
}

/// A repository-relative path with no empty, `.` or `..` segment, and no
/// leading or trailing `/`.
pub fn plain_path(p: &[u8]) -> bool {
    !p.is_empty() && p.split(|&c| c == b'/').all(|s| !s.is_empty() && s != b"." && s != b"..")
}

/// One entry directly in `dir` (which ends with `/`).
fn directly_under(dir: &[u8], p: &[u8]) -> bool {
    p.strip_prefix(dir).is_some_and(|rest| !rest.is_empty() && !rest.contains(&b'/'))
}

/// A factory ticket file: `ticket.md` directly under a directory directly
/// under `.factory/items/`.
pub fn ticket_file(p: &[u8]) -> bool {
    p.strip_prefix(b".factory/items/")
        .and_then(|r| r.strip_suffix(b"/ticket.md"))
        .is_some_and(|d| !d.is_empty() && !d.contains(&b'/'))
}

/// In the judging set by place and suffix.
pub fn in_fixed(p: &[u8]) -> bool {
    if !plain_path(p) {
        return false;
    }
    let named: [&[u8]; 4] = [
        RISK_POLICY.as_bytes(),
        MANIFEST.as_bytes(),
        b"scripts/docs-conformance/config.mjs",
        b"scripts/docs-conformance/local-vocabulary.mjs",
    ];
    named.contains(&p)
        || (p.ends_with(b".config.sh") && directly_under(b"scripts/", p))
        || directly_under(b".githooks/", p)
        || directly_under(b".github/workflows/", p)
        || ticket_file(p)
}

/// The commit a ref names here: never one spelled empty or like an option.
fn base_commit(r: &[u8]) -> Option<Vec<u8>> {
    if r.is_empty() || r[0] == b'-' {
        return None;
    }
    let spec = cat(&[r, b"^{commit}"]);
    git_out(&[os(b"rev-parse"), os(b"--verify"), os(b"--quiet"), os(&spec)])
}

/// `^---[ \t\r]*$`.
fn is_rule(line: &[u8]) -> bool {
    line.strip_prefix(b"---").is_some_and(|r| r.iter().all(|&c| c == b' ' || c == b'\t' || c == b'\r'))
}

/// A ticket file's front-matter `tests:` approval record: the key and every
/// indented line under it, as raw lines joined, trailing newlines dropped.
pub fn approval_record(blob: &[u8]) -> Vec<u8> {
    let lines = crate::requirement::lines(blob);
    let mut printed: Vec<&[u8]> = Vec::new();
    match lines.first() {
        Some(first) if is_rule(first) => {}
        _ => return Vec::new(),
    }
    let mut on = false;
    for &line in &lines[1..] {
        if is_rule(line) {
            break;
        }
        if matches!(line.first(), Some(&c) if c != b' ' && c != b'\t') {
            let key = line.strip_prefix(b"tests").unwrap_or(b"");
            on = line.starts_with(b"tests") && key.iter().skip_while(|&&c| c == b' ' || c == b'\t').next() == Some(&b':');
        }
        if on {
            printed.push(line);
        }
    }
    chomp(printed.join(&b'\n'))
}

fn approval_at(commit: &[u8], p: &[u8]) -> Vec<u8> {
    let spec = cat(&[commit, b":", p]);
    let blob = git().args([os(b"cat-file"), os(b"blob"), os(&spec)]).stdin(Stdio::null()).stderr(Stdio::null()).output();
    match blob {
        Ok(o) => approval_record(&o.stdout),
        Err(_) => Vec::new(),
    }
}

/// `cd <dir> && pwd`: the directory made absolute against the logical
/// working directory and its `.` and `..` segments folded, as sh's `cd` does.
fn logical_abs(dir: &[u8]) -> Vec<u8> {
    let joined = if dir.starts_with(b"/") {
        dir.to_vec()
    } else {
        cat(&[&logical_cwd(), b"/", dir])
    };
    let mut parts: Vec<&[u8]> = Vec::new();
    for seg in joined.split(|&c| c == b'/') {
        match seg {
            b"" | b"." => {}
            b".." => {
                parts.pop();
            }
            s => parts.push(s),
        }
    }
    cat(&[b"/", &parts.join(&b'/')])
}

/// `$PWD` when it names the working directory, as sh trusts it; else getcwd.
fn logical_cwd() -> Vec<u8> {
    let real = std::env::current_dir().map(|p| p.into_os_string().into_vec()).unwrap_or_default();
    if let Some(pwd) = std::env::var_os("PWD").map(OsString::into_vec) {
        let same = |a: &[u8], b: &[u8]| {
            use std::os::unix::fs::MetadataExt;
            match (std::fs::metadata(path(a)), std::fs::metadata(path(b))) {
                (Ok(x), Ok(y)) => x.dev() == y.dev() && x.ino() == y.ino(),
                _ => false,
            }
        };
        if pwd.starts_with(b"/") && same(&pwd, &real) {
            return pwd;
        }
    }
    real
}

/// What the risk policy at a base gives: its two thresholds and its extra
/// judging paths.
struct Risk {
    miss: Vec<u8>,
    floor: Vec<u8>,
    extra: Vec<Vec<u8>>,
}

/// The child that reads the risk policy: it starts with the three names
/// unset, sources the base's copy, and prints only what it validated, through
/// `command`, so a function the policy defines cannot speak for it.
const RISK_CHILD: &str = r#"
		unset RISK_MISS_RATE_BELOW RISK_PRECISION_FLOOR RISK_JUDGING_EXTRA
		. "$1" >/dev/null 2>&1 </dev/null
		set -f
		for v in "${RISK_MISS_RATE_BELOW-}" "${RISK_PRECISION_FLOOR-}"; do
			case $v in
			[0-9] | [1-9][0-9] | 100) command printf "%s\n" "$v" ;;
			*) command printf "x\n" ;;
			esac
		done
		for p in ${RISK_JUDGING_EXTRA-}; do command printf "%s\n" "$p"; done
		command printf "end\n"
	"#;

/// A whole percent, 0 to 100, as the sh tool's pattern spells it.
pub fn percent(v: &[u8]) -> bool {
    match v {
        [d] => d.is_ascii_digit(),
        [a, b] => (b'1'..=b'9').contains(a) && b.is_ascii_digit(),
        _ => v == b"100",
    }
}

struct Reader {
    store: Option<Vec<u8>>,
}

impl Reader {
    /// The absolute directory copies live under, made once.
    fn copy_root(&mut self) -> Result<Vec<u8>, Stop> {
        if let Some(s) = &self.store {
            return Ok(s.clone());
        }
        let o = git()
            .args(["rev-parse", "--git-common-dir"])
            .stdin(Stdio::null())
            .stderr(Stdio::inherit())
            .output()
            .map_err(|_| Stop::Die(b"no git directory".to_vec()))?;
        if !o.status.success() {
            return Err(Stop::Die(b"no git directory".to_vec()));
        }
        let store = cat(&[&logical_abs(&chomp(o.stdout)), b"/policy"]);
        std::fs::create_dir_all(path(&store)).map_err(|_| Stop::Die(cat(&[b"cannot create ", &store])))?;
        self.store = Some(store.clone());
        Ok(store)
    }

    /// Write the base's copy of one file and give its path, or the
    /// fail-closed reason.
    fn fetch(&mut self, commit: &[u8], p: &[u8]) -> Result<Vec<u8>, Stop> {
        let listing = git()
            .args([os(b"--literal-pathspecs"), os(b"ls-tree"), os(b"--full-tree"), os(b"-z"), os(commit), os(b"--"), os(p)])
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .map(|o| o.stdout)
            .unwrap_or_default();
        let entry = listing.split(|&c| c == 0 || c == b'\n').next().unwrap_or(b"");
        if entry.is_empty() {
            let tree = cat(&[commit, b"^{tree}"]);
            let reason = if git_ok(&[os(b"cat-file"), os(b"-e"), os(&tree)]) { "missing" } else { "unreadable" };
            return Err(Stop::Closed(reason));
        }
        let tab = entry.iter().position(|&c| c == b'\t').unwrap_or(entry.len());
        let (meta, name) = (&entry[..tab], entry.get(tab + 1..).unwrap_or(entry));
        if name != p {
            return Err(Stop::Closed("missing"));
        }
        let mode = meta.split(|&c| c == b' ').next().unwrap_or(b"");
        let obj = meta.rsplit(|&c| c == b' ').next().unwrap_or(b"");
        if mode != b"100644" && mode != b"100755" {
            return Err(Stop::Closed("unreadable"));
        }
        let store = self.copy_root()?;
        let (tmp, file) = temp_in(&store).ok_or_else(|| Stop::Die(cat(&[b"cannot write under ", &store])))?;
        let wrote = git()
            .args([os(b"cat-file"), os(b"blob"), os(obj)])
            .stdin(Stdio::null())
            .stdout(file)
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|s| s.success());
        if !wrote {
            let _ = std::fs::remove_file(path(&tmp));
            track(None);
            return Err(Stop::Closed("unreadable"));
        }
        if p.ends_with(b".sh") {
            let parses = Command::new("sh")
                .arg("-n")
                .arg(os(&tmp))
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .is_ok_and(|s| s.success());
            if !parses {
                let _ = std::fs::remove_file(path(&tmp));
            track(None);
                return Err(Stop::Closed("invalid"));
            }
        }
        let dest = cat(&[&store, b"/", commit, b"/", p]);
        let parent = crate::requirement::dirname(&dest);
        let moved = std::fs::create_dir_all(path(&parent)).is_ok() && std::fs::rename(path(&tmp), path(&dest)).is_ok();
        if !moved {
            let _ = std::fs::remove_file(path(&tmp));
            track(None);
            return Err(Stop::Die(cat(&[b"cannot write ", &dest])));
        }
        track(None);
        Ok(dest)
    }

    /// The risk policy at the commit, read in a child process.
    fn risk(&mut self, commit: &[u8]) -> Result<Risk, Stop> {
        let copy = self.fetch(commit, RISK_POLICY.as_bytes())?;
        let o = Command::new("sh")
            .arg("-c")
            .arg(RISK_CHILD)
            .arg("_")
            .arg(os(&copy))
            .env_remove("AGENTIC_SDLC_SCRIPT")
            .stderr(Stdio::null())
            .output();
        let said = match o {
            Ok(o) if o.status.success() => chomp(o.stdout),
            _ => Vec::new(),
        };
        let lines: Vec<&[u8]> = said.split(|&c| c == b'\n').collect();
        let (miss, floor) = (lines[0], lines.get(1).copied().unwrap_or(b""));
        if !percent(miss) || !percent(floor) || lines.last() != Some(&&b"end"[..]) {
            return Err(Stop::Closed("invalid"));
        }
        let extra: Vec<Vec<u8>> =
            lines[2..lines.len() - 1].iter().filter(|l| !l.is_empty()).map(|l| l.to_vec()).collect();
        if !extra.iter().all(|p| plain_path(p)) {
            return Err(Stop::Closed("invalid"));
        }
        Ok(Risk { miss: miss.to_vec(), floor: floor.to_vec(), extra })
    }
}

/// The temporary copy being written, for the signal handler; null when none.
static TMP: std::sync::atomic::AtomicPtr<std::ffi::c_char> = std::sync::atomic::AtomicPtr::new(std::ptr::null_mut());

extern "C" {
    fn signal(sig: std::ffi::c_int, handler: Option<extern "C" fn(std::ffi::c_int)>) -> usize;
    fn unlink(path: *const std::ffi::c_char) -> std::ffi::c_int;
    fn _exit(status: std::ffi::c_int) -> !;
}

/// HUP, INT or TERM: the temporary copy goes, then exit 130 — the sh tool's
/// `trap … EXIT` and `trap 'exit 130' INT TERM HUP`. Only async-signal-safe
/// calls: an atomic load, unlink and _exit.
extern "C" fn on_signal(_sig: std::ffi::c_int) {
    let t = TMP.load(std::sync::atomic::Ordering::SeqCst);
    // SAFETY: t is null or a CString leaked by `track`, never freed.
    unsafe {
        if !t.is_null() {
            unlink(t);
        }
        _exit(130);
    }
}

/// Name the temporary copy the signal handler removes (None: no copy now),
/// installing the handler on first use.
fn track(tmp: Option<&[u8]>) {
    static ONCE: std::sync::Once = std::sync::Once::new();
    ONCE.call_once(|| {
        for sig in [1, 2, 15] {
            // SAFETY: on_signal is an extern "C" fn(c_int), the handler shape signal(2) takes.
            unsafe { signal(sig, Some(on_signal)) };
        }
    });
    let p = tmp.and_then(|t| std::ffi::CString::new(t).ok()).map_or(std::ptr::null_mut(), |c| c.into_raw());
    TMP.store(p, std::sync::atomic::Ordering::SeqCst);
}

/// A fresh file under `dir`, opened for writing.
fn temp_in(dir: &[u8]) -> Option<(Vec<u8>, std::fs::File)> {
    for n in 0..100u32 {
        let name = cat(&[dir, format!("/.tmp.{}.{n}", std::process::id()).as_bytes()]);
        use std::os::unix::fs::OpenOptionsExt;
        // 0600, as mktemp made it: a copy a caller later sources is no one else's to write.
        if let Ok(f) = std::fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(path(&name)) {
            track(Some(&name));
            return Some((name, f));
        }
    }
    None
}

/// A configuration value the factory defines: its manifest key.
fn factory_key(name: &[u8]) -> Option<&'static [u8]> {
    (name == b"acceptance-tests-since").then_some(&b"acceptance_tests_since"[..])
}

/// One real `YYYY-MM-DD` calendar date. `scripts/acceptance-guard.sh` holds
/// the same rule for a ticket's `created`.
pub fn date_ok(v: &[u8]) -> bool {
    let shape = v.len() == 10 && v[4] == b'-' && v[7] == b'-' && v.iter().enumerate().all(|(i, c)| i == 4 || i == 7 || c.is_ascii_digit());
    if !shape {
        return false;
    }
    let num = |s: &[u8]| s.iter().fold(0u32, |a, &c| a * 10 + u32::from(c - b'0'));
    let (y, m, d) = (num(&v[..4]), num(&v[5..7]), num(&v[8..]));
    let leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);
    let days = [31, if leap { 29 } else { 28 }, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    (1..=12).contains(&m) && d >= 1 && d <= days[(m - 1) as usize]
}

/// A manifest's value for `key`: bare or quoted, a trailing comment allowed,
/// empty for unset; `None` when it is out of shape or written twice.
pub fn manifest_value(text: &[u8], key: &[u8]) -> Option<Vec<u8>> {
    let lead = cat(&[key, b":"]);
    let mut seen = 0;
    let mut v: Vec<u8> = Vec::new();
    for line in crate::requirement::lines(text) {
        let Some(rest) = line.strip_prefix(&lead[..]) else { continue };
        seen += 1;
        let mut s = &rest[rest.iter().position(|&c| !is_blank(c)).unwrap_or(rest.len())..];
        if s.first() == Some(&b'#') {
            s = b"";
        }
        if let Some(i) = (0..s.len()).find(|&i| {
            is_blank(s[i]) && s[i..].iter().find(|&&c| !is_blank(c)) == Some(&b'#')
        }) {
            s = &s[..i];
        }
        let end = s.iter().rposition(|&c| !matches!(c, b' ' | b'\t' | b'\r')).map_or(0, |i| i + 1);
        s = &s[..end];
        if s.len() >= 2 && (s[0] == b'"' || s[0] == b'\'') && s[s.len() - 1] == s[0] {
            s = &s[1..s.len() - 1];
        }
        v = s.to_vec();
    }
    if seen > 1 || !(v.is_empty() || date_ok(&v)) {
        return None;
    }
    Some(v)
}

/// `agentic-sdlc policy …`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    if !git_ok(&[os(b"rev-parse"), os(b"--git-dir")]) {
        return die("not inside a git repository");
    }
    let a: Vec<Vec<u8>> = args.iter().map(|x| x.clone().into_vec()).collect();
    let mut r = Reader { store: None };
    match a.first().map(Vec::as_slice) {
        Some(b"read") => read(&mut r, &a),
        Some(b"thresholds") => thresholds(&mut r, &a),
        Some(b"touched") => touched(&mut r, &a),
        Some(b"value") => value(&mut r, &a),
        _ => die(USAGE),
    }
}

fn read(r: &mut Reader, a: &[Vec<u8>]) -> u8 {
    if a.len() != 4 || a[2] != b"--base" {
        return die(USAGE);
    }
    let p = &a[1];
    if !plain_path(p) {
        return die("not a judging file: a plain repository-relative path is required");
    }
    let Some(commit) = base_commit(&a[3]) else { return closed("no-base", p) };
    if !in_fixed(p) {
        match r.risk(&commit) {
            Ok(risk) if risk.extra.contains(p) => {}
            Ok(_) => return die(cat(&[b"not a judging file: ", p])),
            Err(s) => return stop(s, RISK_POLICY.as_bytes()),
        }
    }
    match r.fetch(&commit, p) {
        Ok(copy) => {
            out(&cat(&[&copy, b"\n"]));
            0
        }
        Err(s) => stop(s, p),
    }
}

fn thresholds(r: &mut Reader, a: &[Vec<u8>]) -> u8 {
    if a.len() != 3 || a[1] != b"--base" {
        return die(USAGE);
    }
    let rp = RISK_POLICY.as_bytes();
    let Some(commit) = base_commit(&a[2]) else { return closed("no-base", rp) };
    match r.risk(&commit) {
        Ok(risk) => {
            out(&cat(&[b"miss-rate-below ", &risk.miss, b"\nprecision-floor ", &risk.floor, b"\n"]));
            0
        }
        Err(s) => stop(s, rp),
    }
}

fn touched(r: &mut Reader, a: &[Vec<u8>]) -> u8 {
    if a.len() != 3 {
        return die(USAGE);
    }
    let rp = RISK_POLICY.as_bytes();
    let Some(head) = base_commit(&a[2]) else { return die(cat(&[b"the head ref names no commit: ", &a[2]])) };
    let Some(commit) = base_commit(&a[1]) else { return closed("no-base", rp) };
    // No merge base (unrelated histories, a shallow clone) is a base the
    // reader cannot reach from the head: closed, never a caller error.
    let Some(mb) = git_out(&[os(b"merge-base"), os(&commit), os(&head)]) else { return closed("no-base", rp) };
    let (extra, risk_reason) = match r.risk(&commit) {
        Ok(risk) => (risk.extra, None),
        Err(Stop::Closed(why)) => (Vec::new(), Some(why)),
        Err(Stop::Die(why)) => return die(why),
    };
    let quiet = git()
        .args([os(b"diff"), os(b"--quiet"), os(b"--no-renames"), os(&mb), os(&head)])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
    if !matches!(quiet.map(|s| s.code()), Ok(Some(0 | 1))) {
        return closed("unreadable", rp);
    }
    let names = git()
        .args([os(b"diff"), os(b"--name-only"), os(b"-z"), os(b"--no-renames"), os(&mb), os(&head)])
        .stdin(Stdio::null())
        .stderr(Stdio::inherit())
        .output()
        .map(|o| o.stdout)
        .unwrap_or_default();
    let mut hits: Vec<&[u8]> = Vec::new();
    for p in names.split(|&c| c == 0 || c == b'\n').filter(|p| !p.is_empty()) {
        let in_extra = extra.iter().any(|e| e == p);
        if ticket_file(p) && !in_extra {
            // A factory ticket file is reported only when its approval
            // record differs (policy/R10): the factory moves a ticket's
            // stage on every build branch.
            if approval_at(&mb, p) != approval_at(&head, p) {
                hits.push(p);
            }
        } else if in_fixed(p) || in_extra {
            hits.push(p);
        }
    }
    hits.sort_unstable();
    hits.dedup();
    out(&hits.iter().flat_map(|h| [*h, b"\n"]).flatten().copied().collect::<Vec<u8>>());
    if let Some(why) = risk_reason {
        return closed(why, rp);
    }
    u8::from(!hits.is_empty())
}

fn value(r: &mut Reader, a: &[Vec<u8>]) -> u8 {
    let base = match a.len() {
        // An empty --base reads the working tree, as `[ -z "$ref" ]` did.
        4 if a[2] == b"--base" => Some(&a[3]).filter(|b| !b.is_empty()),
        2 => None,
        _ => return die(USAGE),
    };
    let name = &a[1];
    let Some(key) = factory_key(name) else { return die(cat(&[b"no configuration value named: ", name])) };
    let m = MANIFEST.as_bytes();
    let text = match base {
        None => {
            let Some(top) = git_out(&[os(b"rev-parse"), os(b"--show-toplevel")]) else {
                return die("no working tree to read");
            };
            let file = cat(&[&top, b"/", m]);
            if std::fs::symlink_metadata(path(&file)).is_err() {
                return 0;
            }
            match crate::requirement::read(&file) {
                Some(t) => t,
                None => return closed("unreadable", m),
            }
        }
        Some(b) => {
            // A factory project when the base or the head holds the
            // manifest: a branch can neither delete it nor add it to change
            // its own answer.
            let Some(commit) = base_commit(b) else { return closed("no-base", m) };
            let at = |c: &[u8]| git_ok(&[os(b"cat-file"), os(b"-e"), os(&cat(&[c, b":", m]))]);
            if !at(b"HEAD") && !at(&commit) {
                return 0;
            }
            match r.fetch(&commit, m) {
                Ok(copy) => match std::fs::read(path(&copy)) {
                    Ok(t) => t,
                    Err(_) => return closed("invalid", m),
                },
                Err(s) => return stop(s, m),
            }
        }
    };
    let Some(v) = manifest_value(&text, key) else { return closed("invalid", m) };
    let shown: &[u8] = if v.is_empty() { b"unset" } else { &v };
    out(&cat(&[name, b" ", shown, b"\n"]));
    0
}
