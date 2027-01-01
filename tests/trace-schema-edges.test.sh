#!/bin/sh
# tests/trace-schema-edges.test.sh — what tests/trace-schema.test.sh, T-150's
# approved and held acceptance suite, does not drive of a trace holding both
# schemas (PRD-22, factory ticket T-150; trace-identity/R2, the kit's
# ADR-0064).
#
# - verify judges a schema-2 line as it judges a schema-1 one: a structural
#   fault in it is named, an unknown outcome in it is advised on and counted
#   by summary; a line naming a schema past 2 is no line read here;
# - the refusal of a SCHEMA past 2 names both schemas that are read;
# - a schema-2 line missing one of the five fields is no fault;
# - the readers outside the trace's own reader module answer a schema-2 trace
#   as they answer the same events under schema 1: the ruling recorder, the
#   risk rule, the gate report, the gate escape's run of blocks, the cost
#   summary's missing usage and `end --unregistered`.
#
# THE SEAM: the public command line of each, in a fixture repository holding
# this tree's scripts/; the schema-2 trace is the schema-1 one rewritten line
# by line, so the same answer is asked of both. The program is built from
# this tree; no build FAILS every case. Fixture traces only.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/trace-schema-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human

banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
mkdir -p "$SCRATCH/bin" "$SCRATCH/home/state" "$SCRATCH/traces"
ln -s "$BIN" "$SCRATCH/bin/agentic-sdlc"
# Every agent CLI, and the forge's, is a stand-in that leaves a mark when called.
for _cli in claude codex gemini opencode cursor-agent aider gh; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$_cli" "$SCRATCH/cli-calls" >"$SCRATCH/bin/$_cli"
	chmod +x "$SCRATCH/bin/$_cli"
done

# --- the fixture: main holds the scripts and an enforced gate; feat/x changes
# one file ---------------------------------------------------------------------
t_repo
FX=$REPO
cp -R "$ROOT/scripts" "$FX/scripts"
t_write "$FX" scripts/gates.config.sh "GATE_FIXTURE_GATE=enforce
"
GIT_COMMITTER_DATE=2026-01-01T00:00:00Z t_commit "$FX" "chore: the fixture" >/dev/null
git -C "$FX" checkout -q -b feat/x
t_write "$FX" src/a.sh 'a
'
HEAD_SHA=$(GIT_COMMITTER_DATE=2026-01-02T00:00:00Z t_commit "$FX" "feat: a")

