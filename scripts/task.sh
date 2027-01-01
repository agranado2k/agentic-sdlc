#!/bin/sh
# task.sh — start and inspect a task-local lifecycle contract.
#
# Usage:  sh scripts/task.sh start REPOSITORY CONTRACT
#         sh scripts/task.sh status REPOSITORY
#
# The contract's records, the routes a kind and size may take and what the
# state holds are scripts/task.md. A contract is data, never run. `start` reads
# the catalogue's admission through catalogue.sh beside this file, writes the
# state once in the worktree's own git directory, and never resets, stages or
# removes prior work. `status` prints the state only for the worktree, the
# branch and the catalogue it was started on.
#
# Exit: 0 started or reported; 2 refused, with one `task:` line on stderr and
# no state written.
#
# THE FORWARD (PRD-18, T-129; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `task`, which this file runs with the same arguments
# and streams. With no program on PATH it prints one line naming the install
# command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x task: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc task "$@"
