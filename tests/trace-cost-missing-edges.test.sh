#!/bin/sh
# tests/trace-cost-missing-edges.test.sh — the edges of the cost summary's
# missing-usage count that tests/trace-cost-missing.test.sh, T-147's approved
# and held acceptance suite, does not drive (PRD-21, factory tickets T-147 and
# T-251; reliability/R12, R13, R14).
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
#   as given when it lies outside;
# - a spawn or session that recorded no ending is missing once its run is
#   closed, crashed or closed as stale, and is not while its run is open;
# - a group row whose cost is partial ends on `partial`, and the CSV export's
#   cost cell reads `missing` on the events that should have held the usage.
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

# in_fx [<NAME=value>…] <command…> — the command in the fixture, under those
# variables, on the trace at TD.
in_fx() {
	t_exec sh -c 'cd "$1" && shift && exec "$@"' sh "$FX" \
		env -u TRACE_CONFIG -u POLICY_BASE -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT \
		-u TRACE_QUIET -u AGENTIC_SDLC_SCRIPT -u GIT_DIR -u GIT_WORK_TREE \
		PATH="$SCRATCH/bin:$PATH" HOME="$SCRATCH/home" GIT_CEILING_DIRECTORIES="$SCRATCH" \
		AGENTIC_SDLC_FEED=off TRACE_DIR="$TD" "$@"
}
# summary [<NAME=value>…] — the summary, under those variables.
summary() { in_fx "$@" sh scripts/trace.sh summary; }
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

# raw <kind> <fields after the kind, from the comma> [<schema>] — one event.
raw() {
	EV_N=$((EV_N + 1))
	printf '{"v":%s,"ts":"2026-12-05T09:30:00Z","id":"20261205T093000Z-%d-0000abcd","kind":"%s"%s}\n' \
		"${3:-1}" "$EV_N" "$1" "$2" >>"$TD/events/2026-12-05.jsonl"
}
# spawned <run> <outcome> — a spawn whose subject is that run: the agent
# dispatcher's `dispatched`, in the run R0 it was called from, its subject the
# worker's; a cascade's any other outcome, in its own run.
spawned() {
	_sp=$1
	[ "$2" != dispatched ] || _sp=$R0
	raw spawn ",\"skill\":\"review-pr\",\"subject\":\"run:$1\",\"run\":\"$_sp\",\"tier\":\"reviewer\",\"outcome\":\"$2\""
}
# spawn_end <run> [<more fields>] — the agent dispatcher's spawn.end.
spawn_end() { raw spawn.end ",\"subject\":\"run:$1\",\"run\":\"$R0\",\"outcome\":\"ok\"${2:-}"; }
R0=20261205T092900Z-1-0000bbbb
TOK=',"model":"priced","tok_in":1000000,"tok_out":0'
R1=20261205T093000Z-1-0000aaaa

# At 5 percent, so a window of 20 totals with one missing and one of 19 does not.
policy "$SHIPPED" "TRACE_USAGE_MISSING_PCT='5'"

banner "reliability/R12 — a dispatched worker recorded only as spawn and spawn.end"
trace 19
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"dispatched\""
summary
reads "a skill's own record of a dispatch is not a second worker" 19.000000 ""
raw session.start ",\"subject\":\"session:s1\",\"run\":\"$R1\""
summary
reads "nor does it make a session started in the skill's run its worker" 19.000000 "cost: 19.000000 (1 missing)"
# The agent dispatcher itself, its worker asking for the summary.
cat >"$SCRATCH/worker" <<'EOF'
#!/bin/sh
cat >/dev/null
sh scripts/trace.sh summary
EOF
chmod +x "$SCRATCH/worker"
printf '%s\n' "AGENT_HARNESSES='tr'" "AGENT_HARNESS_TR_CMD='$SCRATCH/worker < {prompt_file}'" \
	"AGENT_TIER_IMPLEMENTER='tr:'" >"$SCRATCH/agents.config.sh"
trace 19
in_fx AGENTS_CONFIG="$SCRATCH/agents.config.sh" TRACE_RUN="$R0" \
	sh scripts/agent-dispatch.sh implementer --prompt 'Count me.'
