#!/bin/sh
# tests/trace-identity.test.sh — every emitted event says what wrote it, under
# trace schema 2 (PRD-22, T-151; trace-identity/R1, R3, R4, R5, R6).
#
# WHAT IT HOLDS, each from ADR-0064 unless an assumption below says otherwise.
#
# - THE LINE (R1, clause 1). An emit writes one line opening `{"v":2,"ts":"`
#   with `kit`, `program`, `stream`, `instance` and `project` directly after
#   `subject`, in that order, and every other field as it was. A field whose
#   value cannot be had is left out and the event still written (clause 4). No
#   line passes the writer's 4000 bytes, the five fields counted. An
#   unconfigured trace and a dry run write nothing and mint nothing.
# - WHAT WAS WRITTEN STAYS (R3, clause 3). The first schema-2 emit raises
#   SCHEMA from 1 to 2 by rename, before its line, and no event file changes
#   but by the line appended; a trace begun under schema 1 goes on.
# - THE STREAM (R4, clause 5). `stream=factory` on the emit, and nothing else.
# - THE PROJECT ID (R5, clauses 1, 6 and 8). Minted once, into the trace
#   policy or a factory project's manifest, with one line on stderr.
# - THE INSTANCE ID (R6, clauses 8 and 9). Minted once per trace directory, in
#   `identity/instance`, the directory mode 0700. The 0600 files beside it,
#   the project key and the id map, are T-152's: nothing here asks for them.
#
# ASSUMPTIONS, which the operator confirms by approving this suite. Neither
# the ticket nor ADR-0064 settles them.
#
# 1. An event with no subject carries the five fields where the subject would
#    stand, after `kind` and `skill`.
# 2. An event over 4000 bytes only because of the five fields is refused as
#    any other is: exit 2, the line naming --blob, nothing appended. The
#    fields are never dropped to make it fit.
# 3. A project id already there but not 32 lowercase hex digits is a value
#    that cannot be had: the event goes without `project`, and the file is
#    left as it is, never minted over. An id that could not be stored is not
#    put on a line either, or each event would name another project.
# 4. "The project's trace policy" is the file the emit read: the one
#    TRACE_CONFIG names, else scripts/trace.config.sh. An environment
#    TRACE_PROJECT_ID is not read, as no other policy-only name is.
# 5. In a factory project the manifest alone is the id's home: an id in the
#    trace policy is not read there (ADR-0041's rule). The policy reader's
#    name for it is `trace-project-id`, spelled as `acceptance-tests-since` is.
# 6. The stderr line says `commit` and names the file. Emitters racing on the
#    first emit say it once between them, and agree on both ids.
# 7. `agentic-sdlc trace emit` called directly takes its project from the
#    checkout the caller stands in, as it takes its checkers.
# 8. A dry run prints a schema-2 line with the ids already held, and mints
#    none.
# 9. A SCHEMA past 2 is left as it is. Whether the emit then writes its line
#    is not asked.
#
# NOT ASKED HERE, and said in the ticket: what two linked worktrees do while
# the minted project id is uncommitted, and whether TRACE_QUIET=1 drops the
# commit line.
#
# THE SEAM: the trace's public command line in a fixture project that holds
# its own copy of scripts/trace.sh and scripts/policy.sh, a VERSION and a
# trace policy, run with the project as the working directory. The program is
# built from this tree and put first on PATH: no cargo, or a failed build,
# FAILS every case, never a skip.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, no TRACE_*
# and no agent-harness marker but what the case sets; every trace is under the
# suite's scratch directory, so the kit's own trace is never read or raised.
#
# One banner per acceptance test, each named on T-151's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/trace-identity.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human
SCRATCH=$(cd "$SCRATCH" && pwd -P)

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR" "$SCRATCH/home"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
	ln -s "$BIN" "$PROGDIR/agentic-sdlc"
else
	fail "$BIN"
	# Never the machine's own program, further down PATH.
	printf '#!/bin/sh\necho "the program did not build" >&2\nexit 99\n' >"$PROGDIR/agentic-sdlc"
	chmod +x "$PROGDIR/agentic-sdlc"
fi
PROG_V=$("$PROGDIR/agentic-sdlc" version 2>/dev/null </dev/null | sed -n 's/^agentic-sdlc //p')
# The fixture project's shared-layer version: never the program's own.
KIT_V=7.8.9
HEX='[0-9a-f]'
H4="$HEX$HEX$HEX$HEX"
ID32="$H4$H4$H4$H4$H4$H4$H4$H4"
ID_A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
ID_B=0123456789abcdef0123456789abcdef

