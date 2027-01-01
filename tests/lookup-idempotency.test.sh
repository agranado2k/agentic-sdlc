#!/bin/sh
# tests/lookup-idempotency.test.sh — a push and a pull request opening are
# looked up by their idempotency key before they are retried (PRD-21, T-144;
# reliability/R1 to R4).
#
# WHAT IT HOLDS.
#
# - A RETRY FINDS WHAT WAS ALREADY DONE (R2). A fake forge opens a pull
#   request and reports a failure: the retry finds it, by its key on its
#   branch, and opens no second one. A fake remote takes a push and reports a
#   failure: the retry finds the commit there and pushes no second time, also
#   once the remote branch has moved past it.
# - EACH ACTION CARRIES ITS KEY (R1). The lookup names `<run>:push` and
#   `<run>:pr-open`, the run TRACE_RUN's, found or not; both skills name the
#   idempotency key.
# - A KEY NOT FOUND IS ACTED ON ONCE (R3). A push or an opening refused
#   without being done, a later commit of the same run, a pull request on the
#   branch under another run's key, and one under this run's key on another
#   branch: none of them is found.
# - AN UNREACHABLE LOOKUP ACTS ON NOTHING (R4). The remote and the forge down:
#   the lookup fails `unknown-outcome`, though the clone's own copy of the
#   remote branch holds the commit, and nothing is pushed or opened.
# - THE TWO SKILLS ASK FIRST (R2). /implement says to run the lookup before a
#   retried push and before a retried opening, /pr-iterate before a retried
#   push.
#
# WHAT IT ASSUMES, beyond the ticket's words. Approving this suite fixes it.
#
# - THE COMMAND is `agentic-sdlc lookup <step>`, the step `push` or `pr-open`:
#   the ticket says "one program command" and names none. LOOKUP, PUSH_STEP
#   and OPEN_STEP below are the one place it is spelled.
# - It takes NO OTHER ARGUMENT: the run is TRACE_RUN's, the branch and the
#   commit are those of the checkout it runs in, the remote is `origin`.
# - ITS ANSWER is its exit status: 0 found, 1 not found, 69 the lookup could
#   not be made (the broker's status for the same outcome), with
#   `unknown-outcome` said on either stream. Its stdout names the key when it
#   is found and when it is not, and the pull request's URL when one is found;
#   the lines' form is the build's. A push has no body to carry a key in, so
#   the lookup's answer is where its key is read.
# - THE PULL REQUEST'S KEY sits in a hidden marker in its body, as the
#   broker's does: MARKER below, `key=<run>:pr-open` in an HTML comment of its
#   own. (The landing's `<!-- implement: … -->` line is matched byte for byte,
#   so it cannot hold the key.)
# - THE SKILLS' RULE, the smallest that proves the order: in SKILL.md, or a
#   sidecar it links, one block (a list item or a paragraph, with the fence
#   that follows it) names the command and says both `before` and `retry`,
#   `retried` or `again`. No sentence is pinned.
#
# THE RETRY IS THE SKILL'S, so the suite plays it: `retry` runs the lookup and
# then does what the ticket says for each answer — reuse, act once, or
# nothing. A first attempt acts with no lookup.
#
# THE FAKES. The remote is a bare repository in the case's own directory; a
# stub `git` passes every call to the real one and, for a `push`, logs it and
# can refuse it (refuse) or do it and then report a failure (take-fail),
# dropping the clone's tracking ref as a cut connection would. The forge is a
# stub `gh` over a JSON file of pull requests: `pr create`, `pr list`, `pr
# view` and `api …/pulls[?head=…]`, each read run through the caller's own
# --jq program. An unreachable forge is both at once: `gh` fails every call
# and `origin` names a path that does not exist. Each case has its own clone,
# remote, forge and trace directory. No network, ever; every agent CLI is a
# stub that fails.
#
# The program is built from this tree: no cargo, or a failed build, FAILS
# every case. One banner per acceptance test, each named on T-144's
# `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/lookup-idempotency.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human
unset TRACE_RUN TRACE_PARENT TRACE_QUIET POLICY_BASE AGENTIC_SDLC_SCRIPT GIT_DIR GIT_WORK_TREE
SCRATCH=$(cd "$SCRATCH" && pwd -P)

