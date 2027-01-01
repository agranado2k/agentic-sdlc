#!/bin/sh
# tests/skill-dispatch-edges.test.sh — the two things the skill dispatcher's
# port does that its sh tool did not (T-124).
#
# tests/port-skill-dispatch.test.sh holds the port to the sh tool byte for
# byte, so what the port changed on purpose needs a suite of its own:
#
# - a /review-pr worker on another agent harness reads an untrusted diff, as
#   the verifier does, so none of the forge's four token variables reaches it
#   (ADR-0009). The sh tool removed them for the verifier alone. Any other
#   skill's worker keeps them, which is also the control: the stand-in can see
#   them;
# - a TERM while the worker runs is passed on to it; the dispatch then ends on
#   the signal's status with its staged contract and the worker's own scratch
#   gone. The sh tool left that to the shell it ran on. One that comes while
#   the dispatch is still working towards a worker starts none, and one during
#   the verifier's walk records no verifier as unavailable.
#
# HERMETIC. The program is built from this tree, and FAILS naming why where it
# cannot be. The kit is a scratch copy on a stand-in policy, the agent harness
# a stand-in that echoes, the release feed off; no model is ever spawned.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/skill-dispatch-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

banner "A scratch kit, its reviewer a stand-in on another agent harness"
mkdir -p "$SCRATCH/bin"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	ln -s "$BIN" "$SCRATCH/bin/agentic-sdlc"
	pass "built this tree's program"
else
	fail "$BIN"
fi
PATH="$SCRATCH/bin:$PATH"
export PATH
TREE="$SCRATCH/kit"
t_kit_tree "$ROOT" "$TREE"
t_git_identity "$TREE" t t@t
t_commit "$TREE" base >/dev/null
git -C "$TREE" checkout -qb feat/under-review
printf 'a reviewed line\n' >"$TREE/reviewed.txt"
t_commit "$TREE" 'feat: under review' >/dev/null
# The stand-in: says which forge tokens it was handed, and with EDGE_HOLD set
# marks that file and stays until it is ended.
cat >"$SCRATCH/harness" <<'EOF'
#!/bin/sh
[ -z "${EDGE_RAN:-}" ] || : >"$EDGE_RAN"
echo "TOKENS: ${GH_TOKEN:-unset} ${GITHUB_TOKEN:-unset} ${GH_ENTERPRISE_TOKEN:-unset} ${GITHUB_ENTERPRISE_TOKEN:-unset}"
[ -z "${EDGE_HOLD:-}" ] || { echo $$ >"$EDGE_HOLD"; exec sleep 60; }
EOF
chmod +x "$SCRATCH/harness"
cat >"$TREE/scripts/agents.kit.edge.config.sh" <<EOF
AGENT_HARNESSES='stub'
AGENT_HARNESS_STUB_CMD='$SCRATCH/harness {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_TIER_REVIEWER='stub:model-r'
AGENT_TIER_IMPLEMENTER='stub:model-i'
AGENT_TIER_MECHANICAL='stub:model-m'
AGENT_CASCADE_MECHANICAL='stub:model-c'
EOF
printf "TRACE_DIR=''\n" >"$TREE/scripts/trace.kit.config.sh"

# edge <command…> — run in the scratch kit under the stand-in policy, all four
# token variables set. It is `exec`'d by every caller's own subshell, so a
# backgrounded call's pid is the dispatch's own.
edge() {
	exec env -u TRACE_CONFIG -u TRACE_DIR -u TRACE_PARENT -u AGENTS_CONFIG -C "$TREE" AGENTIC_SDLC_FEED=off \
		AGENT_HARNESS_SELF=edge AGENT_SESSION_MODEL=model-i TRACE_QUIET=1 TRACE_RUN=20260101T000000Z-1-0a1b2c3d \
		GH_TOKEN=forge-secret GITHUB_TOKEN=forge-secret GH_ENTERPRISE_TOKEN=forge-secret \
		GITHUB_ENTERPRISE_TOKEN=forge-secret "$@"
}
edge_out() { (edge "$@"); }
REVIEW='sh scripts/skill-dispatch.kit.sh review-pr --set BRANCH=feat/under-review --set BASE=main --prompt spec'