# --- the fixture project ----------------------------------------------------------
# project <name> [<project id>] — a committed project at $P, tracing to its
# own gitignored .trace, its trace policy holding that project id, or none.
project() {
	P="$SCRATCH/$1"
	mkdir -p "$P/scripts"
	t_git_identity "$P" "Identity Fixture" "fixture@example.invalid"
	cp "$ROOT/scripts/trace.sh" "$ROOT/scripts/policy.sh" "$P/scripts/"
	printf '# the fixture\nshared-layer: %s\n' "$KIT_V" >"$P/VERSION"
	printf '.trace/\n' >"$P/.gitignore"
	{
		printf "#!/bin/sh\n# This project's trace policy.\nTRACE_DIR='.trace'\n"
		[ -z "${2:-}" ] || printf "TRACE_PROJECT_ID='%s'\n" "$2"
		printf "\n# Kept: a comment after the values, 100%% \\\\ and all.\nTRACE_TOOLS=''\n"
	} >"$P/scripts/trace.config.sh"
	commit "chore: the fixture"
}
# factory_project <name> [<project id>] — the same, with a factory manifest.
# The id goes in the manifest.
factory_project() {
	project "$1"
	mkdir -p "$P/.factory"
	{
		printf '# Factory project manifest.\nid: fixture\nname: fixture   # a comment\n'
		printf 'stages:\n  ticket: [proposed, ready]\nacceptance_tests_since: 2026-11-02\n'
		[ -z "${2:-}" ] || printf 'trace_project_id: %s\n' "$2"
	} >"$P/.factory/project.yaml"
	commit "chore: a factory project"
}
commit() {
	git -C "$P" add -A && git -C "$P" commit -q -m "$1"
}

# at <dir> <NAME=value…> -- <cmd…> — the command in that directory, with this
# suite's environment and the assignments; kept by t_exec.
at() {
	_at_d=$1
	shift
	_at_env=
	while [ "$1" != -- ]; do
		_at_env="$_at_env $1"
		shift
	done
	shift
	# shellcheck disable=SC2086
	t_exec env -u TRACE_DIR -u TRACE_CONFIG -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_QUIET \
		-u TRACE_MODEL -u TRACE_HARNESS -u TRACE_PROJECT_ID -u POLICY_BASE -u AGENTIC_SDLC_SCRIPT \
		PATH="$PROGDIR:$PATH" HOME="$SCRATCH/home" XDG_STATE_HOME="$SCRATCH/home/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off $_at_env \
		sh -c 'cd "$1" && shift && exec "$@"' _ "$_at_d" "$@" </dev/null
}
trace() { at "$P" -- sh scripts/trace.sh "$@"; }
emit() { trace emit "$@"; }

events() { cat "${1:-$P/.trace}"/events/*.jsonl 2>/dev/null; }
n_events() { events "${1:-$P/.trace}" | grep -c .; }
last() { events "${1:-$P/.trace}" | tail -n 1; }
# field <line> <name> — a top-level string field's value, or nothing.
field() {
	printf '%s\n' "$1" | sed -e 's/,"data":{.*//' -e '/"'"$2"'":"/!d' -e 's/.*"'"$2"'":"\([^"]*\)".*/\1/'
}
is_id() { printf '%s\n' "$1" | grep -q "^$ID32\$"; }
changed() { git -C "$P" status --porcelain; }
# held <label> <status of the check just run> [<why>]
held() { _t_expect "$2" "$1" "${3:-it does not hold}"; }
# carries_five <line> <label> — all five, none empty.
carries_five() {
	_cf=
	for _cf_f in kit program stream; do [ -n "$(field "$1" "$_cf_f")" ] || _cf="$_cf $_cf_f"; done
	for _cf_f in instance project; do is_id "$(field "$1" "$_cf_f")" || _cf="$_cf $_cf_f"; done
	[ -n "$1" ] && [ -z "$_cf" ]
	held "$2" $? "missing or out of shape:$_cf, on: $1"
}
# policy_id <file> — TRACE_PROJECT_ID as the policy-file parser reads it, or
# `refused` for a file the parser no longer takes.
policy_id() {
	"$PROGDIR/agentic-sdlc" policy-values "$1" >"$SCRATCH/values" 2>/dev/null || { echo refused; return; }
	tr '\000' '\n' <"$SCRATCH/values" | sed -n 's/^TRACE_PROJECT_ID=//p'
}
manifest_id() { sed -n 's/^trace_project_id:[ ]*"\{0,1\}\([^" ]*\)"\{0,1\}.*/\1/p' "$1"; }
# kept <before> <after> <name> — every line of <before> is in <after>, in
# order, the lines assigning <name> aside.
kept() {
	# A last line with no newline is the same line once it has one.
	awk 1 "$1" >"$SCRATCH/kept.was"
	awk 1 "$2" >"$SCRATCH/kept.is"
	! diff "$SCRATCH/kept.was" "$SCRATCH/kept.is" | grep '^<' | grep -qv "^< $3"
}
mode() { ls -ld "$1" 2>/dev/null | cut -c1-10; }
v1_line() { # <ts> <id> <subject>
	printf '{"v":1,"ts":"%s","id":"%s","kind":"note","subject":"%s","outcome":"remark","reason":"before schema 2","data":{"n":"1"}}\n' "$1" "$2" "$3"
}
# v1_trace <dir> — a trace written under schema 1: an old day's file and
# today's.
v1_trace() {
	mkdir -p "$1/events"
	echo 1 >"$1/SCHEMA"
	{
		v1_line 2026-11-01T09:00:00Z 20261101T090000Z-11-0000aaaa 'pr:#101'
		v1_line 2026-11-01T09:01:00Z 20261101T090100Z-12-0000aaaa 'pr:#102'
	} >"$1/events/2026-11-01.jsonl"
	_vt_d=$(date -u +%Y-%m-%d)
	v1_line "${_vt_d}T00:00:00Z" "$(printf '%s' "$_vt_d" | tr -d -)T000000Z-13-0000aaaa" 'pr:#101' >"$1/events/$_vt_d.jsonl"
}

# ---------------------------------------------------------------------------
banner "R1 an-emit-writes-one-schema-2-line-carrying-the-five-fields-after-the-subject"
# ---------------------------------------------------------------------------
[ -n "$PROG_V" ] && [ "$PROG_V" != "$KIT_V" ]
held "R1: the program says its version, and the fixture's shared layer is another ($PROG_V, $KIT_V)" $?
project line "$ID_B"
emit kind=note skill=tdd subject=pr:#57 related=ticket:#12 session=s-1 tier=implementer model=m tok_in=10 outcome=remark 'reason=say "hi"' data.kit=mine data.k=v
expect_status 0 "R1: the emit exits 0"
expect_out_is '' "R1: and prints nothing on stdout"
L=$(last)
[ "$(n_events)" = 1 ]
held "R1: one event is one line" $? "$(n_events) lines"
INST=$(field "$L" instance)
is_id "$INST"
held "R1: instance is 32 lowercase hex digits" $? "instance '$INST'"
WANT='{"v":2,"ts":"TS","id":"ID","kind":"note","skill":"tdd","subject":"pr:#57","kit":"'"$KIT_V"'","program":"'"$PROG_V"'","stream":"kit","instance":"'"$INST"'","project":"'"$ID_B"'","related":"ticket:#12","session":"s-1","tier":"implementer","model":"m","outcome":"remark","reason":"say \"hi\"","tok_in":10,"data":{"kit":"mine","k":"v"}}'
GOT=$(printf '%s\n' "$L" | sed -e 's/"ts":"[^"]*Z"/"ts":"TS"/' -e 's/"id":"[^"]*"/"id":"ID"/')
[ "$GOT" = "$WANT" ]
held "R1: the line opens under v 2, holds kit, program, stream, instance and project in order after subject, and keeps every other field" $? "wanted $WANT, got $GOT"
emit kind=note reason=x
case $(last) in
'{"v":2,'*'"kind":"note","kit":"'*'","project":"'"$ID_B"'","reason":"x"}') _ok=0 ;;
*) _ok=1 ;;
esac
held "R1: an event with no subject carries the five where the subject would stand" $_ok "line: $(last)"
# The run verbs write through the same writer.
trace begin tdd subject=ticket:#9
RUN=$T_OUT
carries_five "$(last)" "R1: begin's run.start carries the five fields"
trace end "$RUN" outcome=ok
expect_status 0 "R1: and the run is ended"
[ "$(field "$(last)" kind)" = run.end ] && carries_five "$(last)" "R1: end's run.end carries the five fields" ||
	fail "R1: no run.end was written"
