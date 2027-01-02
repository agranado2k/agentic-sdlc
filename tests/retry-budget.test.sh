#!/bin/sh
# tests/retry-budget.test.sh — a run gets at most 5 retries, then stops with
# `retry-budget` and files one item (PRD-21, T-145; reliability/R5 to R8, R21).
#
# WHAT IT HOLDS.
#
# - FIVE IN ALL (R6). Each retry is asked for through one program command,
#   which allows it and records it in the trace for its run. The five are the
#   run's, whatever step each repeats, whichever session asks, on whichever
#   day; sessions asking at once share them.
# - THE SIXTH STOPS THE RUN (R7). It is refused, the run ends with the outcome
#   `retry-budget`, and one item naming the run and its five retries is filed:
#   a factory inbox item in a factory project, else a forge issue to the
#   operator, else nothing, the stop said on stderr (D-05 decisions.md, T-141
#   (b)). A run files once, however often it asks again.
# - ONLY THE SKILLS' LOOPS RETRY (R5). /implement and /pr-iterate ask the
#   command before each retry; the lookup they then run asks for none. That
#   the broker never retries its own post is held already, by
#   tests/broker-idempotency.test.sh.
# - THE THIRD IDENTICAL FAILURE STILL ENDS A RUN FIRST (R8).
# - THE PORTED TRACE CARRIES IT (R21): the trace's forward and its readers take
#   the new record and the new outcome.
#
# WHAT IT ASSUMES, beyond the ticket's words. Approving this suite fixes it.
#
#  1. THE COMMAND is `agentic-sdlc retry <step>`, the step one lower-case word
#     (`push`, `pr-open`, `review-post`). It takes nothing else: the run is
#     TRACE_RUN's, else the one open on the caller's stack, as the lookup's is.
#     It allows or refuses, and performs no outward action but the one item.
#  2. ITS ANSWER is its exit status. 0: retry, and it is recorded; stdout says
#     `<n> of 5`. 1: the budget is spent, `retry-budget` said on either stream.
#     2: a caller error, a step that is no word or no open run to count
#     against. 69: the count cannot be had, so nobody can tell.
#  3. THE RECORD is an event of the kind `run.retry`, its run in `run` and its
#     step in `data.step`. These records alone are counted.
#  4. ASKED BEFORE THE LOOKUP: a retry is charged when it begins, so one whose
#     lookup finds the action done, or ends `unknown-outcome`, costs one of the
#     five. The `unknown-outcome` note the lookup or the broker writes is that
#     same retry and is not charged again.
#  5. THE COMMAND ENDS THE RUN ITSELF: one `run.end`, the run off its stack and
#     out of the open-run registry, whichever checkout asked. The skill's own
#     later `end` writes no second one.
#  6. ONCE THE RUN IS ENDED nothing more is recorded or filed for it. Asked
#     again by its id, a run ended `retry-budget` answers 1 as before; a run
#     ended any other way answers 2. So does no run open on a traced checkout:
#     allowing it would let a stopped run go on retrying unnamed.
#  7. AN UNCONFIGURED TRACE has no run to count, so the command allows the
#     retry, exit 0, says `not counted`, and writes and files nothing. Each
#     project with its trace off keeps the skills' retry as it is today.
#  8. A TRACE THAT IS CONFIGURED BUT CANNOT BE READ OR WRITTEN allows nothing:
#     69, nothing filed, the run left open.
#  9. THE OPERATOR a forge issue is addressed to is the lane policy's
#     `LANE_OPERATOR` at the base, by assignment; with none named, the shipped
#     state, the issue is filed unassigned.
# 10. THE SKILLS' RULE, the smallest that proves the order: in SKILL.md, or a
#     sidecar it links, one block names the command and says both `before` and
#     `retry`, `retried` or `again`; its first mention of `retry <step>` comes
#     before its first of `lookup <step>`; and it names `retry-budget`.
#     /implement asks for `push`, `pr-open` and `review-post`, /pr-iterate for
#     `push`. No sentence is pinned.
#
# NOT ASKED HERE: which checkout's inbox a linked worktree's item lands in; a
# second attempt at filing an item the forge refused outright; a factory
# project with no `factory` CLI.
#
# THE SEAM is the command line, run in a fixture project: a clone holding its
# own copies of the trace's forward and the policy reader and its own trace
# and lane policies, on a feature branch, with a local bare remote. Events are
# read by field, never by position, so a trace schema that adds fields changes
# nothing here.
#
# THE FAKES. The forge is a stub `gh` that keeps its issues: `issue create`
# files one, `issue list`, `issue view` and a GET of `…/issues` read them
# through the caller's own --jq program. Its search finds nothing, as a real
# forge's index lags what was just filed. It can take an issue and report a
# failure (take-fail), or answer nothing at all (forge-down). `factory` is a
# stub that writes the inbox item the real one would, with the next free id.
# Every agent CLI is a stub that fails. No network, and every trace is under
# the suite's scratch directory.
#
# The program is built from this tree: no cargo, or a failed build, FAILS
# every case. One banner per acceptance test, each named on T-145's
# `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/retry-budget.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human
unset POLICY_BASE AGENTIC_SDLC_SCRIPT GIT_DIR GIT_WORK_TREE
SCRATCH=$(cd "$SCRATCH" && pwd -P)

