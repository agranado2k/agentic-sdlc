#!/bin/sh
# tests/port-first-tools.test.sh — wave 1's first port: the failure
# signature, the coverage check and the check-table reader, moved into the
# program (PRD-18, T-115; port/R1, port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM PRINTS THE SH TOOLS' LINES (port/R3). `agentic-sdlc
#   failure-signature`, `agentic-sdlc coverage` and `agentic-sdlc check-table`
#   take the sh tools' arguments and standard input and give their stdout,
#   stderr, exit status — and, for `streak`, the state file it rewrites —
#   byte for byte. THE REFERENCE is each sh tool as it was before the port:
#   `scripts/` at REF_COMMIT (main, T-114 landed, before T-115), extracted
#   with git into a scratch directory, the current tree's vocabulary policy
#   copied beside it so both sides read the same tokens. The program is run
#   directly, AGENTIC_SDLC_SCRIPT set as the forward sets it.
#
# - EACH FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh scripts/<tool>.sh`
#   gives what the program run directly gives, on the same cases.
#
# - EACH SH FILE IS THE FORWARD (port/R2). The tool's file is its shebang,
#   comments, blanks and the one guarded exec line of docs/specs/port.md's
#   ruling 5; the inventory lists it `rust` and holds the tree; the
#   requirement library it sourced stays sh for its remaining callers.
#
# - THE TOOLS' SUITES PASS AGAINST THE FORWARD (port/R1). Each tool's own
#   suite runs, unchanged, with the program first on PATH, once its file is
#   the forward — so it is the program those suites judge.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME and no
# VOCAB_CONFIG or POLICY_BASE. The program is built here, from this tree, by
# tests/lib.sh's t_build_program: no cargo, or a failed build, FAILS every
# case naming why — never a skip. REF_COMMIT must be reachable: a shallow
# clone fails the reference banner, naming why.
#
# One banner per acceptance test, each named on T-115's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-first-tools.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

REF_COMMIT=26276dc2ba4cb06c77a1799e600cccb3fc72d06f
TOOLS="failure-signature coverage check-table"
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

# hermetic <cmd…> — the command with this suite's environment, the program
# first on PATH.
hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u AGENTIC_SDLC_SCRIPT -u VOCAB_CONFIG -u POLICY_BASE \
		PATH="$WITHPROG_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off "$@"
}

# --- the reference: the sh tools before the port --------------------------------
banner "Extract the sh tools as they were before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts | tar -x -C "$REF"; then
	cp "$ROOT/scripts/vocab.config.sh" "$REF/scripts/vocab.config.sh"
	pass "scripts/ at $REF_COMMIT, with this tree's vocabulary policy"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for t in $TOOLS; do
	[ -f "$REF/scripts/$t.sh" ] && ! grep -q 'exec agentic-sdlc' "$REF/scripts/$t.sh" &&
		pass "the reference $t.sh is an sh body" || fail "no sh body for $t.sh at REF_COMMIT"
done

WORK="$SCRATCH/work"
mkdir -p "$WORK"

# run_to <prefix> <cmd…> — run it in WORK with stdin from RUN_IN (or
# /dev/null), its streams kept byte for byte in <prefix>.out and <prefix>.err
# and its status in <prefix>.status. Always returns 0.
run_to() {
	_rt_p=$1
	shift
	(cd "$WORK" && "$@") <"${RUN_IN:-/dev/null}" >"$_rt_p.out" 2>"$_rt_p.err"
	echo $? >"$_rt_p.status"
	return 0
}

# ref <prefix> <tool> <args…> — the sh tool before the port.
ref() {
	_rf_p=$1
	_rf_t=$2
	shift 2
	run_to "$_rf_p" hermetic sh "$REF/scripts/$_rf_t.sh" "$@"
	# A message that names where the tool lives names the tree's copy.
	sed "s#$REF/#$ROOT/#g" "$_rf_p.err" >"$_rf_p.err.n" && mv "$_rf_p.err.n" "$_rf_p.err"
}

