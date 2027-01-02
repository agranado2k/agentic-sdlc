#!/bin/sh
# tests/land-idempotency.test.sh — the landing script checks a merge's
# idempotency key before it retries (PRD-21, T-143; reliability/R1 to R5,
# R21).
#
# WHAT IT HOLDS.
#
# - EACH OUTWARD ACTION CARRIES ITS KEY (R1). The merge, a lane escape's
#   revert pull request and its notice issue each carry an idempotency key,
#   the run id and the step, in what the landing script sends the forge.
# - A RETRY FINDS WHAT THE FORGE ALREADY DID (R2). A fake forge that merges
#   and then reports a failure: the landing retried in the same run makes no
#   second merge call, exits 0 and records one `merge.land` outcome=landed
#   with the merge commit. The same for a lane escape's notice issue the
#   forge filed and then reported failed: one issue, one `lane.escape`
#   naming it.
# - A KEY NOT FOUND IS ACTED ON ONCE (R3). A merge the forge refused without
#   acting, retried: one merge call, carrying its key, and the landing.
# - AN UNREACHABLE LOOKUP ACTS ON NOTHING (R4). The retry of a merge the forge
#   took, with the forge unreachable: no merge call, a non-zero exit, the
#   outcome `unknown-outcome` said, and no landing recorded.
# - THE SCRIPT'S OWN RE-RUNS STAY (R5; T-141's answer (c), D-05 decisions,
#   operator 2026-12-06). A release whose first post-merge run failed before
#   its tag is re-run once, counted in `merge.land`'s data.reruns, under a
#   keyed merge made once: CI recovery, not a retry of the merge.
# - PORTED FIRST (R21). The landing script's file is the forward to the
#   program, listed `rust` in the port inventory, and its existing suite,
#   tests/land.test.sh, passes against it unchanged.
#
# THE KEY'S SPELLING, the one this suite assumes beyond the ticket's words:
# `<run>:<step>`, the run id the environment's TRACE_RUN names, a colon, and
# a lowercase step word — the spelling T-142 gives the broker's keys
# (`<run>:review-post`). Each action's key appears somewhere in the argument
# list of the forge call that does it (`gh pr merge`, `gh pr create`, `gh
# issue create`), the three steps different words. Where the key sits in the
# call (a merge commit's subject or body, an issue's body) is the build's.
#
# THE FAKE FORGE is a stub `gh` first on PATH that keeps STATE: one JSON
# array of pull requests and one of issues under SCRATCH/forge, which `pr
# merge`, `pr create`, `issue create` and the comment calls change, and over
# which every `--json … --jq <program>` read runs the script's OWN jq
# program, as gh does. A merge records its arguments as the merge commit's
# subject and body, answered by `pr view --json mergeCommit` and by `api
# …/commits/<sha>`. Lists filter by `--head`, `--state` and `--search`'s
# words (qualifiers such as `in:body` ignored). STUB_MERGE=store-fail makes
# the merge take effect and then exit 1; STUB_ISSUE_CREATE=store-fail the
# same for a filed issue; STUB_FORGE_DOWN=1 makes every call fail as an
# unreachable host does. A stub `git` answers the landing's release and
# lane questions and passes the rest to the real git — tests/land.test.sh's
# arrangement, written again here so that held file is never edited.
#
# NO NETWORK: nothing here reaches a forge. The program is built from this
# tree and put on PATH (the trace's writer, and after T-121 the landing
# script itself): no cargo, or a failed build, FAILS every case naming why.
#
# One banner per acceptance test, each named on T-143's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/land-idempotency.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
. "$KIT/tests/lib.sh"
t_init
t_as_human
unset TRACE_RUN TRACE_PARENT TRACE_QUIET POLICY_BASE TRACE_CONFIG

TRACE="$KIT/scripts/trace.sh"
LAND="$KIT/scripts/land.kit.sh"
RUN=20261227T120000Z-4242-abcdef12
STUB_SHA=abcdef0123456789abcdef0123456789abcdef01
HEAD_OID=1234567890123456789012345678901234567890

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$KIT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"