# --- the assumed contract -------------------------------------------------------
RETRY=retry
KIND=run.retry
OUTCOME=retry-budget
ALLOWED=0
REFUSED=1
CALLER=2
UNKNOWN=69
STEPS='push pr-open review-post comment-post merge'
OPERATOR=octo-operator

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
STUBDIR="$SCRATCH/bin"
mkdir -p "$STUBDIR" "$SCRATCH/home"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
	ln -s "$BIN" "$STUBDIR/agentic-sdlc"
else
	fail "$BIN"
	# Never the machine's own program, further down PATH.
	printf '#!/bin/sh\necho "the program did not build" >&2\nexit 99\n' >"$STUBDIR/agentic-sdlc"
fi

# --- the fakes ------------------------------------------------------------------
for cli in claude codex gemini opencode cursor-agent aider; do
	printf '#!/bin/sh\necho "stub %s: no agent runs in this suite" >&2\nexit 97\n' "$cli" >"$STUBDIR/$cli"
done

cat >"$STUBDIR/gh" <<'EOF'
#!/bin/sh
# The fake forge: one directory per issue under $WORLD/issues, its calls in
# $WORLD/gh.log.
printf '%s\n' "$*" >>"$WORLD/gh.log"
if [ -e "$WORLD/forge-down" ]; then
	echo 'error connecting to api.github.com' >&2
	exit 1
fi
jqp= ti= bo= as= se= prev=
for a; do
	case $a in
	--title=*) ti=${a#*=} ;; --body=*) bo=${a#*=} ;; --assignee=*) as=${a#*=} ;;
	--search=*) se=1 ;; --jq=*) jqp=${a#*=} ;;
	esac
	case $prev in
	--jq | -q) jqp=$a ;; --title | -t) ti=$a ;; --body | -b) bo=$a ;;
	--assignee | -a) as=$a ;; --search | -S) se=1 ;;
	--body-file | -F) if [ "$a" = - ]; then bo=$(cat); else bo=$(cat "$a"); fi ;;
	esac
	prev=$a
done
answer() { if [ -n "$jqp" ]; then jq -r "$jqp"; else jq .; fi; }
all() { cat "$WORLD"/issues/*/issue.json 2>/dev/null | jq -s 'sort_by(-.number)'; }
case "${1:-} ${2:-}" in
'issue create')
	n=901
	until mkdir "$WORLD/issues/$n" 2>/dev/null; do n=$((n + 1)); done
	jq -n --argjson n "$n" --arg t "$ti" --arg b "$bo" --arg a "$as" '{number: $n, title: $t, body: $b, state: "OPEN",
		author: {login: "octocat"}, assignees: (if $a == "" then [] else [{login: $a}] end), labels: [],
		createdAt: "2027-01-02T00:00:00Z", url: "https://forge.invalid/o/r/issues/\($n)"}' >"$WORLD/issues/$n/new"
	mv "$WORLD/issues/$n/new" "$WORLD/issues/$n/issue.json"
	[ ! -e "$WORLD/take-fail" ] || { echo 'gh: HTTP 502 Bad Gateway' >&2; exit 1; }
	echo "https://forge.invalid/o/r/issues/$n"
	;;
'issue list') if [ -n "$se" ]; then echo '[]'; else all; fi | answer ;;
'issue view')
	n=${3##*/}
	[ -f "$WORLD/issues/$n/issue.json" ] || { echo 'GraphQL: Could not resolve to an issue' >&2; exit 1; }
	answer <"$WORLD/issues/$n/issue.json"
	;;
