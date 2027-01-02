#!/bin/sh
# tests/port-agents-edges.test.sh — what the tier resolver's port added beside
# the sh tools' behaviour (PRD-18, T-126).
#
# tests/port-agents.test.sh, approved before the build, holds the program to
# the sh resolver and its wrapper. Five things it does not reach:
#
# - THE INVENTORY'S SHAPE FOR THE RESOLVER'S FILE (port/R8). The file is both
#   sourced and run, and its functions do more than ruling 2's one call: they
#   hand over unexported inputs and keep what came back. The checker takes that
#   and nothing looser, so each way to smuggle a command, a second answer or a
#   changed run line into the file is named, one edit at a time;
# - THE PROGRAM RUN WITH NO FORWARD. `AGENTIC_SDLC_SCRIPT` unset names no kit,
#   so both subcommands refuse, exit 2, and never read a policy under the
#   current directory (port/R4's reason: an answer there would be a stranger's);
# - THE FENCE OVER A REVIEWER WITH NO MODEL (ADR-0027). A tier may name an
#   agent harness alone. The fence then still withholds the fallback from an
#   author of another family, as the sh wrapper did (#1197's review, M-1);
# - A VERIFIER DISPATCH OVER A REFUSED POLICY (T-126). It ends with the
#   policy's 78, staging nothing and recording no verifier as unavailable;
# - THE BUDGET LIBRARY'S PLACE. It finds the policy from its own directory,
#   whatever git directory or work tree its caller inherited.
#
# HERMETIC. The program is built from this tree and FAILS naming why where it
# cannot be; the trees are scratch copies, the release feed off.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-agents-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

banner "The inventory names every loosening of the resolver's file"
INV="$SCRATCH/inv"
LIB="$ROOT/scripts/agents.lib.sh"
mkdir -p "$INV/scripts"
git init -q "$INV"
printf 'scripts/agents.lib.sh 4 rust\n' >"$INV/scripts/port-inventory.kit.txt"
# judged <file's label> <want> — the checker over $INV.
judged() {
	t_exec sh "$ROOT/scripts/port-inventory.kit.sh" "$INV"
	[ "$T_OUT" = "$2" ] && pass "$1" || fail "$1: the checker printed '$T_OUT', expected '$2' $T_ERR"
}
cp "$LIB" "$INV/scripts/agents.lib.sh"
judged "the file as it is, passes" ''
# edited <label> <from> <to> — the first <from> in the file made <to>.
edited() {
	FROM=$2 TO=$3 awk '
		!done && !/^#/ && (at = index($0, ENVIRON["FROM"])) {
			$0 = substr($0, 1, at - 1) ENVIRON["TO"] substr($0, at + length(ENVIRON["FROM"]))
			done = 1
		}
		{ print }
	' "$LIB" >"$INV/scripts/agents.lib.sh"
	if cmp -s "$LIB" "$INV/scripts/agents.lib.sh"; then
		fail "$1: the file no longer holds '$2', so this case edits nothing"
	else
		judged "$1" 'sh-body: scripts/agents.lib.sh'
	fi
}
# shellcheck disable=SC2016  # the edits are sh text
{
	edited "a step that evaluates the answer" 'return "$1"; }' 'eval "$1"; }'
	edited "a second call of the program" 'return "$1"; }' 'agentic-sdlc agents-lib resolve_tier; }'
	edited "a function that asks for another's answer" 'agents-lib resolve_tier' 'agents-lib agents_tier_names'
	edited "a function that asks nothing" 'AGENTIC_SDLC_SCRIPT= agentic-sdlc agents-lib agents_tier_names' "printf '%s\\n' \"\$_agents_said\""
	edited "the answer piped through a command" 'agents_tier_names; }' 'agents_tier_names | cat; }'
	edited "an input that runs a command" '_agents_here=${_agents_here-} AGENTS_CONFIG' '_agents_here=$(pwd) AGENTS_CONFIG'
	edited "an input whose default runs a command" '${AGENTS_CONFIG-}' '${AGENTS_CONFIG-$(pwd)}'
	edited "a table that runs a command" '_agents_said=' '_agents_said=$(date)'
	edited "a guard that returns success with no program" 'return 127' 'return 0'
	edited "a run line that runs something else" 'exec agentic-sdlc agents-lib "$@"' 'exec sh -x "$@"'
	edited "a run line that no longer knows a sourced file" '*:file | *:file:*) ;;' '*:none) ;;'
}

