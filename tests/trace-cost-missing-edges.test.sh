#!/bin/sh
# tests/trace-cost-missing-edges.test.sh — the edges of the cost summary's
# missing-usage count that tests/trace-cost-missing.test.sh, T-147's approved
# and held acceptance suite, does not drive (PRD-21, factory ticket T-147;
# reliability/R12, R13, R14).
#
# - none missing prints no `cost:` line, whatever the policy says;
# - a unit with one token-bearing event is not missing, whichever came first,
#   and an event with no subject is a unit of its own;
# - an event saying nothing is new since a message an earlier event counted
#   is a unit whose usage was read, in a window without that earlier event;
# - a total that is `unpriced` stays so, with the count beside it;
# - a threshold that is no whole percentage, or a policy that cannot be read
#   at the base, allows none missing: the cost is unknown, stderr says why,
#   the exit stays 0, and nothing in the policy is run;
# - only the policy sets the threshold, never the environment;
# - TRACE_CONFIG's file is read at the base when it is the repository's, and
#   as given when it lies outside.
#
# THE SEAM: `sh scripts/trace.sh summary` in a fixture repository holding
# this tree's scripts/, its stdout and stderr read. The program is built from
# this tree; no build FAILS every case.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/trace-cost-missing-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
mkdir -p "$SCRATCH/bin" "$SCRATCH/home"
ln -s "$BIN" "$SCRATCH/bin/agentic-sdlc"
# Every agent CLI is a stand-in that leaves a mark when called.
for _cli in claude codex gemini opencode cursor-agent aider; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$_cli" "$SCRATCH/agent-calls" >"$SCRATCH/bin/$_cli"
	chmod +x "$SCRATCH/bin/$_cli"
done

FX="$SCRATCH/fx"
mkdir -p "$FX"
t_git_identity "$FX" "Cost Fixture" "fixture@example.invalid"
cp -R "$ROOT/scripts" "$FX/scripts"

# policy <file> <line…> — a trace policy pricing one model, and the lines given.
policy() {
	_po=$1
	shift
	printf '%s\n' "TRACE_DIR=''" "TRACE_PRICE_PRICED='1,0,0,0'" "$@" >"$_po"
}
SHIPPED="$FX/scripts/trace.config.sh"
policy "$SHIPPED" "TRACE_USAGE_MISSING_PCT='5'"
policy "$FX/scripts/twin.config.sh" "TRACE_USAGE_MISSING_PCT='20'"
git -C "$FX" add -A
git -C "$FX" commit -q -m "chore: the fixture"

# ev <kind> <subject|-> <model|-> — one event; `-` as the model is no usage.
TD="$SCRATCH/trace"
ev() {
	EV_N=$((EV_N + 1))
	_ev_s=
	_ev_t=',"outcome":"fail"'
	[ "$2" = - ] || _ev_s=",\"subject\":\"$2\""
	[ "$3" = - ] || _ev_t=",\"model\":\"$3\",\"tok_in\":1000000,\"tok_out\":0"
	printf '{"v":1,"ts":"2026-12-05T09:00:00Z","id":"20261205T090000Z-%d-0000abcd","kind":"%s"%s%s}\n' \
		"$EV_N" "$1" "$_ev_s" "$_ev_t" >>"$TD/events/2026-12-05.jsonl"
}
# trace <spawns with usage> — a fresh trace holding that many priced spawns.
trace() {
	rm -rf "$TD"
	mkdir -p "$TD/events"
	printf '1\n' >"$TD/SCHEMA"
	EV_N=0
	_tr=0
	while [ "$_tr" -lt "$1" ]; do
		_tr=$((_tr + 1))
		ev agent.stop "agent:a$_tr" priced
	done
}

# summary [<NAME=value>…] — the summary in the fixture, under those variables.
summary() {
	t_exec sh -c 'cd "$1" && shift && exec "$@"' sh "$FX" \
		env -u TRACE_CONFIG -u POLICY_BASE -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT \
		-u TRACE_QUIET -u AGENTIC_SDLC_SCRIPT -u GIT_DIR -u GIT_WORK_TREE \
		PATH="$SCRATCH/bin:$PATH" HOME="$SCRATCH/home" GIT_CEILING_DIRECTORIES="$SCRATCH" \
		AGENTIC_SDLC_FEED=off TRACE_DIR="$TD" "$@" sh scripts/trace.sh summary
}
# reads <label> <TOTAL's cost> <the cost: line, or nothing> [<stderr holds>]
reads() {
	_re_t=$(printf '%s\n' "$T_OUT" | awk '$1 == "TOTAL" { print $NF }')
	_re_c=$(printf '%s\n' "$T_OUT" | grep '^cost:')
	_re_e=yes
	[ -z "${4:-}" ] || printf '%s\n' "$T_ERR" | grep -qF -- "$4" || _re_e=no
	if [ "$T_STATUS" = 0 ] && [ "$_re_t" = "$2" ] && [ "$_re_c" = "$3" ] && [ "$_re_e" = yes ]; then
		pass "$1"
	else
		fail "$1: exit $T_STATUS, TOTAL '$_re_t', line '$_re_c', stderr '$T_ERR'"
	fi
}

