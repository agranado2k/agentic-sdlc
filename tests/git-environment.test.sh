#!/bin/sh
# tests/git-environment.test.sh — the program asks git about the checkout it
# stands in, whatever repository the caller's environment names, and the git
# hooks still judge the commit git is making (factory ticket T-236).
#
# Git hands a hook the repository and the index it works on in variables:
# GIT_DIR in a linked worktree, GIT_INDEX_FILE always, a temporary index under
# `git commit -a` and `git commit <path>`. A command run from that hook, or by
# any caller that exports them, inherits them and asks another repository.
# So every process the program starts is started through src/spawn.rs, which
# takes them out, save where git's own commit or push is the question: the
# pre-commit and pre-push hooks keep them all, and the commit gate names the
# commit's index to the one call that reads the tree.
#
# THE SEAM: the BUILT program in fixture repositories, its commands run with
# stray variables naming another repository, and its hooks run by real
# `git commit` and `git push` calls. That a new call cannot go round
# src/spawn.rs is held by that file's own unit tests (`cargo test`).
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/git-environment.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_PREFIX
unset TRACE_RUN TRACE_PARENT TRACE_SESSION TRACE_DIR TRACE_QUIET POLICY_BASE GUARDS_CONFIG AGENTIC_SDLC_SCRIPT

banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
mkdir -p "$SCRATCH/prog" "$SCRATCH/home"
ln -s "$BIN" "$SCRATCH/prog/agentic-sdlc"
# The forge's CLI: says where it was run and what git would answer it.
cat >"$SCRATCH/prog/gh" <<'STUB'
#!/bin/sh
git rev-parse --show-toplevel >>"$GH_LOG"
echo '[]'
STUB
chmod +x "$SCRATCH/prog/gh"
PATH="$SCRATCH/prog:$PATH"
HOME="$SCRATCH/home"
GH_LOG="$SCRATCH/gh.log"
AGENTIC_SDLC_FEED=off
export PATH HOME GH_LOG AGENTIC_SDLC_FEED

TDIR="$SCRATCH/trace"
TRACE_CONFIG="$SCRATCH/tpolicy.sh"
printf "TRACE_DIR='%s'\n" "$TDIR" >"$TRACE_CONFIG"
export TRACE_CONFIG

# --- a stray repository in the caller's environment ------------------------------
t_repo
OTHER=$REPO
t_write "$OTHER" VERSION "shared-layer: 1.0.0
"
t_write "$OTHER" scripts/risk.config.sh "OTHER=1
"
t_commit "$OTHER" "chore: the other repository" >/dev/null

t_repo
HERE=$(cd "$REPO" && pwd -P)
t_write "$HERE" VERSION "shared-layer: 999.0.0
"
t_write "$HERE" scripts/risk.config.sh "HERE=1
"
t_write "$HERE" tests/where.sh '#!/bin/sh
echo "script at $(git rev-parse --show-toplevel), index ${GIT_INDEX_FILE:-its own}"
'
t_commit "$HERE" "chore: this repository" >/dev/null
OTHER_BEFORE=$(git -C "$OTHER" status --porcelain; cksum <"$OTHER/.git/index")

# stray <command…> — run in HERE with every variable naming OTHER.
stray() {
	t_exec env GIT_DIR="$OTHER/.git" GIT_WORK_TREE="$OTHER" GIT_INDEX_FILE="$OTHER/.git/index" \
		sh -c 'cd "$1" && shift && exec "$@"' _ "$HERE" "$@"
}

banner "a command answers for the checkout it stands in, whatever the caller's variables name"
# `bootstrap` refuses a taken path and names the project root it looked in;
# the kit is never unpacked here.
stray agentic-sdlc bootstrap
expect_status 1 "project root: bootstrap refuses"
expect_err_has "already in $HERE: " "project root: and the root it looked in is this repository"
[ "$(git -C "$OTHER" status --porcelain; cksum <"$OTHER/.git/index")" = "$OTHER_BEFORE" ] &&
	pass "project root: and the other repository is untouched" ||
	fail "project root: the other repository changed: $(git -C "$OTHER" status --porcelain)"