banner "The program run with no forward refuses, and reads no policy"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then pass "built this tree's program"; else fail "$BIN"; fi
STRANGER="$SCRATCH/stranger"
mkdir -p "$STRANGER/scripts"
printf "AGENT_TIER_PLANNER='a-strangers-model'\n" | tee "$STRANGER/scripts/agents.config.sh" >"$STRANGER/scripts/agents.kit.config.sh"
git init -q "$STRANGER"
for tool in agents-lib agents-kit; do
	t_exec env -u AGENTIC_SDLC_SCRIPT -u AGENTS_CONFIG -u AGENT_HARNESS_SELF -C "$STRANGER" "$BIN" "$tool" planner
	case "$T_STATUS|$T_OUT|$T_ERR" in
	"2||x $tool: run it through scripts/"*) pass "$tool with no forward: exit 2, one line, no model" ;;
	*) fail "$tool with no forward gave exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'" ;;
	esac
done

banner "The fence withholds the fallback when the reviewer names a harness and no model"
KITREPO="$SCRATCH/kit"
mkdir -p "$KITREPO/scripts"
cp "$ROOT/scripts/agents.kit.sh" "$KITREPO/scripts/"
git init -q "$KITREPO"
# fenced <serves> — the reviewer's answer to an author of another family.
fenced() {
	printf "AGENT_HARNESSES='far'\nAGENT_TIER_REVIEWER='far:'\nAGENT_TIER_REVIEWER_FALLBACK='v-strong-9'\nAGENT_KIT_REVIEWER_FALLBACK_SERVES='%s'\n" \
		"$1" >"$KITREPO/scripts/agents.kit.config.sh"
	t_exec env -u AGENT_HARNESS_SELF -u AGENT_UNREACHABLE_MODELS -u AGENTS_TIER_QUIET -C "$KITREPO" PATH="$(dirname "$BIN"):$PATH" \
		AGENT_SESSION_MODEL=v-other-1 sh scripts/agents.kit.sh --model reviewer
}
fenced any
[ "$T_STATUS:$T_OUT" = 0:v-strong-9 ] && pass "with no fence the walk reaches the fallback" ||
	fail "with no fence: exit $T_STATUS, '$T_OUT', expected v-strong-9 ($T_ERR)"
fenced own-family
[ "$T_STATUS:$T_OUT" = 0: ] && case $T_ERR in *"every reviewer candidate was skipped"*) true ;; *) false ;; esac &&
	pass "with the fence nothing is printed, and stderr says why" ||
	fail "the fence let '$T_OUT' through, exit $T_STATUS: $T_ERR"

