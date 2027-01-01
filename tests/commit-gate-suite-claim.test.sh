#!/bin/sh
# tests/commit-gate-suite-claim.test.sh — the commit gate refuses a `suite`
# claim the trace does not back with a passing suite run on the commit's tree
# (PRD-19, factory ticket T-136).
#
# gates/R13: WHILE the commit gate is `enforce`, it refuses a commit whose
# stamp claims `suite` when the trace holds no `suite.run outcome=pass` for
# that commit's tree. Driven here:
#
# - no run for the tree is a would-block case of cause `unbacked`, handed to
#   the gate's mode: refused with one `gate.block` in `enforce`, let through
#   with one `gate.observe` in `observe`, nothing recorded in `off`;
# - a passing `agentic-sdlc suite` on the tree backs the claim; a failing run,
#   a pass on another tree and a pass on a dirty working tree do not;
# - the tree's LATEST run decides: a later fail withdraws the claim, a later
#   pass restores it (docs/specs/gates.md, "The suite runner's rulings", 5);
# - the other stamp words are recorded as claimed and never checked;
# - PRD-19 UC2, steps 2 to 4: the third unchanged attempt escapes.
#
# THE SEAM: the commit-gate seam of tests/commit-gate.test.sh — `git commit`
# in a fixture repository whose hooks path holds this tree's
# `.githooks/commit-msg` and whose base commit holds the gates policy; the
# commit's exit status, whether HEAD moved, and the trace afterwards. A suite
# run is made only by the BUILT program's `agentic-sdlc suite`, run in the
# same fixture over one script whose exit this suite chooses from outside the
# tree, so one tree can pass and then fail. No event is written by hand.
#
# ASSUMPTIONS, where the ticket and the specs leave a spelling open:
# - a known but unbacked stamp's `commit.stamp` keeps the outcome `stamped`
#   and its words: the trace's closed outcomes are `stamped`, `missing` and
#   `unknown`, and the words are all in the list. The cause `unbacked` is on
#   the gate's own event alone.
# - `suite` among several words is a `suite` claim.
#
# The program is built here, from this tree, by tests/lib.sh's
# t_build_program: no cargo, or a failed build, FAILS every case naming why —
# never a skip. Every agent CLI is shadowed on PATH by a stand-in that logs
# and exits 99; the suite fails if any is called. Each case has a repository
# and a trace of its own.
#
# One banner per acceptance test, each named on T-136's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/commit-gate-suite-claim.test.sh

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

# Agent CLIs shadowed: a stand-in that logs its name and exits 99.
SHADOW="$SCRATCH/shadow"
AGENT_LOG="$SCRATCH/agent-calls.log"
mkdir -p "$SHADOW"
: >"$AGENT_LOG"
for _cli in claude codex gemini opencode cursor-agent aider; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$_cli" "$AGENT_LOG" >"$SHADOW/$_cli"
	chmod +x "$SHADOW/$_cli"
done

GATE_PATH="$SHADOW:$PROGDIR:$PATH"
HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"
HOOK="$ROOT/.githooks/commit-msg"

# hermetic <cmd…> — the command with this suite's environment: no inherited
# trace identity, base or marker, the release feed off, the scratch trace.
hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u GEMINI_CLI \
		-u CODEX_SANDBOX -u CODEX_SANDBOX_NETWORK_DISABLED -u CODEX_THREAD_ID \
		PATH="$GATE_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$TPOLICY" SUITE_EXIT="$SUITE_EXIT" "$@"
}

events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }
of() { events | grep "\"kind\":\"$1\"" || :; }
count() { of "$1" | grep -c . || :; }

# fixture <name> <mode> — a repository on main whose base commit holds the kit
# scripts the gate and the suite runner reach, the commit gate in that mode
# and one script in tests/; a branch feat/x checked out from it with this
# tree's commit-msg hook on its hooks path; and a fresh trace. The script
# exits with what the file SUITE_EXIT, outside the repository, holds.
fixture() {
	t_repo
	FIX=$REPO
	mkdir -p "$FIX/scripts" "$FIX/.githooks"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$FIX/scripts/$_fs"
	done
	t_write "$FIX" scripts/gates.config.sh "GATE_COMMIT_STAMP=$2
"
	t_write "$FIX" tests/a.test.sh '#!/bin/sh
exit "$(cat "$SUITE_EXIT")"
'
	t_write "$FIX" src/app.txt "one
"
	cp "$HOOK" "$FIX/.githooks/commit-msg" && chmod +x "$FIX/.githooks/commit-msg"
	t_commit "$FIX" "chore: base" >/dev/null
	git -C "$FIX" checkout -q -b feat/x
	git -C "$FIX" config core.hooksPath .githooks
	TDIR="$SCRATCH/trace-$1"
	TPOLICY="$SCRATCH/tpolicy-$1.sh"
	SUITE_EXIT="$SCRATCH/exit-$1"
	rm -rf "$TDIR"
	printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
}

# stage <text> — src/app.txt holds it, staged; TREE is the tree a commit made
# now would carry.
stage() {
	t_write "$FIX" src/app.txt "$1
"
	git -C "$FIX" add -A
	TREE=$(git -C "$FIX" write-tree)
}

