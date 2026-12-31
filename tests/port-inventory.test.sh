#!/bin/sh
# tests/port-inventory.test.sh — the port inventory lists every sh tool the
# kit ships, its wave and its state, and its checker names what drifts
# (PRD-18, T-113).
#
# The inventory, scripts/port-inventory.kit.txt, is one row per sh tool:
# `<path> <wave> <state>`, `#` comments and blanks between. Its checker,
# `sh scripts/port-inventory.kit.sh [<root>]`, reads it against the tree at
# <root> (the kit's root when none is given) and prints one line per finding,
# sorted, exiting 1 when it printed one and 0 when it printed none:
#
#   unlisted: <path>   a tool the discovery rule finds and no row names
#   sh-body: <path>    a row says `rust`, and the file is not the forward
#   stale: <path>      a row names a file that is not in the tree
#   bad-row: <n>       line <n> of the inventory is not `<path> <1-6|keep>
#                      <sh|rust>`, names a path an earlier line named, or
#                      reads `keep rust`
#
# Exit 2 is a caller error: no inventory at <root>, or <root> not the top of a
# git work tree.
#
# It holds two requirements of the port area (PRD-18's R7 and R8):
#
# - port/R7: the kit keeps one inventory listing every sh tool it ships with
#   its wave and its state, `sh` or `rust`;
# - port/R8: a tool listed `rust` that still carries an sh body, or a shipped
#   sh tool missing from the inventory, fails the check naming it.
#
# THE RULINGS this suite holds (operator, 2026-12-15, T-113's brief):
#
# - Q1: each library ports with its last sh sourcer — the guards library with
#   the lens slicer (wave 4), behavior-delta.sh moved to wave 1;
# - Q2: a library's port is a FUNCTION FORWARD — it stays a sourceable sh file
#   and each function is one line calling the program;
# - Q3: the requirement library keeps its patterns as sh data, so a `rust`
#   library may keep plain assignment lines;
# - Q4: everything the discovery rule finds is listed — the kit-only tail in
#   wave 6, the node-ts mutation scripts in wave 5, behavior-delta.sh and
#   tdd-pairing-guard-ci.sh in wave 1, install.sh `keep`;
# - Q5: a tool's forward is the shebang, comments, and one code line:
#     command -v agentic-sdlc >/dev/null 2>&1 || { echo "x <stem>: the
#     agentic-sdlc program is not installed — install it with the kit's
#     install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec
#     agentic-sdlc <subcommand> "$@"
#   where <stem> is the file name minus `.sh` and <subcommand> is <stem> with
#   its dots turned into hyphens.
#
# THE DISCOVERY RULE: every file git lists at <root> (tracked, or untracked
# and not ignored) named `*.sh` or under `.githooks/`, minus `tests/`,
# `worktree/`, `*.config.sh`, `*.example` and `*.template.sh`.
#
# Fixture trees are throwaway git repos under scratch; the checker is the
# kit's own, run against them by path. No case reaches the network.
#
# One banner per acceptance test, each named on T-113's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-inventory.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

CHECK="$ROOT/scripts/port-inventory.kit.sh"
INV=scripts/port-inventory.kit.txt

# forward_line <stem> — the one code line a ported tool's file carries (Q5).
forward_line() {
	_fl_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_fl_sub \"\$@\""
}

# function_forward <stem> <function> — one function of a ported library (Q2).
function_forward() {
	_ff_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "$2() { command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; return 127; }; agentic-sdlc $_ff_sub $2 \"\$@\"; }"
}

# fixture — a fresh git repo in FX with one listed sh tool, scripts/a.sh, and
# an inventory naming it. A case adds the surgery that gives it its meaning.
fixture() {
	FX=$(mktemp -d "$SCRATCH/fx.XXXXXX") || exit 2
	git -C "$FX" init -q -b main
	mkdir -p "$FX/scripts"
	printf '#!/bin/sh\necho a\n' >"$FX/scripts/a.sh"
	printf '# a fixture inventory\n\nscripts/a.sh 1 sh\n' >"$FX/$INV"
}

# row <path> <wave> <state> — append one inventory row to the fixture.
row() { printf '%s %s %s\n' "$1" "$2" "$3" >>"$FX/$INV"; }

