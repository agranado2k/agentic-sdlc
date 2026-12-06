#!/bin/sh
# tests/replay.test.sh — the review replay's `cases` step (PRD-16, T-100):
# `sh scripts/replay.kit.sh cases`, run in a repository, builds the replay's
# cases from that repository's merge history.
#
# The acceptance tests T-100's build must turn green unedited, one banner per
# requirement the ticket covers (replay/R1 to R7, R25). Each drives the replay
# only through its seam: the command, run with the fixture repository as its
# working directory, its stdout, its exit status, and the files it leaves
# under `.replay/` at that repository's root checkout.
#
# The files, as these tests read them (the format the build must write):
#
#   .replay/cases/<any name>   one file per case, `<field>: <value>` lines:
#       kind: defect | control
#       pr: <number>                      the case's PR, digits only
#       reviewed: <40-hex sha>            the merge's second parent
#       base: <40-hex sha>                the merge's first parent
#       merged: <YYYY-MM-DD>[...]         the merge commit's date, UTC
#     and, on a defect case, its answer key:
#       key-fix: <number> <subject>       the repairing PR and its title
#       key: <path> <start>[-<end>]       one line per range of the case's
#                                         lines the repairing landing touched
#   .replay/split              one `<set> <pr>` line per case, <set> being
#                              `test` or `tuning`; its existence is the freeze
#
# Every other line or file the build writes is its own business.
#
# The fixture is a REAL repository of GitHub-style merge commits ("Merge pull
# request #N from …", the PR title on the message's third line), each dated
# in days before now so the fix window (the trace policy's, 30 days unless
# it says otherwise) falls the same way on any day the suite runs. Every gap
# that matters is far from the window's edge: a fix 2 days after its culprit
# is inside it, one 100 days after is outside it, and a PR 400 days old is
# older than it.
#
# Usage: sh tests/replay.test.sh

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
# put <path> <lines…> — write the file in $R, one argument per line.
put() {
	_pu=$1
	shift
	mkdir -p "$(dirname "$R/$_pu")"
	printf '%s\n' "$@" >"$R/$_pu"
}
# branch <name> — a PR branch off main's tip.
branch() { git -C "$R" checkout -q -b "$1" main; }
# work <message> — commit the tree on the current branch.
work() {
	git -C "$R" add -A
	git -C "$R" commit -q -m "$1"
}
# merge <branch> <number> <title> — land the branch on main as a GitHub-style
# merge commit; sets M to the merge's sha.
merge() {
	git -C "$R" checkout -q main
	git -C "$R" merge -q --no-ff "$1" -m "Merge pull request #$2 from fixture/$1" -m "$3"
	M=$(git -C "$R" rev-parse HEAD)
}
# pr <days ago> <number> <title> <path> <lines…> — one PR whose one commit
# writes that file, merged that day; sets M.
pr() {
	_pr_d=$1 _pr_n=$2 _pr_t=$3
	shift 3
	at "$_pr_d"
	branch "b$_pr_n"
	put "$@"
	work "$_pr_t"
	merge "b$_pr_n" "$_pr_n" "$_pr_t"
}
# fixture — a fresh repository with a seed commit on main, 900 days back; sets R.
fixture() {
	t_repo
	R=$REPO
	at 900
	put README.md seed
	work 'chore: seed'
}
# cases [args…] — the command under test, run from the fixture's root.
cases() { t_exec sh -c 'cd "$1" && shift && sh "$@"' _ "$R" "$REPLAY" cases "$@"; }