# --- the traces ---------------------------------------------------------------
RUN=20261101T080000Z-10-0000cccc
EV_N=0
ev() { # <kind> <envelope from its comma> [<data body>]
	EV_N=$((EV_N + 1))
	_ev_d=
	[ -z "${3:-}" ] || _ev_d=",\"data\":{$3}"
	printf '{"v":1,"ts":"2026-11-01T09:00:0%dZ","id":"20261101T09000%dZ-%d-0000abcd","kind":"%s"%s%s}\n' \
		"$((EV_N % 10))" "$((EV_N % 10))" "$EV_N" "$1" "$2" "$_ev_d"
}
GATE_DATA='"gate":"fixture-gate","branch":"feat/x","cause":"missing"'
base_events() {
	ev run.start ",\"subject\":\"ticket:#9\",\"run\":\"$RUN\",\"skill\":\"implement\""
	ev review.verdict ',"subject":"pr:#960","outcome":"confirm"' '"axis":"2","unspecified":"2","outward":"2","outward_items":"A2-4:exit-code,A2-5:output-format"'
	ev ruling ',"subject":"pr:#960","outcome":"keep"' "\"item\":\"A2-4\",\"surface\":\"exit-code\",\"head\":\"$HEAD_SHA\",\"by\":\"operator\""
	ev gate.observe ',"subject":"tree:1","outcome":"observed"' "$GATE_DATA"
	ev gate.block ',"subject":"tree:1","outcome":"blocked"' "$GATE_DATA"
	ev gate.block ',"subject":"tree:2","outcome":"blocked"' "$GATE_DATA"
	ev agent.stop ',"subject":"agent:a1","outcome":"ok","model":"m1","tok_in":10,"tok_out":5'
	ev agent.stop ',"subject":"agent:a2","outcome":"fail"'
}
# to2 — each schema-1 line on stdin as schema 2 writes it: `v` 2, the five
# fields after the subject.
to2() {
	sed -e 's/^{"v":1,/{"v":2,/' \
		-e 's/\("subject":"[^"]*"\)/\1,"kit":"1.0.0","program":"1.0.0","stream":"kit","instance":"0123456789abcdef0123456789abcdef","project":"fedcba9876543210fedcba9876543210"/'
}
# trace <name> <SCHEMA> — stdin as a trace directory's one day; sets TD and
# writes the trace policy naming it.
trace() {
	TD="$SCRATCH/traces/$1"
	rm -rf "$TD"
	mkdir -p "$TD/events"
	printf '%s\n' "$2" >"$TD/SCHEMA"
	cat >"$TD/events/2026-11-01.jsonl"
	printf '%s\n' "TRACE_DIR='$TD'" "TRACE_PRICE_M1='1,1,1,1'" "TRACE_USAGE_MISSING_PCT='50'" >"$SCRATCH/policy.sh"
}
base_events >"$SCRATCH/v1.jsonl"
to2 <"$SCRATCH/v1.jsonl" >"$SCRATCH/v2.jsonl"
[ "$(grep -c '^{"v":2,.*"project":"' "$SCRATCH/v2.jsonl")" = 8 ]
_t_expect $? "the schema-2 fixture is the schema-1 one with every line rewritten" "$(cat "$SCRATCH/v2.jsonl")"

# run <command…> — from the fixture's top, hermetic.
run() {
	t_exec env -u TRACE_DIR -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_QUIET -u POLICY_BASE \
		-u CLAUDECODE -u CLAUDE_CODE_SESSION_ID \
		PATH="$SCRATCH/bin:$PATH" HOME="$SCRATCH/home" XDG_STATE_HOME="$SCRATCH/home/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$SCRATCH/policy.sh" sh -c 'cd "$1" && shift && exec "$@"' _ "$FX" "$@"
}
# both <label> <want in the answer> <command…> — the command on the schema-1
# trace, then on the schema-2 one: the schema-1 answer holds <want>, and the
# schema-2 answer is the same, status and stdout.
both() {
	_bo=$1 _bw=$2
	shift 2
	trace one 1 <"$SCRATCH/v1.jsonl"
	run "$@"
	_b1=$T_OUT _s1=$T_STATUS
	expect_out_has "$_bw" "R2: $_bo reads the schema-1 trace"
	trace one 2 <"$SCRATCH/v2.jsonl"
	run "$@"
	[ "$T_OUT" = "$_b1" ] && [ "$T_STATUS" = "$_s1" ]
	_t_expect $? "R2: $_bo answers the schema-2 trace the same, status $_s1" "on schema 1 it said: $_b1"
}

# ---------------------------------------------------------------------------
banner "trace-identity/R2: verify judges a schema-2 line as it judges a schema-1 one"
# ---------------------------------------------------------------------------
{ cat "$SCRATCH/v1.jsonl"; printf '%s\n' '{"v":2,"ts":"2026-11-01T10:00:00Z","id":"x1","kind":"no.such.kind"}'; } | trace bad 1
run sh scripts/trace.sh verify
expect_status 1 "R2: an unknown kind on a schema-2 line fails verify"
expect_out_has ":9: unknown kind no.such.kind" "R2: and names the line and the kind"
for _v in 3 20; do
	{ cat "$SCRATCH/v2.jsonl"; printf '{"v":%s,"ts":"2026-11-01T10:00:00Z","id":"x1","kind":"note"}\n' "$_v"; } | trace bad 2
	run sh scripts/trace.sh verify
	expect_status 1 "R2: a line naming schema $_v fails verify, whatever the directory names"
	expect_out_has ":9: does not open with the schema version" "R2: and is named as no line read here"
done
{ cat "$SCRATCH/v1.jsonl"; ev pr.open ',"subject":"pr:#7","outcome":"sideways"' | to2; } | trace advised 2
run sh scripts/trace.sh verify
expect_status 0 "R2: an outcome off its kind's words on a schema-2 line is no fault"
expect_err_has "sideways" "R2: and verify advises on it"
run sh scripts/trace.sh summary
expect_err_has "1 outcome(s) in the trace are not a word their kind declares" "R2: and summary counts it"
printf '%s\n' '{"v":2,"ts":"2026-11-01T10:00:00Z","id":"x1","kind":"note","subject":"pr:#7","kit":"1.0.0","outcome":"remark"}' | trace partial 2
run sh scripts/trace.sh verify
expect_status 0 "R2: a schema-2 line missing four of the five fields verifies"
trace past 3 <"$SCRATCH/v1.jsonl"
run sh scripts/trace.sh verify
expect_status 3 "R2: a SCHEMA of 3 is not judged"
expect_err_has "says schema 3 and this script reads 1 and 2" "R2: and the refusal names both schemas read"

# ---------------------------------------------------------------------------
banner "trace-identity/R2: the readers outside the trace's reader module read schema 2"
# ---------------------------------------------------------------------------
both "the ruling recorder's --unruled" "unruled: A2-5 output-format" sh scripts/ruling.sh 960 --unruled --head "$HEAD_SHA"
both "the risk rule" "rule: high outward" sh scripts/risk.sh main feat/x --pr 960
both "the gate report" "20261101T090004Z-4-0000abcd" agentic-sdlc gate report fixture-gate
both "the cost summary" "(1 missing)" sh scripts/trace.sh summary
both "show --kind" '"item":"A2-4"' sh -c 'sh scripts/trace.sh show pr:#960 --kind ruling | sed "s/.*\"data\"/\"data\"/"'

for _v in 1 2; do
	trace one "$_v" <"$SCRATCH/v$_v.jsonl"
	run agentic-sdlc gate check fixture-gate --subject tree:3 --branch feat/x --reason missing --base main
	expect_status 0 "R2: after two schema-$_v blocks in a row the third attempt escapes"
	[ "$(cat "$TD"/events/*.jsonl | grep -c '"kind":"gate.escape"')" = 1 ]
	_t_expect $? "R2: and records one gate.escape" "the trace holds: $(cat "$TD"/events/*.jsonl | tail -1)"
	trace one "$_v" <"$SCRATCH/v$_v.jsonl"
	run sh scripts/trace.sh end --unregistered "$RUN" reason=fixture
	expect_status 0 "R2: end --unregistered finds a schema-$_v run.start and closes the run"
	[ "$(cat "$TD"/events/*.jsonl | grep '"kind":"run.end"' | grep -c "$RUN")" = 1 ]
	_t_expect $? "R2: and writes one run.end for it" "the trace holds: $(cat "$TD"/events/*.jsonl | grep run.end)"
done

[ ! -s "$SCRATCH/cli-calls" ]
_t_expect $? "no agent CLI and no forge was called" "$(cat "$SCRATCH/cli-calls" 2>/dev/null)"

t_done "trace-schema-edges"
