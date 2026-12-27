#!/bin/sh
# tests/trace-cost-missing.test.sh — the trace's cost summary counts the
# spawns and sessions that carry no usage, and prints `cost: unknown (<n>
# missing)` and no total above 5% (PRD-21, T-147; reliability R12, R13, R14,
# R21).
#
# The acceptance tests T-147's build must turn green unedited, one banner per
# claim, each named on T-147's `Accept-test:` lines. Each drives the summary
# only through its seam: `sh scripts/trace.sh summary [--since <day>]`, run in
# a fixture repository holding this tree's scripts/, its stdout read.
#
# WHAT A UNIT IS, the reading these tests settle beyond the ticket's words:
#
#   a SPAWN      one `agent:<id>` subject of `agent.stop` events — the event
#                the subagent stop hook writes, carrying that agent's tokens
#   a SESSION    one `session:<id>` subject of `session.usage` events — the
#                event the session end hook writes, carrying its tokens
#   NO USAGE     a unit none of whose usage events carries a token count: the
#                hooks' `outcome=fail` events (a transcript not read, a wait
#                that ran out), and an `agent.stop` with no outcome and no
#                tokens (the payload named no transcript)
#
# A unit is counted once whatever number of usage events it has: one session
# has two `session.usage` events (two models), one spawn two token-bearing
# `agent.stop` events. Every session also has a `session.start`, and every
# `agent.stop` names one of the fixture's sessions in its `session` field, so
# a reader that finds the sessions by either finds the same fifty.
#
# THE OUTPUT these tests settle:
#
#   more than the threshold missing   a stdout line `cost: unknown (<n>
#                                     missing)`, and no total: no `TOTAL` row
#                                     whose cost cell is a number, and no
#                                     `cost:` line carrying one
#   the threshold or fewer missing    the table's `TOTAL` row with its cost,
#                                     as today, and a stdout line saying `<n>
#                                     missing`, never `unknown`
#
# THE THRESHOLD is the trace policy's TRACE_USAGE_MISSING_PCT — a whole
# percentage, 5 when the policy names none (a consumer's policy file predates
# it) — read, like every judging value, from scripts/trace.config.sh as
# POLICY_BASE has it when that is set, and from the working tree when not.
#
# THE FIXTURE TRACES, each 150 spawns and 50 sessions, one usage event a unit
# but the two doubles, every token-bearing event 1000000 tokens in at the
# fixture's price of 1 USD per million — so a trace with <m> missing totals
# (202 - <m>) USD:
#
#   six      6 missing (4 spawns, 2 sessions)   3%    → 196.000000, `6 missing`
#   ten     10 missing (7 spawns, 3 sessions)   5%    → 192.000000, `10 missing`
#   fourteen 14 missing (10 spawns, 4 sessions) 7%    → unknown (14 missing)
#   window   `six`, plus 50 spawns with no usage a month earlier: 6 missing
#            inside --since, 56 of 250 over the whole trace
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, no TRACE_*
# but the case's TRACE_DIR and no POLICY_BASE but the case's, and git held
# below the scratch directory. The program is built here, from this tree, by
# tests/lib.sh's t_build_program and put first on PATH, so the summary runs
# wherever the trace's port put it; no cargo, or a failed build, FAILS naming
# why — never a skip.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/trace-cost-missing.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)
BASE_PATH=$PATH

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi

# path_without_program — BASE_PATH with every directory holding an executable
# agentic-sdlc taken out: this machine may have one installed.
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
PROGDIR="$SCRATCH/progbin"
mkdir -p "$PROGDIR"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
WITHPROG_PATH="$PROGDIR:$NOPROG_PATH"
HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# --- the fixture repository -----------------------------------------------------
# This tree's scripts/, committed on main with the fixture's trace policy.
FX="$SCRATCH/fx"
mkdir -p "$FX"
t_git_identity "$FX" "Cost Fixture" "fixture@example.invalid"
(cd "$ROOT/scripts" && tar -cf - .) | (mkdir -p "$FX/scripts" && cd "$FX/scripts" && tar -xf -)
rm -f "$FX/scripts/trace.kit.config.sh"

# policy <threshold line|-> — the fixture's trace policy: a price for the two
# fixture models, and the threshold line as given (`-` writes none).
policy() {
	printf '%s\n' "# The fixture's trace policy: plain assignments only." \
		"TRACE_DIR=''" \
		"TRACE_PRICE_MODEL_FOR_TESTS='1,0,0,0'" \
		"TRACE_PRICE_MODEL_FOR_OTHERS='1,0,0,0'"
	[ "$1" = - ] || printf '%s\n' "$1"
}
policy "TRACE_USAGE_MISSING_PCT='5'" >"$FX/scripts/trace.config.sh"
git -C "$FX" add -A
git -C "$FX" commit -q -m "chore: the fixture"