# --- the assumed contract -------------------------------------------------------
LOOKUP=lookup
PUSH_STEP=push
OPEN_STEP=pr-open
FOUND=0
NOT_FOUND=1
UNKNOWN=69
# MARKER <key> — the hidden marker a pull request's body opens with.
MARKER() { printf '<!-- idempotency: key=%s -->' "$1"; }

RUN=20270101T000000Z-4242-0a1b2c3d
OTHER_RUN=20261231T000000Z-4141-9f8e7d6c
BRANCH=feat/t-900-slice

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
STUBDIR="$SCRATCH/bin"
mkdir -p "$STUBDIR"
ln -s "$BIN" "$STUBDIR/agentic-sdlc"

# --- the fakes ------------------------------------------------------------------
for cli in claude codex gemini opencode cursor-agent aider; do
	printf '#!/bin/sh\necho "stub %s: no agent runs in this suite" >&2\nexit 97\n' "$cli" >"$STUBDIR/$cli"
	chmod +x "$STUBDIR/$cli"
done

REAL_GIT=$(command -v git)
export REAL_GIT
cat >"$STUBDIR/git" <<'EOF'
#!/bin/sh
[ "${1:-}" = push ] || exec "$REAL_GIT" "$@"
printf 'push\n' >>"$WORLD/log"
case $(cat "$WORLD/push-mode" 2>/dev/null) in
refuse) echo 'fatal: the remote end hung up unexpectedly' >&2; exit 128 ;;
take-fail)
	"$REAL_GIT" "$@" >/dev/null 2>&1
	"$REAL_GIT" update-ref -d "refs/remotes/origin/$BRANCH"
	echo 'fatal: the remote end hung up unexpectedly' >&2
	exit 128
	;;
esac
exec "$REAL_GIT" "$@"
EOF

cat >"$STUBDIR/gh" <<'EOF'
#!/bin/sh
# The fake forge: pull requests in $WORLD/prs.json, its calls in $WORLD/gh.log.
printf '%s\n' "$*" >>"$WORLD/gh.log"
[ "${1:-} ${2:-}" != 'pr create' ] || printf 'open\n' >>"$WORLD/log"
if [ -e "$WORLD/forge-down" ]; then
	echo 'error connecting to api.github.com' >&2
	echo 'check your internet connection or https://githubstatus.com' >&2
	exit 1
fi
P=$WORLD/prs.json
jqp= hd= st= ti= bo= prev=
for a; do
	case $prev in
	--jq | -q) jqp=$a ;; --head | -H) hd=$a ;; --state | -s) st=$a ;;
	--title | -t) ti=$a ;; --body | -b) bo=$a ;;
	--body-file) if [ "$a" = - ]; then bo=$(cat); else bo=$(cat "$a"); fi ;;
	esac
	prev=$a
done
# answer — the JSON on stdin through the caller's own jq program, if any.
answer() { if [ -n "$jqp" ]; then jq -r "$jqp"; else jq .; fi; }
case "${1:-} ${2:-}" in
'pr create')
	mode=$(cat "$WORLD/open-mode" 2>/dev/null)
	[ "$mode" != refuse ] || { echo 'gh: HTTP 502 Bad Gateway' >&2; exit 1; }
	jq --arg h "$hd" --arg t "$ti" --arg b "$bo" '(length + 701) as $n | . + [{number: $n, title: $t, body: $b,
		state: "OPEN", isDraft: false, headRefName: $h, baseRefName: "main", isCrossRepository: false,
		headRepositoryOwner: {login: "o"}, author: {login: "octocat"},
		url: "https://forge.invalid/o/r/pull/\($n)"}]' "$P" >"$P.new" && mv "$P.new" "$P"
	[ "$mode" != take-fail ] || { echo 'gh: HTTP 502 Bad Gateway' >&2; exit 1; }
	jq -r '.[-1].url' "$P"
	;;
'pr list')
	jq --arg h "$hd" --arg st "${st:-open}" '[.[] | select(($h == "" or .headRefName == $h)
		and ($st == "all" or (.state | ascii_downcase) == $st))]' "$P" | answer
	;;
'pr view')
	case ${3:-} in '' | -*) who=$("$REAL_GIT" symbolic-ref --short HEAD) ;; *) who=$3 ;; esac
	jq --arg w "$who" '[.[] | select(.headRefName == $w or (.number | tostring) == $w or .url == $w)] | last // empty' "$P" >"$P.one"
	[ -s "$P.one" ] || { echo "no pull requests found for branch \"$who\"" >&2; exit 1; }
	answer <"$P.one"
	;;
