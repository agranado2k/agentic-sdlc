#!/bin/sh
# tests/trace-program.test.sh — `sh scripts/trace.sh emit` forwards to the
# agentic-sdlc program's `trace emit`, which writes the event the sh writer
# wrote (PRD-17, T-112).
#
# The trace writer is the program's first ported tool. This suite drives
# trace.sh and the BUILT program from the outside — their arguments, standard
# streams, exit status and the trace directory afterwards — and holds three
# requirements of the distribution area (PRD-17's R21 to R23):
#
# - distribution/R21: `sh scripts/trace.sh emit …` forwards its arguments,
#   unchanged, to `agentic-sdlc trace emit`, which writes the event line and
#   exits with the status the sh writer did. Every other trace subcommand stays
#   in sh: `dir`, `show`, `summary` and `verify` never call the program;
# - distribution/R22: with no program installed, `trace.sh emit` prints ONE
#   line naming the install command (`install.sh`) and exits non-zero, having
#   written no event;
# - distribution/R23: the trace's existing suites — tests/trace.test.sh,
#   tests/trace-hooks.test.sh, tests/trace-skills.test.sh — pass, unchanged,
#   against the forwarding trace.sh, the program on PATH. That the porting diff
#   changes none of them is the review's to hold; this suite holds that they
#   pass and that their emits went through the program.
#
# THE SEAMS (no case reaches the network — PRD-17 §8):
#
# - "installed" means an executable `agentic-sdlc` on PATH, where install.sh
#   puts it. A case with the program puts a SHIM first on PATH: a two-line
#   script named `agentic-sdlc` that logs its arguments, one `[<arg>]` per
#   argument on one `call` line, then execs the program built here. The log is
#   how a case tells a forwarded emit from one the sh writer wrote itself.
#   A case without it runs on PATH with every directory that holds an
#   `agentic-sdlc` taken out.
# - THE SH WRITER'S ANSWERS are pinned below as data (GOLDEN): each argument
#   form's exit status, its stdout and the event line it appended, captured
#   from the sh writer before the port, the timestamp and the event id written
#   out as TS and ID — the two values that differ on every run. The sh writer's
#   body leaves in the port, so the answers it gave are the oracle; the forms
#   are the ones tests/trace.test.sh drives (its sections 3 to 5 and the
#   blob), plus the UC5 example, a spawn's tool list and a finding's severity.
# - AGENTIC_SDLC_FEED=off for every run, so the program's release nudge
#   (distribution/R12) asks no feed; HOME and XDG_STATE_HOME are scratch.
# - Identity is hermetic: TRACE_SESSION, TRACE_RUN, TRACE_PARENT, TRACE_DIR and
#   TRACE_QUIET are unset for every run unless a case sets them, and each case
#   writes to a trace directory of its own.
#
# The program is built here, from this tree, by tests/lib.sh's t_build_program:
# no cargo, or a failed build, FAILS every case naming why — never a skip.
#
# One banner per acceptance test, each named on T-112's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/trace-program.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

TRACE="$ROOT/scripts/trace.sh"
TAB=$(printf '\t')
NL='
'
BASE_PATH=$PATH

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
	BUILD_WHY=''
else
	BUILD_WHY=$BIN BIN=''
	fail "$BUILD_WHY"
fi

# The shim: first on PATH in every case that has the program. It logs, then
# hands over — its exit status is the program's.
SHIMDIR="$SCRATCH/shim"
SHIMLOG="$SCRATCH/shim.log"
mkdir -p "$SHIMDIR"
{
	printf '#!/bin/sh\n'
	printf '{ printf call; for a in "$@"; do printf " [%%s]" "$a"; done; printf "\\n"; } >>"%s"\n' "$SHIMLOG"
	printf 'exec "%s" "$@"\n' "${BIN:-/nonexistent/agentic-sdlc}"
} >"$SHIMDIR/agentic-sdlc"
chmod +x "$SHIMDIR/agentic-sdlc"
: >"$SHIMLOG"

# path_without_program — BASE_PATH with every directory that holds an
# executable agentic-sdlc taken out: the machine this runs on may have one
# installed, and R22 is about a machine that has none.
path_without_program() {
	_pw_out=
	_pw_ifs=$IFS
	IFS=:
	for _pw_d in $BASE_PATH; do
		[ -n "$_pw_d" ] || continue
		[ -x "$_pw_d/agentic-sdlc" ] && continue
		_pw_out="${_pw_out:+$_pw_out:}$_pw_d"
	done
	IFS=$_pw_ifs
	printf '%s\n' "$_pw_out"
}
NOPROG_PATH=$(path_without_program)
WITHPROG_PATH="$SHIMDIR:$NOPROG_PATH"

HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# The spawn case's agent type, and the blob case's payload: fixed here so the
# pinned answers do not drift with the kit's own agent files.
TYPES="$SCRATCH/types"
mkdir -p "$TYPES"
printf -- '---\nname: implementer\ntools: Read, Bash, Edit\n---\nbody\n' >"$TYPES/implementer.md"
PAYLOAD="$SCRATCH/payload.txt"
printf 'payload for the blob\n' >"$PAYLOAD"
OVER=$(awk 'BEGIN { for (i = 0; i < 4100; i++) printf "x" }')

# --- the argument forms and the sh writer's answers ------------------------------
# case_argv <form> — that form's arguments as sh words, quoted, for the caller's
# `eval "set -- $(case_argv <form>)"`: a value may hold a space, a quote, a tab
# or a newline, which no unquoted expansion carries whole.
case_argv() {
	case $1 in
	uc5) echo 'kind=review.verdict subject=pr:#120 outcome=pass data.axis=1' ;;
	fields) echo "kind=ticket.write subject='ticket:#34' related='prd:#12 ticket:T-112' tier=implementer domain=content outcome=stamped reason='the first slice' data.position=1/7 data.label=''" ;;
	tokens) echo 'kind=session.usage subject=session:abc model=m tok_in=10 tok_out=20 tok_cache_w=0 tok_cache_r=5' ;;
	escaper) echo 'kind=note "reason=say \"hi\" \\ back${TAB}tab é"' ;;
	session) echo 'kind=note session=s-explicit reason=x' ;;
	spawn) echo 'kind=spawn subject=ticket:T-112 tier=implementer outcome=dispatched' ;;
	raise) echo 'kind=finding.raise subject=pr:#5 data.id=H-1 data.severity=high data.where=a.sh:3' ;;
	blob) echo 'kind=note reason=b --blob "$PAYLOAD"' ;;
	dry) echo '--dry-run kind=note reason=dry' ;;
	bad-kind) echo 'kind=bogus' ;;
	bad-outcome) echo 'kind=review.verdict outcome=maybe data.axis=1' ;;
	bad-token) echo 'kind=session.usage tok_in=01' ;;
	bad-field) echo 'kind=note reasn=x' ;;
	no-kind) echo 'reason=x' ;;
	bad-severity) echo 'kind=finding.raise subject=pr:#5 data.id=H-1 data.severity=urgent' ;;
	no-axis) echo 'kind=review.verdict subject=pr:#5 outcome=pass' ;;
	newline) echo 'kind=note "reason=two${NL}lines"' ;;
	over-cap) echo 'kind=note "reason=$OVER"' ;;
	*) echo "no such form: $1" >&2 && exit 2 ;;
	esac
}

# GOLDEN — <form> TAB <exit status> TAB <stdout> TAB <the event appended>, as
# the sh writer answered (TS and ID for the timestamp and the event id).
GOLDEN=$(cat <<'EOF'
uc5	0		{"v":1,"ts":"TS","id":"ID","kind":"review.verdict","subject":"pr:#120","outcome":"pass","data":{"axis":"1"}}
fields	0		{"v":1,"ts":"TS","id":"ID","kind":"ticket.write","subject":"ticket:#34","related":"prd:#12 ticket:T-112","tier":"implementer","domain":"content","outcome":"stamped","reason":"the first slice","data":{"position":"1/7","label":""}}
tokens	0		{"v":1,"ts":"TS","id":"ID","kind":"session.usage","subject":"session:abc","model":"m","tok_in":10,"tok_out":20,"tok_cache_w":0,"tok_cache_r":5}
escaper	0		{"v":1,"ts":"TS","id":"ID","kind":"note","reason":"say \"hi\" \\ back\ttab é"}
session	0		{"v":1,"ts":"TS","id":"ID","kind":"note","session":"s-explicit","reason":"x"}
spawn	0		{"v":1,"ts":"TS","id":"ID","kind":"spawn","subject":"ticket:T-112","tier":"implementer","outcome":"dispatched","data":{"tools":"Read,Bash,Edit"}}
raise	0		{"v":1,"ts":"TS","id":"ID","kind":"finding.raise","subject":"pr:#5","data":{"id":"H-1","severity":"high","where":"a.sh:3"}}
blob	0		{"v":1,"ts":"TS","id":"ID","kind":"note","reason":"b","blob":"cf0e98fec9abdbab6c51bd02014d3bbc0920c9e2","blob_bytes":21}
dry	0	{"v":1,"ts":"TS","id":"ID","kind":"note","reason":"dry"}
bad-kind	2
bad-outcome	2
bad-token	2
bad-field	2
no-kind	2
bad-severity	2
no-axis	2
newline	2
over-cap	2
EOF
)
FORMS=$(printf '%s\n' "$GOLDEN" | cut -f1)