banner "A verifier dispatch over a policy the walk refuses ends 78, unrecorded"
TREE="$SCRATCH/dispatch"
t_kit_tree "$ROOT" "$TREE"
t_git_identity "$TREE" t t@t
t_commit "$TREE" base >/dev/null
git -C "$TREE" checkout -qb feat/under-review
printf 'a reviewed line\n' >"$TREE/reviewed.txt"
t_commit "$TREE" 'feat: under review' >/dev/null
printf "TRACE_DIR='%s'\n" "$SCRATCH/trace" >"$TREE/scripts/trace.kit.config.sh"
# verify <policy text> — the dispatch under that policy, one line of policy a
# command that would leave a file.
verify() {
	printf '%s\n' "$1" >"$TREE/scripts/agents.kit.edge.config.sh"
	t_exec env -u TRACE_CONFIG -u TRACE_DIR -u TRACE_PARENT -u AGENTS_CONFIG -u AGENT_UNREACHABLE_MODELS -C "$TREE" \
		PATH="$(dirname "$BIN"):$PATH" AGENTIC_SDLC_FEED=off AGENT_HARNESS_SELF=edge AGENT_SESSION_MODEL=model-i \
		TRACE_QUIET=1 TRACE_RUN=20260101T000000Z-1-0a1b2c3d sh scripts/skill-dispatch.kit.sh review-pr --tier reviewer \
		--domain cross-provider --pr 7 --set BRANCH=feat/under-review --set BASE=main --prompt spec
}
verdicts() { cat "$SCRATCH"/trace/events/*.jsonl 2>/dev/null | grep -c '"kind":"verify.verdict"'; }
verify "AGENT_TIER_REVIEWER='model-r'
touch $SCRATCH/policy-ran"
[ "$T_STATUS" = 78 ] && [ -z "$T_OUT" ] && pass "the dispatch exits 78 and prints nothing" || fail "it exited $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
case $T_ERR in *"x scripts/agents.kit.edge.config.sh:2: not a comment"*) pass "stderr names the policy's line" ;; *) fail "stderr does not name the line: $T_ERR" ;; esac
[ "$(verdicts)" = 0 ] && pass "no verify.verdict is recorded" || fail "the refused policy was recorded as a verdict"
[ ! -e "$(git -C "$TREE" rev-parse --absolute-git-dir)/skill-verify/prompt" ] && pass "nothing is staged" || fail "a verifier's prompt was staged"
[ ! -e "$SCRATCH/policy-ran" ] && pass "and the line never ran" || fail "the policy's command ran"
verify "AGENT_TIER_REVIEWER='model-r'"
[ "$T_STATUS:$(verdicts)" = 6:1 ] && pass "the control: a policy that is read and names no verifier is exit 6, recorded once" ||
	fail "the control exited $T_STATUS with $(verdicts) verdicts: $T_ERR"

banner "The budget library reads its own repository's policy"
t_fake_host "$SCRATCH/host" 10008 2141820
for _b in own other; do
	mkdir -p "$SCRATCH/budget-$_b/scripts"
	git init -q "$SCRATCH/budget-$_b"
done
mkdir -p "$SCRATCH/budget-own/tools"
cp "$ROOT/scripts/budget.lib.sh" "$SCRATCH/budget-own/tools/"
printf "AGENT_BUDGET_TASKS_FLOOR='1041'\\nAGENT_BUDGET_TASKS_CEILING='1041'\\n" >"$SCRATCH/budget-own/scripts/agents.config.sh"
printf "AGENT_BUDGET_TASKS_FLOOR='1042'\\nAGENT_BUDGET_TASKS_CEILING='1042'\\n" >"$SCRATCH/budget-other/scripts/agents.config.sh"
# tasks [NAME=value…] — the task budget the library derives: the policy's one
# number, its floor and its ceiling both.
# shellcheck disable=SC2016  # the sourcing shell expands it
tasks() {
	env -i PATH="$PATH" HOME="$HOME" LC_ALL=C AGENT_DISPATCH_HOST_ROOT="$SCRATCH/host" "$@" sh -c '_budget_here=$1; . "$1/budget.lib.sh"; budget_derive' \
		lib "$SCRATCH/budget-own/tools" 2>/dev/null | sed -n 's/^tasks=//p'
}
[ "$(tasks)" = 1041 ] && pass "the control: its repository's policy" || fail "the control read '$(tasks)', expected 1041"
for _b in "GIT_WORK_TREE=$SCRATCH/budget-other" "GIT_DIR=$SCRATCH/budget-other/.git"; do
	got=$(tasks "$_b")
	[ "$got" = 1041 ] && pass "with ${_b%%=*} naming another repository, still its own" || fail "with ${_b%%=*} naming another repository it read '$got', expected 1041"
done

t_done "port-agents-edges"
