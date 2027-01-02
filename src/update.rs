//! `agentic-sdlc update` (distribution/R16, R17, R20).
//!
//! It lists the releases newer than the project's shared layer, oldest first,
//! with their notes — each release's `## Migration` section among them — and
//! changes nothing before the person answers `yes`. On `yes` it downloads the
//! newest release's program for this platform and `SHA256SUMS`, both from the
//! kit's own forge releases over https, checks the one against the other in
//! the program, and renames the checked file over its own. A project older
//! than the first release that ships the program is sent to `UPDATING.md`.
//! Once replaced, it hands over to the new program's `update --migrate`
//! (`migrate.rs`), whose code and carried shared layers are the new
//! release's, and exits with its status. A program from before the
//! hand-over (1.0.0) stops at the replacement; the next `update` migrates.
//!
//! The release list is untrusted: it is read under the nudge's cap by a JSON
//! reader that cannot panic, a version reaches the terminal as digits only,
//! notes print with control characters stripped, and every URL it names for a
//! download must be the forge's releases URL for that tag and file, exactly.
//! The seam: `AGENTIC_SDLC_RELEASES` names the release list (a `file://` URL
//! in the suites); it never applies to a download.

use crate::{json, nudge, sha256};
use std::cmp::Ordering;
use std::env;
use std::fs::{self, File, OpenOptions};
use std::io::{self, BufRead, Read, Seek, SeekFrom, Write};
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

pub const DEFAULT_RELEASES: &str = "https://api.github.com/repos/agranado2k/agentic-sdlc/releases?per_page=20";
/// Every download `update` makes is under this prefix, byte for byte.
pub const FORGE_DOWNLOADS: &str = "https://github.com/agranado2k/agentic-sdlc/releases/download/";
pub use crate::history::FIRST_PROGRAM_RELEASE;
const SUMS: &str = "SHA256SUMS";
const SUMS_CAP: u64 = 64 << 10;
const PROGRAM_CAP: u64 = 256 << 20;

pub struct Release {
    pub version: Vec<u64>,
    pub notes: String,
    pub assets: Vec<(String, String)>,
}

pub fn run() -> ExitCode {
    update().unwrap_or_else(|why| {
        eprintln!("agentic-sdlc update: {why}");
        ExitCode::FAILURE
    })
}

fn update() -> Result<ExitCode, String> {
    let project = nudge::project_shared_layer()
        .ok_or("no project here — run update inside a project whose VERSION names its shared-layer version")?;
    if nudge::compare(&project, &FIRST_PROGRAM_RELEASE) == Ordering::Less {
        let first = nudge::show(&FIRST_PROGRAM_RELEASE);
        return Err(format!(
            "this project is at shared layer v{}, older than v{first}, the first release that ships the program — \
             apply UPDATING.md's recipes by hand up to and including v{first}'s, which installs the program; \
             from then on, agentic-sdlc update. Nothing changed",
            nudge::show(&project)
        ));
    }
    let feed = env::var("AGENTIC_SDLC_RELEASES").unwrap_or_else(|_| DEFAULT_RELEASES.to_string());
    let list = fetch_list(&feed).ok_or("cannot read the release list — nothing changed")?;
    let releases = newer_releases(&list, &project)?;
    let Some(newest) = releases.last() else {
        println!("this project is at v{}, the newest release — nothing to update", nudge::show(&project));
        return Ok(ExitCode::SUCCESS);
    };
    println!("this project is at v{}; the releases since, oldest first:", nudge::show(&project));
    for release in &releases {
        println!("\n=== v{} ===\n{}", nudge::show(&release.version), release.notes.trim_end());
    }
    print!("\nType yes to replace this program with v{}, anything else to stop: ", nudge::show(&newest.version));
    let _ = io::stdout().flush();
    if !answered_yes() {
        println!("\nnothing changed");
        return Ok(ExitCode::FAILURE);
    }
    let program = replace(newest)?;
    hand_over(&program)
}