# prog <prefix> <tool> <args…> — the program's subcommand run directly, as the
# forward runs it.
prog() {
	_pg_p=$1
	_pg_t=$2
	shift 2
	run_to "$_pg_p" hermetic env AGENTIC_SDLC_SCRIPT="$ROOT/scripts/$_pg_t.sh" "$BIN" "$_pg_t" "$@"
}

# fwd <prefix> <tool> <args…> — the tool's file in this tree, as callers run it.
fwd() {
	_fw_p=$1
	_fw_t=$2
	shift 2
	run_to "$_fw_p" hermetic sh "$ROOT/scripts/$_fw_t.sh" "$@"
}

# show <file> — a file's bytes for a failure message.
show() { sed 's/^/        > /' "$1" | head -12; }

# same_run <a> <b> — 0 when the two runs gave the same stdout, stderr and status.
same_run() {
	cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.status" "$2.status"
}

# differ <label> <a-name> <a> <b-name> <b> — the failure message for two runs.
differ() {
	fail "$1: $2 and $4 differ (status $(cat "$3.status") vs $(cat "$5.status"))"
	echo "        $2 stdout:"
	show "$3.out"
	echo "        $2 stderr:"
	show "$3.err"
	echo "        $4 stdout:"
	show "$5.out"
	echo "        $4 stderr:"
	show "$5.err"
}

# CASES — every case the comparison banners replay, one per line:
# <tool><TAB><label><TAB><stdin file or -><TAB><args…, TAB-separated>.
# No argument may be empty or hold a tab or a newline: hand_cases takes those.
CASES="$SCRATCH/cases"
: >"$CASES"
TAB=$(printf '\t')
case_add() {
	_ca_tool=$1
	_ca_label=$2
	_ca_in=$3
	shift 3
	{
		printf '%s\t%s\t%s' "$_ca_tool" "$_ca_label" "$_ca_in"
		for _ca_a in "$@"; do printf '\t%s' "$_ca_a"; done
		printf '\n'
	} >>"$CASES"
}

# --- the failure signature's cases -----------------------------------------------
F="$WORK/fs"
mkdir -p "$F"
printf 'starting run 2026-10-21T10:41:40.1234567Z\nok 1 - fine\nnot ok 2 - expected 3, got 2 at 10:41:40.123 run 123456789 commit abc1234def\nmore error later\n' >"$F/mixed.log"
printf '  \n\n   first real line   \nsecond line\n' >"$F/no-error.log"
: >"$F/empty.log"
printf 'Error: build failed at 2026-10-21\r\nnext\r\n' >"$F/crlf.log"
{
	printf 'fail '
	i=0
	while [ $i -lt 60 ]; do
		printf 'word%s ' "$i"
		i=$((i + 1))
	done
	printf '\n'
} >"$F/long.log"
printf 'FAIL 20261021T104216Z on 2026-10-21 pid 4242 ids deadbeef12 cafe123 abcdefg 1234567890abcdef line 212\n' >"$F/ids.log"
printf 'nothing here\nASSERTION something broke\n' >"$F/case.log"
printf 'x\nerror: relative name with an equals sign\n' >"$WORK/a=b.log"
for l in mixed no-error empty crlf long ids case; do
	case_add failure-signature "sign $l.log" - sign checks "fs/$l.log"
done
case_add failure-signature "sign, the log on stdin" "$F/mixed.log" sign checks
case_add failure-signature "sign, the log named -" "$F/crlf.log" sign 'ci / test' -
case_add failure-signature "sign, a relative log named a=b.log" - sign checks a=b.log
case_add failure-signature "no verb" -
case_add failure-signature "an unknown verb" - sig checks fs/mixed.log
case_add failure-signature "sign with no name" - sign
case_add failure-signature "sign with no such log" - sign checks fs/absent.log
case_add failure-signature "streak with no state file" - streak
case_add failure-signature "streak with a state file in no directory" - streak "$WORK/no/such/dir/state"