# --- the fixture traces ---------------------------------------------------------
TRACES="$SCRATCH/traces"

# gen_trace <name> <spawns missing> <sessions missing> [<old spawns missing>] —
# a trace directory under TRACES: SCHEMA 1 and one day's events, 150 spawns
# and 50 sessions on 2026-12-05, and the old spawns, all missing, on
# 2026-11-05. Spawn 1 is missing with no outcome and no tokens, the other
# missing ones `outcome=fail`; spawn 150 and session 50 carry two
# token-bearing events each.
gen_trace() {
	_gt_d="$TRACES/$1"
	mkdir -p "$_gt_d/events"
	printf '1\n' >"$_gt_d/SCHEMA"
	awk -v ms="$2" -v ss="$3" -v old="${4:-0}" -v dir="$_gt_d/events" '
	function stamp(day, n,    h, m, s) {
		h = 8 + int(n / 3600); m = int(n % 3600 / 60); s = n % 60
		return sprintf("%sT%02d:%02d:%02dZ", day, h, m, s)
	}
	function line(day, kind, rest,    ts, id) {
		seq++
		ts = stamp(day, seq)
		id = ts
		gsub(/[-:]/, "", id)
		id = sprintf("%s-%d-%08x", id, 4000 + seq, seq)
		printf "{\"v\":1,\"ts\":\"%s\",\"id\":\"%s\",\"kind\":\"%s\",%s}\n", ts, id, kind, rest > (dir "/" day ".jsonl")
	}
	function tok(model) {
		return sprintf("\"model\":\"%s\",\"tok_in\":1000000,\"tok_out\":0,\"tok_cache_w\":0,\"tok_cache_r\":0", model)
	}
	function stop(day, a, sess, how,    head) {
		head = sprintf("\"skill\":\"implement\",\"subject\":\"agent:a%04d\",\"related\":\"session:sess-%04d\",\"session\":\"sess-%04d\",\"tier\":\"implementer\"", a, sess, sess)
		if (how == "none")
			line(day, "agent.stop", head ",\"reason\":\"the payload named no subagent transcript, so no tokens were read\"")
		else if (how == "fail")
			line(day, "agent.stop", head ",\"outcome\":\"fail\",\"reason\":\"the subagent transcript did not end on a final message within the 3000 ms bound, so no tokens were read\"")
		else
			line(day, "agent.stop", head "," tok("model-for-tests") ",\"data\":{\"msgs\":\"3\"}")
	}
	BEGIN {
		day = "2026-11-05"
		for (a = 1; a <= old; a++) stop(day, 1000 + a, (a - 1) % 50 + 1, "fail")
		seq = 0
		day = "2026-12-05"
		for (s = 1; s <= 50; s++)
			line(day, "session.start", sprintf("\"subject\":\"session:sess-%04d\",\"session\":\"sess-%04d\",\"model\":\"model-for-tests\",\"data\":{\"source\":\"startup\"}", s, s))
		for (a = 1; a <= 150; a++) {
			how = (a == 1 && ms > 0) ? "none" : (a <= ms ? "fail" : "ok")
			stop(day, a, (a - 1) % 50 + 1, how)
			if (a == 150) stop(day, a, (a - 1) % 50 + 1, "ok")
		}
		for (s = 1; s <= 50; s++) {
			head = sprintf("\"subject\":\"session:sess-%04d\",\"session\":\"sess-%04d\"", s, s)
			if (s <= ss)
				line(day, "session.usage", head ",\"outcome\":\"fail\",\"reason\":\"the transcript the payload named cannot be read: none named\"")
			else
				line(day, "session.usage", head "," tok("model-for-tests") ",\"data\":{\"msgs\":\"9\"}")
			if (s == 50)
				line(day, "session.usage", head "," tok("model-for-others") ",\"data\":{\"msgs\":\"2\"}")
		}
	}'
}
gen_trace six 4 2
gen_trace ten 7 3
gen_trace fourteen 10 4
gen_trace window 4 2 50

