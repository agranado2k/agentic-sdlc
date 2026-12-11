#!/bin/sh
# tests/install-edges.test.sh — install.sh's refusals the approved suite does
# not reach (T-108; tests/install.test.sh holds R6 to R11).
#
# Each case answers `yes`. The refusals must still install nothing:
#
# - a SHA256SUMS that carries no line for the platform's file — an unlisted
#   file is unchecked, never trusted;
# - a newest-release query that fails (offline) — no release, no question;
# - a file the release does not hold (a 404) — no partial download kept;
# - a release that holds no SHA256SUMS — a file with nothing to check it
#   against is never installed;
# - a machine with neither sha256sum nor shasum — a file nothing can check is
#   never installed, and install.sh says which tools it looked for.
#
# And one SHA256SUMS whose hex is upper-case still verifies: install.sh
# compares the hex case-blind, so the file installs.
#
# And one install that succeeds hands back bootstrap's own exit: a program
# whose bootstrap fails makes install.sh fail with the same status.
#
# `curl`, `wget` and `uname` on PATH are tests/lib.sh's t_install_stubs, the
# ones tests/install.test.sh runs on — curl serving a scratch directory, or
# failing every URL under STUB_OFFLINE=1; no case reaches the network, and none
# needs the program built: the refusals stop before the install, and the one
# install runs a stand-in program that only logs its arguments and exits 7.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/install-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

INSTALL="$ROOT/install.sh"
TAG=v9.9.9
STUBS="$SCRATCH/stubs"
# uname (answering Linux x86_64 here), wget and curl: tests/lib.sh's
# t_install_stubs, the stand-ins tests/install.test.sh runs on.
t_install_stubs "$STUBS"

# run_case <name> <release-dir> [offline] — install.sh answered yes, from an
# empty repository, HOME and TMPDIR under the case. PATH is the stubs ahead of
# the caller's, or CASE_PATH when a case sets it.
run_case() {
	CASE="$SCRATCH/case-$1"
	mkdir -p "$CASE/home" "$CASE/tmp" "$CASE/repo"
	git -C "$CASE/repo" init -q
	LOG="$CASE/stub.log"
	: >"$LOG"
	printf 'yes\n' >"$CASE/answer"
	t_exec sh -c 'cd "$1" && HOME="$2" TMPDIR="$3" PATH="$4" STUB_LOG="$5" STUB_RELEASE="$6" STUB_TAG="$7" STUB_OFFLINE="$8" STUB_UNAME_S=Linux STUB_UNAME_M=x86_64 sh "$9" --no-dogfood <"${10}"' \
		_ "$CASE/repo" "$CASE/home" "$CASE/tmp" "${CASE_PATH:-$STUBS:$PATH}" "$LOG" "$2" "$TAG" "${3:-0}" "$INSTALL" "$CASE/answer"
}

# installed_nothing <label> — non-zero, no program, no download left behind.
installed_nothing() {
	[ "$T_STATUS" != 0 ] && pass "$1 — install.sh exits non-zero ($T_STATUS)" ||
		fail "$1 — install.sh exits 0"
	[ -e "$CASE/home/.local/bin/agentic-sdlc" ] && fail "$1 — a program was installed" ||
		pass "$1 — nothing installed"
	left=$(find "$CASE/tmp" "$CASE/repo" -name 'agentic-sdlc-*' 2>/dev/null)
	[ -z "$left" ] && pass "$1 — no download left under tmp or the repository" ||
		fail "$1 — a download is left behind: $left"
	[ -e "$CASE/repo/AGENTS.md" ] && fail "$1 — the repository was bootstrapped" ||
		pass "$1 — the repository holds no kit"
}

banner "A SHA256SUMS with no line for the file"
REL="$SCRATCH/release-unlisted"
mkdir -p "$REL"
printf '#!/bin/sh\nexit 0\n' >"$REL/agentic-sdlc-linux-x86_64"
printf '%s  agentic-sdlc-macos-aarch64\n' \
	0000000000000000000000000000000000000000000000000000000000000000 >"$REL/SHA256SUMS"
run_case unlisted "$REL"
installed_nothing "unlisted file"
expect_said 'the checksum of agentic-sdlc-linux-x86_64 does not match its line in SHA256SUMS' \
	"unlisted file — install.sh refuses the file it could not check"

banner "The newest-release query fails"
run_case offline "$REL" 1
installed_nothing "offline"
expect_unsaid 'Answer yes' "offline — install.sh asks nothing it cannot say a release for"
grep -q '^fetched ' "$LOG" && fail "offline — a file was fetched" || pass "offline — no file fetched"

