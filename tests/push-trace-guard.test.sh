#!/bin/sh
# tests/push-trace-guard.test.sh — the pre-push hook refuses a claim-branch
# push with no trace run for its ticket (factory ticket T-184, the kit's
# ADR-0052).
#
# A claim branch is `<type>/t-<digits>-<slug>`, the digits as a canonical
# factory id spells them, and names the ticket `T-<digits>`. While the trace is
# configured (`trace.sh dir` prints a directory), the hook lets such a push
# through only when the trace holds a `ticket.start` for `ticket:T-<digits>`
# recorded inside a run. Unconfigured, on any other branch, or with the loud
# bypass PUSH_WITHOUT_TRACE=1, the hook behaves as it did.
#
# Every case runs the real hook the way git runs it — the ref lines on stdin,
# from inside a throwaway repository holding the real scripts/trace.sh — with
# the docs gate bypassed (a fixture has no docs to gate) and no pairing guard.
#
# Usage: sh tests/push-trace-guard.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)

# shellcheck source=./lib.sh
. "$KIT/tests/lib.sh"
t_init

# The agent harness's own identity would join a fixture's runs to the
# operator's live session; the hook under test must not depend on who runs it.
unset CLAUDE_CODE_SESSION_ID CLAUDECODE PUSH_WITHOUT_TRACE GUARDS_CONFIG

ZERO=0000000000000000000000000000000000000000

CONFIGURED="TRACE_DIR='.trace'
TRACE_NUMBERED_TYPES='ticket pr'
TRACE_FACTORY_IDS='ticket=T'
"
OFF="TRACE_DIR=''
TRACE_NUMBERED_TYPES=''
TRACE_FACTORY_IDS=''
"

# fixture <trace policy> — a repository holding the kit's hook and trace
# script, with <trace policy> as its shipped scripts/trace.config.sh; sets
# REPO and HEAD_SHA.
fixture() {
	t_repo
	mkdir -p "$REPO/.githooks" "$REPO/scripts"
	cp "$KIT/.githooks/pre-push" "$REPO/.githooks/pre-push"
	cp "$KIT/scripts/trace.sh" "$REPO/scripts/trace.sh"
	t_write "$REPO" "scripts/trace.config.sh" "$1"
	t_write "$REPO" ".gitignore" ".trace/
"
	HEAD_SHA=$(t_commit "$REPO" "feat: a change")
}

# push <branch> [<env assignment>…] — runs the hook for a push of <branch>
# as a new remote branch, under t_exec.
push() {
	_p_branch=$1
	shift
	t_exec env "$@" PUSH_WITHOUT_DOCS=1 sh -c "cd '$REPO' && printf 'refs/heads/%s %s refs/heads/%s %s\n' '$_p_branch' '$HEAD_SHA' '$_p_branch' '$ZERO' | sh .githooks/pre-push origin git@example.invalid:x.git"
}

# trace <args…> — the fixture's own trace script, run in the fixture.
trace() { (cd "$REPO" && sh scripts/trace.sh "$@" >/dev/null 2>&1); }

# refusals — the number of `x pre-push` lines the last run printed.
refusals() { printf '%s\n' "$T_ERR" | grep -c '^x pre-push' || :; }

REFUSAL="x pre-push: no trace run for T-07 — begin one and record its ticket.start (/implement step 1): sh scripts/trace.sh begin implement subject=ticket:T-07"

# ---------------------------------------------------------------------------
banner "RED: a claim-branch push with the trace configured and no run is refused"

fixture "$CONFIGURED"
push feat/t-07-add-login
expect_status 1 "the push of feat/t-07-add-login is refused"
expect_err_has "$REFUSAL" "with the one line naming T-07 and the command that begins its run"
[ "$(refusals)" = 1 ] && pass "and exactly one refusal line" || fail "expected one 'x pre-push' line, got $(refusals)"
expect_unsaid "PUSH_WITHOUT_DOCS" "refused before the docs gate runs"
expect_unsaid "PUSH_WITHOUT_TRACE" "the refusal does not offer the bypass"

trace emit kind=ticket.start subject=ticket:T-07 tier=implementer outcome=read reason=outside-any-run
push feat/t-07-add-login
expect_status 1 "a ticket.start recorded outside any run does not count"

trace begin implement subject=ticket:T-08
trace emit kind=ticket.start subject=ticket:T-08 tier=implementer outcome=read reason=another-ticket
push feat/t-07-add-login
expect_status 1 "a run for another ticket does not count"

trace begin implement subject=ticket:T-07
push feat/t-07-add-login
expect_status 1 "a run begun for the ticket with no ticket.start does not count"

fixture "$CONFIGURED"
push fix/t-184-push-trace-guard
expect_status 1 "any type word: fix/t-184-… is a claim branch too"
expect_err_has "no trace run for T-184" "naming T-184"