# summary <prefix> <trace> <args…> — `sh FX/scripts/trace.sh summary <args>`
# in the fixture, on a fresh copy of the trace, with CASE_PB as POLICY_BASE
# when set; stdout, stderr and status kept under <prefix>.
summary() {
	_sm_p=$1
	_sm_t=$2
	shift 2
	rm -rf "$SCRATCH/td"
	cp -R "$TRACES/$_sm_t" "$SCRATCH/td"
	set -- sh "$FX/scripts/trace.sh" summary "$@"
	[ -z "${CASE_PB:-}" ] || set -- POLICY_BASE="$CASE_PB" "$@"
	(cd "$FX" && env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_QUIET -u TRACE_CONFIG \
		-u AGENTIC_SDLC_SCRIPT -u POLICY_BASE -u GIT_DIR -u GIT_WORK_TREE \
		PATH="${RUN_PATH:-$WITHPROG_PATH}" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" GIT_CONFIG_NOSYSTEM=1 AGENTIC_SDLC_FEED=off \
		TRACE_DIR="$SCRATCH/td" "$@") </dev/null >"$_sm_p.out" 2>"$_sm_p.err"
	echo $? >"$_sm_p.status"
}

# total_of <prefix> — the cost cell of the TOTAL row, or nothing.
total_of() { awk '$1 == "TOTAL" { print $NF }' "$1.out" | tail -1; }

show() { sed 's/^/        > /' "$1" | head -"${2:-12}"; }

# expect_total <label> <prefix> <n missing> <total> — exit 0, the TOTAL row's
# cost is <total>, a line says `<n> missing`, and none says `unknown`.
expect_total() {
	if [ "$(cat "$2.status")" = 0 ] && [ "$(total_of "$2")" = "$4" ] &&
		grep -Eq "(^|[^0-9])$3 missing" "$2.out" && ! grep -q 'unknown' "$2.out"; then
		pass "$1: the total $4 and '$3 missing'"
	else
		fail "$1: expected exit 0, the TOTAL row's cost $4, a line saying '$3 missing' and no 'unknown' (got exit $(cat "$2.status"), total '$(total_of "$2")')"
		show "$2.out"
	fi
}

# expect_unknown <label> <prefix> <n missing> — exit 0, the line `cost:
# unknown (<n> missing)`, and no total anywhere on stdout.
expect_unknown() {
	_eu_tot=$(total_of "$2")
	_eu_num=0
	case $_eu_tot in *[0-9]*) _eu_num=1 ;; esac
	grep -Eq '^cost:[[:space:]]*[0-9]' "$2.out" && _eu_num=1
	if [ "$(cat "$2.status")" = 0 ] && grep -Eq "^cost: unknown \\($3 missing\\)[[:space:]]*\$" "$2.out" && [ "$_eu_num" = 0 ]; then
		pass "$1: 'cost: unknown ($3 missing)' and no total"
	else
		fail "$1: expected exit 0, the line 'cost: unknown ($3 missing)' and no total (got exit $(cat "$2.status"), TOTAL cost '$_eu_tot')"
		show "$2.out"
	fi
}

# --- the fixtures read as they should -------------------------------------------
banner "The fixture traces verify clean and total as the fixture says"
for t in six ten fourteen window; do
	rm -rf "$SCRATCH/td"
	cp -R "$TRACES/$t" "$SCRATCH/td"
	if (cd "$FX" && env -u TRACE_CONFIG -u POLICY_BASE PATH="$WITHPROG_PATH" HOME="$HOMEDIR" AGENTIC_SDLC_FEED=off \
		GIT_CEILING_DIRECTORIES="$SCRATCH" TRACE_DIR="$SCRATCH/td" sh "$FX/scripts/trace.sh" verify) \
		>"$SCRATCH/verify.out" 2>&1 </dev/null; then
		pass "the $t trace verifies clean"
	else
		fail "the $t trace does not verify clean — the fixture is wrong, not the summary:"
		show "$SCRATCH/verify.out" 6
	fi
done
for c in six:196.000000 ten:192.000000; do
	summary "$SCRATCH/pre" "${c%%:*}"
	awk '$1 == "TOTAL" { print $2, $NF }' "$SCRATCH/pre.out" | grep -qx "[0-9]* ${c#*:}" &&
		pass "the ${c%%:*} trace's TOTAL row costs ${c#*:}" ||
		{ fail "the ${c%%:*} trace's TOTAL row does not cost ${c#*:}:"; show "$SCRATCH/pre.out"; }
done