trace verify
expect_status 0 "R1: the trace's own verify accepts every line"
# The program called with no trace.sh in front of it, in the same project.
at "$P" TRACE_DIR="$P/.trace" -- agentic-sdlc trace emit kind=note subject=pr:#58
expect_status 0 "R1: agentic-sdlc trace emit, called directly, exits 0"
L=$(last)
[ "$(field "$L" subject)/$(field "$L" kit)/$(field "$L" program)/$(field "$L" stream)/$(field "$L" instance)/$(field "$L" project)" = "pr:#58/$KIT_V/$PROG_V/kit/$INST/$ID_B" ]
held "R1: and writes the same five values" $? "line: $L"

# ---------------------------------------------------------------------------
banner "R1 a-field-that-cannot-be-had-is-left-out-and-the-event-is-still-written"
# ---------------------------------------------------------------------------
# without <field> <label> — the last emit exited 0 and wrote one schema-2
# event with the program and the stream and without the field.
without() {
	expect_status 0 "R1: $2, the emit still exits 0"
	L=$(last)
	[ "$(n_events)" = "$N" ]
	held "R1: $2, the event is still written" $? "$(n_events) events, wanted $N"
	case $L in '{"v":2,'*) [ -n "$(field "$L" program)" ] && [ "$(field "$L" stream)" = kit ] && [ "$(printf '%s\n' "$L" | grep -c "\"$1\":")" = 0 ] ;; *) false ;; esac
	held "R1: $2, $1 is left out, never empty or null, and the other fields stand" $? "line: $L"
}
project no-version "$ID_B"
rm "$P/VERSION"
N=1
emit kind=note subject=pr:#1
without kit "with no VERSION"
project no-instance "$ID_B"
mkdir -p "$P/.trace"
echo 'in the way' >"$P/.trace/identity"
emit kind=note subject=pr:#1
without instance "with a file where identity/ belongs"
project bad-id p-7f3a9c21e4b0
emit kind=note subject=pr:#1
without project "with a project id out of shape"
[ -z "$(changed)" ]
held "R1: and the policy holding it is left as it was, never minted over" $? "changed: $(changed)"
trace verify
expect_status 0 "R1: verify names no fault in a line that lacks one"
expect_out_is '' "R1: and prints nothing"
project read-only
chmod 444 "$P/scripts/trace.config.sh"
chmod 555 "$P/scripts"
if [ -w "$P/scripts" ]; then
	skip "R1: a policy nobody can write: this user writes through any mode"
else
	emit kind=note subject=pr:#1
	without project "with a policy the minted id cannot be written to"
	N=2
	emit kind=note subject=pr:#2
	without project "and again on the next emit"