# commit_claiming <stamp> — commit what is staged with that `Verified-by:`.
# The status in T_STATUS, whether HEAD moved in MOVED; a refused commit leaves
# the index as it was, so the same commit can be tried again.
commit_claiming() {
	printf 'feat: a change\n\nVerified-by: %s\n' "$1" >"$SCRATCH/msg"
	_cc_before=$(git -C "$FIX" rev-parse HEAD)
	t_exec hermetic git -C "$FIX" commit -q -F "$SCRATCH/msg"
	[ "$(git -C "$FIX" rev-parse HEAD)" = "$_cc_before" ] && MOVED=no || MOVED=yes
}

# suite_run <pass|fail> <tree> <label> — `agentic-sdlc suite` in the fixture,
# its script made to pass or fail; the run is checked to have been recorded on
# that tree with that outcome, so no case below rests on a run that never was.
suite_run() {
	[ "$1" = pass ] && _sr_exit=0 || _sr_exit=1
	echo "$_sr_exit" >"$SUITE_EXIT"
	t_exec hermetic sh -c 'cd "$1" && exec agentic-sdlc suite' _ "$FIX"
	_sr_last=$(of suite.run | tail -n 1)
	if [ "$T_STATUS" = "$_sr_exit" ] && _t_has "$_sr_last" "\"subject\":\"tree:$2\"" &&
		_t_has "$_sr_last" "\"outcome\":\"$1\""; then
		pass "$3"
	else
		fail "$3 — status $T_STATUS, expected a suite.run $1 on tree:$2, found: ${_sr_last:-none}; $T_ERR"
	fi
}

expect_count() { # <n> <kind> <label>
	_ec_n=$(count "$2")
	[ "$_ec_n" = "$1" ] && pass "$3" || fail "$3 — expected $1 $2, found $_ec_n: $(events)"
}
expect_landed() { # <label>
	[ "$T_STATUS" = 0 ] && [ "$MOVED" = yes ] && pass "$1" ||
		fail "$1 — status $T_STATUS, HEAD moved: $MOVED; $T_ERR"
}
expect_refused() { # <label>
	[ "$T_STATUS" != 0 ] && [ "$MOVED" = no ] && pass "$1" ||
		fail "$1 — the commit landed: status $T_STATUS, HEAD moved: $MOVED"
}
# expect_last_has <kind> <needle> <label> — the last event of that kind.
expect_last_has() {
	_el=$(of "$1" | tail -n 1)
	_t_has "$_el" "$2" && pass "$3" || fail "$3 — the last $1 lacks $2: ${_el:-none recorded}"
}
# expect_unbacked <label> — the commit just tried was refused, with one
# gate.block in the trace, its cause `unbacked`.
expect_unbacked() {
	expect_refused "$1: the commit is refused and HEAD does not move"
	expect_count 1 gate.block "$1: exactly one gate.block"
	expect_last_has gate.block '"cause":"unbacked"' "$1: its cause is unbacked"
}

# --- R13 ----------------------------------------------------------------------------
banner "R13 in-enforce-a-suite-claim-with-no-suite-run-for-the-tree-is-refused-with-one-gate-block-unbacked"
fixture norun enforce
stage two
commit_claiming suite
expect_unbacked "R13: no suite run at all"
expect_last_has gate.block '"gate":"commit-stamp"' "R13: the gate.block names the gate commit-stamp"
expect_last_has gate.block '"branch":"feat/x"' "R13: the gate.block names the branch"
expect_last_has gate.block "\"subject\":\"tree:$TREE\"" "R13: the gate.block names the tree being committed"
expect_count 0 gate.observe "R13: no gate.observe in enforce"
expect_count 1 commit.stamp "R13: exactly one commit.stamp stands beside the block"
expect_last_has commit.stamp '"outcome":"stamped"' "R13: the commit.stamp's outcome is stamped, its one word being in the list"
expect_last_has commit.stamp '"words":"suite"' "R13: the commit.stamp's words are the claim"

banner "R13 after-agentic-sdlc-suite-passes-on-the-tree-the-same-commit-passes-with-no-block"
fixture backed enforce
stage two
commit_claiming suite
expect_unbacked "R13: before the suite ran"
suite_run pass "$TREE" "R13: the suite passes on the tree the commit would carry"
commit_claiming suite
expect_landed "R13: the same commit now lands, exit 0"
[ "$(git -C "$FIX" rev-parse 'HEAD^{tree}')" = "$TREE" ] && pass "R13: it carries the tree the suite ran on" ||
	fail "R13: the commit carries another tree than the suite ran on"
expect_count 1 gate.block "R13: and adds no gate.block to the one before the run"
expect_count 0 gate.escape "R13: it passes on its merits, with no gate.escape"

banner "R13 a-failing-suite-run-on-the-tree-does-not-back-the-claim"
fixture failing enforce
stage two
suite_run fail "$TREE" "R13: the suite fails on the tree the commit would carry"
commit_claiming suite
expect_unbacked "R13: a failing run on the tree"

