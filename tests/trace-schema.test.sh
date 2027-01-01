#!/bin/sh
# tests/trace-schema.test.sh — the trace's readers judge schema 1 and schema 2
# side by side (PRD-22, T-150; trace-identity/R2).
#
# WHAT IT HOLDS.
#
# - A TRACE HOLDING BOTH SCHEMAS IS JUDGED. Events written before schema 2 are
#   never rewritten (trace-identity/R3), so a trace directory holds schema-1
#   lines and schema-2 lines in one day file. `verify` passes it; `show`,
#   `summary` and `export` read every event of it; `record`, `record
#   --settled` and the outcome recorder count a schema-2 event as they count
#   the same event written under schema 1.
# - A SCHEMA PAST 2 STILL EXITS 3. A trace directory whose SCHEMA names 3 is
#   no reader's to judge: `verify` exits 3 and names no line, `export` exits 3
#   and prints nothing, `summary` exits 0 with `verify: UNSUPPORTED SCHEMA 3`
#   as its first line and `record --settled` exits 3 — each as today — while a
#   directory naming 2 is judged.
# - THE DECISION IS RECORDED. A decision record for schema 2, indexed; the
#   living spec `docs/specs/trace-identity.md` holding R1 to R18; the
#   glossary's six new terms.
#
# THE SHAPE OF A SCHEMA-2 LINE, the one spelling this suite assumes before
# the ticket's own decision record fixes it: a line opening `{"v":2,"ts":"`,
# where a schema-1 line opens `{"v":1,"ts":"`, carrying the five fields
# `kit`, `program`, `stream`, `instance` and `project` as top-level string
# fields after `subject`, with the values below — two version strings, the
# stream `kit`, and 32 lowercase hex digits each for the instance id and the
# project id. If the record fixes another spelling, these fixtures are what
# the operator approves again.
#
# THE TWIN. Each mixed trace has a twin holding the same events all written
# under schema 1, the five fields absent. "Judged as schema 1 is" is read as
# the readers' output on the mixed trace equalling their output on the twin:
# nothing here depends on the lens-slice policy's areas, the price table or
# the summary's columns.
#
# THE SEAM: the trace's public command line, `sh scripts/trace.sh <reader>`,
# with TRACE_CONFIG naming a scratch policy whose TRACE_DIR is the fixture
# trace, run with a fixture repository as the working directory — whichever
# implementation is behind the file (T-119 ports the readers to the
# program). The program is built from this tree and put first on PATH: no
# cargo, or a failed build, FAILS every case naming why, never a skip.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, no TRACE_*
# but TRACE_CONFIG, and every agent-harness marker unset; nothing reads or
# writes the kit's own trace.
#
# One banner per acceptance test, each named on T-150's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/trace-schema.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human
TRACE_SH="$ROOT/scripts/trace.sh"

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR" "$SCRATCH/home"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"

# reader <trace dir> <subcommand…> — one run of the trace's public command
# line against that trace, from the fixture repository, kept by t_exec.
reader() {
	_rd_dir=$1
	shift
	printf "TRACE_DIR='%s'\n" "$_rd_dir" >"$SCRATCH/policy.sh"
	t_exec env -u TRACE_DIR -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_QUIET -u POLICY_BASE \
		-u CLAUDECODE -u CLAUDE_CODE_SESSION_ID \
		PATH="$PROGDIR:$PATH" HOME="$SCRATCH/home" XDG_STATE_HOME="$SCRATCH/home/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$SCRATCH/policy.sh" sh -c 'cd "$1" && shift && exec sh "$@"' _ "$FX" "$TRACE_SH" "$@"
}

# --- the fixture repository -------------------------------------------------------
# Landings the record readers and the outcome recorder map to paths through
# git: two long ago (settled), and a feature and the fix that rewrote its line
# 2 today, inside the fix window.
t_repo
FX=$REPO
t_write "$FX" src/a.sh 'a1
a2
'
SHA_A=$(t_commit "$FX" "feat: a, long ago")
t_write "$FX" scripts/b.sh 'b1
b2
'
SHA_B=$(t_commit "$FX" "feat: b, long ago")
t_write "$FX" src/c.sh 'c1
c2
c3
'
SHA_C=$(t_commit "$FX" "feat: c")
t_write "$FX" src/c.sh 'c1
C2
c3
'
SHA_X=$(t_commit "$FX" "fix: c2 was wrong")
TODAY=$(date -u +%Y-%m-%d)

# --- the fixture traces -----------------------------------------------------------
KIT_V=1.0.0
PROG_V=1.0.0
INSTANCE=0123456789abcdef0123456789abcdef
PROJECT=fedcba9876543210fedcba9876543210
FIVE=",\"kit\":\"$KIT_V\",\"program\":\"$PROG_V\",\"stream\":\"kit\",\"instance\":\"$INSTANCE\",\"project\":\"$PROJECT\""

