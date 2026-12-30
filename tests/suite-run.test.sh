#!/bin/sh
# tests/suite-run.test.sh — the suite runner runs every script in tests/ and
# records the tree it ran on (PRD-19, factory ticket T-135).
#
#   agentic-sdlc suite
#
# runs every `tests/*.sh` with sh, from the repository's top, in name order,
# never stopping at a failure; prints `pass tests/<name>.sh` or
# `fail tests/<name>.sh (exit <n>)` after each, and `suite: pass|fail
# tree:<id>` last; exits 0 when every script passed and 1 when any failed;
# and records one `suite.run` whose subject is `tree:<tree object id>`
# (the kit's ADR-0058 clause 6):
#
# - gates/R21: every script runs and one `suite.run` names the tree and the
#   outcome `pass` or `fail`; on a working tree that matches the index the
#   tree is the index's, the one a commit made now would carry;
# - gates/R22: on a working tree that differs from the index the tree is the
#   working tree's content — tracked changes and untracked files git does not
#   ignore — built without touching the index.
#
# The operator's rulings on T-135's decision brief (operator, 2026-12-15),
# recorded in docs/specs/gates.md: every `tests/*.sh` runs, `tests/lib.sh`
# included (Q1); the tree is taken once, before the first script (Q2); any
# argument is exit 2 with nothing run or recorded (Q3); no git repository, no
# tests/ or no `*.sh` in it is exit 2 with nothing recorded (Q4); the output
# lines above (Q6).
#
# THE SEAMS: the BUILT program, run in a fixture repository whose tests/ holds
# fixture scripts that log their own runs to a scratch file; its exit status,
# its stdout, the trace directory and the fixture's index afterwards. Nothing
# reads the program's internals. The tree a dirty working tree should name is
# found independently: everything added to a scratch copy of the fixture's
# index and its tree written from that copy. The trace is configured by a
# scratch policy named in TRACE_CONFIG, and the program writes through the
# fixture's own scripts/trace.sh, as it does in a consumer.
#
# The program is built here, from this tree, by tests/lib.sh's
# t_build_program: no cargo, or a failed build, FAILS every case naming why —
# never a skip.
#
# One banner per acceptance test, each named on T-135's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/suite-run.test.sh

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

# The program first on PATH: the fixture's trace.sh forwards its emits to it.
PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR"
ln -s "${BIN:-/nonexistent/agentic-sdlc}" "$PROGDIR/agentic-sdlc"
SUITE_PATH="$PROGDIR:$PATH"
HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"
# Each fixture script appends `<its name> <the directory it ran in>` here.
MARKS="$SCRATCH/marks"

# hermetic <cmd…> — the command with this suite's environment: no inherited
# trace identity, the release feed off, the scratch trace, the marks file.
hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u GIT_INDEX_FILE \
		PATH="$SUITE_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$TPOLICY" SUITE_MARKS="$MARKS" "$@"
}

# new_trace <name> — a fresh trace directory and the trace policy naming it.
new_trace() {
	TDIR="$SCRATCH/trace-$1"
	TPOLICY="$SCRATCH/tpolicy-$1.sh"
	rm -rf "$TDIR"
	printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
}

# events — every event line under TDIR; count <kind> — how many of a kind.
events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }
count() { events | grep -c "\"kind\":\"$1\"" || :; }
run_line() { events | grep '"kind":"suite.run"' || :; }

# fixture_scripts <repo> — the kit scripts a consumer's checkout carries that
# the runner's emit reaches: the trace writer with its checkers.
fixture_scripts() {
	mkdir -p "$1/scripts"
	for _fs in trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$1/scripts/$_fs"
	done
}

# script_body <exit> — a fixture test script: it logs its name and the
# directory it ran in, then exits with that status.
script_body() {
	printf '#!/bin/sh\nprintf "%%s %%s\\n" "${0##*/}" "$(pwd)" >>"$SUITE_MARKS"\necho "output of ${0##*/}"\nexit %s\n' "$1"
}