banner "A reviewing worker holds no forge credential"
t_exec edge_out sh scripts/skill-dispatch.kit.sh tdd --tier implementer --prompt x
case "$T_STATUS $T_OUT" in
'0 '*'TOKENS: forge-secret forge-secret forge-secret forge-secret'*) pass "the control: any other skill's worker is handed all four, as before" ;;
*) fail "the control worker (exit $T_STATUS) saw: $(printf '%s\n' "$T_OUT" | grep TOKENS) $T_ERR" ;;
esac
# shellcheck disable=SC2086
t_exec edge_out $REVIEW
case "$T_STATUS $T_OUT" in
'0 '*'TOKENS: unset unset unset unset'*) pass "a dispatched /review-pr worker is handed none of the four" ;;
*) fail "the /review-pr worker (exit $T_STATUS) saw: $(printf '%s\n' "$T_OUT" | grep TOKENS) $T_ERR" ;;
esac

banner "A TERM ends the worker with the dispatch, and leaves no scratch"
E_TMP="$SCRATCH/edge-tmp"
mkdir -p "$E_TMP"
# shellcheck disable=SC2086
edge TMPDIR="$E_TMP" EDGE_HOLD="$SCRATCH/held" $REVIEW >/dev/null 2>&1 &
e_pid=$!
e_wait=0
while [ ! -s "$SCRATCH/held" ] && [ "$e_wait" -lt 150 ]; do sleep 0.2; e_wait=$((e_wait + 1)); done
[ -s "$SCRATCH/held" ] && pass "the worker is running" || fail "the held worker never started — the legs below are blind"
e_worker=$(cat "$SCRATCH/held" 2>/dev/null)
ls -d "$E_TMP"/skill-dispatch.* >/dev/null 2>&1 && pass "its contract is staged in scratch" ||
	fail "no staged contract in scratch: $(ls "$E_TMP" | tr '\n' ' ')"
kill -TERM "$e_pid"
wait "$e_pid"
e_status=$?
[ "$e_status" = 143 ] && pass "the dispatch ends on the signal's status, 143" || fail "the dispatch exited $e_status, not 143"
[ -z "$(ls "$E_TMP")" ] && pass "every scratch directory is gone" || fail "left in scratch: $(ls "$E_TMP" | tr '\n' ' ')"
if [ -n "$e_worker" ] && ! kill -0 "$e_worker" 2>/dev/null; then
	pass "and the worker is gone"
else
	fail "the worker ($e_worker) outlived its dispatch"
	[ -z "$e_worker" ] || kill "$e_worker" 2>/dev/null
fi

banner "A TERM before the worker starts none"
# The cascade's first step under its scratch policy asks the resolver, whose
# stand-in holds there until it is released.
mv "$TREE/scripts/agents.lib.sh" "$TREE/scripts/agents.lib.real.sh"
cat >"$TREE/scripts/agents.lib.sh" <<'EOF'
case "${EDGE_STEP:-}:${AGENTS_CONFIG:-}" in
?*:*/cheap.config.sh)
	: >"$EDGE_STEP"
	n=0
	while [ ! -e "$EDGE_STEP.go" ] && [ "$n" -lt 150 ]; do sleep 0.2; n=$((n + 1)); done
	;;
esac
. "${0%/*}/agents.lib.real.sh"
EOF
git -C "$TREE" worktree add -q "$SCRATCH/wt" -b chore/rung main
printf '## Acceptance\n\nthe oracle: `sh scripts/check.sh`\n' >"$SCRATCH/ticket.md"
S_TMP="$SCRATCH/step-tmp"
mkdir -p "$S_TMP"
edge TMPDIR="$S_TMP" EDGE_STEP="$SCRATCH/step" EDGE_RAN="$SCRATCH/ran" \
	sh scripts/skill-dispatch.kit.sh implement --tier mechanical --ticket-file "$SCRATCH/ticket.md" \
	--worktree "$SCRATCH/wt" --base main --prompt x >/dev/null 2>"$SCRATCH/step.err" &