# golden <form> <column> — one column of a form's pinned answer: 2 the status,
# 3 the stdout, 4 the event.
golden() { printf '%s\n' "$GOLDEN" | awk -F '\t' -v f="$1" -v c="$2" '$1 == f { print $c; exit }'; }

# norm — TS and ID for the two values that differ on every run, after the
# shapes the sh writer gave them are checked by shape_ok.
norm() { sed -e 's/"ts":"[^"]*"/"ts":"TS"/' -e 's/"id":"[^"]*"/"id":"ID"/'; }

# shape_ok <line> — 0 when its ts is a UTC second and its id one the trace's
# own `id --check` accepts: the run id's shape is the trace's to spell, never
# this suite's (runtime/R15).
shape_ok() {
	printf '%s\n' "$1" | grep -Eq '^\{"v":1,"ts":"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z","id":"[^"]+",' &&
		sh "$TRACE" id --check "$(printf '%s\n' "$1" | sed -n 's/^{"v":1,"ts":"[^"]*","id":"\([^"]*\)".*/\1/p')"
}

# new_trace <name> — a fresh trace directory and the policy file naming it.
# Sets TDIR and POLICY.
new_trace() {
	TDIR="$SCRATCH/trace-$1"
	POLICY="$SCRATCH/policy-$1.sh"
	rm -rf "$TDIR"
	printf "TRACE_DIR='%s'\nTRACE_AGENT_TYPES_DIR='%s'\n" "$TDIR" "$TYPES" >"$POLICY"
}

# events — every event line under TDIR, oldest file first.
events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }

# hermetic <path> <cmd…> — the command with this suite's environment.
hermetic() {
	_he_path=$1
	shift
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u CLAUDECODE -u CLAUDE_CODE_SESSION_ID \
		PATH="$_he_path" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$POLICY" "$@"
}

# logged_call <arg…> — the shim's log line for a call with these arguments.
logged_call() {
	printf call
	for _lc_a in "$@"; do printf ' [%s]' "$_lc_a"; done
	printf '\n'
}

# check_answer <label> <form> — T_STATUS, T_OUT and the trace directory against
# the form's pinned answer.
check_answer() {
	_ca_st=$(golden "$2" 2)
	_ca_out=$(golden "$2" 3)
	_ca_ev=$(golden "$2" 4)
	expect_status "$_ca_st" "$1: $2 exits $_ca_st, as the sh writer did"
	_ca_got=$(events)
	if [ -z "$_ca_ev" ]; then
		[ -z "$_ca_got" ] && pass "$1: $2 writes no event" ||
			fail "$1: $2 wrote an event the sh writer did not: $_ca_got"
	elif [ "$(printf '%s\n' "$_ca_got" | grep -c .)" != 1 ]; then
		fail "$1: $2 wrote $(printf '%s\n' "$_ca_got" | grep -c .) event line(s), not the sh writer's one"
	elif ! shape_ok "$_ca_got"; then
		fail "$1: $2's event opens with no sh-writer ts and id: $_ca_got"
	elif [ "$(printf '%s\n' "$_ca_got" | norm)" = "$_ca_ev" ]; then
		pass "$1: $2 writes the sh writer's event line"
	else
		fail "$1: $2 writes '$(printf '%s\n' "$_ca_got" | norm)', the sh writer wrote '$_ca_ev'"
	fi
	if [ -n "$_ca_out" ]; then
		shape_ok "$T_OUT" && [ "$(printf '%s\n' "$T_OUT" | norm)" = "$_ca_out" ] &&
			pass "$1: $2 prints the sh writer's line on stdout" ||
			fail "$1: $2 printed '$T_OUT' on stdout, the sh writer printed '$_ca_out'"
	else
		[ -z "$T_OUT" ] && pass "$1: $2 prints nothing on stdout" ||
			fail "$1: $2 printed on stdout: $T_OUT"
	fi
}

