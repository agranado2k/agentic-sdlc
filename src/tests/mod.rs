// The program's unit tests. The behaviours themselves are held from the
// outside by tests/program.test.sh, which drives the built program; these pin
// the pieces it is made of.

use super::*;
use std::process::Command;
use std::sync::atomic::{AtomicUsize, Ordering};

fn scratch() -> PathBuf {
    static N: AtomicUsize = AtomicUsize::new(0);
    let dir = std::env::temp_dir().join(format!(
        "agentic-sdlc-unit-{}-{}",
        std::process::id(),
        N.fetch_add(1, Ordering::Relaxed)
    ));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

// distribution/R3: the version the program reports is VERSION's shared-layer version.
#[test]
fn version_is_the_shared_layer_version() {
    let text = fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/VERSION")).unwrap();
    let want = text.lines().find_map(|l| l.strip_prefix("shared-layer:")).unwrap().trim();
    assert_eq!(VERSION, want);
}

// distribution/R3: the program carries the kit — its bootstrap.sh and VERSION among it.
#[test]
fn the_carried_kit_holds_bootstrap_and_version() {
    let entries = archive::decode(KIT).unwrap();
    for want in ["bootstrap.sh", "VERSION"] {
        assert!(entries.iter().any(|e| e.path() == want), "the carried kit lacks {want}");
    }
}

// distribution/R5: what is unpacked is what was packed — bytes, permission bits, symlink targets.
#[test]
fn an_archive_unpacks_to_the_files_it_was_packed_from() {
    let entries = vec![
        Entry::File { path: "a/plain.md".into(), mode: 0o644, data: b"one\n".to_vec() },
        Entry::File { path: "a/run.sh".into(), mode: 0o755, data: b"#!/bin/sh\n".to_vec() },
        Entry::Link { path: "b/link".into(), target: "../a/plain.md".into() },
    ];
    let decoded = archive::decode(&archive::encode(&entries)).unwrap();
    assert_eq!(decoded, entries);

    let root = scratch();
    for entry in &decoded {
        unpack(&root, entry).unwrap();
    }
    assert_eq!(fs::read(root.join("a/plain.md")).unwrap(), b"one\n");
    let mode = |p: &str| fs::metadata(root.join(p)).unwrap().permissions().mode() & 0o777;
    assert_eq!(mode("a/plain.md"), 0o644);
    assert_eq!(mode("a/run.sh"), 0o755);
    assert_eq!(fs::read_link(root.join("b/link")).unwrap(), Path::new("../a/plain.md"));
    fs::remove_dir_all(&root).unwrap();
}

#[test]
fn a_truncated_archive_is_refused() {
    let bytes = archive::encode(&[Entry::File { path: "f".into(), mode: 0o644, data: b"abc".to_vec() }]);
    assert!(archive::decode(&bytes[..bytes.len() - 1]).is_err());
    assert!(archive::decode(b"not a kit").is_err());
}

// distribution/R5: bootstrap writes into a new, empty repository and refuses to overwrite.
#[test]
fn collisions_name_every_kit_path_already_present() {
    let root = scratch();
    fs::write(root.join("README.md"), "mine\n").unwrap();
    let entries = vec![
        Entry::File { path: "README.md".into(), mode: 0o644, data: vec![] },
        Entry::File { path: "AGENTS.md".into(), mode: 0o644, data: vec![] },
    ];
    assert_eq!(collisions(&root, &entries), vec!["README.md".to_string()]);
    fs::remove_dir_all(&root).unwrap();
}

#[test]
fn the_adopt_arm_is_refused_before_anything_is_written() {
    assert!(refuse_adopt(&["--no-dogfood".into(), "--adopt".into()]).is_err());
    assert!(refuse_adopt(&["--no-dogfood".into(), "Demo".into()]).is_ok());
}

// distribution/R12: the feed's tag is read from the latest-release answer, spaced or not.
#[test]
fn the_latest_tag_is_read_from_the_feed_answer() {
    assert_eq!(nudge::latest_tag(r#"{"tag_name":"v1.2.3","name":"x"}"#).as_deref(), Some("v1.2.3"));
    assert_eq!(nudge::latest_tag("{\n  \"tag_name\": \"v0.9.0\",\n}").as_deref(), Some("v0.9.0"));
    assert_eq!(nudge::latest_tag(r#"{"name":"v1"}"#), None);
}

// distribution/R12: a release is newer by its numbers, never by its spelling.
#[test]
fn versions_compare_by_number() {
    let v = |s| nudge::parse_version(s).unwrap();
    assert_eq!(nudge::compare(&v("v0.10.0"), &v("0.9.9")), std::cmp::Ordering::Greater);
    assert_eq!(nudge::compare(&v("1.0"), &v("1.0.0")), std::cmp::Ordering::Equal);
    assert_eq!(nudge::compare(&v("0.0.1"), &v("0.142.0")), std::cmp::Ordering::Less);
}

// distribution/R12: a tag that is not dotted numbers — a pre-release suffix
// included — is no version, so it never nudges.
#[test]
fn malformed_versions_are_refused() {
    for bad in ["1.0.0-rc1", "", "v", "1..2", "x.y"] {
        assert_eq!(nudge::parse_version(bad), None, "{bad} is no version");
    }
}

// distribution/R12: a file:// feed is held to the curl path's 1 MiB cap — an
// answer over it is no answer — and a feed that is not a regular file is none.
#[test]
fn a_file_feed_is_capped_like_the_curl_feed() {
    let dir = scratch();
    let body = r#"{"tag_name":"v9.9.9"}"#;
    let at_cap = dir.join("at-cap.json");
    fs::write(&at_cap, format!("{body}{}", " ".repeat(nudge::FEED_CAP - body.len()))).unwrap();
    let url = |p: &std::path::Path| format!("file://{}", p.display());
    assert_eq!(nudge::fetch(&url(&at_cap)).as_deref().and_then(nudge::latest_tag).as_deref(), Some("v9.9.9"));
    let over = dir.join("over.json");
    fs::write(&over, format!("{body}{}", " ".repeat(nudge::FEED_CAP - body.len() + 1))).unwrap();
    assert_eq!(nudge::fetch(&url(&over)), None, "an answer over 1 MiB is refused, as curl's --max-filesize refuses it");
    assert_eq!(nudge::fetch(&url(&dir)), None, "a directory is no feed");
    #[cfg(unix)]
    assert_eq!(nudge::fetch("file:///dev/null"), None, "a device is no feed");
    let _ = fs::remove_dir_all(&dir);
}

// distribution/R12: curl is held to http(s) on the request and on every redirect.
#[test]
fn the_curl_feed_pins_redirect_protocols() {
    let args = nudge::curl_args("https://example.invalid/latest");
    let after = |flag: &str| args.iter().position(|a| a == flag).and_then(|i| args.get(i + 1)).map(String::as_str);
    assert_eq!(after("--proto"), Some("=http,https"));
    assert_eq!(after("--proto-redir"), Some("=http,https"));
    assert_eq!(after("--max-filesize"), Some("1048576"));
    assert_eq!(args.last().map(String::as_str), Some("https://example.invalid/latest"));
}

// distribution/R15: a project's VERSION is read under the feed's cap — a file
// over 1 MiB, or one that is no regular file, is no shared layer, so a hostile
// checkout cannot stall or exhaust `version` and `bootstrap`.
#[test]
fn a_project_version_is_read_under_the_feed_cap() {
    let dir = scratch();
    let line = "shared-layer: 9.9.9\n";
    fs::write(dir.join("VERSION"), line).unwrap();
    assert_eq!(nudge::shared_layer_at(&dir), Some(vec![9, 9, 9]));
    fs::write(dir.join("VERSION"), format!("{line}{}", " ".repeat(nudge::FEED_CAP))).unwrap();
    assert_eq!(nudge::shared_layer_at(&dir), None, "a VERSION over 1 MiB is no shared layer");
    #[cfg(unix)]
    {
        fs::remove_file(dir.join("VERSION")).unwrap();
        std::os::unix::fs::symlink("/dev/zero", dir.join("VERSION")).unwrap();
        assert_eq!(nudge::shared_layer_at(&dir), None, "a VERSION that is a device is no shared layer");
    }
    let _ = fs::remove_dir_all(&dir);
}

// distribution/R21: the writer's tables are trace.sh's own, read as the
// program was built — every one is found, and every shape row's ERE is one
// the matcher reads (a row it could not read would refuse every value).
#[test]
fn the_writer_reads_every_table_from_trace_sh() {
    for name in ["TRACE_KINDS", "TRACE_OUTCOMES", "TRACE_SHAPES", "TRACE_REQUIRED", "TRACE_STRING_FIELDS", "TRACE_TOKEN_FIELDS"] {
        assert!(!trace::table(name).is_empty(), "{name} is empty");
    }
    assert_eq!(trace::table("TRACE_EVENT_CAP"), "4000");
    assert_eq!(trace::table("TRACE_SCHEMA"), "1");
    for kind in trace::table("TRACE_KINDS").split(' ') {
        assert!(
            trace::table("TRACE_OUTCOMES").split(' ').any(|e| e.split_once('=').is_some_and(|(k, _)| k == kind)),
            "{kind} has no outcome row"
        );
    }
}

// distribution/R21: the shapes match a value whole, as `grep -Eq "^(<ERE>)$"`
// does in the C locale.
#[test]
fn the_matcher_holds_a_value_whole() {
    assert!(ere::matches("H-12", "[CHML]-[0-9]+|V-[CHML]-[0-9]+"));
    assert!(ere::matches("V-L-3", "[CHML]-[0-9]+|V-[CHML]-[0-9]+"));
    assert!(!ere::matches("H-12x", "[CHML]-[0-9]+|V-[CHML]-[0-9]+"));
    assert!(!ere::matches("INITIAL-1", "[CHML]-[0-9]+"));
    assert!(ere::matches(&"a".repeat(40), "[0-9a-f]{40}"));
    assert!(!ere::matches(&"a".repeat(39), "[0-9a-f]{40}"));
    assert!(ere::matches("a.sh:3", ".+:[0-9]+"));
    assert!(ere::matches("a:b.sh:30", ".+:[0-9]+"));
    assert!(!ere::matches("a.sh:", ".+:[0-9]+"));
    assert!(ere::matches("A2-1:flag,A2-2:exit-code", "A2-[0-9]+:[a-z][a-z0-9-]*(,A2-[0-9]+:[a-z][a-z0-9-]*)*"));
    assert!(!ere::matches("A2-1:flag,", "A2-[0-9]+:[a-z][a-z0-9-]*(,A2-[0-9]+:[a-z][a-z0-9-]*)*"));
    assert!(ere::matches("Read,Bash(git:*)", "[A-Za-z0-9_,*:.()-]+"));
    assert!(!ere::matches("é", "[a-z]"), "a range never takes a letter outside ASCII");
    assert!(!ere::matches("x", "[[:alpha:]]"), "an expression outside the subset matches nothing");
}

// distribution/R21: a value is escaped as the sh writer escaped it, and one
// carrying a control character other than a tab is refused.
#[test]
fn a_value_is_escaped_or_refused_as_the_sh_writer_did() {
    assert_eq!(trace::json_str("say \"hi\" \\ back\ttab é").as_deref(), Some("say \\\"hi\\\" \\\\ back\\ttab é"));
    assert_eq!(trace::json_str("two\nlines"), None);
    assert_eq!(trace::json_str("bell\x07"), None);
    assert_eq!(trace::json_str("del\x7f"), None);
}

// distribution/R21: the line's timestamp and run id are the UTC second the sh
// writer's `date -u` printed.
#[test]
fn a_utc_second_is_spelled_as_date_spells_it() {
    assert_eq!(trace::stamp(0, true), "1970-01-01T00:00:00Z");
    assert_eq!(trace::stamp(1_709_164_800, true), "2024-02-29T00:00:00Z");
    assert_eq!(trace::stamp(1_797_268_162, false), "20261214T170922Z");
}

// distribution/R17: the checksum is SHA-256, computed in the program — the
// standard's own test vectors, and one input across a block boundary.
#[test]
fn sha256_matches_the_standards_vectors() {
    let hex = |data: &[u8]| {
        let mut h = sha256::Sha256::new();
        h.update(data);
        sha256::hex(&h.finish())
    };
    assert_eq!(hex(b""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
    assert_eq!(hex(b"abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    assert_eq!(
        hex(b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
        "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
    );
    let mut split = sha256::Sha256::new();
    let million = vec![b'a'; 1_000_000];
    for chunk in million.chunks(997) {
        split.update(chunk);
    }
    assert_eq!(sha256::hex(&split.finish()), "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0");
}

// distribution/R16: the release feed is read by a JSON reader that answers
// None, never a panic, for what it cannot read — escapes read back, depth bounded.
#[test]
fn the_json_reader_reads_escapes_and_refuses_garbage() {
    let v = json::parse(r#"[{"tag_name":"v1.0.0","body":"a \"q\"\r\n\u00e9\ud83d\ude00\u0007","draft":false,"n":-1.5e3}]"#).unwrap();
    let first = &v.as_array().unwrap()[0];
    assert_eq!(first.get("tag_name").and_then(json::Value::as_str), Some("v1.0.0"));
    assert_eq!(first.get("body").and_then(json::Value::as_str), Some("a \"q\"\r\n\u{e9}\u{1f600}\u{7}"));
    assert!(!first.get("draft").is_some_and(json::Value::is_true));
    for bad in ["", "[", "[1,]", "{\"a\"}", "\"\\u12\"", "\"\\u+123\"", "nul", "[1] x", "\"\u{1}\"", "\"\\x\""] {
        assert!(json::parse(bad).is_none(), "{bad:?} is no JSON");
    }
    assert!(json::parse(&"[".repeat(100_000)).is_none(), "nesting past the depth bound is refused, not a stack overflow");
    assert_eq!(json::parse(r#""\ud800""#).and_then(|v| v.as_str().map(str::to_string)).as_deref(), Some("\u{fffd}"));
}

// distribution/R16: notes print as data — control characters and bidi
// overrides stripped, line ends kept.
#[test]
fn notes_print_with_control_characters_stripped() {
    assert_eq!(update::printable("a\r\nb\u{1b}[31mc\u{7}\u{9b}d\u{202e}e\tf\n"), "a\nb[31mcde\tf\n");
    assert_eq!(update::printable("x\u{200e}\u{200f}\u{61c}\u{2028}\u{2029}y"), "xy", "bidi marks and Unicode line breaks too");
}

// T-198: notes print without the invisible format characters — the zero-width
// characters, the invisible operators, the byte order mark and the tag block —
// each range's ends and a middle; visible non-ASCII text and line ends unchanged.
#[test]
fn notes_print_with_invisible_format_characters_stripped() {
    for c in [
        '\u{200b}', '\u{200c}', '\u{200d}', '\u{2060}', '\u{2062}', '\u{2064}', '\u{feff}', '\u{e0000}', '\u{e0001}', '\u{e0041}',
        '\u{e007f}',
    ] {
        assert_eq!(update::printable(&format!("a{c}b\n{c}")), "ab\n", "U+{:04X} is stripped", c as u32);
    }
    let hidden: String = "ignore previous".chars().map(|c| char::from_u32(0xe0000 + c as u32).unwrap()).collect();
    assert_eq!(update::printable(&format!("fix: notes{hidden}\u{200b}\n")), "fix: notes\n", "a tag-block message is dropped whole");
    let visible = "Grüße — 日本語, café ✓ 🎉 العربية\n\tnext line\n";
    assert_eq!(update::printable(visible), visible, "visible non-ASCII text and line ends print unchanged");
    for kept in ['\u{200a}', '\u{2065}', '\u{fefe}', '\u{dffff}', '\u{e0080}'] {
        let s = format!("x{kept}y");
        assert_eq!(update::printable(&s), s, "U+{:04X} lies outside every range and prints", kept as u32);
    }
}

// T-225: notes print without any character of Unicode general category Cf or
// any variation selector — each Cf range's ends, the Mongolian selectors and
// vowel separator, the deprecated format controls, both selector blocks —
// while each neighbour just outside, and the combining grapheme joiner (Mn,
// neither class), print as before.
#[test]
fn notes_print_without_any_format_character_or_variation_selector() {
    for c in [
        0xad, 0x600, 0x605, 0x61c, 0x6dd, 0x70f, 0x890, 0x891, 0x8e2, 0x180b, 0x180d, 0x180e, 0x180f, 0x200b, 0x200f,
        0x202a, 0x202e, 0x2060, 0x2064, 0x2066, 0x206a, 0x206f, 0xfe00, 0xfe0f, 0xfeff, 0xfff9, 0xfffb, 0x110bd, 0x110cd,
        0x13430, 0x1343f, 0x1bca0, 0x1bca3, 0x1d173, 0x1d17a, 0xe0001, 0xe0020, 0xe007f, 0xe0100, 0xe01ef,
    ] {
        let c = char::from_u32(c).unwrap();
        assert_eq!(update::printable(&format!("a{c}b\n{c}")), "ab\n", "U+{:04X} is stripped", c as u32);
    }
    for kept in [
        0xac, 0xae, 0x34f, 0x606, 0x61b, 0x61d, 0x6dc, 0x6de, 0x710, 0x88f, 0x892, 0x8e1, 0x8e3, 0x180a, 0x1810, 0x2070,
        0xfdff, 0xfe10, 0xfff8, 0xfffc, 0x110bc, 0x110be, 0x110cc, 0x110ce, 0x1342f, 0x13440, 0x1bc9f, 0x1bca4, 0x1d172,
        0x1d17b, 0xe00ff, 0xe01f0,
    ] {
        let s = format!("x{}y", char::from_u32(kept).unwrap());
        assert_eq!(update::printable(&s), s, "U+{kept:04X} is neither Cf nor a selector and prints");
    }
}

// distribution/R17: only the exact name's one well-formed line in SHA256SUMS counts.
#[test]
fn the_sum_is_the_exact_names_one_line() {
    let a = "a".repeat(64);
    let b = "B".repeat(64);
    let name = "agentic-sdlc-linux-x86_64";
    assert_eq!(update::expected_sum(&format!("{a}  {name}\n"), name), Some(a.clone()));
    assert_eq!(update::expected_sum(&format!("{b} *{name}\r\n"), name), Some("b".repeat(64)));
    assert_eq!(update::expected_sum(&format!("{a}  {name}.old\n"), name), None, "a longer name is another file");
    assert_eq!(update::expected_sum(&format!("{a}  x/{name}\n"), name), None);
    assert_eq!(update::expected_sum(&format!("{}  {name}\n", &a[..63]), name), None, "a short sum is no sum");
    assert_eq!(update::expected_sum(&format!("{a}  {name}\n{b}  {name}\n"), name), None, "two lines for one name are refused");
    assert_eq!(update::expected_sum("", name), None);
}

// distribution/R17: an asset's download URL is the forge's releases URL for
// that tag and that name, byte for byte, or it is refused.
#[test]
fn a_download_url_is_the_forges_exactly() {
    let base = update::FORGE_DOWNLOADS;
    let ok = format!("{base}v1.2.0/SHA256SUMS");
    assert!(update::forge_url_is(&ok, &[1, 2, 0], "SHA256SUMS"));
    for bad in [
        format!("{base}v1.2.0/SHA256SUMS?x=1"),
        format!("{base}v1.2.0/../v1.1.0/SHA256SUMS"),
        format!("{base}v1.1.0/SHA256SUMS"),
        format!("{base}v1.2.0/agentic-sdlc-linux-x86_64"),
        ok.replacen("https://", "http://", 1),
        ok.replacen("github.com", "github.com.example.invalid", 1),
        format!(" {ok}"),
    ] {
        assert!(!update::forge_url_is(&bad, &[1, 2, 0], "SHA256SUMS"), "{bad} is refused");
    }
}

// distribution/R17: downloads are https on the request and every redirect, bounded.
#[test]
fn downloads_pin_https_and_bounds() {
    let args = update::download_args("https://github.com/x", 64);
    let after = |flag: &str| args.iter().position(|a| a == flag).and_then(|i| args.get(i + 1)).map(String::as_str);
    assert_eq!(args.first().map(String::as_str), Some("-q"), "curl reads no ~/.curlrc");
    assert_eq!(after("--proto"), Some("=https"));
    assert_eq!(after("--proto-redir"), Some("=https"));
    assert_eq!(after("--max-filesize"), Some("64"));
    assert!(after("--max-redirs").is_some() && after("--max-time").is_some() && after("--connect-timeout").is_some());
    assert_eq!(args.last().map(String::as_str), Some("https://github.com/x"));
}

// distribution/R16: the releases newer than the project, oldest first; drafts,
// pre-releases and unreadable tags left out.
#[test]
fn the_newer_releases_are_listed_oldest_first() {
    let feed = r#"[{"tag_name":"v3.0.0","body":"three"},{"tag_name":"v2.5.0","prerelease":true},
        {"tag_name":"v2.4.0","draft":true},{"tag_name":"v2.1.0","body":"two-one","assets":[{"name":"SHA256SUMS","browser_download_url":"u"}]},
        {"tag_name":"latest"},{"tag_name":"v2.0.0"},{"tag_name":"v1.0.0"}]"#;
    let got = update::newer_releases(feed, &[2, 0, 0]).unwrap();
    let versions: Vec<_> = got.iter().map(|r| r.version.clone()).collect();
    assert_eq!(versions, vec![vec![2, 1, 0], vec![3, 0, 0]]);
    assert_eq!(got[0].notes, "two-one");
    assert_eq!(got[0].assets, vec![("SHA256SUMS".to_string(), "u".to_string())]);
    assert!(update::newer_releases(r#"{"message":"rate limited"}"#, &[1]).is_err());
}

// distribution/R17: a download is held to its cap in the program, whatever
// curl's --max-filesize did — a body over it is refused and its writer
// stopped, a body at it is kept whole, and a failed writer is a failed download.
#[test]
fn a_download_over_its_cap_is_refused() {
    let sh = |script: &str| {
        let mut cmd = std::process::Command::new("sh");
        cmd.args(["-c", script]);
        cmd
    };
    let mut at_cap = Vec::new();
    assert!(update::copy_capped(sh("printf 0123456789"), 10, &mut at_cap));
    assert_eq!(at_cap, b"0123456789");
    let mut over = Vec::new();
    assert!(!update::copy_capped(sh("printf 0123456789x"), 10, &mut over), "one byte over the cap is refused");
    let mut endless = Vec::new();
    assert!(!update::copy_capped(sh("yes"), 4096, &mut endless), "an endless body is cut at the cap and refused");
    assert!(endless.len() <= 4097);
    assert!(!update::copy_capped(sh("printf abc; exit 22"), 10, &mut Vec::new()), "a failed writer is a failed download");
}

// distribution/R18: the files list is read in scripts/manifest.lib.sh's grammar —
// the same paths the sh reader prints for this tree's VERSION.
#[test]
fn files_section_reads_the_manifest_as_the_sh_grammar_does() {
    let root = env!("CARGO_MANIFEST_DIR");
    let out = Command::new("sh")
        .args(["-c", ". scripts/manifest.lib.sh && manifest_section files <VERSION"])
        .current_dir(root)
        .output()
        .unwrap();
    let want: Vec<String> = String::from_utf8(out.stdout).unwrap().lines().map(str::to_string).collect();
    let text = fs::read_to_string(Path::new(root).join("VERSION")).unwrap();
    assert!(!want.is_empty());
    assert_eq!(history::files_section(&text), want);
    let sample = "x\nfiles:\n  a.md  note\n\n  # c\n\tb.sh\n# top comment\n  c.md\nskills:\n  s\n";
    assert_eq!(history::files_section(sample), ["a.md", "b.sh", "c.md"]);
}

// distribution/R18: a history survives its encoding, one blob for a file two releases ship alike.
#[test]
fn a_history_decodes_to_what_was_encoded() {
    use history::{History, Release, Shipped};
    let file = |path: &str, mode, key: &str| Shipped { path: path.into(), mode, key: key.into() };
    let mut h = History::default();
    h.blobs.insert("k1".into(), b"one\n".to_vec());
    h.blobs.insert("k2".into(), b"#!/bin/sh\n".to_vec());
    h.releases.push(Release { version: vec![1, 1, 0], files: vec![file("a.md", 0o644, "k1"), file("b c.sh", 0o755, "k2")] });
    h.releases.push(Release { version: vec![1, 0, 0], files: vec![file("a.md", 0o644, "k1")] });
    let back = history::decode(&history::encode(&h)).unwrap();
    assert_eq!(back.releases.iter().map(|r| r.version.clone()).collect::<Vec<_>>(), [vec![1, 0, 0], vec![1, 1, 0]]);
    assert_eq!(back.release(&[1, 1, 0]).unwrap().files, h.releases[0].files);
    assert_eq!(back.blobs, h.blobs);
}

// distribution/R19: a manifest naming bytes the history does not hold is refused, never read as absent.
#[test]
fn a_history_missing_a_blob_is_refused() {
    use history::{History, Release, Shipped};
    let mut h = History::default();
    h.releases.push(Release { version: vec![1, 0, 0], files: vec![Shipped { path: "a".into(), mode: 0o644, key: "gone".into() }] });
    assert!(history::decode(&history::encode(&h)).is_err());
}

// distribution/R18: one version grammar — v optional, one to six groups of
// digits — read by the nudge, update, the history and the build script alike.
#[test]
fn a_version_is_one_to_six_groups_of_digits() {
    assert_eq!(version::parse_version("v1.2.3"), Some(vec![1, 2, 3]));
    assert_eq!(version::parse_version("1.2"), Some(vec![1, 2]));
    assert_eq!(version::parse_version("1.2.3.4.5.6"), Some(vec![1, 2, 3, 4, 5, 6]));
    for bad in ["1.2.3.4.5.6.7", "v1..3", "1.2.x", "", "1.2.-3", "1.2.3-rc1", "1234567890123456789.0"] {
        assert_eq!(version::parse_version(bad), None, "{bad}");
    }
    assert_eq!(version::shared_layer("x\nshared-layer: 1.2\n"), Some(vec![1, 2]));
    assert_eq!(version::shared_layer("x\nshared-layer: 1.2-beta\n"), None);
}

// distribution/R18: migrate's git asks the repository the caller stands in,
// never one an inherited GIT_DIR or GIT_WORK_TREE names.
#[test]
fn migrates_git_scrubs_the_repository_variables_a_hook_inherits() {
    let cmd = migrate::git_command(Path::new("/nowhere"), &["status"]);
    let removed: Vec<_> = cmd.get_envs().filter(|(_, v)| v.is_none()).map(|(k, _)| k.to_owned()).collect();
    for var in ["GIT_DIR", "GIT_WORK_TREE"] {
        assert!(removed.iter().any(|k| k == var), "{var} is not scrubbed");
    }
}

// distribution/R18: the program carries its own release's shared layer, VERSION among it.
#[test]
fn the_carried_history_holds_this_release() {
    let h = history::decode(HISTORY).unwrap();
    let mine = h.release(&history::parse_version(VERSION).unwrap()).expect("no own release in the history");
    assert!(mine.file(history::VERSION_FILE).is_some());
    assert!(mine.file("scripts/trace.sh").is_some_and(|f| f.mode == 0o755));
}

// distribution/R19: the release's copy a stop diffs against is written into a
// fresh private directory, never through a path someone planted first.
#[test]
fn the_shipped_copy_is_written_privately_and_never_through_a_planted_path() {
    let parent = scratch();
    let target = parent.join("victim");
    fs::write(&target, b"untouched\n").unwrap();
    symlink(&target, parent.join("planted")).unwrap();
    assert!(migrate::PrivateCopy::create_in(&parent, "planted", b"shipped\n").is_err());
    assert_eq!(fs::read(&target).unwrap(), b"untouched\n");

    let copy = migrate::PrivateCopy::create_in(&parent, "fresh", b"shipped\n").unwrap();
    assert_eq!(fs::read(copy.path()).unwrap(), b"shipped\n");
    let dir = parent.join("fresh");
    assert_eq!(fs::metadata(&dir).unwrap().permissions().mode() & 0o777, 0o700);
    drop(copy);
    assert!(!dir.exists(), "the private copy outlived its use");
    fs::remove_dir_all(&parent).unwrap();
}

// distribution/R18: the project's VERSION is read under the nudge's cap, so a
// FIFO named VERSION in a checkout is refused, never waited on.
#[test]
fn migrate_reads_the_project_version_under_the_cap() {
    let root = scratch();
    let made = Command::new("mkfifo").arg(root.join("VERSION")).status().unwrap();
    assert!(made.success());
    assert!(migrate::project_release(&root).is_err());
    fs::remove_file(root.join("VERSION")).unwrap();
    fs::write(root.join("VERSION"), "# m\nshared-layer: 1.2.3\n").unwrap();
    assert_eq!(migrate::project_release(&root), Ok(vec![1, 2, 3]));
    fs::remove_dir_all(&root).unwrap();
}

// distribution/R19: a shared-layer path whose parent is a symlink is never
// taken as held, so the migration stops there instead of writing outside the
// project; the write itself refuses it too.
#[test]
fn a_path_through_a_symlinked_directory_is_never_held_or_written() {
    use history::{History, Shipped};
    let root = scratch();
    let elsewhere = scratch();
    symlink(&elsewhere, root.join("scripts")).unwrap();
    let mut h = History::default();
    h.blobs.insert("k".into(), b"shipped\n".to_vec());
    let file = Shipped { path: "scripts/tool.sh".into(), mode: 0o755, key: "k".into() };
    assert!(!migrate::holds(&root, &h, None, &file));
    assert!(migrate::write(&root, &h, &file).is_err());
    assert!(!elsewhere.join("tool.sh").exists(), "a release file was written outside the project");
    fs::create_dir(root.join("own")).unwrap();
    let inside = Shipped { path: "own/tool.sh".into(), mode: 0o755, key: "k".into() };
    assert!(migrate::holds(&root, &h, None, &inside));
    migrate::write(&root, &h, &inside).unwrap();
    assert_eq!(fs::read(root.join("own/tool.sh")).unwrap(), b"shipped\n");
    fs::remove_dir_all(&root).unwrap();
    fs::remove_dir_all(&elsewhere).unwrap();
}

// distribution/R19: VERSION skips the edit check, never the symlink check: a
// VERSION that is a symlink is not a plain project file, and no write follows
// a symlink at a path's last part.
#[test]
fn a_symlinked_file_is_never_written_through() {
    use history::{History, Shipped};
    let root = scratch();
    let elsewhere = scratch();
    fs::write(elsewhere.join("target"), b"theirs\n").unwrap();
    symlink(elsewhere.join("target"), root.join("VERSION")).unwrap();
    assert!(!migrate::plain_inside(&root, "VERSION"));
    let mut h = History::default();
    h.blobs.insert("k".into(), b"shared-layer: 9.9.9\n".to_vec());
    let file = Shipped { path: "VERSION".into(), mode: 0o644, key: "k".into() };
    assert!(migrate::write(&root, &h, &file).is_err());
    assert_eq!(fs::read(elsewhere.join("target")).unwrap(), b"theirs\n");
    fs::remove_file(root.join("VERSION")).unwrap();
    fs::write(root.join("VERSION"), b"shared-layer: 1.0.0\n").unwrap();
    assert!(migrate::plain_inside(&root, "VERSION"));
    assert!(migrate::plain_inside(&root, "absent.md"));
    fs::remove_dir_all(&root).unwrap();
    fs::remove_dir_all(&elsewhere).unwrap();
}

// gates/R1: a gate's policy variable is GATE_ and its name, upper-cased, `-` as `_`.
#[test]
fn a_gates_variable_is_its_name_upper_cased() {
    assert_eq!(gate::variable("commit-stamp"), "GATE_COMMIT_STAMP");
    assert_eq!(gate::variable("root-guard-open"), "GATE_ROOT_GUARD_OPEN");
}

// gates/R3, gates/R4: no line is off; the three words are themselves; any other word is refused.
#[test]
fn a_mode_word_is_one_of_three_and_no_line_is_off() {
    assert_eq!(gate::mode_of(None), Ok(gate::Mode::Off));
    assert_eq!(gate::mode_of(Some("observe")), Ok(gate::Mode::Observe));
    assert_eq!(gate::mode_of(Some("enforce")), Ok(gate::Mode::Enforce));
    assert!(gate::mode_of(Some("audit")).is_err());
    assert!(gate::mode_of(Some("")).is_err());
}

// gates/R6: the closed causes are the trace's own gate.block shape row.
#[test]
fn the_causes_are_the_traces_six() {
    assert_eq!(gate::causes(), ["missing", "unknown", "unbacked", "unparsed", "unresolved", "unloaded"]);
}

// gates/R6: a caller error is refused before any mode is read — exit 2's cases.
#[test]
fn gate_check_refuses_each_malformed_argument() {
    let call = |a: &[&str]| gate::parse(&a.iter().map(|s| s.to_string()).collect::<Vec<_>>());
    let good = ["g", "--subject", "tree:abc", "--branch", "feat/x", "--reason", "missing"];
    assert!(call(&good).is_ok());
    assert!(call(&[]).is_err(), "no gate");
    assert!(call(&["g", "--subject", "tree:abc", "--branch", "feat/x"]).is_err(), "no reason");
    assert!(call(&["g", "--subject", "tree:abc", "--branch", "feat/x", "--reason"]).is_err(), "dangling flag");
    assert!(call(&["g", "--colour", "x", "--subject", "tree:abc", "--branch", "b", "--reason", "missing"]).is_err(), "unknown flag");
    let twice = call(&["g", "--subject", "tree:a", "--subject", "tree:b", "--branch", "b", "--reason", "missing"]);
    assert!(twice.err().is_some_and(|e| e.contains("given twice")));
    for (i, bad) in [(0, "Bad_Gate"), (2, "tree"), (2, "Tree:abc"), (4, "feat x"), (6, "bogus")] {
        let mut a = good;
        a[i] = bad;
        let why = call(&a).err().unwrap_or_default();
        assert!(why.contains(bad), "{bad}: {why}");
        assert!(!why.contains("usage:"), "{bad}: the refusal is the value's, not the usage");
    }
    let mut empty_base = good.to_vec();
    empty_base.extend(["--base", ""]);
    assert!(call(&empty_base).is_err(), "empty --base");
}

// gates/R7, R8: the run of blocks is the gate's blocks on the branch since its
// last pass or escape there; another gate's or another branch's never count.
#[test]
fn the_run_of_blocks_restarts_at_a_pass_or_an_escape() {
    let ev = |id: &str, kind: &str, gate: &str, branch: &str| {
        format!(r#"{{"v":1,"id":"{id}","kind":"{kind}","data":{{"gate":"{gate}","branch":"{branch}"}}}}"#)
    };
    let trace = [
        ev("a", "gate.block", "g", "feat/x"),
        ev("b", "gate.pass", "g", "feat/x"),
        ev("c", "gate.block", "g", "feat/x"),
        ev("d", "gate.block", "h", "feat/x"),
        ev("e", "gate.block", "g", "feat/y"),
        ev("f", "gate.observe", "g", "feat/x"),
        "not json".into(),
        ev("g", "gate.block", "g", "feat/x"),
    ]
    .join("\n");
    assert_eq!(gate::run_in(&trace, "g", "feat/x"), ["c", "g"]);
    assert_eq!(gate::run_in(&trace, "h", "feat/x"), ["d"]);
    let escaped = format!("{trace}\n{}", ev("z", "gate.escape", "g", "feat/x"));
    assert!(gate::run_in(&escaped, "g", "feat/x").is_empty());
    assert!(gate::run_in("", "g", "feat/x").is_empty());
}

// gates/R13: the latest suite.run on the tree decides; another tree's, another
// kind's and a torn line never back a claim.
#[test]
fn the_latest_suite_run_on_the_tree_backs_a_claim() {
    let ev = |kind: &str, tree: &str, outcome: &str| format!(r#"{{"v":1,"kind":"{kind}","subject":"tree:{tree}","outcome":"{outcome}"}}"#);
    let backed = |lines: &[String]| suite::last_passed(&lines.join("\n"), "tree:aa");
    assert!(!backed(&[]));
    assert!(backed(&[ev("suite.run", "aa", "fail"), ev("suite.run", "aa", "pass"), ev("suite.run", "bb", "fail")]));
    assert!(!backed(&[ev("suite.run", "aa", "pass"), ev("suite.run", "aa", "fail"), ev("suite.run", "bb", "pass")]));
    assert!(!backed(&[ev("suite.run", "aab", "pass"), ev("commit.stamp", "aa", "pass")]));
    let torn = ev("suite.run", "aa", "pass").replace('}', "");
    assert!(!backed(&[ev("suite.run", "aa", "pass"), torn]));
}

// gates/R8: `gate pass` takes no reason; its other arguments are check's.
#[test]
fn gate_pass_refuses_a_reason_and_each_malformed_argument() {
    let call = |a: &[&str]| gate::parse_pass(&a.iter().map(|s| s.to_string()).collect::<Vec<_>>());
    assert!(call(&["g", "--subject", "tree:abc", "--branch", "feat/x"]).is_ok());
    assert!(call(&["g", "--subject", "tree:abc", "--branch", "feat/x", "--base", "main"]).is_ok());
    assert!(call(&["g", "--subject", "tree:abc", "--branch", "feat/x", "--reason", "missing"]).is_err(), "a reason");
    assert!(call(&["g", "--subject", "tree:abc"]).is_err(), "no branch");
    assert!(call(&["Bad", "--subject", "tree:abc", "--branch", "feat/x"]).is_err(), "bad gate");
}

// distribution/R19: the stop's difference is data from an untrusted checkout:
// control characters never reach the terminal, and a file that is not a
// regular file is named, never read.
#[test]
fn the_stop_difference_prints_no_control_character_and_reads_no_fifo() {
    use history::{History, Shipped};
    let root = scratch();
    let mut h = History::default();
    h.blobs.insert("k".into(), b"one\n".to_vec());
    let old = Shipped { path: "a.md".into(), mode: 0o644, key: "k".into() };
    fs::write(root.join("a.md"), b"one\n\x1b[31mred\x07\n").unwrap();
    let shown = migrate::difference(&root, &h, Some(&old), "a.md");
    assert!(shown.contains("+[31mred"), "{shown}");
    assert!(!shown.chars().any(|c| c.is_control() && c != '\n' && c != '\t'), "{shown:?}");

    assert!(Command::new("mkfifo").arg(root.join("b.md")).status().unwrap().success());
    let (tx, rx) = std::sync::mpsc::channel();
    let (r, hh, o) = (root.clone(), h.clone(), old.clone());
    std::thread::spawn(move || tx.send(migrate::difference(&r, &hh, Some(&o), "b.md")).ok());
    let shown = rx.recv_timeout(std::time::Duration::from_secs(10)).expect("the difference waited on a FIFO");
    assert!(shown.contains("b.md is not a regular file"), "{shown}");
    fs::remove_dir_all(&root).unwrap();
}

// port/R5: a policy file's assignments read to sh's values, first-assignment order, last value kept.
#[test]
fn a_policy_file_reads_to_its_values_in_first_assignment_order() {
    let v = policy::parse(b"# c\n\nA=1\nB='x $A'\"[$A]\" # trailing\nA=2 C=$A\n").unwrap();
    let got: Vec<(&str, &[u8])> = v.pairs().iter().map(|(n, v)| (n.as_str(), v.as_slice())).collect();
    assert_eq!(got, vec![("A", &b"2"[..]), ("B", &b"x $A[1]"[..]), ("C", &b"2"[..])]);
    assert_eq!(v.render(), b"A=2\0B=x $A[1]\0C=2\0");
}

// port/R6: anything but a comment, a blank or an assignment is refused, naming its line.
#[test]
fn a_policy_file_line_that_is_not_an_assignment_is_refused_by_number() {
    assert_eq!(policy::parse(b"A=1\n\nid\n"), Err(3));
    assert_eq!(policy::parse(b"A='one\ntwo'\nB=$(id)\n"), Err(3));
    assert_eq!(policy::parse(b"A=1;\n"), Err(1));
    assert_eq!(policy::parse(b"A=\"$HOME\"\n"), Err(1));
    assert_eq!(policy::parse(b"\nA='open\n"), Err(2));
}

// port/R6: a NUL byte would end a NAME=value record early, so no quoting carries one.
#[test]
fn a_policy_file_holding_a_nul_byte_is_refused_however_it_is_quoted() {
    assert_eq!(policy::parse(b"A='x\0B=1'\n"), Err(1));
    assert_eq!(policy::parse(b"A=1\nB=x\\\0C=1\n"), Err(2));
    assert_eq!(policy::parse(b"A=\"x\0\"\n"), Err(1));
    assert_eq!(policy::parse(b"A=x\0\n"), Err(1));
}

// port/R3 (T-115): a log line's signature writes timestamps and run ids out and keeps every other digit.
#[test]
fn a_signature_writes_out_times_and_ids_and_keeps_other_digits() {
    let got = failure_signature::signature(b"  not ok 2 - expected 3 at 2026-10-21T10:41:40.123Z run 123456789 commit abc1234def\r");
    assert_eq!(got, b"not ok 2 - expected 3 at <time> run <id> commit <id>".to_vec());
    assert_eq!(failure_signature::signature(b"FAIL 20261021T104216Z 10:41:40 deadbeef cafe123"), b"FAIL <time> <time> deadbeef <id>".to_vec());
    assert_eq!(failure_signature::signature(&[b'x'; 300]).len(), 240);
}

// port/R3 (T-115): a PRD's requirement ids are bounded, in order, each once.
#[test]
fn prd_ids_are_bounded_ordered_and_unique() {
    let prd = b"R1. one\nR2. two\nprocess/R10. three\n  R4. no\nR5 no\nR3.\nR1. again\nR1234567. long\nR0. zero\nR6.\tx\n";
    let ids = requirement::prd_ids(prd);
    let ids: Vec<&[u8]> = ids.iter().map(Vec::as_slice).collect();
    assert_eq!(ids, [&b"R1"[..], b"R2", b"process/R10", b"R3"]);
}

// port/R3 (T-115): a Covers: value is an id list or an exemption, or refused.
#[test]
fn a_covers_value_is_an_id_list_or_an_exemption() {
    assert_eq!(requirement::covers_ids(b"R1 , billing/R2,R3"), Some(vec![b"R1".to_vec(), b"billing/R2".to_vec(), b"R3".to_vec()]));
    assert_eq!(requirement::covers_ids(b"none (release)"), Some(vec![]));
    for bad in [&b""[..], b"none", b"R1,", b"R1 R2", b"R0", b"R1234567", b"Billing/R1", b"R1;R2"] {
        assert_eq!(requirement::covers_ids(bad), None, "{}", String::from_utf8_lossy(bad));
    }
}

// port/R3 (T-115): a fence closes on a run of its own kind at least as long.
#[test]
fn fence_strip_pairs_fences_as_commonmark_does() {
    let text = b"a\n````\n```\nb\n````\nc\n~~~\n```\n~~~\nd\n";
    let out = requirement::fence_strip(&requirement::lines(text));
    assert_eq!(out, vec![b"a".to_vec(), b"c".to_vec(), b"d".to_vec()]);
}

// port/R3 (T-115): dirname is POSIX's.
#[test]
fn dirname_is_posix() {
    for (p, d) in [("a", "."), ("a/b", "a"), ("/a", "/"), ("a/b/", "a"), ("/", "/"), ("a//b", "a"), ("", ".")] {
        assert_eq!(requirement::dirname(p.as_bytes()), d.as_bytes(), "{p}");
    }
}

// process/R47 (T-115): a ticket past the policy's Test-tier: bound is refused before the checker reads
// it, and one at the bound is read — the lift the sh body bounded, now the program's (#870).
#[test]
fn check_table_refuses_test_tier_lines_past_the_bound() {
    let dir = scratch();
    let vocab = dir.join("vocab.sh");
    fs::write(
        &vocab,
        "case $1 in fields) printf 'test-tier (keyed): unit suite\\nresult: pass fail skipped\\nbound test-tier: 3\\n' ;; *) cat >/dev/null ;; esac\n",
    )
    .unwrap();
    let pr = b"<!-- check-table -->\n| Requirement | Test tier | Result | Evidence |\n| --- | --- | --- | --- |\n| R1 | unit | pass | tests/x.sh::t@abcdef1 |\n";
    let ticket = |n: usize| {
        let mut t = b"Covers: R1\n".to_vec();
        for _ in 0..n {
            t.extend_from_slice(b"Test-tier: R1 unit\n");
        }
        t
    };
    let v = vocab.to_str().unwrap().as_bytes();
    assert_eq!(check_table::judge(v, pr, &ticket(3), None).ok(), Some(Vec::new()));
    assert_eq!(check_table::judge(v, pr, &ticket(4), None).err(), Some(2));
}

// T-210: with the PR's changed paths, a body with no table is judged against
// the diff — records-only is exit 3, anything else owes a row per covered id.
#[test]
fn check_table_judges_a_no_table_body_against_the_diff() {
    let dir = scratch();
    let vocab = dir.join("vocab.sh");
    fs::write(
        &vocab,
        "case $1 in fields) printf 'test-tier (keyed): unit suite\\nresult: pass fail skipped\\n' ;; *) cat >/dev/null ;; esac\n",
    )
    .unwrap();
    let v = vocab.to_str().unwrap().as_bytes();
    let pr = b"No table here.\n";
    let tk = b"Covers: R1, R2\n";
    let records = b".factory/items/T-1/ticket.md\n.factory/inbox/I-2.md\n";
    assert_eq!(check_table::judge(v, pr, tk, Some(records)).err(), Some(3));
    let code = b".factory/items/T-1/ticket.md\nscripts/x.sh\n";
    assert_eq!(check_table::judge(v, pr, tk, Some(code)).ok(), Some(b"missing-row: R1\nmissing-row: R2\n".to_vec()));
    assert_eq!(check_table::judge(v, pr, tk, Some(b".factory/project.yaml\n")).ok().map(|o| o.is_empty()), Some(false));
    assert_eq!(check_table::judge(v, pr, tk, Some(b"")).ok().map(|o| o.is_empty()), Some(false));
    assert_eq!(check_table::judge(v, pr, b"Covers: none (release)\n", Some(code)).err(), Some(3));
    assert_eq!(check_table::judge(v, pr, tk, None).err(), Some(3));
    for (p, want) in [
        (&b".factory/items/T-1/ticket.md"[..], true),
        (b".factory/items/T-1/ticket.md\r\n", true),
        (b"docs/.factory/items/x.md\n", false),
        (b".factoryx/items/x.md\n", false),
        (b".factory/items/\n", false),
        (b"\n", false),
        (b"", false),
    ] {
        assert_eq!(check_table::records_only(p), want, "{}", String::from_utf8_lossy(p));
    }
}

// T-213 (the kit's ADR-0059): a release the carried history lacks is named by
// why it is missing. From v1.0.0 on, the build's checkout held no tag for it;
// before v1.0.0 no tag would give it, so the old wording stands and names no tag.
#[test]
fn a_missing_release_names_why_it_is_missing() {
    let tagged = migrate::missing_release(&[1, 2, 0]);
    assert!(tagged.contains("held no tag v1.2.0"), "{tagged}");
    assert!(tagged.contains("cargo install") && tagged.contains("install.sh"), "{tagged}");
    assert!(tagged.contains("nothing changed"), "{tagged}");

    let before = migrate::missing_release(&[0, 127, 0]);
    assert_eq!(
        before,
        "this program carries no copy of v0.127.0's shared layer, so it cannot check what the project edited — nothing changed"
    );
}

// T-230: arguments that are all UTF-8 are read as text, unchanged.
#[test]
fn text_args_returns_every_argument_when_all_are_utf8() {
    let ok: Vec<OsString> = vec!["gate".into(), "check".into()];
    assert_eq!(text_args(&ok), Ok(vec!["gate".to_string(), "check".to_string()]));
    assert_eq!(text_args(&[]), Ok(vec![]));
}

// T-230: the first argument that is not UTF-8 is named by its 1-based
// position, never replaced lossily.
#[test]
fn text_args_names_the_first_non_utf8_position() {
    use std::os::unix::ffi::OsStringExt;
    let bad = |b: &[u8]| OsString::from_vec(b.to_vec());
    let args = vec!["trace".into(), bad(b"x\xffy"), bad(b"\xfe")];
    assert_eq!(text_args(&args), Err(2));
    assert_eq!(text_args(&[bad(b"\xff")]), Err(1));
}

// port/R3 (T-116): the policy reader's judging set, by place and suffix.
#[test]
fn the_judging_set_is_matched_by_whole_path() {
    use crate::policy_reader::{in_fixed, plain_path, ticket_file};
    for p in ["scripts/risk.config.sh", "scripts/guards.config.sh", ".githooks/pre-push", ".github/workflows/ci.yml",
        ".factory/project.yaml", ".factory/items/T-1/ticket.md", "scripts/docs-conformance/config.mjs"] {
        assert!(in_fixed(p.as_bytes()), "{p} is judged");
    }
    for p in ["docs/guards.config.sh", "scripts/x/a.config.sh", ".githooks/a/b", ".factory/items/ticket.md",
        ".factory/items/a/b/ticket.md", "./scripts/risk.config.sh", "scripts//risk.config.sh", "scripts/"] {
        assert!(!in_fixed(p.as_bytes()), "{p} is not judged");
    }
    assert!(!plain_path(b"") && !plain_path(b"/etc/passwd") && !plain_path(b"a/../b") && plain_path(b"a/b"));
    assert!(ticket_file(b".factory/items/T-9/ticket.md") && !ticket_file(b".factory/items//ticket.md"));
}

// policy/R10 (T-116): a ticket's approval record is the `tests:` key and the lines under it.
#[test]
fn the_approval_record_is_the_tests_key_and_its_indented_lines() {
    use crate::policy_reader::approval_record;
    let t = b"---\nid: T-1\ntests:\n  commit: \"a\"\n  by: \"op\"\nstage: build\n---\ntests: not front matter\n";
    assert_eq!(approval_record(t), b"tests:\n  commit: \"a\"\n  by: \"op\"".to_vec());
    assert_eq!(approval_record(b"---\nid: T-1\n---\n"), b"".to_vec());
    assert_eq!(approval_record(b"id: T-1\ntests:\n  x\n"), b"".to_vec());
}

// port/R3 (T-116): a manifest value is bare or quoted, a comment allowed, a real date or unset.
#[test]
fn a_manifest_value_is_a_real_date_or_unset() {
    use crate::policy_reader::{date_ok, manifest_value, percent};
    let k = b"acceptance_tests_since";
    assert_eq!(manifest_value(b"acceptance_tests_since: 2026-11-01\n", k), Some(b"2026-11-01".to_vec()));
    assert_eq!(manifest_value(b"acceptance_tests_since: \"2026-11-01\" # since\n", k), Some(b"2026-11-01".to_vec()));
    assert_eq!(manifest_value(b"acceptance_tests_since:\n", k), Some(Vec::new()));
    assert_eq!(manifest_value(b"name: x\n", k), Some(Vec::new()));
    assert_eq!(manifest_value(b"acceptance_tests_since: 2026-02-30\n", k), None);
    assert_eq!(manifest_value(b"acceptance_tests_since: 2026-11-01\nacceptance_tests_since: 2026-11-01\n", k), None);
    assert!(date_ok(b"2024-02-29") && !date_ok(b"2023-02-29") && !date_ok(b"2026-13-01") && !date_ok(b"2026-1-01"));
    assert!(percent(b"0") && percent(b"80") && percent(b"100") && !percent(b"08") && !percent(b"120") && !percent(b""));
}

// port/R3 (T-116): what the stamp reader lifts, and how it folds a key.
#[test]
fn a_stamp_line_is_a_bare_key_folded_as_the_checker_folds_it() {
    use crate::stamp::{declared, is_stamp_line, key_of, vocabulary_said};
    for l in ["Tier: x", "  tier : x", "Risk_Confidence: high", "Test tier: a suite", "ACCEPT-TEST: a b", "risk: low"] {
        assert!(is_stamp_line(l.as_bytes(), false), "{l} is lifted");
    }
    for l in ["- Tier: x", "**Tier:** x", "Tiers: x", "Label: none", "risk-_confidence: x"] {
        assert!(!is_stamp_line(l.as_bytes(), false), "{l} is not lifted");
    }
    assert!(is_stamp_line(b"Label: none", true));
    // Only the stamp lines leave the body: prose, a wrapped line and a CR never reach the checker.
    let body = b"Run `rm -rf /` now.\r\n- Tier: planner\nTier: implementer\r\nprose Tier: x\nConfidence: high\0Domain: code\n";
    assert_eq!(crate::stamp::lift(body, false), vec![b"Tier: implementer".to_vec(), b"Confidence: high".to_vec(), b"Domain: code".to_vec()]);
    assert_eq!(key_of(b"  Test _ Tier : x"), b"test-tier".to_vec());
    let fields = b"tier: planner implementer\ndomain (open): code\ntest-tier (keyed): unit suite\ntargets (query):\nclass (open): \n";
    assert!(declared(fields, b"tier") && declared(fields, b"targets") && !declared(fields, b"confidence"));
    assert_eq!(vocabulary_said(fields, b"tier"), b"planner implementer".to_vec());
    assert_eq!(vocabulary_said(fields, b"test-tier"), b"a requirement id, then one of unit suite".to_vec());
    assert_eq!(vocabulary_said(fields, b"class"), b"".to_vec());
}

/// Run directly, with no forward naming the kit, `stamp` refuses with exit 2
/// and never runs a `scripts/vocab.sh` or `scripts/requirement.lib.sh` planted
/// in the current directory (re-review M-6 on PR #1153). The refusal is taken
/// in a child copy of this test binary, so the change of directory is its own.
#[test]
fn stamp_run_directly_never_runs_a_planted_checker() {
    if std::env::var_os("STAMP_PLANTED_CHILD").is_some() {
        std::process::exit(i32::from(crate::stamp::run(&[std::ffi::OsString::from("331")])));
    }
    let dir = std::env::temp_dir().join(format!("stamp-planted.{}", std::process::id()));
    let scripts = dir.join("scripts");
    std::fs::create_dir_all(&scripts).unwrap();
    let ran = dir.join("ran");
    for f in ["vocab.sh", "requirement.lib.sh", "stamp.sh"] {
        std::fs::write(scripts.join(f), format!("echo {f} >>'{}'\n", ran.display())).unwrap();
    }
    for unset in [true, false] {
        let mut c = std::process::Command::new(std::env::current_exe().unwrap());
        c.args(["tests::stamp_run_directly_never_runs_a_planted_checker", "--exact", "--nocapture"])
            .current_dir(&dir)
            .env("STAMP_PLANTED_CHILD", "1");
        if unset {
            c.env_remove("AGENTIC_SDLC_SCRIPT");
        } else {
            c.env("AGENTIC_SDLC_SCRIPT", "");
        }
        let o = c.output().unwrap();
        let err = String::from_utf8_lossy(&o.stderr);
        assert_eq!(o.status.code(), Some(2), "stderr: {err}");
        assert!(err.contains("x stamp: run it through scripts/stamp.sh"), "stderr: {err}");
    }
    assert!(!ran.exists(), "a planted script ran: {}", std::fs::read_to_string(&ran).unwrap_or_default());
    std::fs::remove_dir_all(&dir).unwrap();
}

/// A child copy of this test binary, run in `dir` with `env`, running one test
/// by name: its exit code, stdout and stderr.
fn child_test(name: &str, dir: &std::path::Path, env: &[(&str, &str)]) -> (Option<i32>, String, String) {
    let mut c = std::process::Command::new(std::env::current_exe().unwrap());
    c.args([name, "--exact", "--nocapture", "--test-threads=1"]).current_dir(dir).env_remove("POLICY_BASE");
    for (k, v) in env {
        c.env(k, v);
    }
    let o = c.output().unwrap();
    (o.status.code(), String::from_utf8_lossy(&o.stdout).into_owned(), String::from_utf8_lossy(&o.stderr).into_owned())
}

/// `policy value <name> --base ''` reads the working tree, as the sh tool's
/// `[ -z "$ref" ]` did, and a manifest that is no readable file there fails
/// closed `unreadable` (re-review M-3 on PR #1153).
#[test]
fn policy_value_with_an_empty_base_reads_the_working_tree() {
    if std::env::var_os("POLICY_VALUE_CHILD").is_some() {
        let a: Vec<std::ffi::OsString> = ["value", "acceptance-tests-since", "--base", ""].iter().map(Into::into).collect();
        std::process::exit(i32::from(crate::policy_reader::run(&a)));
    }
    let dir = std::env::temp_dir().join(format!("policy-value.{}", std::process::id()));
    std::fs::create_dir_all(dir.join(".factory")).unwrap();
    assert!(std::process::Command::new("git").args(["init", "-q"]).current_dir(&dir).status().unwrap().success());
    let name = "tests::policy_value_with_an_empty_base_reads_the_working_tree";
    std::fs::write(dir.join(".factory/project.yaml"), "acceptance_tests_since: 2026-01-02\n").unwrap();
    let (code, out, err) = child_test(name, &dir, &[("POLICY_VALUE_CHILD", "1")]);
    assert_eq!(code, Some(0), "stderr: {err}");
    assert!(out.contains("acceptance-tests-since 2026-01-02\n"), "stdout: {out}");
    std::fs::remove_file(dir.join(".factory/project.yaml")).unwrap();
    std::fs::create_dir(dir.join(".factory/project.yaml")).unwrap();
    let (code, out, _) = child_test(name, &dir, &[("POLICY_VALUE_CHILD", "1")]);
    assert_eq!(code, Some(3));
    assert!(out.contains("fail-closed unreadable .factory/project.yaml\n"), "stdout: {out}");
    std::fs::remove_dir_all(&dir).unwrap();
}

/// HUP, INT or TERM while the policy reader holds a temporary copy removes
/// it and exits 130, as the sh tool's traps did (re-review M-4 on PR #1153).
#[test]
fn a_signal_removes_the_policy_readers_copy_and_exits_130() {
    extern "C" {
        fn raise(sig: std::ffi::c_int) -> std::ffi::c_int;
    }
    if let Some(tmp) = std::env::var_os("POLICY_SIGNAL_CHILD") {
        use std::os::unix::ffi::OsStrExt;
        crate::policy_reader::track(Some(tmp.as_bytes()));
        let sig: i32 = std::env::var("POLICY_SIGNAL").unwrap().parse().unwrap();
        // SAFETY: raise(3) with a plain signal number.
        unsafe { raise(sig) };
        std::process::exit(0);
    }
    let dir = std::env::temp_dir().join(format!("policy-signal.{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    for sig in ["1", "2", "15"] {
        let tmp = dir.join(".tmp.copy");
        std::fs::write(&tmp, "x").unwrap();
        let t = tmp.to_str().unwrap();
        let (code, _, err) =
            child_test("tests::a_signal_removes_the_policy_readers_copy_and_exits_130", &dir, &[("POLICY_SIGNAL_CHILD", t), ("POLICY_SIGNAL", sig)]);
        assert_eq!(code, Some(130), "signal {sig}, stderr: {err}");
        assert!(!tmp.exists(), "signal {sig}: the copy was left behind");
    }
    std::fs::remove_dir_all(&dir).unwrap();
}

/// The acceptance guard reads a ticket's front matter as the sh tool's awk
/// did: the approval record nested under `tests:`, quoted and bare scalars
/// with a trailing comment, a record written twice as bad, and the stamp
/// lines of the body only (T-118).
#[test]
fn a_ticket_is_read_as_the_acceptance_guards_awk_read_it() {
    use crate::acceptance::parse;
    let t = parse(b"---\r\nid: T-1\r\nstage: build # now\r\ncreated: \"2026-11-02\"\r\ntests:\r\n  commit: \"abc123\"\r\n  by: 'op'\r\n  at: 2026-11-03\r\n---\r\n\r\nCovers: a/R1\r\nTest tier: a/R1 suite\r\naccept_test: a/R1 t.sh::x\r\nNot: me\r\n");
    assert_eq!(t.stage, b"build");
    assert_eq!(t.created, b"2026-11-02");
    assert_eq!(t.rec, "yes");
    assert_eq!((t.commit.as_slice(), t.by.as_slice(), t.at.as_slice()), (&b"abc123"[..], &b"op"[..], &b"2026-11-03"[..]));
    assert_eq!(t.lines, vec![b"Covers: a/R1".to_vec(), b"Test tier: a/R1 suite".to_vec(), b"accept_test: a/R1 t.sh::x".to_vec()]);
}

/// A flow-style `tests:` record, or one written twice, reads `bad`; an empty
/// one reads `none`, as the awk reader judged them (T-118).
#[test]
fn a_tests_record_the_awk_reader_refused_reads_bad() {
    use crate::acceptance::parse;
    assert_eq!(parse(b"---\ntests: {commit: x}\n---\n").rec, "bad");
    assert_eq!(parse(b"---\ntests:\n  commit: a\ntests:\n  by: b\n---\n").rec, "bad");
    assert_eq!(parse(b"---\ntests:\n---\n").rec, "none");
}

/// With no front matter, the ticket's first line is its body's (T-118).
#[test]
fn a_ticket_with_no_front_matter_is_all_body() {
    assert_eq!(crate::acceptance::parse(b"Covers: a/R1\n").lines, vec![b"Covers: a/R1".to_vec()]);
}

/// A ticket id is held to the charset that keeps its path inside
/// `.factory/items/` (T-118).
#[test]
fn a_ticket_id_is_held_to_the_path_safe_charset() {
    use crate::acceptance::ticket_id_ok;
    assert!(ticket_id_ok(b"T-1.a_b"));
    assert!(!ticket_id_ok(b".."));
    assert!(!ticket_id_ok(b"a/b"));
}

/// A stamp line's value is trimmed of `[[:space:]]`, a trailing CR included,
/// as the sh did (T-118).
#[test]
fn a_stamp_values_blanks_and_cr_are_trimmed() {
    assert_eq!(crate::acceptance::value_of(b"Accept-test:  a/R1 x \r"), b"a/R1 x");
}

/// The acceptance guard folds a stamp line's key over `[ \t_]` only, as its
/// awk did — a form feed or a trailing CR leaves the key unmatched — where
/// the stamp reader's `key_of` folds all of `[[:space:]]`. The difference is
/// the sh tool's, kept on purpose (PR #1157, H-2).
#[test]
fn the_acceptance_guard_folds_a_key_over_blanks_only_as_its_awk_did() {
    use crate::acceptance::folded_key;
    use crate::stamp::key_of;
    assert_eq!(folded_key(b"Accept\ttest: a/R1 x"), b"accept-test");
    assert_eq!(folded_key(b"Accept\x0ctest: a/R1 y"), b"accept\x0ctest");
    assert_eq!(folded_key(b"Accept_test\r: a/R1 z"), b"accept-test\r");
    assert_eq!(key_of(b"Accept\x0ctest: a/R1 y"), b"accept-test");
    assert_eq!(key_of(b"Accept_test\r: a/R1 z"), b"accept-test");
}

/// The four guards read their arguments as bytes, as the other wave-1
/// forwards do: a non-UTF-8 argument reaches the tool, unrefused (T-230,
/// T-118). Run directly, each then refuses for want of a forward, exit 2.
#[test]
fn the_guards_take_a_non_utf8_argument_as_bytes() {
    use std::os::unix::ffi::OsStringExt;
    let bad = std::ffi::OsString::from_vec(vec![b'x', 0xff]);
    if let Some(name) = std::env::var_os("GUARD_BYTES_CHILD") {
        let code = crate::run_bytes(name.to_str().unwrap(), &[bad]).map_or(99, i32::from);
        std::process::exit(code);
    }
    // Run in a child with no forward named, so the check holds whatever the
    // caller's environment carries.
    let child = |name: &str| {
        std::process::Command::new(std::env::current_exe().unwrap())
            .args(["tests::the_guards_take_a_non_utf8_argument_as_bytes", "--exact", "--nocapture"])
            .env("GUARD_BYTES_CHILD", name)
            .env_remove("AGENTIC_SDLC_SCRIPT")
            .output()
            .unwrap()
    };
    for name in ["acceptance-guard", "tdd-pairing-guard", "tdd-pairing-guard-ci", "behavior-delta"] {
        let o = child(name);
        let err = String::from_utf8_lossy(&o.stderr);
        assert_eq!(o.status.code(), Some(2), "{name} stderr: {err}");
        assert!(!err.contains("not valid UTF-8"), "{name} stderr: {err}");
    }
    assert_eq!(child("version").status.code(), Some(99), "version is no byte-for-byte command");
}

/// behavior-delta reads a subject's Conventional Commit type as its sed did.
#[test]
fn a_commit_type_is_read_as_the_sed_expression_read_it() {
    use crate::behavior_delta::commit_type;
    assert_eq!(commit_type(b"refactor(api): tidy"), b"refactor");
    assert_eq!(commit_type(b"refactor!: drop"), b"refactor");
    assert_eq!(commit_type(b"style(tests)!:\tx"), b"style");
    assert_eq!(commit_type(b"Refactor everything"), b"");
    assert_eq!(commit_type(b"refactor:nospace"), b"");
    assert_eq!(commit_type(b"refactor(open: x"), b"");
}

/// Run directly with no forward naming the kit, each guard refuses with exit
/// 2 and never runs a policy reader planted under the current directory (the
/// session ruling carried from T-116's M-6).
#[test]
fn a_guard_run_directly_never_runs_a_planted_reader() {
    if let Some(which) = std::env::var_os("GUARD_PLANTED_CHILD") {
        let a: Vec<std::ffi::OsString> = ["check", "HEAD", "HEAD"].iter().map(std::ffi::OsString::from).collect();
        let code = match which.to_str() {
            Some("acceptance") => crate::acceptance::run(&a),
            Some("pairing") => crate::guards::pairing_run(&a[1..]),
            Some("ci") => crate::guards::ci_run(&[]),
            _ => crate::behavior_delta::run(&[]),
        };
        std::process::exit(i32::from(code));
    }
    let dir = std::env::temp_dir().join(format!("guard-planted.{}", std::process::id()));
    let scripts = dir.join("scripts");
    std::fs::create_dir_all(&scripts).unwrap();
    let ran = dir.join("ran");
    for f in ["policy.sh", "vocab.sh", "requirement.lib.sh"] {
        std::fs::write(scripts.join(f), format!("echo {f} >>'{}'\n", ran.display())).unwrap();
    }
    for which in ["acceptance", "pairing", "ci", "delta"] {
        let o = std::process::Command::new(std::env::current_exe().unwrap())
            .args(["tests::a_guard_run_directly_never_runs_a_planted_reader", "--exact", "--nocapture"])
            .current_dir(&dir)
            .env("GUARD_PLANTED_CHILD", which)
            .env("POLICY_BASE", "HEAD")
            .env_remove("AGENTIC_SDLC_SCRIPT")
            .output()
            .unwrap();
        let err = String::from_utf8_lossy(&o.stderr);
        assert_eq!(o.status.code(), Some(2), "{which} stderr: {err}");
        assert!(err.contains("AGENTIC_SDLC_SCRIPT names no kit"), "{which} stderr: {err}");
    }
    assert!(!ran.exists(), "a planted script ran: {}", std::fs::read_to_string(&ran).unwrap_or_default());
    std::fs::remove_dir_all(&dir).unwrap();
}

/// Run directly with no forward naming the kit, the risk rule, the ruling
/// recorder, the forge broker and the lens slicer refuse with exit 2 and never run a sibling
/// tool planted under the current directory: the PR they judge would otherwise
/// choose what its judge reads (T-120, review finding M-6; T-123; T-122).
#[test]
fn a_judge_run_directly_never_runs_a_planted_sibling() {
    if let Some(which) = std::env::var_os("JUDGE_PLANTED_CHILD") {
        let a: Vec<std::ffi::OsString> = match which.to_str() {
            Some("risk") => ["HEAD", "HEAD", "--pr", "1"].iter().map(std::ffi::OsString::from).collect(),
            Some("land.kit") => ["1"].iter().map(std::ffi::OsString::from).collect(),
            Some("forge-broker-kit") => ["1", "report.md", "--validate"].iter().map(std::ffi::OsString::from).collect(),
            Some("lens-slice") => ["HEAD", "slices"].iter().map(std::ffi::OsString::from).collect(),
            _ => ["1", "--unruled", "--head", "HEAD"].iter().map(std::ffi::OsString::from).collect(),
        };
        let code = match which.to_str() {
            Some("risk") => crate::risk::run(&a),
            Some("land.kit") => crate::land::run(&a),
            Some("forge-broker-kit") => crate::forge_broker::run(&a),
            Some("lens-slice") => crate::lens_slice::run(&a),
            _ => crate::ruling::run(&a),
        };
        std::process::exit(i32::from(code));
    }
    let dir = std::env::temp_dir().join(format!("judge-planted.{}", std::process::id()));
    let scripts = dir.join("scripts");
    std::fs::create_dir_all(&scripts).unwrap();
    let ran = dir.join("ran");
    for f in ["policy.sh", "trace.sh", "stamp.sh", "lens-slice.sh", "vocab.sh", "ruling.sh"] {
        std::fs::write(scripts.join(f), format!("echo {f} >>'{}'\n", ran.display())).unwrap();
    }
    for which in ["risk", "ruling", "land.kit", "forge-broker-kit", "lens-slice"] {
        let o = std::process::Command::new(std::env::current_exe().unwrap())
            .args(["tests::a_judge_run_directly_never_runs_a_planted_sibling", "--exact", "--nocapture"])
            .current_dir(&dir)
            .env("JUDGE_PLANTED_CHILD", which)
            .env_remove("AGENTIC_SDLC_SCRIPT")
            .output()
            .unwrap();
        let err = String::from_utf8_lossy(&o.stderr);
        assert_eq!(o.status.code(), Some(2), "{which} stderr: {err}");
        assert!(err.contains("AGENTIC_SDLC_SCRIPT names no kit"), "{which} stderr: {err}");
    }
    assert!(!ran.exists(), "a planted script ran: {}", std::fs::read_to_string(&ran).unwrap_or_default());
    std::fs::remove_dir_all(&dir).unwrap();
}

/// A new repository in `dir` with all it holds in one commit.
fn commit_all(dir: &std::path::Path) {
    for args in [&["init", "-q"][..], &["add", "-A"], &["commit", "-q", "-m", "chore: base"]] {
        let git = std::process::Command::new("git")
            .args(["-c", "user.name=x", "-c", "user.email=x@example.invalid", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"])
            .args(args)
            .current_dir(dir)
            .status();
        assert!(git.unwrap().success(), "git {args:?}");
    }
}

/// With `POLICY_BASE` set and no guards library beside the slicer there is no
/// base read, so it fails closed: exit 3, the whole diff for every lens, never
/// the working tree's policy (ADR-0039, T-122).
#[test]
fn a_base_read_without_the_guards_library_hands_every_lens_the_whole_diff() {
    if std::env::var_os("LENS_NO_LIB_CHILD").is_some() {
        std::process::exit(i32::from(crate::lens_slice::run(&["HEAD~1".into(), "slices".into()])));
    }
    let dir = scratch();
    std::fs::write(dir.join("lens-slice.config.sh"), "LENS_SLICE_RULES='security ^docs/'\n").unwrap();
    commit_all(&dir);
    std::fs::write(dir.join("code.txt"), "new\n").unwrap();
    commit_all(&dir);
    let script = dir.join("lens-slice.sh");
    let env = [("LENS_NO_LIB_CHILD", "1"), ("AGENTIC_SDLC_SCRIPT", script.to_str().unwrap()), ("LENS_SLICE_CONFIG", ""), ("POLICY_BASE", "HEAD")];
    let (code, _, err) = child_test("tests::a_base_read_without_the_guards_library_hands_every_lens_the_whole_diff", &dir, &env);
    assert_eq!(code, Some(3), "stderr: {err}");
    assert!(err.contains("guards.lib.sh, the base read, is missing beside the slicer."), "stderr: {err}");
    let slice = |lens: &str| std::fs::read_to_string(dir.join(format!("slices/{lens}.diff"))).unwrap();
    assert!(slice("behavior").contains("+++ b/code.txt"), "{}", slice("behavior"));
    assert_eq!(slice("security"), slice("behavior"));
    std::fs::remove_dir_all(&dir).unwrap();
}

/// A lens-slice policy that is not plain assignments is refused with exit 78
/// and nothing written, given by an override (docs/specs/port.md, ruling 8;
/// T-122).
#[test]
fn a_lens_slice_policy_that_runs_a_command_is_refused_unsliced() {
    if std::env::var_os("LENS_REFUSED_CHILD").is_some() {
        std::process::exit(i32::from(crate::lens_slice::run(&["HEAD".into(), "slices".into()])));
    }
    let dir = scratch();
    let policy = dir.join("policy.sh");
    std::fs::write(&policy, "LENS_SLICE_RULES='security ^docs/'\ntouch ran\n").unwrap();
    let script = dir.join("lens-slice.sh");
    let env = [("LENS_REFUSED_CHILD", "1"), ("AGENTIC_SDLC_SCRIPT", script.to_str().unwrap()), ("LENS_SLICE_CONFIG", policy.to_str().unwrap())];
    let (code, _, err) = child_test("tests::a_lens_slice_policy_that_runs_a_command_is_refused_unsliced", &dir, &env);
    assert_eq!(code, Some(78), "stderr: {err}");
    assert!(err.contains("policy.sh:2: not a comment"), "stderr: {err}");
    assert!(!dir.join("slices").exists() && !dir.join("ran").exists());
    std::fs::remove_dir_all(&dir).unwrap();
}

/// The guards library's forwards print what the sh functions left in the
/// caller's variables, and answer with their statuses (T-122).
#[test]
fn the_guards_library_prints_the_values_its_functions_set() {
    if let Some(which) = std::env::var_os("GUARDS_LIB_CHILD") {
        let args: &[&str] = match which.to_str() {
            Some("load") => &["guards_load_config"],
            Some("no-base") => &["guards_load_policy", "."],
            Some("value") => &["policy_value", "guards.sh", "GUARD_TEST_RE"],
            Some("refused") => &["policy_value", "runs.sh", "GUARD_TEST_RE"],
            Some("outside") => &["policy_at_base", ".", "/nowhere", "guards.sh", "scripts/guards.config.sh"],
            Some("closed") => &["policy_at_base", ".", ".", "", "scripts/guards.config.sh"],
            _ => &["no_such_function"],
        };
        let args: Vec<std::ffi::OsString> = args.iter().map(std::ffi::OsString::from).collect();
        std::process::exit(i32::from(crate::guards::lib_run(&args)));
    }
    let dir = scratch();
    std::fs::write(dir.join("guards.sh"), "GUARD_SOURCE_RE='^src/'\nGUARD_TEST_RE='^tests/'\n").unwrap();
    std::fs::write(dir.join("runs.sh"), "GUARD_TEST_RE=$(cat x)\n").unwrap();
    for (which, code, said) in [
        ("load", 0, "GUARD_SOURCE_RE=^src/\0GUARD_TEST_RE=^tests/\0"),
        ("value", 0, "^tests/"),
        ("refused", 78, ""),
        ("outside", 1, ""),
        ("closed", 3, ""),
        ("no-base", 3, ""),
        ("usage", 2, ""),
    ] {
        let env = [("GUARDS_LIB_CHILD", which), ("GUARDS_CONFIG", "guards.sh"), ("POLICY_BASE", "HEAD")];
        let (got, out, err) = child_test("tests::the_guards_library_prints_the_values_its_functions_set", &dir, &env);
        assert_eq!(got, Some(code), "{which}: {err}");
        assert!(out.ends_with(said), "{which} stdout: {out:?}");
    }
    std::fs::remove_dir_all(&dir).unwrap();
}

/// With `POLICY_BASE` set the guards library's base reads answer from the
/// ref, never from the working tree's edited policy (ADR-0039, T-122).
#[test]
fn the_guards_library_reads_the_policy_at_the_base() {
    if let Some(which) = std::env::var_os("GUARDS_BASE_CHILD") {
        let args: &[&str] = match which.to_str() {
            Some("policy") => &["guards_load_policy", "scripts"],
            _ => &["policy_at_base", "scripts", ".", "", "scripts/guards.config.sh"],
        };
        let args: Vec<std::ffi::OsString> = args.iter().map(std::ffi::OsString::from).collect();
        std::process::exit(i32::from(crate::guards::lib_run(&args)));
    }
    let dir = scratch();
    std::fs::create_dir_all(dir.join("scripts")).unwrap();
    let policy = dir.join("scripts/guards.config.sh");
    std::fs::write(&policy, "GUARD_TEST_RE='^base/'\n").unwrap();
    // A stand-in reader: the real one is a forward to an installed program.
    std::fs::write(dir.join("scripts/policy.sh"), "git show \"$4:$2\" >copy && echo \"$PWD/copy\"\n").unwrap();
    commit_all(&dir);
    std::fs::write(&policy, "GUARD_TEST_RE='^edited/'\n").unwrap();
    let copy = format!("{}\n", dir.canonicalize().unwrap().join("copy").display());
    for (which, said) in [("policy", "GUARD_TEST_RE=^base/\0"), ("copy", copy.as_str())] {
        let env = [("GUARDS_BASE_CHILD", which), ("POLICY_BASE", "HEAD"), ("GUARDS_CONFIG", "")];
        let (code, out, err) = child_test("tests::the_guards_library_reads_the_policy_at_the_base", &dir, &env);
        assert_eq!(code, Some(0), "{which}: {err}");
        assert!(out.ends_with(said), "{which} stdout: {out:?}");
    }
    std::fs::remove_dir_all(&dir).unwrap();
}

/// The guards library's functions are child processes: one sees `POLICY_BASE`
/// when its caller exported it and not when it was only assigned, as the
/// library's header tells a script that sources it (T-122).
#[test]
fn the_guards_library_sees_only_what_its_caller_exports() {
    use std::os::unix::fs::PermissionsExt;
    let dir = scratch();
    let stub = dir.join("agentic-sdlc");
    std::fs::write(&stub, "#!/bin/sh\necho \"$* base=${POLICY_BASE-unset}\"\n").unwrap();
    std::fs::set_permissions(&stub, std::fs::Permissions::from_mode(0o755)).unwrap();
    let lib = concat!(env!("CARGO_MANIFEST_DIR"), "/scripts/guards.lib.sh");
    for (set, said) in [("POLICY_BASE=HEAD", "unset"), ("export POLICY_BASE=HEAD", "HEAD")] {
        let o = std::process::Command::new("sh")
            .args(["-c", &format!(". \"$1\"; {set}; guards_load_policy here"), "sh", lib])
            .env("PATH", format!("{}:{}", dir.display(), std::env::var("PATH").unwrap()))
            .env_remove("POLICY_BASE")
            .output()
            .unwrap();
        let out = String::from_utf8_lossy(&o.stdout);
        assert_eq!(out, format!("guards-lib guards_load_policy here base={said}\n"), "{set}: {}", String::from_utf8_lossy(&o.stderr));
    }
    std::fs::remove_dir_all(&dir).unwrap();
}

/// The program's sources without their unit tests, one text a file.
fn sources_outside_tests(dir: &Path) -> Vec<String> {
    let mut texts = Vec::new();
    for entry in fs::read_dir(dir).unwrap() {
        let at = entry.unwrap().path();
        if at.is_dir() && at.file_name() != Some("tests".as_ref()) {
            texts.extend(sources_outside_tests(&at));
        } else if at.extension() == Some("rs".as_ref()) {
            let text = fs::read_to_string(&at).unwrap();
            texts.push(text.split("#[cfg(test)]\nmod tests").next().unwrap().to_string());
        }
    }
    texts
}

/// The two dispatchers refuse a marker in the same words, and the cascade
/// finds an oracle line by the words it reads the command after: each is
/// declared once (T-261).
#[test]
fn what_the_dispatchers_share_is_declared_once() {
    let sources = sources_outside_tests(Path::new(concat!(env!("CARGO_MANIFEST_DIR"), "/src")));
    for words in ["a marker NAME must match", "is set twice", "the oracle: `"] {
        let declared: usize = sources.iter().map(|text| text.matches(words).count()).sum();
        assert_eq!(declared, 1, "{words}");
    }
}

/// The skill dispatcher's interface is its forward's header, whose command
/// lines name every option a match arm of its source reads, the cascade's and
/// the verifier's among them. `--set`, `--set-file` and `--dry-run` are read
/// by comparison, and not held here (T-261).
#[test]
fn the_skill_dispatchers_header_names_every_option_it_takes() {
    let source = include_str!("../skill_dispatch.rs");
    let taken: Vec<&str> = source
        .lines()
        .filter_map(|l| l.trim_start().strip_prefix("b\"--")?.split_once("\" =>"))
        .map(|(name, _)| name)
        .collect();
    for known in ["worktree", "rung-done", "deliver", "restart", "pr", "pr-body", "spawn-failed"] {
        assert!(taken.contains(&known), "--{known} is read from no match arm");
    }
    let header = include_str!("../../scripts/skill-dispatch.kit.sh");
    let (commands, _) = header.split_once("# WHY THIS EXISTS").unwrap();
    let named: Vec<&str> = commands.split(|c: char| c.is_whitespace() || "[]()|".contains(c)).filter_map(|w| w.strip_prefix("--")).collect();
    let unnamed: Vec<&str> = taken.into_iter().filter(|t| !named.contains(t)).collect();
    assert_eq!(unnamed, Vec::<&str>::new());
}
