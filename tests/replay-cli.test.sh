#!/bin/sh
# tests/replay-cli.test.sh — the review replay's command line and its writes
# (PRD-16, T-100), beside the operator-approved tests/replay.test.sh, which
# this suite never edits and never duplicates:
#
# - a caller error — no subcommand, an unknown one, an unknown flag — exits 2
#   and writes nothing under `.replay/`;
# - a case file and the split are written atomically: the new content goes to
#   a file beside the destination and is renamed over it, so a reader that
#   holds the old file (modelled here by a hard link, which an in-place
#   rewrite would truncate and refill) still sees it whole, and no temporary
#   file is left behind.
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

banner "outside a git repository, cases exits 2 and writes nothing"
NOGIT=$(mktemp -d "$SCRATCH/nogit.XXXXXX")
t_exec sh -c 'cd "$1" && GIT_CEILING_DIRECTORIES=$2 && export GIT_CEILING_DIRECTORIES && shift 2 && sh "$@"' _ "$NOGIT" "$SCRATCH" "$REPLAY" cases
expect_status 2 "cases in a directory git does not know exits 2"
expect_err_has "not inside a git repository" "and says why"
[ -z "$(ls -A "$NOGIT")" ] && pass "and writes nothing there" || fail "it wrote: $(ls -A "$NOGIT" | tr '\n' ' ')"