# check [<root>] — run the checker into T_OUT, T_ERR and T_STATUS.
check() { t_exec sh "$CHECK" "$@"; }

# --- R7 ------------------------------------------------------------------------
banner "R7 the-kit-inventory-lists-every-shipped-sh-tool-and-the-checker-passes"
if [ ! -f "$CHECK" ]; then
	fail "scripts/port-inventory.kit.sh, the checker, is missing"
elif [ ! -f "$ROOT/$INV" ]; then
	fail "$INV, the inventory, is missing"
else
	check "$ROOT"
	expect_resolved '' "the checker passes on the kit as it stands, printing nothing"
	check
	expect_resolved '' "with no root given it reads the kit's own root"
fi

banner "R7 every-row-names-a-wave-1-to-6-or-keep-and-a-state-sh-or-rust"
fixture
row scripts/b.sh 7 sh
row scripts/c.sh 2 perl
row scripts/a.sh 2 sh
row scripts/d.sh keep rust
printf 'scripts/e.sh 3\n' >>"$FX/$INV"
for f in b c d e; do printf '#!/bin/sh\n' >"$FX/scripts/$f.sh"; done
check "$FX"
expect_status 1 "a broken inventory fails the check"
expect_out_has "bad-row: 4" "a wave outside 1 to 6 and keep is named by its row"
expect_out_has "bad-row: 5" "a state other than sh or rust is named by its row"
expect_out_has "bad-row: 6" "a second row for one path is named by its row"
expect_out_has "bad-row: 7" "keep with rust is named by its row"
expect_out_has "bad-row: 8" "a row missing its state is named by its row"
expect_out_lacks "bad-row: 3" "the good row is not named"
fixture
row scripts/b.sh keep sh
row scripts/c.sh 6 rust
printf '#!/bin/sh\n' >"$FX/scripts/b.sh"
forward_line c >"$FX/scripts/c.sh"
check "$FX"
expect_resolved '' "waves 1 to 6 and keep, with sh or rust, are good rows"
rm "$FX/$INV"
check "$FX"
expect_status 2 "no inventory at the root is a caller error"
NOGIT=$(mktemp -d "$SCRATCH/nogit.XXXXXX")
mkdir -p "$NOGIT/scripts" && cp "$ROOT/$INV" "$NOGIT/$INV" 2>/dev/null
check "$NOGIT"
expect_status 2 "a root that is no git tree is a caller error"

banner "R7 the-rulings-place-each-named-tool-in-its-wave"
# row_wave <path> — the wave the kit's inventory gives a path, or nothing.
row_wave() { awk -v p="$1" '$1 == p && NF == 3 { print $2; exit }' "$ROOT/$INV" 2>/dev/null; }
for want in \
	scripts/vocab.sh:1 scripts/tdd-pairing-guard.sh:1 scripts/tdd-pairing-guard-ci.sh:1 \
	scripts/behavior-delta.sh:1 scripts/acceptance-guard.sh:1 scripts/coverage.sh:1 \
	scripts/check-table.sh:1 scripts/stamp.sh:1 scripts/policy.sh:1 scripts/failure-signature.sh:1 \
	scripts/trace.sh:2 \
	scripts/risk.sh:3 scripts/ruling.sh:3 scripts/land.kit.sh:3 \
	scripts/agents.lib.sh:4 scripts/agent-dispatch.sh:4 scripts/skill-dispatch.kit.sh:4 \
	scripts/forge-broker.kit.sh:4 scripts/budget.lib.sh:4 scripts/lens-slice.sh:4 \
	scripts/guards.lib.sh:4 \
	.githooks/pre-commit:5 .githooks/pre-push:5 .githooks/post-merge:5 .githooks/commit-msg:5 \
	adapters/claude-code/hooks/hook.lib.sh:5 adapters/claude-code/hooks/root-guard.sh:5 \
	adapters/node-ts/mutation/mutation-delta.sh:5 adapters/node-ts/mutation/mutation-delta-ci.sh:5 \
	scripts/worktree-cleanup.sh:5 scripts/task.sh:5 scripts/catalogue.sh:5 scripts/check.sh:5 \
	scripts/requirement.lib.sh:5 scripts/manifest.lib.sh:5 bootstrap.sh:5 \
	scripts/agents.kit.sh:6 scripts/trace.kit.sh:6 scripts/guards.kit.sh:6 scripts/risk.kit.sh:6 \
	scripts/ruling.kit.sh:6 scripts/worktree-cleanup.kit.sh:6 scripts/trace-prices.kit.sh:6 \
	scripts/ruleset-drift.kit.sh:6 scripts/mutation.kit.sh:6 scripts/replay.kit.sh:6 \
	scripts/port-inventory.kit.sh:6 \
	install.sh:keep; do
	p=${want%:*} w=${want##*:}
	got=$(row_wave "$p")
	[ "$got" = "$w" ] && pass "$p is in wave $w" || fail "$p should be in wave $w, the inventory says '${got:-no row}'"
done

banner "R7 a-listed-tool-no-longer-in-the-tree-is-named-stale"
fixture
row scripts/gone.sh 3 sh
check "$FX"
expect_status 1 "a row for a file the tree lacks fails the check"
expect_out_is "stale: scripts/gone.sh" "the stale row is named by its path, and nothing else is"

banner "R7 the-inventory-its-checker-and-its-suite-are-kit-only"
kit_only=" $(sed -n 's/^KIT_ONLY="\(.*\)"$/\1/p' "$ROOT/bootstrap.sh" | head -1) "
for f in "$INV" scripts/port-inventory.kit.sh tests/port-inventory.test.sh; do
	case $kit_only in
	*" $f "*) pass "bootstrap's KIT_ONLY names $f" ;;
	*) fail "bootstrap's KIT_ONLY does not name $f, so a bootstrapped project would carry it" ;;
	esac