fi
chmod 755 "$P/scripts"
# No repository, no policy file: the direct call, its trace named.
mkdir -p "$SCRATCH/nowhere"
at "$SCRATCH/nowhere" TRACE_DIR="$SCRATCH/nowhere-trace" -- agentic-sdlc trace emit kind=note subject=pr:#1
expect_status 0 "R1: outside any repository the emit still exits 0"
L=$(last "$SCRATCH/nowhere-trace")
case $L in '{"v":2,'*) [ -z "$(field "$L" kit)$(field "$L" project)" ] && is_id "$(field "$L" instance)" ;; *) false ;; esac
held "R1: and its event goes without kit and project, its trace's instance id there" $? "line: $L"

# ---------------------------------------------------------------------------
banner "R1 no-line-passes-the-size-limit-the-five-fields-counted"
# ---------------------------------------------------------------------------
# An event id holds the writer's process id, so a line's length moves by a few
# bytes from run to run: the cases sit 16 bytes to each side of the limit.
CAP=4000
project cap "$ID_B"
emit kind=note subject=pr:#1 reason=x
BASE=$(last | wc -c | tr -d ' ')
fill() { awk -v n="$1" 'BEGIN { for (i = 0; i < n; i++) printf "x" }'; }
emit kind=note subject=pr:#1 "reason=$(fill $((CAP - BASE - 15)))"
expect_status 0 "R1: an event just under $CAP bytes is written"
L=$(last)
SIZE=$(printf '%s\n' "$L" | wc -c | tr -d ' ')
[ "$SIZE" -le "$CAP" ] && [ "$SIZE" -gt $((CAP - 40)) ]
held "R1: its line and newline are at most $CAP bytes, and near them" $? "$SIZE bytes"
carries_five "$L" "R1: and it carries the five fields whole"
emit kind=note subject=pr:#1 "reason=$(fill $((CAP - BASE + 17)))"
expect_status 2 "R1: an event just over $CAP bytes, the five fields counted, is refused"
expect_err_has '--blob' "R1: and the refusal points at --blob, as it always did"
# This one fitted before the five fields, and would not with them.
emit kind=note subject=pr:#1 "reason=$(fill 3830)"
[ "$(events | awk -v c="$CAP" 'length($0) + 1 > c' | grep -c .)" = 0 ] && [ "$T_STATUS" = 2 ]
held "R1: an event the five fields push over the limit is refused, never written long or short of a field" $? "exit $T_STATUS"
[ "$(n_events)" = 2 ]
held "R1: and no refused event left a line" $? "$(n_events) lines, wanted 2"

# ---------------------------------------------------------------------------
banner "R1 an-unconfigured-trace-and-a-dry-run-write-nothing-and-mint-nothing"
# ---------------------------------------------------------------------------
for _kind in project factory_project; do
	$_kind "off-$_kind"
	printf "TRACE_DIR=''\n" >"$P/scripts/trace.config.sh"
	commit "chore: trace off"
	for _s in '' stream=factory; do
		emit kind=note subject=pr:#1 ${_s:+"$_s"}
		expect_status 0 "R1: an unconfigured emit ${_s:+with $_s }in a $_kind exits 0"
	done
	expect_err_lacks 'commit' "R1: and asks for no commit"
	[ -z "$(changed)" ] && [ ! -e "$P/.trace" ]
	held "R1: it writes nothing and mints nothing in a $_kind" $? "changed: $(changed)"

	printf "TRACE_DIR='.trace'\n" >"$P/scripts/trace.config.sh"
	commit "chore: trace on"
	emit --dry-run kind=note subject=pr:#1
	case $T_OUT in '{"v":2,'*'"subject":"pr:#1","kit":"'"$KIT_V"'","program":"'*'","stream":"kit"'*) _ok=0 ;; *) _ok=1 ;; esac
	held "R1: a dry run in a $_kind prints a schema-2 line" $_ok "it printed: $T_OUT"
	[ -z "$(changed)" ] && [ ! -e "$P/.trace" ]
	held "R1: and writes nothing and mints nothing" $? "changed: $(changed)"
	emit kind=note subject=pr:#1
	L=$(last)
	carries_five "$L" "R1: the first configured emit in a $_kind is what mints"
	emit --dry-run kind=note subject=pr:#2
	[ -n "$(field "$L" project)" ] && [ "$(field "$T_OUT" instance)/$(field "$T_OUT" project)" = "$(field "$L" instance)/$(field "$L" project)" ]
	held "R1: a dry run after it prints the ids already held" $? "it printed: $T_OUT"
done

# ---------------------------------------------------------------------------
banner "R3 the-first-schema-2-emit-raises-schema-by-rename-and-touches-no-event-already-written"
# ---------------------------------------------------------------------------
project raise "$ID_B"
T="$P/.trace"
v1_trace "$T"
cp -R "$T/events" "$SCRATCH/raise-before"
INODES=$(cd "$T/events" && ls -i *.jsonl)
ln "$T/SCHEMA" "$SCRATCH/raise-schema-was"
emit kind=note subject=pr:#103
expect_status 0 "R3: the first emit on a schema-1 trace exits 0"
[ "$(cat "$T/SCHEMA")" = 2 ]
held "R3: SCHEMA says 2 after it" $? "SCHEMA says '$(cat "$T/SCHEMA")'"
[ "$(cat "$SCRATCH/raise-schema-was")" = 1 ] && [ "$(cat "$T/SCHEMA")" = 2 ]
held "R3: by rename: the file that said 1 was replaced, never written over" $? "the old file says '$(cat "$SCRATCH/raise-schema-was")'"
[ "$(ls -A "$T" | grep -c SCHEMA)" = 1 ]
held "R3: and nothing staged is left beside it" $? "$(ls -A "$T" | tr '\n' ' ')"
# as_was <before dir> — every earlier event file opens with exactly the lines
# it held, in the same file.
as_was() {
	for _aw in "$1"/*.jsonl; do
		_aw_n=$(grep -c . "$_aw")
		head -n "$_aw_n" "$T/events/${_aw##*/}" | cmp -s - "$_aw" || return 1
	done
}
emit kind=note subject=pr:#104
as_was "$SCRATCH/raise-before" && cmp -s "$T/events/2026-11-01.jsonl" "$SCRATCH/raise-before/2026-11-01.jsonl" &&
	[ "$(events | grep -c '^{"v":1,')" = 3 ] && [ "$(events | grep -c '^{"v":2,')" = 2 ]