# ev <schema 1|2> <ts> <id> <kind> <subject> <rest of the envelope, from its
# comma> <data body> — one event line on stdout, in the writer's field order;
# a schema-2 line carries the five fields after its subject.
ev() {
	_ev_five=
	[ "$1" = 2 ] && _ev_five=$FIVE
	printf '{"v":%s,"ts":"%s","id":"%s","kind":"%s","subject":"%s"%s%s,"data":{%s}}\n' \
		"$1" "$2" "$3" "$4" "$5" "$_ev_five" "$6" "$7"
}
# events <mixed: 1 for the twin, 2 for the mixed trace> — the fixture's events,
# every other one written under schema <mixed>: the same events, in the same
# order, either way.
events() {
	_es=$1
	ev 1 2026-11-01T09:00:00Z 20261101T090000Z-11-0000aaaa ticket.start ticket:T-07 ',"outcome":"read"' '"note":"one"'
	ev "$_es" 2026-11-01T09:01:00Z 20261101T090100Z-12-0000aaaa ticket.start ticket:T-08 ',"outcome":"read"' '"note":"two"'
	ev 1 2026-11-01T09:02:00Z 20261101T090200Z-13-0000aaaa merge.land 'pr:#101' ',"outcome":"landed"' "\"merge_sha\":\"$SHA_A\",\"method\":\"merge\""
	ev "$_es" 2026-11-01T09:03:00Z 20261101T090300Z-14-0000aaaa merge.land 'pr:#102' ',"outcome":"landed"' "\"merge_sha\":\"$SHA_B\",\"method\":\"merge\""
	ev 1 2026-11-01T09:04:00Z 20261101T090400Z-15-0000aaaa note 'pr:#101' ',"outcome":"remark","reason":"a schema-1 note"' '"n":"1"'
	ev "$_es" 2026-11-01T09:05:00Z 20261101T090500Z-16-0000aaaa note 'pr:#102' ',"outcome":"remark","reason":"a schema-2 note"' '"n":"2"'
}
# today's landings, for the outcome recorder: the feature under schema
# <mixed>, its fix under schema 1.
events_today() {
	ev "$1" "${TODAY}T00:00:01Z" "$(printf '%s' "$TODAY" | tr -d -)T000001Z-21-0000bbbb" merge.land 'pr:#103' ',"outcome":"landed"' "\"merge_sha\":\"$SHA_C\",\"method\":\"merge\""
	ev 1 "${TODAY}T00:00:02Z" "$(printf '%s' "$TODAY" | tr -d -)T000002Z-22-0000bbbb" merge.land 'pr:#104' ',"outcome":"landed"' "\"merge_sha\":\"$SHA_X\",\"method\":\"merge\""
}
# trace <name> <SCHEMA file's line> <mixed> [today] — a trace directory under
# SCRATCH/traces/<name>.
trace() {
	_td="$SCRATCH/traces/$1"
	rm -rf "$_td"
	mkdir -p "$_td/events"
	printf '%s\n' "$2" >"$_td/SCHEMA"
	events "$3" >"$_td/events/2026-11-01.jsonl"
	[ -z "${4:-}" ] || events_today "$3" >"$_td/events/$TODAY.jsonl"
	printf '%s\n' "$_td"
}
TWIN=$(trace twin 1 1)
MIX1=$(trace mixed-1 1 2)
MIX2=$(trace mixed-2 2 2)
N_EVENTS=6
grep -q '^{"v":2,' "$MIX1/events/2026-11-01.jsonl" && ! grep -q '^{"v":2,' "$TWIN/events/2026-11-01.jsonl" ||
	fail "the fixture traces were not built: the mixed trace holds no schema-2 line, or the twin holds one"

# same <label> — the last run's stdout and status equal TW_OUT and TW_STATUS,
# the twin's.
same() {
	[ "$T_OUT" = "$TW_OUT" ] && [ "$T_STATUS" = "$TW_STATUS" ]
	_t_expect $? "$1" "the twin gave status $TW_STATUS and: $(printf '%s\n' "$TW_OUT" | head -5 | tr '\n' '|')"
}
# twin <subcommand…> — run it on the twin, keeping its stdout and status.
twin() {
	reader "$TWIN" "$@"
	TW_OUT=$T_OUT TW_STATUS=$T_STATUS
}

