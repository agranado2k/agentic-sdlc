#!/bin/sh
# tool-pre.sh — the PreToolUse hook: leave a pending marker for the call.
#
# WHY IT EXISTS (ticket #409). A tool call the permission system refuses — or
# one a blocking PreToolUse hook such as the kill guard refuses — fires
# PreToolUse ONLY: no PostToolUse, no PostToolUseFailure, and the PreToolUse
# payload is emitted BEFORE the decision, so it carries no denial marker either
# (reproduced on claude 2.1.278; see tool-post.sh). Nothing that runs can say a
# call was denied; only the absence of what follows can. So this hook leaves a
# marker keyed by the call's tool-use id, tool-post.sh removes it when the call
# returns, and session-end.sh sweeps whatever is left into one
# `tool.use outcome=denied` each.
#
# WHAT A MARKER HOLDS: the tool's name and the input head — the first 512 bytes
# of the input, scrubbed for one trace line by the same reader tool-post.sh
# uses. Never the full input: a denied call has nothing else to record, and the
# head is what a reader needs to tell which call it was.
#
# BEHIND TRACE_TOOLS, the switch tool-post.sh reads, and for a reason beyond
# cost: a marker is only meaningful beside a post-tool hook that removes it, so
# with capture off a marker would read every call as denied.
#
# NO NODE, NO MARKER. Without the reader tool-post.sh cannot read the call's id
# either and records `outcome=fail` with node named; a marker it can never
# remove would turn every such call into a false denial. A payload the reader
# refuses leaves no marker for the same reason, and tool-post.sh records the
# drift when the call returns.
#
# Exits 0 unconditionally and says nothing on stdout.
#
# THE FORWARD (PRD-18, T-128): the hook is the agentic-sdlc program's
# `tool-pre`, and the last line of this file runs it. With no program on
# PATH it prints the install line and exits 127; with one older than this file
# it names the installer and exits 1. Neither is 2, the agent harness's block
# status, so neither holds a session up: nothing is recorded, and that is all.
# The rules it keeps are in the program (src/trace_hooks.rs in the kit); a
# change to hook.lib.sh does not change this hook.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x tool-pre: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 agentic-sdlc tool-pre "$@"; rc=$?; [ "$rc" != 2 ] || { echo "x tool-pre: the agentic-sdlc program on PATH is older than this hook, so nothing was recorded — reinstall it with the kit's install.sh (UPDATING.md)" >&2; exit 1; }; exit "$rc"
