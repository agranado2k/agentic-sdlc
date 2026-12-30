#!/bin/sh
# tdd-pairing-guard.sh — THE TDD pairing rule. One implementation, many callers.
#
# Verdict on a ref range: if the range touches SOURCE files and no TEST file,
# that is a source change with no test change, and it fails. Nothing else.
#
# The rule lives here rather than inline in a hook so the CI counterpart runs
# the SAME rule instead of a hand-maintained copy of it — two copies of a rule
# are two rules, and they diverge on the first fix. `.githooks/pre-push` and
# `scripts/tdd-pairing-guard-ci.sh` are both thin callers: each resolves the ref
# range its own gate knows about, and adds its own escape hatch. This script
# judges a range and does not know what a hook or a pull request is.
#
# Usage:  scripts/tdd-pairing-guard.sh <base-ref> <head-ref> [--label <text>] [--hint <text>]
#
#   --label  prefix on the failure line (default "tdd-pairing-guard"); callers
#            use it to name the gate that is speaking ("pre-push", "ci").
#   --hint   remediation line printed under the file list; callers use it to
#            name their own escape hatch, which differs per gate.
#
# Exit codes:  0 paired, nothing to judge, or unconfigured · 1 unpaired source
#              change · 2 usage error / the range cannot be diffed · 3 POLICY_BASE
#              is set and the guards policy cannot be read there (failed closed).
#
# POLICY_BASE (the kit's ADR-0039): set to a ref, the guards policy is read as that ref
# has it, through scripts/policy.sh, so a pull request cannot loosen the rule
# that judges it — and a policy missing or broken there fails the check rather
# than taking the unconfigured warn-and-pass path. Unset, the working tree's
# policy is read, as a local push reads it. The resolution order is
# scripts/guards.lib.sh's, unchanged.
#
# WHAT COUNTS AS SOURCE AND TEST lives in scripts/guards.config.sh, not here.
# This script holds no knowledge of your repo's layout. With no SOURCE patterns
# configured it warns once and passes: a guard that blocks every push in a repo
# nobody has configured yet is deleted on day one, and a deleted guard checks
# nothing. Set TDD_PAIRING_GUARD_QUIET=1 to suppress that warning (the pre-push
# hook does, after the first pushed ref, so one push warns once).
#
# Renames are excluded (--diff-filter=ACM): a pure move is not new behavior.
#
# A LIST-ONLY EDIT is not source. When the policy names a list — the file
# (GUARD_LIST_FILE), the variable on its one `NAME="…"` line (GUARD_LIST_VAR)
# and the entries it may gain (GUARD_LIST_ENTRY_RE) — and the only change to
# that file is new entries, each matching the pattern and naming a file the
# range adds, the file is not counted as source, and one line says so. Any
# other line changed, an entry removed, or an entry for a file the range does
# not add is judged as before. Unset, nothing is exempt.
#
# The rule does NOT cover itself. This script is shell; unless your SOURCE
# pattern matches shell scripts, editing the guard trips no guard. That is
# deliberate rather than an oversight — what covers the guard is
# tests/tdd-pairing-guard.test.sh, and human review covers a diff that weakens
# it. This gate guards honest mistakes, not an adversary.
#
# THE FORWARD (PRD-18, T-118; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `tdd-pairing-guard`, which this file runs with the same
# arguments and streams. The guards policy is read through the program's policy-file parser, never
# sourced: a line that is not a comment, a blank or an assignment fails with
# one `x <file>:<line>:` line and exit 78, and a name the file does not assign
# is not taken from the environment.
# With no program on PATH it prints one line naming the install command and
# exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x tdd-pairing-guard: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc tdd-pairing-guard "$@"
