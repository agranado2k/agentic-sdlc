#!/bin/sh
# tool-pre-guard.sh — the PreToolUse hook on Bash, holding two rules: a
# spawned sub-agent cannot signal processes by NAME (kill-guard), and nobody
# waits in a loop on `pgrep -f`, which never ends (wait-guard).
#
# WHY IT EXISTS. During PR #393's review a sub-agent ran `pkill -f` on two
# suite names and may have killed sibling sessions' runs (#414; retro
# 20261001T150216Z). Several sessions run the same suites in parallel on one
# machine, so a process matched by name is as likely a sibling's as one's own.
# The review skill's "stay in your lane" was prose; this is the mechanism.
#
# WHAT IT REFUSES. A Bash call, from a SPAWNED SUB-AGENT, whose command signals
# by name: `pkill`, `killall`, `kill` alongside `pgrep` (`kill $(pgrep …)`,
# `pgrep … | xargs kill`), or `kill` handed a word that is not a pid, a job
# (`%1`) or an expansion (`$!`, `$pid`). Signalling what the sub-agent started —
# `kill %1`, `kill $!`, `kill 12345` — passes.
#
# THE MARKER IS `agent_type` ON THE PAYLOAD, which the agent harness sets on a
# sub-agent's tool calls and never on the operator's own session. It is wider
# than "a review": the review skill spawns its agents through the agent
# harness's Agent tool with a general type, so no field names a review, an
# environment variable cannot be set per in-session sub-agent (they share the
# session's process), and a prompt marker would mean reading the sub-agent's
# transcript on every Bash call. Every spawned sub-agent shares the hazard, so
# every one is held to it; see ../README.md, "The kill guard".
#
# A SCAN, NOT A SANDBOX. It reads the command's words outside quotes, so a
# command it cannot see into — `sh -c '…'`, `eval`, a script written and then
# run, a pid list from `ps | awk` — walks past it. It catches the reflex the
# retro saw, and says so rather than claiming more.
#
# A GUARD, SO IT MAY EXIT NON-ZERO. The trace hooks' first rule is "exit 0,
# always", because observability must never change a session. This hook is a
# guard rather than an observer, as spawn-guard.sh and root-guard.sh are: exit
# 2 is the agent harness's block status, its stderr goes back to the
# sub-agent as the reason, and it is this hook's only non-zero exit — every other path, a payload it cannot read included, is
# exit 0. With node missing it fails CLOSED for a sub-agent only: a payload
# naming pkill, killall or pgrep anywhere is refused unread.
#
# THE WAIT RULE, FOR EVERY CALLER (#849). `until ! pgrep -f "<command>"`
# matches its own shell, whose command line carries the pattern, so the loop
# never exits; it then holds a worktree "live" and the cleanup keeps it (retro
# 20261023T103804Z, R4: ten such loops in one window, one stuck on
# `gh pr checks 841 --watch` two days running, killed by hand at wrap-up). A
# `while` or `until` loop that polls `pgrep -f` (or `--full`, or a cluster such
# as `-af`) is refused, for the operator's own session as much as for a
# sub-agent: the hazard is the loop, not who typed it. A `timeout` bounds only
# the loop it runs, the script of its `sh -c`, which is quoted and out of the
# scan's sight: `timeout 30m sh -c '…'` passes, and so does an `sh -c` loop with
# no timeout at all. A loop in sight is refused whatever precedes it on the
# line, a heredoc fed to `timeout <n> sh` included. The refusal names the
# bounded alternatives. Without node the command cannot be read and the
# operator's call is let through, as it always was; a sub-agent's payload
# naming pgrep is refused unread by the kill rule's fallback above.
#
# THE RECORD. One `note` with outcome=denied on the session, naming the rule
# and the call; with tool capture on, the call's pending marker (tool-pre.sh,
# #409) is also swept at session end into a `tool.use` with outcome=denied.
# Tracing off still blocks; the note is the record, the exit status is the
# guard.
#
# THE FORWARD (PRD-18, T-128): the guard is the agentic-sdlc program's
# `tool-pre-guard`, and the last line of this file runs it. WITH NO PROGRAM ON PATH
# NOTHING IS REFUSED: one line names the installer, exit 127, which the agent
# harness shows and lets the call through. A program older than this file
# answers its usage with exit 2, which blocks the call until it is updated
# (`agentic-sdlc update`, or the kit's install.sh, from the operator's shell).
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x tool-pre-guard: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc tool-pre-guard "$@"