'repo view')
	echo '{"nameWithOwner":"o/r","name":"r","owner":{"login":"o"},"defaultBranchRef":{"name":"main"}}' | answer
	;;
'api '*)
	case "$*" in */pulls*) ;; *) echo 'gh: Not Found (HTTP 404)' >&2; exit 1 ;; esac
	h=$(printf '%s\n' "$*" | sed -n 's/.*head=\([^& ]*\).*/\1/p' | sed 's/%3A/:/g; s/%2F/\//g; s/^[^:]*://')
	s=$(printf '%s\n' "$*" | sed -n 's/.*state=\([a-z]*\).*/\1/p')
	jq --arg h "$h" --arg st "${s:-open}" '[.[] | select(($h == "" or .headRefName == $h)
		and ($st == "all" or (.state | ascii_downcase) == $st))
		| {number, title, body, state: (.state | ascii_downcase), html_url: .url, user: .author,
			author_association: "OWNER", head: {ref: .headRefName, label: ("o:" + .headRefName), repo: {full_name: "o/r"}},
			base: {ref: .baseRefName}}]' "$P" | answer
	;;
*) echo "stub gh: no answer for: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$STUBDIR/git" "$STUBDIR/gh"
PATH="$STUBDIR:$PATH"
export PATH WORLD BRANCH

# world — a case's own clone on BRANCH with one unpushed commit, its remote,
# its forge with no pull request, its trace directory and its log.
N=0
world() {
	N=$((N + 1))
	WORLD="$SCRATCH/world$N"
	mkdir -p "$WORLD/trace"
	: >"$WORLD/log"
	echo '[]' >"$WORLD/prs.json"
	t_repo
	"$REAL_GIT" init -q --bare -b main "$WORLD/remote.git" &&
		"$REAL_GIT" -C "$REPO" remote add origin "$WORLD/remote.git" &&
		"$REAL_GIT" -C "$REPO" push -q origin main &&
		"$REAL_GIT" -C "$REPO" checkout -q -b "$BRANCH" || fail "could not build the fixture clone"
	t_write "$REPO" a.txt one
	t_commit "$REPO" 'feat: a slice' >/dev/null
}
# mode <push|open> [refuse|take-fail] — how the fakes answer that action next.
mode() { printf '%s' "${2:-}" >"$WORLD/$1-mode"; }
# unreachable — the remote and the forge both stop answering.
unreachable() {
	: >"$WORLD/forge-down"
	"$REAL_GIT" -C "$REPO" remote set-url origin "$WORLD/gone.git"
}
# did <push|open> — how many times it was attempted in this case.
did() { grep -cx "$1" "$WORLD/log"; }
# remote_has — the remote branch's tip is the clone's HEAD.
remote_has() {
	[ "$("$REAL_GIT" -C "$WORLD/remote.git" rev-parse -q --verify "refs/heads/$BRANCH")" = "$("$REAL_GIT" -C "$REPO" rev-parse HEAD)" ]
}
prs() { jq length "$WORLD/prs.json"; }

# act <push|pr-open> [<run> [<branch>]] — the outward action itself, the
# opening's body carrying its key.
act() {
	case $1 in
	"$PUSH_STEP") (cd "$REPO" && git push -q -u origin HEAD) >/dev/null 2>&1 ;;
	"$OPEN_STEP")
		(cd "$REPO" && gh pr create --head "${3:-$BRANCH}" --base main --title 'feat: a slice' \
			--body "$(MARKER "${2:-$RUN}:$OPEN_STEP")
The slice, as the ticket says.") >/dev/null 2>&1
		;;
	esac
}
# look <step> [<run>] — the lookup, in the clone; its answer in T_OUT, T_ERR
# and T_STATUS.
look() {
	_l_step=$1 _l_run=${2:-$RUN}
	t_exec sh -c 'cd "$1" && shift && exec "$@"' sh "$REPO" \
		env TRACE_RUN="$_l_run" TRACE_DIR="$WORLD/trace" TRACE_CONFIG="$ROOT/scripts/trace.kit.config.sh" \
		AGENTIC_SDLC_FEED=off agentic-sdlc "$LOOKUP" "$_l_step" </dev/null
}
# retry <step> — the skill's retry: look first, then reuse, act or stop.
retry() {
	look "$1"
	[ "$T_STATUS" != "$NOT_FOUND" ] || act "$1"
}