# fixture <name> [<exit of tests/b.test.sh>] — a repository on main holding
# tests/a.test.sh, tests/b.test.sh (exit 0 unless named), tests/lib.sh, a
# non-script tests/notes.txt, a nested tests/fixtures/deep.sh that must not
# run, a tracked src/app.txt and a .gitignore naming ignored.log. Sets FIX,
# the trace, and HEAD_TREE, the committed tree.
fixture() {
	t_repo
	FIX=$REPO
	fixture_scripts "$FIX"
	t_write "$FIX" tests/a.test.sh "$(script_body 0)"
	t_write "$FIX" tests/b.test.sh "$(script_body "${2:-0}")"
	t_write "$FIX" tests/lib.sh "$(script_body 0)"
	t_write "$FIX" tests/notes.txt "not a script
"
	t_write "$FIX" tests/fixtures/deep.sh "$(script_body 0)"
	t_write "$FIX" src/app.txt "one
"
	t_write "$FIX" .gitignore "ignored.log
"
	t_commit "$FIX" "chore: base" >/dev/null
	HEAD_TREE=$(git -C "$FIX" rev-parse 'HEAD^{tree}')
	new_trace "$1"
	rm -f "$MARKS"
}

# run_suite_in <dir> [<argument>…] — the runner in that directory.
run_suite_in() {
	_rs_dir=$1
	shift
	t_exec hermetic sh -c 'cd "$1" && shift && exec agentic-sdlc suite "$@"' _ "$_rs_dir" "$@"
}
run_suite() { run_suite_in "$FIX" "$@"; }

# oracle_tree — the tree of the fixture's working tree content, found apart
# from the runner: everything added to a scratch copy of the fixture's index,
# named by GIT_INDEX_FILE, so the fixture's own index is never written — a
# linked worktree's `.git` file points every copy of it at the real index.
oracle_tree() {
	rm -f "$SCRATCH/oracle-index"
	cp "$(git -C "$FIX" rev-parse --absolute-git-dir)/index" "$SCRATCH/oracle-index"
	GIT_INDEX_FILE="$SCRATCH/oracle-index" git -C "$FIX" add -A
	GIT_INDEX_FILE="$SCRATCH/oracle-index" git -C "$FIX" write-tree
}

index_sum() { cksum <"$(git -C "$FIX" rev-parse --absolute-git-dir)/index"; }
ran() { cat "$MARKS" 2>/dev/null || :; }

expect_events() { # <kind> <n> <label>
	_ee_n=$(count "$1")
	[ "$_ee_n" = "$2" ] && pass "$3" || fail "$3 — expected $2 $1, found $_ee_n: $(events)"
}
expect_no_events() { # <label>
	[ -z "$(events)" ] && pass "$1" || fail "$1 — the trace holds: $(events)"
}
expect_run() { # <outcome> <tree> <label>
	_er=$(run_line)
	_t_has "$_er" "\"subject\":\"tree:$2\"" && _t_has "$_er" "\"outcome\":\"$1\"" &&
		pass "$3" || fail "$3 — expected suite.run outcome=$1 subject=tree:$2, found: $(events)"
}
expect_last_line() { # <text> <label>
	_ll=$(printf '%s\n' "$T_OUT" | tail -n 1)
	[ "$_ll" = "$1" ] && pass "$2" || fail "$2 — the last line is '$_ll', expected '$1'"
}

# --- R21 ---------------------------------------------------------------------------
banner "R21 a-passing-suite-on-a-clean-tree-records-one-suite-run-pass-naming-the-index-tree"
fixture r21-clean
before=$(index_sum)
run_suite
expect_status 0 "R21: every script passes: exit 0"
expect_events suite.run 1 "R21: exactly one suite.run"
[ "$(events | wc -l | tr -d ' ')" = 1 ] && pass "R21: and no other event" || fail "R21: more than one event: $(events)"
expect_run pass "$HEAD_TREE" "R21: outcome pass, naming the index's tree, tree:$HEAD_TREE"
expect_out_has "pass tests/a.test.sh" "R21: a pass line for tests/a.test.sh"
expect_out_has "pass tests/b.test.sh" "R21: a pass line for tests/b.test.sh"
expect_out_has "output of a.test.sh" "R21: a script's own output passes through"
expect_last_line "suite: pass tree:$HEAD_TREE" "R21: the last line names the outcome and the tree"
[ "$(index_sum)" = "$before" ] && pass "R21: the index is unchanged" || fail "R21: the run rewrote the index"

banner "R21 every-tests-sh-script-runs-in-name-order-from-the-top-lib-sh-included-and-nothing-else"
want="a.test.sh $FIX
b.test.sh $FIX
lib.sh $FIX"
[ "$(ran)" = "$want" ] && pass "R21: a.test.sh, b.test.sh, lib.sh ran, in name order, from the top" ||
	fail "R21: the scripts that ran were not the three, in order, from $FIX: $(ran)"