/// Run the program just put in place as `update --migrate`, in this
/// project, on this process's streams; its exit status is update's.
fn hand_over(program: &Path) -> Result<ExitCode, String> {
    let status = crate::spawn::command(program)
        .args(["update", "--migrate"])
        .stdin(Stdio::null())
        .status()
        .map_err(|e| format!("replaced the program, but cannot run it to migrate this project: {e}"))?;
    Ok(status.code().map_or(ExitCode::FAILURE, |c| ExitCode::from(c as u8)))
}

/// The release list's answer: a `file://` URL read under the nudge's cap, an
/// https URL through curl held to https on every redirect; nothing else.
fn fetch_list(url: &str) -> Option<String> {
    if let Some(path) = url.strip_prefix("file://") {
        return nudge::read_capped(path);
    }
    if !url.starts_with("https://") {
        return None;
    }
    let mut body = Vec::new();
    let mut args = download_args(url, nudge::FEED_CAP as u64);
    args.splice(args.len() - 1..args.len() - 1, ["-H".to_string(), "Accept: application/vnd.github+json".to_string()]);
    download(&args, nudge::FEED_CAP as u64, &mut body).then(|| String::from_utf8(body).ok())?
}

/// The releases newer than `project`, oldest first; drafts, pre-releases and
/// tags that are not a version left out.
pub fn newer_releases(list: &str, project: &[u64]) -> Result<Vec<Release>, String> {
    let items = json::parse(list)
        .and_then(|v| v.as_array().map(|a| a.iter().filter_map(read_release).collect::<Vec<_>>()))
        .ok_or("the release list's answer is not a list of releases — nothing changed")?;
    let mut newer: Vec<Release> =
        items.into_iter().filter(|r| nudge::compare(&r.version, project) == Ordering::Greater).collect();
    newer.sort_by(|a, b| nudge::compare(&a.version, &b.version));
    Ok(newer)
}

fn read_release(item: &json::Value) -> Option<Release> {
    let flagged = |key| item.get(key).is_some_and(json::Value::is_true);
    if flagged("draft") || flagged("prerelease") {
        return None;
    }
    let version = nudge::parse_version(item.get("tag_name")?.as_str()?)?;
    let notes = printable(item.get("body").and_then(json::Value::as_str).unwrap_or(""));
    let assets = item
        .get("assets")
        .and_then(json::Value::as_array)
        .unwrap_or(&[])
        .iter()
        .filter_map(|a| {
            let name = a.get("name")?.as_str()?;
            let url = a.get("browser_download_url")?.as_str()?;
            Some((name.to_string(), url.to_string()))
        })
        .collect();
    Some(Release { version, notes, assets })
}

/// Notes as data: CRLF read as LF; every other control character, C1 among
/// them, the Unicode line and paragraph separators, every format character
/// ([`FORMAT`]), every variation selector ([`SELECTORS`]) and the whole tag
/// block dropped; tabs and line ends kept.
pub fn printable(text: &str) -> String {
    let within = |table: &[(u32, u32)], c: char| table.iter().any(|&(lo, hi)| (lo..=hi).contains(&(c as u32)));
    text.replace("\r\n", "\n")
        .chars()
        .filter(|&c| {
            c == '\n'
                || c == '\t'
                || !(c.is_control()
                    || matches!(c, '\u{2028}' | '\u{2029}' | '\u{e0000}'..='\u{e007f}')
                    || within(FORMAT, c)
                    || within(SELECTORS, c))
        })
        .collect()
}

/// Every code point of general category Cf (format), as Unicode 16.0.0's
/// UnicodeData.txt assigns it — soft hyphen, bidirectional marks and
/// overrides, zero-width characters, invisible operators, the deprecated
/// format controls, the byte order mark, the interlinear annotation and
/// shorthand format controls, and the tag characters. Inclusive ranges.
const FORMAT: &[(u32, u32)] = &[
    (0x00ad, 0x00ad),
    (0x0600, 0x0605),
    (0x061c, 0x061c),
    (0x06dd, 0x06dd),
    (0x070f, 0x070f),
    (0x0890, 0x0891),
    (0x08e2, 0x08e2),
    (0x180e, 0x180e),
    (0x200b, 0x200f),
    (0x202a, 0x202e),
    (0x2060, 0x2064),
    (0x2066, 0x206f),
    (0xfeff, 0xfeff),
    (0xfff9, 0xfffb),
    (0x110bd, 0x110bd),
    (0x110cd, 0x110cd),
    (0x13430, 0x1343f),
    (0x1bca0, 0x1bca3),
    (0x1d173, 0x1d17a),
    (0xe0001, 0xe0001),
    (0xe0020, 0xe007f),
];

