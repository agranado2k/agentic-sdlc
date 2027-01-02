#!/bin/sh
# lens-slice.sh — the slice of a branch's diff each /review-pr standards lens
# reads, and the whole diff the behavior axis reads.
#
# Usage:  sh scripts/lens-slice.sh <base-ref> <out-dir>
#         sh scripts/lens-slice.sh --areas    < paths, one per line
#
# Writes, under <out-dir> (created if absent):
#   <lens>.diff     for each standards lens of /review-pr's roster —
#                   security api-crud pattern simplicity reuse-dry test-hygiene —
#                   the diff restricted to the changed paths its rule selects;
#   behavior.diff   the whole diff, always: the behavior axis judges what the
#                   change does, and no path rule may hide part of that from it.
# and prints one line per file written: `<name> <changed-file count> <path>`.
# A count of 0 is an empty slice: nothing in that lens's lane changed.
#
# The diff is merge-base(<base-ref>, HEAD)..HEAD, the branch's own commits —
# the scope /review-pr's step 0 locks.
#
# WHICH PATHS A LENS SEES is policy, not code: LENS_SLICE_RULES in
# scripts/lens-slice.config.sh (or the file $LENS_SLICE_CONFIG names), one
# `<lens> <include-ERE> [<exclude-ERE>]` record per line, whitespace-separated
# (an ERE cannot hold a space, which ends the field: spell it `[[:space:]]`),
# matched by awk against each changed path: a path the include matches and the
# exclude does not is in the slice. A lens with no record gets the whole diff —
# a lens is never starved by an omission — and with no rules at all the slicer
# says so on stderr and every lens gets the whole diff. A record naming a lens
# not on the roster is refused (exit 2) rather than ignored: a typo would
# otherwise widen a slice in silence. The policy file is read through the program's policy-file parser,
# never sourced: a line that is not a comment, a blank or an assignment is
# refused with one `x <file>:<line>:` line and exit 78.
#
# --areas classifies instead of slicing: it reads paths on stdin, one per
# line, and prints first one `<lens><TAB>` line per lens in roster order, then
# one `<lens><TAB><path>` line per path each lens's rule selects — the review
# areas a path belongs to (the trace's record reader counts a landing toward
# each, #875). Same policy, same refusals, nothing written; it reads no git.
#
# POLICY_BASE (the kit's ADR-0039): set to a ref, the slice form reads the
# lens-slice policy as that ref has it, through scripts/policy.sh, so a pull
# request cannot narrow the lens that reads it — the policy file of the
# slicer's own repository, or a LENS_SLICE_CONFIG naming a judging file there;
# an override outside the judging set is read as given. A policy the base
# cannot give FAILS CLOSED: every lens gets the whole diff, the reader's
# `fail-closed <reason> <path>` line is printed after the slices, and the exit
# is 3. Unset, the working tree's policy is read. --areas never reads a base.
#
# Exit: 0 sliced; 2 caller error (arguments, base, policy) — nothing written;
# 3 failed closed — every lens's slice is the whole diff; 78 the policy file
# holds a line that is not an assignment — nothing written.
#
# Shared layer (see VERSION): copied verbatim, not edited downstream. Your
# policy goes in scripts/lens-slice.config.sh.
#
# THE FORWARD (PRD-18, T-122; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `lens-slice`, which this file runs with the same
# arguments and streams; it reads the policy, and for POLICY_BASE wants
# policy.sh and guards.lib.sh, beside this file. With no program on PATH it
# prints one line naming the install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x lens-slice: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc lens-slice "$@"
