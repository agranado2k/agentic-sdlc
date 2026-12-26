#!/bin/sh
# check-table.sh — the check-table reader: does every requirement a ticket
# covers have one passing row, at the tier the ticket stamped, in its PR's
# check table?
#
#   sh scripts/check-table.sh [--paths <changed-paths-file>] <pr-body-file> <ticket-body-file>
#
# /implement writes a CHECK TABLE into every PR it opens for a ticket with a
# `Covers:` line (the kit's ADR-0037 clause 9); this reader holds it to the
# ticket. Of the ticket it reads the bare `Covers:`, `Test-tier:` and
# `Accept-test:` lines, the last two held by scripts/vocab.sh's check and to
# the policy's bounds; of the PR body, above the explain-diff marker and
# outside every fence, the one `<!-- check-table -->` marker, the header
#   | Requirement | Test tier | Result | Evidence |
# a separator row and up to 64 rows of an id, a test-tier token, a result
# token and the evidence: a `<path>::<test>@<sha>` pin, an https URL, or `-`
# on a skipped row. It prints requirement ids, tokens and row numbers only.
#
# EXIT STATUS: 0 every covered id has one passing row at its stamped tier,
# citing an approved test where the ticket names some — nothing printed;
# 1 one `<word>: <id>` line per gap (`missing-row:`, `tier-differs:`,
# `not-approved:`, `fail:`, `skipped:`, `extra-row:`); 2 a broken row, named
# by number, two markers, a refused ticket line, a usage error or an
# unreadable file — nothing on stdout but, with POLICY_BASE set and the
# vocabulary policy failing closed there, the policy reader's one
# `fail-closed <reason> <path>` line; 3 no check table.
#
# --paths <file> names the PR's changed paths, one a line (T-210): a body
# with no table is then exit 3 only when nothing is owed — every path one of
# the factory's records, under `.factory/items/` or `.factory/inbox/`
# (stderr says `records-only`; never the manifest `.factory/project.yaml`),
# or a ticket covering nothing — and otherwise exit 1, one `missing-row:` per
# covered id; an empty file is never records-only, and no line of it is
# printed. A body that carries a table is read as above.
#
# THE GRAMMAR: the id, the Covers: value and the fence are the program's,
# the same as scripts/requirement.lib.sh's; the tokens and bounds are
# scripts/vocab.sh's `fields`. Both must sit beside this file, or the reader
# refuses (exit 2).
#
# THE FORWARD (PRD-18, T-115; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `check-table`, which this file runs with the same
# arguments and streams. With no program on PATH it prints one line naming
# the install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x check-table: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc check-table "$@"
