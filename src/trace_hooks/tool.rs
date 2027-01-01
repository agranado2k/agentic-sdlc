//! `tool-pre` and `tool-post`: one tool call, one `tool.use` event, and the
//! pending marker that makes a denied call visible. A call the permission
//! system refuses fires its pre-tool hook and nothing after it, so the pre-tool
//! hook leaves a marker, the post-tool hook removes it, and the session's end
//! sweeps what is left into one `outcome=denied` each (#409).
//!
//! Both run on every call, so both stand behind TRACE_TOOLS. The payload's own
//! JSON is read by the Node reader beside the hooks, `tool-payload.mjs`, whose
//! header says what it stages; a payload is data, and only an id of the
//! adapter's class becomes a path or a join column.

use super::handed::{agent_transcript, prompt_of};
use super::usage::of_session;
use super::{expand, id_ok, or, reader, why_of, Fields, Hook, HARNESS};
use crate::requirement::{cat, is_file, join, lines, path};
use crate::sibling::Ran;
use crate::stamp::{on_path, Scratch};
use std::io::Write;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::OpenOptionsExt;

const READER: &str = "tool-payload";
/// An id or a tool name past this would push the event over the line cap.
const ID_MAX: usize = 256;

/// What both hooks start from: the payload read and the trace directory, or
/// none, the payload drained, when there is nothing to capture into.
fn opened(hook: Hook) -> Option<(Hook, Vec<u8>)> {
    let dir = Some(&hook).filter(|h| h.tools_on()).and_then(|h| h.dir(true));
    if dir.is_none() {
        let _ = std::io::copy(&mut std::io::stdin().lock(), &mut std::io::sink());
    }
    dir.map(|d| (hook.read(), d))
}

/// Owner-only scratch INSIDE the trace directory, so a tool's payload never
/// leaves the directory whose access the operator chose.
fn stage(dir: &[u8], name: &str) -> Option<Scratch> {
    let tmp = join(dir, "tmp");
    std::fs::create_dir_all(path(&tmp)).ok()?;
    Scratch::make_in(path(&tmp), name)
}

/// What the reader printed of a payload: one `key value` line per scalar.
struct Read(Ran);

impl Read {
    fn of(hook: &Hook, stage: &Scratch) -> Read {
        Read(reader(hook, "tool-payload.mjs", &[stage.0.as_os_str().as_bytes()], &hook.json))
    }
    fn get(&self, key: &str) -> Vec<u8> {
        let lead = format!("{key} ");
        lines(&self.0.out).into_iter().find_map(|l| l.strip_prefix(lead.as_bytes())).unwrap_or_default().to_vec()
    }
}

/// The PreToolUse hook: the call's marker. With no reader there is none, since
/// the post-tool hook could never remove it.
pub fn pre(hook: Hook) {
    let Some((hook, dir)) = opened(hook) else { return };
    if on_path("node").is_none() {
        return;
    }
    let Some(stage) = stage(&dir, "pre") else { return };
    let read = Read::of(&hook, &stage);
    let tool = read.get("tool");
    let marker = marker(&dir, &read.get("session"), &read.get("tool_use_id"));
    let (true, true, Some((at, file))) = (read.0.ok(), id_ok(&tool), marker) else { return };
    let head = std::fs::read(stage.0.join("head")).unwrap_or_default();
    let _ = std::fs::create_dir_all(path(&at));
    // Owner-only: the head is the command's own text.
    let open = std::fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(path(&file));
    let _ = open.and_then(|mut f| f.write_all(&cat(&[&tool, b"\n", &head, b"\n"])));
}

