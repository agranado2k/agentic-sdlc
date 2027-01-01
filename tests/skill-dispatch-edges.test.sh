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
#   gone. The sh tool left that to the shell it ran on.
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

t_done "skill dispatcher edges"
