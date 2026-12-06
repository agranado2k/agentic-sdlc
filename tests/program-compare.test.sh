#!/bin/sh
# tests/program-compare.test.sh — the program suite's file comparator fails on
# every kind of difference it names, and a bootstrapped project's ignore file
# carries none of the kit's own build lines (T-106).
#
# tests/program.test.sh holds R5 — `agentic-sdlc bootstrap` builds the same
# project as `sh bootstrap.sh`, file for file — through its comparator,
# `tree_list` and `tree_diff`. Its own self-test drives three of the
# comparator's branches. That suite is an approved acceptance test, held from
# approval to done (ADR-0050's ticket, ADR-0046), so the branches it leaves
# undriven are driven here instead:
#
# - a path in the sh arm only (`only-in-sh-arm:`);
# - a symlink whose target differs, and a symlink against a regular file
#   (`symlink-differs:`);
# - a path holding a space or a backslash, read whole;
# - the .git directory, never compared.
#
# The comparator is REUSED, never copied: its two functions are read out of the
# held suite by name and sourced, so a change there is the change tested here.
# A held suite whose functions cannot be found fails this one, naming why.
#
# It also holds ADR-0050's promise that a consumer builds no Rust: Cargo's
# `/target/` line sits in .gitignore's kit-only block, which bootstrap.sh
# strips, so a bootstrapped project's .gitignore names no `target`.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/program-compare.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

# --- the comparator, read from the held suite ---------------------------------
banner "The program suite's comparator, read from tests/program.test.sh"
sed -n '/^tree_list() {$/,/^}$/p; /^tree_diff() {$/,/^}$/p' "$ROOT/tests/program.test.sh" \
	>"$SCRATCH/comparator.sh"
if grep -q '^tree_list() {$' "$SCRATCH/comparator.sh" &&
	grep -q '^tree_diff() {$' "$SCRATCH/comparator.sh"; then
	# shellcheck disable=SC1091 # written above
	. "$SCRATCH/comparator.sh"
	pass "tree_list and tree_diff are read from the program suite"
	HAVE_CMP=1
else
	fail "tests/program.test.sh defines no tree_list or tree_diff at column 0 — this suite has no comparator to drive"
	HAVE_CMP=0
fi

# pair <name> — two identical trees under $SCRATCH/<name>/{a,b}: a file in a
# subdirectory, an executable, a symlink, a path holding a space, one holding
# a backslash, and a .git directory each arm's copy of differs in.
pair() {
	for _p_side in a b; do
		_p_d="$SCRATCH/$1/$_p_side"
		mkdir -p "$_p_d/d" "$_p_d/.git"
		printf 'one\n' >"$_p_d/d/f"
		printf '#!/bin/sh\n' >"$_p_d/x"
		chmod +x "$_p_d/x"
		ln -s d/f "$_p_d/link"
		printf 'spaced\n' >"$_p_d/with space"
		printf 'escaped\n' >"$_p_d/back\\slash"
		printf '%s\n' "$_p_side" >"$_p_d/.git/HEAD"
	done
}

# expect_diff <name> <want> — tree_diff on <name>'s pair prints <want> and
# nothing else.
expect_diff() {
	_ed_out=$(tree_diff "$SCRATCH/$1/a" "$SCRATCH/$1/b")
	if [ "$_ed_out" = "$2" ]; then
		pass "the comparator reports exactly '$2'"
	else
		fail "the comparator should report exactly '$2' — a file-for-file claim it cannot fail is no claim"
		printf '%s\n' "${_ed_out:-<nothing>}" | sed 's/^/        > /'
	fi
}

if [ "$HAVE_CMP" = 1 ]; then
	banner "Identical trees differ in nothing, .git included"
	pair same
	_out=$(tree_diff "$SCRATCH/same/a" "$SCRATCH/same/b")
	[ -z "$_out" ] && pass "identical trees whose .git directories differ report nothing" ||
		{ fail "identical trees report a difference"; printf '%s\n' "$_out" | sed 's/^/        > /'; }
	tree_list "$SCRATCH/same/a" | grep -qxF 'with space' &&
		pass "tree_list reads a path holding a space whole" ||
		fail "tree_list does not list 'with space' whole"

	banner "A path holding a backslash whose content differs"
	pair backslash
	printf 'other\n' >"$SCRATCH/backslash/b/back\\slash"
	expect_diff backslash 'content-differs: back\slash'

	banner "A path in the sh arm only"
	pair only-a
	printf 'extra\n' >"$SCRATCH/only-a/a/extra"
	expect_diff only-a 'only-in-sh-arm: extra'

	banner "A symlink whose target differs"
	pair target
	rm "$SCRATCH/target/b/link"
	ln -s x "$SCRATCH/target/b/link"
	expect_diff target 'symlink-differs: link'

	banner "A symlink against a regular file holding its target's bytes"
	pair kind
	rm "$SCRATCH/kind/b/link"
	printf 'one\n' >"$SCRATCH/kind/b/link"
	expect_diff kind 'symlink-differs: link'

	banner "A path holding a space whose content differs"
	pair spaced
	printf 'other\n' >"$SCRATCH/spaced/b/with space"
	expect_diff spaced 'content-differs: with space'
fi

# --- the consumer's ignore file -----------------------------------------------
banner "A bootstrapped project's .gitignore names no target"
grep -qx '/target/' "$ROOT/.gitignore" &&
	pass "the kit's own .gitignore ignores /target/" ||
	fail "the kit's own .gitignore does not ignore /target/ — cargo's build directory would be tracked"
PROJ="$SCRATCH/project/demo-project"
t_kit_tree "$ROOT" "$PROJ"
t_git_identity "$PROJ" "Compare Suite" "compare@example.invalid"
git -C "$PROJ" add -A >/dev/null
(cd "$PROJ" && sh bootstrap.sh --no-dogfood --no-agents --no-trace 'Demo Project' 'A throwaway project.' \
	</dev/null >"$SCRATCH/bootstrap.log" 2>&1)
_rc=$?
if [ "$_rc" != 0 ]; then
	fail "sh bootstrap.sh exited $_rc"
	sed 's/^/        | /' "$SCRATCH/bootstrap.log"
elif [ ! -f "$PROJ/.gitignore" ]; then
	fail "the bootstrapped project has no .gitignore to judge"
else
	pass "sh bootstrap.sh builds the project"
	if grep -n 'target' "$PROJ/.gitignore" >"$SCRATCH/target.lines"; then
		fail "the bootstrapped project's .gitignore names target — ADR-0050's build directory reaches a consumer"
		sed 's/^/        > /' "$SCRATCH/target.lines"
	else
		pass "the bootstrapped project's .gitignore has no target line"
	fi
	grep -q 'kit-only' "$PROJ/.gitignore" &&
		fail "the bootstrapped project's .gitignore still carries a kit-only marker" ||
		pass "the bootstrapped project's .gitignore carries no kit-only block"
fi

t_done "the program suite's comparator and the consumer's ignore file"