# --- the coverage check's cases --------------------------------------------------
C="$WORK/cov"
mkdir -p "$C"
printf '# PRD\n\nSome prose naming R9. in passing.\n\nR1. one\nR2. two\nprocess/R10. three\n  R4. indented, not a requirement\nR5 no full stop\nR3.\nR1234567. past the bound\ntoolong-area-name-that-runs-past-thirty-two/R8. past the bound\n' >"$C/prd.md"
printf '# PRD\n\nNo requirement lines here.\n' >"$C/old-prd.md"
printf 'Covers: R1, R2\n' >"$C/1"
printf 'Covers: none (prefactor)\n' >"$C/2"
printf 'A ticket with no stamp.\n' >"$C/3"
printf 'Covers: R10\n' >"$C/4"
printf 'Covers: process/R10, R3\n' >"$C/5"
printf 'Covers: R1 and R2\n' >"$C/bad-list"
printf 'Covers: R1\nCovers: R2\n' >"$C/two-lines"
printf 'Covers: R1\n' >"$C/bad label"
printf 'Covers: R1234567\n' >"$C/past-bound"
printf '**Covers:** R1\n' >"$C/wrapped"
printf 'Covers: none (open-issue)\n' >"$C/open-issue"
printf 'Covers: none (release)\n' >"$C/release"
printf 'Covers: none\n' >"$C/bare-none"
printf 'Covers: R1, R2\r\n' >"$C/crlf"
printf '  Covers: R3\n' >"$C/indented"
case_add coverage "a gap: uncovered ids in the PRD's order" - cov/prd.md cov/1 cov/2
case_add coverage "everything covered" - cov/prd.md cov/1 cov/5
case_add coverage "an orphan after the uncovered" - cov/prd.md cov/1 cov/3 cov/4
case_add coverage "R10 does not cover process/R10" - cov/prd.md cov/1 cov/4 cov/2
case_add coverage "a Covers: line that is no list" - cov/prd.md cov/1 cov/bad-list
case_add coverage "a ticket with two Covers: lines" - cov/prd.md cov/two-lines
case_add coverage "a label outside the label shape" - cov/prd.md "cov/bad label"
case_add coverage "an id past the bound" - cov/prd.md cov/past-bound
case_add coverage "a wrapped **Covers:** is never read" - cov/prd.md cov/5 cov/wrapped
case_add coverage "every exemption" - cov/prd.md cov/1 cov/5 cov/open-issue cov/release cov/2
case_add coverage "a bare none" - cov/prd.md cov/1 cov/5 cov/bare-none
case_add coverage "a CRLF ticket" - cov/prd.md cov/crlf cov/5
case_add coverage "an indented Covers: is never read" - cov/prd.md cov/1 cov/indented
case_add coverage "a PRD with no requirement lines" - cov/old-prd.md cov/1
case_add coverage "no arguments" -
case_add coverage "a PRD and no ticket" - cov/prd.md
case_add coverage "an unreadable ticket" - cov/prd.md cov/absent
case_add coverage "an unreadable PRD" - cov/absent cov/1