held "R3: every schema-1 line is byte for byte as it was, and the two new lines are schema 2" $? "events: $(events)"
_ok=0
printf '%s\n' "$INODES" >"$SCRATCH/inodes"
while read -r _i _f; do
	(cd "$T/events" && ls -i "$_f") | grep -q "^ *$_i " || _ok=1
done <"$SCRATCH/inodes"
held "R3: and each is the same file, never a rewritten copy" $_ok
[ "$(cat "$T/SCHEMA")" = 2 ]
held "R3: the second emit leaves SCHEMA at 2" $?
# A new trace, and one whose first write left SCHEMA empty.
for _v in new empty; do
	project "schema-$_v" "$ID_B"
	[ "$_v" = new ] || { mkdir -p "$P/.trace" && : >"$P/.trace/SCHEMA"; }
	emit kind=note subject=pr:#1
	[ "$(cat "$P/.trace/SCHEMA" 2>/dev/null)" = 2 ]
	held "R3: a trace whose SCHEMA is $_v says 2 after its first emit" $? "it says '$(cat "$P/.trace/SCHEMA" 2>/dev/null)'"
done
# SCHEMA is raised before the line: with a directory where today's file goes
# the append fails, and SCHEMA already says 2. Run again if midnight passed.
project order "$ID_B"
T="$P/.trace"
for _try in 1 2; do
	rm -rf "$T"
	_d=$(date -u +%Y-%m-%d)
	mkdir -p "$T/events/$_d.jsonl"
	echo 1 >"$T/SCHEMA"
	emit kind=note subject=pr:#1
	[ "$(date -u +%Y-%m-%d)" != "$_d" ] || break
done
expect_status 2 "R3: an emit that cannot append its line says so, exit 2"
[ "$(cat "$T/SCHEMA")" = 2 ]
held "R3: and SCHEMA was raised before the line was tried" $? "SCHEMA says '$(cat "$T/SCHEMA")'"
# No emit lowers it.
project past "$ID_B"
v1_trace "$P/.trace"
echo 3 >"$P/.trace/SCHEMA"
emit kind=note subject=pr:#1
[ "$(cat "$P/.trace/SCHEMA")" = 3 ]
held "R3: no emit lowers a SCHEMA past 2" $? "SCHEMA says '$(cat "$P/.trace/SCHEMA")'"

