#!/bin/sh
# tests/gate-escape-edges.test.sh — the gate escape's edges beyond the
# approved acceptance suite, tests/gate-escape.test.sh (factory ticket T-137,
# gates/R7, R8; the kit's ADR-0058 clause 8):
#
# - an escape whose `gate.escape` cannot be written is no escape: the attempt
#   is blocked, exit 1, so an unrecorded escape never leaves the run standing
#   for every later attempt to escape unrecorded too (gates/R7);
# - `gate pass` on a gate the base names `off` records nothing, even while a
#   run of blocks from an earlier `enforce` stands (gates/R8, gates/R4);
# - with the trace unconfigured there is no run, so an enforced gate blocks
#   every attempt and never escapes (gates/R7).
#
# THE SEAM: the built program's mode switch, called as a gate calls it, in a
# fixture repository whose gates policy is committed at the base; the exit
# status of each attempt and the trace directory afterwards.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/gate-escape-edges.test.sh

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
	BIN=''
fi
PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR" "$SCRATCH/home/state"
ln -s "${BIN:-/nonexistent/agentic-sdlc}" "$PROGDIR/agentic-sdlc"

# gate <check|pass> — one call of the mode switch on fixture-gate, feat/x.
gate() {
	_g_verb=$1
	set --
	[ "$_g_verb" = check ] && set -- --reason missing
	t_exec env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID \
		PATH="$PROGDIR:$PATH" HOME="$SCRATCH/home" XDG_STATE_HOME="$SCRATCH/home/state" \
		AGENTIC_SDLC_FEED=off TRACE_CONFIG="$TPOLICY" \
		sh -c 'cd "$1" && shift && exec agentic-sdlc gate "$@"' _ "$FIX" "$_g_verb" fixture-gate \
		--subject "tree:$(git -C "$FIX" write-tree)" --branch feat/x --base main "$@"
}

kinds() { cat "$TDIR"/events/*.jsonl 2>/dev/null | sed -n 's/.*"kind":"\([^"]*\)".*/\1/p' | tr '\n' ' '; }

# fixture <name> <trace policy line> — main's base commit names fixture-gate
# enforce; feat/x checked out from it; a fresh trace.
fixture() {
	t_repo
	FIX=$REPO
	mkdir -p "$FIX/scripts"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$FIX/scripts/$_fs"
	done
	t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=enforce
"
	t_commit "$FIX" "chore: base" >/dev/null
	git -C "$FIX" checkout -q -b feat/x
	TDIR="$SCRATCH/trace-$1"
	TPOLICY="$SCRATCH/tpolicy-$1.sh"
	printf '%s\n' "$2" >"$TPOLICY"
}

banner "gates/R7: an escape whose record cannot be written is blocked, not let through"
fixture unwritable "TRACE_DIR='$SCRATCH/trace-unwritable'"
# Root ignores permission bits, so the unwritable trace cannot be made as root.
if [ "$(id -u)" -ne 0 ]; then
	gate check
	gate check
	chmod a-w "$TDIR/events" "$TDIR"/events/*.jsonl
	gate check
	expect_status 1 "gates/R7: with the trace unwritable, the third attempt is blocked"
	expect_err_has "blocked missing on feat/x" "gates/R7: and says it blocked"
	gate check
	expect_status 1 "gates/R7: and so is every later attempt"
	chmod u+w "$TDIR/events" "$TDIR"/events/*.jsonl
	[ "$(kinds)" = "gate.block gate.block " ] && pass "gates/R7: the trace holds the two blocks and no escape" ||
		fail "gates/R7: the trace holds: $(kinds)"
	gate check
	expect_status 0 "gates/R7: once the trace is writable again, the next attempt escapes"
else
	echo "  skip  running as root — permission bits cannot make the trace unwritable, so the leg cannot be driven"
fi

banner "gates/R8: gate pass on a gate the base names off records nothing"
fixture off "TRACE_DIR='$SCRATCH/trace-off'"
gate check
expect_status 1 "gates/R8: the gate blocks in enforce"
git -C "$FIX" checkout -q main
t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=off
"
t_commit "$FIX" "chore: the gate off" >/dev/null
git -C "$FIX" checkout -q feat/x
gate pass
expect_status 0 "gates/R8: the pass exits 0"
[ "$(kinds)" = "gate.block " ] && pass "gates/R8: and records no gate.pass in off" ||
	fail "gates/R8: a pass in off recorded: $(kinds)"

banner "gates/R7: with the trace unconfigured an enforced gate never escapes"
fixture unconfigured ""
for _n in 1 2 3; do
	gate check
	expect_status 1 "gates/R7: attempt $_n is blocked"
done

t_done "gate-escape-edges"
