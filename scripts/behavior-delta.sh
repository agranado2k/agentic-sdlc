#!/bin/sh
# behavior-delta.sh — a deterministic candidate list for the behavior axis of a
# two-axis review.
#
# Inventories the branch's deltas in the CONTRACT ARTIFACTS — the places where
# behavior is externalized and therefore machine-visible. It produces grounded
# candidates for a reviewer (human or agent) to classify: specified /
# unspecified / missing. THIS SCRIPT JUDGES NOTHING. It only lists, and it lists
# from git, so its output is reproducible and arguable.
#
# Usage:  scripts/behavior-delta.sh [<base-ref>]     (default base: origin/main)
#
# POLICY_BASE: set to a ref, the guards policy is read as that ref has it, and
# a policy the base cannot give fails closed — its line first, then every
# changed path as a candidate (see below). Unset, the working tree's.
#
# WHICH SURFACES COUNT is configuration, not code: BEHAVIOR_DELTA_SURFACES in
# scripts/guards.config.sh, one `label|extended-regex` record per line. One home
# per surface — the branch-level sections below and the per-commit separation
# check both read the same records, so a surface added there is picked up by
# every part of this script rather than by whichever copy the editor noticed.
#
# With no surfaces configured this prints its header and says so, rather than
# claiming a clean branch. A tool that reports "nothing found" when it was never
# told where to look is worse than one that reports nothing at all.
#
# THE FORWARD (PRD-18, T-118; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `behavior-delta`, which this file runs with the same
# arguments and streams. The guards policy is read through the program's policy-file parser, never
# sourced (exit 78 on any other line).
# With no program on PATH it prints one line naming the install command and
# exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x behavior-delta: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc behavior-delta "$@"
