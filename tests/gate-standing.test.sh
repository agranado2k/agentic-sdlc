#!/bin/sh
# tests/gate-standing.test.sh — a gate finds the run of blocks a pass ends
# without reading the whole trace again, and its verdicts stay what they were
# (factory ticket T-259, gates/R7 and R8; the kit's ADR-0069).
#
# The reading mark, `gate-mark` in the trace directory, is derived from the
# events and can be wrong in no way that moves a count:
#
# - missing, cut short, of another format or put back from before, it is read
#   for again: a pass still ends the run and a third attempt still escapes;
# - an event written by a program that knows no mark, its keys in another
#   order, counts like any other;
# - linked worktrees share one trace, its mark and one count per branch, and
#   calls at once lose none of each other's;
# - a trace pruned of a day is judged by what it still holds;
# - where the mark cannot be written nothing else changes, and an unconfigured
#   trace is given none.
#
# THE SEAM: the built program's `gate check` and `gate pass`, called as a gate
# calls them; the exit status and the trace directory afterwards. How many
# event files a judged call opens is the program's unit test's.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/gate-standing.test.sh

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
PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR" "$SCRATCH/home/state"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"

# gate_in <dir> <branch> check|pass — one call of the mode switch on
# fixture-gate from a checkout.
gate_in() {
	_g_dir=$1 _g_branch=$2 _g_verb=$3
	set --
	[ "$_g_verb" = check ] && set -- --reason missing
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u TRACE_CONFIG \
		PATH="$PROGDIR:$PATH" HOME="$SCRATCH/home" XDG_STATE_HOME="$SCRATCH/home/state" \
		AGENTIC_SDLC_FEED=off \
		sh -c 'cd "$1" && shift && exec agentic-sdlc gate "$@"' _ "$_g_dir" "$_g_verb" fixture-gate \
		--subject "branch:$_g_branch" --branch "$_g_branch" --base main "$@"
}
gate() { t_exec gate_in "$FIX" feat/x "$1"; }

events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }
count() { events | grep -c "\"kind\":\"$1\"" || :; }
expect_count() { # <n> <kind> <label>
	_ec=$(count "$2")
	[ "$_ec" = "$1" ] && pass "$3" || fail "$3 — expected $1 $2, found $_ec: $(events)"
}

# fixture [<TRACE_DIR value>] — a repository on feat/x whose base names
# fixture-gate enforce and the trace policy, the default its own trace/.
fixture() {
	t_repo
	FIX=$(cd "$REPO" && pwd -P)
	mkdir -p "$FIX/scripts"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$FIX/scripts/$_fs"
	done
	t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=enforce
"
	t_write "$FIX" scripts/trace.config.sh "TRACE_DIR='${1-trace}'
"
	t_write "$FIX" .gitignore "trace/
"
	t_commit "$FIX" "chore: base" >/dev/null
	git -C "$FIX" checkout -q -b feat/x
	TDIR="$FIX/trace"
	MARK="$TDIR/gate-mark"
}

# a_run_is_counted <label> — from a state where no run stands: block, pass,
# block, block, and the next attempt alone escapes.
a_run_is_counted() {
	_rc_passes=$(count gate.pass) _rc_escapes=$(count gate.escape)
	gate check
	expect_status 1 "$1: the first attempt is blocked"
	gate pass
	expect_count $((_rc_passes + 1)) gate.pass "$1: a pass ends the run with one gate.pass"
	gate check
	gate check
	expect_status 1 "$1: two blocks later the attempt is still blocked"
	gate check
	expect_status 0 "$1: and the third since the pass escapes"
	expect_count $((_rc_escapes + 1)) gate.escape "$1: with one gate.escape"
}

banner "T-259: a mark that is missing, cut short, of another format or from before moves no count"
fixture
gate check
gate pass
[ -f "$MARK" ] && pass "T-259: a judged call leaves the mark in the trace directory" ||
	fail "T-259: no mark at $MARK: $(ls "$TDIR")"
cp "$MARK" "$SCRATCH/mark-before"
gate check
for _mark in missing cut other before; do
	case $_mark in
	missing) rm -f "$MARK" ;;
	cut) head -c 40 "$MARK" >"$SCRATCH/cut" && cp "$SCRATCH/cut" "$MARK" ;;
	other) printf 'gate-mark 9\nanything\n' >"$MARK" ;;
	before) cp "$SCRATCH/mark-before" "$MARK" ;;
	esac
	_passes=$(count gate.pass)
	gate pass
	expect_count $((_passes + 1)) gate.pass "T-259 (mark $_mark): the pass finds the run that stands and ends it"
	a_run_is_counted "T-259 (mark $_mark)"
	gate check