# --- the check-table reader's cases ----------------------------------------------
K="$WORK/ct"
mkdir -p "$K"
HEADROW='| Requirement | Test tier | Result | Evidence |'
SEP='| --- | --- | --- | --- |'
PIN='tests/x.test.sh::R1 a-name@3f9c2e1'
APPROVED='tests/x.test.sh::R3 approved-name@abcdef12'
printf 'Build it.\n\nCovers: R1, process/R2, R3\nTest-tier: R1 unit\nTest-tier: process/R2 suite\nAccept-test: R3 tests/x.test.sh::R3 approved-name\nTier: implementer\n' >"$K/ticket"
printf 'Covers: none (prefactor)\n' >"$K/ticket-none"
printf 'Covers: R1 and R2\n' >"$K/ticket-bad-covers"
printf 'Covers: R1\nTest-tier: R1 quantum\n' >"$K/ticket-bad-tier"
printf 'Covers: R1\nAccept-test: R1 not a pin\n' >"$K/ticket-bad-accept"
R1ROW="| R1 | unit | pass | $PIN |"
R2ROW='| process/R2 | suite | pass | https://github.com/o/r/pull/9#issuecomment-1 |'
R3ROW="| R3 | e2e | pass | $APPROVED |"
# body <name> <row…> — a PR body with its table: prose, the marker, the
# header, the separator, the rows, then more prose.
body() {
	_bd_f="$K/$1"
	shift
	{
		printf '## What & why\n\nProse above the table.\n\n<!-- check-table -->\n%s\n%s\n' "$HEADROW" "$SEP"
		for _bd_r in "$@"; do printf '%s\n' "$_bd_r"; done
		printf '\nProse after it.\n'
	} >"$_bd_f"
}
body complete "$R1ROW" "$R2ROW" "$R3ROW"
body reordered "$R3ROW" "|process/R2|suite|pass|https://github.com/o/r/pull/9|" "|  R1  |  unit  |  pass  |  $PIN  |"
sed 's/$/\r/' "$K/complete" >"$K/crlf"
body missing "$R1ROW" "$R3ROW"
body tier-differs "| R1 | suite | pass | $PIN |" "$R2ROW" "$R3ROW"
body failed "| R1 | unit | fail | $PIN |" "$R2ROW" "$R3ROW"
body skipped "$R1ROW" '| process/R2 | suite | skipped | - |' "$R3ROW"
body extra "$R1ROW" "$R2ROW" "$R3ROW" "| R1 | unit | pass | $PIN |" "| R7 | unit | pass | $PIN |"
body not-approved "$R1ROW" "$R2ROW" "| R3 | e2e | pass | $PIN |"
body not-approved-url "$R1ROW" "$R2ROW" '| R3 | e2e | pass | https://github.com/o/r/pull/9 |'
body three-cells "$R1ROW" '| process/R2 | suite | pass |' "$R3ROW"
body bad-sha "| R1 | unit | pass | tests/x.test.sh::R1 a@xyz |" "$R2ROW" "$R3ROW"
body bad-tier "| R1 | quantum | pass | $PIN |" "$R2ROW" "$R3ROW"
body bad-id "| R-one | unit | pass | $PIN |" "$R2ROW" "$R3ROW"
body dash-not-skipped "| R1 | unit | pass | - |" "$R2ROW" "$R3ROW"
i=0
set --
while [ $i -lt 65 ]; do
	set -- "$@" "| R1 | unit | pass | $PIN |"
	i=$((i + 1))
done
body too-many "$@"
set --
printf '## What & why\n\nNo table here.\n\n%s\n%s\n%s\n' "$HEADROW" "$SEP" "$R1ROW" >"$K/no-table"
printf '## What & why\n\n```\n<!-- check-table -->\n%s\n%s\n%s\n```\n' "$HEADROW" "$SEP" "$R1ROW" >"$K/fenced"
printf '## What & why\n\n<!-- explain-diff-appendix -->\n\n<!-- check-table -->\n%s\n%s\n%s\n' "$HEADROW" "$SEP" "$R1ROW" >"$K/below-appendix"
printf '<!-- check-table -->\n%s\n%s\n%s\n\n<!-- check-table -->\n%s\n%s\n%s\n' "$HEADROW" "$SEP" "$R1ROW" "$HEADROW" "$SEP" "$R2ROW" >"$K/two-markers"
printf '<!-- check-table -->\n| Requirement | Tier | Result | Evidence |\n%s\n%s\n' "$SEP" "$R1ROW" >"$K/bad-header"
printf '<!-- check-table -->\n%s\n| Requirement |\n%s\n' "$HEADROW" "$R1ROW" >"$K/bad-separator"
for b in complete reordered crlf missing tier-differs failed skipped extra not-approved not-approved-url \
	three-cells bad-sha bad-tier bad-id dash-not-skipped too-many no-table fenced below-appendix \
	two-markers bad-header bad-separator; do
	case_add check-table "the $b body" - "ct/$b" ct/ticket
