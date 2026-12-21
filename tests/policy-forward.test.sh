#!/bin/sh
# tests/policy-forward.test.sh — the policy-file parser and the forward
# (PRD-18, T-114; port/R3, port/R4, port/R5, port/R6).
#
# WHAT IT HOLDS. Two things every later port ticket stands on:
#
# - THE POLICY-FILE PARSER. `agentic-sdlc policy-values <file|->` reads a
#   policy file's comments, blanks and assignments, never running it, and
#   prints each name the file assigns, in the order first assigned, as
#   `NAME=value` and one NUL byte (operator, 2026-12-15, Q1). Its values are
#   the ones sourcing the file in sh gives (port/R5): single quotes, double
#   quotes and backslashes by the shell's rules, values spanning lines, and
#   the one expansion the rulings keep — `$NAME` and `${NAME}` of a name the
#   same file assigned earlier (Q2). Any other line — a function, a command,
#   an `if`, a command substitution, any other expansion outside single
#   quotes — fails closed with ONE stderr line,
#     x <file>:<line>: not a comment, a blank or an assignment — a policy file is read, never run
#   nothing on stdout, and exit 78, EX_CONFIG (Q3; port/R6). The file named
#   `-` is standard input.
#
# - THE FORWARD. A ported tool's file is its shebang, comments and the one
#   guarded exec line of docs/specs/port.md's ruling 5. Through it the
#   program gets the arguments and standard input unchanged, and the caller
#   gets the program's streams and exit status unchanged (port/R3). With no
#   program on PATH it prints the one install line on stderr and exits 127,
#   writing nothing (port/R4). The trace writer's forward, from the program's
#   first release, says that same line (Q4).
#
# The fixture forward here is `policy-values.sh`, the forward a tool of that
# name would carry: it reaches the real program, so what passes through it is
# what the program does, compared byte for byte — NUL bytes included — with
# the program run directly.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off and a scratch HOME. The
# program is built here, from this tree, by tests/lib.sh's t_build_program:
# no cargo, or a failed build, FAILS every case naming why — never a skip.
#
# One banner per acceptance test, each named on T-114's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/policy-forward.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

TRACE="$ROOT/scripts/trace.sh"
BASE_PATH=$PATH
REFUSAL='not a comment, a blank or an assignment — a policy file is read, never run'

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

# The program, first on PATH under its own name, as an install puts it.
PROGDIR="$SCRATCH/progbin"
mkdir -p "$PROGDIR"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
WITHPROG_PATH="$PROGDIR:$NOPROG_PATH"

HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# hermetic <path> <cmd…> — the command with this suite's environment.
hermetic() {
	_he_path=$1
	shift
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u AGENTIC_SDLC_SCRIPT \
		PATH="$_he_path" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off "$@"
}

# run_to <prefix> <cmd…> — run it with stdin from RUN_IN (or /dev/null), its
# streams kept byte for byte in <prefix>.out and <prefix>.err and its status
# in <prefix>.status. Always returns 0.
run_to() {
	_rt_p=$1
	shift
	"$@" <"${RUN_IN:-/dev/null}" >"$_rt_p.out" 2>"$_rt_p.err"
	echo $? >"$_rt_p.status"
	return 0
}

# values <prefix> <policy file> — the program's reading of the file, run
# directly, into <prefix>.out/.err/.status.
values() { run_to "$1" hermetic "$WITHPROG_PATH" "$BIN" policy-values "$2"; }

# sourced <policy file> <out> — what sh gives: the file sourced in a clean sh,
# then each name it assigns, in the order first assigned, as `NAME=value` and
# one NUL byte. The names are the lines that open with an assignment, which a
# value spanning lines in any policy file the kit ships never does.
sourced() {
	_so_names=$(sed -n 's/^[[:space:]]*\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' "$1" | awk '!seen[$0]++')
	env -i PATH="$NOPROG_PATH" sh -c '
		. "$1" || exit 9
		shift
		for n in "$@"; do
			eval "v=\${$n}"
			printf "%s=%s" "$n" "$v"
			printf "\000"
		done' sh "$1" $_so_names >"$2"
}

# same_bytes <a> <b> — 0 when the two files hold the same bytes.
same_bytes() { cmp -s "$1" "$2"; }

# show <file> — a file's bytes, NULs as `\0`, for a failure message.
show() { tr '\000' '~' <"$1" | sed 's/^/        > /' | head -20; }