done

banner "T-259: events a program that knows no mark writes are counted, whatever their keys' order"
fixture
gate check
gate pass
gate pass
_day="$TDIR/events/$(date -u +%Y-%m-%d).jsonl"
old_block() {
	printf '{"schema":2,"by":"x","data":{"cause":"missing","branch":"feat/x","gate":"fixture-gate"},"outcome":"blocked","subject":"tree:0","id":"20270101T00000%sZ-1-0000000%s","kind":"gate.block"}\n' "$1" "$1" >>"$_day"
}
old_block 1
gate pass
expect_count 2 gate.pass "T-259: a pass ends the run such a block opened"
old_block 2
old_block 3
gate check
expect_status 0 "T-259: two such blocks, and the third attempt escapes"

banner "T-259: linked worktrees share one trace, its mark and one count per branch"
fixture
git -C "$FIX" worktree add -q "$SCRATCH/linked" -b feat/y
gate check
t_exec gate_in "$SCRATCH/linked" feat/x pass
expect_count 1 gate.pass "T-259: a pass from a linked worktree ends the run the main checkout began"
gate check
t_exec gate_in "$SCRATCH/linked" feat/y pass
expect_count 1 gate.pass "T-259: another branch's pass ends nothing"
t_exec gate_in "$SCRATCH/linked" feat/x check
expect_status 1 "T-259: the second block, from the linked worktree"
gate check
expect_status 0 "T-259: and the third attempt, from the main checkout, escapes"
[ ! -e "$SCRATCH/linked/trace" ] && pass "T-259: no trace or mark in the linked worktree" ||
	fail "T-259: the linked worktree holds a trace of its own"

banner "T-259: calls at once on branches of their own lose none of each other's"
fixture
for _b in 1 2 3 4; do
	(
		for _turn in 1 2 3; do
			gate_in "$FIX" "feat/$_b" check
			gate_in "$FIX" "feat/$_b" pass
		done
	) >/dev/null 2>&1 &
done
wait
expect_count 12 gate.block "T-259: every block is recorded"
expect_count 12 gate.pass "T-259: and every pass ended the run before it"
expect_count 0 gate.escape "T-259: so none escaped"
[ -z "$(ls "$TDIR" | grep '^gate-mark\.')" ] && pass "T-259: no half-written mark is left" ||
	fail "T-259: left behind: $(ls "$TDIR")"

banner "T-259: a trace pruned of a day is judged by what it still holds"
fixture
mkdir -p "$TDIR/events"
_day="$TDIR/events/2026-12-01.jsonl"
old_block 1
gate pass
expect_count 1 gate.pass "T-259: a pass ends the run of an earlier day"
find "$TDIR/events" -name '*.jsonl' ! -name '2026-12-01.jsonl' -exec rm {} +
gate pass
expect_count 1 gate.pass "T-259: that pass pruned, the run stands again and the next pass ends it"
rm "$TDIR"/events/*.jsonl
gate pass
expect_count 0 gate.pass "T-259: with every day pruned no run stands"
a_run_is_counted "T-259 (pruned)"

banner "T-259: where the mark cannot be written nothing else changes"
fixture
gate check
# A directory in its place refuses the rename, by root too.
rm -f "$MARK"
mkdir "$MARK" && : >"$MARK/x"
gate pass
expect_status 0 "T-259: the pass exits 0"
expect_err_lacks gate-mark "T-259: and says nothing of the mark"
a_run_is_counted "T-259 (no mark)"
[ -z "$(ls "$TDIR" | grep '^gate-mark\.')" ] && pass "T-259: and no half-written mark is left" ||
	fail "T-259: left behind: $(ls "$TDIR")"

banner "T-259: an unconfigured trace is given no mark"
fixture ''
gate check
gate pass
expect_status 0 "T-259: the pass exits 0"
[ -z "$(git -C "$FIX" status --porcelain --ignored)" ] && pass "T-259: and nothing is written in the checkout" ||
	fail "T-259: written: $(git -C "$FIX" status --porcelain --ignored)"

t_done "gate-standing"