done
case_add check-table "a ticket that covers nothing" - ct/complete ct/ticket-none
case_add check-table "a ticket whose Covers: is no list" - ct/complete ct/ticket-bad-covers
case_add check-table "a ticket with a Test-tier: outside the vocabulary" - ct/complete ct/ticket-bad-tier
case_add check-table "a ticket with an Accept-test: that is no pin" - ct/complete ct/ticket-bad-accept
case_add check-table "no arguments" -
case_add check-table "one argument" - ct/complete
case_add check-table "three arguments" - ct/complete ct/ticket ct/ticket
case_add check-table "an unreadable PR body" - ct/absent ct/ticket
case_add check-table "an unreadable ticket body" - ct/complete ct/absent

# replay <tool> <runner-a> <name-a> <runner-b> <name-b> — run every case of the
# tool through both runners and compare; counts in REPLAYED.
replay() {
	_rp_tool=$1
	_rp_a=$2
	_rp_an=$3
	_rp_b=$4
	_rp_bn=$5
	REPLAYED=0
	_rp_n=0
	while IFS= read -r _rp_line; do
		_rp_n=$((_rp_n + 1))
		_rp_t=${_rp_line%%"$TAB"*}
		[ "$_rp_t" = "$_rp_tool" ] || continue
		_rp_rest=${_rp_line#*"$TAB"}
		_rp_label=${_rp_rest%%"$TAB"*}
		_rp_rest=${_rp_rest#*"$TAB"}
		_rp_in=${_rp_rest%%"$TAB"*}
		case $_rp_rest in *"$TAB"*) _rp_args=${_rp_rest#*"$TAB"} ;; *) _rp_args= ;; esac
		[ "$_rp_in" = - ] && _rp_in=/dev/null
		_rp_oldifs=$IFS
		IFS=$TAB
		set -f
		# shellcheck disable=SC2086
		set -- $_rp_args
		set +f
		IFS=$_rp_oldifs
		RUN_IN=$_rp_in "$_rp_a" "$SCRATCH/case$_rp_n.a" "$_rp_tool" "$@"
		RUN_IN=$_rp_in "$_rp_b" "$SCRATCH/case$_rp_n.b" "$_rp_tool" "$@"
		if same_run "$SCRATCH/case$_rp_n.a" "$SCRATCH/case$_rp_n.b"; then
			pass "$_rp_tool: $_rp_label (status $(cat "$SCRATCH/case$_rp_n.a.status"))"
		else
			differ "$_rp_tool: $_rp_label" "$_rp_an" "$SCRATCH/case$_rp_n.a" "$_rp_bn" "$SCRATCH/case$_rp_n.b"
		fi
		REPLAYED=$((REPLAYED + 1))
	done <"$CASES"
}

# hand_cases <runner-a> <name-a> <runner-b> <name-b> — the names CASES cannot
# carry: an empty one, one holding a tab, one holding a newline.
hand_cases() {
	_hc_n=0
	for _hc_name in '' "a${TAB}b" 'a
b'; do
		_hc_n=$((_hc_n + 1))
		RUN_IN=/dev/null "$1" "$SCRATCH/hand$_hc_n.a" failure-signature sign "$_hc_name" fs/mixed.log
		RUN_IN=/dev/null "$3" "$SCRATCH/hand$_hc_n.b" failure-signature sign "$_hc_name" fs/mixed.log
		case $_hc_n in 1) _hc_l='an empty name' ;; 2) _hc_l='a tab in the name' ;; *) _hc_l='a newline in the name' ;; esac
		if same_run "$SCRATCH/hand$_hc_n.a" "$SCRATCH/hand$_hc_n.b"; then
			pass "failure-signature: sign with $_hc_l (status $(cat "$SCRATCH/hand$_hc_n.a.status"))"
		else
			differ "failure-signature: sign with $_hc_l" "$2" "$SCRATCH/hand$_hc_n.a" "$4" "$SCRATCH/hand$_hc_n.b"
		fi
	done
}