/// Every code point with the Variation_Selector property, as Unicode
/// 16.0.0's PropList.txt lists it: the Mongolian free variation selectors,
/// the variation selectors and their supplement. Inclusive ranges.
const SELECTORS: &[(u32, u32)] = &[(0x180b, 0x180d), (0x180f, 0x180f), (0xfe00, 0xfe0f), (0xe0100, 0xe01ef)];

/// One line of standard input, `yes` exactly — end of input, an unreadable
/// line and every other answer are a no.
fn answered_yes() -> bool {
    let mut line = String::new();
    if io::stdin().lock().take(256).read_line(&mut line).is_err() {
        return false;
    }
    let line = line.strip_suffix('\n').unwrap_or(&line);
    line.strip_suffix('\r').unwrap_or(line) == "yes"
}

/// Replace this program's file with `release`'s checked program; its path.
fn replace(release: &Release) -> Result<PathBuf, String> {
    let name = platform_asset()?;
    let shown = nudge::show(&release.version);
    let refuse = |why: String| format!("not replacing this program with {name} of v{shown}: {why} — nothing changed");
    let file_url = asset_url(release, &name).map_err(refuse)?;
    let sums_url = asset_url(release, SUMS).map_err(refuse)?;
    let mut sums = Vec::new();
    if !download(&download_args(&sums_url, SUMS_CAP), SUMS_CAP, &mut sums) {
        return Err(refuse(format!("cannot download {SUMS}")));
    }
    let want = String::from_utf8(sums)
        .ok()
        .and_then(|s| expected_sum(&s, &name))
        .ok_or_else(|| refuse(format!("{SUMS} holds no one well-formed line for {name}")))?;
    let target = env::current_exe()
        .and_then(fs::canonicalize)
        .map_err(|e| refuse(format!("cannot find this program's own file: {e}")))?;
    let dir = target.parent().ok_or_else(|| refuse("this program's file has no directory".into()))?;
    let mut staged = Staged::create(dir).map_err(|e| refuse(format!("cannot stage a file in {}: {e}", dir.display())))?;
    if !download(&download_args(&file_url, PROGRAM_CAP), PROGRAM_CAP, &mut staged.file) {
        return Err(refuse(format!("cannot download {name}")));
    }
    let got = staged.sha256().map_err(|e| refuse(format!("cannot read the downloaded {name}: {e}")))?;
    if got != want {
        return Err(refuse(format!("its SHA-256 is {got}, not {want}, the one {SUMS} lists for it")));
    }
    staged.commit(&target).map_err(|e| refuse(format!("cannot replace {}: {e}", target.display())))?;
    println!("replaced {} with v{shown}: {name}, its SHA-256 checked against {SUMS}", target.display());
    Ok(target)
}

/// This machine's program in a release's names.
fn platform_asset() -> Result<String, String> {
    let os = match env::consts::OS {
        "linux" => "linux",
        "macos" => "macos",
        other => return Err(format!("no release program is built for {other}")),
    };
    let arch = match env::consts::ARCH {
        "x86_64" => "x86_64",
        "aarch64" => "aarch64",
        other => return Err(format!("no release program is built for {other}")),
    };
    Ok(format!("agentic-sdlc-{os}-{arch}"))
}

/// The release's one asset named `name`, whose URL must be the forge's.
fn asset_url(release: &Release, name: &str) -> Result<String, String> {
    let mut urls = release.assets.iter().filter(|(n, _)| n == name).map(|(_, u)| u);
    let (Some(url), None) = (urls.next(), urls.next()) else {
        return Err(format!("the release lists no one {name}"));
    };
    if !forge_url_is(url, &release.version, name) {
        return Err(format!("{name}'s download URL is not the kit's forge release URL, under {FORGE_DOWNLOADS}"));
    }
    Ok(url.clone())
}