# ---------------------------------------------------------------------------
banner "R2 verify-judges-a-trace-holding-schema-1-and-schema-2-events"
# ---------------------------------------------------------------------------
reader "$TWIN" verify
expect_status 0 "R2: the all-schema-1 twin verifies, exit 0 (the fixture is sound)"
for _v in "$MIX1:1" "$MIX2:2"; do
	_n="the directory naming schema ${_v##*:}"
	reader "${_v%:*}" verify
	expect_status 0 "R2: verify passes schema-1 and schema-2 lines side by side in $_n, exit 0"
	expect_out_is '' "R2: and names no line in $_n"
	expect_unsaid 'does not open with the schema version' "R2: no schema-2 line is called malformed in $_n"
done

# ---------------------------------------------------------------------------
banner "R2 show-summary-and-export-read-every-event-of-both-schemas"
# ---------------------------------------------------------------------------
for _v in "$MIX1:schema 1" "$MIX2:schema 2"; do
	_d=${_v%%:*} _n="the directory naming ${_v#*:}"
	reader "$_d" show 'pr:#102'
	expect_status 0 "R2: show pr:#102 exits 0 on $_n"
	[ "$(printf '%s\n' "$T_OUT" | grep -c '"id":"20261101T090[35]00Z-1[46]-0000aaaa"')" = 2 ]
	_t_expect $? "R2: show prints both of pr:#102's schema-2 events on $_n" "show printed other lines"
	reader "$_d" show --kind merge.land
	[ "$(printf '%s\n' "$T_OUT" | grep -c '"kind":"merge.land"')" = 2 ]
	_t_expect $? "R2: show --kind merge.land prints the schema-1 and the schema-2 landing on $_n" "show --kind printed other lines"

	twin summary
	reader "$_d" summary
	expect_status 0 "R2: summary exits 0 on $_n"
	! printf '%s\n' "$T_OUT" | head -n 1 | grep -qE '^verify: .*(FAILED|UNSUPPORTED)'
	_t_expect $? "R2: summary's first line on $_n marks no failure and no unsupported schema" "it does"
	# The verdict line aside, the counts: the twin's summary carries none.
	[ "$(printf '%s\n' "$T_OUT" | grep -v '^verify: ')" = "$(printf '%s\n' "$TW_OUT" | grep -v '^verify: ')" ]
	_t_expect $? "R2: summary counts every event on $_n as it counts the all-schema-1 twin's" \
		"the twin's summary was: $(printf '%s\n' "$TW_OUT" | tr '\n' '|')"

	reader "$_d" export
	expect_status 0 "R2: export exits 0 on $_n"
	[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = "$N_EVENTS" ]
	_t_expect $? "R2: export prints one line per event, $N_EVENTS, on $_n" "export printed $(printf '%s\n' "$T_OUT" | grep -c .) lines"
	_miss=
	for _id in 11 12 13 14 15 16; do
		printf '%s\n' "$T_OUT" | grep -q "\"id\":\"20261101T09[0-9]*Z-$_id-0000aaaa\"" || _miss="$_miss $_id"
	done
	[ -z "$_miss" ]
	_t_expect $? "R2: export's lines carry every event's id, the schema-2 ones among them, on $_n" "missing:$_miss"
	twin export --csv
	reader "$_d" export --csv
	expect_status 0 "R2: export --csv exits 0 on $_n"
	[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = "$(printf '%s\n' "$TW_OUT" | grep -c .)" ] && [ "$TW_STATUS" = 0 ]
	_t_expect $? "R2: export --csv prints as many rows on $_n as on the twin" "the twin printed $(printf '%s\n' "$TW_OUT" | grep -c .) rows, status $TW_STATUS"
done

# ---------------------------------------------------------------------------
banner "R2 the-record-readers-and-the-outcome-recorder-count-schema-2-events-as-schema-1-events"
# ---------------------------------------------------------------------------
for _v in "$MIX1:schema 1" "$MIX2:schema 2"; do
	_d=${_v%%:*} _n="the directory naming ${_v#*:}"
	twin record
	reader "$_d" record
	same "R2: record on $_n prints what it prints on the all-schema-1 twin"
	twin record --settled
	reader "$_d" record --settled
	same "R2: record --settled on $_n prints what it prints on the all-schema-1 twin"