# case_of <pr> — the case file for that PR, or nothing.
case_of() { grep -lx "pr: $1" "$R"/.replay/cases/* 2>/dev/null | head -1; }
# field <pr> <field> — that field's values in the PR's case, one per line.
field() {
	_cf=$(case_of "$1")
	[ -n "$_cf" ] && sed -n "s/^$2: //p" "$_cf"
}
# kind_of <pr> — defect, control, or `none` when the PR has no case.
kind_of() {
	_k=$(field "$1" kind)
	printf '%s\n' "${_k:-none}"
}
# prs_of <kind> — the PRs with a case of that kind, sorted.
prs_of() {
	for _f in "$R"/.replay/cases/*; do
		[ -f "$_f" ] || continue
		grep -qx "kind: $1" "$_f" && sed -n 's/^pr: //p' "$_f"
	done | sort -n | tr '\n' ' '
}
# key_lines <pr> <path> — every line number the PR's answer key names in that
# file, expanded from its ranges, sorted, space-separated.
key_lines() {
	field "$1" key | awk -v p="$2" '$1 == p {
		n = split($2, r, "-"); lo = r[1]; hi = (n > 1 ? r[2] : r[1])
		for (i = lo; i <= hi; i++) print i
	}' | sort -n | tr '\n' ' '
}
# set_of <set> — the PRs the split places in that set, sorted.
set_of() { awk -v s="$1" '$1 == s { print $2 }' "$R/.replay/split" 2>/dev/null | sort -n | tr '\n' ' '; }
# day_of <sha> — the commit's date, UTC, as YYYY-MM-DD.
day_of() { TZ=UTC git -C "$R" log -1 --date=format-local:%Y-%m-%d --format=%cd "$1"; }

# ---------------------------------------------------------------------------
# Fixture A — the ticket's: a culprit PR, a later fix rewriting two of its
# lines, an ambiguous fix, and an untouched old PR.
# ---------------------------------------------------------------------------
fixture
pr 400 1 'feat(docs): an old page nobody fixed' docs/u.md u1 u2 u3
at 10
branch b2
put src/a.sh a1 a2 a3 a4 a5
put src/c.sh c1 c2
work 'feat(a): add a and c'
merge b2 2 'feat(a): add a and c'
A_CULPRIT=$M
pr 8 3 'fix(a): rewrite two lines of a' src/a.sh a1 A2 A3 a4 a5
pr 7 4 'feat(b): add b' src/b.sh b1 b2 b3
pr 6 5 'feat(b): extend b' src/b.sh b1 b2 b3 b4 b5 b6
pr 5 6 'fix(b): repair the seam of b' src/b.sh b1 b2 B3 B4 b5 b6
A=$R

cases
A_STATUS=$T_STATUS A_OUT=$T_OUT A_ERR=$T_ERR

# Fixture B — the window's two sides, and a revert.
fixture
pr 300 7 'feat(w): add w' src/w.sh w1 w2 w3
pr 200 8 'fix(w): rewrite a line of w, long after' src/w.sh w1 W2 w3
pr 20 10 'feat(v): add v' src/v.sh v1 v2
at 18
branch b11
git -C "$R" rm -q src/v.sh
work 'revert: drop the v script'
merge b11 11 'revert: drop the v script'
B=$R

cases
B_STATUS=$T_STATUS B_ERR=$T_ERR

banner "replay/R1: a fix landing inside the fix window makes a defect case of the PR it blames"
R=$A
[ "$A_STATUS" = 0 ] && pass "cases exits 0 on fixture A" || fail "cases exited $A_STATUS on fixture A: $A_ERR"
[ "$(kind_of 2)" = defect ] && pass "the culprit #2, whose lines fix #3 rewrote, is a defect case" ||
	fail "no defect case for the culprit #2 (got: $(kind_of 2))"
[ "$(prs_of defect)" = "2 " ] && pass "and it is fixture A's only defect case" ||
	fail "fixture A's defect cases are '$(prs_of defect)', expected '2 '"
[ "$(field 2 reviewed)" = "$(git -C "$R" rev-parse "$A_CULPRIT^2")" ] &&
	pass "its reviewed commit is the merge's second parent" ||
	fail "reviewed is '$(field 2 reviewed)', expected $(git -C "$R" rev-parse "$A_CULPRIT^2")"
[ "$(field 2 base)" = "$(git -C "$R" rev-parse "$A_CULPRIT^1")" ] &&
	pass "its base is the merge's first parent" ||
	fail "base is '$(field 2 base)', expected $(git -C "$R" rev-parse "$A_CULPRIT^1")"
case "$(field 2 merged)" in
"$(day_of "$A_CULPRIT")"*) pass "its merge date is the merge commit's day" ;;
*) fail "merged is '$(field 2 merged)', expected it to start $(day_of "$A_CULPRIT")" ;;
esac
R=$B
[ "$B_STATUS" = 0 ] && pass "cases exits 0 on fixture B" || fail "cases exited $B_STATUS on fixture B: $B_ERR"
[ "$(kind_of 10)" = defect ] && pass "a revert landing inside the window makes a defect case of #10, whose lines it removed" ||
	fail "no defect case for #10, whose lines revert #11 removed (got: $(kind_of 10))"
[ "$(kind_of 7)" = none ] && pass "a fix 100 days after #7, outside the window, gives #7 no case" ||
	fail "#7, fixed only outside the window, got a $(kind_of 7) case"

banner "replay/R2: the answer key names the repaired lines and the repairing PR"
R=$A
[ "$(key_lines 2 src/a.sh)" = "2 3 " ] && pass "the key names src/a.sh lines 2 and 3, the two fix #3 rewrote" ||
	fail "the key names src/a.sh lines '$(key_lines 2 src/a.sh)', expected '2 3 '"
[ "$(field 2 key | awk '{ print $1 }' | sort -u | tr '\n' ' ')" = "src/a.sh " ] &&
	pass "and no other file — src/c.sh, which #2 also added, is not in it" ||
	fail "the key names files '$(field 2 key | awk '{ print $1 }' | sort -u | tr '\n' ' ')', expected src/a.sh only"
printf '%s\n' "$(field 2 key-fix)" | grep -qxE '#?3 fix\(a\): rewrite two lines of a' &&
	pass "the key names the repairing PR #3 and its subject" ||
	fail "key-fix is '$(field 2 key-fix)', expected '3 fix(a): rewrite two lines of a'"
R=$B
[ "$(key_lines 10 src/v.sh)" = "1 2 " ] && pass "a revert's key names every line it removed: src/v.sh 1 and 2" ||
	fail "#10's key names src/v.sh lines '$(key_lines 10 src/v.sh)', expected '1 2 '"
printf '%s\n' "$(field 10 key-fix)" | grep -qxE '#?11 revert: drop the v script' &&
	pass "and the reverting PR #11 and its subject" ||
	fail "#10's key-fix is '$(field 10 key-fix)', expected '11 revert: drop the v script'"

banner "replay/R3: an old PR no later fix or revert touched is a control case"
R=$A
[ "$(kind_of 1)" = control ] && pass "#1, 400 days old and never repaired, is a control case" ||
	fail "#1 has no control case (got: $(kind_of 1))"
[ "$(prs_of control)" = "1 " ] && pass "and it is fixture A's only control case" ||
	fail "fixture A's control cases are '$(prs_of control)', expected '1 '"
[ "$(field 1 reviewed)" = "$(git -C "$R" rev-parse "b1")" ] && pass "its reviewed commit is its merge's second parent" ||
	fail "#1's reviewed is '$(field 1 reviewed)', expected $(git -C "$R" rev-parse b1)"
[ -z "$(field 1 key)$(field 1 key-fix)" ] && pass "and it carries no answer key" ||
	fail "control #1 carries an answer key: $(field 1 key) $(field 1 key-fix)"
R=$B
[ "$(kind_of 7)" != control ] && pass "#7, old but touched by a later fix, is no control" ||
	fail "#7, whose line fix #8 rewrote, is a control case"

banner "replay/R4: a fix whose lines blame to two PRs is set aside, naming it"
R=$A
_sa=$(printf '%s\n' "$A_OUT" | grep '^set-aside:')
[ "$(printf '%s\n' "$_sa" | grep -c .)" = 1 ] && pass "cases prints one set-aside: line" ||
	fail "expected one set-aside: line, got: $_sa"
printf '%s\n' "$_sa" | grep -qE '(^|[^0-9])6([^0-9]|$)' && pass "it names the repairing PR #6" ||
	fail "the set-aside: line does not name #6: $_sa"
[ "$(printf '%s\n' "$_sa" | sed 's/^set-aside:[[:space:]]*#\{0,1\}6[[:space:]]*//' | tr -d '[:space:][:punct:]')" != "" ] &&
	pass "and gives a reason after it" || fail "the set-aside: line gives no reason: $_sa"
[ "$(kind_of 4)$(kind_of 5)" = nonenone ] && pass "neither #4 nor #5, the PRs its lines blame to, gets a case" ||
	fail "#4 got a $(kind_of 4) case and #5 a $(kind_of 5) case, expected none"

# ---------------------------------------------------------------------------
# Fixture C — nine old, untouched PRs merged in an order their numbers do not
# follow, so a split by number and a split by date disagree.
# ---------------------------------------------------------------------------
fixture
_d=600
for _n in 15 11 18 12 19 13 16 14 17; do
	pr "$_d" "$_n" "feat(c): page $_n" "docs/c$_n.md" "c$_n"
	_d=$((_d - 10))
done
C=$R

banner "replay/R5: with no frozen split, the newest third by merge date is the test set"
R=$C
cases
expect_status 0 "cases exits 0 on fixture C"
[ "$(prs_of control)" = "11 12 13 14 15 16 17 18 19 " ] && pass "all nine old PRs are cases" ||
	fail "fixture C's control cases are '$(prs_of control)'"
assert_file "$R/.replay/split"
[ "$(set_of test)" = "14 16 17 " ] && pass "the test set is the three merged last: #16, #14, #17" ||
	fail "the test set is '$(set_of test)', expected '14 16 17 '"
[ "$(set_of tuning)" = "11 12 13 15 18 19 " ] && pass "the other six are the tuning set" ||
	fail "the tuning set is '$(set_of tuning)', expected '11 12 13 15 18 19 '"

banner "replay/R6: a frozen split takes new cases into tuning, and only --refreeze moves the test set"
R=$C
_d=400
for _n in 21 22 23 24 25 26; do
	pr "$_d" "$_n" "feat(c): later page $_n" "docs/c$_n.md" "c$_n"
	_d=$((_d - 10))
done
cases
expect_status 0 "cases exits 0 once six newer PRs landed"
[ "$(set_of test)" = "14 16 17 " ] && pass "the test set is unchanged, though six newer cases exist" ||
	fail "the frozen test set moved to '$(set_of test)'"
[ "$(set_of tuning)" = "11 12 13 15 18 19 21 22 23 24 25 26 " ] && pass "the six new cases joined the tuning set" ||
	fail "the tuning set is '$(set_of tuning)', expected the old six and #21 to #26"
cases --refreeze
expect_status 0 "cases --refreeze exits 0"
[ "$(set_of test)" = "22 23 24 25 26 " ] && pass "--refreeze makes the newest third of fifteen, #22 to #26, the test set" ||
	fail "after --refreeze the test set is '$(set_of test)', expected '22 23 24 25 26 '"
printf '%s\n' "$T_OUT" | grep -qE '(^|[^0-9])3([^0-9]+|[^0-9].*[^0-9])5([^0-9]|$)' &&
	pass "and prints the old test set size, 3, then the new, 5" ||
	fail "--refreeze did not print the sizes 3 then 5 on one line: $T_OUT"

banner "replay/R7: a second run on an unchanged history writes nothing"
R=$A
[ -n "$(prs_of defect)" ] && pass "the first run on fixture A wrote cases, so the second has something to leave alone" ||
	fail "the first run on fixture A wrote no case — the claims below would hold of nothing"
_before=$(cd "$R" && find .replay -print 2>/dev/null | sort)
_marker="$SCRATCH/r7.marker"
touch "$_marker"
sleep 1
cases
expect_status 0 "cases exits 0 the second time"
_newer=$(cd "$R" && find .replay -newer "$_marker" -print 2>/dev/null)
[ -z "$_newer" ] && pass "nothing under .replay/ was written" || fail "the second run wrote: $(printf '%s' "$_newer" | tr '\n' ' ')"
[ "$(cd "$R" && find .replay -print 2>/dev/null | sort)" = "$_before" ] && pass "and nothing under it was added or removed" ||
	fail "the second run changed the files under .replay/"

banner "replay/R25: bootstrap strips the replay, and no file a consumer receives names it"
[ -f "$KIT/scripts/replay.kit.sh" ] && pass "the kit holds scripts/replay.kit.sh" || fail "the kit holds no scripts/replay.kit.sh"
PROJ="$SCRATCH/consumer"
t_kit_tree "$KIT" "$PROJ"
git -C "$PROJ" init -q -b main
git -C "$PROJ" check-ignore -q .replay/cases/probe &&
	pass "the kit's tree ignores .replay/, where the cases live" ||
	fail "the kit's tree does not ignore .replay/ — a case file would be committed"
expect_exit 0 "bootstrap stamps a consumer from the kit's tree" -- \
	sh -c 'cd "$1" && sh bootstrap.sh --no-dogfood "Replay Probe" "a consumer of the kit"' _ "$PROJ"
for _f in scripts/replay.kit.sh tests/replay.test.sh; do
	[ ! -e "$PROJ/$_f" ] && pass "$_f is stripped" || fail "$_f reached the consumer"
done
_named=$(grep -rlE --exclude-dir=.git 'replay\.kit|\.replay/|[Rr]eview replay' "$PROJ" 2>/dev/null | sed "s#^$PROJ/##")
[ -z "$_named" ] && pass "no consumer file names the replay" ||
	fail "consumer files name the replay: $(printf '%s' "$_named" | tr '\n' ' ')"

t_done "replay"
