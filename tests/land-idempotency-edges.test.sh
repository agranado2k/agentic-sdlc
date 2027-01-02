#!/bin/sh
# tests/land-idempotency-edges.test.sh — the edges of the landing script's
# idempotency keys that T-143's approved suite, tests/land-idempotency.test.sh,
# leaves open (PRD-21; reliability/R1 to R4, ADR-0068).
#
# WHAT IT HOLDS.
# - A merge somebody else made is not this run's: refused, as with no run.
# - A forge that says "merged" but not by whom is `unknown-outcome`, exit 69,
#   with one `note` naming the key.
# - A landing the trace already holds is recorded, asked and re-run once.
# - A lane merge found on the retry is landed, never held.
# - An escape's notice is looked up under a key of that escape's own, at the
#   forge's listing; a listing that does not answer files nothing.
# - The review replay and the outcome recorder read a landing's title past the
#   key's marker.
#
# NO NETWORK: the forge is a stub `gh` first on PATH over JSON files, and git
# is the real one, on a throwaway copy of the kit's scripts with a bare origin.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/land-idempotency-edges.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
. "$KIT/tests/lib.sh"
t_init
t_as_human
unset TRACE_RUN TRACE_PARENT TRACE_QUIET POLICY_BASE TRACE_CONFIG

banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$KIT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi

# --- the forge, and the kit's checkout --------------------------------------
BINDIR="$SCRATCH/bin"
F="$SCRATCH/forge"
K="$SCRATCH/kit"
mkdir -p "$BINDIR" "$F" "$K/scripts"
ln -s "$BIN" "$BINDIR/agentic-sdlc"
cat >"$BINDIR/gh" <<'EOS'
#!/bin/sh
# STUB_DOWN names the calls the forge does not answer: `issue-list api-commits`.
printf 'ARGV: %s\n' "$*" >>"$STUB_LOG"
jqp= bo= ti= prev=
for a; do
	case $prev in --jq) jqp=$a ;; --body) bo=$a ;; --title) ti=$a ;; esac
	prev=$a
done
call=$1-$2
case "$1 $2" in "api "*/commits/*) call=api-commits ;; esac
case " ${STUB_DOWN:-} " in *" $call "*) echo 'error connecting to api.github.com' >&2; exit 1 ;; esac
answer() { jq -r "$jqp"; }
case $call in
pr-view) answer <"$STUB_FORGE/pr.json" ;;
pr-list) echo '[]' | answer ;;
pr-checks | pr-merge) ;;
issue-list) answer <"$STUB_FORGE/issues.json" ;;
issue-create)
	n=$(jq 'length + 9300' "$STUB_FORGE/issues.json")
	jq --argjson n "$n" --arg t "$ti" --arg b "$bo" '. + [{number: $n, title: $t, body: $b}]' "$STUB_FORGE/issues.json" >"$STUB_FORGE/i" &&
		mv "$STUB_FORGE/i" "$STUB_FORGE/issues.json"
	[ -z "${STUB_LOST:-}" ] || { echo 'gh: HTTP 502 Bad Gateway' >&2; exit 1; }
	echo "https://github.com/o/r/issues/$n"
	;;
repo-view) echo '{"defaultBranchRef":{"name":"main"}}' | answer ;;
run-list) echo '[{"databaseId":901}]' | answer ;;
run-watch) exit "${STUB_WATCH_RC:-0}" ;;
run-view) echo queued ;;
run-rerun) ;;
api-commits)
	printf 'HTTP/2.0 200 OK\r\nContent-Type: application/json\r\n\r\n'
	git -C "$STUB_KIT" log -1 --format=%B "${2##*/}" | jq -Rs '{commit: {message: .}}' | answer
	;;
api-*)
	printf 'HTTP/2.0 200 OK\r\n\r\n'
	echo '{"status":"completed","conclusion":"success","total_count":0,"jobs":[]}' | answer
	;;