'repo view') echo '{"nameWithOwner":"o/r","name":"r","owner":{"login":"o"},"defaultBranchRef":{"name":"main"}}' | answer ;;
'auth status') echo 'Logged in to github.com account octocat' ;;
'api user') echo '{"login":"octocat"}' | answer ;;
'api '*)
	case "$*" in
	*/issues*)
		all | jq '[.[] | {number, title, body, state: (.state | ascii_downcase), html_url: .url, user: .author,
			author_association: "OWNER", assignees}]' | answer
		;;
	*) echo 'gh: Not Found (HTTP 404)' >&2; exit 1 ;;
	esac
	;;
*) echo "stub gh: no answer for: $*" >&2; exit 1 ;;
esac
EOF

cat >"$STUBDIR/factory" <<'EOF'
#!/bin/sh
# The factory CLI's inbox: `inbox add <title> [--body -]` and `inbox ls`, in
# the nearest directory upwards that holds .factory/.
printf '%s\n' "$*" >>"$WORLD/factory.log"
dir=. json= body= words= title= sub= prev=
for a; do
	case $prev in
	-C | --dir) dir=$a prev=; continue ;;
	--body) [ "$a" != - ] || body=$(cat); prev=; continue ;;
	esac
	case $a in
	--json) json=1 ;; -C | --dir | --body) ;; --dir=*) dir=${a#*=} ;; --body=-) body=$(cat) ;; --all) ;;
	-*) echo "error: unexpected argument '$a' found" >&2; exit 2 ;;
	*) case $words in 0) sub=$a ;; 01) title=$a ;; '') [ "$a" = inbox ] || { echo "stub factory: no answer for: $*" >&2; exit 2; } ;; esac
		case $words in '') words=0 ;; *) words=${words}1 ;; esac ;;
	esac
	prev=$a
done
d=$(cd "$dir" && pwd) || exit 2
while [ ! -d "$d/.factory" ]; do
	[ "$d" != / ] || { echo 'error: no .factory/ here' >&2; exit 1; }
	d=$(dirname "$d")
done
box=$d/.factory/inbox
mkdir -p "$box"
case $sub in
add)
	[ -n "$title" ] || { echo 'error: a title is needed' >&2; exit 2; }
	n=1
	while id=$(printf 'IN-%02d' "$n"); ! (set -C; printf -- '---\nid: %s\ntitle: %s\ncreated: 2027-01-02\nstatus: raised\n---\n%s\n' "$id" "$title" "$body" >"$box/$id.md") 2>/dev/null; do n=$((n + 1)); done
	if [ -n "$json" ]; then
		jq -n --arg id "$id" '{ok: true, data: {id: $id, status: "raised", file: ".factory/inbox/\($id).md", target: null}, errors: []}'
	else
		echo "$id"
	fi
	;;
