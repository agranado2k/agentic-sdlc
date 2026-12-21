#!/bin/sh
# tests/gate-escape.test.sh — an `enforce` gate lets the third consecutive
# attempt on a branch through with a gate escape (PRD-19, factory ticket T-137).
#
# - gates/R7: WHEN an `enforce` gate has blocked twice in a row on the same
#   branch, the gate lets the third attempt through and records one
#   `gate.escape` naming the gate, the branch and both blocks;
# - gates/R8: IF a change passes a gate between two blocks, THEN the count of
#   blocks toward the escape restarts at zero.
#
# ADR-0058 clause 8 is the mechanism: a gate calls the mode switch on a pass as
# well as on a would-block case; the switch records one `gate.pass` only when
# that gate's last event on the branch is a `gate.block`, and the count toward
# an escape is the gate's `gate.block` events on the branch since its last
# `gate.pass` or `gate.escape`. The count is per clone's trace.
#
# THE SEAM: the escape seam — the BUILT program's mode switch, driven through
# a fixture gate script in a fixture repository whose gates policy, committed
# at the base, names the fixture gate (and a second gate) `enforce`; the exit
# status of each attempt and the trace directory afterwards. Nothing reads the
# program's internals.
#
# The pass call is the one spelling this suite assumes beyond T-133's
# `gate check`: `agentic-sdlc gate pass <gate> --subject <type:ref> --branch
# <name> [--base <ref>]`, held in the fixture gate below and nowhere else.
#
# The program is built here, from this tree, by tests/lib.sh's
# t_build_program: no cargo, or a failed build, FAILS every case naming why —
# never a skip.
#
# One banner per acceptance test, each named on T-137's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/gate-escape.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=''
fi

PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR"
ln -s "${BIN:-/nonexistent/agentic-sdlc}" "$PROGDIR/agentic-sdlc"
GATE_PATH="$PROGDIR:$PATH"
HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# The fixture gate: `gate.sh <gate> <branch> block|pass`. On `block` it judges
# the change blocked, for the cause `missing`, and hands the verdict to the
# mode switch; on `pass` it tells the switch the change passed.
GATE="$SCRATCH/gate.sh"
cat >"$GATE" <<'EOF'
#!/bin/sh
gate=$1 branch=$2 verdict=$3
subject="tree:$(git write-tree)"
case $verdict in
block) exec agentic-sdlc gate check "$gate" --subject "$subject" --branch "$branch" --reason missing --base main ;;
pass) exec agentic-sdlc gate pass "$gate" --subject "$subject" --branch "$branch" --base main ;;
esac
exit 99
EOF

hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID \
		PATH="$GATE_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$TPOLICY" "$@"
}