# --- the skills' text -------------------------------------------------------------
# skill_docs <skill> — its SKILL.md and each sidecar that file links.
skill_docs() {
	_sd="$ROOT/.agents/skills/$1"
	echo "$_sd/SKILL.md"
	grep -o '](\([A-Z][A-Z-]*\.md\))' "$_sd/SKILL.md" | sed 's/^](//; s/)$//' | sort -u | while read -r _sd_f; do
		[ ! -f "$_sd/$_sd_f" ] || echo "$_sd/$_sd_f"
	done
}
# skill_blocks <skill> — one line per block: a list item or a paragraph,
# joined, with the fence that follows it.
skill_blocks() {
	skill_docs "$1" | while read -r _sb_f; do
		awk '
			function flush() { if (b != "") print b; b = ""; gap = 0 }
			/^[ \t]*```/ { fence = !fence; b = b " " $0; gap = 0; next }
			fence { b = b " " $0; next }
			/^[ \t]*$/ { gap = 1; next }
			gap || /^[ \t]*([-*]|[0-9]+\.)[ \t]/ || /^#/ { flush() }
			{ b = b " " $0 }
			END { flush() }' "$_sb_f"
	done
}
# looks_first <skill> <step> — the skills' rule.
looks_first() {
	skill_blocks "$1" | grep -F "agentic-sdlc $LOOKUP $2" | grep -iw before | grep -Eiqw 'retry|retries|retried|retrying|again'
	_t_expect $? "/$1 says to run 'agentic-sdlc $LOOKUP $2' before a retry" \
		"no block of its SKILL.md or a linked sidecar names the command with 'before' and 'retry'"
}
# skill_names <skill> <text> <label>
skill_names() {
	T_OUT='' T_ERR=''
	skill_blocks "$1" | grep -iqF "$2"
	_t_expect $? "$3" "neither its SKILL.md nor a linked sidecar says '$2'"
}

# ---------------------------------------------------------------------------
banner "R2 a-retried-opening-after-one-the-forge-took-finds-it-and-opens-no-second"
# ---------------------------------------------------------------------------
world
act "$PUSH_STEP"
mode open take-fail
act "$OPEN_STEP" && fail "the fixture: the opening was to be reported failed"
[ "$(prs)" = 1 ] && pass "the forge opened it and reported a failure (the fixture is sound)" || fail "the fixture: $(prs) pull requests"
mode open
retry "$OPEN_STEP"
expect_status "$FOUND" "R2: the lookup finds the pull request"
expect_out_has 'https://forge.invalid/o/r/pull/701' "R2: and prints its URL, the result to reuse"
[ "$(did open)" = 1 ] && [ "$(prs)" = 1 ]
_t_expect $? "R2: no second opening: one pull request" "$(did open) openings, $(prs) pull requests"

# ---------------------------------------------------------------------------
banner "R2 a-retried-push-after-one-the-remote-took-finds-it-and-pushes-no-second"
# ---------------------------------------------------------------------------
world
mode push take-fail
act "$PUSH_STEP" && fail "the fixture: the push was to be reported failed"
remote_has && pass "the remote took it and reported a failure (the fixture is sound)" || fail "the fixture: the remote does not hold the commit"
mode push
retry "$PUSH_STEP"
expect_status "$FOUND" "R2: the lookup finds the commit at the remote"
[ "$(did push)" = 1 ]
_t_expect $? "R2: no second push" "$(did push) pushes"
# Another clone pushes on top: the branch still holds the commit.
"$REAL_GIT" clone -q -b "$BRANCH" "$WORLD/remote.git" "$WORLD/other" 2>/dev/null &&
	"$REAL_GIT" -C "$WORLD/other" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false \
		-c core.hooksPath=.git/no-such-hooks commit -q --allow-empty -m 'chore: on top' &&
	"$REAL_GIT" -C "$WORLD/other" push -q origin "$BRANCH" || fail "the fixture: could not move the remote branch"
retry "$PUSH_STEP"
expect_status "$FOUND" "R2: nor when the remote branch has moved past the commit"
[ "$(did push)" = 1 ]
_t_expect $? "R2: still one push" "$(did push) pushes"

# ---------------------------------------------------------------------------
banner "R1 each-push-and-each-opening-carries-its-idempotency-key-the-run-id-and-the-step"
# ---------------------------------------------------------------------------
world
for step in "$PUSH_STEP" "$OPEN_STEP"; do
	look "$step"
	expect_out_has "$RUN:$step" "R1: not yet done, the $step lookup names its key"
	act "$step"
	look "$step"
	expect_out_has "$RUN:$step" "R1: done, it names the same key"
	look "$step" "$OTHER_RUN"
	expect_out_has "$OTHER_RUN:$step" "R1: another run's $step has another key"
done
for skill in implement pr-iterate; do
	skill_names "$skill" 'idempotency key' "R1: /$skill names the idempotency key"
done

# ---------------------------------------------------------------------------
banner "R3 a-key-that-is-not-found-is-acted-on-once"
# ---------------------------------------------------------------------------
world
mode push refuse
act "$PUSH_STEP"
mode push
retry "$PUSH_STEP"
expect_status "$NOT_FOUND" "R3: a push refused without being taken is not found, its branch not at the remote"
[ "$(did push)" = 2 ] && remote_has
_t_expect $? "R3: the retry pushes once, and the remote holds the commit" "$(did push) pushes in all, the refused one included"
# The same run pushes again later: the key is the same, the commit is not.
t_write "$REPO" a.txt two
t_commit "$REPO" 'fix: a review finding' >/dev/null
retry "$PUSH_STEP"
expect_status "$NOT_FOUND" "R3: a later commit of the same run is not found in the branch"
[ "$(did push)" = 3 ] && remote_has
_t_expect $? "R3: and is pushed once" "$(did push) pushes in all"
mode open refuse
act "$OPEN_STEP"
mode open
retry "$OPEN_STEP"
expect_status "$NOT_FOUND" "R3: an opening refused without being done is not found"
[ "$(did open)" = 2 ] && [ "$(prs)" = 1 ]
_t_expect $? "R3: the retry opens one pull request" "$(did open) openings in all, $(prs) pull requests"
world
act "$PUSH_STEP"
act "$OPEN_STEP" "$OTHER_RUN"
look "$OPEN_STEP"
expect_status "$NOT_FOUND" "R3: a pull request open on the branch under another run's key is not found"
world
act "$PUSH_STEP"
act "$OPEN_STEP" "$RUN" feat/t-901-another
look "$OPEN_STEP"
expect_status "$NOT_FOUND" "R3: nor is one under this run's key on another branch"

# ---------------------------------------------------------------------------
banner "R4 an-unreachable-lookup-acts-on-nothing-and-fails-unknown-outcome"
# ---------------------------------------------------------------------------
# Both actions were done and the clone's tracking ref holds the commit: only
# the remote and the forge can say so, and neither answers.
world
act "$PUSH_STEP"
act "$OPEN_STEP"
unreachable
for step in "$PUSH_STEP" "$OPEN_STEP"; do
	retry "$step"
	expect_status "$UNKNOWN" "R4: the $step lookup, nothing reachable, exits $UNKNOWN"
	expect_said 'unknown-outcome' "R4: and says unknown-outcome"
done
# Nothing done yet, nothing reachable: still unknown, never "not found".
world
unreachable
for step in "$PUSH_STEP" "$OPEN_STEP"; do
	retry "$step"
	expect_status "$UNKNOWN" "R4: a $step never done is unknown too, never not found"
done
[ "$(did push)" = 0 ] && [ "$(did open)" = 0 ]
_t_expect $? "R4: and nothing is pushed or opened" "$(did push) pushes, $(did open) openings"
for skill in implement pr-iterate; do
	skill_names "$skill" 'unknown-outcome' "R4: /$skill names the outcome unknown-outcome"
done

# ---------------------------------------------------------------------------
banner "R2 the-two-skills-run-the-lookup-before-a-retried-push-or-opening"
# ---------------------------------------------------------------------------
T_OUT='' T_ERR=''
looks_first implement "$PUSH_STEP"
looks_first implement "$OPEN_STEP"
looks_first pr-iterate "$PUSH_STEP"

t_done "lookup-idempotency"
