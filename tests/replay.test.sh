#!/bin/sh
# tests/replay.test.sh — the review replay's `cases` step (PRD-16, T-100):
# `sh scripts/replay.kit.sh cases`, run in a repository, builds the replay's
# cases from that repository's merge history.
#
# The acceptance tests T-100's build must turn green unedited, one banner per
# requirement the ticket covers (replay/R1 to R7, R25); R4 and R5 rewritten by
# T-183 to the operator's amended case rule of 2026-12-06. Each drives the replay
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
#       key-also: <number>…               when the repairing landing's lines
#                                         blame to several PRs, every one of
#                                         them (T-183; `#` before each allowed)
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
# lines, and an untouched old PR. (The fix whose lines blame to two PRs has
# its own fixture, D, since T-183 makes a defect case of each.)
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

# ---------------------------------------------------------------------------
# Fixture D — a fix inside the window whose rewritten lines blame to two PRs:
# #4 writes src/b.sh lines 1-3, #5 adds lines 4-6, and fix #6 rewrites lines 3
# and 4, the seam between them (the operator's amendment of 2026-12-06, (b)).
# ---------------------------------------------------------------------------
fixture
pr 7 4 'feat(b): add b' src/b.sh b1 b2 b3
pr 6 5 'feat(b): extend b' src/b.sh b1 b2 b3 b4 b5 b6
pr 5 6 'fix(b): repair the seam of b' src/b.sh b1 b2 B3 B4 b5 b6
D=$R

# also_of <pr> — every PR number the case's key-also: lines name, sorted, unique.
also_of() { field "$1" key-also | tr -c '0-9\n' ' ' | tr ' ' '\n' | grep . | sort -nu | tr '\n' ' '; }

banner "replay/R4: a fix whose lines blame to two PRs makes a defect case of each, its key naming both"
R=$D
cases
expect_status 0 "cases exits 0 on fixture D"
D_OUT=$T_OUT
[ -z "$(printf '%s\n' "$D_OUT" | grep '^set-aside:')" ] && pass "cases prints no set-aside: line" ||
	fail "cases still sets the fix aside: $(printf '%s\n' "$D_OUT" | grep '^set-aside:')"
[ "$(kind_of 4)" = defect ] && pass "#4, whose line 3 fix #6 rewrote, is a defect case" ||
	fail "#4 has no defect case (got: $(kind_of 4))"
[ "$(kind_of 5)" = defect ] && pass "#5, whose line 4 fix #6 rewrote, is a defect case" ||
	fail "#5 has no defect case (got: $(kind_of 5))"
[ "$(prs_of defect)" = "4 5 " ] && pass "and they are fixture D's only defect cases" ||
	fail "fixture D's defect cases are '$(prs_of defect)', expected '4 5 '"
for _p in 4 5; do
	printf '%s\n' "$(field "$_p" key-fix)" | grep -qxE '#?6 fix\(b\): repair the seam of b' &&
		pass "#$_p's key names the repairing PR #6 and its subject" ||
		fail "#$_p's key-fix is '$(field "$_p" key-fix)', expected '6 fix(b): repair the seam of b'"
	[ "$(also_of "$_p")" = "4 5 " ] && pass "#$_p's key carries a key-also: line naming both #4 and #5" ||
		fail "#$_p's key-also: lines name '$(also_of "$_p")', expected '4 5 '"
done
[ "$(key_lines 4 src/b.sh)" = "3 " ] && pass "#4's own key: lines name src/b.sh line 3, the line it wrote" ||
	fail "#4's key names src/b.sh lines '$(key_lines 4 src/b.sh)', expected '3 '"
[ "$(key_lines 5 src/b.sh)" = "4 " ] && pass "#5's own key: lines name src/b.sh line 4, the line it wrote" ||
	fail "#5's key names src/b.sh lines '$(key_lines 5 src/b.sh)', expected '4 '"
