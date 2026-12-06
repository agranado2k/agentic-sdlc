#!/bin/sh
# tests/replay-cli.test.sh — the review replay's command line and its writes
# (PRD-16, T-100), beside the operator-approved tests/replay.test.sh, which
# this suite never edits and never duplicates:
#
# - a caller error — no subcommand, an unknown one, an unknown flag — exits 2
#   and writes nothing under `.replay/`.
#
# Usage: sh tests/replay-cli.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
REPLAY="$KIT/scripts/replay.kit.sh"

# shellcheck source=./lib.sh
. "$KIT/tests/lib.sh"
t_init

NOW_S=$(date +%s)

# at <days ago> — date every commit and merge that follows that many days back.
at() {
	_at=$((NOW_S - $1 * 86400))
	GIT_AUTHOR_DATE="@$_at +0000"
	GIT_COMMITTER_DATE="@$_at +0000"
	export GIT_AUTHOR_DATE GIT_COMMITTER_DATE
}
# pr <days ago> <number> <title> <path> <lines…> — one PR whose one commit
# writes that file, landed on main as a GitHub-style merge that day.
pr() {
	_d=$1 _n=$2 _t=$3 _p=$4
	shift 4
	at "$_d"
	git -C "$R" checkout -q -b "b$_n" main
	mkdir -p "$(dirname "$R/$_p")"
	printf '%s\n' "$@" >"$R/$_p"
	git -C "$R" add -A
	git -C "$R" commit -q -m "$_t"
	git -C "$R" checkout -q main
	git -C "$R" merge -q --no-ff "b$_n" -m "Merge pull request #$_n from fixture/b$_n" -m "$_t"
}
# cases [args…] — the command under test, run from the fixture's root.
cases() { t_exec sh -c 'cd "$1" && shift && sh "$@"' _ "$R" "$REPLAY" "$@"; }

# The fixture: an old untouched PR (a control), a culprit and its fix
# inside the window (a defect).
t_repo
R=$REPO
pr 400 1 'feat(docs): an old page' docs/u.md u1 u2
pr 10 2 'feat(a): add a' src/a.sh a1 a2 a3
pr 8 3 'fix(a): rewrite a line of a' src/a.sh a1 A2 a3

banner "a caller error exits 2 and writes nothing"
cases
expect_status 2 "no subcommand exits 2"
cases bogus
expect_status 2 "an unknown subcommand exits 2"
expect_err_has "usage:" "and prints the usage"
cases cases --bogus
expect_status 2 "an unknown flag to cases exits 2"
[ ! -e "$R/.replay" ] && pass "and none of them wrote .replay/" || fail "a caller error wrote $(ls -R "$R/.replay" | tr '\n' ' ')"

t_done "replay-cli"