# events — every event line under TDIR, in the order written.
events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }
# of <kind> [<gate>] — the events of a kind, of one gate when named.
of() {
	if [ $# -gt 1 ]; then
		events | grep "\"kind\":\"$1\"" | grep "\"gate\":\"$2\"" || :
	else
		events | grep "\"kind\":\"$1\"" || :
	fi
}
count() { of "$@" | grep -c . || :; }
# ids <kind> [<gate>] — the event ids of a kind, one per line, in order.
ids() { of "$@" | sed -n 's/^{.*"id":"\([^"]*\)".*/\1/p'; }

# fixture <name> — a repository on main whose base commit holds a gates policy
# naming fixture-gate and other-gate `enforce`, a branch feat/x checked out
# from it, and a fresh trace.
fixture() {
	t_repo
	FIX=$REPO
	mkdir -p "$FIX/scripts"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$FIX/scripts/$_fs"
	done
	t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=enforce
GATE_OTHER_GATE=enforce
"
	t_commit "$FIX" "chore: base" >/dev/null
	git -C "$FIX" checkout -q -b feat/x
	TDIR="$SCRATCH/trace-$1"
	TPOLICY="$SCRATCH/tpolicy-$1.sh"
	rm -rf "$TDIR"
	printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
}

# attempt <gate> <branch> block|pass — one attempt, its status kept by t_exec.
attempt() {
	t_exec hermetic sh -c 'cd "$1" && shift && exec sh "$@"' _ "$FIX" "$GATE" "$@"
}

expect_count() { # <n> <label> <kind> [<gate>]
	_ec_want=$1 _ec_label=$2
	shift 2
	_ec_n=$(count "$@")
	[ "$_ec_n" = "$_ec_want" ] && pass "$_ec_label" ||
		fail "$_ec_label — expected $_ec_want $1, found $_ec_n: $(events)"
}

# expect_escape_names <escape line> <block id> <block id> <label> — the escape
# names fixture-gate, feat/x and exactly those two blocks, in either order.
expect_escape_names() {
	_en_line=$1 _en_a=$2 _en_b=$3 _en_label=$4
	for _en_want in '"outcome":"escaped"' '"gate":"fixture-gate"' '"branch":"feat/x"'; do
		_t_has "$_en_line" "$_en_want" && pass "$_en_label: the gate.escape carries $_en_want" ||
			fail "$_en_label: the gate.escape lacks $_en_want: $_en_line"
	done
	_en_blocks=$(printf '%s\n' "$_en_line" | sed -n 's/.*"blocks":"\([^"]*\)".*/\1/p')
	if [ -n "$_en_a" ] && [ -n "$_en_b" ] &&
		{ [ "$_en_blocks" = "$_en_a,$_en_b" ] || [ "$_en_blocks" = "$_en_b,$_en_a" ]; }; then
		pass "$_en_label: the gate.escape names both blocks"
	else
		fail "$_en_label: the gate.escape's blocks are '$_en_blocks', not the two blocks '$_en_a' and '$_en_b'"
	fi
}

# --- R7 ----------------------------------------------------------------------------
banner "R7 two-blocks-then-a-third-attempt-exits-0-with-exactly-one-gate-escape-naming-both-blocks"
fixture r7-third
attempt fixture-gate feat/x block
expect_status 1 "R7: the first attempt is blocked"
attempt fixture-gate feat/x block
expect_status 1 "R7: the second attempt is blocked"
expect_count 0 "R7: two blocks alone record no escape" gate.escape
attempt fixture-gate feat/x block
expect_status 0 "R7: the third consecutive attempt is let through, exit 0"
expect_count 1 "R7: exactly one gate.escape" gate.escape
expect_count 2 "R7: the escaped attempt records no third gate.block" gate.block
b1=$(ids gate.block | sed -n 1p)
b2=$(ids gate.block | sed -n 2p)
expect_escape_names "$(of gate.escape)" "$b1" "$b2" "R7"

banner "R7 blocks-on-another-branch-or-of-another-gate-do-not-count"
fixture r7-branch
attempt fixture-gate feat/y block
attempt fixture-gate feat/y block
attempt fixture-gate feat/x block
expect_status 1 "R7: two blocks on feat/y, then the first attempt on feat/x is blocked"
expect_count 0 "R7: and no gate.escape is recorded" gate.escape
attempt fixture-gate feat/x block
expect_status 1 "R7: the second attempt on feat/x is still blocked"
expect_count 0 "R7: and still no gate.escape" gate.escape

fixture r7-gate
attempt other-gate feat/x block
attempt other-gate feat/x block
attempt fixture-gate feat/x block
expect_status 1 "R7: two blocks of other-gate, then fixture-gate's first attempt is blocked"
expect_count 0 "R7: and no gate.escape is recorded" gate.escape
attempt fixture-gate feat/x block
expect_status 1 "R7: fixture-gate's second attempt is still blocked"
expect_count 0 "R7: and still no gate.escape" gate.escape

fixture r7-interleaved
attempt fixture-gate feat/x block
attempt other-gate feat/x block
attempt fixture-gate feat/x block
attempt other-gate feat/x block
attempt fixture-gate feat/x block
expect_status 0 "R7: other-gate's blocks between fixture-gate's do not break its run: its third attempt escapes"
expect_count 1 "R7: one gate.escape for fixture-gate" gate.escape fixture-gate
expect_count 0 "R7: none for other-gate, blocked twice" gate.escape other-gate

banner "R7 after-an-escape-the-count-starts-again"
fixture r7-again
attempt fixture-gate feat/x block
attempt fixture-gate feat/x block
attempt fixture-gate feat/x block
expect_status 0 "R7: block, block, then the third attempt escapes"
attempt fixture-gate feat/x block
expect_status 1 "R7: the first attempt after the escape is blocked"
attempt fixture-gate feat/x block
expect_status 1 "R7: the second attempt after the escape is blocked"
expect_count 1 "R7: still one gate.escape" gate.escape
attempt fixture-gate feat/x block
expect_status 0 "R7: the third attempt after the escape escapes again"
expect_count 2 "R7: two gate.escape in all" gate.escape
b3=$(ids gate.block fixture-gate | sed -n 3p)
b4=$(ids gate.block fixture-gate | sed -n 4p)
expect_escape_names "$(of gate.escape | sed -n 2p)" "$b3" "$b4" "R7: the second escape"

# --- R8 ----------------------------------------------------------------------------
banner "R8 block-pass-block-block-the-fourth-attempt-is-refused-not-escaped"
fixture r8-restart
attempt fixture-gate feat/x block
expect_status 1 "R8: the first attempt is blocked"
attempt fixture-gate feat/x pass
expect_status 0 "R8: the fixed change passes on its merits"
expect_count 1 "R8: the pass that ends a run of blocks records one gate.pass" gate.pass
attempt fixture-gate feat/x block
expect_status 1 "R8: the next attempt is blocked"
attempt fixture-gate feat/x block
expect_status 1 "R8: block, pass, block, block: the fourth attempt is refused, not escaped"
expect_count 0 "R8: and no gate.escape is recorded" gate.escape
expect_count 3 "R8: three gate.block in all" gate.block
attempt fixture-gate feat/x block
expect_status 0 "R8: the next attempt, the third since the pass, escapes"
b2=$(ids gate.block | sed -n 2p)
b3=$(ids gate.block | sed -n 3p)
expect_escape_names "$(of gate.escape)" "$b2" "$b3" "R8: the escape after the pass"

banner "R8 a-pass-that-ends-no-run-of-blocks-records-nothing"
fixture r8-quiet
attempt fixture-gate feat/x pass
expect_status 0 "R8: a pass with no block before it exits 0"
[ -z "$(events)" ] && pass "R8: and records nothing" || fail "R8: a pass ending no run recorded: $(events)"
attempt fixture-gate feat/x block
attempt fixture-gate feat/x pass
attempt fixture-gate feat/x pass
expect_count 1 "R8: a second pass in a row records no second gate.pass" gate.pass

t_done "gate-escape"