expect_out_has "pass tests/lib.sh" "R21: tests/lib.sh is a script of the suite (operator ruling Q1)"
expect_out_lacks "deep.sh" "R21: a script below tests/ does not run"
expect_out_lacks "notes.txt" "R21: a file not ending .sh does not run"
rm -f "$MARKS"
new_trace r21-subdir
run_suite_in "$FIX/tests"
expect_status 0 "R21: run from a subdirectory: exit 0"
[ "$(ran)" = "$want" ] && pass "R21: run from tests/, the scripts still run from the top" ||
	fail "R21: run from tests/, the scripts ran as: $(ran)"
expect_run pass "$HEAD_TREE" "R21: run from a subdirectory: the same tree is named"

banner "R21 one-failing-script-is-a-non-zero-exit-and-one-suite-run-fail-and-every-script-still-runs"
fixture r21-fail 3
before=$(index_sum)
run_suite
expect_status 1 "R21: one script fails: exit 1"
expect_events suite.run 1 "R21: exactly one suite.run"
expect_run fail "$HEAD_TREE" "R21: outcome fail, naming the tree"
expect_out_has "fail tests/b.test.sh (exit 3)" "R21: the failing script's line names its exit"
expect_out_has "pass tests/a.test.sh" "R21: the passing script's line is printed"
expect_last_line "suite: fail tree:$HEAD_TREE" "R21: the last line names the failure and the tree"
[ "$(ran | wc -l | tr -d ' ')" = 3 ] && pass "R21: every script ran past the failure" ||
	fail "R21: not every script ran: $(ran)"
[ "$(index_sum)" = "$before" ] && pass "R21: the index is unchanged" || fail "R21: the run rewrote the index"

banner "R21 a-staged-change-with-a-matching-working-tree-names-the-index-tree-a-commit-would-carry"
fixture r21-staged
t_write "$FIX" src/app.txt "two
"
git -C "$FIX" add src/app.txt
want_tree=$(oracle_tree)
before=$(index_sum)
run_suite
expect_status 0 "R21: exit 0"
[ "$want_tree" != "$HEAD_TREE" ] && pass "R21: the index's tree differs from HEAD's" || fail "R21: the fixture staged nothing"
expect_run pass "$want_tree" "R21: the tree named is the index's, tree:$want_tree, not HEAD's"
[ "$(index_sum)" = "$before" ] && pass "R21: the index is unchanged" || fail "R21: the run rewrote the index"

banner "R21 the-tree-is-taken-before-the-first-script-runs"
fixture r21-before
t_write "$FIX" tests/a.test.sh "#!/bin/sh
echo written-during-the-run >\"\$(pwd)/written.txt\"
echo changed >src/app.txt
"
t_commit "$FIX" "chore: a script that writes into the tree" >/dev/null
HEAD_TREE=$(git -C "$FIX" rev-parse 'HEAD^{tree}')
run_suite
expect_status 0 "R21: exit 0"
[ -f "$FIX/written.txt" ] && pass "R21: the script wrote into the tree during the run" ||
	fail "R21: the fixture script did not run"
expect_run pass "$HEAD_TREE" "R21: the tree named is the one before the run (operator ruling Q2)"

banner "R21 an-argument-is-exit-2-with-nothing-run-and-nothing-recorded"
fixture r21-arg
for arg in tests/a.test.sh --all -- ''; do
	rm -f "$MARKS"
	run_suite "$arg"
	expect_status 2 "R21: the argument '$arg' is exit 2 (operator ruling Q3)"
	[ -z "$(ran)" ] && pass "R21: with '$arg' no script ran" || fail "R21: with '$arg' scripts ran: $(ran)"
done
expect_no_events "R21: and nothing is recorded"

banner "R21 no-git-repository-no-tests-directory-or-no-script-in-it-is-exit-2-with-nothing-recorded"
new_trace r21-norepo
NOREPO="$SCRATCH/norepo"
mkdir -p "$NOREPO/tests"
script_body 0 >"$NOREPO/tests/a.test.sh"
rm -f "$MARKS"
run_suite_in "$NOREPO"
expect_status 2 "R21: outside a git repository: exit 2 (operator ruling Q4)"
[ -z "$(ran)" ] && pass "R21: and no script ran" || fail "R21: scripts ran outside a repository: $(ran)"
expect_no_events "R21: and nothing is recorded"

fixture r21-notests
git -C "$FIX" rm -rq tests
t_commit "$FIX" "chore: no tests" >/dev/null
run_suite
expect_status 2 "R21: no tests/ directory: exit 2"
expect_no_events "R21: and nothing is recorded"