banner "reliability/R12 — what counts as missing"
trace 3
summary
reads "none missing: no cost: line" 3.000000 ""
summary POLICY_BASE=no-such-ref
reads "none missing needs no threshold, so an unreadable base changes nothing" 3.000000 ""
trace 1
ev agent.stop agent:late -
ev agent.stop agent:late priced
ev session.usage session:s1 priced
ev session.usage session:s1 -
summary
reads "a spawn and a session with one token-bearing event each, in either order, are not missing" 3.000000 ""
trace 2
printf '{"v":1,"ts":"2026-12-05T10:00:00Z","id":"20261205T100000Z-9-0000abcd","kind":"session.usage","subject":"session:s1","data":{"last_msg":"msg_01","msgs":"0"}}\n' \
	>>"$TD/events/2026-12-05.jsonl"
summary
reads "a session with nothing new since an earlier read is not missing" 2.000000 ""
trace 38
ev agent.stop - -
ev agent.stop - -
summary
reads "two stops with no subject are two units: 2 of 40 is 5%" 38.000000 "cost: 38.000000 (2 missing)"
ev agent.stop - -
summary
reads "a third is 3 of 41, above it" unknown "cost: unknown (3 missing)"
trace 19
ev note ticket:T-07 -
ev agent.stop agent:gone -
summary
reads "another kind without tokens is no unit: 1 of 20" 19.000000 "cost: 19.000000 (1 missing)"

banner "reliability/R14 — an unpriced total keeps its count"
trace 19
ev agent.stop agent:a1 mystery
ev agent.stop agent:gone -
summary
reads "a model with no price: unpriced, and the count" unpriced "cost: unpriced (1 missing)"

banner "reliability/R13 — a threshold that cannot be read allows none missing"
trace 99
ev agent.stop agent:gone -
summary
reads "1 of 100 under the shipped 5" 99.000000 "cost: 99.000000 (1 missing)"
for v in '' 5.5 -1 101 05 five; do
	policy "$SHIPPED" "TRACE_USAGE_MISSING_PCT='$v'"
	summary
	reads "TRACE_USAGE_MISSING_PCT='$v' is refused" unknown "cost: unknown (1 missing)" "TRACE_USAGE_MISSING_PCT='$v' is not a whole percentage"
done
policy "$SHIPPED" "TRACE_USAGE_MISSING_PCT='0'"
summary
reads "0 allows none" unknown "cost: unknown (1 missing)"
policy "$SHIPPED" "TRACE_USAGE_MISSING_PCT='0'"
summary TRACE_USAGE_MISSING_PCT=100
reads "the environment does not loosen the policy's 0" unknown "cost: unknown (1 missing)"
policy "$SHIPPED"
summary TRACE_USAGE_MISSING_PCT=0
reads "nor stands in for a policy that names none" 99.000000 "cost: 99.000000 (1 missing)"

rm "$SHIPPED"
summary
reads "no policy file at all" unknown "cost: unknown (1 missing)" "there is no trace policy file"

git -C "$FX" checkout -q -b broken
policy "$SHIPPED" "touch '$SCRATCH/ran'" "TRACE_USAGE_MISSING_PCT='50'"
git -C "$FX" commit -q -am "chore: a policy with a command"
git -C "$FX" checkout -q -b absent main
git -C "$FX" rm -q scripts/trace.config.sh
git -C "$FX" commit -q -m "chore: no trace policy"
git -C "$FX" checkout -q main
policy "$SHIPPED" "TRACE_USAGE_MISSING_PCT='50'"
summary POLICY_BASE=no-such-ref
reads "a base that names no commit" unknown "cost: unknown (1 missing)" "fail-closed no-base scripts/trace.config.sh"
summary POLICY_BASE=absent
reads "a base with no trace policy" unknown "cost: unknown (1 missing)" "fail-closed missing scripts/trace.config.sh"
summary POLICY_BASE=broken
reads "a base whose policy holds a command" unknown "cost: unknown (1 missing)" "scripts/trace.config.sh:3 at broken is not an assignment"
[ ! -e "$SCRATCH/ran" ] && pass "the command in the base's policy never ran" || fail "the base's policy was run"

banner "reliability/R13 — TRACE_CONFIG's file, at the base when it is the repository's"
trace 9
ev agent.stop agent:gone -
policy "$FX/scripts/twin.config.sh" "TRACE_USAGE_MISSING_PCT='50'"
summary TRACE_CONFIG=scripts/twin.config.sh
reads "the twin in the working tree, no base: 50%" 9.000000 "cost: 9.000000 (1 missing)"
policy "$FX/scripts/twin.config.sh" "TRACE_USAGE_MISSING_PCT='5'"
summary TRACE_CONFIG=scripts/twin.config.sh
reads "the twin in the working tree at 5%" unknown "cost: unknown (1 missing)"
summary TRACE_CONFIG=scripts/twin.config.sh POLICY_BASE=main
reads "the twin at the base: 20%" 9.000000 "cost: 9.000000 (1 missing)"
policy "$SCRATCH/outside.sh" "TRACE_USAGE_MISSING_PCT='50'"
summary TRACE_CONFIG="$SCRATCH/outside.sh" POLICY_BASE=main
reads "a policy outside the repository is read as given" 9.000000 "cost: 9.000000 (1 missing)"

[ ! -e "$SCRATCH/agent-calls" ] && pass "no agent CLI was called" || fail "an agent CLI was called: $(cat "$SCRATCH/agent-calls")"

t_done "trace-cost-missing-edges"