# streak_runs <runner> <dir> — three runs of streak against one state file in
# <dir>: a missing state file, a repeat within the run, a signature that
# carries over and one that is forgotten, then an empty run. Each run's
# streams and status, and the state file after it, under <dir>.
STREAK_IN1="$SCRATCH/streak1.in"
STREAK_IN2="$SCRATCH/streak2.in"
printf 'checks\tnot ok 2 - expected 3\nlint\terror: x\nchecks\tnot ok 2 - expected 3\n' >"$STREAK_IN1"
printf 'checks\tnot ok 2 - expected 3\nbuild\tError: y\n' >"$STREAK_IN2"
streak_runs() {
	_sr_r=$1
	_sr_d=$2
	mkdir -p "$_sr_d"
	RUN_IN=$STREAK_IN1 "$_sr_r" "$_sr_d/run1" failure-signature streak "$_sr_d/state"
	cp "$_sr_d/state" "$_sr_d/state1" 2>/dev/null || : >"$_sr_d/state1.absent"
	RUN_IN=$STREAK_IN2 "$_sr_r" "$_sr_d/run2" failure-signature streak "$_sr_d/state"
	cp "$_sr_d/state" "$_sr_d/state2" 2>/dev/null || : >"$_sr_d/state2.absent"
	RUN_IN=/dev/null "$_sr_r" "$_sr_d/run3" failure-signature streak "$_sr_d/state"
	cp "$_sr_d/state" "$_sr_d/state3" 2>/dev/null || : >"$_sr_d/state3.absent"
}
# streak_compare <name-a> <dir-a> <name-b> <dir-b>
streak_compare() {
	for _sc_n in 1 2 3; do
		# A message naming the state file names each side's own path.
		sed "s#$2/#DIR/#g" "$2/run$_sc_n.err" >"$2/run$_sc_n.err.n"
		sed "s#$4/#DIR/#g" "$4/run$_sc_n.err" >"$4/run$_sc_n.err.n"
		if cmp -s "$2/run$_sc_n.out" "$4/run$_sc_n.out" && cmp -s "$2/run$_sc_n.err.n" "$4/run$_sc_n.err.n" &&
			cmp -s "$2/run$_sc_n.status" "$4/run$_sc_n.status"; then
			pass "failure-signature: streak run $_sc_n prints the same (status $(cat "$2/run$_sc_n.status"))"
		else
			differ "failure-signature: streak run $_sc_n" "$1" "$2/run$_sc_n" "$3" "$4/run$_sc_n"
		fi
		if cmp -s "$2/state$_sc_n" "$4/state$_sc_n" 2>/dev/null ||
			{ [ -e "$2/state$_sc_n.absent" ] && [ -e "$4/state$_sc_n.absent" ]; }; then
			pass "failure-signature: the state file after run $_sc_n is the same"
		else
			fail "failure-signature: the state file after run $_sc_n differs between $1 and $3"
		fi
	done
}

# --- R3 ------------------------------------------------------------------------
banner "R3 the-programs-failure-signature-prints-the-sh-tools-lines-and-statuses"
replay failure-signature ref "the sh tool" prog "the program"
hand_cases ref "the sh tool" prog "the program"
[ "$REPLAYED" -ge 16 ] && pass "$REPLAYED cases replayed, and 3 by hand" || fail "only $REPLAYED failure-signature cases replayed"
streak_runs ref "$SCRATCH/streak-ref"
streak_runs prog "$SCRATCH/streak-prog"
streak_compare "the sh tool" "$SCRATCH/streak-ref" "the program" "$SCRATCH/streak-prog"