# --- R21 -------------------------------------------------------------------------
banner "R21 trace-sh-emit-forwards-every-argument-form-to-the-program-and-only-emit"
# (Its "and only emit" half is retired by the operator's ruling on T-119; the
# banner keeps T-112's name, which its Accept-test: line holds.)
for form in $FORMS; do
	new_trace "fwd-$form"
	eval "set -- $(case_argv "$form")"
	: >"$SHIMLOG"
	t_exec hermetic "$WITHPROG_PATH" sh "$TRACE" emit "$@"
	want=$(logged_call trace emit "$@")
	if grep -qxF -- "$want" "$SHIMLOG" 2>/dev/null && [ "$(grep -c '^call' "$SHIMLOG")" = 1 ]; then
		pass "R21: trace.sh emit $form called agentic-sdlc trace emit once, with its arguments unchanged"
	else
		fail "R21: trace.sh emit $form did not call agentic-sdlc trace emit once with its arguments — the program saw: $(tr '\n' '|' <"$SHIMLOG")"
	fi
	check_answer "R21 via trace.sh" "$form"
	[ -n "$(golden "$form" 4)" ] && [ "$form" = blob ] && {
		[ -f "$TDIR/blobs/cf/cf0e98fec9abdbab6c51bd02014d3bbc0920c9e2" ] &&
			pass "R21: the blob form stores its payload under blobs/, by its git hash" ||
			fail "R21: the blob form stored no payload at $TDIR/blobs/cf/cf0e98fec9abdbab6c51bd02014d3bbc0920c9e2"
	}
done

# Identity from the environment and from a run begun in this checkout: the
# forwarded emit reads them as the sh writer did.
new_trace fwd-env
: >"$SHIMLOG"
t_exec env TRACE_SESSION=s-env TRACE_RUN=r-env TRACE_PARENT=r-par \
	PATH="$WITHPROG_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off \
	TRACE_CONFIG="$POLICY" sh "$TRACE" emit kind=note reason=x
expect_status 0 "R21: an emit with its identity in the environment exits 0"
grep -qxF -- "$(logged_call trace emit kind=note reason=x)" "$SHIMLOG" 2>/dev/null &&
	pass "R21: and was forwarded to the program" ||
	fail "R21: the emit with its identity in the environment was not forwarded — the program saw: $(tr '\n' '|' <"$SHIMLOG")"
[ "$(events | norm)" = '{"v":1,"ts":"TS","id":"ID","kind":"note","session":"s-env","run":"r-env","parent":"r-par","reason":"x"}' ] &&
	pass "R21: the event carries TRACE_SESSION, TRACE_RUN and TRACE_PARENT, as the sh writer's did" ||
	fail "R21: the event's identity is not the environment's: $(events)"

new_trace fwd-stack
: >"$SHIMLOG"
t_exec hermetic "$WITHPROG_PATH" sh "$TRACE" begin implement subject=ticket:T-112
RUN=$T_OUT
expect_status 0 "R21: begin opens a run with the program on PATH"
t_exec hermetic "$WITHPROG_PATH" sh "$TRACE" emit kind=note reason=inside
expect_status 0 "R21: an emit inside that run exits 0"
grep -qxF -- "$(logged_call trace emit kind=note reason=inside)" "$SHIMLOG" 2>/dev/null &&
	pass "R21: and was forwarded to the program" ||
	fail "R21: the emit inside a begun run was not forwarded — the program saw: $(tr '\n' '|' <"$SHIMLOG")"
case $(events | grep '"reason":"inside"') in
*"\"run\":\"$RUN\""*) pass "R21: the forwarded emit carries the run begin printed, read from this checkout's run stack" ;;
*) fail "R21: the emit inside run '$RUN' does not carry it: $(events | grep '"reason":"inside"')" ;;
esac
t_exec hermetic "$WITHPROG_PATH" sh "$TRACE" end "$RUN"
expect_status 0 "R21: end closes the run"