done

# --- R8 ------------------------------------------------------------------------
banner "R8 a-rust-tool-that-still-carries-an-sh-body-is-named"
fixture
row scripts/b.sh 2 rust
printf '#!/bin/sh\n# b — still sh\necho b\nexit 0\n' >"$FX/scripts/b.sh"
check "$FX"
expect_status 1 "a rust row over an sh body fails the check"
expect_out_is "sh-body: scripts/b.sh" "the tool is named by its path, and nothing else is"
fixture
row scripts/b.sh 2 rust
{ printf '#!/bin/sh\n'; forward_line b; printf 'echo after\n'; } >"$FX/scripts/b.sh"
check "$FX"
expect_out_is "sh-body: scripts/b.sh" "the forward with a second code line after it is still an sh body"
fixture
row scripts/b.sh 2 rust
{ printf '#!/bin/sh\n'; forward_line b | sed 's/exec agentic-sdlc b /exec agentic-sdlc other /'; } >"$FX/scripts/b.sh"
check "$FX"
expect_out_is "sh-body: scripts/b.sh" "a forward to another subcommand is not this tool's forward"
fixture
row scripts/b.sh 2 rust
{ printf '#!/bin/sh\n'; forward_line b | sed 's/exit 127/exit 1/'; } >"$FX/scripts/b.sh"
check "$FX"
expect_out_is "sh-body: scripts/b.sh" "a forward that exits other than 127 without the program is not the forward"
fixture
row scripts/b.sh 2 rust
{ printf '#!/bin/sh\n'; forward_line b | sed 's/AGENTIC_SDLC_SCRIPT=\$0 //'; } >"$FX/scripts/b.sh"
check "$FX"
expect_out_is "sh-body: scripts/b.sh" "a forward that does not hand the program its own path is not the forward"

banner "R8 a-rust-tool-whose-file-is-the-forward-passes"
fixture
row scripts/b.sh 2 rust
row scripts/c.kit.sh 6 rust
row .githooks/pre-push 5 rust
mkdir -p "$FX/.githooks"
{ printf '#!/bin/sh\n# b — ported to the agentic-sdlc program (PRD-18).\n\n'; forward_line b; } >"$FX/scripts/b.sh"
{ printf '#!/bin/sh\n'; forward_line c.kit; } >"$FX/scripts/c.kit.sh"
{ printf '#!/bin/sh\n'; forward_line pre-push; } >"$FX/.githooks/pre-push"
check "$FX"
expect_resolved '' "the shebang, comments, blanks and the one forward line read as no sh body"
grep -q 'agentic-sdlc c-kit "\$@"' "$FX/scripts/c.kit.sh" &&
	pass "the subcommand is the stem with its dots turned into hyphens (c.kit -> c-kit)" ||
	fail "the fixture's forward does not name c-kit"