stray agentic-sdlc version
expect_err_has "shared layer v999" "the nudge: the shared layer read is this repository's"
stray env AGENTIC_SDLC_SCRIPT="$ROOT/scripts/policy.sh" agentic-sdlc policy read scripts/risk.config.sh --base main
expect_status 0 "a ported tool: the policy reader answers"
case $(cat "$T_OUT" 2>/dev/null) in HERE=1) pass "a ported tool: with this repository's policy" ;; *) fail "a ported tool: read '$(cat "$T_OUT" 2>/dev/null)' at '$T_OUT'" ;; esac

banner "what the program starts asks git about the same checkout"
stray agentic-sdlc suite
expect_status 0 "a script: the suite runner passes"
expect_out_has "script at $HERE, index its own" "a script: and its git is this repository's, on its own index"
git -C "$HERE" remote add origin "$SCRATCH/none.git"
: >"$GH_LOG"
stray agentic-sdlc lookup pr-open
[ "$(sort -u "$GH_LOG")" = "$HERE" ] && pass "the forge's CLI: its git is this repository's" ||
	fail "the forge's CLI ran on '$(cat "$GH_LOG")', want $HERE; $T_ERR"

# --- the hooks, run by git ---------------------------------------------------------
# A project on main with an origin, a held acceptance test, and a linked
# worktree on a feature branch: there git hands its hooks a GIT_DIR too.
t_repo
MAIN=$(cd "$REPO" && pwd -P)
mkdir -p "$MAIN/scripts" "$MAIN/.githooks"
for _f in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
	cp "$ROOT/scripts/$_f" "$MAIN/scripts/$_f"
done
cp "$ROOT/.githooks/pre-commit" "$ROOT/.githooks/commit-msg" "$ROOT/.githooks/pre-push" "$MAIN/.githooks/"
t_write "$MAIN" scripts/gates.config.sh "GATE_COMMIT_STAMP=observe
"
t_write "$MAIN" scripts/acceptance-guard.sh '#!/bin/sh
case $1 in
held) echo "T-60 tests/held.test.sh" ;;
tests) echo "approved $(git rev-parse refs/tags/approved)" ;;
esac
'
# What the gates the push runs are asked, and where their git stands.
t_write "$MAIN" scripts/check.sh '#!/bin/sh
echo "check at $(git rev-parse --show-toplevel)" >>"$PUSH_LOG"
'
t_write "$MAIN" scripts/tdd-pairing-guard.sh '#!/bin/sh
echo "pairing $1 $2" >>"$PUSH_LOG"
'
t_write "$MAIN" tests/held.test.sh "approved
"
t_write "$MAIN" app.txt "one
"
t_write "$MAIN" .factory/items/T-60/ticket.md "Accept-test: R1 tests/held.test.sh::held case
"
BASE=$(t_commit "$MAIN" "chore: base")
git -C "$MAIN" tag approved
git init -q --bare "$SCRATCH/origin.git"
git -C "$MAIN" remote add origin "$SCRATCH/origin.git"
git -C "$MAIN" push -q origin main
git -C "$MAIN" config core.hooksPath .githooks
git -C "$MAIN" worktree add -q "$SCRATCH/linked" -b feat/x
LINKED=$(cd "$SCRATCH/linked" && pwd -P)
PUSH_LOG="$SCRATCH/push.log"
export PUSH_LOG