ls)
	for f in "$box"/*.md; do
		[ -f "$f" ] || continue
		jq -n --arg id "$(basename "$f" .md)" --arg t "$(sed -n 's/^title: //p' "$f" | head -n 1)" '{created: "2027-01-02", id: $id, status: "raised", target: null, title: $t}'
	done | if [ -n "$json" ]; then jq -s '{ok: true, data: {items: .}, errors: []}'; else jq -r '"\(.id)  \(.created)  \(.title)"'; fi
	;;
*) echo "stub factory: no answer for: $*" >&2; exit 2 ;;
esac
EOF
chmod +x "$STUBDIR"/*

# --- a world ----------------------------------------------------------------------
# world [factory] [no-operator] [untraced] — a case's own project at $REPO on a
# feature branch, its remote, its forge with no issue. Its trace is at $TR.
N=0
world() {
	N=$((N + 1))
	WORLD="$SCRATCH/world$N"
	mkdir -p "$WORLD/issues"
	: >"$WORLD/gh.log"
	t_repo
	TR="$REPO/.trace"
	mkdir -p "$REPO/scripts"
	cp "$ROOT/scripts/trace.sh" "$ROOT/scripts/policy.sh" "$REPO/scripts/"
	_w_trace=.trace _w_op=$OPERATOR
	for _w_a; do
		case $_w_a in
		no-operator) _w_op= ;;
		untraced) _w_trace= ;;
		factory) t_write "$REPO" .factory/project.yaml "id: fixture
name: fixture
stages:
  ticket: [proposed, ready, build, review, qa, done]
" ;;
		esac
	done
	t_write "$REPO" .gitignore '.trace/
'
	t_write "$REPO" scripts/trace.config.sh "TRACE_DIR='$_w_trace'
"
	t_write "$REPO" scripts/lane.config.sh "LANE_OPERATOR='$_w_op'
LANE_HOLD_PATTERNS=''
LANE_LAND_COMMAND=''
"
	t_commit "$REPO" 'chore: the fixture' >/dev/null
	git init -q --bare -b main "$WORLD/remote.git" &&
		git -C "$REPO" remote add origin "$WORLD/remote.git" &&
		git -C "$REPO" push -q origin main &&
		git -C "$REPO" remote set-head origin main &&
		git -C "$REPO" checkout -q -b feat/t-900-slice || fail "could not build the fixture project"
	t_write "$REPO" a.txt one
	t_commit "$REPO" 'feat: a slice' >/dev/null
	RUN=
}

# at <dir> <session> <run or ''> <cmd…> — the command there, as that session,
# TRACE_RUN naming the run when one is given. Streams and status as they are.
at() {
	_a_dir=$1 _a_session=$2 _a_run=$3
	shift 3
	env ${_a_run:+TRACE_RUN="$_a_run"} TRACE_SESSION="$_a_session" WORLD="$WORLD" PATH="$STUBDIR:$PATH" \
		HOME="$SCRATCH/home" XDG_STATE_HOME="$SCRATCH/home/state" GIT_CEILING_DIRECTORIES="$SCRATCH" \
		AGENTIC_SDLC_FEED=off sh -c 'cd "$1" && shift && exec "$@"' sh "$_a_dir" "$@" </dev/null
}
# ask <step> [<run>] — one retry asked for in the project, by session s-a; in
# T_OUT, T_ERR and T_STATUS. With no run named, the stack's open one answers.
ask() { t_exec at "$REPO" s-a "${2:-}" agentic-sdlc "$RETRY" "$1"; }
trace() { t_exec at "$REPO" s-a '' sh scripts/trace.sh "$@"; }
# begin — a run opened as a skill opens its own, its id in RUN.
begin() {
	trace begin implement subject=ticket:T-900
	RUN=$T_OUT
	[ -n "$RUN" ] || fail "the fixture: no run was begun: $T_ERR"
}
# spend <n> [<run>] — n retries asked for, the steps of STEPS in turn.
spend() {
	_s_n=0
	for _s_step in $STEPS; do
		[ "$_s_n" -lt "$1" ] || break
		_s_n=$((_s_n + 1))
		ask "$_s_step" "${2:-}"
		[ "$T_STATUS" = "$ALLOWED" ] || fail "retry $_s_n ($_s_step) was to be allowed, and exits $T_STATUS: $(printf '%s' "$T_ERR" | head -n 1)"
	done
}

# --- what a caller sees -------------------------------------------------------------
# events <jq condition> [<run>] — how many events of the run satisfy it.
events() {
	cat "$TR"/events/*.jsonl 2>/dev/null | jq -s --arg run "${2:-$RUN}" "[.[] | select(.run == \$run and ($1))] | length"
}
retries() { events ".kind == \"$KIND\"" "$@"; }
ends() { events '.kind == "run.end"' "$@"; }
issues() { cat "$WORLD"/issues/*/issue.json 2>/dev/null | jq -s length; }
inbox() { find "$REPO" "$WORLD" -path '*/.factory/inbox/*' -name '*.md' -type f | grep -c .; }
# item_text — everything filed, wherever it was.
item_text() {
	cat "$WORLD"/issues/*/issue.json 2>/dev/null | jq -r '.title, .body'
	find "$REPO" "$WORLD" -path '*/.factory/inbox/*' -name '*.md' -type f -exec cat {} +
}
# is <got> <wanted> <label>
is() {
	[ "$1" = "$2" ]
	_t_expect $? "$3" "expected $2, got ${1:-nothing}"
}
# stopped <label> — the run ended once, `retry-budget`, with five retries.
stopped() {
	is "$(events ".kind == \"run.end\" and .outcome == \"$OUTCOME\"")/$(ends)" 1/1 "$1: the run has one run.end, its outcome $OUTCOME"
	is "$(retries)" 5 "$1: and five retries recorded, the refused one not among them"
}
# filed <issues> <inbox items> <label>
filed() { is "$(issues) and $(inbox)" "$1 and $2" "$3 (forge issues and inbox items)"; }
# names_run — the one item names the run and each of its five retries.
names_run() {
	_nr_text=$(item_text)
	_nr_miss=
	for _nr_w in "$RUN" $STEPS; do
		printf '%s\n' "$_nr_text" | grep -qF -- "$_nr_w" || _nr_miss="$_nr_miss $_nr_w"
	done
	[ -z "$_nr_miss" ]
	_t_expect $? "$1: the item names the run and its five retries" "it does not name:$_nr_miss"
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
# asks_first <skill> <step> — the skills' rule.
asks_first() {
	# The command's own name is no word of the rule.
	skill_blocks "$1" | grep -F "agentic-sdlc $RETRY $2" | sed "s/agentic-sdlc $RETRY [a-z-]*//g" |
		grep -iw before | grep -Eiqw 'retry|retries|retried|retrying|again'
	_t_expect $? "R5: /$1 says to run 'agentic-sdlc $RETRY $2' before it retries" \
		"no block of its SKILL.md or a linked sidecar names the command with 'before' and 'retry'"
}
# before_lookup <skill> <step> — the retry asked for before it is looked up.
before_lookup() {
	skill_blocks "$1" | awk -v a="agentic-sdlc $RETRY $2" -v b="agentic-sdlc lookup $2" '
		{ t = t "\n" $0 }
		END { i = index(t, a); j = index(t, b); exit !(i && j && i < j) }'
	_t_expect $? "R5: and /$1 asks for it before 'agentic-sdlc lookup $2'" "the lookup is named first, or one of the two is not named"
}

