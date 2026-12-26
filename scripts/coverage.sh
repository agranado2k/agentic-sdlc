#!/bin/sh
# coverage.sh — the coverage check: which requirements no ticket covers, and
# which tickets cover nothing.
#
#   sh scripts/coverage.sh <prd-body-file> <ticket-file>...
#
# /to-tickets runs it before its quiz (the kit's ADR-0012 clause 4) on the
# PRD body and on each drafted ticket's body, one file per ticket, named by
# its label. It reads ids and nothing else: the PRD's requirement lines
# (`R<n>.` or `<area>/R<n>.` at the first column, bounded — the area at most
# 32 characters, the number at most 6 digits) and each ticket's one bare
# `Covers:` line, a comma-separated list of those ids or `none (<reason>)`.
# It prints ids and labels and nothing else, so it is safe on an untrusted
# body.
#
# EXIT STATUS: 0 everything covered, nothing printed; 1 a gap — `uncovered:
# <id>` per requirement no ticket covers, in the PRD's order, then `orphan:
# <label>` per non-exempt ticket covering nothing; 2 a usage error, an
# unreadable file, a label outside [A-Za-z0-9._-], or a Covers: line that is
# neither, or two of them — nothing on stdout; 3 a PRD with no requirement
# lines.
#
# THE GRAMMAR is scripts/requirement.lib.sh's — its req_prd_ids and its
# req_covers_ids, the one Covers: grammar scripts/stamp.sh reads too — read
# by the program, which still refuses (exit 2) when that library is missing
# beside this file or defines neither function.
#
# THE FORWARD (PRD-18, T-115; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `coverage`, which this file runs with the same
# arguments and streams. With no program on PATH it prints one line naming
# the install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x coverage: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc coverage "$@"