reads "a worker the agent dispatcher runs is not missing while it works" 19.000000 ""
[ "$(grep -c '"kind":"spawn' "$TD/events/"*.jsonl | awk -F: '{ n += $NF } END { print n }')" = 2 ] ||
	fail "the agent dispatcher recorded no spawn and spawn.end pair"
summary
reads "it is once the dispatch is over, with no usage recorded" 19.000000 "cost: 19.000000 (1 missing)"
trace 19
spawned "$R1" dispatched
spawn_end "$R1"
raw run.end ",\"run\":\"$R1\",\"outcome\":\"ok\""
summary
reads "it is missing, and one of the window's units: 1 of 20" 19.000000 "cost: 19.000000 (1 missing)"
raw session.usage ",\"subject\":\"session:w1\",\"run\":\"$R1\"$TOK"
summary
reads "its own session's usage, in its run, is its usage" 20.000000 ""
trace 19
spawned "$R1" dispatched
raw session.start ",\"subject\":\"session:w1\",\"run\":\"$R1\""
summary
reads "a worker whose session started and wrote no usage is missing once" 19.000000 "cost: 19.000000 (1 missing)"
mkdir -p "$TD/current"
echo w1 >"$TD/current/4c22a75b"
summary
reads "its run closed, and its session the last of its checkout: still missing" 19.000000 "cost: 19.000000 (1 missing)"
trace 19
spawned "$R1" dispatched
spawn_end "$R1" "$TOK"
summary
reads "tokens on its spawn.end are its usage too" 20.000000 ""
trace 19
spawn_end "$R1" "$TOK"
summary
reads "a spawn.end whose spawn the window does not hold is no unit, and its cost counts" 20.000000 ""
trace 18
spawned "$R1" dispatched
spawn_end "$R1" "$TOK"
ev agent.stop agent:gone -
summary
reads "and it is a unit of the window: 1 of 20" 19.000000 "cost: 19.000000 (1 missing)"
trace 18
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"in-session\"$TOK"
ev agent.stop agent:gone -
summary
reads "so is a spawn whose own event holds tokens" 19.000000 "cost: 19.000000 (1 missing)"
trace 18
spawned "$R1" dispatched
spawn_end "$R1" "$TOK"
raw session.usage ",\"subject\":\"session:w1\",\"run\":\"$R1\"$TOK"
spawned "$R1" in-session
summary
reads "a worker with both its session's usage and its spawn.end's hides no other spawn" 20.000000 "cost: 20.000000 (1 missing)"
trace 19
for _o in refused passed escalated failed; do spawned "$R1" "$_o"; done
summary
reads "a spawn refused, and a cascade's verdict on a rung, started no worker" 19.000000 ""
trace 19
raw spawn ",\"subject\":\"pr:#1\",\"outcome\":\"in-session\"$TOK"
summary
reads "a spawn whose own event holds tokens is not missing" 20.000000 ""
trace 19
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"in-session\"$TOK"
raw spawn.end ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"ok\"$TOK"
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"in-session\""
summary
reads "one spawn with tokens on both its events is one spawn: the other is missing" 21.000000 "cost: 21.000000 (1 missing)"
trace 17
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"in-session\""
raw spawn.end ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"ok\"$TOK"
raw agent.stop ",\"subject\":\"agent:l1\",\"run\":\"$R1\"$TOK"
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"in-session\""
summary
reads "a spawn with a stop and tokens of its own is one unit and hides no other: 1 of 19" unknown "cost: unknown (1 missing)"
trace 0
raw spawn ',"subject":"pr:#1","outcome":"in-session"'
summary
reads "a spawn with no run is never open" unknown "cost: unknown (1 missing)"
raw agent.stop ",\"subject\":\"agent:l1\"$TOK"
summary
reads "and a stop with no run answers it" 1.000000 ""

banner "reliability/R12 — an open run, a crashed one and a closed one"
# The dispatcher's own shape: a detached run registered by the process that
# holds the worker. The summary is asked while that process lives.
trace 19
in_fx sh -c 'run=$(sh scripts/trace.sh begin --detached agent-dispatch) || exit 9
	echo "$run" >"$1"
	TRACE_RUN=$2 sh scripts/trace.sh emit kind=spawn "subject=run:$run" tier=implementer outcome=dispatched || exit 9
	sh scripts/trace.sh summary' sh "$SCRATCH/run" "$R0"
reads "a worker whose run is open is not missing" 19.000000 ""
summary
reads "its dispatcher gone with the run unclosed, it crashed: missing" 19.000000 "cost: 19.000000 (1 missing)"
in_fx sh scripts/trace.sh end "$(cat "$SCRATCH/run")" outcome=stopped reason="the dispatcher died"
[ "$T_STATUS" = 0 ] || fail "end refused the fixture's run: $T_ERR"
summary
reads "the run then closed: still missing" 19.000000 "cost: 19.000000 (1 missing)"
trace 19
spawned "$R1" dispatched
mkdir -p "$TD/runs"
printf '%s\n' "run=$R1" opened=detached "pid=$$" "host=not-$(uname -n)" >"$TD/runs/$R1"
summary
reads "a run another host registered, which nobody here can tell, reads open" 19.000000 ""
trace 18
spawned "$R1" dispatched
mkdir -p "$TD/runs"
printf '%s\n' "run=$R1" opened=detached "pid=$$" "host=not-$(uname -n)" >"$TD/runs/$R1"
ev agent.stop agent:gone -
summary
reads "a worker whose run is open is no unit: 1 of 19, above 5%" unknown "cost: unknown (1 missing)"
trace 19
mkdir -p "$TD/runs"
spawned ../SCHEMA dispatched
summary
reads "a subject that is no run id names no open run" 19.000000 "cost: 19.000000 (1 missing)"

# A skill's run on a checkout's stack, open until the checkout is gone.
trace 19
git -C "$FX" worktree add -q "$SCRATCH/wt" -b wt
in_fx sh -c 'cd "$1" && run=$(sh scripts/trace.sh begin review-pr) && echo "$run" >"$2" &&
	sh scripts/trace.sh emit kind=spawn subject=pr:#1 tier=reviewer outcome=in-session' sh "$SCRATCH/wt" "$SCRATCH/run"
summary
reads "a sub-agent in a skill's run still open is not missing" 19.000000 ""
git -C "$FX" worktree remove --force "$SCRATCH/wt"
summary
reads "the run stale, its checkout gone: missing" 19.000000 "cost: 19.000000 (1 missing)"
in_fx sh scripts/trace.sh end --stale "$(cat "$SCRATCH/run")" reason="the worktree was removed"
[ "$T_STATUS" = 0 ] || fail "end --stale refused the fixture's run: $T_ERR"
summary
reads "the run closed as stale: still missing" 19.000000 "cost: 19.000000 (1 missing)"

banner "reliability/R12 — a sub-agent spawned and never stopped"
# Schema 2 puts more fields after the subject (ADR-0064).
trace 18
printf '2\n' >"$TD/SCHEMA"
ID=',"kit":"1.0.0","program":"1.0.0","stream":"app","instance":"aaaa","project":"bbbb"'
for _a in simplicity reuse-dry test-hygiene; do
	raw spawn ",\"subject\":\"pr:#1\"$ID,\"run\":\"$R1\",\"outcome\":\"in-session\",\"data\":{\"agent\":\"$_a\"}" 2
done
raw agent.stop ",\"subject\":\"agent:l1\"$ID,\"run\":\"$R1\"$TOK" 2
raw agent.stop ",\"subject\":\"agent:l2\"$ID,\"run\":\"$R1\",\"outcome\":\"fail\"" 2
raw agent.stop ",\"subject\":\"agent:l2\"$ID,\"run\":\"$R1\"$TOK" 2
summary
reads "three spawns and two sub-agents that stopped: 1 of 21" 20.000000 "cost: 20.000000 (1 missing)"
raw agent.stop ",\"subject\":\"agent:l3\"$ID,\"run\":\"$R1\"$TOK" 2
summary
reads "the third stop, and none is missing" 21.000000 ""
trace 19
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"in-session\""
raw agent.stop ",\"subject\":\"agent:l1\",\"run\":\"$R0\"$TOK"
summary
reads "a stop filed under another run does not answer a spawn" 20.000000 "cost: 20.000000 (1 missing)"
trace 19
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"in-session\""
raw agent.stop ",\"subject\":\"agent:l1\",\"run\":\"$R1\",\"outcome\":\"fail\""
summary
reads "a sub-agent whose stop holds no tokens is missing once, not with its spawn" 19.000000 "cost: 19.000000 (1 missing)"
trace 19
spawned "$R1" dispatched
spawn_end "$R1"
raw session.start ",\"subject\":\"session:w1\",\"run\":\"$R1\""
raw session.usage ",\"subject\":\"session:w1\",\"run\":\"$R1\",\"outcome\":\"fail\""
summary
reads "nor is a worker whose session's usage holds none" 19.000000 "cost: 19.000000 (1 missing)"

banner "reliability/R12 — a session that recorded no usage"
trace 19
raw session.start ''
summary
reads "a session.start with no subject names no session" 19.000000 ""
trace 19
raw session.start ',"subject":"session:s9","session":"s9"'
mkdir -p "$TD/current"
echo s9 >"$TD/current/4c22a75b.runs"
summary
reads "a session started, never ended, and not its checkout's last: missing" 19.000000 "cost: 19.000000 (1 missing)"
mkdir -p "$TD/runs"
printf '%s\n' "run=$R1" session=s10 opened=detached "pid=$$" "host=not-$(uname -n)" >"$TD/runs/$R1"
echo s10 >"$TD/current/4c22a75b"
summary
reads "another session's open run and its checkout's pointer do not open it" 19.000000 "cost: 19.000000 (1 missing)"
summary TRACE_SESSION=s9
reads "the session asking is open" 19.000000 ""
mkdir -p "$TD/current"
echo s9 >"$TD/current/4c22a75b"
summary
reads "the last session of its checkout is open" 19.000000 ""
raw session.end ',"subject":"session:s9","session":"s9"'
summary
reads "once ended it is no longer open: missing" 19.000000 "cost: 19.000000 (1 missing)"
raw session.start ',"subject":"session:s9","session":"s9"'
summary
reads "resumed, it is open again" 19.000000 ""
trace 18
raw session.start ',"subject":"session:s9","session":"s9"'
ev agent.stop agent:gone -
summary TRACE_SESSION=s9
reads "nor is an open session: 1 of 19, above 5%" unknown "cost: unknown (1 missing)"
trace 19
raw session.start ',"subject":"session:s9","session":"s9"'
git -C "$FX" worktree add -q "$SCRATCH/wt-s9" -b wt-s9
in_fx TRACE_SESSION=s9 sh -c 'cd "$1" && sh scripts/trace.sh begin implement' sh "$SCRATCH/wt-s9"
[ "$T_STATUS" = 0 ] || fail "begin refused the session's run: $T_ERR"
summary
reads "a session whose only run is open in another checkout is open" 19.000000 ""
git -C "$FX" worktree remove --force "$SCRATCH/wt-s9"
summary
reads "a session whose only run is stale is missing" 19.000000 "cost: 19.000000 (1 missing)"

banner "reliability/R14 — a partial group row and the CSV rows say so"
# costs <--by axis> — each group row's key and its cost, mark included.
costs() {
	in_fx sh scripts/trace.sh summary --by "$1"
	printf '%s\n' "$T_OUT" | awk 'NR > 1 && $1 != "TOTAL" && $1 != "cost:" { print $1, $7 ($8 == "" ? "" : " " $8) }'
}
# rows <label> <axis> <the group rows expected>
rows() {
	_ro=$(costs "$2")
	[ "$_ro" = "$3" ] && pass "$1" || fail "$1: got '$_ro'"
}
# csv_costs [<kinds>] — _csv: each exported event's kind, subject and cost cell.
csv_costs() {
	in_fx sh scripts/trace.sh export --csv
	_csv=$(printf '%s\n' "$T_OUT" | awk -F, -v kinds="${1:-.}" '
		NR == 1 { for (i = 1; i <= NF; i++) if ($i == "cost_usd") c = i; next }
		$4 ~ kinds { print $4, $6, $c }')
}
trace 0
raw agent.stop ",\"skill\":\"implement\",\"subject\":\"agent:a1\"$TOK"
raw agent.stop ',"skill":"implement","subject":"agent:a2","outcome":"fail"'
raw agent.stop ',"skill":"tdd","subject":"agent:a3","outcome":"fail"'
raw agent.stop ",\"skill\":\"tdd\",\"subject\":\"agent:a3\"$TOK"
raw agent.stop ',"skill":"odd","subject":"agent:a4","model":"mystery","tok_in":5'
raw agent.stop ',"skill":"odd","subject":"agent:a5","outcome":"fail"'
spawned "$R1" dispatched
spawned "$R1" in-session
spawn_end "$R1"
raw session.start ',"subject":"session:s1","session":"s1"'
raw session.usage ',"subject":"session:s1","session":"s1","outcome":"fail"'
raw session.start ',"subject":"session:s2","session":"s2"'
raw note ',"skill":"note","outcome":"remark"'
rows "by skill: partial where a usage is missing, beside unpriced too, and nowhere else" skill "(none) 0.000000 partial
implement 1.000000 partial
note 0.000000
odd unpriced partial
review-pr 0.000000 partial
tdd 1.000000"
rows "by kind" kind "agent.stop unpriced partial
note 0.000000
session.start 0.000000 partial
session.usage 0.000000 partial
spawn 0.000000 partial
spawn.end 0.000000 partial"
csv_costs
_want="agent.stop agent:a1 1.000000
agent.stop agent:a2 missing
agent.stop agent:a3 0.000000
agent.stop agent:a3 1.000000
agent.stop agent:a4 unpriced
agent.stop agent:a5 missing
spawn run:$R1 missing
spawn run:$R1 missing
spawn.end run:$R1 missing
session.start session:s1 0.000000
session.usage session:s1 missing
session.start session:s2 missing
note  0.000000"
[ "$T_STATUS" = 0 ] && [ "$_csv" = "$_want" ] && pass "the CSV's cost cell reads missing on those events alone" ||
	fail "the CSV rows, exit $T_STATUS, stderr '$T_ERR': $_csv"
trace 0
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"in-session\"$TOK"
raw spawn.end ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"ok\"$TOK"
raw spawn ",\"subject\":\"pr:#2\",\"run\":\"$R1\",\"outcome\":\"in-session\""
csv_costs '^spawn'
[ "$_csv" = "spawn pr:#1 1.000000
spawn.end pr:#1 1.000000
spawn pr:#2 missing" ] && pass "in a short run, an event holding tokens keeps its cost" ||
	fail "a short run's rows: $_csv"
# Two days, each event the first line of its file.
for _d in "2026-12-05 2026-12-06" "2026-12-06 2026-12-05"; do
	trace 0
	raw agent.stop ",\"subject\":\"agent:l1\"$TOK"
	mv "$TD/events/2026-12-05.jsonl" "$TD/events/day"
	raw session.start ',"subject":"session:s1","session":"s1"'
	mv "$TD/events/2026-12-05.jsonl" "$TD/events/${_d#* }.jsonl"
	mv "$TD/events/day" "$TD/events/${_d% *}.jsonl"
	rows "a mark stays in its own day's file, the cost on ${_d% *}" kind "agent.stop 1.000000
session.start 0.000000 partial"
	csv_costs
	[ "$(printf '%s\n' "$_csv" | sort)" = "agent.stop agent:l1 1.000000
session.start session:s1 missing" ] && pass "and so in the CSV" || fail "the CSV over two days: $_csv"
done
trace 2
rows "nothing missing: no mark" kind "agent.stop 2.000000"
spawned "$R1" dispatched
spawn_end "$R1"
raw session.usage ",\"subject\":\"session:w1\",\"run\":\"$R1\"$TOK"
raw spawn ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"in-session\""
raw spawn.end ",\"subject\":\"pr:#1\",\"run\":\"$R1\",\"outcome\":\"fail\""
csv_costs '^spawn'
[ "$_csv" = "spawn run:$R1 0.000000
spawn.end run:$R1 0.000000
spawn pr:#1 missing
spawn.end pr:#1 missing" ] && pass "a worker that reported keeps its cost beside a sub-agent that did not" ||
	fail "the marks of a run short of a sub-agent alone: $_csv"

[ ! -e "$SCRATCH/agent-calls" ] && pass "no agent CLI was called" || fail "an agent CLI was called: $(cat "$SCRATCH/agent-calls")"

t_done "trace-cost-missing-edges"