# ---------------------------------------------------------------------------
banner "R6 a-run-is-allowed-five-retries-in-all-each-recorded-for-its-run"
# ---------------------------------------------------------------------------
world
begin
n=0
for step in $STEPS; do
	n=$((n + 1))
	# The third retry ended unknown-outcome, and the tool that found out wrote
	# its note: the same retry, not another.
	if [ "$n" = 4 ]; then
		trace emit kind=note subject=branch:feat/t-900-slice run="$RUN" outcome=unknown-outcome data.key="$RUN:review-post"
		expect_status 0 "the fixture: an unknown-outcome note is in the run"
	fi
	ask "$step"
	expect_status "$ALLOWED" "R6: retry $n of the run, of $step, is allowed"
	expect_out_has "$n of 5" "R6: and is counted as $n of 5"
	is "$(retries)/$(events ".kind == \"$KIND\" and .data.step == \"$step\"")" "$n/1" "R6: and recorded once, in the run, naming $step"
done
is "$(ends)" 0 "R6: five retries leave the run open"
filed 0 0 "R6: and file nothing"
FIRST=$RUN
trace begin --detached pr-iterate subject=pr:#900
RUN=$T_OUT
ask push "$RUN"
expect_status "$ALLOWED" "R6: another run has five of its own"
is "$(retries)/$(retries "$FIRST")" 1/5 "R6: and its retry is recorded under its own id"