/// The PostToolUse and PostToolUseFailure hook: the call's one event.
pub fn post(hook: Hook) {
    let Some((mut hook, dir)) = opened(hook) else { return };
    let fail = |hook: &Hook, why: &[u8]| hook.emit(&[("kind", b"tool.use"), ("outcome", b"fail"), ("reason", why)], &[]);
    let Some(stage) = stage(&dir, "tool") else {
        return fail(&hook, b"no scratch could be staged inside the trace directory, so the tool payload had nowhere private to be read into, and nothing was stored");
    };
    if on_path("node").is_none() {
        return fail(&hook, "node is not on PATH, so the tool payload could not be read — one line of JSON whose values are arbitrary text needs a parser".as_bytes());
    }
    let read = Read::of(&hook, &stage);
    if !read.0.ok() {
        // The call returned, so it was not denied, whatever its payload.
        drop_marker(&dir, &hook.field("session_id"), &hook.field("tool_use_id"));
        return fail(&hook, or(&why_of(&read.0.err, READER), "the tool payload reader failed and said nothing"));
    }
    let (tool, call, sid) = (read.get("tool"), read.get("tool_use_id"), read.get("session"));
    // The run is the one handed to the agent the call belongs to: a subagent
    // handed none never borrows its session's.
    if let Some(own) = agent_transcript(&expand(read.get("transcript")), &read.get("agent")) {
        hook.run_handed(&prompt_of(&own));
    }
    drop_marker(&dir, &sid, &call);
    if let Some(why) = refused(&call, &tool) {
        return fail(&hook, why.as_bytes());
    }
    let failed = match &read.get("event")[..] {
        b"PostToolUse" => false,
        b"PostToolUseFailure" => true,
        _ => read.get("result_from") == b"error",
    };
    // Both payloads stored before the one event that names them.
    let blob = |name: &str| hook.trace(&[b"blob", stage.0.join(name).as_os_str().as_bytes()], false).text();
    let (input, result) = (blob("input"), blob("result"));
    if input.is_empty() || result.is_empty() {
        return fail(&hook, b"the trace's blob store could not take this tool call's payloads, so the event would have named blobs nobody can open");
    }
    let head = std::fs::read(stage.0.join("head")).unwrap_or_default();
    let outcome: &[u8] = if failed { b"fail" } else { b"ok" };
    let mut event = vec![("kind", &b"tool.use"[..]), HARNESS, ("outcome", outcome)];
    let why = read.get("error_first_line");
    if failed && !why.is_empty() {
        event.push(("reason", &why));
    }
    event.extend([("data.tool", &tool[..]), ("data.tool_use_id", &call), ("data.input_head", &head)]);
    event.extend([("data.input_blob", word(&input, 0)), ("data.result_blob", word(&result, 0)), ("data.result_bytes", word(&result, 1))]);
    let session = if sid.len() <= ID_MAX { of_session(&sid) } else { Fields::new() };
    hook.emit(&event, &session);
}

/// One word of the blob store's `<hash> <bytes>`.
fn word(said: &[u8], n: usize) -> &[u8] {
    said.split(|&c| c == b' ').nth(n).unwrap_or_default()
}

/// Why a call's join columns are refused; the value is never quoted.
fn refused(call: &[u8], tool: &[u8]) -> Option<&'static str> {
    if !id_ok(call) {
        Some("the payload named a tool_use_id that is not a plain identifier (letters, digits, dot, dash, underscore), and an id show could never match is not written")
    } else if call.len() > ID_MAX {
        Some("the payload named a tool_use_id longer than 256 characters, which would push the event past the trace's own cap and cost the whole line")
    } else if !id_ok(tool) {
        Some("the payload named a tool_name that is not a plain identifier, and a join column is not invented from it")
    } else if tool.len() > ID_MAX {
        Some("the payload named a tool_name longer than 256 characters, which would push the event past the trace's own cap and cost the whole line")
    } else {
        None
    }
}

/// Whether an id may name a marker's directory or file: the identifier class,
/// bounded, and no leading dot, which `.` and `..` have.
fn names_a_marker(id: &[u8]) -> bool {
    id_ok(id) && id.len() <= ID_MAX && id[0] != b'.'
}

/// A session's markers, one file per call it has not seen return.
fn markers(dir: &[u8], sid: &[u8]) -> Vec<u8> {
    cat(&[dir, b"/claude-code/", sid, b".pending"])
}

