//! `session-start` and `session-end`: a session begins and says who it is, and
//! ends with what it spent. The start also writes the pointer file a later
//! emit from this working tree reads the session back from, exports the
//! session into the file the agent harness sources, and says how far the root
//! checkout is behind main. Their files' headers hold the why.

use super::handed::{common_dir, prompt_of};
use super::tool::sweep;
use super::usage::of_session;
use super::{expand, fields, id_ok, or, whole_number, Fields, Hook, HARNESS};
use crate::guards::{print, say};
use crate::requirement::{cat, dirname, env_nonempty, join, path, toplevel};
use crate::sibling::{command, digits, find, run as ran, s};
use crate::trace::sh::{context_ok, pointer_of};
use std::io::Write;

const MAIN: &str = "HEAD..refs/remotes/origin/main";

/// The SessionStart hook.
pub fn start(hook: Hook) {
    // The ROOT checkout, the one the hooks run from, never a feature worktree.
    let root = common_dir(&hook.repo).map(|d| dirname(&d));
    let behind = root.as_deref().and_then(behind);
    if let (Some(n), Some(root)) = (&behind, &root) {
        warn_behind(&hook, n, root);
    }
    let sid = hook.field("session_id");
    let source = hook.field("source");
    // Exported into a file the agent harness sources, so a plain id or none.
    let model = Some(hook.field("model")).filter(|m| std::str::from_utf8(m).is_ok_and(context_ok)).unwrap_or_default();
    let transcript = expand(hook.field("transcript_path"));
    let trace = hook.dir(false);
    if let Some(why) = refused_session(&sid) {
        if trace.is_some() {
            let why = format!("{why} — this session has no identity in the trace");
            hook.emit(&[("kind", b"session.start"), ("outcome", b"fail"), ("reason", why.as_bytes())], &[]);
        }
        return;
    }
    if let Some(dir) = &trace {
        if source == b"resume" && left_open(&hook, &sid) {
            recover(hook.clone(), dir, &sid, &transcript);
        }
        let cwd = hook.field("cwd");
        let mut event = vec![("kind", &b"session.start"[..]), HARNESS];
        if !model.is_empty() {
            event.push(("model", &model));
        }
        event.extend([("data.source", &source[..]), ("data.cwd", &cwd), ("data.transcript", &transcript)]);
        if let Some(n) = &behind {
            event.extend([("data.behind", &n[..]), ("data.behind_of", b"root")]);
        }
        hook.emit(&event, &of_session(&sid));
        point_at(&hook, dir, &sid);
    }
    export(&sid, &model);
}

/// The SessionEnd hook: everything it does is the trace's.
pub fn end(mut hook: Hook) {
    let Some(dir) = hook.dir(false) else { return };
    let sid = hook.field("session_id");
    let why = hook.field("reason");
    let transcript = expand(hook.field("transcript_path"));
    // The run handed to the session is its own usage's and end's, and not the
    // denials', which are calls of an agent the marker does not name.
    let unhanded = hook.clone();
    hook.run_handed(&prompt_of(&transcript));
    let session = of_session(&sid);
    hook.session_usage(&sid, &transcript, &session);
    sweep(&unhanded, &dir, &sid, &session);
    let why = cat(&[b"the agent harness ended the session (", or(&why, "reason unstated"), b")"]);
    close(&hook, &dir, &sid, &why, session);
}

/// One `session.end`, the phantom stops since the last one on it (#410).
fn close(hook: &Hook, dir: &[u8], sid: &[u8], why: &[u8], mut shared: Fields) {
    if let Some(n) = take_phantoms(dir, sid) {
        shared.extend(fields(&[("data.phantoms", n.to_string().as_bytes())]));
    }
    hook.emit(&[("kind", b"session.end"), HARNESS, ("reason", why)], &shared);
}

/// Why a payload's session id names no session; the value is never quoted.
fn refused_session(sid: &[u8]) -> Option<&'static str> {
    if sid.is_empty() {
        return Some("the SessionStart payload named no session_id");
    }
    (!id_ok(sid)).then_some("the SessionStart payload named a session_id that is not a plain identifier (letters, digits, dot, dash, underscore), and it is refused rather than written into a file the agent harness sources")
}

