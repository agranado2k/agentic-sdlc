#!/bin/sh
# tdd-pairing-guard-ci.sh — the CI caller of the TDD pairing rule.
#
# Mirror image of `.githooks/pre-push`: both are thin callers of the ONE rule in
# scripts/tdd-pairing-guard.sh, and each adds only what its own gate knows —
#
#   .githooks/pre-push  resolves a range per pushed ref   · bypass PUSH_WITHOUT_TESTS=1
#   this script         resolves the PR's merge-base range · bypass the `tdd-exempt` PR label
#
# It is a script rather than inline YAML so both of those additions are runnable
# off a CI runner: tests/tdd-pairing-guard-ci.test.sh drives it against throwaway
# repositories and a simulated event payload, so the label escape hatch is
# verified without opening a pull request to watch it work.
#
# The two hatches differ ON PURPOSE. A local bypass is an env var in one
# person's shell history; the CI bypass is a LABEL on the pull request, visible
# to whoever reviews it. That is the point of having a CI half at all — without
# it PUSH_WITHOUT_TESTS=1 is an override with nothing downstream to catch it.
#
# Environment (GitHub Actions supplies all three; see
# templates/workflows/tdd-pairing.yml):
#   BASE_SHA           the PR's base commit
#   HEAD_SHA           the PR's head commit
#   GITHUB_EVENT_PATH  the event payload; the label list is read from HERE
#                      rather than from the API, so this needs no token and no
#                      network call.
#
# THE ONE NODE DEPENDENCY IN THE KIT'S CORE, and it is confined to this file:
# reading a label out of the JSON payload needs a JSON parser. Every GitHub
# runner ships node, and the workflow template pins a version. Without node the
# label lookup FAILS CLOSED — not exempt — so a missing parser can never turn a
# red gate green.
#
# Exit codes:  0 paired, exempt, or the guard is unconfigured · 1 unpaired
#              source change · 2 the gate could not run (missing range,
#              unresolvable merge base). A gate that cannot run must not report
#              green, so 2 fails the job · 3 POLICY_BASE is set and the guards
#              policy cannot be read at it: failed closed, which fails the job.
#
# THE FORWARD (PRD-18, T-118; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `tdd-pairing-guard-ci`, which this file runs with the same
# arguments and streams. The pairing rule runs inside the same program, and the label lookup is still
# node's, run by the program: without node it is not exempt.
# With no program on PATH it prints one line naming the install command and
# exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x tdd-pairing-guard-ci: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc tdd-pairing-guard-ci "$@"
