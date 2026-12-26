#!/bin/sh
# failure-signature.sh — the failure signature, and how many runs running
# each one has come back.
#
#   sh scripts/failure-signature.sh sign <name> [<log>|-]
#   sh scripts/failure-signature.sh streak <state-file>
#
# A loop that fixes and re-runs — /pr-iterate on a PR's checks, /implement on
# its full suite — stops when the same failure comes back unchanged; "the
# same failure" is this command's to say.
#
# sign — prints one FAILURE SIGNATURE: <name>, a tab, and the log's first
# error line (a file, or stdin when the log is absent or `-`): the first line
# holding `error`, `fail`, `expected`, `assert` or `not ok`, case aside, else
# its first non-blank line, else nothing. A carriage return is dropped and the
# line trimmed; a date, a time or a date-time is written `<time>`, a run of 6
# or more digits or of 7 or more lowercase hex characters holding a digit and
# a letter `<id>`; every other digit is kept, and the line is cut to its
# first 240 bytes.
#
# streak — reads this run's signatures on stdin, one per line, and prints
# `<count><tab><signature>` for each, in input order, a repeat counted once:
# one more than the state file held for it, or 1. The state file is then
# rewritten to this run's counts; a missing one is empty.
#
# EXIT STATUS: 0 the answer on stdout; 2 a caller error — no verb or an
# unknown one, no name, a name that is empty or holds a tab or a newline, an
# unreadable log, no state file, a state file that cannot be written —
# nothing on stdout, the reason on stderr. The log is untrusted text: it is
# compared and printed, never run.
#
# THE FORWARD (PRD-18, T-115; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `failure-signature`, which this file runs with the
# same arguments and streams. With no program on PATH it prints one line
# naming the install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x failure-signature: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc failure-signature "$@"