s_pid=$!
s_wait=0
while [ ! -e "$SCRATCH/step" ] && [ "$s_wait" -lt 150 ]; do sleep 0.2; s_wait=$((s_wait + 1)); done
[ -e "$SCRATCH/step" ] && pass "the dispatch is at a step before its first worker" ||
	fail "the cascade never reached the held step: $(cat "$SCRATCH/step.err")"
kill -TERM "$s_pid"
: >"$SCRATCH/step.go"
wait "$s_pid"
s_status=$?
[ "$s_status" = 143 ] && pass "it ends on the signal's status, 143" || fail "it exited $s_status, not 143"
[ ! -e "$SCRATCH/ran" ] && pass "and no worker was started" || fail "a worker was started after the TERM"
[ -z "$(ls "$S_TMP")" ] && pass "and its scratch is gone" || fail "left in scratch: $(ls "$S_TMP" | tr '\n' ' ')"

banner "A TERM during the verifier's walk records no verdict"
# The walk's stand-in holds, then ends as one a signal to the whole process
# group ended: nothing printed, not 0.
mv "$TREE/scripts/agents.kit.sh" "$TREE/scripts/agents.kit.real.sh"
cat >"$TREE/scripts/agents.kit.sh" <<'EOF'
if [ "${1:-}" = --rung ]; then
	: >"$EDGE_STEP"
	n=0
	while [ ! -e "$EDGE_STEP.go" ] && [ "$n" -lt 150 ]; do sleep 0.2; n=$((n + 1)); done
	exit 143
