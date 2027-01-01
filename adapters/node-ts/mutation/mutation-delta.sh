#!/bin/sh
# mutation-delta.sh — the DIFFERENTIAL mutation diagnostic.
#
# The TDD pairing guard proves a test CHANGED. It cannot prove the test is
# load-bearing: a test that asserts nothing pairs just as well as one that
# asserts everything. This script answers that second question for one branch.
#
# A full mutation run over one small pure package is ~1000 mutants and the best
# part of a minute on a warm laptop — the right shape for an occasional
# calibration run and the wrong shape for a review, which cares about ONE
# branch. So this narrows Stryker's `--mutate` to the package source the branch
# actually changed, and prints the summary a reviewer reads instead of an HTML
# report they will not open:
#
#   - the mutation score over just those files;
#   - every surviving mutant with file:line and the mutator, so it can be
#     opened and read;
#   - or, when the branch changed nothing in scope, a one-line skip.
#
# IT IS A DIAGNOSTIC, NEVER A GATE. It exits 0 whatever the score — the same
# call `thresholds.break: null` makes in stryker.config.mjs. A surviving mutant
# is a question for a human, and there are two legitimate answers: strengthen
# the test, or state why the mutant is equivalent and cannot be killed. A gate
# admits only the first, which is how "make the test ask for less" becomes the
# path of least resistance.
#
# Usage: mutation-delta.sh [--list] [<base-ref>]        (default: origin/main)
#   --list   print the resolved mutate scope and stop — no Stryker run. What the
#            script WOULD measure, in the time it takes to run `git diff`.
#
# stdout is the summary and nothing else; Stryker's own chatter goes to stderr,
# so a caller can capture the review-consumable part with a plain `$(...)`.
#
# Policy lives in mutation.config.sh (see mutation.config.sh.example), which
# also says where it is looked for. It is read through the program's policy-file
# parser, never sourced: a line that is not a comment, a blank or an assignment
# is refused with one `x <file>:<line>:` line and exit 78. A missing policy is
# an error (exit 2): there is no useful default answer to "which package should
# I mutate".
#
# Needs node, for mutation-delta-report.mjs beside this file, and the mutation
# runner the policy's command reaches.
#
# THE FORWARD (PRD-18, T-129; docs/specs/port.md in the kit, ruling 5): the body
# is the agentic-sdlc program's `mutation-delta`, which this file runs with the
# same arguments and streams. With no program on PATH it prints one line naming
# the install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x mutation-delta: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc mutation-delta "$@"