_before=$(cd "$R" && find .replay -print 2>/dev/null | sort)
_marker="$SCRATCH/r4.marker"
touch "$_marker"
sleep 1
cases
expect_status 0 "cases exits 0 the second time on fixture D"
_newer=$(cd "$R" && find .replay -newer "$_marker" -print 2>/dev/null)
[ -z "$_newer" ] && [ "$(cd "$R" && find .replay -print 2>/dev/null | sort)" = "$_before" ] &&
	pass "a second run on fixture D writes nothing" ||
	fail "the second run on fixture D changed .replay/: $(printf '%s' "$_newer" | tr '\n' ' ')"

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

banner "replay/R5: with no frozen split, the newest third of the defects and of the controls, each by merge date, is the test set"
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

# Fixture E — old defects and newer controls (the operator's amendment of
# 2026-12-06, (c)): three defects #31-#33, each fixed two days after it
# landed (fixes #41-#43, themselves old and never repaired, so controls),
# then six untouched controls #51-#56, all newer than every defect. A single
# newest third of the twelve cases would hold no defect at all.
fixture
_d=800
for _n in 1 2 3; do
	pr "$_d" "3$_n" "feat(e): add e$_n" "src/e$_n.sh" "e${_n}a" "e${_n}b"
	pr $((_d - 2)) "4$_n" "fix(e): repair e$_n" "src/e$_n.sh" "e${_n}a" "E${_n}B"
	_d=$((_d - 20))
done
_d=400
for _n in 1 2 3 4 5 6; do
	pr "$_d" "5$_n" "feat(f): page f$_n" "docs/f$_n.md" "f$_n"
	_d=$((_d - 20))
done
E=$R
R=$E
cases
expect_status 0 "cases exits 0 on fixture E"
[ "$(prs_of defect)" = "31 32 33 " ] && pass "fixture E's defect cases are #31, #32 and #33" ||
	fail "fixture E's defect cases are '$(prs_of defect)', expected '31 32 33 '"
[ "$(prs_of control)" = "41 42 43 51 52 53 54 55 56 " ] && pass "its control cases are the three fixes and #51 to #56" ||
	fail "fixture E's control cases are '$(prs_of control)', expected '41 42 43 51 52 53 54 55 56 '"
[ "$(set_of test)" = "33 54 55 56 " ] &&
	pass "the test set is the newest third of the defects, #33, and of the controls, #54 to #56" ||
	fail "the test set is '$(set_of test)', expected '33 54 55 56 '"
[ "$(set_of tuning)" = "31 32 41 42 43 51 52 53 " ] && pass "the other eight are the tuning set" ||
	fail "the tuning set is '$(set_of tuning)', expected '31 32 41 42 43 51 52 53 '"

# A fourth defect and a newer control land; --refreeze re-splits by the same
# rule: defects #31 #32 #33 #35 -> newest two, #33 and #35; controls
# #41-#43, #45, #51-#57 (eleven) -> newest four, #55, #56, #45, #57.
pr 200 35 'feat(e): add e5' src/e5.sh e5a e5b
pr 198 45 'fix(e): repair e5' src/e5.sh e5a E5B
pr 150 57 'feat(f): page f7' docs/f7.md f7
cases --refreeze
expect_status 0 "cases --refreeze exits 0 on fixture E"
[ "$(set_of test)" = "33 35 45 55 56 57 " ] &&
	pass "--refreeze makes the newest two of four defects and newest four of eleven controls the test set" ||
	fail "after --refreeze the test set is '$(set_of test)', expected '33 35 45 55 56 57 '"
printf '%s\n' "$T_OUT" | grep -qE '(^|[^0-9])4([^0-9]+|[^0-9].*[^0-9])6([^0-9]|$)' &&
	pass "and prints the old test set size, 4, then the new, 6" ||
	fail "--refreeze did not print the sizes 4 then 6 on one line: $T_OUT"
_marker="$SCRATCH/r5.marker"
touch "$_marker"
sleep 1
cases
expect_status 0 "cases exits 0 after the refreeze"
_newer=$(cd "$R" && find .replay -newer "$_marker" -print 2>/dev/null)
[ -z "$_newer" ] && pass "and a run after it writes nothing" ||
	fail "the run after --refreeze wrote: $(printf '%s' "$_newer" | tr '\n' ' ')"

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