/// Whether the trace's last word on a session is a start: a run killed before
/// its end.
fn left_open(hook: &Hook, sid: &[u8]) -> bool {
    let said = hook.trace(&[b"show", &cat(&[b"session:", sid])], false).text();
    let started = |l: &[u8]| {
        let has = |kind: &[u8]| find(l, kind).is_some();
        if has(br#""kind":"session.start""#) {
            return Some(true);
        }
        has(br#""kind":"session.end""#).then_some(false)
    };
    said.split(|&c| c == b'\n').rev().find_map(started).unwrap_or(false)
}

/// What the end a killed run never had would have recorded (#632). The pending
/// markers wait for the next real end: a call the kill cut off was not denied.
fn recover(mut hook: Hook, dir: &[u8], sid: &[u8], transcript: &[u8]) {
    hook.run_handed(&prompt_of(transcript));
    let mut shared = of_session(sid);
    shared.extend(fields(&[("data.recovered", b"resume")]));
    hook.session_usage(sid, transcript, &shared);
    let why = "the run before this resume ended without the agent harness firing SessionEnd (killed or restarted); recorded at the resume";
    close(&hook, dir, sid, why.as_bytes(), shared);
}

/// The pointer file of this working tree, so an emit no hook sees still
/// carries the session.
fn point_at(hook: &Hook, dir: &[u8], sid: &[u8]) {
    let top = toplevel(Some(&hook.repo)).filter(|t| !t.is_empty()).unwrap_or_else(|| hook.repo.clone());
    let Some((_, file)) = pointer_of(&s(dir), &s(&top)) else { return };
    let _ = std::fs::create_dir_all(path(&join(dir, "current")));
    let _ = std::fs::write(file, cat(&[sid, b"\n"]));
}

/// The session's identity appended to the file the agent harness sources for
/// every later tool call; `sid` and `model` are plain ids by here.
fn export(sid: &[u8], model: &[u8]) {
    let Some(file) = env_nonempty("CLAUDE_ENV_FILE") else { return };
    let mut text = cat(&[b"export TRACE_SESSION='", sid, b"'\nexport TRACE_HARNESS='", HARNESS.1, b"'\n"]);
    if !model.is_empty() {
        text.extend(cat(&[b"export TRACE_MODEL='", model, b"'\n"]));
    }
    if let Err(e) = append(&file, &text) {
        say(&[b"! session-start: cannot append to CLAUDE_ENV_FILE ", &file, format!(": {e}").as_bytes()]);
    }
}

/// One short write at a file's end.
fn append(file: &[u8], text: &[u8]) -> std::io::Result<()> {
    std::fs::OpenOptions::new().create(true).append(true).open(path(file))?.write_all(text)
}

/// How many commits the last FETCHED origin/main holds that the checkout's
/// HEAD does not. Never the network: a partial clone fetches nothing either.
fn behind(root: &[u8]) -> Option<Vec<u8>> {
    let mut c = command("git");
    c.arg("-C").arg(path(root)).args(["rev-list", "--count", MAIN]);
    c.env("GIT_NO_LAZY_FETCH", "1").env_remove("GIT_DIR").env_remove("GIT_WORK_TREE");
    let asked = ran(c, None);
    Some(asked.text()).filter(|n| asked.ok() && digits(n))
}

/// Say that the root checkout is behind by MORE than TRACE_BEHIND_WARN, on
/// stderr and, since no reader sees a hook's stderr at exit 0, as the one JSON
/// object a hook prints on stdout (#427).
fn warn_behind(hook: &Hook, behind: &[u8], root: &[u8]) {
    let limit = match whole_number(&hook.setting("TRACE_BEHIND_WARN")) {
        Ok(Some(n)) => n,
        Ok(None) => return,
        Err(bad) => {
            return say(&[b"! session-start: TRACE_BEHIND_WARN='", &bad, b"' is not a whole number of commits; ignored"]);
        }
    };
    if crate::budget::number(behind).is_some_and(|n| n <= limit) {
        return;
    }
    let counted = format!(" commits behind origin/main as last fetched (TRACE_BEHIND_WARN={limit}) — the hooks run the code it holds; sync it");
    let note = cat(&[root, b" is ", behind, counted.as_bytes()]);
    say(&[b"! session-start: ", &note]);
    let note = json_text(&note);
    print(&cat(&[
        br#"{"systemMessage":""#,
        &note,
        br#"","hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":""#,
        &note,
        b" Tell the operator this in your first reply.\"}}\n",
    ]));
}

/// A text as a JSON string's body, its control characters dropped: a path that
/// broke the object would silence the note.
fn json_text(text: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    for &c in text.iter().filter(|&&c| c >= b' ' && c != 0x7f) {
        if matches!(c, b'\\' | b'"') {
            out.push(b'\\');
        }
        out.push(c);
    }
    out
}

/// A session's counter of phantom stops, under the directory the adapter owns
/// in the trace.
fn phantoms(dir: &[u8], sid: &[u8]) -> Vec<u8> {
    cat(&[dir, b"/claude-code/", sid, b".phantoms"])
}

/// One more phantom stop for the session: one short append, so two stops at
/// once both count.
pub fn add_phantom(dir: &[u8], sid: &[u8]) {
    if id_ok(sid) {
        let _ = std::fs::create_dir_all(path(&join(dir, "claude-code")));
        let _ = append(&phantoms(dir, sid), b".\n");
    }
}

/// The session's count, TAKEN: renamed aside before it is counted, so a stop
/// landing meanwhile counts for the next end. None for an id that is refused.
fn take_phantoms(dir: &[u8], sid: &[u8]) -> Option<usize> {
    if !id_ok(sid) {
        return None;
    }
    let file = phantoms(dir, sid);
    let aside = cat(&[&file, format!(".{}", std::process::id()).as_bytes()]);
    if std::fs::rename(path(&file), path(&aside)).is_err() {
        return Some(0);
    }
    let text = std::fs::read(path(&aside)).unwrap_or_default();
    let _ = std::fs::remove_file(path(&aside));
    Some(text.iter().filter(|&&c| c == b'\n').count())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_note_stays_one_json_string() {
        assert_eq!(json_text(b"/a \"b\"\\c\n\x7f"), br#"/a \"b\"\\c"#);
    }

    #[test]
    fn a_session_is_refused_without_its_value() {
        assert_eq!(refused_session(b"8fd7-a.b_c"), None);
        assert!(refused_session(b"").unwrap().ends_with("no session_id"));
        assert!(!refused_session(b"x; touch PWNED").unwrap().contains("PWNED"));
    }
}
