#!/bin/sh
# tests/lookup-edges.test.sh — the edges of `agentic-sdlc lookup` its approved
# suite, tests/lookup-idempotency.test.sh, leaves open (PRD-21, T-144;
# reliability/R1 to R4).
#
# - WITH NO RUN there is no key: the commit alone answers for a push, the
#   branch alone for an opening, and the line says so, never naming a key.
# - THE RUN is TRACE_RUN's, else the one open on the caller's stack, from any
#   directory of the checkout.
# - THE MARKER is read on a body's first line only, and /implement's REPEATED-FAILURE.md
#   spells it as the program reads it.
# - A PULL REQUEST WITH NO BODY, null at the forge, holds no marker.
# - A STRANGER'S pull request, open from the branch, is never this run's.
# - A REMOTE that lists its branches and then answers no more is unknown,
#   never "not found".
# - A BRANCH whose name a query would cut is asked for whole.
# - UNKNOWN-OUTCOME under a run records one note naming the key; no other
#   answer records anything.
# - A CALLER ERROR is exit 2, never "not found".
#
# The program is built from this tree; no cargo, or a failed build, FAILS every
# case. The remote is a local bare repository and the forge a stub `gh`: no
# network. Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/lookup-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human
unset TRACE_RUN TRACE_PARENT TRACE_QUIET TRACE_SESSION POLICY_BASE AGENTIC_SDLC_SCRIPT GIT_DIR GIT_WORK_TREE

# A `#` and a `&` would end the query's value, unencoded.
BRANCH='fix/t-900-a#b&c'

banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
mkdir -p "$SCRATCH/bin"
ln -s "$BIN" "$SCRATCH/bin/agentic-sdlc"
# The real git, but for the one subcommand $FORGE/git-down names, which fails.
REAL_GIT=$(command -v git)
export REAL_GIT
cat >"$SCRATCH/bin/git" <<'EOS'
#!/bin/sh
[ "${1:-}" != "$(cat "$FORGE/git-down" 2>/dev/null)" ] || [ -z "${1:-}" ] || exit 128
exec "$REAL_GIT" "$@"
EOS
chmod +x "$SCRATCH/bin/git"
# The forge: $SCRATCH/body, when present, is the one open pull request's body,
# null when the file is empty, as the forge returns a pull request opened with
# none, and $SCRATCH/author its author's association, OWNER with none.
cat >"$SCRATCH/bin/gh" <<'EOS'
#!/bin/sh
printf '%s\n' "$2" >"$FORGE/asked"
[ ! -e "$FORGE/down" ] || exit 1
prev=
for a; do [ "$prev" != --jq ] || jqp=$a; prev=$a; done
if [ -e "$FORGE/body" ]; then
	jq -Rs --arg by "$(cat "$FORGE/author" 2>/dev/null || echo OWNER)" \
		'[{html_url: "https://forge.invalid/o/r/pull/7", author_association: $by, body: (if . == "" then null else . end)}]' "$FORGE/body"
else
	echo '[]'
fi | jq -r "$jqp"
EOS
chmod +x "$SCRATCH/bin/gh"
PATH="$SCRATCH/bin:$PATH"
FORGE=$SCRATCH
export PATH FORGE

# The clone carries the trace's scripts, as a consumer's does.
t_repo
mkdir -p "$REPO/scripts" "$REPO/deep/er"
cp "$ROOT"/scripts/*.sh "$REPO/scripts/"
git init -q --bare -b main "$SCRATCH/remote.git"
git -C "$REPO" remote add origin "$SCRATCH/remote.git"
git -C "$REPO" checkout -q -b "$BRANCH"
t_commit "$REPO" 'feat: a slice' >/dev/null
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)

# look <dir> <argument…> — the lookup in a directory of the clone.
look() {
	_l_dir=$1
	shift
	t_exec sh -c 'cd "$1" && shift && exec "$@"' sh "$REPO/$_l_dir" \
		env TRACE_DIR="$SCRATCH/trace" TRACE_SESSION=edges AGENTIC_SDLC_FEED=off agentic-sdlc lookup "$@" </dev/null
}
trace() { (cd "$REPO" && env TRACE_DIR="$SCRATCH/trace" TRACE_SESSION=edges sh scripts/trace.sh "$@"); }
notes() { cat "$SCRATCH"/trace/*.jsonl "$SCRATCH"/trace/*/*.jsonl 2>/dev/null | grep -c 'unknown-outcome'; }

banner "With no run, the commit and the branch answer, and the line says so"
look . push
expect_status 1 "no run: a commit the remote lacks is not found"
expect_out_has "push with no run open, looked up by its commit $HEAD_SHA alone" "no run: the line says the commit alone answered"
git -C "$REPO" push -q origin HEAD
look . push
expect_status 0 "no run: a commit the remote branch holds is found"
look . pr-open
expect_status 1 "no run: no pull request open from the branch is not found"
echo 'No marker here.' >"$SCRATCH/body"
look . pr-open
expect_status 0 "no run: a pull request open from the branch is found, marker or none"
expect_out_has "looked up by its branch $BRANCH alone https://forge.invalid/o/r/pull/7" "no run: the line says the branch alone answered, and its URL"

