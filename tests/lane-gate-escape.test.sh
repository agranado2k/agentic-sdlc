#!/bin/sh
# tests/lane-gate-escape.test.sh — the low-risk lane holds a pull request
# whose branch carries a gate escape (PRD-19, T-138; gates/R9).
#
# WHAT IT HOLDS.
#
# - A `gate.escape` NAMING THE PR'S HEAD BRANCH HOLDS IT. The landing script
#   in lane mode reads the trace's `gate.escape` events and holds a pull
#   request whose head branch one of them names (`data.branch`, the branch
#   the mode switch writes — ADR-0058 clause 8): `lane: held gate-escape`
#   alone on stdout, exit 4, no merge call, and the hold recorded as every
#   hold is, one `merge.land` outcome=skipped data.via=lane
#   data.hold=gate-escape with the head commit (runtime/R91). A pull request
#   whose branch no `gate.escape` names — another branch, or one whose name
#   only begins like it — is judged as before, and lands.
# - `gate-escape` IS READ AFTER `escape` AND BEFORE `path`. A pull request
#   both an `escape` and a `gate-escape` hold apply to is held `escape`; one
#   that a `gate-escape` and a `path` hold apply to is held `gate-escape`.
# - THE DEMO FROM UC2. The program's own mode switch, `agentic-sdlc gate
#   check`, in a fixture repository whose gates policy names a gate
#   `enforce`, blocks twice on a branch and lets the third attempt through
#   with a `gate.escape`, into the trace the lane reads; the lane then holds
#   that branch's pull request with `gate-escape`.
#
# THE SEAM: the landing script's command line, `sh scripts/land.kit.sh <PR>
# --lane`, run from a COPY of the kit's scripts whose policy reader and risk
# rule are stubs (tests/land.test.sh section 24's arrangement): its exit,
# its stdout, what it asked the forge, and the trace afterwards — whichever
# implementation is behind the file (T-121 ports it to the program).
#
# THE FAKE FORGE is a stub `gh` first on PATH that keeps state, one JSON
# array of pull requests and one of issues under SCRATCH/forge, and runs the
# script's OWN `--jq` programs over it, as gh does; a stub `git` answers the
# landing's base and lane questions and passes the rest to the real git —
# tests/land.test.sh's arrangement, written again here so that held file is
# never edited. NO NETWORK. The program is built from this tree and put on
# PATH (the trace's writer, the mode switch, and after T-121 the landing
# script): no cargo, or a failed build, FAILS every case naming why.
#
# One banner per acceptance test, each named on T-138's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/lane-gate-escape.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
. "$KIT/tests/lib.sh"
t_init
t_as_human
unset TRACE_RUN TRACE_PARENT TRACE_QUIET POLICY_BASE TRACE_CONFIG

TRACE="$KIT/scripts/trace.sh"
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