# stat_of <prefix> — a run's exit status.
stat_of() { cat "$1.status"; }

# forward_line <stem> — the one code line of a ported tool (port.md ruling 5),
# spelled as tests/port-inventory.test.sh spells it.
forward_line() {
	_fl_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_fl_sub \"\$@\""
}

# The fixture forward: a tool named policy-values.sh, ported.
FWD="$SCRATCH/fwd/scripts/policy-values.sh"
mkdir -p "$(dirname "$FWD")"
{
	printf '#!/bin/sh\n'
	printf '# policy-values.sh — a fixture forward (T-114).\n\n'
	forward_line policy-values
} >"$FWD"

# refused <prefix> <file> <line> <label> — the run failed closed on that line:
# exit 78, nothing on stdout, exactly the one refusal line on stderr.
refused() {
	_rf_want="x $2:$3: $REFUSAL"
	if [ "$(stat_of "$1")" = 78 ]; then pass "$4: exit 78"; else
		fail "$4: expected exit 78, got $(stat_of "$1")"
		show "$1.out"
		sed 's/^/        | /' "$1.err"
	fi
	[ -s "$1.out" ] && fail "$4: something was printed on stdout" || pass "$4: nothing on stdout"
	if [ "$(cat "$1.err")" = "$_rf_want" ] && [ "$(grep -c '' "$1.err")" = 1 ]; then
		pass "$4: the one line names the file and line $3"
	else
		fail "$4: expected the one stderr line '$_rf_want'"
		sed 's/^/        | /' "$1.err"
	fi
}

# The policy files: every one git lists, the kit's own twins and the
# examples an adapter ships beside them.
POLICIES=$(git -C "$ROOT" ls-files | grep -E '\.config\.sh(\.example)?$' | grep -v '^worktree/')

# --- R5 ------------------------------------------------------------------------
banner "R5 every-policy-file-the-kit-ships-reads-to-the-values-sh-sourcing-gives"
n=0
for p in $POLICIES; do
	n=$((n + 1))
	key=$(printf '%s' "$p" | tr '/.' '__')
	values "$SCRATCH/prog-$key" "$ROOT/$p"
	sourced "$ROOT/$p" "$SCRATCH/sh-$key"
	if [ "$(stat_of "$SCRATCH/prog-$key")" != 0 ]; then
		fail "$p: the program refused it (exit $(stat_of "$SCRATCH/prog-$key")): $(cat "$SCRATCH/prog-$key.err")"
	elif [ ! -s "$SCRATCH/sh-$key" ]; then
		# A policy file that ships with no assignment yet (the gates policy before
		# its first gate) compares as empty: the program must print nothing too.
		if [ -s "$SCRATCH/prog-$key.out" ]; then
			fail "$p: sh sourcing it assigned nothing, but the program printed values"
		else
			pass "$p: assigns nothing yet, and the program prints nothing"
		fi
	elif same_bytes "$SCRATCH/prog-$key.out" "$SCRATCH/sh-$key"; then
		pass "$p: the program's values are sh's, byte for byte"
	else
		fail "$p: the program's values differ from sh's"
		echo "        program:"
		show "$SCRATCH/prog-$key.out"
		echo "        sh:"
		show "$SCRATCH/sh-$key"
	fi
done
[ "$n" -ge 15 ] && pass "$n policy files compared" ||
	fail "only $n policy files found to compare — expected the 13 config files and the 2 examples"
for want in scripts/lens-slice.config.sh scripts/vocab.config.sh scripts/trace.kit.config.sh \
	scripts/agents.kit.config.sh adapters/node-ts/guards.config.sh.example; do
	printf '%s\n' "$POLICIES" | grep -qx "$want" && pass "$want is among them" ||
		fail "$want is not among the files compared"
done

banner "R5 the-shells-quoting-rules-give-the-values-sh-gives"
QF="$SCRATCH/quoting.config.sh"
cat >"$QF" <<'EOF'
# a fixture policy file: every form of value the parser reads

BARE=word
EMPTY=
EMPTY_SQ=''
EMPTY_DQ=""
SQ='single $NOT ${NOT} `not` "kept" \n # not a comment'
DQ="double \"quoted\" \\ back \$ dollar \` tick 'single' kept"
DQ_PLAIN="a \q b"
MULTI_SQ='line one
  line two	tab