banner "The release does not hold the platform's file"
EMPTY="$SCRATCH/release-empty"
mkdir -p "$EMPTY"
cp "$REL/SHA256SUMS" "$EMPTY/SHA256SUMS"
run_case missing "$EMPTY"
installed_nothing "missing file"
expect_said 'could not download agentic-sdlc-linux-x86_64' \
	"missing file — install.sh refuses the file it could not download"

banner "The release holds no SHA256SUMS"
NOSUMS="$SCRATCH/release-nosums"
mkdir -p "$NOSUMS"
cp "$REL/agentic-sdlc-linux-x86_64" "$NOSUMS/"
run_case nosums "$NOSUMS"
installed_nothing "no SHA256SUMS"
expect_said 'could not download SHA256SUMS' \
	"no SHA256SUMS — install.sh refuses the file it has nothing to check against"

banner "No sha256sum and no shasum on PATH"
# A PATH of the stubs and one directory linking only the tools install.sh and
# the stubs call — neither checksum tool among them.
NOSUM_BIN="$SCRATCH/nosum-bin"
mkdir -p "$NOSUM_BIN"
for tool in sh sed head cut tr mkdir mktemp rm chmod mv cat; do
	real=$(command -v "$tool") || { fail "no $tool on this machine's PATH"; continue; }
	ln -s "$real" "$NOSUM_BIN/$tool"
done
LISTED="$SCRATCH/release-listed"
mkdir -p "$LISTED"
cp "$REL/agentic-sdlc-linux-x86_64" "$LISTED/"
sum=$(cd "$LISTED" && { sha256sum agentic-sdlc-linux-x86_64 2>/dev/null || shasum -a 256 agentic-sdlc-linux-x86_64; } | cut -d' ' -f1)
printf '%s  agentic-sdlc-linux-x86_64\n' "$sum" >"$LISTED/SHA256SUMS"
CASE_PATH="$STUBS:$NOSUM_BIN" run_case nosumtool "$LISTED"
installed_nothing "no checksum tool"
expect_said 'no sha256sum or shasum to check agentic-sdlc-linux-x86_64 with' \
	"no checksum tool — install.sh refuses the file it has no tool to check"

banner "A SHA256SUMS whose hex is upper-case"
UPPER="$SCRATCH/release-upper"
mkdir -p "$UPPER"
printf '#!/bin/sh\necho "program $*" >>"$STUB_LOG"\nexit 0\n' >"$UPPER/agentic-sdlc-linux-x86_64"
sum=$(cd "$UPPER" && { sha256sum agentic-sdlc-linux-x86_64 2>/dev/null || shasum -a 256 agentic-sdlc-linux-x86_64; } | cut -d' ' -f1)
printf '%s  agentic-sdlc-linux-x86_64\n' "$(printf '%s' "$sum" | tr 'a-f' 'A-F')" >"$UPPER/SHA256SUMS"
grep -q '[A-F]' "$UPPER/SHA256SUMS" || fail "upper-case hex — the fixture's SHA256SUMS holds no upper-case digit"
run_case upper "$UPPER"
[ "$T_STATUS" = 0 ] && pass "upper-case hex — install.sh exits 0" ||
	fail "upper-case hex — install.sh exits $T_STATUS: $T_ERR"
[ -x "$CASE/home/.local/bin/agentic-sdlc" ] && pass "upper-case hex — the program was installed" ||
	fail "upper-case hex — no program installed"
expect_unsaid 'does not match' "upper-case hex — install.sh reports no mismatch"

banner "bootstrap fails after the install"
FAILING="$SCRATCH/release-failing"
mkdir -p "$FAILING"
printf '#!/bin/sh\necho "program $*" >>"$STUB_LOG"\nexit 7\n' >"$FAILING/agentic-sdlc-linux-x86_64"
sum=$(cd "$FAILING" && { sha256sum agentic-sdlc-linux-x86_64 2>/dev/null || shasum -a 256 agentic-sdlc-linux-x86_64; } | cut -d' ' -f1)
printf '%s  agentic-sdlc-linux-x86_64\n' "$sum" >"$FAILING/SHA256SUMS"
run_case failing "$FAILING"
[ -x "$CASE/home/.local/bin/agentic-sdlc" ] && pass "failing bootstrap — the program was installed" ||
	fail "failing bootstrap — no program installed"
grep -qx 'program bootstrap --no-dogfood' "$LOG" && pass "failing bootstrap — the program ran bootstrap with install.sh's arguments" ||
	fail "failing bootstrap — the program never ran 'bootstrap --no-dogfood'"
[ "$T_STATUS" = 7 ] && pass "failing bootstrap — install.sh exits with bootstrap's status (7)" ||
	fail "failing bootstrap — install.sh exits $T_STATUS, not bootstrap's 7"

t_done "install.sh's edges"