# ================================================================================
# R12 — the summary counts the window's spawns and sessions with no usage
# ================================================================================
banner "R12 the-summary-counts-the-windows-spawns-and-sessions-with-no-usage"
summary "$SCRATCH/r12-six" six
expect_total "6 of 200 missing — 4 spawns (one with no outcome) and 2 sessions, each unit once" "$SCRATCH/r12-six" 6 196.000000
summary "$SCRATCH/r12-since" window --since 2026-12-01
expect_total "--since 2026-12-01: only the window's 6 of 200, not the 50 a month earlier" "$SCRATCH/r12-since" 6 196.000000
summary "$SCRATCH/r12-whole" window
expect_unknown "the whole trace: 56 of 250 missing" "$SCRATCH/r12-whole" 56

# ================================================================================
# R13 — above the threshold: unknown, and no total
# ================================================================================
banner "R13 above-5-percent-missing-prints-cost-unknown-and-no-total"
summary "$SCRATCH/r13-fourteen" fourteen
expect_unknown "14 of 200 missing (7%)" "$SCRATCH/r13-fourteen" 14
summary "$SCRATCH/r13-by" fourteen --by model
expect_unknown "14 of 200 missing, grouped by model" "$SCRATCH/r13-by" 14

banner "R13 the-threshold-is-a-trace-policy-value-read-at-the-base"
# The shipped trace policy names the value, as it names every trace value.
grep -Eq '^TRACE_USAGE_MISSING_PCT=' "$ROOT/scripts/trace.config.sh" &&
	pass "the shipped scripts/trace.config.sh names TRACE_USAGE_MISSING_PCT" ||
	fail "the shipped scripts/trace.config.sh names no TRACE_USAGE_MISSING_PCT"
# A branch that loosens the threshold in its working tree to 50%: judged at
# the base, the base's 5% holds; with no base, the working tree's value is the
# policy, so the value is read and never a constant.
policy "TRACE_USAGE_MISSING_PCT='50'" >"$FX/scripts/trace.config.sh"
CASE_PB=main summary "$SCRATCH/r13-base" fourteen
expect_unknown "the working tree loosened to 50%, POLICY_BASE=main judges at 5%" "$SCRATCH/r13-base" 14
summary "$SCRATCH/r13-wt" fourteen
expect_total "the working tree's 50%, no POLICY_BASE" "$SCRATCH/r13-wt" 14 188.000000
# A base whose policy tightens it to 2%: six missing (3%) is unknown there.
git -C "$FX" checkout -q -b tight
policy "TRACE_USAGE_MISSING_PCT='2'" >"$FX/scripts/trace.config.sh"
git -C "$FX" commit -q -am "chore: a 2% threshold"
git -C "$FX" checkout -q main
policy "TRACE_USAGE_MISSING_PCT='50'" >"$FX/scripts/trace.config.sh"
CASE_PB=tight summary "$SCRATCH/r13-tight" six
expect_unknown "POLICY_BASE=tight, whose policy says 2%: 6 of 200" "$SCRATCH/r13-tight" 6
# A policy naming no threshold: 5%.
git -C "$FX" checkout -q -b unnamed
policy - >"$FX/scripts/trace.config.sh"
git -C "$FX" commit -q -am "chore: no threshold named"
CASE_PB=unnamed summary "$SCRATCH/r13-unnamed14" fourteen
expect_unknown "a policy naming no threshold: 5%, so 14 of 200 is unknown" "$SCRATCH/r13-unnamed14" 14
CASE_PB=unnamed summary "$SCRATCH/r13-unnamed10" ten
expect_total "a policy naming no threshold: 5%, so 10 of 200 totals" "$SCRATCH/r13-unnamed10" 10 192.000000
git -C "$FX" checkout -q -f main

# ================================================================================
# R14 — at or under the threshold: the total and the count missing
# ================================================================================
banner "R14 five-percent-or-fewer-missing-prints-the-total-and-the-count-missing"
summary "$SCRATCH/r14-six" six
expect_total "6 of 200 missing (3%)" "$SCRATCH/r14-six" 6 196.000000
summary "$SCRATCH/r14-ten" ten
expect_total "exactly 10 of 200 missing (5%)" "$SCRATCH/r14-ten" 10 192.000000
CASE_PB=main summary "$SCRATCH/r14-ten-base" ten
expect_total "exactly 10 of 200 missing, judged at the base" "$SCRATCH/r14-ten-base" 10 192.000000

