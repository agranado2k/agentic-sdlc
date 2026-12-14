// The program's unit tests. The behaviours themselves are held from the
// outside by tests/program.test.sh, which drives the built program; these pin
// the pieces it is made of.

use super::*;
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