/// `url` is exactly `<FORGE_DOWNLOADS>v<version>/<name>`.
pub fn forge_url_is(url: &str, version: &[u64], name: &str) -> bool {
    url == format!("{FORGE_DOWNLOADS}v{}/{name}", nudge::show(version))
}

/// The lowercase SHA-256 the one line for exactly `name` in a `SHA256SUMS`
/// text carries; none when no line, a malformed one or two lines name it.
pub fn expected_sum(sums: &str, name: &str) -> Option<String> {
    let mut found = sums.lines().filter_map(|line| {
        let line = line.strip_suffix('\r').unwrap_or(line);
        let (sum, rest) = line.split_once(' ')?;
        let file = rest.strip_prefix(' ').or_else(|| rest.strip_prefix('*'))?;
        (file == name).then(|| sum.to_ascii_lowercase())
    });
    let sum = found.next()?;
    (found.next().is_none() && sum.len() == 64 && sum.bytes().all(|b| b.is_ascii_hexdigit())).then_some(sum)
}

/// curl's arguments for a download: no `~/.curlrc` (`-q`, which must come
/// first), https on the request and on each of at most five redirects, bounded
/// in time and size, the body on stdout.
pub fn download_args(url: &str, cap: u64) -> Vec<String> {
    let cap = cap.to_string();
    let args = ["-q", "-fsSL", "--proto", "=https", "--proto-redir", "=https", "--max-redirs", "5"];
    let bounds = ["--connect-timeout", "10", "--max-time", "600", "--max-filesize", &cap, url];
    args.iter().chain(&bounds).map(|a| a.to_string()).collect()
}

/// Run curl with `args`, its body into `sink` under `cap` (`copy_capped`).
fn download(args: &[String], cap: u64, sink: &mut dyn Write) -> bool {
    let mut curl = crate::spawn::command("curl");
    curl.args(args);
    copy_capped(curl, cap, sink)
}

/// Copy at most `cap` bytes of `cmd`'s stdout into `sink`; true only when the
/// command succeeded within the cap. Past the cap it is killed, not drained.
pub fn copy_capped(mut cmd: Command, cap: u64, sink: &mut dyn Write) -> bool {
    let Ok(mut child) = cmd.stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn() else {
        return false;
    };
    let copied = child.stdout.take().map(|out| io::copy(&mut out.take(cap + 1), sink));
    if !matches!(copied, Some(Ok(n)) if n <= cap) {
        let _ = child.kill();
        let _ = child.wait();
        return false;
    }
    child.wait().is_ok_and(|s| s.success())
}

/// A download staged beside the program under a unique name, created
/// exclusively, mode 0700; removed when dropped unless renamed into place.
struct Staged {
    path: PathBuf,
    file: File,
    placed: bool,
}

impl Staged {
    fn create(dir: &Path) -> io::Result<Staged> {
        let nanos = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_nanos());
        let path = dir.join(format!(".agentic-sdlc-update.{}.{nanos}", std::process::id()));
        let file = OpenOptions::new().read(true).write(true).create_new(true).mode(0o700).open(&path)?;
        Ok(Staged { path, file, placed: false })
    }

    /// The SHA-256 of the staged bytes, read back through the handle that wrote them.
    fn sha256(&mut self) -> io::Result<String> {
        self.file.seek(SeekFrom::Start(0))?;
        let mut hasher = sha256::Sha256::new();
        let mut buf = [0u8; 64 << 10];
        loop {
            match self.file.read(&mut buf)? {
                0 => return Ok(sha256::hex(&hasher.finish())),
                n => hasher.update(&buf[..n]),
            }
        }
    }

    fn commit(&mut self, target: &Path) -> io::Result<()> {
        self.file.set_permissions(fs::Permissions::from_mode(0o755))?;
        self.file.sync_all()?;
        fs::rename(&self.path, target)?;
        self.placed = true;
        Ok(())
    }
}

impl Drop for Staged {
    fn drop(&mut self) {
        if !self.placed {
            let _ = fs::remove_file(&self.path);
        }
    }
}