# ================================================================================
# R21 — the trace's port landed first, and its suites still pass
# ================================================================================
INSTALL_NOTE="x trace: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
FORWARD_EXEC='AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc trace "$@"'
# is_forward <file> — T-119's forward shape (tests/port-trace.test.sh): the
# shebang, comments, blanks, one-line literal assignments, and one last line
# that prints the install note, exits 127 and ends in the exec; no function.
is_forward() {
	_if_f=$1
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	_if_last=$(printf '%s\n' "$_if_code" | tail -1)
	case $_if_last in *"$FORWARD_EXEC") ;; *) return 1 ;; esac
	case $_if_last in *"echo \"$INSTALL_NOTE\" >&2"*) ;; *) return 1 ;; esac
	case $_if_last in *'exit 127'*) ;; *) return 1 ;; esac
	printf '%s\n' "$_if_code" | grep -Eq '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)' && return 1
	printf '%s\n' "$_if_code" | sed '$d' | grep -Ev "^[A-Z_][A-Z0-9_]*=('[^']*'|[A-Za-z0-9_.:/-]*)\$" | grep -q . && return 1
	return 0
}

banner "R21 the-summary-runs-in-the-program-behind-the-trace-forward"
if is_forward "$ROOT/scripts/trace.sh"; then
	pass "scripts/trace.sh is the forward: the trace's port landed first"
else
	fail "scripts/trace.sh is not the forward — the summary changes an sh body the trace's port (T-119) has not yet moved into the program"
fi
CALLS="$SCRATCH/calls"
mkdir -p "$SCRATCH/shimbin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\nexec "%s" "$@"\n' "$CALLS" "$BIN" >"$SCRATCH/shimbin/agentic-sdlc"
chmod +x "$SCRATCH/shimbin/agentic-sdlc"
: >"$CALLS"
RUN_PATH="$SCRATCH/shimbin:$NOPROG_PATH" summary "$SCRATCH/r21-shim" fourteen
grep -qx 'trace summary' "$CALLS" && pass "trace.sh summary calls agentic-sdlc trace summary" ||
	fail "trace.sh summary did not call the program as 'trace summary': $(tr '\n' '|' <"$CALLS")"
expect_unknown "the summary through the forward" "$SCRATCH/r21-shim" 14

banner "R21 the-trace-suites-pass-against-the-forward"
for s in trace trace-hooks trace-skills trace-prices outcome-recorder push-trace-guard; do
	if ! is_forward "$ROOT/scripts/trace.sh"; then
		fail "tests/$s.test.sh: scripts/trace.sh is not yet the forward, so the suite judges the sh body, not the program"
		continue
	fi
	if env PATH="$WITHPROG_PATH" AGENTIC_SDLC_FEED=off sh "$ROOT/tests/$s.test.sh" >"$SCRATCH/suite-$s.log" 2>&1; then
		pass "tests/$s.test.sh passes, unchanged, against the forward"
	else
		fail "tests/$s.test.sh fails against the forward:"
		grep -E '^ *(FAIL|not ok)' "$SCRATCH/suite-$s.log" | head -8 | sed 's/^/        | /'
		tail -3 "$SCRATCH/suite-$s.log" | sed 's/^/        | /'
	fi
done

banner "R21 the-fragment-lands-unreleased-and-self-host-reports-each-moved-file"
FRAG="$ROOT/.unreleased/T-147.md"
if [ -f "$FRAG" ]; then
	pass ".unreleased/T-147.md is there"
	moves=$(sed -n 's/^Moves: //p' "$FRAG")
	for p in $moves; do
		grep -qx "  $p" "$ROOT/VERSION" && pass "the fragment's Moves: $p is VERSION-listed" ||
			fail "the fragment's Moves: $p is not a VERSION-listed path"
	done
	if env PATH="$WITHPROG_PATH" AGENTIC_SDLC_FEED=off sh "$ROOT/tests/self-host.test.sh" >"$SCRATCH/suite-self-host.log" 2>&1; then
		pass "tests/self-host.test.sh is green"
	else
		fail "tests/self-host.test.sh is red:"
		grep -E '^ *(FAIL|not ok)' "$SCRATCH/suite-self-host.log" | head -8 | sed 's/^/        | /'
	fi
	for p in $moves; do
		grep -q "unreleased: $p (.unreleased/T-147.md)" "$SCRATCH/suite-self-host.log" &&
			pass "the self-host suite reports $p unreleased: under the fragment" ||
			fail "the self-host suite does not report $p unreleased: under .unreleased/T-147.md"
	done
else
	fail ".unreleased/T-147.md is missing: the summary is shipped and lands unreleased (ADR-0053); the self-host suite is not run without it"
fi

t_done