# --- the fake forge -----------------------------------------------------------------
STUBDIR="$SCRATCH/bin"
FORGE="$SCRATCH/forge"
mkdir -p "$STUBDIR" "$FORGE"
cat >"$STUBDIR/gh" <<'EOF'
#!/bin/sh
F=$STUB_FORGE
printf 'ARGV: %s\n' "$*" >>"$STUB_LOG"
[ -s "$F/knobs" ] && . "$F/knobs"
if [ "${STUB_FORGE_DOWN:-}" = 1 ]; then
	echo 'error connecting to api.github.com' >&2
	echo 'check your internet connection or https://githubstatus.com' >&2
	exit 1
fi
jqp= hd= st= se= ti= bo= su= inc= prev=
for a; do
	case $prev in
	--jq) jqp=$a ;; --head) hd=$a ;; --state) st=$a ;; --search) se=$a ;;
	--title | -t) ti=$a ;; --body | -b) bo=$a ;; --subject) su=$a ;;
	--body-file | -F) if [ "$a" = - ]; then bo=$(cat); else bo=$(cat "$a"); fi ;;
	esac
	[ "$a" = -i ] && inc=1
	prev=$a
done
# answer <file> — the doc, through the caller's own jq program when it gave one.
answer() { if [ -n "$jqp" ]; then jq -r "$jqp" "$1"; else jq . "$1"; fi; }
tmp=$F/tmp.$$
put() { jq "$@" "$F/$file" >"$tmp" && mv "$tmp" "$F/$file"; }
# next — a fresh number for something the forge opens.
next() { n=$(cat "$F/next"); echo $((n + 1)) >"$F/next"; echo "$n"; }
# listed <file> — its items filtered by --head, --state and --search's words.
listed() {
	jq --arg h "$hd" --arg st "${st:-open}" --arg se "$se" '
		($se | gsub("\""; "") | split(" ") | map(select(length > 0 and (test("^(in|is|label|author|assignee|state|repo|type|head|base|sort|no):") | not)))) as $w
		| map(select(($h == "" or .headRefName == $h)
			and ($st == "all" or (.state | ascii_downcase) == $st)
			and (((.title // "") + " " + (.body // "")) as $t | all($w[]; . as $x | $t | contains($x)))))' "$F/$1"
}
case "$1 $2" in
"pr view" | "pr merge" | "pr comment" | "pr checks")
	num=$3
	jq --argjson n "$num" '.[] | select(.number == $n)' "$F/prs.json" >"$tmp.one"
	[ -s "$tmp.one" ] || { echo "GraphQL: Could not resolve to a PullRequest with the number of $num." >&2; rm -f "$tmp.one"; exit 1; }
	file=prs.json
	case $2 in
	view) answer "$tmp.one" ;;
	checks) if [ -n "$jqp" ]; then echo '[]' >"$tmp.c"; answer "$tmp.c"; rm -f "$tmp.c"; fi ;;
	comment)
		put --argjson n "$num" --arg b "$bo" 'map(if .number == $n then .comments += [{body: $b}] else . end)'
		echo "https://github.com/o/r/pull/$num#issuecomment-1"
		;;
	merge)
		if [ "$(jq -r .state "$tmp.one")" != OPEN ]; then
			echo "X Pull request o/r#$num was already merged" >&2
			rm -f "$tmp.one"
			exit 1
		fi
		case ${STUB_MERGE:-ok} in
		fail) echo 'gh: HTTP 502 Bad Gateway' >&2; rm -f "$tmp.one"; exit 1 ;;
		esac
		put --argjson n "$num" --arg s "$STUB_SHA" --arg su "$su" --arg bo "$bo" --arg args "$*" \
			'map(if .number == $n then .state = "MERGED" | .mergedAt = "2026-12-27T12:00:00Z"
				| .mergeCommit = {oid: $s, messageHeadline: $su, messageBody: $bo} | .mergeArgs = $args else . end)'
		rm -f "$tmp.one"
		[ "${STUB_MERGE:-ok}" = ok ] || { echo 'gh: HTTP 502 Bad Gateway' >&2; exit 1; }
		;;
	esac
	rm -f "$tmp.one"
	;;
