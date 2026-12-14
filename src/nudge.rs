//! The release nudge (distribution/R12–R15, R24).
//!
//! A kit command asks the release feed at most once a calendar day and, on a
//! newer release, prints one line on stderr naming both versions and
//! `agentic-sdlc update`. `after-merge` asks whatever the day. Neither ever
//! changes a command's stdout or exit status: an unreachable feed, an
//! unreadable answer or an unwritable state file prints nothing. The check
//! reads release metadata only — the latest release's tag — and never fetches
//! an asset the answer names.
//!
//! The seams: `AGENTIC_SDLC_FEED` names the feed (`off` or empty turns the
//! check off; unset, the kit's latest release on the forge), and
//! `AGENTIC_SDLC_TODAY` the calendar day, YYYY-MM-DD. The day of the last check
//! is remembered under `$XDG_STATE_HOME/agentic-sdlc/`, or
//! `~/.local/state/agentic-sdlc/`.

use std::cmp::Ordering;
use std::env;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

pub const DEFAULT_FEED: &str = "https://api.github.com/repos/agranado2k/agentic-sdlc/releases/latest";

/// The day's one check: nothing when the feed is off, or when today's check
/// was already made — the day is remembered before the feed is asked, so a
/// slow or unreachable feed still spends it.
pub fn daily(mine: &str) {
    let Some(feed) = feed() else { return };
    let (Some(state), Some(today)) = (state_file(), today()) else { return };
    if fs::read_to_string(&state).is_ok_and(|day| day.trim() == today) {
        return;
    }
    remember(&state, &today);
    offer(&feed, mine);
}

/// After a merge on the default branch: check whatever the day, and count it
/// as the day's check.
pub fn after_merge(mine: &str) {
    let Some(feed) = feed() else { return };
    if let (Some(state), Some(today)) = (state_file(), today()) {
        remember(&state, &today);
    }
    offer(&feed, mine);
}

/// One warning when the project the caller stands in is at a newer shared
/// layer than the program.
pub fn warn_newer_project(mine: &str) {
    let Some(theirs) = project_shared_layer() else { return };
    let Some(ours) = parse_version(mine) else { return };
    if compare(&theirs, &ours) == Ordering::Greater {
        eprintln!(
            "agentic-sdlc: this project is at shared layer v{}, newer than this program's v{mine} — \
             install a newer agentic-sdlc before running kit commands here",
            show(&theirs)
        );
    }
}

fn offer(feed: &str, mine: &str) {
    let Some(body) = fetch(feed) else { return };
    let (Some(latest), Some(ours)) = (latest_tag(&body).and_then(|t| parse_version(&t)), parse_version(mine)) else {
        return;
    };
    if compare(&latest, &ours) == Ordering::Greater {
        eprintln!("agentic-sdlc v{} is out (you have v{mine}) — run: agentic-sdlc update", show(&latest));
    }
}

fn feed() -> Option<String> {
    match env::var("AGENTIC_SDLC_FEED") {
        Err(env::VarError::NotPresent) => Some(DEFAULT_FEED.to_string()),
        Ok(url) if !url.is_empty() && url != "off" => Some(url),
        _ => None,
    }
}

fn state_file() -> Option<PathBuf> {
    let set = |name| env::var_os(name).filter(|v| !v.is_empty()).map(PathBuf::from);
    let base = set("XDG_STATE_HOME").or_else(|| set("HOME").map(|home| home.join(".local/state")))?;
    Some(base.join("agentic-sdlc/last-feed-check"))
}

fn remember(state: &Path, today: &str) {
    if let Some(dir) = state.parent() {
        let _ = fs::create_dir_all(dir);
    }
    let _ = fs::write(state, format!("{today}\n"));
}

/// Today as YYYY-MM-DD: `AGENTIC_SDLC_TODAY` when it has that shape, else the
/// local calendar day `date` prints.
fn today() -> Option<String> {
    let day = env::var("AGENTIC_SDLC_TODAY").ok().filter(|d| is_day(d)).or_else(|| {
        let out = Command::new("date").arg("+%Y-%m-%d").stderr(Stdio::null()).output().ok()?;
        Some(String::from_utf8_lossy(&out.stdout).trim().to_string())
    })?;
    is_day(&day).then_some(day)
}

fn is_day(s: &str) -> bool {
    s.len() == 10 && s.bytes().enumerate().all(|(i, b)| if i == 4 || i == 7 { b == b'-' } else { b.is_ascii_digit() })
}