banner "R3 the-programs-coverage-prints-the-sh-tools-lines-and-statuses"
replay coverage ref "the sh tool" prog "the program"
[ "$REPLAYED" -ge 18 ] && pass "$REPLAYED cases replayed" || fail "only $REPLAYED coverage cases replayed"

banner "R3 the-programs-check-table-prints-the-sh-tools-lines-and-statuses"
replay check-table ref "the sh tool" prog "the program"
[ "$REPLAYED" -ge 30 ] && pass "$REPLAYED cases replayed" || fail "only $REPLAYED check-table cases replayed"

banner "R3 each-tools-forward-gives-what-the-program-gives"
for t in $TOOLS; do
	replay "$t" prog "the program" fwd "the forward"
done
hand_cases prog "the program" fwd "the forward"
streak_runs fwd "$SCRATCH/streak-fwd"
streak_compare "the program" "$SCRATCH/streak-prog" "the forward" "$SCRATCH/streak-fwd"

# --- R2 ------------------------------------------------------------------------
# forward_line <stem> — the one code line of a ported tool (port.md ruling 5),
# spelled as tests/port-inventory.test.sh spells it.
forward_line() {
	_fl_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_fl_sub \"\$@\""
}

# is_forward <tool> — 0 when the tool's file is its shebang, comments, blanks
# and the one forward line.
is_forward() {
	_if_f="$ROOT/scripts/$1.sh"
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	[ "$_if_code" = "$(forward_line "$1")" ]
}

banner "R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone"
for t in $TOOLS; do
	if is_forward "$t"; then
		pass "scripts/$t.sh is the forward: one code line, the guarded exec"
	else
		fail "scripts/$t.sh is not the forward — its sh body is still there"
	fi
done
# With no program, each forward prints its install line and exits 127.
for t in $TOOLS; do
	(cd "$WORK" && env PATH="$NOPROG_PATH" HOME="$HOMEDIR" AGENTIC_SDLC_FEED=off sh "$ROOT/scripts/$t.sh" sign x) \
		</dev/null >"$SCRATCH/absent-$t.out" 2>"$SCRATCH/absent-$t.err"
	st=$?
	want="x $t: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
	if [ "$st" = 127 ] && [ ! -s "$SCRATCH/absent-$t.out" ] && [ "$(cat "$SCRATCH/absent-$t.err")" = "$want" ]; then
		pass "$t.sh with no program: the one install line, exit 127"
	else
		fail "$t.sh with no program: expected exit 127 and the one line '$want' (got exit $st)"
		sed 's/^/        | /' "$SCRATCH/absent-$t.err" | head -3
	fi
done

banner "R2 the-inventory-lists-each-tool-rust-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
for t in $TOOLS; do
	grep -qx "scripts/$t.sh 1 rust" "$INV" && pass "the inventory lists scripts/$t.sh wave 1 rust" ||
		fail "the inventory does not list scripts/$t.sh as '1 rust': $(grep "^scripts/$t.sh " "$INV")"
done
grep -q '^scripts/requirement\.lib\.sh [0-9]* sh$' "$INV" &&
	pass "the requirement library stays sh, for its remaining sh callers" ||
	fail "the requirement library is no longer listed sh — its port is wave 5's, not this one's"
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi

# --- R1 ------------------------------------------------------------------------
banner "R1 each-tools-existing-suite-passes-against-the-forward"
for t in $TOOLS; do
	if ! is_forward "$t"; then
		fail "tests/$t.test.sh: scripts/$t.sh is not yet the forward, so its suite judges the sh body, not the program"
		continue
	fi
	if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/$t.test.sh" >"$SCRATCH/suite-$t.log" 2>&1; then
		pass "tests/$t.test.sh passes, unchanged, against the forward"
	else
		fail "tests/$t.test.sh fails against the forward:"
		grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-$t.log" | head -8 | sed 's/^/        | /'
		tail -3 "$SCRATCH/suite-$t.log" | sed 's/^/        | /'
	fi
done

t_done