# ---------------------------------------------------------------------------
banner "R6 a-resumed-session-counts-the-retries-already-recorded"
# ---------------------------------------------------------------------------
# Three retries one day; the next, another session in another checkout of the
# project takes the run up by its id.
world
begin
spend 3
mv "$TR/events/$(ls "$TR/events")" "$TR/events/2026-12-01.jsonl" || fail "the fixture: the events could not be dated back"
git -C "$REPO" worktree add -q -b feat/t-900-resumed "$WORLD/resumed" || fail "the fixture: no second checkout"
resumed() { t_exec at "$WORLD/resumed" s-b "$RUN" agentic-sdlc "$RETRY" "$1"; }
resumed comment-post
expect_status "$ALLOWED" "R6: the resumed session's first retry is allowed"
expect_out_has '4 of 5' "R6: and is the run's fourth"
resumed merge
expect_status "$ALLOWED" "R6: its second is allowed"
resumed push
expect_status "$REFUSED" "R7: its third, the run's sixth, is refused"
stopped "R7"
filed 1 0 "R7: one item is filed"
trace runs
expect_out_lacks "$RUN" "R7: the run is out of the open-run registry"
trace current
expect_out_lacks "$RUN" "R7: and off the stack of the checkout that began it"

# ---------------------------------------------------------------------------
banner "R6 sessions-asking-at-once-share-the-five-and-file-one-item"
# ---------------------------------------------------------------------------
for round in 1 2 3; do
	world
	begin
	for i in 1 2 3 4 5 6 7 8; do
		(
			at "$REPO" "s-$i" "$RUN" agentic-sdlc "$RETRY" push >"$WORLD/out.$i" 2>&1
			echo $? >"$WORLD/status.$i"
		) &
	done
	wait
	is "$(cat "$WORLD"/status.* | grep -cx "$ALLOWED") and $(cat "$WORLD"/status.* | grep -cx "$REFUSED")" '5 and 3' \
		"R6: of eight retries asked for at once, five are allowed and three refused (round $round)"
	stopped "R6"
	filed 1 0 "R7: and one item is filed between them"
done

# ---------------------------------------------------------------------------
banner "R6 a-retry-with-no-open-run-to-count-against-is-refused"
# ---------------------------------------------------------------------------
world
begin
ask push
expect_status "$ALLOWED" "R6: with its run open, a retry is allowed"
for step in '' Push 'a step' --force; do
	ask "$step"
	expect_status "$CALLER" "R6: the step '$step' is a caller error"