*) echo "stub gh: no answer for: $*" >&2; exit 1 ;;
esac
EOS
chmod +x "$BINDIR/gh"
STUB_LOG="$SCRATCH/gh.log" STUB_FORGE=$F STUB_KIT=$K TRACE_DIR="$SCRATCH/trace" LAND_ROOT_CHECKOUT="$SCRATCH/no-root"
PATH="$BINDIR:$PATH"
export STUB_LOG STUB_FORGE STUB_KIT TRACE_DIR LAND_ROOT_CHECKOUT PATH

cp "$KIT"/scripts/*.sh "$K/scripts/"
printf "LANE_OPERATOR='octocat'\n" >"$K/scripts/lane.kit.config.sh"
git init -q --bare -b main "$SCRATCH/origin.git"
git -C "$K" init -q -b main && t_git_identity "$K" t t@t
printf '/.replay/\n' >"$K/.gitignore"
printf 'shared-layer: 0.1.0\n' >"$K/VERSION"
g() { git -C "$K" "$@" || fail "the fixture's git $* failed"; }
g add -A
g commit -q -m 'chore: the kit'
g remote add origin "$SCRATCH/origin.git"
g push -q -u origin main

RUN=$(sh "$KIT/scripts/trace.sh" id)
# marker <step> — the marker of this run's step.
marker() { printf '<!-- idempotency: key=%s:%s -->' "$RUN" "$1"; }
# merged <pr> <file> <text> <body> — a pull request merged for real under that
# merge commit body, pushed, and the forge's own answer for it.
merged() {
	g checkout -q -b "pr-$1"
	printf '%s\n' "$3" >"$K/$2"
	g add -A
	g commit -q -m "feat: pr $1"
	_head=$(git -C "$K" rev-parse HEAD)
	g checkout -q main
	g merge -q --no-ff -m "Merge pull request #$1 from o/pr-$1" -m "$4" "pr-$1"
	g push -q origin main
	SHA=$(git -C "$K" rev-parse HEAD)
	jq -n --argjson n "$1" --arg h "$_head" --arg s "$SHA" '{number: $n, state: "MERGED", isDraft: false, mergeable: "UNKNOWN",
		mergeStateStatus: "UNKNOWN", baseRefName: "main", headRefName: "x", title: "feat: a slice", url: "", body: "",
		headRefOid: $h, commits: [{oid: $h, committedDate: "2000-01-01T00:00:00Z"}], mergeCommit: {oid: $s}}' >"$F/pr.json"
	[ -n "${NO_HEAD:-}" ] || at_head "$1"
}
emit() { env TRACE_CONFIG="$KIT/scripts/trace.kit.config.sh" TRACE_QUIET=1 sh "$KIT/scripts/trace.sh" emit "$@" </dev/null >/dev/null 2>&1 || fail "could not seed: $*"; }
at_head() {
	emit kind=pr.iterate "subject=pr:#$1" outcome=green data.iteration=1 data.applied=0 data.rejected=0 data.escalated=0 reason=seeded
	emit kind=review.verdict "subject=pr:#$1" outcome=pass data.axis=1 reason=seeded
}
# events <subject> <kind> [<text>] — how many it holds, of those with the text.
events() {
	env TRACE_CONFIG="$KIT/scripts/trace.kit.config.sh" TRACE_QUIET=1 sh "$KIT/scripts/trace.sh" show "$1" --kind "$2" 2>/dev/null |
		grep -F "\"subject\":\"$1\"" | grep -cF -- "${3:-}" | tr -d ' '
}
# policy <line> — the lane policy the base branch holds, pushed.
policy() {
	printf '%s\n' "$1" >"$K/scripts/lane.kit.config.sh"
	g commit -q -a -m 'chore: the lane policy'
	g push -q origin main
}
calls() { grep -c "^ARGV: $1" "$STUB_LOG" | tr -d ' '; }
land() {
	: >"$STUB_LOG"
	t_exec env LAND_POLL_SECONDS=0 LAND_POLL_TRIES=2 TRACE_RUN="$RUN" sh "$K/scripts/land.kit.sh" "$@" </dev/null
}
echo '[]' >"$F/issues.json"

# ---------------------------------------------------------------------------
banner "1. reliability/R2: only this run's own merge is found"
# ---------------------------------------------------------------------------
merged 11 a one 'feat: a slice'
land 11
expect_status 2 "a PR merged with no key is refused, as with no run"
expect_said 'it is MERGED, not open' "and says it is merged"
[ "$(events 'pr:#11' merge.land)" = 0 ]
_t_expect $? "and no landing is recorded" "$(events 'pr:#11' merge.land) merge.land"
_other=$(sh "$KIT/scripts/trace.sh" id)
merged 12 b one "<!-- idempotency: key=$_other:merge -->

feat: a slice"
land 12
expect_status 2 "so is one another run merged"
merged 13 c one "$(marker merge)"
land 13
expect_status 2 "and one whose title spells the key, merged by hand: the marker alone, no title under it"

# ---------------------------------------------------------------------------
banner "2. reliability/R4: merged, and the forge does not say by whom"
# ---------------------------------------------------------------------------
merged 14 d one "$(marker merge)

feat: a slice"
land_down() { STUB_DOWN=$1 && export STUB_DOWN && shift && land "$@"; unset STUB_DOWN; }
land_down api-commits 14
expect_status 69 "the merge commit unread: exit 69"
expect_said "unknown-outcome: whether $RUN:merge" "naming the key"
[ "$(calls 'pr merge')" = 0 ] && [ "$(events 'pr:#14' merge.land)" = 0 ]
_t_expect $? "nothing merged, no landing recorded" "$(calls 'pr merge') merge calls, $(events 'pr:#14' merge.land) merge.land"
[ "$(events 'pr:#14' note '"outcome":"unknown-outcome"')" = 1 ] && [ "$(events 'pr:#14' note "\"key\":\"$RUN:merge\"")" = 1 ]
_t_expect $? "one note of that outcome carries the key" "$(events 'pr:#14' note) notes"

# ---------------------------------------------------------------------------
banner "3. reliability/R2: a landing already recorded is recorded, asked and re-run once"
# ---------------------------------------------------------------------------
merged 15 VERSION 'shared-layer: 0.2.0' "$(marker merge)

feat: a slice"
land 15 --lane
expect_status 2 "a merge that was not the lane's is not finished as the lane's"
expect_said 'land it again without --lane' "naming the flag to drop"
[ "$(events 'pr:#15' merge.land)" = 0 ]
_t_expect $? "and nothing is recorded as the lane's" "$(events 'pr:#15' merge.land) merge.land"
STUB_WATCH_RC=1
export STUB_WATCH_RC
land 15
expect_status 1 "a release found merged, its workflow red after the re-run: landed, exit 1"
[ "$(calls 'run rerun')" = 1 ] && [ "$(events 'pr:#15' merge.land '"outcome":"landed"')" = 1 ]
_t_expect $? "re-run once and recorded" "$(calls 'run rerun') re-runs, $(events 'pr:#15' merge.land) merge.land"
land 15
expect_status 1 "the same landing asked again still says its workflow is red"
[ "$(calls 'run rerun')" = 0 ] && [ "$(calls 'pr merge')" = 0 ]
_t_expect $? "re-runs and merges nothing" "$(calls 'run rerun') re-runs, $(calls 'pr merge') merges"
[ "$(events 'pr:#15' merge.land)" = 1 ] && [ "$(events 'pr:#15' feedback)" = 1 ]
_t_expect $? "and records nothing again" "$(events 'pr:#15' merge.land) merge.land, $(events 'pr:#15' feedback) feedback"

NO_HEAD=1
merged 19 VERSION 'shared-layer: 0.2.0 ' "$(marker merge)

feat: a slice"
unset NO_HEAD STUB_WATCH_RC
land 19
expect_status 0 "a merge already made is finished with no iteration or review at its head, and no flag"
for w in iterated reviewed; do
	[ "$(events 'pr:#19' merge.land "\"$w\":\"no\"")" = 1 ]
	_t_expect $? "recorded $w=no" "$(events 'pr:#19' merge.land) merge.land"
done
[ "$(events 'pr:#19' merge.land 'the retry of a merge already made was not given the flag')" = 1 ]
_t_expect $? "and why" "$(events 'pr:#19' merge.land) merge.land"
STUB_WATCH_RC=1
export STUB_WATCH_RC

# ---------------------------------------------------------------------------
banner "4. reliability/R2: a lane merge found on the retry lands, and its red base files one notice"
# ---------------------------------------------------------------------------
merged 16 e one "$(marker merge)

feat: a slice

via: lane"
land 16
expect_status 2 "a merge the lane made is not finished as a hand landing"
expect_said 'land it again with --lane' "naming the flag to add"
STUB_LOST=1
export STUB_LOST
land 16 --lane
unset STUB_LOST
expect_out_has 'lane: landed' "no hold stops a merge the lane already made"
[ "$(events 'pr:#16' merge.land '"via":"lane"')" = 1 ] && [ "$(events 'pr:#16' merge.land '"decisions":"0"')" = 1 ]
_t_expect $? "recorded as the lane's" "$(events 'pr:#16' merge.land) merge.land"
[ "$(jq length "$F/issues.json")" = 1 ]
_t_expect $? "the forge filed the red base's notice, then reported a failure (the fixture is sound)" "$(jq -c . "$F/issues.json")"
land 16 --lane
[ "$(calls 'issue create')" = 0 ]
_t_expect $? "the retry files no second notice" "$(calls 'issue create') filed"
expect_out_has 'lane: base-red notice issue:#9300' "and names the one the forge holds"
# The policy named its operator when the lane merged; the base's names none now.
policy "LANE_OPERATOR=''"
land_down issue-list 16 --lane
expect_said 'PR #16 — tell the operator by hand' "the notice unfiled and no operator named: the output says whom to tell"
[ "$(calls 'issue create')" = 0 ]
_t_expect $? "and nothing is filed" "$(calls 'issue create') filed"
policy "LANE_OPERATOR='octocat'"
unset STUB_WATCH_RC

# ---------------------------------------------------------------------------
banner "5. reliability/R1, R4: each escape's notice has a key of its own, and an unanswered listing files nothing"
# ---------------------------------------------------------------------------
# Two lane landings a fix already undid: each gets a notice alone.
for n in 31 32; do
	emit kind=merge.land "subject=pr:#$n" outcome=landed data.via=lane "data.merge_sha=$SHA" data.method=merge
	emit kind=merge.outcome "subject=pr:#$n" outcome=fixed "data.by_sha=$SHA" data.by_pr=40
done
land_down issue-list --escapes
expect_status 4 "the listing unanswered: the sweep is held"
expect_said "unknown-outcome: whether $RUN:escape-notice-31" "naming the notice's key"
[ "$(calls 'issue create')" = 0 ] && [ "$(events 'pr:#31' lane.escape)" = 0 ]
_t_expect $? "nothing filed, no escape recorded as handled" "$(calls 'issue create') filed"
[ "$(events 'pr:#31' note "\"key\":\"$RUN:escape-notice-31\"")" = 1 ]
_t_expect $? "and one note carries the key" "$(events 'pr:#31' note) notes"
land --escapes
expect_status 0 "answered: both escapes are handled"
[ "$(jq -r --arg a "$(marker escape-notice-31)" --arg b "$(marker escape-notice-32)" \
	'[.[] | .body | split("\n")[0] | select(. == $a or . == $b)] | unique | length' "$F/issues.json")" = 2 ]
_t_expect $? "two notices, each opening with its own key" "$(jq -c 'map(.body)' "$F/issues.json")"
# A revert that does not apply: a later landing rewrote the same line.
merged 20 h one 'feat: a slice'
emit kind=merge.land 'subject=pr:#20' outcome=landed data.via=lane "data.merge_sha=$SHA" data.method=merge
emit kind=merge.outcome 'subject=pr:#20' outcome=qa-failed data.ticket=T-90
merged 21 h two 'feat: a slice'
land_down issue-list --escapes
[ "$(events 'pr:#20' note "\"key\":\"$RUN:escape-fix-20\"")" = 1 ] && [ "$(calls 'issue create')" = 0 ]
_t_expect $? "an unanswered lookup of a fix ticket files none, one note carrying its key" "$(events 'pr:#20' note) notes, $(calls 'issue create') filed"
land --escapes
expect_out_has 'lane: escape pr:#20 fix ticket:#' "answered: the conflicting revert gets a fix ticket"
[ "$(jq -r '[.[] | select(.title == "lane escape fix: PR #20") | .body | split("\n")[0]] | join(" ")' "$F/issues.json")" = "$(marker escape-fix-20)" ]
_t_expect $? "one, opening with its own key" "$(jq -c 'map(.body)' "$F/issues.json")"
emit kind=merge.land 'subject=pr:#33' outcome=landed data.via=lane "data.merge_sha=$SHA" data.method=merge
emit kind=merge.outcome 'subject=pr:#33' outcome=qa-failed data.ticket=T-90
land_down pr-list --escapes
expect_said "unknown-outcome: whether $RUN:escape-revert-33" "a revert PR the forge will not list: its key named"
[ "$(calls 'pr create')" = 0 ]
_t_expect $? "and none opened" "$(calls 'pr create') opened"

# ---------------------------------------------------------------------------
banner "6. The review replay reads a landing's title past the marker"
# ---------------------------------------------------------------------------
merged 17 a two "$(marker merge)

fix: the first slice"
t_exec sh -c 'cd "$1" && sh scripts/replay.kit.sh cases' _ "$K"
expect_status 0 "the replay builds its cases"
grep -rqF 'fix: the first slice' "$K/.replay" && ! grep -rqF 'idempotency' "$K/.replay"
_t_expect $? "a keyed fix is read as a fix, its title without the key" "$(grep -rh 'key' "$K/.replay" | head -5)"

[ "$(git -C "$K" log -1 --format=%B "$SHA" | sed -n 3p)" = "$(marker merge)" ]
_t_expect $? "the landing's body does open with the marker (the fixture is sound)" "$(git -C "$K" log -1 --format=%B "$SHA")"

# ---------------------------------------------------------------------------
banner "7. The outcome recorder reads a keyed landing's type past the marker"
# ---------------------------------------------------------------------------
# #17, a keyed fix, rewrites the line #11 brought; #18, a keyed revert, one of #12's.
emit kind=merge.land 'subject=pr:#17' outcome=landed data.via=land "data.merge_sha=$SHA" data.method=merge
_undone=$(git -C "$K" log --first-parent --format=%H --grep "^Merge pull request #12 " main)
merged 18 b two "$(marker merge)

revert: the second slice

This reverts commit $_undone."
emit kind=merge.land 'subject=pr:#18' outcome=landed data.via=land "data.merge_sha=$SHA" data.method=merge
for n in 11 12; do
	_sha=$(git -C "$K" log --first-parent --format=%H --grep "^Merge pull request #$n " main)
	emit kind=merge.land "subject=pr:#$n" outcome=landed data.via=land "data.merge_sha=$_sha" data.method=merge
done
t_exec sh -c 'cd "$1" && TRACE_CONFIG=scripts/trace.kit.config.sh sh scripts/trace.sh outcomes' _ "$K"
expect_status 0 "the recorder runs over keyed landings"
[ "$(events 'pr:#11' merge.outcome '"outcome":"fixed"')" = 1 ]
_t_expect $? "a keyed fix records the landing it repaired" "$(events 'pr:#11' merge.outcome) merge.outcome"
[ "$(events 'pr:#12' merge.outcome '"outcome":"reverted"')" = 1 ]
_t_expect $? "a keyed revert records the landing it undid" "$(events 'pr:#12' merge.outcome) merge.outcome"

t_done "land-idempotency-edges"
