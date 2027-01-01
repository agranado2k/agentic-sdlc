#!/bin/sh
# session-start.sh — the SessionStart hook: a session begins, and says who it is.
#
# It does three things, in this order, and the order matters: the event first,
# because that is the record; then the pointer file, because a later emit from
# this working tree reads the session id back from it; then the export, because
# that is the agent-harness facility that beats the pointer when it exists.
#
# SESSION IDENTITY, most specific first (PRD #237's implementation decision,
# settled by the #246 spike):
#
#   1. THE ENV FILE. The hook's environment carries CLAUDE_ENV_FILE, pointing
#      at a shell file this agent harness sources for every later tool call in
#      the session — subagents included. A line appended there puts
#      TRACE_SESSION in scope for every emit the session makes afterwards,
#      which is the identity path that needs no file lookup and no guessing.
#   2. THE POINTER FILE, the fallback the shared script reads on its own. It is
#      per-toplevel, so two sessions in one checkout would overwrite each
#      other's — which is exactly why the env file is preferred where it
#      exists, and why this hook writes both. The spike did not establish
#      whether the env file survives a resumed or compacted session, so the
#      fallback stays.
#
# Exits 0 unconditionally and says nothing on stdout but the behind note's one
# JSON object (ticket #427); stderr stays loud, which is where a trace error
# belongs. See src/trace_hooks.rs in the kit.
#
# THE FORWARD (PRD-18, T-128): the hook is the agentic-sdlc program's
# `session-start`, and the last line of this file runs it. With no program on
# PATH it prints the install line and exits 127; with one older than this file
# it names the installer and exits 1. Neither is 2, the agent harness's block
# status, so neither holds a session up: nothing is recorded, and that is all.
# The rules it keeps are in the program (src/trace_hooks.rs in the kit); a
# change to hook.lib.sh does not change this hook.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x session-start: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 agentic-sdlc session-start "$@"; rc=$?; [ "$rc" != 2 ] || { echo "x session-start: the agentic-sdlc program on PATH is older than this hook, so nothing was recorded — reinstall it with the kit's install.sh (UPDATING.md)" >&2; exit 1; }; exit "$rc"