done
t_exec at "$REPO" s-a '' agentic-sdlc "$RETRY"
expect_status "$CALLER" "R6: and so is no step at all"
ask push not-a-run
expect_status "$CALLER" "R6: a TRACE_RUN that is no run id is refused, never read as the open run"
trace end "$RUN" outcome=ok
expect_status 0 "the fixture: the run is ended ok"
ask push "$RUN"
expect_status "$CALLER" "R6: a run already ended, its budget unspent, gets no retry"
expect_unsaid "$OUTCOME" "R6: and is not told its budget is spent"
ask push
expect_status "$CALLER" "R6: with no run open, a retry is refused"
is "$(retries)/$(ends)" 1/1 "R6: none of them is recorded, and the run ends once"
is "$(cat "$TR"/events/*.jsonl | jq -s "[.[] | select(.kind == \"$KIND\")] | length")" 1 "R6: nor is one recorded under no run"
filed 0 0 "R6: and nothing is filed"

# ---------------------------------------------------------------------------
banner "R6 with-the-trace-unconfigured-a-retry-is-allowed-and-not-counted"
# ---------------------------------------------------------------------------
world untraced
for n in 1 2 3 4 5 6; do
	ask push
	expect_status "$ALLOWED" "R6: retry $n with the trace off is allowed"
done
expect_said 'not counted' "R6: and says it is not counted"
assert_no_file "$TR"
filed 0 0 "R6: and nothing is filed"

# ---------------------------------------------------------------------------
banner "R6 a-trace-that-cannot-be-read-or-written-allows-no-retry"
# ---------------------------------------------------------------------------
world
begin
spend 1
was=$(cat "$TR"/SCHEMA)
echo 99 >"$TR/SCHEMA"
ask push
expect_status "$UNKNOWN" "R6: a trace whose SCHEMA the program cannot judge: the count is unknown, so no retry"
echo "$was" >"$TR/SCHEMA"
is "$(retries)/$(ends)" 1/0 "R6: nothing is recorded and the run stays open"
chmod 444 "$TR"/events/*.jsonl
chmod 555 "$TR/events"
if [ -w "$TR/events" ]; then
	skip "R6: a trace nobody can write: this user writes through any mode"
else
	ask push
	expect_status "$UNKNOWN" "R6: a trace that cannot be written: the retry cannot be recorded, so it is not allowed"
fi
chmod 755 "$TR/events"
chmod 644 "$TR"/events/*.jsonl
filed 0 0 "R6: and nothing is filed"
ask push
expect_status "$ALLOWED" "R6: the trace readable again, the retry is allowed"
expect_out_has '2 of 5' "R6: and is the run's second"

# ---------------------------------------------------------------------------
banner "R7 a-sixth-retry-is-refused-the-run-ends-retry-budget-and-one-item-is-filed"
# ---------------------------------------------------------------------------
world
begin
spend 5
ask push
expect_status "$REFUSED" "R7: the sixth retry is refused"
expect_said "$OUTCOME" "R7: and the answer says $OUTCOME"
stopped "R7"
filed 1 0 "R7: one item is filed"
names_run "R7"
trace runs
expect_out_lacks "$RUN" "R7: the run is out of the open-run registry"
# The skill closes its run on every hand-back, this one included.
trace end "$RUN" outcome=stopped reason='the retry budget is spent'
stopped "R7: the skill's own end after it"

# ---------------------------------------------------------------------------
banner "R7 a-second-refusal-in-the-same-run-files-nothing-more"
# ---------------------------------------------------------------------------
world
begin
spend 5
for n in 6 7 8; do
	ask pr-open "$RUN"
	expect_status "$REFUSED" "R7: retry $n is refused"
	expect_said "$OUTCOME" "R7: and the answer says $OUTCOME"
done
stopped "R7"
filed 1 0 "R7: three refusals file one item"
ask pr-open
expect_status "$CALLER" "R7: asked without naming the run, now closed, a retry is still not allowed"
filed 1 0 "R7: and files nothing"
# The forge takes the issue and reports a failure: the item is there.
world
begin
spend 5
: >"$WORLD/take-fail"
ask push "$RUN"
expect_status "$REFUSED" "R7: a filing reported failed changes no refusal"
rm "$WORLD/take-fail"
ask push "$RUN"
expect_status "$REFUSED" "R7: nor does the next one"
stopped "R7"
filed 1 0 "R7: an item the forge took and reported failed is not filed again"

# ---------------------------------------------------------------------------
banner "R7 the-item-goes-to-the-factory-inbox-else-the-operator-on-the-forge-else-stderr"
# ---------------------------------------------------------------------------
world factory
begin
spend 5
ask push
expect_status "$REFUSED" "R7: in a factory project the sixth is refused"
stopped "R7: in a factory project"
filed 0 1 "R7: its item is a factory inbox item, and no forge issue"
names_run "R7: in a factory project"
ask push "$RUN"
filed 0 1 "R7: and a second refusal adds no second one"
world
begin
spend 5
ask push
is "$(cat "$WORLD"/issues/*/issue.json 2>/dev/null | jq -r '.assignees[].login')" "$OPERATOR" \
	"R7: outside one it is a forge issue, assigned to the operator the lane policy names"
world no-operator
begin
spend 5
ask push
expect_status "$REFUSED" "R7: with no operator named the sixth is refused"
filed 1 0 "R7: and the forge issue is filed still"
names_run "R7: with no operator named"
world
begin
spend 5
: >"$WORLD/forge-down"
ask push
expect_status "$REFUSED" "R7: with no factory and no forge the sixth is refused"
stopped "R7: with neither"
filed 0 0 "R7: nothing is filed"
expect_err_has "$OUTCOME" "R7: and stderr says the stop"
expect_err_has "$RUN" "R7: naming the run"

