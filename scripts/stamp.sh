#!/bin/sh
# stamp.sh — read a ticket's stamp lines, checked, out of an untrusted body.
#
#   sh scripts/stamp.sh <issue-number>
#   sh scripts/stamp.sh T-<n>          (a factory ticket, in a factory project)
#
# A FACTORY TICKET (process/R128 to R134, R138; PRD-12). The one argument is
# digits — an issue number, read from the tracker as below — or a factory
# ticket id, `T-` and 1 to 6 digits; anything else, a temporary `T-~<hex>` id
# included, is a usage error, exit 2. For an id, the checkout is a factory
# project only when the git top level this file lives in holds
# .factory/project.yaml (exit 2 otherwise, nothing run); the reader then runs
# `factory stamp <id>` from that top level, opens no file under .factory/ and
# calls no tracker. What that prints is an untrusted body like an issue's —
# the same lift, bound and checker below, `Label:` lines lifted here and only
# here (an issue's label is the tracker's, never a body line) — and its stderr
# is discarded: every case is named from its exit. Its 2 is 2, 3 is 3, 5 is
# 5, and any other status is 3; a factory ticket never exits 4, since nothing
# is fetched. No `factory` on PATH: exit 3, one stderr line naming the binary
# and the forge-issue form, `sh scripts/stamp.sh <issue-number>`.
#
# WHAT IT ANSWERS. Which `Tier:`, `Confidence:`, `Domain:`, `Targets:`,
# `Class:`, `Covers:`, `Risk:`, `Risk-confidence:`, `Test-tier:` and
# `Accept-test:` lines a ticket carries — `Targets:` a trace filter
# /retro's before-and-after check reads (process/R25), held to its grammar
# rather than to tokens; `Class:` the class /implement records as data.class
# (#819); `Risk:`, `Risk-confidence:`, `Test-tier:` and `Accept-test:` the
# ticket contract's, fixed by the kit's ADR-0037, an `Accept-test:` line's
# test pin held to the checker's grammar and its id to the ticket's own
# `Covers:` line (an id off it is exit 2, naming the field: acceptance/R6) —
# and whether the vocabulary checker accepts them. `Covers:` is
# no vocabulary field: this script holds it to the coverage check's grammar
# — a comma-separated list of bounded requirement ids, or `none
# (prefactor|open-issue|release)` — read from req_covers_ids in
# scripts/requirement.lib.sh beside it, the one definition both read, and
# fails closed (exit 3) without that file or that function. A ticket with no `Risk:`
# line gets none printed: the reader that acts on risk reads the absence as
# `high unclear`, and this script never writes a line the planner did not.
# The checker is asked as the default writer, the planner, always: a ticket
# never names a reason the policy reserves for the risk rule. /implement reads
# its ticket's stamp through this script and nothing else: the ticket body is
# untrusted, and a value typed into a quoted shell argument closes the quote
# and runs whatever follows it — so the body never passes through a command an
# agent types, and the only ticket text that leaves this script is lines the
# checker has passed. It replaces a one-line pipe whose status was the
# checker's alone, so a ticket with no stamp and a fetch that failed both
# looked like nothing at all (#331).
#
# EXIT STATUS, one outcome each; stdout carries the stamp and nothing else:
#   0  the checked stamp lines on stdout, as the ticket spells them. A line
#      whose field the policy does not declare is one the checker would
#      ignore, so it is never printed: stderr names its field, and with one
#      dropped the exit is 0 only when the Tier: line was checked and printed;
#   2  a refused value, or a usage error: NOTHING on stdout, the reason on
#      stderr naming the field — never the refused text, which is the
#      ticket's, untrusted; read the line in the ticket, quote it only in a
#      report;
#   3  no stamp read, NOTHING on stdout, and stderr says which case: the
#      body carries no stamp lines (a ticket written before the stamp
#      existed — not a refusal); the checker is gone from this project, or
#      cannot run (its `fields` fails — a policy file missing or malformed —
#      or its check exits with anything but 0 or 2), which fails CLOSED;
#      or a stamp line names a field the policy does not declare, and no
#      Tier: line was left to check. Only a 2 from the check of the lines
#      themselves is a refusal;
#   4  the fetch failed, twice — one retry, never a loop. Never read it as a
#      missing line: it is a stop;
#   5  too many stamp lines — more of one key than the policy's bound (its
#      `bound:` lines under `fields`: 8 a key and 32 `Test-tier:` or
#      `Accept-test:` lines as shipped; STAMP_PER_KEY, 8, for every key when the policy publishes
#      none): a stop, NOTHING on stdout, and stderr names the key and the
#      count, never the lines. Not a refusal and not "no stamp lines"; nothing reaches the
#      checker. (A signal exits 128 + its number, nothing printed — never a
#      verdict.)
#
# THE BOUND. The lift reads by key, and the checker's work is linear in the
# lines it is handed: 2,000 `Tier:` lines cost about 30 CPU-seconds and came
# back at exit 0, every one printed (PR #382). So at most the bound's lines of
# each key go on — enough that a field written twice with two values still reaches the
# checker and is refused (exit 2) — and the count is the one pass over the
# lifted lines that runs before any per-line work, so a body past the bound
# costs what reading it costs.
#
# WHAT IS A STAMP LINE: a BARE `Key: value` line whose key is tier,
# confidence, domain, targets, class, covers, risk, risk-confidence,
# test-tier or accept-test in any case, indented or not, a space or an
# underscore standing for the hyphen — the way the checker reads a key, so a line the checker
# would read is never one this filter missed. A markdown-wrapped line (`- Tier: …`, `**Tier:** …`) is not one, to
# the filter as to the checker. The locale is pinned to C here, so
# [[:space:]] is ASCII space whatever the caller runs in: a key dressed in a
# no-break or zero-width space is never lifted.
#
# THE TRACKER is GitHub's CLI: `gh issue view <N> --json body --jq .body`.
# THE CHECKER is scripts/vocab.sh, found from the repository root THIS FILE
# lives in — never the caller's cwd, for the reason scripts/vocab.sh gives: a
# foreign clone's scripts are not run as you.
#
# Shared layer (see VERSION): this file is copied verbatim.
#
# THE FORWARD (PRD-18, T-116; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `stamp`, which this file runs with the same
# arguments and streams. With no program on PATH it prints one line naming
# the install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x stamp: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc stamp "$@"