fixture r21-noscript
git -C "$FIX" rm -q tests/a.test.sh tests/b.test.sh tests/lib.sh
t_commit "$FIX" "chore: no scripts" >/dev/null
run_suite
expect_status 2 "R21: a tests/ with no *.sh in it: exit 2"
[ -z "$(ran)" ] && pass "R21: and the nested script did not run" || fail "R21: a script ran: $(ran)"
expect_no_events "R21: and nothing is recorded"

banner "R21 an-unconfigured-trace-still-runs-the-suite-and-exits-by-its-outcome"
fixture r21-untraced 1
printf '' >"$TPOLICY"
run_suite
expect_status 1 "R21: with no trace configured, a failing suite still exits 1"
[ "$(ran | wc -l | tr -d ' ')" = 3 ] && pass "R21: and every script ran" || fail "R21: the scripts that ran: $(ran)"
[ ! -d "$TDIR" ] && pass "R21: and nothing is written" || fail "R21: a trace was written: $(events)"

# --- R22 ---------------------------------------------------------------------------
banner "R22 a-dirty-working-tree-names-its-content-not-the-index-tree-and-leaves-the-index-unchanged"
fixture r22-dirty
t_write "$FIX" src/app.txt "changed, not staged
"
t_write "$FIX" src/new.txt "untracked, not ignored
"
t_write "$FIX" ignored.log "ignored
"
staged_before=$(git -C "$FIX" ls-files -s)
want_tree=$(oracle_tree)
before=$(index_sum)
run_suite
expect_status 0 "R22: exit 0"
expect_events suite.run 1 "R22: exactly one suite.run"
[ "$want_tree" != "$HEAD_TREE" ] && pass "R22: the working tree's content differs from the index's tree" ||
	fail "R22: the fixture's working tree is not dirty"
expect_run pass "$want_tree" "R22: the tree named is the working tree's content, tree:$want_tree"
_t_has "$(run_line)" "tree:$HEAD_TREE" && fail "R22: the index's tree is named, not the working tree's" ||
	pass "R22: the index's tree is not the one named"
expect_last_line "suite: pass tree:$want_tree" "R22: the last line names the working tree's content"
[ "$(index_sum)" = "$before" ] && pass "R22: the index file is unchanged, byte for byte" ||
	fail "R22: the run rewrote the index"
[ "$(git -C "$FIX" ls-files -s)" = "$staged_before" ] && pass "R22: nothing was staged" ||
	fail "R22: the index's entries changed: $(git -C "$FIX" ls-files -s)"
git -C "$FIX" ls-files --error-unmatch src/new.txt >/dev/null 2>&1 &&
	fail "R22: the untracked file was added to the index" || pass "R22: the untracked file is still untracked"

banner "R22 an-ignored-file-alone-leaves-the-tree-the-index-tree"
fixture r22-ignored
t_write "$FIX" ignored.log "ignored
"
run_suite
expect_status 0 "R22: exit 0"
expect_run pass "$HEAD_TREE" "R22: a file git ignores does not change the tree named"

banner "R22 a-dirty-linked-worktree-names-its-content-and-leaves-its-index-unchanged"
fixture r22-worktree
WT="$SCRATCH/linked"
git -C "$FIX" worktree add -q -b feat/linked "$WT"
FIX=$WT
t_write "$FIX" src/app.txt "changed in the linked worktree
"
t_write "$FIX" src/other.txt "untracked in the linked worktree
"
before=$(index_sum)
want_tree=$(oracle_tree)
[ "$(index_sum)" = "$before" ] && pass "R22: the oracle left the linked worktree's index unchanged" ||
	fail "R22: the oracle rewrote the linked worktree's index"
[ "$want_tree" != "$HEAD_TREE" ] && pass "R22: the linked worktree's content differs from its index's tree" ||
	fail "R22: the linked worktree is not dirty"
run_suite
expect_status 0 "R22: exit 0"
expect_run pass "$want_tree" "R22: the linked worktree's content is named, tree:$want_tree"
_t_has "$(run_line)" "tree:$HEAD_TREE" && fail "R22: the linked worktree's index tree is named, not its content" ||
	pass "R22: the linked worktree's index tree is not the one named"
[ "$(index_sum)" = "$before" ] && pass "R22: the linked worktree's index is unchanged" ||
	fail "R22: the run rewrote the linked worktree's index"

t_done "suite-run"