# ---------------------------------------------------------------------------
banner "R5 the-two-skills-ask-for-each-retry-and-the-tools-they-call-ask-for-none"
# ---------------------------------------------------------------------------
T_OUT='' T_ERR=''
for step in push pr-open review-post; do asks_first implement "$step"; done
asks_first pr-iterate push
before_lookup implement push
before_lookup implement pr-open
before_lookup pr-iterate push
for skill in implement pr-iterate; do
	skill_blocks "$skill" | grep -qF "$OUTCOME"
	_t_expect $? "R5: /$skill names the stop, $OUTCOME" "neither its SKILL.md nor a linked sidecar does"
done
world
begin
ask push
expect_status "$ALLOWED" "R5: the command allows the retry"
ask pr-open
is "$(git -C "$WORLD/remote.git" for-each-ref --format='%(refname)')/$(grep -c 'pr create' "$WORLD/gh.log")" refs/heads/main/0 \
	"R5: and leaves the push and the opening to the skill"
: >"$WORLD/forge-down"
git -C "$REPO" remote set-url origin "$WORLD/gone.git"
for step in push pr-open; do
	t_exec at "$REPO" s-a '' agentic-sdlc lookup "$step"
	expect_status "$UNKNOWN" "R5: a $step lookup that cannot be made fails"
done
is "$(retries)" 2 "R5: and asks for no retry of its own"

# ---------------------------------------------------------------------------
banner "R8 three-identical-failures-end-the-run-first-and-the-budget-files-nothing"
# ---------------------------------------------------------------------------
# The skill's loop as it runs today, a retry asked for between two failures.
world
begin
echo 'FAIL: the same assertion' >"$WORLD/failure.log"
for n in 1 2 3; do
	at "$REPO" s-a '' sh "$ROOT/scripts/failure-signature.sh" sign a-suite "$WORLD/failure.log" >"$WORLD/signature"
	t_exec sh -c 'PATH="$1:$PATH" sh "$2" streak "$3" <"$4"' sh "$STUBDIR" "$ROOT/scripts/failure-signature.sh" "$WORLD/streak" "$WORLD/signature"
	case $T_OUT in "$n	a-suite	"*) _ok=0 ;; *) _ok=1 ;; esac
	_t_expect $_ok "R8: identical failure $n counts $n, retries or none between" "the counter does not say $n"
	[ "$n" = 3 ] || {
		ask push
		expect_status "$ALLOWED" "R8: a retry after it is allowed"
	}
done
trace end "$RUN" outcome=stopped reason='repeated identical failure'
expect_status 0 "R8: the third ends the run, as today"
is "$(events '.kind == "run.end" and .outcome == "stopped"')/$(ends)" 1/1 "R8: its outcome is stopped, not $OUTCOME"
ask push "$RUN"
expect_status "$CALLER" "R8: the ended run gets no third retry"
is "$(retries)/$(ends)" 2/1 "R8: its two retries stand, and it ends once"
filed 0 0 "R8: and nothing is filed for it"

# ---------------------------------------------------------------------------
banner "R21 the-ported-trace-takes-the-retry-record-and-the-retry-budget-outcome"
# ---------------------------------------------------------------------------
T_OUT='' T_ERR=''
grep -q '^scripts/trace\.sh [0-9]* rust$' "$ROOT/scripts/port-inventory.kit.txt"
_t_expect $? "R21: the trace is a ported tool, its sh file the forward" "the port inventory does not list scripts/trace.sh rust"
world
begin
spend 5
ask push
trace verify
expect_status 0 "R21: the trace's verify accepts a run the budget stopped"
expect_out_is '' "R21: and names no fault in it"
trace show --kind "$KIND"
expect_status 0 "R21: show reads the retries by their kind"
is "$(printf '%s\n' "$T_OUT" | grep -cF "$RUN")" 5 "R21: all five"
trace show --kind run.end
expect_out_has "$OUTCOME" "R21: and the run's end with its outcome"
trace begin implement subject=ticket:T-901
RUN=$T_OUT
trace end "$RUN" outcome="$OUTCOME"
expect_status 0 "R21: the forward's end takes the outcome $OUTCOME"
is "$(events ".kind == \"run.end\" and .outcome == \"$OUTCOME\"")" 1 "R21: and records it"

t_done "retry-budget"
