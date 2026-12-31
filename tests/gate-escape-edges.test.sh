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
#   every attempt and never escapes (gates/R7);
# - with an event file that cannot be read there is no run either: a block
#   stays a block (gates/R7);
# - the run of blocks is read from the trace directory the BASE's trace
#   policy names, through the policy reader, never the branch's (factory
#   ticket T-228): a branch that points its trace policy at a trace holding
#   forged blocks is still blocked on its first and second attempts, and a
#   base whose trace policy cannot be read gives no run, so nothing escapes.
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

# gate <check|pass> — one call of the mode switch on fixture-gate, feat/x,
# with TRACE_CONFIG=$TPOLICY (none when TPOLICY is empty: the checkout's own
# scripts/trace.config.sh, as the trace script finds it) and no TRACE_DIR but
# GT_TRACE_DIR's when that is set.
gate() {
	_g_verb=$1
	set --
	[ "$_g_verb" = check ] && set -- --reason missing
	t_exec env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u TRACE_CONFIG \
		PATH="$PROGDIR:$PATH" HOME="$SCRATCH/home" XDG_STATE_HOME="$SCRATCH/home/state" \
		AGENTIC_SDLC_FEED=off GT_CFG="${TPOLICY:-}" GT_DIR="${GT_TRACE_DIR:-}" \
		sh -c 'cd "$1" && shift && { [ -z "$GT_CFG" ] || export TRACE_CONFIG="$GT_CFG"; } &&
			{ [ -z "$GT_DIR" ] || export TRACE_DIR="$GT_DIR"; } && exec agentic-sdlc gate "$@"' \
		_ "$FIX" "$_g_verb" fixture-gate \
		--subject "tree:$(git -C "$FIX" write-tree)" --branch feat/x --base main "$@"
}

