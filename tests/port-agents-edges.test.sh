#!/bin/sh
# tests/port-agents-edges.test.sh — what the tier resolver's port added beside
# the sh tools' behaviour (PRD-18, T-126).
#
# tests/port-agents.test.sh, approved before the build, holds the program to
# the sh resolver and its wrapper. Three things it does not reach:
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
#   author of another family, as the sh wrapper did (#1197's review, M-1).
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

t_done "port-agents-edges"