# Every other subcommand is the program's too: the operator's ruling on T-119
# retired this banner's "only emit" half, so each one now forwards, once, with
# its arguments unchanged.
for sub in dir 'show ticket:T-112' summary verify; do
	: >"$SHIMLOG"
	# shellcheck disable=SC2086 # the subcommand and its argument, split on purpose
	t_exec hermetic "$WITHPROG_PATH" sh "$TRACE" $sub
	expect_status 0 "R21: trace.sh $sub exits 0"
	# shellcheck disable=SC2086
	grep -qxF -- "$(logged_call trace $sub)" "$SHIMLOG" 2>/dev/null && [ "$(grep -c '^call \[trace\]' "$SHIMLOG")" = 1 ] &&
		pass "R21: trace.sh $sub called agentic-sdlc trace $sub once, as every subcommand does since T-119" ||
		fail "R21: trace.sh $sub did not call agentic-sdlc trace $sub once — the program saw: $(tr '\n' '|' <"$SHIMLOG")"
done

banner "R21 the-program-trace-emit-writes-the-sh-writers-event-and-status"
# The program on its own, asked as trace.sh asks it. The spawn form is left to
# the forwarding banner: its tool list comes from the policy file's agent-type
# directory, which reaches the program however trace.sh hands it over.
for form in $FORMS; do
	[ "$form" = spawn ] && continue
	new_trace "direct-$form"
	eval "set -- $(case_argv "$form")"
	t_exec hermetic "$NOPROG_PATH" env TRACE_DIR="$TDIR" "${BIN:-/nonexistent/agentic-sdlc}" trace emit "$@"
	check_answer "R21 the program" "$form"
done

# --- R22 -------------------------------------------------------------------------
banner "R22 trace-sh-emit-with-the-program-absent-names-the-install-command"
new_trace absent
[ -z "$(PATH=$NOPROG_PATH command -v agentic-sdlc 2>/dev/null)" ] ||
	fail "R22: PATH still finds an agentic-sdlc with every directory holding one taken out"
t_exec hermetic "$NOPROG_PATH" sh "$TRACE" emit kind=review.verdict subject=pr:#120 outcome=pass data.axis=1
[ "$T_STATUS" != 0 ] && pass "R22: with no program on PATH, trace.sh emit exits non-zero ($T_STATUS)" ||
	fail "R22: with no program on PATH, trace.sh emit exited 0"
said=$(printf '%s\n%s\n' "$T_OUT" "$T_ERR" | grep -c .)
[ "$said" = 1 ] && pass "R22: it prints one line" ||
	fail "R22: it printed $said line(s), not one: $(printf '%s|%s' "$T_OUT" "$T_ERR")"
line=$(printf '%s\n%s\n' "$T_OUT" "$T_ERR" | grep . | head -1)
case $line in
*agentic-sdlc*install.sh* | *install.sh*agentic-sdlc*) pass "R22: the line names the program and the install command: $line" ;;
*) fail "R22: the line does not name agentic-sdlc and install.sh: $line" ;;
esac
[ -z "$(events)" ] && pass "R22: no event is written" ||
	fail "R22: an event was written with no program: $(events)"

# --- R23 -------------------------------------------------------------------------
banner "R23 the-existing-trace-suites-pass-against-the-forwarding-trace-sh"
# Each suite as it is in this tree, run with the shim first on PATH and the
# release feed off. A suite's emits reach the program through trace.sh, so the
# shim's log must hold `trace emit` calls when the suite is done.
for suite in trace trace-hooks trace-skills; do
	: >"$SHIMLOG"
	if [ -z "$BIN" ]; then
		fail "R23: tests/$suite.test.sh not run — $BUILD_WHY"
		continue
	fi
	PATH="$WITHPROG_PATH" AGENTIC_SDLC_FEED=off sh "$ROOT/tests/$suite.test.sh" >"$SCRATCH/$suite.log" 2>&1
	st=$?
	[ "$st" = 0 ] && pass "R23: tests/$suite.test.sh passes against the forwarding trace.sh" || {
		fail "R23: tests/$suite.test.sh exits $st against the forwarding trace.sh"
		grep -E '^  FAIL' "$SCRATCH/$suite.log" | head -10 | sed 's/^/        > /'
	}
	n=$(grep -c '^call \[trace\] \[emit\]' "$SHIMLOG" 2>/dev/null)
	[ "${n:-0}" -gt 0 ] && pass "R23: and its emits went through agentic-sdlc trace emit ($n call(s))" ||
		fail "R23: tests/$suite.test.sh ran no emit through agentic-sdlc trace emit — trace.sh wrote its events itself"
done

t_done "trace-program"