# ---------------------------------------------------------------------------
banner "GREEN: a matching run lets the push through"

fixture "$CONFIGURED"
trace begin implement subject=ticket:T-07
trace emit kind=ticket.start subject=ticket:T-07 tier=implementer outcome=read reason=the-stamp
push feat/t-07-add-login
expect_status 0 "a run whose ticket.start names T-07 lets the push through"
expect_unsaid "x pre-push"

# ---------------------------------------------------------------------------
banner "GREEN: an unconfigured trace behaves as today"

fixture "$OFF"
push feat/t-07-add-login
expect_status 0 "the trace off, the claim branch is pushed"
expect_unsaid "x pre-push"

fixture "$CONFIGURED"
push feat/t-07-add-login TRACE_DIR=
expect_status 0 "TRACE_DIR='' in the environment, the documented off, is unconfigured too"

# ---------------------------------------------------------------------------
banner "GREEN: a branch that is not a claim branch behaves as today"

fixture "$CONFIGURED"
for b in main feat/add-login feat/t-7-add-login feat/t-07 feat/t-0123-x docs/t-x-slug FEAT/t-07-x; do
	push "$b"
	expect_status 0 "$b is not a claim branch: pushed"
done

# The hook holds the claim shape itself, not through the trace's subject
# check: with `ticket` an open subject type, the trace would answer for
# T-7 or T-0123, and the hook must still read neither as a claim.
fixture "TRACE_DIR='.trace'
"
for b in feat/t-7-add-login feat/t-0123-x feat/t-1234567-x; do
	push "$b"
	expect_status 0 "$b is not a claim branch even where the trace takes any ticket reference"
done
push feat/t-07-add-login
expect_status 1 "…while feat/t-07-add-login still is, under the same policy"

# A deleted remote ref carries nothing outgoing.
t_exec env PUSH_WITHOUT_DOCS=1 sh -c "cd '$REPO' && printf '(delete) %s refs/heads/feat/t-07-add-login %s\n' '$ZERO' '$HEAD_SHA' | sh .githooks/pre-push origin git@example.invalid:x.git"
expect_status 0 "deleting a claim branch on the remote is pushed"

# ---------------------------------------------------------------------------
banner "GREEN: the loud bypass, and its log"

fixture "$CONFIGURED"
push feat/t-07-add-login PUSH_WITHOUT_TRACE=1
expect_status 0 "PUSH_WITHOUT_TRACE=1 lets the claim branch through"
expect_err_has "WARNING  PUSH_WITHOUT_TRACE=1 — trace-run guard BYPASSED for this push." "and says so on stderr, as PUSH_WITHOUT_DOCS does"
expect_unsaid "x pre-push"

push feat/t-07-add-login PUSH_WITHOUT_DOCS=1
expect_status 1 "PUSH_WITHOUT_DOCS does not reach the trace-run guard: each bypass is narrow"

# ---------------------------------------------------------------------------
banner "The kit's own trace policy: the hook reads it where the kit-only file exists"

fixture "$OFF"
t_write "$REPO" "scripts/trace.kit.config.sh" "$CONFIGURED"
push feat/t-07-add-login
expect_status 1 "with the shipped policy empty and the kit-only one configured, the push is refused"
expect_err_has "sh scripts/trace.kit.sh begin implement subject=ticket:T-07" "naming the kit wrapper (AGENTS.md hard rule 10)"

push feat/t-07-add-login "TRACE_CONFIG=$REPO/scripts/trace.config.sh"
expect_status 0 "an exported TRACE_CONFIG wins over the kit-only selection"

# The guard's other checks are untouched: the pairing-guard and docs-gate
# sections of the hook still follow it.
grep -q 'PUSH_WITHOUT_DOCS' "$KIT/.githooks/pre-push" && grep -q 'PUSH_WITHOUT_TESTS' "$KIT/.githooks/pre-push" &&
	pass "the hook still carries both other bypasses" ||
	fail "the hook lost a bypass"

# ---------------------------------------------------------------------------
banner "/implement re-reads itself after a compaction or a resume"

SKILL="$KIT/.agents/skills/implement/SKILL.md"
grep -qF '**After a context compaction or a resume, re-read this file and run `sh scripts/trace.sh current` before continuing**' "$SKILL" &&
	pass "/implement's step 1 says to re-read SKILL.md and run trace.sh current after a compaction or a resume" ||
	fail "/implement's SKILL.md lost the re-read-after-resume rule"
grep -qF 'It printing nothing, begin the run, then record `ticket.start` `outcome=resumed`' "$SKILL" &&
	pass "and, with no run open, to begin one and record its ticket.start" ||
	fail "/implement's SKILL.md does not say to begin a run when current prints nothing"

t_done "push-trace-guard"
