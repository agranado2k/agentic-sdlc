#!/bin/sh
# guards.lib.sh — the guards' config loader and the judges' base read.
#
# Sourced, never executed. THE FORWARD (PRD-18, T-122; docs/specs/port.md,
# ruling 2): each function is one line running `agentic-sdlc guards-lib
# <function>` with the same arguments. No kit script sources it any more: the
# guards, the vocabulary checker and the lens slicer read through the same
# code inside the program.
#
# A forward is a child process, so it SETS NO VARIABLE in the caller. What the
# sh function left in one is on stdout instead, and the return status is the
# sh function's. It also SEES ONLY WHAT THE CALLER EXPORTS: `export`
# POLICY_BASE and GUARDS_CONFIG before a call, or the working tree's policy
# answers in place of the base's. With no program on PATH each prints one line
# naming the install command and returns 127.
#
# Every policy file is read through the policy-file parser, never sourced: a
# line that is not a comment, a blank or an assignment is refused with one
# `x <file>:<line>:` line, status 78.
#
# Shared layer (see VERSION): copied verbatim, not edited downstream. Your
# policy goes in guards.config.sh.

# guards_load_config [<dir of the calling script>]
#
# The guards policy's `NAME=value` pairs, one NUL byte after each. Resolution
# order, first hit wins:
#   1. $GUARDS_CONFIG        — explicit. Set and absent is an error (2), never
#                              a fallback to a policy nobody asked for.
#   2. <repo root of the cwd>/scripts/guards.config.sh — read ONLY when that
#      root is also the calling script's own; a foreign one is refused on
#      stderr and discovery ends there, unconfigured (1). Crossing
#      repositories on purpose is what $GUARDS_CONFIG is for.
#   3. <calling script's directory>/guards.config.sh
# Without the directory there is no anchor to check, so 2 and 3 are skipped.
# A missing config is not an error: 1, and the caller decides what it means.
guards_load_config() { command -v agentic-sdlc >/dev/null 2>&1 || { echo "x guards.lib: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; return 127; }; agentic-sdlc guards-lib guards_load_config "$@"; }

# guards_load_policy [<dir of the calling script>]
#
# guards_load_config with POLICY_BASE unset. Set to a ref, the same pairs from
# the guards policy as that ref has it, never the working tree's in its place:
# when the base cannot be read, the reader's `fail-closed <reason> <path>`
# line, or an account of its own, is on stderr and the status is 3 — the
# caller's strictest path, never its unconfigured one.
guards_load_policy() { command -v agentic-sdlc >/dev/null 2>&1 || { echo "x guards.lib: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; return 127; }; agentic-sdlc guards-lib guards_load_policy "$@"; }

# policy_at_base <dir of the calling script> <repository top> <override> <policy path>
#
# One policy file as POLICY_BASE has it (the kit's ADR-0039), through the
# policy reader beside the calling script. The file is <override> when that is
# non-empty, <policy path> otherwise. 0: the path of the reader's copy. 1: the
# override is outside the judging set, so the caller reads it as given. 3: the
# base cannot be read; the reader's `fail-closed` line, when it gave one.
policy_at_base() { command -v agentic-sdlc >/dev/null 2>&1 || { echo "x guards.lib: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; return 127; }; agentic-sdlc guards-lib policy_at_base "$@"; }

# policy_value <copy> <NAME> — the value the policy file <copy> gives NAME.
policy_value() { command -v agentic-sdlc >/dev/null 2>&1 || { echo "x guards.lib: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; return 127; }; agentic-sdlc guards-lib policy_value "$@"; }