line three'
MULTI_DQ="first
second"
CONCAT=a'b c'"d e"f
ESCAPED=a\ b\'c\"d
HASH_IN_WORD=a#b
TRAIL=value # a trailing comment
  INDENTED=yes
	TABBED=yes
TWICE=first
TWICE=second
SAME_FILE="[$BARE] [${BARE}]"
SAME_BARE=$BARE-${SQ}
SQ_DOLLAR='$BARE'
CONT="one \
two"
ONE=1 TWO=2
EOF
values "$SCRATCH/q-prog" "$QF"
sourced "$QF" "$SCRATCH/q-sh"
if [ "$(stat_of "$SCRATCH/q-prog")" != 0 ]; then
	fail "the quoting fixture was refused (exit $(stat_of "$SCRATCH/q-prog")): $(cat "$SCRATCH/q-prog.err")"
else
	pass "the quoting fixture is read (exit 0)"
fi
# sourced() names only the first assignment of a line; ONE=1 TWO=2 adds TWO.
sh -c '. "$1"; printf "TWO=%s" "$TWO"; printf "\000"' sh "$QF" >>"$SCRATCH/q-sh"
if same_bytes "$SCRATCH/q-prog.out" "$SCRATCH/q-sh"; then
	pass "every value is sh's, byte for byte, in first-assignment order"
else
	fail "the program's values differ from sh's"
	echo "        program:"
	show "$SCRATCH/q-prog.out"
	echo "        sh:"
	show "$SCRATCH/q-sh"
fi
tr '\000' '\n' <"$SCRATCH/q-prog.out" >"$SCRATCH/q-lines"
grep -qx 'TWICE=second' "$SCRATCH/q-lines" && pass "a name assigned twice holds its last value" ||
	fail "TWICE does not read 'second'"
[ "$(grep -c '^TWICE=' "$SCRATCH/q-lines")" = 1 ] && pass "a name assigned twice is printed once" ||
	fail "TWICE is printed more than once"
grep -qx 'SAME_FILE=\[word\] \[word\]' "$SCRATCH/q-lines" && pass "\$NAME and \${NAME} of an earlier assignment expand" ||
	fail "SAME_FILE did not expand the file's own BARE"

banner "R5 standard-input-is-the-file-named-dash"
RUN_IN=$QF run_to "$SCRATCH/stdin" hermetic "$WITHPROG_PATH" "$BIN" policy-values -
if same_bytes "$SCRATCH/stdin.out" "$SCRATCH/q-prog.out" && [ "$(stat_of "$SCRATCH/stdin")" = 0 ]; then
	pass "the file on standard input reads to the same values as the file named"
else
	fail "reading '-' gave other bytes or a non-zero status ($(stat_of "$SCRATCH/stdin"))"
	show "$SCRATCH/stdin.out"
fi

banner "R5 a-name-the-environment-holds-and-the-file-does-not-assign-is-not-read"
EF="$SCRATCH/env.config.sh"
printf "KEPT='from the file'\n" >"$EF"
run_to "$SCRATCH/env" hermetic "$WITHPROG_PATH" env KEPT=from-env OTHER=from-env "$BIN" policy-values "$EF"
printf "KEPT=from the file\000" >"$SCRATCH/env.want"
if same_bytes "$SCRATCH/env.out" "$SCRATCH/env.want"; then
	pass "the file's own value wins, and a name only the environment holds is not printed"
else
	fail "the environment leaked into the reading"
	show "$SCRATCH/env.out"
fi

# --- R6 ------------------------------------------------------------------------
banner "R6 a-policy-file-holding-a-command-fails-closed-naming-that-line"
CF="$SCRATCH/command.config.sh"
RAN="$SCRATCH/the-command-ran"
{
	printf '# a policy file with a command in it\n'
	printf "GOOD='yes'\n"
	printf '\n'
	printf 'touch %s\n' "$RAN"
	printf "LATER='no'\n"
} >"$CF"
values "$SCRATCH/cmd" "$CF"
refused "$SCRATCH/cmd" "$CF" 4 "a command on line 4"
[ -e "$RAN" ] && fail "the command was RUN — the file was executed, not read" ||
	pass "the command was not run"