fi
. "${0%/*}/agents.kit.real.sh"
EOF
printf "TRACE_DIR='%s'\n" "$SCRATCH/trace" >"$TREE/scripts/trace.kit.config.sh"
VERIFY='sh scripts/skill-dispatch.kit.sh review-pr --tier reviewer --domain cross-provider --pr 7 --set BRANCH=feat/under-review --set BASE=main --prompt spec'
unavailable() { cat "$SCRATCH"/trace/events/*.jsonl 2>/dev/null | grep -c '"kind":"verify.verdict"'; }
# shellcheck disable=SC2086
edge EDGE_STEP="$SCRATCH/walk" $VERIFY >/dev/null 2>"$SCRATCH/walk.err" &
w_pid=$!
w_wait=0
while [ ! -e "$SCRATCH/walk" ] && [ "$w_wait" -lt 150 ]; do sleep 0.2; w_wait=$((w_wait + 1)); done
[ -e "$SCRATCH/walk" ] && pass "the verifier is at its walk" || fail "the verifier never reached its walk: $(cat "$SCRATCH/walk.err")"
kill -TERM "$w_pid"
: >"$SCRATCH/walk.go"
wait "$w_pid"
w_status=$?
[ "$w_status" = 143 ] && pass "it ends on the signal's status, 143" || fail "it exited $w_status, not 143"
[ "$(unavailable)" = 0 ] && pass "and records no verify.verdict" || fail "an interrupted walk recorded a verifier as unavailable"
# The control: the same walk, not interrupted, is the recorded absence.
# shellcheck disable=SC2086
t_exec edge_out EDGE_STEP="$SCRATCH/walk" $VERIFY
[ "$T_STATUS" = 6 ] && [ "$(unavailable)" = 1 ] && pass "the control: a walk that names none exits 6 and is recorded once" ||
	fail "the control exited $T_STATUS with $(unavailable) verdicts: $T_ERR"

banner "A passed rung whose author cannot be recorded stops"
# The author is what the diff's review is resolved against (ADR-0030), so a
# cascade that lost it is no pass. A directory holds the record's name.
mkdir -p "$SCRATCH/wt/tests"
echo 'exit 0' >"$SCRATCH/wt/tests/edge-oracle.sh"
echo 'exit 0' >"$SCRATCH/wt/scripts/guards.kit.sh"
t_commit "$SCRATCH/wt" 'test: a green oracle and guard' >/dev/null
printf '## Acceptance\n\nthe oracle: `sh tests/edge-oracle.sh`\n' >"$SCRATCH/green.md"
CASCADE="sh scripts/skill-dispatch.kit.sh implement --tier mechanical --ticket-file $SCRATCH/green.md --worktree $SCRATCH/wt --base chore/rung --prompt x"
AUTHOR="$(git -C "$SCRATCH/wt" rev-parse --absolute-git-dir)/skill-cascade-author"
# shellcheck disable=SC2086
t_exec edge_out $CASCADE
[ "$T_STATUS" = 0 ] && grep -q '^model=model-c$' "$AUTHOR" && pass "the control: a green rung passes and records its model" ||
	fail "the control exited $T_STATUS: $T_ERR"
rm -f "$AUTHOR"
mkdir "$AUTHOR"
# shellcheck disable=SC2086
t_exec edge_out $CASCADE
[ "$T_STATUS" = 2 ] && pass "with the record unwritable, the cascade exits 2" || fail "an unrecorded author exited $T_STATUS"
case "$T_ERR" in *"cannot record the rung's author"*) pass "and says why" ;; *) fail "it did not say why: $T_ERR" ;; esac

banner "A TERM once the cheap rung is red resets nothing"
rmdir "$AUTHOR"
echo 'exit 1' >"$SCRATCH/wt/tests/edge-oracle.sh"
t_commit "$SCRATCH/wt" 'test: a red oracle' >/dev/null
W_HEAD=$(git -C "$SCRATCH/wt" rev-parse HEAD)
# The trace holds while it records the escalation, the step before the reset.
mv "$TREE/scripts/trace.sh" "$TREE/scripts/trace.real.sh"
cat >"$TREE/scripts/trace.sh" <<'EOF'
case "${EDGE_ESC:-} $* " in
/*" outcome=escalated "*)
	: >"$EDGE_ESC"
	n=0
	while [ ! -e "$EDGE_ESC.go" ] && [ "$n" -lt 150 ]; do sleep 0.2; n=$((n + 1)); done
	;;
esac
. "${0%/*}/trace.real.sh"
EOF
# shellcheck disable=SC2086
edge EDGE_ESC="$SCRATCH/esc" $CASCADE --base main >/dev/null 2>"$SCRATCH/esc.err" &
x_pid=$!
x_wait=0
while [ ! -e "$SCRATCH/esc" ] && [ "$x_wait" -lt 150 ]; do sleep 0.2; x_wait=$((x_wait + 1)); done
[ -e "$SCRATCH/esc" ] && pass "the cheap rung is red and about to be reset" || fail "no escalation was recorded: $(cat "$SCRATCH/esc.err")"
kill -TERM "$x_pid"
: >"$SCRATCH/esc.go"
wait "$x_pid"
x_status=$?
[ "$x_status" = 143 ] && pass "it ends on the signal's status, 143" || fail "it exited $x_status, not 143"
[ "$(git -C "$SCRATCH/wt" rev-parse HEAD)" = "$W_HEAD" ] && pass "and the cheap rung's work is still there" ||
	fail "the worktree was reset after the stop"

banner "A review's cascade with no worker to reach leaves no scratch"
U_POLICY="$TREE/scripts/agents.kit.edge.config.sh"
sed "s|^AGENT_HARNESS_STUB_CMD=.*|AGENT_HARNESS_STUB_CMD='edge-no-such-program < {prompt_file}'|" "$U_POLICY" >"$SCRATCH/none.sh"
cat "$SCRATCH/none.sh" >"$U_POLICY"
U_TMP="$SCRATCH/none-tmp"
mkdir -p "$U_TMP"
# shellcheck disable=SC2086
t_exec edge_out TMPDIR="$U_TMP" $REVIEW --tier mechanical --ticket-file "$SCRATCH/green.md" --worktree "$SCRATCH/wt" --base main
case "$T_STATUS $T_ERR" in
69*'cascade refused'*) pass "the cascade gives way, and the plain dispatch is unreachable too, 69" ;;
*) fail "it exited $T_STATUS: $T_ERR" ;;
esac
[ -z "$(ls "$U_TMP")" ] && pass "every scratch directory is gone" || fail "left in scratch: $(ls "$U_TMP" | tr '\n' ' ')"

t_done "skill dispatcher edges"