banner "R13 a-passing-run-on-another-tree-or-on-a-dirty-working-tree-does-not-back-the-claim"
fixture othertree enforce
stage two
suite_run pass "$TREE" "R13: the suite passes on one tree"
_ran=$TREE
stage three
[ "$TREE" != "$_ran" ] && pass "R13: a further change makes the commit's tree another" || fail "R13: the fixture's tree did not change"
commit_claiming suite
expect_unbacked "R13: a pass on another tree"
fixture dirty enforce
stage two
t_write "$FIX" src/app.txt "two, and an edit left unstaged
"
_dirty=$(cp "$FIX/.git/index" "$SCRATCH/dirty-index" && GIT_INDEX_FILE="$SCRATCH/dirty-index" git -C "$FIX" add -A &&
	GIT_INDEX_FILE="$SCRATCH/dirty-index" git -C "$FIX" write-tree)
[ "$_dirty" != "$TREE" ] && pass "R13: the working tree differs from the tree the commit would carry" || fail "R13: the fixture's working tree is not dirty"
suite_run pass "$_dirty" "R13: the suite passes on the dirty working tree's content"
commit_claiming suite
expect_unbacked "R13: a pass on a dirty working tree"

banner "R13 the-tree-s-latest-suite-run-decides-a-later-fail-withdraws-the-claim-and-a-later-pass-restores-it"
fixture latest enforce
stage two
suite_run pass "$TREE" "R13: the suite passes on the tree"
suite_run fail "$TREE" "R13: then fails on the same tree"
commit_claiming suite
expect_unbacked "R13: a pass, then a fail on the same tree"
suite_run pass "$TREE" "R13: then passes on it again"
commit_claiming suite
expect_landed "R13: the same commit lands once the tree's latest run is a pass"
expect_count 1 gate.block "R13: and adds no gate.block"

banner "R13 in-observe-the-unbacked-claim-lands-with-one-gate-observe-unbacked-and-in-off-with-nothing-recorded"
fixture observe observe
stage two
commit_claiming suite
expect_landed "R13: in observe, the unbacked claim lands, exit 0"
expect_count 1 gate.observe "R13: in observe, exactly one gate.observe"
expect_last_has gate.observe '"gate":"commit-stamp"' "R13: the gate.observe names the gate commit-stamp"
expect_last_has gate.observe '"cause":"unbacked"' "R13: the gate.observe's cause is unbacked"
expect_last_has gate.observe "\"subject\":\"tree:$TREE\"" "R13: the gate.observe names the committed tree"
expect_count 0 gate.block "R13: in observe, no gate.block"
stage three
suite_run pass "$TREE" "R13: the suite passes on the next commit's tree"
commit_claiming suite
expect_landed "R13: in observe, a backed claim lands"
expect_count 1 gate.observe "R13: in observe, a backed claim adds no gate.observe"
fixture off off
stage two
commit_claiming suite
expect_landed "R13: in off, the unbacked claim lands, exit 0"
[ -z "$(events)" ] && pass "R13: in off, nothing is recorded" || fail "R13: in off, the gate recorded: $(events)"

banner "R13 the-other-words-are-recorded-as-claimed-and-not-checked-and-suite-among-them-still-is"
fixture others enforce
_n=0
for _w in acceptance review verifier manual none 'acceptance, review'; do
	_n=$((_n + 1))
	stage "change $_n"
	commit_claiming "$_w"
	expect_landed "R13: with no suite run, Verified-by: $_w lands in enforce"
	expect_last_has commit.stamp "\"words\":\"$(printf '%s' "$_w" | tr -d ' ')\"" "R13: and is recorded as claimed"
done
expect_count 0 gate.block "R13: none of them is a gate.block"
stage "one more"
commit_claiming 'review, suite'
expect_unbacked "R13: suite beside another word"
expect_last_has commit.stamp '"words":"review,suite"' "R13: and its commit.stamp holds both words"

banner "R13 the-uc2-demo-two-unbacked-attempts-are-refused-and-the-unchanged-third-escapes"
fixture uc2 enforce
stage two
commit_claiming suite
expect_refused "R13: the first attempt is refused"
commit_claiming suite
expect_refused "R13: the second, unchanged, is refused"
expect_count 2 gate.block "R13: two gate.block"
[ "$(of gate.block | grep -c '"cause":"unbacked"')" = 2 ] && pass "R13: both of cause unbacked" ||
	fail "R13: the blocks are not both unbacked: $(of gate.block)"
commit_claiming suite
expect_landed "R13: the third attempt lands"
expect_count 1 gate.escape "R13: with one gate.escape"
expect_count 2 gate.block "R13: in place of a third gate.block"

# --- no agent CLI ran ----------------------------------------------------------------
banner "No agent CLI was started"
[ -s "$AGENT_LOG" ] && fail "an agent CLI stand-in was called: $(cat "$AGENT_LOG")" ||
	pass "no stand-in for claude, codex, gemini, opencode, cursor-agent or aider was called"

t_done "commit-gate-suite-claim"