"pr list") listed prs.json >"$tmp.l"; answer "$tmp.l"; rm -f "$tmp.l" ;;
"issue list") listed issues.json >"$tmp.l"; answer "$tmp.l"; rm -f "$tmp.l" ;;
"pr create" | "issue create")
	n=$(next)
	case $1 in pr) file=prs.json kind=pull ;; *) file=issues.json kind=issues ;; esac
	mode=${STUB_ISSUE_CREATE:-ok}
	[ "$1" = pr ] && mode=${STUB_PR_CREATE:-ok}
	[ "$mode" = fail ] && { echo 'gh: HTTP 502 Bad Gateway' >&2; exit 1; }
	put --argjson n "$n" --arg t "$ti" --arg b "$bo" --arg h "$hd" --arg u "https://github.com/o/r/$kind/$n" --arg args "$*" \
		'. + [{number: $n, title: $t, body: $b, headRefName: $h, baseRefName: "main", state: "OPEN", url: $u,
			author: {login: "lane-bot"}, comments: [], createArgs: $args}]'
	[ "$mode" = ok ] || { echo 'gh: HTTP 502 Bad Gateway' >&2; exit 1; }
	echo "https://github.com/o/r/$kind/$n"
	;;
"issue view")
	jq --argjson n "$3" '.[] | select(.number == $n)' "$F/issues.json" >"$tmp.one"
	[ -s "$tmp.one" ] || { echo 'GraphQL: Could not resolve to an issue' >&2; rm -f "$tmp.one"; exit 1; }
	answer "$tmp.one"
	rm -f "$tmp.one"
	;;
"issue comment")
	file=issues.json
	put --argjson n "$3" --arg b "$bo" 'map(if .number == $n then .comments += [{body: $b}] else . end)'
	echo "https://github.com/o/r/issues/$3#issuecomment-1"
	;;
"repo view")
	echo '{"defaultBranchRef":{"name":"main"},"nameWithOwner":"o/r","name":"r","owner":{"login":"o"}}' >"$tmp.r"
	answer "$tmp.r"
	rm -f "$tmp.r"
	;;