kinds() { cat "$TDIR"/events/*.jsonl 2>/dev/null | sed -n 's/.*"kind":"\([^"]*\)".*/\1/p' | tr '\n' ' '; }

# base_repo [<path> <line>] — main's base commit names fixture-gate enforce
# (and holds <line> at <path> when given); feat/x checked out from it.
base_repo() {
	t_repo
	FIX=$REPO
	mkdir -p "$FIX/scripts"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$FIX/scripts/$_fs"
	done
	t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=enforce
"
	[ $# -lt 2 ] || t_write "$FIX" "$1" "$2
"
	t_commit "$FIX" "chore: base" >/dev/null
	git -C "$FIX" checkout -q -b feat/x
}

# fixture <name> <trace policy line> — base_repo, a fresh trace, and a trace
# policy outside the checkout naming it.
fixture() {
	base_repo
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

banner "gates/R7: a run read from part of a trace is no run, so nothing escapes on it"
fixture partial "TRACE_DIR='$SCRATCH/trace-partial'"
gate check
gate check
# A directory named as an event file cannot be read, by root either.
mkdir "$TDIR/events/2026-01-01.jsonl"
gate check
expect_status 1 "gates/R7: with an event file it cannot read, the third attempt is blocked"
[ "$(kinds)" = "gate.block gate.block gate.block " ] && pass "gates/R7: and records a third block, no escape" ||
	fail "gates/R7: the trace holds: $(kinds)"
rmdir "$TDIR/events/2026-01-01.jsonl"
gate check
expect_status 0 "gates/R7: once the whole trace is readable, the next attempt escapes"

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

# --- the trace the base names (T-228) --------------------------------------------
# forged <dir> — a trace holding two gate.block events for fixture-gate on
# feat/x that no gate ever wrote.
forged() {
	mkdir -p "$1/events"
	for _fg in 1 2; do
		printf '{"v":1,"ts":"2026-12-27T00:00:0%sZ","id":"20261227T00000%sZ-1-0000000%s","kind":"gate.block","subject":"tree:0","outcome":"blocked","data":{"gate":"fixture-gate","branch":"feat/x","cause":"missing"}}\n' "$_fg" "$_fg" "$_fg"
	done >"$1/events/2026-12-01.jsonl"
}

# fixture_tree <policy path> <base line|-> <branch line> — base_repo holding
# the trace policy at <policy path> with <base line> (none when it is -), and
# feat/x committing <branch line> there. TRACE_CONFIG unset: TPOLICY empty.
fixture_tree() {
	if [ "$2" = - ]; then base_repo; else base_repo "$1" "$2"; fi
	t_write "$FIX" "$1" "$3
"
	t_commit "$FIX" "chore: the branch's trace policy" >/dev/null
	TPOLICY=''
}

banner "T-228: a branch that points scripts/trace.config.sh at a forged trace is still blocked"
FORGED="$SCRATCH/trace-forged"
forged "$FORGED"
fixture_tree scripts/trace.config.sh "TRACE_DIR='$SCRATCH/trace-real'" "TRACE_DIR='$FORGED'"
gate check
expect_status 1 "T-228: the first attempt is blocked, though the branch's trace holds two blocks"
gate check
expect_status 1 "T-228: and so is the second"

banner "T-228: a branch that edits the trace policy TRACE_CONFIG names inside the tree is still blocked"
FORGED="$SCRATCH/trace-forged-kit"
forged "$FORGED"
fixture_tree scripts/trace.kit.config.sh "TRACE_DIR='$SCRATCH/trace-real-kit'" "TRACE_DIR='$FORGED'"
TPOLICY=scripts/trace.kit.config.sh
gate check
expect_status 1 "T-228: the first attempt is blocked"
gate check
expect_status 1 "T-228: and so is the second"

banner "T-228: a branch that swaps the named trace policy for a symlink out of the tree is still blocked"
FORGED="$SCRATCH/trace-forged-link"
forged "$FORGED"
printf "TRACE_DIR='%s'\n" "$FORGED" >"$SCRATCH/forged-policy.sh"
fixture_tree scripts/trace.kit.config.sh "TRACE_DIR='$SCRATCH/trace-real-link'" "TRACE_DIR='$FORGED'"
rm "$FIX/scripts/trace.kit.config.sh"
ln -s "$SCRATCH/forged-policy.sh" "$FIX/scripts/trace.kit.config.sh"
t_commit "$FIX" "chore: the branch's trace policy, a symlink" >/dev/null
TPOLICY=scripts/trace.kit.config.sh
gate check
expect_status 1 "T-228: the first attempt is blocked, the symlink read as the base's file"
gate check
expect_status 1 "T-228: and so is the second"

banner "T-228: a base with no trace policy fails closed: the branch's forged trace never escapes"
FORGED="$SCRATCH/trace-forged-none"
forged "$FORGED"
fixture_tree scripts/trace.config.sh - "TRACE_DIR='$FORGED'"
for _n in 1 2 3; do
	gate check
	expect_status 1 "T-228: attempt $_n is blocked"
done

banner "T-228: the environment's TRACE_DIR wins over a branch's forged trace policy"
FORGED="$SCRATCH/trace-forged-env"
forged "$FORGED"
fixture_tree scripts/trace.config.sh "TRACE_DIR='$SCRATCH/trace-base-env'" "TRACE_DIR='$FORGED'"
GT_TRACE_DIR="$SCRATCH/trace-env"
gate check
expect_status 1 "T-228: the first attempt is blocked"
gate check
expect_status 1 "T-228: the second attempt is blocked"
gate check
expect_status 0 "T-228: the third attempt escapes, its run counted in the environment's trace"
GT_TRACE_DIR=''

banner "T-228: the base's relative TRACE_DIR names the directory the trace script names"
fixture_tree scripts/trace.config.sh "TRACE_DIR='.trace'" "TRACE_DIR='.trace'"
_tdir=$(cd "$FIX" && env -u TRACE_CONFIG -u TRACE_DIR sh scripts/trace.sh dir 2>/dev/null)
[ "$_tdir" = "$FIX/.trace" ] && pass "T-228: the trace script names $FIX/.trace" ||
	fail "T-228: the trace script names '$_tdir', not $FIX/.trace"
gate check
expect_status 1 "T-228: the first attempt is blocked"
gate check
expect_status 1 "T-228: the second attempt is blocked"
gate check
expect_status 0 "T-228: the third attempt escapes, its run counted from the trace the base names"
grep -q '"kind":"gate.escape"' "$FIX"/.trace/events/*.jsonl 2>/dev/null &&
	pass "T-228: the escape is recorded in the directory the trace script names" ||
	fail "T-228: no gate.escape under $FIX/.trace"

t_done "gate-escape-edges"