/// A call's marker, its directory and its file; none for an id that is no name.
fn marker(dir: &[u8], sid: &[u8], call: &[u8]) -> Option<(Vec<u8>, Vec<u8>)> {
    let at = (names_a_marker(sid) && names_a_marker(call)).then(|| markers(dir, sid))?;
    let file = cat(&[&at, b"/", call]);
    Some((at, file))
}

fn drop_marker(dir: &[u8], sid: &[u8], call: &[u8]) {
    if let Some((_, file)) = marker(dir, sid, call) {
        let _ = std::fs::remove_file(path(&file));
    }
}

/// One `tool.use outcome=denied` per marker the session left, then the markers
/// gone. They are TAKEN, the directory renamed aside first, and what an earlier
/// end took and never finished is swept here too.
pub fn sweep(hook: &Hook, dir: &[u8], sid: &[u8], shared: &Fields) {
    if !names_a_marker(sid) {
        return;
    }
    let at = markers(dir, sid);
    let _ = std::fs::rename(path(&at), path(&cat(&[&at, format!(".{}", std::process::id()).as_bytes()])));
    let taken = cat(&[sid, b".pending."]);
    for aside in listed(&join(dir, "claude-code")).into_iter().filter(|n| n.starts_with(&taken)) {
        let aside = cat(&[dir, b"/claude-code/", &aside]);
        if !path(&aside).is_dir() {
            continue;
        }
        for call in listed(&aside) {
            let file = cat(&[&aside, b"/", &call]);
            if names_a_marker(&call) && is_file(&file) {
                denied(hook, &call, &std::fs::read(path(&file)).unwrap_or_default(), shared);
            }
        }
        let _ = std::fs::remove_dir_all(path(&aside));
    }
}

/// One call's denial, from its marker: the tool, then the input's head.
fn denied(hook: &Hook, call: &[u8], marker: &[u8], shared: &Fields) {
    let held = lines(marker);
    let tool = held.first().copied().filter(|t| id_ok(t)).unwrap_or(b"unknown");
    let head = held.get(1).copied().unwrap_or_default();
    let why = "the call fired its pre-tool hook and no post-tool hook before the session ended: the permission system or a blocking hook refused it";
    let event = [("kind", &b"tool.use"[..]), HARNESS, ("outcome", b"denied"), ("data.tool", tool), ("data.tool_use_id", call), ("data.input_head", head), ("reason", why.as_bytes())];
    hook.emit(&event, shared);
}

/// A directory's names, sorted, the hidden ones left out.
fn listed(dir: &[u8]) -> Vec<Vec<u8>> {
    let entries = std::fs::read_dir(path(dir)).into_iter().flatten().filter_map(Result::ok);
    let mut names: Vec<Vec<u8>> = entries.map(|e| e.file_name().as_bytes().to_vec()).filter(|n| !n.starts_with(b".")).collect();
    names.sort();
    names
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_marker_is_named_by_ids_alone() {
        assert_eq!(marker(b"/t", b"s", b"toolu_1").unwrap().1, b"/t/claude-code/s.pending/toolu_1");
        for bad in [&b""[..], b".", b"..", b".hidden", b"../up", b"a b", &[b'x'; 257]] {
            assert!(marker(b"/t", b"s", bad).is_none() && marker(b"/t", bad, b"toolu_1").is_none());
        }
    }

    #[test]
    fn a_join_column_is_an_id_short_enough_for_the_line() {
        assert_eq!(refused(&[b'x'; 256], b"Bash"), None);
        assert!(refused(&[b'x'; 257], b"Bash").unwrap().contains("tool_use_id longer"));
        assert!(refused(b"toolu_1; rm x", b"Bash").unwrap().contains("tool_use_id that is not"));
        assert!(refused(b"toolu_1", b"Ba sh").unwrap().contains("tool_name that is not"));
        assert!(refused(b"toolu_1", &[b'x'; 257]).unwrap().contains("tool_name longer"));
    }
}