banner "R6 every-other-kind-of-line-fails-closed-naming-its-line"
# bad_case <name> <line number> <text…> — a file of `A='a'` then the text, the
# bad line at the number given; each is refused naming it.
bad_case() {
	_bc_name=$1
	_bc_line=$2
	shift 2
	_bc_f="$SCRATCH/bad-$_bc_name.config.sh"
	{
		printf "A='a'\n"
		printf '%s\n' "$@"
	} >"$_bc_f"
	values "$SCRATCH/bad-$_bc_name" "$_bc_f"
	refused "$SCRATCH/bad-$_bc_name" "$_bc_f" "$_bc_line" "$_bc_name"
}
bad_case function 2 'f() { :; }'
bad_case if 3 '# an if' 'if true; then X=1; fi'
bad_case command-substitution 2 'X=$(id)'
bad_case backtick 2 'X=`id`'
bad_case dq-command-substitution 2 'X="a $(id) b"'
bad_case arithmetic 2 'X=$((1 + 1))'
bad_case environment-name 2 'X="$HOME"'
bad_case unassigned-name 2 'X=${NEVER_ASSIGNED}'
bad_case default-expansion 2 'X=${A:-b}'
bad_case positional 2 'X=$1'
bad_case tilde 2 'X=~/policy'
bad_case export 2 'export X=1'
bad_case readonly 2 'readonly X=1'
bad_case dot 2 '. ./other.config.sh'
bad_case list 2 "X='a'; id"
bad_case pipeline 2 "X='a' | id"
bad_case redirect 2 "X='a' >out"
bad_case prefix-command 2 "X='a' id"
bad_case unterminated-single-quote 3 '' "X='never closed" 'Y=1'
bad_case unterminated-double-quote 2 'X="never closed' 'Y=1'
bad_case bad-name 2 '1X=1'

banner "R6 a-refused-file-on-standard-input-is-named-dash"
printf "A='a'\nid\n" >"$SCRATCH/stdin-bad"
RUN_IN="$SCRATCH/stdin-bad" run_to "$SCRATCH/stdin-bad" hermetic "$WITHPROG_PATH" "$BIN" policy-values -
refused "$SCRATCH/stdin-bad" - 2 "standard input"

# --- R3 ------------------------------------------------------------------------
banner "R3 a-forward-passes-arguments-through-unchanged"
ODD="$SCRATCH/odd dir/a b *?[x] \$HOME \"q\".config.sh"
mkdir -p "$SCRATCH/odd dir"
cp "$QF" "$ODD"
run_to "$SCRATCH/fa-direct" hermetic "$WITHPROG_PATH" "$BIN" policy-values "$ODD"
run_to "$SCRATCH/fa-fwd" hermetic "$WITHPROG_PATH" sh "$FWD" "$ODD"
if [ "$(stat_of "$SCRATCH/fa-fwd")" = 0 ] && same_bytes "$SCRATCH/fa-fwd.out" "$SCRATCH/fa-direct.out" &&
	same_bytes "$SCRATCH/fa-fwd.out" "$SCRATCH/q-prog.out"; then
	pass "a file name with spaces, globs, quotes and a dollar reaches the program as one argument"
else
	fail "the forward did not hand the name over unchanged (exit $(stat_of "$SCRATCH/fa-fwd"))"
	sed 's/^/        | /' "$SCRATCH/fa-fwd.err"
fi
run_to "$SCRATCH/fu-direct" hermetic "$WITHPROG_PATH" "$BIN" policy-values "$QF" '' extra
run_to "$SCRATCH/fu-fwd" hermetic "$WITHPROG_PATH" sh "$FWD" "$QF" '' extra
if [ "$(stat_of "$SCRATCH/fu-direct")" != 0 ] && [ "$(stat_of "$SCRATCH/fu-fwd")" = "$(stat_of "$SCRATCH/fu-direct")" ] &&
	same_bytes "$SCRATCH/fu-fwd.err" "$SCRATCH/fu-direct.err" && same_bytes "$SCRATCH/fu-fwd.out" "$SCRATCH/fu-direct.out"; then
	pass "an empty argument and a surplus one reach the program as they are, its refusal unchanged"
else
	fail "a surplus argument's refusal differs through the forward (direct $(stat_of "$SCRATCH/fu-direct"), forward $(stat_of "$SCRATCH/fu-fwd"))"
fi

banner "R3 a-forward-passes-standard-input-through-unchanged"
RUN_IN=$QF run_to "$SCRATCH/fs-fwd" hermetic "$WITHPROG_PATH" sh "$FWD" -
if [ "$(stat_of "$SCRATCH/fs-fwd")" = 0 ] && same_bytes "$SCRATCH/fs-fwd.out" "$SCRATCH/q-prog.out"; then
	pass "the program reads the forward's standard input"