# ---------------------------------------------------------------------------
banner "R3 a-trace-begun-under-schema-1-goes-on-and-every-reader-reads-it"
# ---------------------------------------------------------------------------
# A run opened, and its run.start turned back into the schema-1 line an older
# program would have left: v 1, the five fields out, SCHEMA 1.
project goes-on "$ID_B"
T="$P/.trace"
trace begin tdd subject=ticket:#9
RUN=$T_OUT
for _f in "$T"/events/*.jsonl; do
	sed -e 's/^{"v":2,/{"v":1,/' -e 's/,"kit":"[^"]*","program":"[^"]*","stream":"[^"]*"//' \
		-e 's/,"instance":"[^"]*","project":"[^"]*"//' "$_f" >"$SCRATCH/v1" && cat "$SCRATCH/v1" >"$_f"
done
echo 1 >"$T/SCHEMA"
START=$(last)
case $START in '{"v":1,'*'"instance"'*) false ;; '{"v":1,'*) true ;; *) false ;; esac
held "R3: the fixture's run was started under schema 1" $? "line: $START"
trace end "$RUN" outcome=ok subject=ticket:#9
expect_status 0 "R3: a run begun under schema 1 is ended after the update"
carries_five "$(last)" "R3: its run.end is a schema-2 line"
trace runs
expect_out_is '' "R3: and it is open no longer"
[ "$(events | head -n 1)" = "$START" ]
held "R3: its run.start is as it was" $? "line: $(events | head -n 1)"
[ "$(cat "$T/SCHEMA")" = 2 ]
held "R3: the trace now names schema 2" $?
trace verify
expect_status 0 "R3: verify judges the whole trace, exit 0"
trace show ticket:#9
[ "$(printf '%s\n' "$T_OUT" | grep -c '^{"v":1,')/$(printf '%s\n' "$T_OUT" | grep -c '^{"v":2,')" = 1/1 ]
held "R3: show prints both halves of the run, one of each schema" $?
trace export
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c '^{"v":1,')/$(printf '%s\n' "$T_OUT" | grep -c '^{"v":2,')" = 1/1 ]
held "R3: export carries both" $? "exit $T_STATUS"
trace summary
[ "$T_STATUS" = 0 ] && ! printf '%s\n' "$T_OUT" | head -n 1 | grep -qE 'FAILED|UNSUPPORTED'
held "R3: and summary marks no failure and no unsupported schema" $? "exit $T_STATUS"

# ---------------------------------------------------------------------------
banner "R4 stream-is-kit-unless-the-emit-says-factory-and-any-other-value-is-refused"
# ---------------------------------------------------------------------------
project stream
for _s in Factory other 'kit factory'; do
	emit kind=note subject=pr:#1 "stream=$_s"
	expect_status 2 "R4: stream='$_s' is a caller error, exit 2"
	expect_err_has "$_s" "R4: and the refusal names the value"
done
[ -z "$(changed)" ] && [ "$(n_events)" = 0 ] && [ ! -e "$P/.trace/SCHEMA" ]
held "R4: a refused emit wrote no event and minted no project id" $? "changed: $(changed)"
# stream_is <wanted> <label>
stream_is() {
	_si=$(field "$(last)" stream)
	[ "$T_STATUS" = 0 ] && [ "$_si" = "$1" ]
	held "$2" $? "exit $T_STATUS, stream '$_si'"
}
emit kind=note subject=pr:#1 stream=factory
stream_is factory "R4: stream=factory on the emit writes stream factory"
[ "$(printf '%s\n' "$(last)" | grep -o '"stream":' | grep -c .)" = 1 ]
held "R4: once, in its own place" $? "line: $(last)"
carries_five "$(last)" "R4: beside the other four fields"
emit kind=note subject=pr:#2
stream_is kit "R4: the next emit, without it, is kit: nothing carried over"
emit kind=note subject=pr:#3 stream=kit
stream_is kit "R4: an explicit stream=kit is accepted and means the same"
at "$P" TRACE_STREAM=factory STREAM=factory stream=factory -- sh scripts/trace.sh emit kind=note subject=pr:#4
stream_is kit "R4: the environment never makes an emit the factory's"
factory_project stream-factory "$ID_B"
emit kind=note subject=ticket:T-07
stream_is kit "R4: nor does the project being a factory project"
emit kind=note subject=ticket:T-07 stream=factory
stream_is factory "R4: where the factory's own emit still says so"

# ---------------------------------------------------------------------------
banner "R5 a-project-with-no-id-mints-one-in-its-trace-policy-and-says-once-to-commit-it"
# ---------------------------------------------------------------------------
# minted <file> <reader> <name> <label> — the last emit was the first in a
# project with no id: one id, on the line and in <file>, the one change, its
# other lines kept; said once. Sets ID.
minted() {
	ID=$(field "$(last)" project)
	expect_status 0 "R5: $4: the first emit exits 0"
	is_id "$ID"
	held "R5: $4: its event carries a 32-digit project id" $? "project '$ID'"
	[ -n "$ID" ] && [ "$($2 "$P/$1")" = "$ID" ]
	held "R5: $4: the same id is in $1" $? "the file gives '$($2 "$P/$1")'"
	[ "$(grep -c "^$3" "$P/$1")" = 1 ]
	held "R5: $4: written there once" $? "$(grep -c "^$3" "$P/$1") lines"
	[ "$(changed)" = " M $1" ]
	held "R5: $4: as the working tree's one change, uncommitted" $? "changed: $(changed)"
	git -C "$P" show "HEAD:$1" >"$SCRATCH/was"
	kept "$SCRATCH/was" "$P/$1" "$3"
	held "R5: $4: with every other line kept" $? "$(diff "$SCRATCH/was" "$P/$1")"
	[ "$(printf '%s\n' "$T_ERR" | grep -i 'commit' | grep -cF "${1##*/}")" = 1 ]
	held "R5: $4: one stderr line names the file and says to commit it" $?
	expect_out_is '' "R5: $4: and stdout stays empty"
	cp "$P/$1" "$SCRATCH/now"
	emit kind=note subject=pr:#2
	[ -n "$ID" ] && [ "$(field "$(last)" project)" = "$ID" ] && cmp -s "$SCRATCH/now" "$P/$1"
	held "R5: $4: a second emit reuses it and changes nothing" $? "line: $(last)"
	expect_err_lacks 'commit' "R5: $4: and does not say it again"
}
PCONF=scripts/trace.config.sh
project mint
chmod 640 "$P/$PCONF"
emit kind=note subject=pr:#1
minted $PCONF policy_id TRACE_PROJECT_ID= "a policy with no such line"
FIRST=$ID
[ "$(mode "$P/$PCONF")" = -rw-r----- ]
held "R5: the policy keeps its mode" $? "$(mode "$P/$PCONF")"
[ -n "$FIRST" ] && [ "$FIRST" != "$(field "$(last)" instance)" ]
held "R5: the project id is not the instance id" $?
# Committed and cloned: another developer writes under it, minting nothing.
commit "chore: the project id"
git clone -q "$P" "$SCRATCH/mint-clone" 2>/dev/null
ORIGINAL=$P P="$SCRATCH/mint-clone"
emit kind=note subject=pr:#1
[ -n "$FIRST" ] && [ "$(field "$(last)" project)" = "$FIRST" ] && [ -z "$(changed)" ]
held "R5: a clone of the committed project writes under the same id and mints none" $? "line: $(last); changed: $(changed)"
is_id "$(field "$(last)" instance)" && [ "$(field "$(last)" instance)" != "$(field "$(last "$ORIGINAL/.trace")" instance)" ]
held "R5: as another installation" $?