echo NONE >"$SCRATCH/author"
look . pr-open
expect_status 1 "no run: a stranger's pull request open from the branch is not found"
rm "$SCRATCH/author"
: >"$SCRATCH/body"
look . pr-open
expect_status 0 "no run: a pull request with a null body is found by its branch"
expect_out_has "looked up by its branch $BRANCH alone https://forge.invalid/o/r/pull/7" "no run: and its line names the branch and its URL"

banner "A remote that stops answering part way is unknown"
t_commit "$REPO" 'feat: a later slice' >/dev/null
git -C "$REPO" push -q origin HEAD
git -C "$REPO" reset -q --hard "$HEAD_SHA"
git -C "$REPO" update-ref "refs/remotes/origin/$BRANCH" "$HEAD_SHA"
look . push
expect_status 0 "a commit below the remote branch's tip is found"
[ "$(git -C "$REPO" rev-parse "refs/remotes/origin/$BRANCH")" = "$HEAD_SHA" ]
_t_expect $? "and the clone's own copy of that branch has not moved" "the lookup's fetch moved it"
echo fetch >"$SCRATCH/git-down"
look . push
expect_status 69 "the tip's history not fetched, it is unknown"
echo merge-base >"$SCRATCH/git-down"
look . push
expect_status 69 "the history not readable, it is unknown"
rm "$SCRATCH/git-down"

banner "A branch is asked for by its whole name"
grep -qF 'head={owner}%3Afix/t-900-a%23b%26c' "$SCRATCH/asked"
_t_expect $? "the # and the & in the branch's name reach the forge encoded" "it was asked: $(cat "$SCRATCH/asked")"
grep -qF 'state=open&' "$SCRATCH/asked"
_t_expect $? "and only an open pull request is asked for, never a closed one" "it was asked: $(cat "$SCRATCH/asked")"

banner "The run on the caller's stack names the key, from any directory"
OPEN=$(trace begin implement subject=ticket:#1 2>/dev/null)
look deep/er push
expect_status 0 "from a directory below the top, the push is found"
expect_out_has "found: $OPEN:push " "and its key is the open run's"

banner "The marker counts on the body's first line, as /implement writes it"
MARK=$(grep -o '<!-- idempotency: key=<run>:pr-open -->' "$ROOT/.agents/skills/implement/REPEATED-FAILURE.md" | head -1 | sed "s/<run>/$OPEN/")
[ -n "$MARK" ]
_t_expect $? "/implement's REPEATED-FAILURE.md spells the marker" "no '<!-- idempotency: key=<run>:pr-open -->' in it"
awk '/^8\. \*\*Open the pull request/ { on = 1 } /^9\. / { on = 0 } on' "$ROOT/.agents/skills/implement/SKILL.md" |
	grep -qF '`<!-- idempotency: key=<run>:pr-open -->`'
_t_expect $? "and /implement's step 8, which opens the pull request, writes the marker itself" "step 8 does not spell it"
printf '%s\n\nThe slice.\n' "$MARK" >"$SCRATCH/body"
look . pr-open
expect_status 0 "a body that opens with /implement's marker is found"
echo NONE >"$SCRATCH/author"
look . pr-open
expect_status 1 "the marker on a stranger's pull request is not"
rm "$SCRATCH/author"
printf 'The slice.\n\n%s\n' "$MARK" >"$SCRATCH/body"
look . pr-open
expect_status 1 "a body that quotes the marker further down is not"
: >"$SCRATCH/body"
look . pr-open
expect_status 1 "a null body, as the forge returns a pull request opened with none, is not"

banner "An unknown outcome under a run is one note"
[ "$(notes)" = 0 ]
_t_expect $? "found and not found record nothing" "$(notes) notes"
: >"$SCRATCH/down"
look . pr-open
expect_status 69 "the forge down, the opening's outcome is unknown"
[ "$(notes)" = 1 ]
_t_expect $? "and one note says so" "$(notes) notes"
cat "$SCRATCH"/trace/*.jsonl "$SCRATCH"/trace/*/*.jsonl 2>/dev/null | grep 'unknown-outcome' | grep -qF "\"key\":\"$OPEN:pr-open\""
_t_expect $? "naming the key" "no data.key in it"
trace end "$OPEN" outcome=ok >/dev/null 2>&1
look . pr-open
expect_status 69 "with no run it is unknown too"
[ "$(notes)" = 1 ]
_t_expect $? "and records nothing: there is no key to name" "$(notes) notes"

banner "A caller error is exit 2"
look .
expect_status 2 "no step"
look . merge
expect_status 2 "a step that is neither"
expect_said 'usage: agentic-sdlc lookup push|pr-open' "and it prints its usage"
look . push now
expect_status 2 "a second argument"
git -C "$REPO" checkout -q --detach
look . push
expect_status 2 "a detached HEAD has no branch to look up"

banner "The skills retry once, under the run the lookup reads"
for skill in implement pr-iterate; do
	grep -F -- '- **1, `not-found:`**' "$ROOT/.agents/skills/$skill/REPEATED-FAILURE.md" | grep -qF 'do not act again'
	_t_expect $? "/$skill ends at the second failure, never a third attempt" "its not-found line sets no end"
done
grep -F '**The marker' "$ROOT/.agents/skills/implement/REPEATED-FAILURE.md" | grep -qF 'scripts/trace.sh current'
_t_expect $? "/implement takes the marker's run from trace.sh current, as the lookup does" "it names another source"

t_done "lookup-edges"