# --- the lane ---------------------------------------------------------------------
LANEKIT="$SCRATCH/lanekit"
mkdir -p "$LANEKIT/scripts"
cp "$KIT"/scripts/*.sh "$LANEKIT/scripts/"
"$REAL_GIT" -C "$LANEKIT" init -q && t_git_identity "$LANEKIT" t t@t >/dev/null 2>&1 &&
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
LAND="$LANEKIT/scripts/land.kit.sh"
TICKET_BODY="$SCRATCH/ticket-77.md"
printf '%s\n' 'Covers: runtime/R1' 'Test-tier: runtime/R1 suite' >"$TICKET_BODY"
LANE_BODY='<!-- implement: ticket=#77 tier=implementer -->

<!-- check-table -->
| Requirement | Test tier | Result | Evidence |
| --- | --- | --- | --- |
| runtime/R1 | suite | pass | tests/x.sh::a test@abcdef1 |'

# gate_escape <branch> [<gate>] — one gate.escape in the trace, as the mode
# switch writes it, naming the branch.
gate_escape() {
	emit kind=gate.escape subject=tree:4b825dc642cb6eb9a060e54bf8d69288fbee4904 outcome=escaped \
		"data.gate=${2:-fixture-gate}" "data.branch=$1" data.blocks=20261201T000000Z-1-0000aaaa,20261201T000100Z-2-0000bbbb
}
# lane_held <PR> <token> <label> — the last run held with the token: exit 4,
# that line alone, no merge call, one merge.land skipped by the lane with the
# token and the head commit.
lane_held() {
	expect_status 4 "R9: $3: held, exit 4"
	expect_out_is "lane: held $2" "R9: $3: it prints lane: held $2, and nothing else"
	[ "$(calls 'pr merge')" = 0 ]
	_t_expect $? "R9: $3: no merge call" "the forge was asked to merge it"
	_lh=$(show "pr:#$1" --kind merge.land)
	[ "$(printf '%s\n' "$_lh" | grep -c .)" = 1 ] && printf '%s\n' "$_lh" | grep -qF '"outcome":"skipped"' &&
		printf '%s\n' "$_lh" | grep -qF '"via":"lane"' && printf '%s\n' "$_lh" | grep -qF "\"hold\":\"$2\"" &&
		printf '%s\n' "$_lh" | grep -qF "\"head\":\"$HEAD_OID\""
	_t_expect $? "R9: $3: one merge.land outcome=skipped data.via=lane data.hold=$2 with the head commit" "merge.land: $_lh"
}
lane_landed() {
	expect_status 0 "R9: $2: judged as before, it lands, exit 0"
	expect_out_has 'lane: landed' "R9: $2: lane: landed"
	[ "$(landed "$1")" = 1 ]
	_t_expect $? "R9: $2: one merge.land outcome=landed" "$(show "pr:#$1" --kind merge.land)"
}

# ---------------------------------------------------------------------------
banner "R9 a-pr-whose-branch-a-gate-escape-names-is-held-gate-escape-and-one-whose-branch-none-names-is-judged-as-before"
# ---------------------------------------------------------------------------
gate_escape feat/escaped
forge_pr 701 feat/escaped "$LANE_BODY"
attempt 1 STUB_PR_FILES=scripts/feature.sh 701 --lane
lane_held 701 gate-escape "a PR whose head branch a gate.escape names"
forge_pr 702 feat/clean "$LANE_BODY"
attempt 1 STUB_PR_FILES=scripts/feature.sh 702 --lane
lane_landed 702 "a PR whose branch no gate.escape names"
forge_pr 703 feat/escaped-too "$LANE_BODY"
attempt 1 STUB_PR_FILES=scripts/feature.sh 703 --lane
lane_landed 703 "a PR whose branch only begins like an escaped one"

# ---------------------------------------------------------------------------
banner "R9 gate-escape-is-read-after-escape-and-before-path"
# ---------------------------------------------------------------------------
gate_escape feat/both
forge_pr 711 feat/both "$LANE_BODY"
emit kind=lane.escape 'subject=pr:#9204' 'related=pr:#711' outcome=revert data.from=qa-failed \
	data.merge_sha=e5ca9ee5ca9ee5ca9ee5ca9ee5ca9ee5ca9ee5ca data.notice=9404 data.areas=none
attempt 1 STUB_PR_FILES=scripts/feature.sh 711 --lane
lane_held 711 escape "a PR an escape and a gate-escape hold both apply to"
gate_escape feat/pathy
forge_pr 712 feat/pathy "$LANE_BODY"
attempt 1 STUB_PR_FILES=scripts/land.kit.sh 712 --lane
lane_held 712 gate-escape "a PR a gate-escape and a path hold both apply to"

# ---------------------------------------------------------------------------
banner "R9 the-uc2-demo-an-enforced-gate-escapes-on-a-branch-and-the-lane-holds-its-pr-gate-escape"
# ---------------------------------------------------------------------------
t_repo
FX=$REPO
mkdir -p "$FX/scripts"
for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
	cp "$KIT/scripts/$_fs" "$FX/scripts/$_fs"
done
t_write "$FX" scripts/gates.config.sh 'GATE_DEMO_GATE=enforce
'
t_commit "$FX" "chore: base" >/dev/null
git -C "$FX" checkout -q -b feat/demo
printf "TRACE_DIR='%s'\n" "$TRACE_DIR" >"$SCRATCH/tpolicy.sh"
# gate_try — one attempt the demo gate judges blocked, through the mode switch,
# with the real git: the stub forge and git are for the landing alone.
GIT_PATH="$PROGDIR:$(printf '%s\n' "$BASE_PATH" | sed "s|^$STUBDIR:||")"
gate_try() {
	t_exec env -u TRACE_SESSION -u TRACE_RUN -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u POLICY_BASE \
		PATH="$GIT_PATH" HOME="$SCRATCH" AGENTIC_SDLC_FEED=off TRACE_CONFIG="$SCRATCH/tpolicy.sh" TRACE_DIR="$TRACE_DIR" \
		sh -c 'cd "$1" && exec agentic-sdlc gate check demo-gate --subject "tree:$(git write-tree)" --branch feat/demo --reason missing --base main' _ "$FX"
}
gate_try
expect_status 1 "R9: the demo gate, enforce, blocks the first attempt on feat/demo"
gate_try
expect_status 1 "R9: and the second"
gate_try
expect_status 0 "R9: and lets the third through"
show --kind gate.escape | grep -F '"gate":"demo-gate"' | grep -qF '"branch":"feat/demo"'
_t_expect $? "R9: with one gate.escape naming demo-gate and feat/demo, in the trace the lane reads" "$(show --kind gate.escape)"
forge_pr 721 feat/demo "$LANE_BODY"
attempt 1 STUB_PR_FILES=scripts/feature.sh 721 --lane
lane_held 721 gate-escape "UC2: the escaped branch's PR"

t_done "lane-gate-escape"