/// The most a feed's answer may hold, in bytes — one cap for both arms.
pub const FEED_CAP: usize = 1 << 20;

/// The feed's answer: a local file for a `file://` URL, curl for http(s) —
/// bounded in time and size, its errors silenced. Any other scheme is no feed.
pub fn fetch(url: &str) -> Option<String> {
    if let Some(path) = url.strip_prefix("file://") {
        return read_capped(path);
    }
    if !(url.starts_with("https://") || url.starts_with("http://")) {
        return None;
    }
    let out = Command::new("curl")
        .args(curl_args(url))
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    out.status.success().then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}

/// curl's arguments for a feed: http(s) only, on the request and on each of
/// at most three redirects, bounded in time and in size.
pub fn curl_args(url: &str) -> Vec<String> {
    let cap = FEED_CAP.to_string();
    let args = ["-fsSL", "--proto", "=http,https", "--proto-redir", "=http,https", "--max-redirs", "3"];
    let bounds = ["--connect-timeout", "3", "--max-time", "5", "--max-filesize", &cap];
    let rest = ["-H", "Accept: application/vnd.github+json", url];
    args.iter().chain(&bounds).chain(&rest).map(|a| a.to_string()).collect()
}

/// A `file://` feed, or a project's VERSION: a regular file of at most
/// `FEED_CAP` bytes, else none — the curl arm's `--max-filesize` refusal, kept
/// for the local reads. The file
/// is checked regular before it is opened, so a FIFO never blocks the open.
pub fn read_capped(path: &str) -> Option<String> {
    if !fs::metadata(path).ok()?.is_file() {
        return None;
    }
    let file = fs::File::open(path).ok()?;
    if !file.metadata().ok()?.is_file() {
        return None;
    }
    let mut buf = Vec::new();
    file.take(FEED_CAP as u64 + 1).read_to_end(&mut buf).ok()?;
    if buf.len() > FEED_CAP {
        return None;
    }
    String::from_utf8(buf).ok()
}

/// The `tag_name` string of a latest-release answer.
pub fn latest_tag(body: &str) -> Option<String> {
    let rest = &body[body.find("\"tag_name\"")? + "\"tag_name\"".len()..];
    let rest = rest.trim_start().strip_prefix(':')?.trim_start().strip_prefix('"')?;
    Some(rest[..rest.find('"')?].to_string())
}

/// `v1.2.3` or `1.2.3` as its numbers; anything else — a pre-release suffix
/// included — is no version.
pub fn parse_version(s: &str) -> Option<Vec<u64>> {
    let parts: Vec<&str> = s.strip_prefix('v').unwrap_or(s).split('.').collect();
    if parts.len() > 6 {
        return None;
    }
    parts
        .iter()
        .map(|p| if !p.is_empty() && p.len() <= 18 && p.bytes().all(|b| b.is_ascii_digit()) { p.parse().ok() } else { None })
        .collect()
}

pub fn compare(a: &[u64], b: &[u64]) -> Ordering {
    let at = |v: &[u64], i: usize| v.get(i).copied().unwrap_or(0);
    (0..a.len().max(b.len())).map(|i| at(a, i).cmp(&at(b, i))).find(|o| o.is_ne()).unwrap_or(Ordering::Equal)
}

pub fn show(v: &[u64]) -> String {
    v.iter().map(u64::to_string).collect::<Vec<_>>().join(".")
}

/// The `shared-layer:` version of the VERSION file at the root of the git
/// repository the caller stands in.
pub fn project_shared_layer() -> Option<Vec<u64>> {
    let out = Command::new("git").args(["rev-parse", "--show-toplevel"]).stderr(Stdio::null()).output().ok()?;
    if !out.status.success() {
        return None;
    }
    shared_layer_at(Path::new(String::from_utf8_lossy(&out.stdout).trim_end()))
}

/// The `shared-layer:` version of the VERSION file at `root`, read under the
/// feed's cap: a checkout is untrusted, and a VERSION that is a FIFO, a device
/// or a huge file must not stall or exhaust the command it warns from.
pub fn shared_layer_at(root: &Path) -> Option<Vec<u64>> {
    let text = read_capped(root.join("VERSION").to_str()?)?;
    text.lines().find_map(|l| l.strip_prefix("shared-layer:")).and_then(|v| parse_version(v.trim()))
}