else
	fail "standard input did not reach the program through the forward (exit $(stat_of "$SCRATCH/fs-fwd"))"
	show "$SCRATCH/fs-fwd.out"
fi

banner "R3 a-forward-prints-the-programs-streams-and-exits-with-its-status"
run_to "$SCRATCH/fx-direct" hermetic "$WITHPROG_PATH" "$BIN" policy-values "$CF"
run_to "$SCRATCH/fx-fwd" hermetic "$WITHPROG_PATH" sh "$FWD" "$CF"
[ "$(stat_of "$SCRATCH/fx-fwd")" = 78 ] && pass "the program's exit 78 is the forward's" ||
	fail "the forward exited $(stat_of "$SCRATCH/fx-fwd"), not the program's 78"
same_bytes "$SCRATCH/fx-fwd.err" "$SCRATCH/fx-direct.err" && pass "stderr is the program's, byte for byte" ||
	fail "stderr differs through the forward"
same_bytes "$SCRATCH/fx-fwd.out" "$SCRATCH/fx-direct.out" && pass "stdout is the program's, byte for byte" ||
	fail "stdout differs through the forward"
[ "$(tr -cd '\000' <"$SCRATCH/fa-fwd.out" | wc -c)" -gt 0 ] && pass "NUL bytes pass through the forward" ||
	fail "no NUL byte reached the caller through the forward"
[ "$(stat_of "$SCRATCH/fa-direct")" = 0 ] && [ "$(stat_of "$SCRATCH/fa-fwd")" = 0 ] &&
	pass "a zero status passes through as zero" || fail "a zero status did not pass through"

# --- R4 ------------------------------------------------------------------------
banner "R4 a-forward-with-no-program-prints-the-install-line-and-exits-127"
[ -z "$(PATH=$NOPROG_PATH command -v agentic-sdlc 2>/dev/null)" ] &&
	pass "PATH finds no agentic-sdlc for this case" ||
	fail "PATH still finds an agentic-sdlc with every directory holding one taken out"
CWD="$SCRATCH/absent-cwd"
mkdir -p "$CWD"
RUN_IN=$QF run_to "$SCRATCH/absent" hermetic "$NOPROG_PATH" sh -c 'cd "$1" && exec sh "$2" "$3"' sh "$CWD" "$FWD" "$QF"
[ "$(stat_of "$SCRATCH/absent")" = 127 ] && pass "it exits 127" ||
	fail "it exited $(stat_of "$SCRATCH/absent"), not 127"
[ -s "$SCRATCH/absent.out" ] && fail "it printed on stdout" || pass "nothing on stdout"
want="x policy-values: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
if [ "$(cat "$SCRATCH/absent.err")" = "$want" ] && [ "$(grep -c '' "$SCRATCH/absent.err")" = 1 ]; then
	pass "one stderr line names the install command"
else
	fail "expected the one stderr line '$want'"
	sed 's/^/        | /' "$SCRATCH/absent.err"
fi
[ -z "$(ls -A "$CWD")" ] && pass "it writes nothing" || fail "it wrote: $(ls -A "$CWD")"

banner "R4 the-trace-writers-forward-says-the-same-install-line"
TDIR="$SCRATCH/trace-absent"
TPOL="$SCRATCH/trace-absent.config.sh"
printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOL"
run_to "$SCRATCH/trace-absent" hermetic "$NOPROG_PATH" env TRACE_CONFIG="$TPOL" \
	sh "$TRACE" emit kind=review.verdict subject=pr:#120 outcome=pass data.axis=1
[ "$(stat_of "$SCRATCH/trace-absent")" = 127 ] && pass "trace.sh emit exits 127" ||
	fail "trace.sh emit exited $(stat_of "$SCRATCH/trace-absent"), not 127"
want="x trace: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
if [ "$(cat "$SCRATCH/trace-absent.err")" = "$want" ] && [ ! -s "$SCRATCH/trace-absent.out" ]; then
	pass "its one line is the forward's, for the stem trace"
else
	fail "expected only the stderr line '$want'"
	sed 's/^/        | /' "$SCRATCH/trace-absent.err"
fi
[ -z "$(cat "$TDIR"/events/*.jsonl 2>/dev/null)" ] && pass "no event is written" ||
	fail "an event was written with no program"

t_done
