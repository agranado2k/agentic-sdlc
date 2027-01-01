#!/bin/sh
# spawn-guard.sh — the PreToolUse hook on the agent harness's spawn tool: a
# spawn whose prompt carries no well-formed Trace-Spawn line is refused before
# the subagent starts (#627).
#
# WHY IT EXISTS. After #615, 43 of 108 subagent stops — 63 % of their cost —
# were still unattributed: a spawn made outside the chain's spawn sites carried
# no Trace-Spawn line, and the line was prose nothing enforced. This makes it a
# mechanism: the refusal names the line it wants, and the session adds it.
#
# WHAT IT WANTS is the line subagent-stop.sh reads, held by the same parser,
# so it refuses exactly the prompts whose stop would be `unattributed`:
#   Trace-Spawn: tier=<tier> domain=<domain|none> skill=<skill> ticket=<#N|T-<digits>|none>
# as the prompt's second line under a well-formed `Trace-Run: <run id>
# [<parent run id>]` first line, or as its first line when the session has no
# run open to hand over. Whether a run is open is not asked: the payload's cwd
# is the session's, not the checkout the run was begun in (#478), so the hook
# cannot tell, and it never refuses a spawn for lacking a Trace-Run line.
#
# NEVER IN THE WAY OF A SESSION THAT TRACES NOTHING. Tracing off, or a trace
# policy the shared script refuses, and every spawn passes: there is no trace
# for the line to attribute a stop in. A payload with no prompt it can read
# passes too — a guard that cannot read is not a guard that refuses.
#
# A REVIEWER SPAWN ON ANOTHER TYPE is refused too (#834), where the project
# wires a reviewer agent type: 66 of 177 reviewer-tier stops ran on wider
# types, whose Bash, Edit and Agent undo the offline reviewer contract.
#
# THE RECORD. One `note` with outcome=denied on the session, naming the rule
# and the call — the kill guard's shape (tool-pre-guard.sh). Exit 2, the agent
# harness's block status, is the only non-zero exit; its stderr goes back to
# the spawning session as the reason. Nothing is ever said on stdout.
#
# THE FORWARD (PRD-18, T-128): the guard is the agentic-sdlc program's
# `spawn-guard`, and the last line of this file runs it. WITH NO PROGRAM ON PATH
# NOTHING IS REFUSED: one line names the installer, exit 127, which the agent
# harness shows and lets the call through. A program older than this file
# answers its usage with exit 2, which blocks the call until it is updated
# (`agentic-sdlc update`, or the kit's install.sh, from the operator's shell).
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x spawn-guard: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc spawn-guard "$@"
