#!/bin/sh
# tool-post.sh — the PostToolUse and PostToolUseFailure hooks: one tool call, one event.
#
# ONE SCRIPT FOR BOTH EVENTS, because the only difference between them is the
# outcome and which key the result arrived under. The event records:
#
#   data.tool          the tool's name
#   data.tool_use_id   the call's own id, the one the transcript names it by
#   data.input_head    the first 512 bytes of the input, on the line itself
#   data.input_blob    the FULL input, in the blob store, named by git's hash
#   data.result_blob   the FULL result, the same way
#   data.result_bytes  how big that result was, so a reader knows before opening
#   outcome            ok when the call returned, fail when it did not
#   reason             on a fail, the error's first non-empty line, scrubbed of
#                      what the trace refuses and capped at 300 characters
#
# BEHIND ITS OWN SWITCH. TRACE_TOOLS in the policy file, empty as shipped: a
# tool call is the least decision-bearing line in the trace and there are
# hundreds per session, and a tool result is the contents of whatever was read
# (the kit's ADR-0008 clause 8). With the switch empty this hook starts, exits 0 and
# writes nothing — the whole cost a project that did not ask for it pays.
#
# TWO OUTCOMES HERE; THE THIRD IS SWEPT. `denied` has no payload to read: a
# tool call the permission system refuses fires PreToolUse ONLY — no
# PostToolUse, no PostToolUseFailure — and the PreToolUse payload is emitted
# BEFORE the decision, so it carries no denial marker. Reproduced on claude
# 2.1.278 with a deny rule in a throwaway project. So tool-pre.sh leaves a
# pending marker per call, this hook removes the call's marker when it returns,
# and session-end.sh sweeps what is left into one `tool.use outcome=denied`
# each (#409). An INTERRUPTED call does reach PostToolUseFailure (`is_interrupt`
# on the payload) and reads as fail.
#
# THE PRE HOOK WRITES NO EVENT: both post payloads carry the full `tool_input`
# themselves, so the event is still written here, once, and the marker is only
# the evidence that a call began.
#
# EVERY FAILURE IS ONE EVENT AND EXIT 0. A hook is on the agent harness's
# critical path, so a payload this hook cannot read, an
# id it must refuse, or a blob store that will not take the bytes each become one
# `tool.use` with `outcome=fail` and a reason — never a non-zero exit, and never
# a silent drop, because a capture that stopped without saying so is a hole
# nobody can count.
#
# Exits 0 unconditionally and says nothing on stdout; stderr stays loud, which
# is where a trace error belongs.
#
# THE FORWARD (PRD-18, T-128): the hook is the agentic-sdlc program's
# `tool-post`, and the last line of this file runs it. With no program on
# PATH it prints the install line and exits 127; with one older than this file
# it names the installer and exits 1. Neither is 2, the agent harness's block
# status, so neither holds a session up: nothing is recorded, and that is all.
# The rules it keeps are in the program (src/trace_hooks.rs in the kit); a
# change to hook.lib.sh does not change this hook.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x tool-post: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 agentic-sdlc tool-post "$@"; rc=$?; [ "$rc" != 2 ] || { echo "x tool-post: the agentic-sdlc program on PATH is older than this hook, so nothing was recorded — reinstall it with the kit's install.sh (UPDATING.md)" >&2; exit 1; }; exit "$rc"
