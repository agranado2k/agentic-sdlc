#!/bin/sh
# tests/tag-history.test.sh — a program built from a tag alone says plainly
# that it carries no history to migrate from (T-213, the kit's ADR-0059).
#
# `cargo install --git <the kit> --tag <v>` checks out that one tag and no
# other, so the build script finds no older release tag and the program
# carries its own release's shared layer only. The kit's ADR-0059 takes the answer
# "the program says it": asked to migrate a project from a release it does
# not carry, `agentic-sdlc update --migrate` refuses, naming the release tag
# its build lacked and the program that does carry it, and changes nothing.
#
# THE FIXTURE KIT. This tree, copied (tests/lib.sh's t_kit_tree) into a git
# repository of its own and committed twice, each commit tagged:
#
#   v999.0.0 (N)   VERSION's shared-layer line set to 999.0.0
#   v999.1.0 (N+1) a line appended to constitution/shared-invariants.md
#
# The program is built the way a person builds it from source: cargo install
# --git file://<the fixture> --tag v999.1.0, with a CARGO_HOME of the suite's
# own. The checkout cargo builds in holds that tag alone.
#
# THE PROJECT stands at N: a git repository on main holding N's VERSION and
# every file N's `files:` list names, verbatim. No case reaches the network:
# the release feed is off (tests/lib.sh sets AGENTIC_SDLC_FEED=off) and the
# fixture is a local repository.
#
# No cargo, or a failed build, FAILS every test naming why — never a skip.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/tag-history.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

N='999.0.0'
N1='999.1.0'
FILE1='constitution/shared-invariants.md'

# --- the fixture kit and its two tags -----------------------------------------
KIT="$SCRATCH/kit"
t_kit_tree "$ROOT" "$KIT"
t_git_identity "$KIT" "Kit Fixture" "kit@example.invalid"
release_commit() {
	sed "s/^shared-layer: .*/shared-layer: $1/" "$KIT/VERSION" >"$SCRATCH/VERSION.tmp" &&
		mv "$SCRATCH/VERSION.tmp" "$KIT/VERSION"
	[ "$#" -lt 2 ] || printf '\nTAGGED-%s: a line of the release.\n' "$1" >>"$KIT/$2"
	git -C "$KIT" add -A >/dev/null
	git -C "$KIT" commit -q -m "release: v$1"
	git -C "$KIT" tag "v$1"
}
release_commit "$N"
release_commit "$N1" "$FILE1"

# --- the program, built from the tag alone ------------------------------------
banner "A program built with cargo install --tag carries one release"
PROG=''
if ! command -v cargo >/dev/null 2>&1; then
	BUILD_WHY='cargo is not on PATH, so this suite cannot cargo install the program'
	fail "$BUILD_WHY"
else
	CARGO_HOME="$SCRATCH/cargo-home" CARGO_TARGET_DIR="$SCRATCH/target" \
		cargo install --quiet --git "file://$KIT" --tag "v$N1" --root "$SCRATCH/install" agentic-sdlc \
		>"$SCRATCH/install.log" 2>&1
	rc=$?
	if [ "$rc" = 0 ] && [ -x "$SCRATCH/install/bin/agentic-sdlc" ]; then
		PROG="$SCRATCH/install/bin/agentic-sdlc"
		pass "cargo install --git <fixture> --tag v$N1 installs agentic-sdlc"
	else
		BUILD_WHY="cargo install --tag v$N1 exited $rc"
		fail "$BUILD_WHY"
		tail -15 "$SCRATCH/install.log" | sed 's/^/        | /'
	fi
fi
if [ -n "$PROG" ]; then
	expect_exit 0 "the installed program's version exits 0" -- "$PROG" version
	expect_out_has "agentic-sdlc $N1" "the installed program reports v$N1, its tag's release"
fi

# --- the project at N ---------------------------------------------------------
PROJECT="$SCRATCH/project"
mkdir -p "$PROJECT"
t_git_identity "$PROJECT" "Tag Suite" "tag@example.invalid"
git -C "$KIT" show "v$N:VERSION" >"$PROJECT/VERSION"
# shellcheck disable=SC1091 # this tree's own manifest grammar
(. "$ROOT/scripts/manifest.lib.sh" && manifest_section files <"$PROJECT/VERSION") >"$SCRATCH/files.list"
while IFS= read -r f; do
	mkdir -p "$PROJECT/$(dirname "$f")"
	git -C "$KIT" show "v$N:$f" >"$PROJECT/$f"
done <"$SCRATCH/files.list"
git -C "$PROJECT" add -A >/dev/null
git -c core.hooksPath=/dev/null -C "$PROJECT" commit -q -m 'chore: the project at the kit release'
BASE=$(git -C "$PROJECT" rev-parse HEAD)

# --- the refusal --------------------------------------------------------------
banner "Asked to migrate from a release it does not carry, it says so and changes nothing"
if [ -z "$PROG" ]; then
	fail "no program to run: ${BUILD_WHY:-the build failed}"
else
	t_exec sh -c 'cd "$1" && exec "$2" update --migrate' _ "$PROJECT" "$PROG"
	[ "$T_STATUS" != 0 ] &&
		pass "update --migrate from v$N exits non-zero ($T_STATUS)" ||
		fail "update --migrate from v$N exited 0 — it migrated without the history"
	expect_err_has "no tag v$N" "it names the missing history: the checkout it was built from held no tag v$N"
	expect_err_has "cargo install" "it says why: a program cargo install builds at a tag carries that tag alone"
	expect_err_has "install.sh" "it names the program that does carry the history: install.sh's ready-built one"
	expect_err_has "nothing changed" "it says nothing changed"
	[ "$(git -C "$PROJECT" rev-parse HEAD)" = "$BASE" ] &&
		[ -z "$(git -C "$PROJECT" status --porcelain)" ] &&
		! git -C "$PROJECT" rev-parse -q --verify "refs/heads/kit-update/v$N1" >/dev/null &&
		pass "the project is untouched: no branch, no commit, no edit" ||
		fail "the project changed"
fi

t_done "a program built from a tag alone"