# commit_in <dir> <git commit argument…> — HEAD's move in MOVED.
commit_in() {
	_ci=$1
	shift
	_ci_before=$(git -C "$_ci" rev-parse HEAD)
	t_exec git -C "$_ci" commit -q -m "feat: x

Verified-by: none" "$@"
	[ "$(git -C "$_ci" rev-parse HEAD)" = "$_ci_before" ] && MOVED=no || MOVED=yes
}
# expect_stamped <dir> <label> — the commit landed, and the gate recorded the
# tree it carries.
expect_stamped() {
	_es_tree=$(git -C "$1" rev-parse 'HEAD^{tree}')
	_es_last=$(cat "$TDIR"/events/*.jsonl 2>/dev/null | grep '"kind":"commit.stamp"' | tail -n 1)
	[ "$MOVED" = yes ] && _t_has "$_es_last" "\"subject\":\"tree:$_es_tree\"" && pass "$2" ||
		fail "$2 — HEAD moved: $MOVED, want tree:$_es_tree, last stamp: ${_es_last:-none}; $T_ERR"
}

for _where in "the main checkout:$MAIN" "a linked worktree:$LINKED"; do
	W=${_where#*:}
	_where=${_where%%:*}
	banner "the commit gate names the tree git commits, in $_where"
	printf 'staged\n' >"$W/app.txt"
	git -C "$W" add app.txt
	commit_in "$W"
	expect_stamped "$W" "$_where: git commit"
	printf 'all\n' >"$W/app.txt"
	commit_in "$W" -a
	expect_stamped "$W" "$_where: git commit -a, whose change only the temporary index holds"
	printf 'path\n' >"$W/app.txt"
	printf 'staged beside it\n' >"$W/other.txt"
	git -C "$W" add other.txt
	commit_in "$W" app.txt
	expect_stamped "$W" "$_where: git commit <path>, which leaves another staged file out"
	git -C "$W" rm -q -f --cached other.txt
done

banner "the pre-commit hook judges the commit git is making, in a linked worktree"
CLAUDECODE=1
export CLAUDECODE
HELD="held: T-60 tests/held.test.sh"
printf 'agent\n' >"$LINKED/app.txt"
commit_in "$LINKED" -a
[ "$MOVED" = yes ] && pass "an agent's commit on a feature branch lands" || fail "an agent's commit on a feature branch was refused: $T_ERR"
printf 'weakened\n' >"$LINKED/tests/held.test.sh"
commit_in "$LINKED" -a
[ "$MOVED" = no ] && expect_err_has "$HELD" "a held test changed by git commit -a is refused" || fail "a held test changed by git commit -a landed"
commit_in "$LINKED" tests/held.test.sh
[ "$MOVED" = no ] && expect_err_has "$HELD" "a held test changed by git commit <path> is refused" || fail "a held test changed by git commit <path> landed"
git -C "$LINKED" add tests/held.test.sh
printf 'beside\n' >"$LINKED/app.txt"
commit_in "$LINKED" app.txt
[ "$MOVED" = yes ] && pass "a commit that leaves the staged held test out lands" || fail "a commit that leaves the staged held test out was refused: $T_ERR"
git -C "$LINKED" checkout -q HEAD -- tests/held.test.sh

# Git run in the worktree with GIT_DIR naming the main checkout commits on
# main. The hook has to judge that commit, not the directory it stands in.
_before=$(git -C "$MAIN" rev-parse main)
t_exec sh -c 'cd "$1" && GIT_DIR="$2/.git" git commit -q --allow-empty -m "feat: x"' _ "$LINKED" "$MAIN"
[ "$(git -C "$MAIN" rev-parse main)" = "$_before" ] &&
	expect_err_has "this is the main working copy" "an agent's commit sent to main by GIT_DIR from a feature worktree is refused" ||
	fail "an agent's commit sent to main by GIT_DIR from a feature worktree landed"
unset CLAUDECODE

banner "the pre-push hook judges the checkout pushed from, in a linked worktree"
: >"$PUSH_LOG"
t_exec git -C "$LINKED" push -q origin feat/x
expect_status 0 "the push goes through"
[ "$(cat "$PUSH_LOG")" = "check at $LINKED
pairing $BASE $(git -C "$LINKED" rev-parse HEAD)" ] && pass "the docs gate and the pairing guard ran there, on the range pushed" ||
	fail "the gates were asked: $(cat "$PUSH_LOG"); $T_ERR"

# A work tree with no .git of its own, its repository named to git alone: git
# hands the hook both, and nothing else says where the repository is.
BARE_TREE="$SCRATCH/bare-tree"
mkdir -p "$BARE_TREE"
cp -R "$LINKED/.githooks" "$LINKED/scripts" "$BARE_TREE/"
BARE_TREE=$(cd "$BARE_TREE" && pwd -P)
: >"$PUSH_LOG"
t_exec sh -c 'cd "$1" && git --git-dir="$2/.git" --work-tree="$1" push -q origin feat/x:refs/heads/feat/y' _ "$BARE_TREE" "$MAIN"
expect_status 0 "a push from a work tree whose repository only git's options name goes through"
[ "$(cat "$PUSH_LOG")" = "check at $BARE_TREE
pairing $BASE $(git -C "$LINKED" rev-parse HEAD)" ] && pass "and its gates ran there, on the range pushed" ||
	fail "the gates were asked: $(cat "$PUSH_LOG"); $T_ERR"

banner "the real guards refuse from a hook, wherever git names the repository"
# The guards are forwards, so each is a program of its own below the hook. In
# a linked worktree it finds the repository from its directory; in the work
# tree with no .git it has only what the hook hands it.
t_repo
REAL=$REPO
mkdir -p "$REAL/scripts" "$REAL/.githooks"
for _f in "$ROOT"/scripts/*.sh; do
	case $_f in *.kit.*) ;; *) cp "$_f" "$REAL/scripts/" ;; esac
done
cp "$ROOT/.githooks/pre-commit" "$ROOT/.githooks/pre-push" "$REAL/.githooks/"
t_write "$REAL" scripts/check.sh '#!/bin/sh
'
t_write "$REAL" scripts/guards.config.sh "GUARD_SOURCE_RE='^src/'
GUARD_TEST_RE='^tests/'
"
t_write "$REAL" .factory/project.yaml "acceptance_tests_since: 2026-11-01
"
t_write "$REAL" tests/held.test.sh "approved
"
_approval=$(t_commit "$REAL" "test: the acceptance test")
t_write "$REAL" .factory/items/T-60/ticket.md "---
id: T-60
type: ticket
stage: build
created: 2026-11-02
tests:
  commit: \"$_approval\"
  by: \"fixture\"
  at: 2026-11-02
---

Covers: R1
Test-tier: R1 suite
Accept-test: R1 tests/held.test.sh::held case
"
t_commit "$REAL" "chore: approve it" >/dev/null
git init -q --bare "$SCRATCH/real-origin.git"
git -C "$REAL" remote add origin "$SCRATCH/real-origin.git"
git -C "$REAL" push -q origin main
git -C "$REAL" config core.hooksPath .githooks
git -C "$REAL" worktree add -q "$SCRATCH/real-linked" -b feat/linked
git -C "$REAL" worktree add -q "$SCRATCH/real-bare" -b feat/bare
_bare_dir=$(git -C "$SCRATCH/real-bare" rev-parse --absolute-git-dir)
rm "$SCRATCH/real-bare/.git"

for _where in "a linked worktree:linked" "a work tree with no .git:bare"; do
	W="$SCRATCH/real-${_where##*:}"
	_branch="feat/${_where##*:}"
	_where=${_where%%:*}
	# git in that tree, from that tree, as its layout needs.
	in_tree() {
		case $W in
		*-bare) (cd "$W" && git --git-dir="$_bare_dir" --work-tree="$W" "$@") ;;
		*) (cd "$W" && git "$@") ;;
		esac
	}
	printf 'weakened\n' >"$W/tests/held.test.sh"
	CLAUDECODE=1 in_tree commit -q -a -m "feat: weaken" >"$SCRATCH/said" 2>&1
	[ "$(in_tree rev-parse HEAD)" = "$(git -C "$REAL" rev-parse main)" ] && grep -q "held: T-60 tests/held.test.sh" "$SCRATCH/said" &&
		pass "$_where: a held test changed is refused" || fail "$_where: a held test changed was let through: $(cat "$SCRATCH/said")"
	printf 'approved\n' >"$W/tests/held.test.sh"
	mkdir -p "$W/src"
	printf 'x\n' >"$W/src/a.txt"
	in_tree add src
	in_tree commit -q -m "feat: a source with no test"
	in_tree push -q origin "$_branch" >"$SCRATCH/said" 2>&1
	[ $? -ne 0 ] && grep -q "PUSH_WITHOUT_TESTS=1" "$SCRATCH/said" &&
		pass "$_where: a push of a source with no test is refused" || fail "$_where: a push of a source with no test went through: $(cat "$SCRATCH/said")"
	printf 'x\n' >"$W/tests/a.test.sh"
	in_tree add tests/a.test.sh
	in_tree commit -q -m "test: its test"
	in_tree push -q origin "$_branch" >"$SCRATCH/said" 2>&1 &&
		pass "$_where: and with its test it goes through" || fail "$_where: the paired push was refused: $(cat "$SCRATCH/said")"
done

t_done "git-environment"