done
# The outcome recorder: a schema-2 landing whose line a fix rewrote today gets
# its merge.outcome, as its schema-1 twin does; once.
for _v in "1:twin-today:1" "1:mixed-1-today:2" "2:mixed-2-today:2"; do
	_schema=${_v%%:*} _rest=${_v#*:}
	_name=${_rest%%:*} _mixed=${_rest#*:}
	_d=$(trace "$_name" "$_schema" "$_mixed" today)
	reader "$_d" outcomes
	expect_status 0 "R2: the outcome recorder exits 0 on $_name (SCHEMA $_schema)"
	reader "$_d" show --kind merge.outcome
	_mo=$T_OUT
	[ "$(printf '%s\n' "$_mo" | grep -c '"kind":"merge.outcome"')" = 1 ] &&
		printf '%s\n' "$_mo" | grep -qF '"subject":"pr:#103"' && printf '%s\n' "$_mo" | grep -qF '"outcome":"fixed"'
	_t_expect $? "R2: on $_name (SCHEMA $_schema) it writes one merge.outcome outcome=fixed against pr:#103" "merge.outcome lines: $_mo"
	reader "$_d" outcomes
	reader "$_d" show --kind merge.outcome
	[ "$(printf '%s\n' "$T_OUT" | grep -c '"kind":"merge.outcome"')" = 1 ]
	_t_expect $? "R2: and a second run on $_name writes nothing" "merge.outcome lines: $T_OUT"
done

# ---------------------------------------------------------------------------
banner "R2 a-schema-past-2-still-exits-3-where-it-does-today-and-schema-2-does-not"
# ---------------------------------------------------------------------------
PAST=$(trace past 3 1)
reader "$PAST" verify
expect_status 3 "R2: verify on a directory naming schema 3 exits 3"
expect_out_is '' "R2: and names no line"
reader "$PAST" export
expect_status 3 "R2: export on a directory naming schema 3 exits 3"
expect_out_is '' "R2: and prints nothing"
reader "$PAST" summary
expect_status 0 "R2: summary on a directory naming schema 3 still exits 0"
[ "$(printf '%s\n' "$T_OUT" | head -n 1)" = 'verify: UNSUPPORTED SCHEMA 3' ]
_t_expect $? "R2: and marks its first line verify: UNSUPPORTED SCHEMA 3" "first line: $(printf '%s\n' "$T_OUT" | head -n 1)"
reader "$PAST" record --settled
expect_status 3 "R2: record --settled on a directory naming schema 3 exits 3"
expect_out_is '' "R2: and prints nothing"
# Schema 2 is inside the boundary: no reader that refuses 3 refuses it.
for _sub in verify export 'record --settled'; do
	# shellcheck disable=SC2086
	reader "$MIX2" $_sub
	[ "$T_STATUS" != 3 ]
	_t_expect $? "R2: $_sub on a directory naming schema 2 does not exit 3" "it exited 3"
done
reader "$MIX2" summary
printf '%s\n' "$T_OUT" | head -n 1 | grep -q 'UNSUPPORTED'
[ $? != 0 ]
_t_expect $? "R2: summary on a directory naming schema 2 marks no unsupported schema" "first line: $(printf '%s\n' "$T_OUT" | head -n 1)"

# ---------------------------------------------------------------------------
banner "R2 the-schema-2-decision-is-indexed-and-the-trace-identity-spec-holds-r1-to-r18"
# ---------------------------------------------------------------------------
T_OUT='' T_ERR=''
# The decision record: a record under docs/adr/ that says schema 2, names
# each of the five fields in a code span, amends the trace's record
# (ADR-0024), and is linked from the index.
_adr=
for _f in "$ROOT"/docs/adr/[0-9][0-9][0-9][0-9]-*.md; do
	grep -qi 'schema 2' "$_f" || continue
	_all=1
	for _w in kit program stream instance project; do grep -qF "\`$_w\`" "$_f" || _all=; done
	grep -q 'ADR-0024' "$_f" || _all=
	[ -n "$_all" ] && _adr=$_f && break
done
[ -n "$_adr" ]
_t_expect $? "R2: a decision record says schema 2, names kit, program, stream, instance and project, and amends ADR-0024" \
	"no record under docs/adr/ does"
if [ -n "$_adr" ]; then
	grep -qF "($(basename "$_adr"))" "$ROOT/docs/adr/INDEX.md"
	_t_expect $? "R2: and docs/adr/INDEX.md links it" "INDEX.md does not link $(basename "$_adr")"
fi
SPEC="$ROOT/docs/specs/trace-identity.md"
[ -f "$SPEC" ]
_t_expect $? "R2: the living spec docs/specs/trace-identity.md exists" "no such file"
_gone=
_r=1
while [ "$_r" -le 18 ]; do
	grep -q "^R$_r\. " "$SPEC" 2>/dev/null || _gone="$_gone R$_r"
	_r=$((_r + 1))
done
[ -z "$_gone" ]
_t_expect $? "R2: the spec keeps the PRD's numbers, R1 to R18, one requirement line each" "missing:$_gone"
_gone=
for _term in 'Stream' 'Instance id' 'Project id' 'Project key' 'Id map' 'Sent form'; do
	grep -qi "^- \*\*$_term\*\*" "$ROOT/docs/domain-glossary.md" || _gone="$_gone '$_term'"
done
[ -z "$_gone" ]
_t_expect $? "R2: the glossary gains stream, instance id, project id, project key, id map and sent form" "missing:$_gone"

t_done "trace-schema"