project mint-empty
printf "TRACE_DIR='.trace'\nTRACE_PROJECT_ID=''\nTRACE_TOOLS=''" >"$P/$PCONF" # and no newline at its end
commit "chore: an empty id"
emit kind=note subject=pr:#1
minted $PCONF policy_id TRACE_PROJECT_ID= "an empty TRACE_PROJECT_ID"
is_id "$ID" && [ "$ID" != "$FIRST" ]
held "R5: another project's id is another: it is random" $? "'$ID' and '$FIRST'"
project mint-tail
printf "# no newline at the end\nTRACE_DIR='.trace'" >"$P/$PCONF"
commit "chore: no newline"
emit kind=note subject=pr:#1
minted $PCONF policy_id TRACE_PROJECT_ID= "a policy whose last line has no newline"
# The policy as the kit ships it: it takes a mint, and holds no id of the
# kit's own, which every consumer would otherwise write under.
project mint-shipped
cp "$ROOT/$PCONF" "$P/$PCONF"
commit "chore: the shipped policy"
[ -z "$(policy_id "$P/$PCONF")" ]
held "R5: the policy the kit ships holds no project id" $? "it gives '$(policy_id "$P/$PCONF")'"
at "$P" TRACE_DIR=.trace -- sh scripts/trace.sh emit kind=note subject=pr:#1
ID=$(field "$(last)" project)
is_id "$ID" && [ "$(policy_id "$P/$PCONF")" = "$ID" ]
held "R5: and takes the one a project's first emit mints" $? "line: $(last)"
# TRACE_CONFIG names the policy in force; the environment names no id.
project mint-named
cp "$P/$PCONF" "$P/scripts/trace.own.config.sh"
commit "chore: a policy of another name"
at "$P" TRACE_CONFIG=scripts/trace.own.config.sh TRACE_PROJECT_ID="$ID_A" -- sh scripts/trace.sh emit kind=note subject=pr:#1
ID=$(field "$(last)" project)
is_id "$ID" && [ "$ID" != "$ID_A" ] && [ "$(policy_id "$P/scripts/trace.own.config.sh")" = "$ID" ] && [ "$(changed)" = " M scripts/trace.own.config.sh" ]
held "R5: the id goes to the policy TRACE_CONFIG names, and an environment TRACE_PROJECT_ID is not taken for one" $? "line: $(last); changed: $(changed)"

# ---------------------------------------------------------------------------
banner "R5 a-factory-project-keeps-the-id-in-its-manifest-read-through-the-policy-reader"
# ---------------------------------------------------------------------------
MAN=.factory/project.yaml
value() { at "$P" -- sh scripts/policy.sh value trace-project-id; }
factory_project fac
value
expect_status 0 "R5: the policy reader knows trace-project-id"
expect_out_is 'trace-project-id unset' "R5: and says a manifest without it is unset"
emit kind=note subject=pr:#1
minted $MAN manifest_id trace_project_id: "a factory project"
[ -z "$(policy_id "$P/$PCONF")" ]
held "R5: and its trace policy gains none" $?
value
[ -n "$ID" ] && [ "$T_OUT" = "trace-project-id $ID" ]
held "R5: the policy reader gives the minted id" $?
at "$P" -- sh scripts/policy.sh value acceptance-tests-since
expect_out_is 'acceptance-tests-since 2026-11-02' "R5: and the factory's other value as before"
factory_project fac-tail
printf 'id: fixture\nacceptance_tests_since: 2026-11-02' >"$P/$MAN"
commit "chore: no newline"
emit kind=note subject=pr:#1
minted $MAN manifest_id trace_project_id: "a manifest whose last line has no newline"
# One home: an id in the trace policy is not this project's.
factory_project fac-both "$ID_B"
printf "TRACE_DIR='.trace'\nTRACE_PROJECT_ID='%s'\n" "$ID_A" >"$P/$PCONF"
commit "chore: an id in each"
emit kind=note subject=pr:#1
[ "$(field "$(last)" project)" = "$ID_B" ] && [ -z "$(changed)" ]
held "R5: with an id in both, the manifest's is the project's" $? "line: $(last)"
# A manifest whose id is out of shape is left alone, and the reader says so.
factory_project fac-bad p-7f3a9c21e4b0
emit kind=note subject=pr:#1
L=$(last)
[ "$T_STATUS" = 0 ] && is_id "$(field "$L" instance)" && [ "$(printf '%s\n' "$L" | grep -c '"project":')" = 0 ] && [ -z "$(changed)" ]
held "R5: an id out of shape in the manifest is left there, and the event goes without one" $? "exit $T_STATUS, line: $L"
value
expect_status 3 "R5: the policy reader fails closed on it"
expect_out_is "fail-closed invalid $MAN" "R5: with its one line"
# No manifest, no factory project: a .factory/ folder alone is not one.
project fac-folder
mkdir -p "$P/.factory/items"
echo x >"$P/.factory/items/keep"
commit "chore: a folder"
emit kind=note subject=pr:#1
minted $PCONF policy_id TRACE_PROJECT_ID= "a .factory/ folder with no manifest"
value
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ]
held "R5: where the policy reader prints nothing for it" $? "exit $T_STATUS"