"run list") answer "$F/runs.json" ;;
"run watch") if grep -q '^ARGV: run rerun' "$STUB_LOG"; then exit "${STUB_WATCH_RC_AFTER:-0}"; else exit "${STUB_WATCH_RC:-0}"; fi ;;
"run rerun") exit 0 ;;
"run view") echo queued ;;
"api "*)
	path=
	for a; do case $a in api | -* ) ;; *) [ -z "$path" ] && [ "$prev2" != --jq ] && [ "$prev2" != -H ] && [ "$prev2" != -f ] && [ "$prev2" != -F ] && path=$a ;; esac; prev2=$a; done
	case $path in
	*/actions/runs/*/jobs*) echo '{"total_count":0,"jobs":[]}' >"$tmp.a" ;;
	*/actions/runs/*) echo '{"status":"completed","conclusion":"success"}' >"$tmp.a" ;;
	*/commits/*)
		sha=${path##*/}
		jq --arg s "$sha" 'map(select(.mergeCommit.oid == $s)) | .[0]
			| {sha: $s, commit: {message: ((.mergeCommit.messageHeadline // "") + "\n\n" + (.mergeCommit.messageBody // ""))}}' \
			"$F/prs.json" >"$tmp.a"
		;;
	*/pulls/[0-9]*)
		n=${path##*/}
		jq --argjson n "$n" '.[] | select(.number == $n) | {number, title, body, state: (if .state == "OPEN" then "open" else "closed" end),
			merged: (.state == "MERGED"), merge_commit_sha: (.mergeCommit.oid // null), head: {ref: .headRefName}}' "$F/prs.json" >"$tmp.a"
		;;
	*/issues/*/comments*)
		n=$(printf '%s\n' "$path" | sed -n 's|.*/issues/\([0-9]*\)/comments.*|\1|p')
		jq -s --argjson n "$n" 'add | map(select(.number == $n)) | .[0].comments // []' "$F/prs.json" "$F/issues.json" >"$tmp.a"
		;;
	search/issues*)
		q=$(printf '%s\n' "$path" | sed -n 's/.*[?&]q=\([^&]*\).*/\1/p' | sed 's/+/ /g; s/%3A/:/g; s/%22//g; s/%20/ /g')
		se=$q st=all
		jq -s 'add' "$F/prs.json" "$F/issues.json" >"$F/all.json"
		listed all.json | jq '{total_count: length, items: .}' >"$tmp.a"
		;;
	*) echo 'gh: Not Found (HTTP 404)' >&2; exit 1 ;;
	esac
	[ -z "$inc" ] || printf 'HTTP/2.0 200 OK\r\nContent-Type: application/json\r\n\r\n'
	answer "$tmp.a"
	rm -f "$tmp.a"
	;;
*) echo "stub gh: no answer for: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$STUBDIR/gh"
# The stub git: the release and lane questions, everything else to the real git.
REAL_GIT=$(command -v git)
export REAL_GIT
cat >"$STUBDIR/git" <<'EOF'
#!/bin/sh
[ -s "$STUB_FORGE/knobs" ] && . "$STUB_FORGE/knobs"
_c=
[ "${1:-}" = -C ] && { _c=$2; shift 2; }
if [ -n "${STUB_GIT_DIR:-}" ]; then
	case $_c in "$STUB_GIT_DIR"/*)
		printf 'ARGV: git-wt %s\n' "$*" >>"$STUB_LOG"
		exit 0
		;;
	esac
	case "$*" in
	'worktree add '*)
		printf 'ARGV: git %s\n' "$*" >>"$STUB_LOG"
		eval "_wp=\${$(($# - 1))}"
		mkdir -p "$_wp"
		exit 0
		;;
	'worktree remove '*) eval "_wp=\${$#}"; rm -rf "$_wp"; exit 0 ;;
	'worktree prune'*) exit 0 ;;
	*--git-common-dir*) printf '%s\n' "$STUB_GIT_DIR"; exit 0 ;;
	esac
fi
case ${1:-} in
fetch | show | ls-remote | tag | push | cat-file | ls-tree) printf 'ARGV: git %s\n' "$*" >>"$STUB_LOG" ;;
rev-parse) case "$*:${STUB_BASE_TREE:-}" in *refs/remotes/origin/main*:?*) ;; *) exec "$REAL_GIT" ${_c:+-C "$_c"} "$@" ;; esac ;;
diff) case " $* " in *' --name-only '*) ;; *) exec "$REAL_GIT" ${_c:+-C "$_c"} "$@" ;; esac ;;
merge-base) case " $* " in *' --is-ancestor '*) exec "$REAL_GIT" ${_c:+-C "$_c"} "$@" ;; esac ;;
*) if [ -n "$_c" ]; then exec "$REAL_GIT" -C "$_c" "$@"; else exec "$REAL_GIT" "$@"; fi ;;
esac
_mb=ba5eba5eba5eba5eba5eba5eba5eba5eba5eba5e
_ho=1234567890123456789012345678901234567890
case $1 in
fetch) exit 0 ;;
merge-base) printf '%s\n' "$_mb" ;;
diff) for _f in ${STUB_PR_FILES:-}; do printf '%s\n' "$_f"; done ;;
show)
	case $2 in
	"$_mb:VERSION" | "$_ho:VERSION") printf '# a note\nshared-layer: 0.1.0\n\nfiles:\n  scripts/shared.sh  annotated\nskills:\n  grill-me\n' ;;
	*'^1:VERSION') printf '# a note\nshared-layer: %s\n' "${STUB_VER_BEFORE:-0.1.0}" ;;
	*':VERSION') printf '# a note\nshared-layer: %s\n' "${STUB_VER_AFTER:-0.1.0}" ;;
	"refs/remotes/origin/main:scripts/"*)
		[ -n "${STUB_BASE_TREE:-}" ] || exit 128
		cat "$STUB_BASE_TREE/scripts/${2#*:scripts/}" 2>/dev/null || exit 128
		;;
	*) exit 128 ;;
	esac
	;;
rev-parse) printf '%s\n' b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0 ;;
ls-remote) exit 0 ;;
cat-file) exit 0 ;;
ls-tree) exit 128 ;;
tag | push) exit 0 ;;
esac
EOF
chmod +x "$STUBDIR/git"

STUB_LOG="$SCRATCH/gh.log"
STUB_FORGE=$FORGE
TRACE_DIR="$SCRATCH/trace"
LAND_ROOT_CHECKOUT="$SCRATCH/no-root"
export STUB_LOG STUB_FORGE STUB_SHA TRACE_DIR LAND_ROOT_CHECKOUT
BASE_PATH="$STUBDIR:$PROGDIR:$PATH"
PATH=$BASE_PATH
export PATH

show() { env TRACE_CONFIG="$KIT/scripts/trace.kit.config.sh" sh "$TRACE" show "$@" 2>/dev/null; }
emit() { env TRACE_CONFIG="$KIT/scripts/trace.kit.config.sh" TRACE_QUIET=1 sh "$TRACE" emit "$@" </dev/null >/dev/null 2>&1 || fail "could not seed: $*"; }

# forge_pr <N> [<head branch>] — the forge holds pull request <N>: open, green,
# mergeable, clean, closing issue 77, its head commit dated 2000; and the
# base branch's one workflow run, 901, green. The trace holds an iteration,
# an Axis-1 review and a verifier's pass at that head.
forge_pr() {
	jq -n --argjson n "$1" --arg h "${2:-feat/x}" --arg o "$HEAD_OID" --arg body "${3:-}" '[{number: $n, state: "OPEN", isDraft: false,
		mergeable: "MERGEABLE", mergeStateStatus: "CLEAN", reviewDecision: "APPROVED", baseRefName: "main",
		closingIssuesReferences: [{number: 77}], headRefName: $h, title: "feat(x): a slice", url: ("https://github.com/o/r/pull/" + ($n | tostring)),
		headRefOid: $o, commits: [{oid: $o, committedDate: "2000-01-01T00:00:00Z"}], body: $body, mergeCommit: null,
		comments: [], author: {login: "octocat"}}]' >"$FORGE/prs.json"
	printf '[{"number":77,"title":"the ticket","body":%s,"state":"OPEN","headRefName":"","comments":[]}]\n' \
		"$(jq -Rs . "${TICKET_BODY:-/dev/null}")" >"$FORGE/issues.json"
	echo 9300 >"$FORGE/next"
	echo '[{"databaseId":901,"workflowName":"ci","status":"completed","conclusion":"success","createdAt":"2000-01-01T00:00:00Z"}]' >"$FORGE/runs.json"
	: >"$FORGE/knobs"
	: >"$STUB_LOG"
	emit kind=pr.iterate "subject=pr:#$1" outcome=stopped data.iteration=1 data.applied=0 data.rejected=0 data.escalated=0 reason=seeded
	emit kind=review.verdict "subject=pr:#$1" outcome=pass data.axis=1 reason=seeded
	emit kind=verify.verdict "subject=pr:#$1" outcome=pass data.via=broker "data.reviewed=$STUB_SHA" data.provider=anthropic \
		data.rung=cross-provider data.disputed=0 reason=seeded
}
# attempt <n> [STUB_<KNOB>=<value>…] <args> — one landing in the run RUN, the
# forge's knobs for this attempt only, a marker in the log before it.
attempt() {
	printf -- '--- attempt %s\n' "$1" >>"$STUB_LOG"
	shift
	: >"$FORGE/knobs"
	while [ $# -gt 0 ]; do
		case $1 in STUB_*=*) printf "%s='%s'\n" "${1%%=*}" "${1#*=}" >>"$FORGE/knobs" ;; *) break ;; esac
		shift
	done
	t_exec env LAND_POLL_SECONDS=0 LAND_POLL_TRIES=2 TRACE_RUN="$RUN" sh "$LAND" "$@" </dev/null
	: >"$FORGE/knobs"
}
# calls <pattern> [<attempt>] — forge calls matching, in all attempts or one.
calls() {
	if [ $# -gt 1 ]; then
		awk -v a="--- attempt $2" '$0 == a { on = 1; next } /^--- attempt / { on = 0 } on' "$STUB_LOG" | grep -c "^ARGV: $1" | tr -d ' '
	else
		grep -c "^ARGV: $1" "$STUB_LOG" | tr -d ' '
	fi
}
landed() { show "pr:#$1" --kind merge.land | grep -F "\"subject\":\"pr:#$1\"" | grep -cF '"outcome":"landed"' | tr -d ' '; }
# key_in <text> — the step of the first `<RUN>:<step>` key in it, or nothing.
key_in() { printf '%s\n' "$1" | grep -oE "$RUN:[a-z][a-z0-9-]*" | head -n 1 | sed "s/^$RUN://"; }

# ---------------------------------------------------------------------------
banner "R2 a-retried-landing-after-a-merge-the-forge-took-merges-once-and-records-one-landing"
# ---------------------------------------------------------------------------
forge_pr 501
attempt 1 STUB_MERGE=store-fail 501
[ "$T_STATUS" != 0 ]
_t_expect $? "R2: the first attempt sees the forge's failure and does not exit 0" "it exited 0"
[ "$(jq -r '.[0].state' "$FORGE/prs.json")" = MERGED ]
_t_expect $? "R2: the fake forge did merge it (the fixture is sound)" "the PR is not merged"
attempt 2 501
expect_status 0 "R2: the landing retried in the same run exits 0"
[ "$(calls 'pr merge' 2)" = 0 ]
_t_expect $? "R2: the retry makes no merge call" "the retry called the merge $(calls 'pr merge' 2) time(s)"
[ "$(calls 'pr merge')" = 1 ]
_t_expect $? "R2: one merge call across both attempts" "$(calls 'pr merge') merge calls"
[ "$(landed 501)" = 1 ]
_t_expect $? "R2: exactly one merge.land outcome=landed for pr:#501" "$(landed 501) landed merge.land: $(show 'pr:#501' --kind merge.land)"
show 'pr:#501' --kind merge.land | grep -F '"outcome":"landed"' | grep -qF "\"merge_sha\":\"$STUB_SHA\""
_t_expect $? "R2: and it carries the merge commit the forge made" "$(show 'pr:#501' --kind merge.land)"

# ---------------------------------------------------------------------------
banner "R2 a-retried-lane-run-after-a-notice-the-forge-filed-files-no-second-notice"
# ---------------------------------------------------------------------------
# The lane: a copy of the kit's scripts whose policy reader and risk rule are
# stubs (tests/land.test.sh section 24's arrangement), a repository for the
# outcome recorder, the lane policy naming an operator, and a lane landing
# whose QA failed — the escape the lane handles with a revert PR and a notice.
LANEKIT="$SCRATCH/lanekit"
mkdir -p "$LANEKIT/scripts"
cp "$KIT"/scripts/*.sh "$LANEKIT/scripts/"
"$REAL_GIT" -C "$LANEKIT" init -q && t_git_identity "$LANEKIT" t t@t &&
	"$REAL_GIT" -C "$LANEKIT" add -A && "$REAL_GIT" -C "$LANEKIT" commit -q -m 'chore: the lane kit' ||
	fail "could not make the lane kit a repository"
STUB_GIT_DIR="$SCRATCH/lane-gitdir"
mkdir -p "$STUB_GIT_DIR"
printf "LANE_OPERATOR='octocat'\nLANE_HOLD_PATTERNS='scripts/land.kit.sh'\n" >"$SCRATCH/lane-open"
cat >"$LANEKIT/scripts/policy.sh" <<EOF
#!/bin/sh
printf 'ARGV: policy %s\n' "\$*" >>"\$STUB_LOG"
[ "\$1" != touched ] || exit 0
printf '%s\n' '$SCRATCH/lane-open'
EOF
cat >"$LANEKIT/scripts/risk.sh" <<'EOF'
#!/bin/sh
printf 'ARGV: risk %s\n' "$*" >>"$STUB_LOG"
printf 'effective: low\nplanner: low\nrule: low\narea: security earned\nswitch: on\n'
EOF
STUB_BASE_TREE=$LANEKIT
export STUB_GIT_DIR STUB_BASE_TREE
TICKET_BODY="$SCRATCH/ticket-77.md"
printf '%s\n' 'Covers: runtime/R1' 'Test-tier: runtime/R1 suite' >"$TICKET_BODY"
LANE_BODY='<!-- implement: ticket=#77 tier=implementer -->

<!-- check-table -->
| Requirement | Test tier | Result | Evidence |
| --- | --- | --- | --- |
| runtime/R1 | suite | pass | tests/x.sh::a test@abcdef1 |'
ESC_SHA=e5ca9ee5ca9ee5ca9ee5ca9ee5ca9ee5ca9ee5ca
forge_pr 505 feat/y "$LANE_BODY"
emit kind=merge.land 'subject=pr:#9201' outcome=landed data.via=lane "data.merge_sha=$ESC_SHA" data.method=merge
emit kind=merge.outcome 'subject=pr:#9201' outcome=qa-failed data.ticket=T-90
LAND="$LANEKIT/scripts/land.kit.sh"
attempt 1 STUB_ISSUE_CREATE=store-fail STUB_PR_FILES=scripts/feature.sh 505 --lane
expect_status 4 "R2: the first lane run, its notice reported failed, holds (exit 4)"
_notices() { jq '[.[] | select(.title | test("lane escape: PR #9201"))] | length' "$FORGE/issues.json"; }
[ "$(_notices)" = 1 ]
_t_expect $? "R2: the fake forge did file the notice (the fixture is sound)" "$(_notices) notices filed"
NOTICE=$(jq -r '[.[] | select(.title | test("lane escape: PR #9201"))][0].number' "$FORGE/issues.json")
attempt 2 STUB_PR_FILES=scripts/feature.sh 505 --lane
[ "$(calls 'issue create' 2)" = 0 ] && [ "$(_notices)" = 1 ]
_t_expect $? "R2: the lane run retried in the same run files no second notice" \
	"the retry called issue create $(calls 'issue create' 2) time(s); $(_notices) notices on the forge"
[ "$(calls 'pr create')" = 1 ]
_t_expect $? "R2: and opens no second revert PR" "$(calls 'pr create') revert PRs opened"
_le=$(show 'pr:#9201' --kind lane.escape)
[ "$(printf '%s\n' "$_le" | grep -c '"kind":"lane.escape"')" = 1 ] && printf '%s\n' "$_le" | grep -qF "\"notice\":\"$NOTICE\""
_t_expect $? "R2: one lane.escape for pr:#9201, naming the notice the forge holds (#$NOTICE)" "lane.escape: $_le"
expect_out_has 'lane: escape pr:#9201 revert pr:#' "R2: and the retry says the escape is handled"
LAND="$KIT/scripts/land.kit.sh"
unset STUB_GIT_DIR STUB_BASE_TREE
TICKET_BODY=

# ---------------------------------------------------------------------------
banner "R1 each-outward-action-carries-its-idempotency-key-the-run-id-and-the-step"
# ---------------------------------------------------------------------------
_mk=$(key_in "$(grep '^ARGV: pr merge 505' "$STUB_LOG" | head -n 1)")
_rcall=$(jq -r '.[] | select(.headRefName == "revert/lane-escape-pr-9201") | .createArgs' "$FORGE/prs.json")
_ncall=$(jq -r '[.[] | select(.title | test("lane escape: PR #9201"))][0].createArgs // ""' "$FORGE/issues.json")
_rk=$(key_in "$_rcall")
_nk=$(key_in "$_ncall")
forge_pr 506
attempt 1 506
_mk2=$(key_in "$(grep '^ARGV: pr merge 506' "$STUB_LOG" | head -n 1)")
[ -n "$_mk2" ]
_t_expect $? "R1: the merge carries the key $RUN:<step>" "the merge call: $(grep '^ARGV: pr merge' "$STUB_LOG")"
[ -n "$_rk" ]
_t_expect $? "R1: a lane escape's revert PR carries the key $RUN:<step>" \
	"the revert PR's call: $_rcall"
[ -n "$_nk" ]
_t_expect $? "R1: a lane escape's notice issue carries the key $RUN:<step>" "the notice's call: $_ncall"
[ -n "$_mk2" ] && [ -n "$_rk" ] && [ -n "$_nk" ] && [ "$_mk2" != "$_rk" ] && [ "$_rk" != "$_nk" ] && [ "$_mk2" != "$_nk" ]
_t_expect $? "R1: the three steps are three different words (merge '$_mk2', revert '$_rk', notice '$_nk')" "two share a step, or one is missing"
[ -z "$_mk" ] || [ "$_mk" = "$_mk2" ]
_t_expect $? "R1: a lane merge's step is the merge's step" "the lane merge's step is '$_mk'"

# ---------------------------------------------------------------------------
banner "R3 a-key-the-forge-does-not-hold-is-acted-on-once"
# ---------------------------------------------------------------------------
forge_pr 502
attempt 1 STUB_MERGE=fail 502
[ "$T_STATUS" != 0 ]
_t_expect $? "R3: a merge the forge refused without acting does not exit 0" "it exited 0"
[ "$(jq -r '.[0].state' "$FORGE/prs.json")" = OPEN ]
_t_expect $? "R3: the PR is still open at the forge (the fixture is sound)" "it is not"
attempt 2 502
expect_status 0 "R3: the retry, its key not at the forge, lands the PR, exit 0"
[ "$(calls 'pr merge' 2)" = 1 ]
_t_expect $? "R3: with one merge call" "the retry called the merge $(calls 'pr merge' 2) time(s)"
[ -n "$(key_in "$(awk '$0 == "--- attempt 2" { on = 1 } on' "$STUB_LOG" | grep '^ARGV: pr merge')")" ]
_t_expect $? "R3: carrying its key, $RUN:<step>" "the merge call: $(grep '^ARGV: pr merge' "$STUB_LOG" | tail -n 1)"
[ "$(landed 502)" = 1 ]
_t_expect $? "R3: and one merge.land outcome=landed" "$(landed 502) landed merge.land"

# ---------------------------------------------------------------------------
banner "R4 an-unreachable-lookup-acts-on-nothing-and-fails-unknown-outcome"
# ---------------------------------------------------------------------------
forge_pr 503
attempt 1 STUB_MERGE=store-fail 503
attempt 2 STUB_FORGE_DOWN=1 503
[ "$T_STATUS" != 0 ]
_t_expect $? "R4: the retry, the forge unreachable, does not exit 0" "it exited 0"
[ "$(calls 'pr merge' 2)" = 0 ]
_t_expect $? "R4: and makes no merge call" "it called the merge"
expect_said 'unknown-outcome' "R4: and says the outcome unknown-outcome"
[ "$(landed 503)" = 0 ]
_t_expect $? "R4: and records no landing" "$(show 'pr:#503' --kind merge.land)"

# ---------------------------------------------------------------------------
banner "R5 a-release-run-failed-before-its-tag-is-re-run-once-by-the-script-under-a-keyed-merge-made-once"
# ---------------------------------------------------------------------------
forge_pr 504
attempt 1 STUB_VER_BEFORE=0.1.0 STUB_VER_AFTER=0.2.0 STUB_WATCH_RC=1 STUB_WATCH_RC_AFTER=0 504
expect_status 0 "R5: a release green on its one re-run lands, exit 0"
[ "$(calls 'run rerun 901 --failed')" = 1 ]
_t_expect $? "R5: the failed run is re-run once, by the landing script itself" "$(grep 'run rerun' "$STUB_LOG")"
show 'pr:#504' --kind merge.land | grep -F '"outcome":"landed"' | grep -qF '"reruns":"1"'
_t_expect $? "R5: counted in merge.land's data.reruns" "$(show 'pr:#504' --kind merge.land)"
[ "$(calls 'pr merge')" = 1 ] && [ -n "$(key_in "$(grep '^ARGV: pr merge' "$STUB_LOG")")" ]
_t_expect $? "R5: under one merge call, carrying its key" "the merge calls: $(grep '^ARGV: pr merge' "$STUB_LOG")"

# ---------------------------------------------------------------------------
banner "R21 the-landing-script-is-the-forward-listed-rust-and-its-own-suite-passes-against-it"
# ---------------------------------------------------------------------------
PATH="$PROGDIR:$(printf '%s\n' "$BASE_PATH" | sed "s|^$STUBDIR:||")"
grep -qx 'scripts/land.kit.sh [1-6] rust' "$KIT/scripts/port-inventory.kit.txt"
_t_expect $? "R21: the port inventory lists scripts/land.kit.sh rust" "its line: $(grep 'land.kit.sh' "$KIT/scripts/port-inventory.kit.txt")"
t_exec sh "$KIT/scripts/port-inventory.kit.sh" "$KIT"
expect_status 0 "R21: and the inventory checker holds the tree, the landing script's file the forward"
t_exec sh "$KIT/tests/land.test.sh"
expect_status 0 "R21: tests/land.test.sh passes, unchanged, against this tree's landing script"
[ "$T_STATUS" = 0 ] || printf '%s\n' "$T_OUT" | grep 'FAIL' | head -5 | sed 's/^/        > /'

t_done "land-idempotency"