banner "R8 a-rust-library-of-function-forwards-and-assignments-passes"
fixture
row scripts/g.lib.sh 4 rust
{
	printf '#!/bin/sh\n# g.lib.sh — ported; sourced, so each function forwards (Q2).\n'
	printf "G_ERE='^R[0-9]+[.]'\n"
	printf 'G_NAME="$G_ERE/x"\n'
	printf 'G_MAX=$((6 - 1))\n'
	function_forward g.lib g_one
	function_forward g.lib g_two
} >"$FX/scripts/g.lib.sh"
check "$FX"
expect_resolved '' "function forwards and plain assignments read as no sh body"
fixture
row scripts/g.lib.sh 4 rust
{ function_forward g.lib g_one; printf 'G_NOW=$(date)\n'; } >"$FX/scripts/g.lib.sh"
check "$FX"
expect_out_is "sh-body: scripts/g.lib.sh" "an assignment that runs a command is an sh body"
fixture
row scripts/g.lib.sh 4 rust
{ function_forward g.lib g_one; printf 'g_two() {\n\techo two\n}\n'; } >"$FX/scripts/g.lib.sh"
check "$FX"
expect_out_is "sh-body: scripts/g.lib.sh" "a function with a body of its own is an sh body"
fixture
row scripts/g.lib.sh 4 rust
function_forward g.lib g_one | sed 's/agentic-sdlc g-lib g_one/agentic-sdlc g-lib g_other/' >"$FX/scripts/g.lib.sh"
check "$FX"
expect_out_is "sh-body: scripts/g.lib.sh" "a function forwarding under another function's name is an sh body"
fixture
row scripts/h.sh 4 rust
{ printf 'H=1\n'; forward_line h; } >"$FX/scripts/h.sh"
check "$FX"
expect_out_is "sh-body: scripts/h.sh" "assignment lines are a library's allowance, never a tool's"

banner "R8 an-unlisted-shipped-sh-tool-is-named"
fixture
mkdir -p "$FX/.githooks" "$FX/adapters/x/hooks"
printf '#!/bin/sh\n' >"$FX/scripts/new.sh"
printf '#!/bin/sh\n' >"$FX/.githooks/pre-commit"
printf '#!/bin/sh\n' >"$FX/adapters/x/hooks/h.sh"
printf '#!/bin/sh\n' >"$FX/bootstrap.sh"
git -C "$FX" add scripts/new.sh
check "$FX"
expect_status 1 "unlisted tools fail the check"
expect_out_is "unlisted: .githooks/pre-commit
unlisted: adapters/x/hooks/h.sh
unlisted: bootstrap.sh
unlisted: scripts/new.sh" "each unlisted tool is named, tracked or untracked, sorted, and nothing else is"
printf '.githooks/pre-commit 5 sh\nadapters/x/hooks/h.sh 5 sh\nbootstrap.sh 5 sh\nscripts/new.sh 1 sh\n' >>"$FX/$INV"
check "$FX"
expect_resolved '' "once listed, the same tree passes"

banner "R8 policy-files-templates-suites-and-ignored-files-need-no-row"
fixture
mkdir -p "$FX/tests" "$FX/worktree/w/scripts" "$FX/.agents/skills/d" "$FX/adapters/n" "$FX/out"
printf 'X=1\n' >"$FX/scripts/a.config.sh"
printf 'X=1\n' >"$FX/adapters/n/guards.config.sh.example"
printf '#!/bin/sh\n' >"$FX/.agents/skills/d/hitl-loop.template.sh"
printf '#!/bin/sh\n' >"$FX/tests/a.test.sh"
printf '#!/bin/sh\n' >"$FX/worktree/w/scripts/x.sh"
printf '#!/bin/sh\n' >"$FX/out/built.sh"
printf 'out/\n' >"$FX/.gitignore"
check "$FX"
expect_resolved '' "policy files, examples, templates, suites, worktrees and ignored files are not tools"

t_done "port-inventory"
