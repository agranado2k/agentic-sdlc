#!/bin/sh
# session-end.sh — the SessionEnd hook: what this session spent, then that it ended.
#
# One `session.usage` event PER MODEL with the four token counts, then one
# `session.end`. The usage events come first so that a reader of the trail sees
# the spend inside the session rather than after it.
#
# COST IS NOT WRITTEN HERE, and that is a decision rather than an omission
# (the kit's ADR-0008 clause 6). The transcript's own final line carries the agent
# harness's cost figure and it would be one `sed` away; it is an interpretation
# of a vendor's price list on the day it was written, and a price edit could
# never reach it afterwards. Token counts are facts. `summary` and `export`
# price them on read, from a table the operator owns.
#
# Exits 0 unconditionally and says nothing on stdout; stderr stays loud, which
# is where a trace error belongs.
#
# THE FORWARD (PRD-18, T-128): the hook is the agentic-sdlc program's
# `session-end`, and the last line of this file runs it. With no program on
# PATH it prints the install line and exits 127; with one older than this file
# it names the installer and exits 1. Neither is 2, the agent harness's block
# status, so neither holds a session up: nothing is recorded, and that is all.
# The rules it keeps are in the program (src/trace_hooks.rs in the kit); a
# change to hook.lib.sh does not change this hook.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x session-end: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 agentic-sdlc session-end "$@"; rc=$?; [ "$rc" != 2 ] || { echo "x session-end: the agentic-sdlc program on PATH is older than this hook, so nothing was recorded — reinstall it with the kit's install.sh (UPDATING.md)" >&2; exit 1; }; exit "$rc"
