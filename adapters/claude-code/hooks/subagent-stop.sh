#!/bin/sh
# subagent-stop.sh — the SubagentStop hook: one subagent finished, and what it spent.
#
# The subject is the AGENT, not the session: a spawn is the decision the tier
# mapping exists for, and `show agent:<id>` should read as one worker's life.
# The session it ran inside is a `related` subject, so the session's own
# timeline still finds it.
#
# THE TWO TRANSCRIPTS. The payload carries both, and they are not
# interchangeable: `transcript_path` is the PARENT session's file, and
# `agent_transcript_path` is the subagent's own, under a `subagents/`
# directory of the session's project folder. Reading the parent's here would
# attribute the whole session's spend to every subagent that stopped — the
# #246 spike's Q2 finding, and the reason hook.lib.sh's field reader is
# anchored on the character before the key.
#
# OBSERVED, and NOT what the #246 spike's fixtures show: in a live session this
# hook can run BEFORE the subagent's transcript has its final assistant line.
# The fixtures were captured after the fact, so they hold the finished file.
# Ticket #308 measured it: in two of seven live stops the file was present and
# one turn short, and the final line landed 170 and 223 ms after this hook
# began. Read at once, such a file yields no usage at all, or — when the
# subagent had used a tool — the sum of the turns BEFORE the last one, a
# confident undercount that looks exactly like success.
#
# So the hook WAITS for the transcript to end on a final message, polling,
# bounded by the policy value
# TRACE_AGENT_WAIT_MS. The shipped policy file leaves it empty — no wait, the
# read-at-once behaviour above — because how long a hook may hold a session is
# a project's decision; the kit's twin sets its own. When the bound passes the
# absence is recorded, outcome=fail and no partial sum, with the wait it gave
# in data.waited_ms and what the file can say of why — its last line's kind,
# that line's age and the line count (#387).
#
# A FINAL MESSAGE IS NOT THE ONLY END (#565). Most runs end on the agent
# harness's hand-back tool, whose result line says `"toolEndsTurn":true` and
# is followed by nothing — the wait gave those up at every bound. The hook
# reads that line as final, and the event says how the run ended in
# data.final. Every stop of one agent reads the same file, so each counts past
# the agent's own earlier anchors.
#
# A PHANTOM STOP WRITES NOTHING (ticket #344): a transcript that does not
# exist is neither waited for nor recorded — the adapter README says why — but
# it is COUNTED, one line on its session's counter, which the session-end hook
# records as data.phantoms (ticket #410). One
# that EXISTS and cannot be read is a real stop whose usage is lost:
# outcome=fail at once, naming the cause, since it would never become final.
#
# Exits 0 unconditionally and says nothing on stdout; stderr stays loud, which
# is where a trace error belongs.
#
# THE FORWARD (PRD-18, T-128): the hook is the agentic-sdlc program's
# `subagent-stop`, and the last line of this file runs it. With no program on
# PATH it prints the install line and exits 127; with one older than this file
# it names the installer and exits 1. Neither is 2, the agent harness's block
# status, so neither holds a session up: nothing is recorded, and that is all.
# The rules it keeps are in the program (src/trace_hooks.rs in the kit); a
# change to hook.lib.sh does not change this hook.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x subagent-stop: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 agentic-sdlc subagent-stop "$@"; rc=$?; [ "$rc" != 2 ] || { echo "x subagent-stop: the agentic-sdlc program on PATH is older than this hook, so nothing was recorded — reinstall it with the kit's install.sh (UPDATING.md)" >&2; exit 1; }; exit "$rc"