# ---------------------------------------------------------------------------
banner "R6 the-instance-id-is-minted-once-per-trace-directory-and-shared-by-linked-worktrees"
# ---------------------------------------------------------------------------
project inst "$ID_B"
MASK=$(umask)
umask 000
emit kind=note subject=pr:#1
umask "$MASK"
INST=$(field "$(last)" instance)
is_id "$INST" && [ "$(cat "$P/.trace/identity/instance" 2>/dev/null)" = "$INST" ]
held "R6: the first emit mints an instance id and keeps it in identity/instance under the trace directory" $? "the line says '$INST'"
[ "$(mode "$P/.trace/identity")" = drwx------ ]
held "R6: identity/ is mode 0700, whatever the umask" $? "$(mode "$P/.trace/identity")"
emit kind=note subject=pr:#2
[ -n "$INST" ] && [ "$(field "$(last)" instance)" = "$INST" ]
held "R6: the next emit reuses it" $? "line: $(last)"
[ -n "$INST" ] && ! git -C "$P" grep -qF "$INST" && [ -z "$(changed)" ]
held "R6: it is in no tracked file, and nothing git sees changed" $? "changed: $(changed)"
git -C "$P" worktree add -q -b feat/x "$SCRATCH/inst-linked" 2>/dev/null
at "$SCRATCH/inst-linked" -- sh scripts/trace.sh emit kind=note subject=pr:#3
L=$(last)
[ "$(n_events)" = 3 ] && [ -n "$INST" ] && [ "$(field "$L" subject)/$(field "$L" instance)" = "pr:#3/$INST" ] && [ ! -e "$SCRATCH/inst-linked/.trace" ]
held "R6: an emit from a linked worktree lands in the same trace under the same instance id" $? "line: $L"
[ "$(field "$L" project)" = "$ID_B" ]
held "R6: and the same committed project id" $?
at "$P" TRACE_DIR="$SCRATCH/inst-other" -- sh scripts/trace.sh emit kind=note subject=pr:#4
_o=$(field "$(last "$SCRATCH/inst-other")" instance)
is_id "$_o" && [ "$_o" != "$INST" ]
held "R6: another trace directory is another installation, its id random" $? "'$_o' and '$INST'"
# A file damaged by hand never puts what it holds on a line.
echo 'not an id' >"$SCRATCH/inst-other/identity/instance"
at "$P" TRACE_DIR="$SCRATCH/inst-other" -- sh scripts/trace.sh emit kind=note subject=pr:#5
L=$(last "$SCRATCH/inst-other")
_o=$(field "$L" instance)
case $L in '{"v":2,'*'"subject":"pr:#5"'*) { [ -z "$_o" ] && ! printf '%s\n' "$L" | grep -q '"instance"'; } || is_id "$_o" ;; *) false ;; esac
held "R6: a damaged instance file leaves the field out or is replaced, and the event is written" $? "line: $L"

# ---------------------------------------------------------------------------
banner "R6 emitters-racing-on-the-first-emit-agree-on-both-ids-and-lose-no-line"
# ---------------------------------------------------------------------------
RACERS=8
for _round in 1 2 3 4; do
	case $_round in
	1 | 3) project "race-$_round" && _home=$PCONF _get=policy_id ;;
	*) factory_project "race-$_round" && _home=$MAN _get=manifest_id ;;
	esac
	T="$P/.trace"
	v1_trace "$T"
	_i=0
	while [ "$_i" -lt "$RACERS" ]; do
		_i=$((_i + 1))
		(
			emit kind=note subject="pr:#$_i"
			printf '%s\n' "$T_ERR" >"$SCRATCH/race-$_round.err.$_i"
			echo "$T_STATUS" >"$SCRATCH/race-$_round.st.$_i"
		) &
	done
	wait
	T_OUT=$(events) T_ERR=$(cat "$SCRATCH/race-$_round".err.*)
	[ "$(cat "$SCRATCH/race-$_round".st.* | grep -c '^0$')" = "$RACERS" ]
	held "R6: round $_round: all $RACERS emitters exit 0" $?
	_new=$(printf '%s\n' "$T_OUT" | grep '^{"v":2,.*}$')
	[ "$(printf '%s\n' "$_new" | grep -c .)" = "$RACERS" ] && [ "$(printf '%s\n' "$T_OUT" | grep -c '^{"v":1,.*}$')" = 3 ] && [ "$(n_events)" = $((RACERS + 3)) ]
	held "R6: round $_round: each wrote its whole schema-2 line beside the three schema-1 lines" $?
	_ids=$(printf '%s\n' "$_new" | sed -n "s/.*\"instance\":\"\($ID32\)\",\"project\":\"\($ID32\)\".*/\1 \2/p")
	[ "$(printf '%s\n' "$_ids" | grep -c .)" = "$RACERS" ] && [ "$(printf '%s\n' "$_ids" | sort -u | grep -c .)" = 1 ]
	held "R6: round $_round: all carry one instance id and one project id" $?
	[ -n "$_ids" ] && [ "$(cat "$T/identity/instance" 2>/dev/null) $($_get "$P/$_home")" = "$(printf '%s\n' "$_ids" | head -n 1)" ] && [ "$(changed)" = " M $_home" ]
	held "R6: round $_round: the two kept in identity/instance and $_home, and nothing else changed" $? "changed: $(changed)"
	[ "$(cat "$T/SCHEMA")" = 2 ]
	held "R6: round $_round: SCHEMA says 2" $?
	[ "$(printf '%s\n' "$T_ERR" | grep -ci 'commit')" = 1 ]
	held "R6: round $_round: one of them says to commit the project id" $?
done

t_done "trace-identity"