banner "the fix window is the trace policy's, 30 days when it is unusable"
# A copy of the replay in a kit tree of its own, so its trace policy is the
# test's: the fixture's fix #3 lands 2 days after its culprit #2.
mkdir -p "$SCRATCH/kit/scripts"
cp "$REPLAY" "$SCRATCH/kit/scripts/replay.kit.sh"
# window <value> — run the copy's cases with that TRACE_FIX_WINDOW_DAYS, on a
# fresh .replay/; sets KIND2, #2's case kind or `none`.
window() {
	printf 'TRACE_FIX_WINDOW_DAYS=%s\n' "$1" >"$SCRATCH/kit/scripts/trace.kit.config.sh"
	rm -rf "$R/.replay"
	t_exec sh -c 'cd "$1" && shift && sh "$@"' _ "$R" "$SCRATCH/kit/scripts/replay.kit.sh" cases
	KIND2=$(grep -lx 'pr: 2' "$R"/.replay/cases/* 2>/dev/null | head -1)
	KIND2=$([ -n "$KIND2" ] && sed -n 's/^kind: //p' "$KIND2")
	KIND2=${KIND2:-none}
}
window 1
expect_status 0 "a 1-day window runs"
[ "$KIND2" = none ] && pass "and a fix 2 days after #2, outside it, makes no case of #2" ||
	fail "with a 1-day window #2 is a $KIND2 case"
window abc
expect_status 0 "an unusable window runs"
expect_err_has "the 30-day fix window holds" "and warns that 30 days holds"
[ "$KIND2" = defect ] && pass "and with 30 days the fix 2 days after #2 makes #2 a defect case" ||
	fail "with the fallback window #2 is a $KIND2 case"
window 0
expect_err_has "the 30-day fix window holds" "a 0-day window is unusable too, and warns"
[ "$KIND2" = defect ] && pass "and falls back to 30 days" || fail "with a 0-day window #2 is a $KIND2 case"
rm -rf "$R/.replay"

banner "a case file and the split are replaced atomically, never rewritten in place"
cases cases
expect_status 0 "cases exits 0 on the fixture"
CASE=$(grep -lx 'pr: 2' "$R"/.replay/cases/* 2>/dev/null | head -1)
if [ -z "$CASE" ] || [ ! -f "$R/.replay/split" ]; then
	fail "the first run wrote no case for #2 or no split"
else
	printf 'stale\n' >"$CASE"
	ln "$CASE" "$SCRATCH/held-case"
	printf 'test 999\n' >"$R/.replay/split"
	ln "$R/.replay/split" "$SCRATCH/held-split"
	cases cases --refreeze
	expect_status 0 "a second run, refreezing, exits 0"
	grep -qx 'kind: defect' "$CASE" && pass "the stale case file is rewritten with #2's case" ||
		fail "the case file for #2 now reads: $(tr '\n' ' ' <"$CASE")"
	[ "$(cat "$SCRATCH/held-case")" = stale ] &&
		pass "a reader holding the old case file still sees it whole — the new one was renamed over it" ||
		fail "the old case file was rewritten in place: a holder now reads '$(tr '\n' ' ' <"$SCRATCH/held-case")'"
	if [ -f "$R/.replay/split" ] && ! grep -q '^test 999$' "$R/.replay/split"; then
		pass "the stale split is rewritten"
	else
		fail "the split is missing or still reads the stale 'test 999'"
	fi
	[ "$(cat "$SCRATCH/held-split")" = 'test 999' ] &&
		pass "a reader holding the old split still sees it whole" ||
		fail "the old split was rewritten in place: a holder now reads '$(tr '\n' ' ' <"$SCRATCH/held-split")'"
	_left=$(find "$R/.replay" -name '*.new')
	[ -z "$_left" ] && pass "no temporary file is left beside a destination" || fail "left behind: $_left"
fi

banner "a history that cannot be read touches no case file"
# A git that refuses `log` and runs every other command as the real one.
mkdir -p "$SCRATCH/bin"
printf '#!/bin/sh\n[ "$1" = log ] && { echo "fatal: the stub refuses log" >&2; exit 128; }\nexec %s "$@"\n' "$(command -v git)" >"$SCRATCH/bin/git"
chmod +x "$SCRATCH/bin/git"
_before=$(ls "$R/.replay/cases" | sort | tr '\n' ' ')
t_exec sh -c 'cd "$1" && PATH="$2:$PATH" && shift 2 && sh "$@"' _ "$R" "$SCRATCH/bin" "$REPLAY" cases
expect_status 2 "a failed history read exits 2"
expect_err_has "history" "and says the history could not be read"
_after=$(ls "$R/.replay/cases" | sort | tr '\n' ' ')
[ -n "$_before" ] && [ "$_before" = "$_after" ] && pass "and every existing case file is kept ($_after)" ||
	fail "the case files were '$_before' before and are '$_after' after"

banner "a per-fix git read that fails touches no case file"
# A git that refuses any command carrying the word in $STUB_FAIL, and runs
# every other as the real one.
mkdir -p "$SCRATCH/bin2"
{
	echo '#!/bin/sh'
	echo 'for _a in "$@"; do [ "$_a" = "$STUB_FAIL" ] && { echo "fatal: the stub refuses $STUB_FAIL" >&2; exit 128; }; done'
	echo "exec $(command -v git) \"\$@\""
} >"$SCRATCH/bin2/git"
chmod +x "$SCRATCH/bin2/git"
for _cmd in diff blame rev-list; do
	_before=$(ls "$R/.replay/cases" | sort | tr '\n' ' ')
	t_exec sh -c 'cd "$1" && PATH="$2:$PATH" && STUB_FAIL=$3 && export STUB_FAIL && shift 3 && sh "$@"' _ "$R" "$SCRATCH/bin2" "$_cmd" "$REPLAY" cases
	expect_status 2 "a failed git $_cmd exits 2"
	expect_err_has "history" "and says the history could not be read"
	_after=$(ls "$R/.replay/cases" | sort | tr '\n' ' ')
	[ -n "$_before" ] && [ "$_before" = "$_after" ] && pass "and every existing case file is kept" ||
		fail "the case files were '$_before' before and are '$_after' after a failed git $_cmd"
done

banner "a file that cannot be written fails the run, never reads as unchanged"
if [ "$(id -u)" = 0 ]; then
	skip "running as root: a read-only directory refuses no write"
else
	printf 'stale\n' >"$CASE"
	chmod 555 "$R/.replay/cases"
	cases cases
	chmod 755 "$R/.replay/cases"
	expect_status 2 "a case file that cannot be written exits 2"
	expect_err_has "could not be written" "and names the failure on stderr"
	[ "$(cat "$CASE")" = stale ] && pass "and the case file is left as it was" ||
		fail "the case file now reads '$(tr '\n' ' ' <"$CASE")'"
fi

t_done "replay-cli"
