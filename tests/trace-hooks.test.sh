#!/bin/sh
# tests/trace-hooks.test.sh — a Claude Code session leaves its usage in the trace.
#
# Ticket #251 of PRD #237: the Claude Code adapter gains three hooks and a
# transcript usage extractor, dormant for consumers, plus a kit-only settings
# file that wires them for THIS repo. ADR-0008 clause 8 is the record — the
# agent harness is the adapter's business, and only a never-shipped settings
# file turns it on here.
#
# WHAT THIS SUITE IS FOR. Three claims rot silently and each has cost a wave
# somewhere already:
#
#   1. THE POINTER AGREES WITH THE SCRIPT. The session-start hook writes the
#      per-toplevel pointer file `scripts/trace.sh` reads a session id back
#      from, and it derives that path itself. Two derivations of one path is a
#      coupling, so the assertion is not "a file appeared" but "a LATER emit
#      carries the session" — the only thing the pointer is for.
#   2. THE TOKEN SUMS ARE EXACT. A streamed assistant response is written once
#      per content block with the same `message.id`, so a sum that does not
#      de-duplicate is wrong by whatever streaming happened to do. The
#      fixtures' final `cost-state` line carries the agent harness's OWN
#      per-model rollup, and this suite reads that line as the ORACLE: the
#      session's usage plus the subagent's must equal it exactly. It is never
#      the source — the rollup also carries the vendor's cost figure, which
#      ADR-0008 clause 6 says the trace never stores.
#   3. EVERY HOOK EXITS 0. A hook is on the agent harness's critical path: a
#      non-zero exit or a word on stdout changes a session's behaviour, and
#      observability that can break a session is worse than none (PRD #237,
#      story 15). So every leg below asserts the exit status too — including
#      the two failure shapes, shape drift and a missing node.
#
# The fixtures are the #246 spike's capture (tests/fixtures/claude-code/README.md
# records the CLI build, the method and what was redacted). Their numbers are
# the assertion: main transcript 34 / 287 / 10793 / 37519, subagent transcript
# 34 / 156 / 17138 / 14968, and the rollup 68 / 443 / 27931 / 52487.
#
# Every case was driven RED first (hard rule 9), against no hooks at all.
#
# Usage: sh tests/trace-hooks.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
t_init

KIT="$ROOT"
HOOKS="$KIT/adapters/claude-code/hooks"
FIX="$KIT/tests/fixtures/claude-code"
EXTRACTOR="$HOOKS/transcript-usage.mjs"
TOOLREADER="$HOOKS/tool-payload.mjs"
SETTINGS="$KIT/.claude/settings.json"
TRACE="$KIT/scripts/trace.sh"
TODAY=$(date -u +%Y-%m-%d)

failures=0
SKIPPED=0
HAVE_NODE=0

# working_node_path — PATH with the directory of the first node that actually
# RUNS put in front. A version-manager shim (mise, asdf) first on PATH answers
# `command -v node` yet exits 1 on a config-parse error, and that error would
# become every usage leg's failure reason. Prints the PATH unchanged when no
# node runs.
working_node_path() {
	# A shim that runs today still re-reads its manager's config on every call,
	# and a leg that fakes HOME breaks it: pin the binary it execs.
	if _wn_real=$(node -p process.execPath 2>/dev/null) && [ -x "$_wn_real" ]; then
		printf '%s' "${_wn_real%/*}:$PATH"
		return 0
	fi
	_wn_ifs=$IFS
	IFS=:
	for _wn_d in $PATH; do
		[ -n "$_wn_d" ] && [ -x "$_wn_d/node" ] || continue
		if "$_wn_d/node" -e 0 >/dev/null 2>&1; then
			IFS=$_wn_ifs
			printf '%s' "$_wn_d:$PATH"
			return 0
		fi
	done
	IFS=$_wn_ifs
	printf '%s' "$PATH"
}
PATH=$(working_node_path)
export PATH
command -v node >/dev/null 2>&1 && HAVE_NODE=1

# --- fixture helpers ---------------------------------------------------------

# new_trace — a fresh, EMPTY trace directory, absolute so trace.sh takes it as
# given rather than resolving it against the root checkout. Sets TDIR.
new_trace() {
	TDIR=$(mktemp -d "$SCRATCH/trace.XXXXXX") || exit 2
}

# events — every line written to the trace so far, oldest file first.
events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }

# ev_of <kind> — the trace lines of that kind.
ev_of() { events | grep -F "\"kind\":\"$1\"" || :; }

# set_key <key> <value> — filter a pretty-printed payload on stdin, replacing
# one top-level string value. ANCHORED at the line's leading whitespace, so
# `transcript_path` never rewrites `agent_transcript_path` (they differ by a
# prefix, and an unanchored pattern matches the tail of the longer one).
set_key() {
	sed 's|^\([[:space:]]*\)"'"$1"'": "[^"]*"|\1"'"$1"'": "'"$2"'"|'
}

# num <line> <field> — an integer field's value, or empty.
num() { printf '%s\n' "$1" | sed -n 's/.*"'"$2"'":\([0-9]*\).*/\1/p'; }

# str <line> <field> — a string field's value, or empty.
str() { printf '%s\n' "$1" | sed -n 's/.*"'"$2"'":"\([^"]*\)".*/\1/p'; }

# sum_tok <field> <kind> — that token field summed over every event of <kind>.
sum_tok() {
	ev_of "$2" | sed -n 's/.*"'"$1"'":\([0-9]*\).*/\1/p' |
		awk '{ s += $1 } END { print s + 0 }'
}

# rollup <key> — one number from the main transcript's final `cost-state`
# line: the agent harness's own per-model rollup, this suite's oracle.
#
# KEYED ON THE MODEL'S OWN BLOCK, not read off the whole line. A greedy `.*`
# takes the LAST match, which is one arbitrary model's number the day a
# two-model capture replaces this fixture — right today and silently wrong
# then (L-2, review of PR #291). `[^}]*` stops at the end of that model's
# object, so the number read is the number under $MODEL.
rollup() {
	sed -n '$p' "$FIX/transcript.redacted.jsonl" |
		sed -n 's/.*"'"$MODEL"'":{\([^}]*\)}.*/\1/p' |
		sed -n 's/.*"'"$1"'":\([0-9]*\).*/\1/p'
}

# no_node_path — PATH with node made unfindable, and nothing else touched.
# Scrubbing PATH outright would take sed, git and mkdir with it and prove only
# that a hook needs a shell. A directory that holds node is not dropped whole
# either: on a host where node sits beside sh (/usr/bin), that would lose sh
# too. It is replaced by a directory of symlinks to everything it held but
# node, built once under $SCRATCH and reused.
no_node_path() {
	_nn=
	_nn_i=0
	_nn_ifs=$IFS
	IFS=:
	for _nn_d in $PATH; do
		[ -n "$_nn_d" ] || continue
		_nn_i=$((_nn_i + 1))
		if [ -e "$_nn_d/node" ]; then
			_nn_s="$SCRATCH/no-node-path/$_nn_i"
			if [ ! -d "$_nn_s" ]; then
				mkdir -p "$_nn_s.tmp"
				for _nn_f in "$_nn_d"/*; do
					[ -e "$_nn_f" ] || continue
					[ "${_nn_f##*/}" = node ] && continue
					ln -s "$_nn_f" "$_nn_s.tmp/${_nn_f##*/}" 2>/dev/null
				done
				mv "$_nn_s.tmp" "$_nn_s"
			fi
			_nn_d=$_nn_s
		fi
		_nn="${_nn:+$_nn:}$_nn_d"
	done
	IFS=$_nn_ifs
	printf '%s' "$_nn"
}

SESSION=8fd7c235-bd26-4c7a-9ffd-586578d4b54b
AGENT=a7df5125ff7592e06
MODEL=claude-fable-5-1

# Working copies of the two transcripts, so a payload can name a real path.
cp "$FIX/transcript.redacted.jsonl" "$SCRATCH/main.jsonl"
cp "$FIX/subagent-transcript.redacted.jsonl" "$SCRATCH/sub.jsonl"

# ---------------------------------------------------------------------------
banner "1. The files exist and parse"
# ---------------------------------------------------------------------------
for f in hook.lib.sh session-start.sh session-end.sh subagent-stop.sh tool-post.sh; do
	if [ -f "$HOOKS/$f" ]; then
		expect_exit 0 "adapters/claude-code/hooks/$f parses under sh -n" -- sh -n "$HOOKS/$f"
	else
		fail "adapters/claude-code/hooks/$f does not exist"
	fi
done
if [ "$HAVE_NODE" = 1 ]; then
	expect_exit 0 "the extractor parses under node --check" -- node --check "$EXTRACTOR"
	expect_exit 0 "the tool payload reader parses under node --check" -- node --check "$TOOLREADER"
else
	echo "  skip  node is not on PATH — node --check not run"
fi

# ---------------------------------------------------------------------------
banner "2. SessionStart: the pointer a later emit reads, and the exported session"
# ---------------------------------------------------------------------------
new_trace
ENVF="$SCRATCH/session-env.sh"
: >"$ENVF"
set_key transcript_path "$SCRATCH/main.jsonl" <"$FIX/session-start.payload.json" >"$SCRATCH/start.json"
t_exec env TRACE_DIR="$TDIR" CLAUDE_ENV_FILE="$ENVF" \
	sh "$HOOKS/session-start.sh" <"$SCRATCH/start.json"
[ "$T_STATUS" = 0 ] && pass "the hook exits 0" || fail "the hook exited $T_STATUS: $T_ERR"
[ -z "$T_OUT" ] && pass "and says nothing on stdout — the agent harness reads that stream" ||
	fail "the hook printed on stdout: $T_OUT"

LINE=$(ev_of session.start | sed -n '1p')
[ -n "$LINE" ] && pass "one session.start event was appended" || fail "no session.start event in $TDIR"
[ "$(str "$LINE" subject)" = "session:$SESSION" ] &&
	pass "its subject is the payload's session id" ||
	fail "subject is '$(str "$LINE" subject)', not session:$SESSION"

# THE COUPLING CHECK. The pointer is only worth writing if scripts/trace.sh
# reads it back — the hook derives that path itself, and one derivation
# drifting from the other is invisible in any check that only looks for a file.
t_exec env TRACE_DIR="$TDIR" TRACE_CONFIG="$KIT/scripts/trace.config.sh" \
	sh "$TRACE" emit kind=note reason='after the hook'
NOTE=$(ev_of note | sed -n '1p')
[ "$(str "$NOTE" session)" = "$SESSION" ] &&
	pass "a later emit from this working tree carries the session — the pointer is where trace.sh looks" ||
	fail "a later emit carried session '$(str "$NOTE" session)', so the pointer is not where trace.sh reads it"

grep -q "export TRACE_SESSION='$SESSION'" "$ENVF" &&
	pass "the export was appended to the file CLAUDE_ENV_FILE names, single-quoted" ||
	fail "no quoted 'export TRACE_SESSION=$SESSION' in $ENVF: $(cat "$ENVF")"
# And it is really shell that defines that variable and nothing else.
SOURCED=$(sh -c ". '$ENVF' && printf '%s' \"\$TRACE_SESSION\"" 2>&1)
[ "$SOURCED" = "$SESSION" ] &&
	pass "and sourcing the file sets TRACE_SESSION to exactly the session id" ||
	fail "sourcing the env file produced '$SOURCED'"

# The env-file facility is the agent harness's, and the #246 spike could not
# establish it for a resumed session. With no CLAUDE_ENV_FILE the pointer
# alone must still carry the identity.
new_trace
t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-start.sh" <"$SCRATCH/start.json"
[ "$T_STATUS" = 0 ] && pass "with no CLAUDE_ENV_FILE set the hook still exits 0" ||
	fail "the hook exited $T_STATUS with no env file: $T_ERR"
t_exec env TRACE_DIR="$TDIR" TRACE_CONFIG="$KIT/scripts/trace.config.sh" \
	sh "$TRACE" emit kind=note reason='pointer only'
[ "$(str "$(ev_of note | sed -n '1p')" session)" = "$SESSION" ] &&
	pass "and the pointer alone still names the session on a later emit" ||
	fail "without the env file the session was lost"

# ---------------------------------------------------------------------------
banner "3. SessionEnd: one usage event per model, the streamed duplicate counted once"
# ---------------------------------------------------------------------------
new_trace
set_key transcript_path "$SCRATCH/main.jsonl" <"$FIX/session-end.payload.json" >"$SCRATCH/end.json"
if [ "$HAVE_NODE" = 1 ]; then
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end.json"
	[ "$T_STATUS" = 0 ] && pass "the hook exits 0" || fail "the hook exited $T_STATUS: $T_ERR"
	[ -z "$T_OUT" ] && pass "and says nothing on stdout" || fail "stdout carried: $T_OUT"

	[ "$(ev_of session.usage | wc -l | tr -d ' ')" = 1 ] &&
		pass "exactly one session.usage event — one model ran" ||
		fail "expected one session.usage event, got $(ev_of session.usage | wc -l)"
	U=$(ev_of session.usage | sed -n '1p')
	[ "$(str "$U" model)" = "$MODEL" ] && pass "it names the model the transcript names" ||
		fail "model is '$(str "$U" model)'"
	[ "$(str "$U" subject)" = "session:$SESSION" ] && pass "and carries the session as its subject" ||
		fail "subject is '$(str "$U" subject)'"
	# The four numbers, exact. De-duplicating by message.id gives these;
	# summing every assistant LINE gives 36 / 526 / 21036 / 51157, which is the
	# wrong implementation this assertion exists to catch.
	for pair in tok_in=34 tok_out=287 tok_cache_w=10793 tok_cache_r=37519; do
		f=${pair%=*}
		want=${pair#*=}
		got=$(num "$U" "$f")
		[ "$got" = "$want" ] && pass "$f is $want" || fail "$f is '$got', expected $want"
	done
	[ -n "$(ev_of session.end)" ] && pass "and a session.end event closes the session" ||
		fail "no session.end event"
	E=$(ev_of session.end | sed -n '1p')
	[ "$(str "$E" subject)" = "session:$SESSION" ] && pass "session.end carries the same subject" ||
		fail "session.end subject is '$(str "$E" subject)'"
else
	echo "  skip  node is not on PATH — the usage legs need the extractor"
fi

# ---------------------------------------------------------------------------
banner "4. SubagentStop: the tokens come from agent_transcript_path"
# ---------------------------------------------------------------------------
new_trace
set_key transcript_path "$SCRATCH/main.jsonl" <"$FIX/subagent-stop.payload.json" |
	set_key agent_transcript_path "$SCRATCH/sub.jsonl" >"$SCRATCH/sub-stop.json"
grep -q "\"transcript_path\": \"$SCRATCH/main.jsonl\"" "$SCRATCH/sub-stop.json" &&
	grep -q "\"agent_transcript_path\": \"$SCRATCH/sub.jsonl\"" "$SCRATCH/sub-stop.json" &&
	pass "the fixture payload still names the two transcripts apart" ||
	fail "the payload rewrite collapsed the two transcript keys"
if [ "$HAVE_NODE" = 1 ]; then
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/sub-stop.json"
	[ "$T_STATUS" = 0 ] && pass "the hook exits 0" || fail "the hook exited $T_STATUS: $T_ERR"
	A=$(ev_of agent.stop | sed -n '1p')
	[ -n "$A" ] && pass "one agent.stop event was appended" || fail "no agent.stop event"
	[ "$(str "$A" subject)" = "agent:$AGENT" ] && pass "its subject is the agent id" ||
		fail "subject is '$(str "$A" subject)'"
	[ "$(str "$A" related)" = "session:$SESSION" ] &&
		pass "and it relates to the session that spawned it" ||
		fail "related is '$(str "$A" related)'"
	case $A in *'"agent_type":"general-purpose"'*) pass "the agent type is on the event's data map" ;;
	*) fail "no agent_type in the data map: $A" ;; esac
	# The subagent's OWN numbers, from its own file — not the parent's.
	for pair in tok_in=34 tok_out=156 tok_cache_w=17138 tok_cache_r=14968; do
		f=${pair%=*}
		want=${pair#*=}
		got=$(num "$A" "$f")
		[ "$got" = "$want" ] && pass "$f is $want (the subagent's transcript, not the parent's)" ||
			fail "$f is '$got', expected $want"
	done
else
	echo "  skip  node is not on PATH — the subagent usage leg needs the extractor"
fi

# ---------------------------------------------------------------------------
banner "5. The agent harness's own rollup is the oracle for both sums together"
# ---------------------------------------------------------------------------
# The final `cost-state` line holds the session's per-model rollup and it
# INCLUDES the subagents' tokens, which live in a file the session transcript
# never names. So the trace's two halves — session.usage from the session
# transcript, agent.stop from the subagent's — must add up to it exactly. This
# is the whole reason the fixture was captured with a subagent in it.
if [ "$HAVE_NODE" = 1 ]; then
	new_trace
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end.json" >/dev/null 2>&1
	env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/sub-stop.json" >/dev/null 2>&1
	for pair in tok_in:inputTokens tok_out:outputTokens \
		tok_cache_w:cacheCreationInputTokens tok_cache_r:cacheReadInputTokens; do
		f=${pair%:*}
		key=${pair#*:}
		want=$(rollup "$key")
		got=$(($(sum_tok "$f" session.usage) + $(sum_tok "$f" agent.stop)))
		[ -n "$want" ] || {
			fail "the fixture's cost-state line has no $key — the oracle moved"
			continue
		}
		[ "$got" = "$want" ] && pass "$f: session.usage + agent.stop = $want, the rollup's $key" ||
			fail "$f: the trace totals $got, the rollup says $want"
	done
else
	echo "  skip  node is not on PATH — the oracle leg needs the extractor"
fi

# ---------------------------------------------------------------------------
banner "6. Shape drift: the extractor exits 2, the hook records a failure and exits 0"
# ---------------------------------------------------------------------------
# A renamed usage key is the drift that matters most, because the honest
# alternative — treating a missing key as zero — produces a confident wrong
# number that nobody re-derives. `output_tokens_details` sits beside
# `output_tokens` in the real usage block, so the rename is anchored on the
# colon to move exactly one key.
sed 's/"output_tokens":/"output_tokenz":/g' "$SCRATCH/main.jsonl" >"$SCRATCH/drifted.jsonl"
grep -q '"output_tokenz":' "$SCRATCH/drifted.jsonl" && pass "the drifted fixture renames output_tokens" ||
	fail "the drift fixture was not built — nothing to test"
if [ "$HAVE_NODE" = 1 ]; then
	t_exec node "$EXTRACTOR" "$SCRATCH/drifted.jsonl"
	[ "$T_STATUS" = 2 ] && pass "the extractor exits 2 on a renamed usage key" ||
		fail "the extractor exited $T_STATUS on drifted input (stdout: $T_OUT)"
	case $T_ERR in *output_tokens*) pass "and names the key on stderr" ;;
	*) fail "stderr does not name the key: $T_ERR" ;; esac
	case $T_ERR in *"line 19"*) pass "and names the line it gave up on" ;;
	*) fail "stderr does not name the line: $T_ERR" ;; esac
	[ -z "$T_OUT" ] && pass "and prints no numbers — a partial sum is the failure mode" ||
		fail "the extractor printed numbers anyway: $T_OUT"

	new_trace
	set_key transcript_path "$SCRATCH/drifted.jsonl" <"$FIX/session-end.payload.json" >"$SCRATCH/end-drift.json"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-drift.json"
	[ "$T_STATUS" = 0 ] && pass "the hook still exits 0 — a trace failure is never a session failure" ||
		fail "the hook exited $T_STATUS on drifted input"
	F=$(ev_of session.usage | sed -n '1p')
	[ "$(str "$F" outcome)" = fail ] && pass "and emits session.usage with outcome=fail" ||
		fail "the usage event's outcome is '$(str "$F" outcome)': $F"
	case $F in *output_tokens*) pass "whose reason names the key that drifted" ;;
	*) fail "the reason does not name the key: $F" ;; esac
	[ -z "$(num "$F" tok_out)" ] && pass "and carries no token counts it could not read" ||
		fail "the fail event carried tokens: $F"
	[ -n "$(ev_of session.end)" ] && pass "and session.end is still emitted" || fail "no session.end after drift"
else
	echo "  skip  node is not on PATH — the drift legs need the extractor"
fi

# ---------------------------------------------------------------------------
banner "7. No node: the same shape, naming node"
# ---------------------------------------------------------------------------
# The kit's core is sh and git only; the extractor is the one part of this
# adapter with a runtime. A consumer without node must get a recorded reason,
# not a silent gap and not a broken session.
NONODE=$(no_node_path)
if env PATH="$NONODE" sh -c 'command -v node >/dev/null 2>&1'; then
	fail "the scrubbed PATH still finds node — the leg would prove nothing"
else
	pass "the scrubbed PATH finds no node"
	new_trace
	t_exec env PATH="$NONODE" TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end.json"
	[ "$T_STATUS" = 0 ] && pass "the hook exits 0 with no node on PATH" ||
		fail "the hook exited $T_STATUS with no node: $T_ERR"
	F=$(ev_of session.usage | sed -n '1p')
	[ "$(str "$F" outcome)" = fail ] && pass "and emits session.usage with outcome=fail" ||
		fail "the usage event's outcome is '$(str "$F" outcome)': $F"
	case $F in *node*) pass "whose reason names node" ;;
	*) fail "the reason does not name node: $F" ;; esac
	[ -n "$(ev_of session.end)" ] && pass "and session.end is still emitted" ||
		fail "no session.end without node"
fi

# ---------------------------------------------------------------------------
banner "8. Unconfigured is a working state, and a hook is silent about it"
# ---------------------------------------------------------------------------
# Every hook sets TRACE_QUIET=1 (ADR-0008 clause 2): the unconfigured note is
# a nudge for an operator running a command, and a hook runs unattended on
# every session start. A word on stderr per session is noise nobody asked for.
# TRACE_TOOLS=1 throughout: the three session hooks never read it, and the tool
# hook must be silent because TRACING is off rather than because its own switch
# is — two reasons for one silence, told apart.
for h in session-start session-end subagent-stop tool-post; do
	case $h in
	session-start) P="$SCRATCH/start.json" ;;
	session-end) P="$SCRATCH/end.json" ;;
	subagent-stop) P="$SCRATCH/sub-stop.json" ;;
	*) P="$FIX/tool-post.payload.json" ;;
	esac
	t_exec env TRACE_DIR= TRACE_TOOLS=1 sh "$HOOKS/$h.sh" <"$P"
	[ "$T_STATUS" = 0 ] && pass "$h.sh exits 0 with tracing off" || fail "$h.sh exited $T_STATUS"
	[ -z "$T_OUT" ] && [ -z "$T_ERR" ] && pass "$h.sh is silent on both streams with tracing off" ||
		fail "$h.sh spoke with tracing off — out: '$T_OUT' err: '$T_ERR'"
	# And an empty payload — a hook must not depend on a key being there.
	t_exec env TRACE_DIR= TRACE_TOOLS=1 sh "$HOOKS/$h.sh" </dev/null
	[ "$T_STATUS" = 0 ] && pass "$h.sh exits 0 on an empty payload" ||
		fail "$h.sh exited $T_STATUS on an empty payload: $T_ERR"
done

# A payload with no session id, traced: the hook records the absence rather
# than emitting an event nobody can join on, and still exits 0.
new_trace
t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-start.sh" </dev/null
[ "$T_STATUS" = 0 ] && pass "session-start.sh exits 0 on an empty payload with tracing on" ||
	fail "session-start.sh exited $T_STATUS"
N=$(ev_of session.start | sed -n '1p')
[ "$(str "$N" outcome)" = fail ] && pass "and records session.start outcome=fail instead of a subject it does not have" ||
	fail "the event's outcome is '$(str "$N" outcome)': $N"
[ -z "$(str "$N" subject)" ] && pass "with no subject invented for it" ||
	fail "a subject was invented: $(str "$N" subject)"

# ---------------------------------------------------------------------------
banner "9. The kit's settings file parses, and names only commands that exist"
# ---------------------------------------------------------------------------
if [ -f "$SETTINGS" ]; then
	pass ".claude/settings.json exists"
	if [ "$HAVE_NODE" = 1 ]; then
		expect_exit 0 ".claude/settings.json is JSON a real parser accepts" -- \
			node -e 'JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"))' "$SETTINGS"
	else
		echo "  skip  node is not on PATH — the JSON parse check needs it"
	fi
	# EVERY WIRED EVENT, TIED TO ITS OWN COMMAND — and the check shown failing.
	# An event-name grep and a command count are both satisfied by a settings
	# file whose new commands read the SHIPPED policy, which is empty: tool
	# capture would then write nothing while every assertion here stayed green
	# (M-5, review of PR #295). So the JSON is parsed, each event is tied to the
	# script it must run AND the policy it must select, and the same function is
	# run against a sabotaged copy that must FAIL — a check nobody has seen fail
	# is a claim.
	#
	# The while loop reads a FILE, not a pipe: a pipeline's loop runs in a
	# subshell and the count it kept would die with it.
	wiring_rows="$SCRATCH/wiring-252.txt"
	wiring_ok() {
		node -e 'const s = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
			for (const [ev, groups] of Object.entries(s.hooks || {}))
				for (const g of groups)
					for (const h of (g.hooks || []))
						console.log(ev + " " + String(h.command).replace(/\s+/g, " "));' \
			"$1" >"$wiring_rows" || return 1
		_w_bad=0
		while read -r _w_ev _w_cmd; do
			case $_w_ev in
			SessionStart) _w_want=session-start.sh ;;
			SessionEnd) _w_want=session-end.sh ;;
			SubagentStop) _w_want=subagent-stop.sh ;;
			PostToolUse | PostToolUseFailure) _w_want=tool-post.sh ;;
			# Four scripts on PreToolUse: the kill guard (#414), the spawn
			# guard (#627), the pending marker a denied call leaves behind
			# (#409), and the root guard
			# (#392). The root guard is no trace hook: its gate takes the trace
			# policy from the `env` block (ADR-0061, T-139), so it is held to its
			# script alone, and its own suite, tests/root-guard.test.sh, holds the
			# rest.
			PreToolUse)
				case $_w_cmd in
				*"/hooks/root-guard.sh"*) continue ;;
				*"/hooks/tool-pre.sh"*) _w_want=tool-pre.sh ;;
				*"/hooks/spawn-guard.sh"*) _w_want=spawn-guard.sh ;;
				*) _w_want=tool-pre-guard.sh ;;
				esac
				;;
			*)
				_w_bad=1
				continue
				;;
			esac
			case $_w_cmd in *"/hooks/$_w_want"*) ;; *) _w_bad=1 ;; esac
			case $_w_cmd in *'TRACE_CONFIG=scripts/trace.kit.config.sh'*) ;; *) _w_bad=1 ;; esac
		done <"$wiring_rows"
		[ "$_w_bad" = 0 ]
	}
	if [ "$HAVE_NODE" = 1 ]; then
		wiring_ok "$SETTINGS" &&
			pass "every wired event runs its own hook script through the kit's trace policy" ||
			fail "a wired event names the wrong script or reads the shipped empty policy: $(cat "$wiring_rows")"
		for ev in SessionStart SessionEnd SubagentStop PreToolUse PostToolUse PostToolUseFailure; do
			grep -q "^$ev " "$wiring_rows" && pass "it wires $ev" || fail "it does not wire $ev"
		done
		sed '/tool-post.sh/s|TRACE_CONFIG=scripts/trace.kit.config.sh ||' "$SETTINGS" \
			>"$SCRATCH/settings-sabotaged-252.json"
		[ "$(grep -c 'trace.kit.config.sh' "$SCRATCH/settings-sabotaged-252.json")" -lt \
			"$(grep -c 'trace.kit.config.sh' "$SETTINGS")" ] &&
			pass "the sabotaged copy really does drop the policy from the post-tool commands" ||
			fail "the sabotage changed nothing, so the probe below proves nothing"
		wiring_ok "$SCRATCH/settings-sabotaged-252.json" &&
			fail "the wiring check passes a file whose post-tool commands read the shipped OFF policy" ||
			pass "and the check FAILS on that copy — it is load-bearing"
	else
		for ev in SessionStart SessionEnd SubagentStop PreToolUse PostToolUse PostToolUseFailure; do
			grep -q "\"$ev\"" "$SETTINGS" && pass "it wires $ev" || fail "it does not wire $ev"
		done
		echo "  skip  node is not on PATH — the per-event wiring check needs a JSON parser"
	fi
	# Every command it names must resolve to a file in this tree, with
	# $CLAUDE_PROJECT_DIR standing for the repo root as the agent harness
	# substitutes it. A settings file naming a script nobody wrote is a hook
	# that fails on every session and says so only in a log.
	cmds=$(sed -n 's/.*"command"[[:space:]]*:[[:space:]]*"\(.*\)".*/\1/p' "$SETTINGS" | sed 's/\\"/"/g')
	[ -n "$cmds" ] && pass "it names at least one command" || fail "it names no command at all"
	# A `for` loop and not a pipeline: a `while read` in a pipeline runs in a
	# subshell, and every failure it counted would die with it.
	scripts=$(printf '%s\n' "$cmds" | tr ' ' '\n' | grep '/hooks/' | tr -d '"' || :)
	# Six events, nine commands, eight scripts: one script serves both
	# post-tool events, because the only difference between them is the
	# outcome it records; PreToolUse runs four — the kill guard (#414), the
	# spawn guard (#627), the pending marker a denied call leaves behind
	# (#409), and the root guard (#392).
	[ "$(printf '%s\n' "$scripts" | grep -c .)" = 9 ] &&
		pass "it names a hook script per wired command, nine in all" ||
		fail "it names $(printf '%s\n' "$scripts" | grep -c .) hook script(s), expected 9"
	for script in $scripts; do
		resolved=$(printf '%s' "$script" | sed "s|\\\$CLAUDE_PROJECT_DIR|$KIT|; s|\\\${CLAUDE_PROJECT_DIR}|$KIT|")
		[ -f "$resolved" ] && pass "${resolved#"$KIT"/} exists" ||
			fail "the settings file names $resolved, which does not exist"
	done
	# Reaching the KIT's own trace policy rather than the shipped empty one —
	# hard rule 10's arrangement, spelled in the one file that may name a
	# kit-only path because it never ships — is asserted per event above.
	grep -q 'TRACE_CONFIG=scripts/trace.kit.config.sh' "$SETTINGS" &&
		pass "and the kit-only policy path is in the file at all" ||
		fail "it does not set TRACE_CONFIG=scripts/trace.kit.config.sh — the hooks would read the empty shipped policy and write nothing"
else
	fail ".claude/settings.json does not exist"
fi

# ---------------------------------------------------------------------------
banner "10. The adapter stays dormant for a consumer"
# ---------------------------------------------------------------------------
# The hooks SHIP (adapters/ is not on the kit-only list) and must arrive inert:
# nothing in the tree may name them. The settings file is the only wiring, and
# it is kit-only — tests/adapters-demo.sh asserts a bootstrapped consumer has
# none, and tests/self-host.test.sh asserts it never leaks.
# Two files outside the adapter and its suite may name a hook path, and both
# earn it: the kit-only settings file, which is the wiring, and bootstrap.sh,
# whose KIT_ONLY note explains why the scripts ship and the wiring does not. A
# THIRD one is the thing to look at — it is how a dormant adapter quietly
# acquires a caller. The port inventory, scripts/port-inventory.kit.txt, is
# the one more namer the list admits: kit-only data that lists each hook's
# wave in the port to the program (PRD-18) and calls none of them.
# (That a CONSUMER receives no wiring is a different claim,
# and tests/adapters-demo.sh proves it against a real bootstrap.)
#
# THE TRACKED TREE, through `git grep`, not the working tree through `grep -r`:
# the claim is about what the kit SHIPS, and a scratch file left beside the
# checkout ships nowhere. The first draft read the working tree and went red on
# the PR body this very ticket's session left in the worktree (M-5, review of
# PR #291) — a suite that fails on an untracked file is failing about the
# wrong tree.
#
# It is a TRIPWIRE, not a proof: it matches the literal `claude-code/hooks/`,
# so a file that spells the same call as `$HOOKS/session-start.sh` walks past
# it. Widening that is a different check; catching a new plain caller is this
# one's job.
namers=$(git -C "$KIT" grep -lF 'claude-code/hooks/' -- . 2>/dev/null |
	grep -v '^adapters/' | grep -v '^tests/' || :)
unexpected=0
for f in $namers; do
	case $f in
	.claude/settings.json | bootstrap.sh | scripts/port-inventory.kit.txt) ;;
	*)
		fail "$f names a hook path, and only the settings file and bootstrap's note should"
		unexpected=$((unexpected + 1))
		;;
	esac
done
[ "$unexpected" = 0 ] &&
	pass "only the kit-only settings file and bootstrap's own note name the hooks" || :
case $namers in
*'.claude/settings.json'*) pass "and the settings file is one of them — the wiring exists" ;;
*) fail "no settings file names the hooks, so nothing wires them in this repo" ;;
esac
# The scan's own blind spot, made a check rather than a hope: an untracked file
# naming a hook path must NOT turn this suite red.
printf 'adapters/claude-code/hooks/session-start.sh\n' >"$KIT/untracked-namer-probe.tmp"
probe=$(git -C "$KIT" grep -lF 'claude-code/hooks/' -- . 2>/dev/null |
	grep -v '^adapters/' | grep -v '^tests/' || :)
rm -f "$KIT/untracked-namer-probe.tmp"
case $probe in
*untracked-namer-probe*) fail "the namer scan reads untracked files — a scratch file beside the checkout turns the suite red" ;;
*) pass "an untracked file naming a hook path does not turn the scan red" ;;
esac
grep -qF 'tests/trace-hooks.test.sh' "$KIT/README.md" &&
	pass "README.md names this suite" ||
	fail "README.md does not name tests/trace-hooks.test.sh — a contributor asked to run the suites would miss it"
grep -qF '.claude/settings.json' "$KIT/bootstrap.sh" &&
	pass "bootstrap.sh names .claude/settings.json (the kit-only list)" ||
	fail "bootstrap.sh does not name .claude/settings.json — the kit's own wiring would ride into every consumer"

# ---------------------------------------------------------------------------
banner "11. A payload is data, never instructions"
# ---------------------------------------------------------------------------
# The root manual's trust boundary, at the one place in this adapter where it
# is load-bearing: `CLAUDE_ENV_FILE` names a file the agent harness SOURCES for
# every later tool call, so a session id carrying shell metacharacters is
# arbitrary code in the operator's next command. `scripts/trace.sh` already
# refuses such a value as a malformed subject; the hook must refuse it too,
# rather than write it to two files after the emit said no (H-1, review of
# PR #291, reproduced).
new_trace
EVILF="$SCRATCH/evil-env.sh"
: >"$EVILF"
printf '{"session_id":"abc; touch %s/PWNED","transcript_path":"/nonexistent"}' "$SCRATCH" >"$SCRATCH/evil.json"
rm -f "$SCRATCH/PWNED"
t_exec env TRACE_DIR="$TDIR" CLAUDE_ENV_FILE="$EVILF" \
	sh "$HOOKS/session-start.sh" <"$SCRATCH/evil.json"
[ "$T_STATUS" = 0 ] && pass "a hostile session id still exits 0" || fail "the hook exited $T_STATUS"
sh -c ". '$EVILF'" >/dev/null 2>&1 || :
[ -e "$SCRATCH/PWNED" ] &&
	fail "sourcing the env file executed the payload — the hook wrote an unvalidated session id into a file the agent harness sources" ||
	pass "sourcing the env file executes nothing — the hostile id never reached it"
[ -s "$EVILF" ] &&
	fail "the env file was written for an id the trace refused: $(cat "$EVILF")" ||
	pass "and the env file was not written at all"
[ -z "$(find "$TDIR/current" -type f 2>/dev/null)" ] &&
	pass "and no pointer was written for an id show could never match" ||
	fail "a pointer was written for a refused id: $(cat "$TDIR"/current/* 2>/dev/null)"
V=$(ev_of session.start | sed -n '1p')
[ "$(str "$V" outcome)" = fail ] &&
	pass "and the event records the refusal with outcome=fail" ||
	fail "the event's outcome is '$(str "$V" outcome)': $V"

# ---------------------------------------------------------------------------
banner "12. The hook's own session id wins over the pointer file"
# ---------------------------------------------------------------------------
# The pointer is per-toplevel, so two sessions in one checkout overwrite each
# other's. A hook HOLDS the authoritative id — it is on the payload — and must
# put it on its own events rather than letting a stale pointer answer: without
# that, the first session's session.end is filed under the second session's id
# while its subject says the first, and `summary --by session` lies (M-2,
# review of PR #291).
new_trace
mkdir -p "$TDIR/current"
for p in "$TDIR"/current/*; do :; done
env TRACE_DIR="$TDIR" sh "$HOOKS/session-start.sh" <"$SCRATCH/start.json" >/dev/null 2>&1
# Now overwrite the pointer with ANOTHER session, as a second session start in
# the same checkout would, and close the first one.
for p in "$TDIR"/current/*; do [ -e "$p" ] && printf 'ffffffff-0000-0000-0000-000000000000\n' >"$p"; done
if [ "$HAVE_NODE" = 1 ]; then
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end.json" >/dev/null 2>&1
	env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/sub-stop.json" >/dev/null 2>&1
	for k in session.usage session.end agent.stop; do
		L=$(ev_of "$k" | sed -n '1p')
		[ "$(str "$L" session)" = "$SESSION" ] &&
			pass "$k carries the payload's own session, not the pointer's" ||
			fail "$k carries session '$(str "$L" session)', so a stale pointer answered for it"
	done
else
	echo "  skip  node is not on PATH — the usage legs need the extractor"
fi

# ---------------------------------------------------------------------------
banner "13. Node's own stderr never becomes a token count or a reason"
# ---------------------------------------------------------------------------
# The extractor's rows and node's diagnostics are two streams, and merging them
# means an ExperimentalWarning either feeds a garbage row to `emit` or is
# recorded as the reason a key drifted (M-1, review of PR #291). The fixture is
# a node that warns and then execs the real one.
if [ "$HAVE_NODE" = 1 ]; then
	REALNODE=$(command -v node)
	mkdir -p "$SCRATCH/warnbin"
	{
		printf '#!/bin/sh\n'
		printf 'echo "(node:999) ExperimentalWarning: something is experimental" >&2\n'
		printf 'exec %s "$@"\n' "$REALNODE"
	} >"$SCRATCH/warnbin/node"
	chmod +x "$SCRATCH/warnbin/node"

	new_trace
	env PATH="$SCRATCH/warnbin:$PATH" TRACE_DIR="$TDIR" \
		sh "$HOOKS/session-end.sh" <"$SCRATCH/end.json" >/dev/null 2>&1
	W=$(ev_of session.usage | sed -n '1p')
	[ "$(str "$W" model)" = "$MODEL" ] && [ "$(num "$W" tok_in)" = 34 ] &&
		pass "a warning on node's stderr leaves the row intact" ||
		fail "node's warning contaminated the row: $W"
	[ "$(ev_of session.usage | wc -l | tr -d ' ')" = 1 ] &&
		pass "and adds no second usage event" ||
		fail "node's warning produced $(ev_of session.usage | wc -l) usage events"

	new_trace
	env PATH="$SCRATCH/warnbin:$PATH" TRACE_DIR="$TDIR" \
		sh "$HOOKS/session-end.sh" <"$SCRATCH/end-drift.json" >/dev/null 2>&1
	W=$(ev_of session.usage | sed -n '1p')
	case $W in
	*ExperimentalWarning*) fail "the recorded reason is node's warning, not the key that drifted: $W" ;;
	*output_tokens*) pass "and a drift reason still names the key, not the warning" ;;
	*) fail "the drift reason names neither: $W" ;;
	esac
else
	echo "  skip  node is not on PATH — the warning legs need a real node to wrap"
fi

# ---------------------------------------------------------------------------
banner "14. A transcript's placeholder model never becomes a row"
# ---------------------------------------------------------------------------
# An API error is written as an assistant line whose model is a placeholder and
# whose counts are all zero. It passes every shape check, and `model` is a join
# column — so it would grow a row in every `summary --by model` that every
# later reader has to know to ignore (M-3, review of PR #291).
if [ "$HAVE_NODE" = 1 ]; then
	{
		cat "$SCRATCH/main.jsonl"
		printf '%s\n' '{"type":"assistant","isApiErrorMessage":true,"requestId":"req_err","message":{"id":"msg_err","model":"<synthetic>","usage":{"input_tokens":0,"output_tokens":0,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}'
	} >"$SCRATCH/synthetic.jsonl"
	t_exec node "$EXTRACTOR" "$SCRATCH/synthetic.jsonl"
	[ "$T_STATUS" = 0 ] && pass "a placeholder-model line does not make the extractor exit 2" ||
		fail "the extractor exited $T_STATUS on a placeholder line: $T_ERR"
	case $T_OUT in
	*'<synthetic>'*) fail "the placeholder model became a row: $T_OUT" ;;
	*) pass "and it produces no row of its own" ;;
	esac
	case $T_OUT in
	"$MODEL 34 287 10793 37519 2 msg_011CfLYV2YMEW5if4Ghh8U3S") pass "while the real model's numbers are untouched, and the placeholder is never the last message read" ;;
	*) fail "the real row changed: $T_OUT" ;;
	esac
else
	echo "  skip  node is not on PATH — the placeholder leg needs the extractor"
fi

# ---------------------------------------------------------------------------
banner "15. A transcript with no usage to read is a countable failure"
# ---------------------------------------------------------------------------
# The live gap this adapter documents — SubagentStop running before the
# subagent's transcript has its assistant line — must be countable from the
# trace, or the follow-up ticket that closes it has no acceptance (M-6, review
# of PR #291). Without outcome=fail it is indistinguishable from a subagent
# that genuinely spent nothing.
if [ "$HAVE_NODE" = 1 ]; then
	new_trace
	printf '{"type":"user","message":{"role":"user"}}\n' >"$SCRATCH/nousage.jsonl"
	set_key agent_transcript_path "$SCRATCH/nousage.jsonl" <"$SCRATCH/sub-stop.json" >"$SCRATCH/sub-nousage.json"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/sub-nousage.json"
	[ "$T_STATUS" = 0 ] && pass "the hook exits 0 when the transcript has no usage yet" ||
		fail "the hook exited $T_STATUS"
	G=$(ev_of agent.stop | sed -n '1p')
	[ "$(str "$G" outcome)" = fail ] &&
		pass "and the event carries outcome=fail, so the holes can be counted" ||
		fail "the event's outcome is '$(str "$G" outcome)': $G"
	case $G in *'"subject":"agent:'*) pass "while still naming the agent it could not price" ;;
	*) fail "the event lost its subject: $G" ;; esac
else
	echo "  skip  node is not on PATH — this leg needs the extractor"
fi

# ---------------------------------------------------------------------------
banner "16. A transcript path the agent harness abbreviated still opens"
# ---------------------------------------------------------------------------
# `hook_expand` turns a leading `~` into the home directory. The fixtures carry
# `~` because the REDACTION put it there, not because the agent harness emits
# it — the live capture's paths are absolute. So the branch guards a shape
# nothing here produces, which is exactly why it needs a case of its own rather
# than a comment (M-4, review of PR #291).
if [ "$HAVE_NODE" = 1 ]; then
	HOMEDIR=$(mktemp -d "$SCRATCH/fakehome.XXXXXX") || exit 2
	cp "$SCRATCH/main.jsonl" "$HOMEDIR/tilde.jsonl"
	set_key transcript_path '~/tilde.jsonl' <"$FIX/session-end.payload.json" >"$SCRATCH/end-tilde.json"
	new_trace
	t_exec env HOME="$HOMEDIR" TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-tilde.json"
	[ "$T_STATUS" = 0 ] && pass "a ~-prefixed transcript path exits 0" || fail "the hook exited $T_STATUS"
	T16=$(ev_of session.usage | sed -n '1p')
	[ "$(num "$T16" tok_in)" = 34 ] &&
		pass "and its tokens were read, so the ~ was expanded against HOME" ||
		fail "the ~ path was not opened: $T16"
else
	echo "  skip  node is not on PATH — this leg needs the extractor"
fi

# ---------------------------------------------------------------------------
banner "17. Tool capture is a switch of its own, and it ships OFF"
# ---------------------------------------------------------------------------
# Volume is the whole reason TRACE_TOOLS exists beside TRACE_DIR (ADR-0008
# clause 8): one tool call is the least decision-bearing line in the trace and
# there are hundreds of them in a session, so a project that wants its
# decisions traced must still SAY it wants its tool calls. The switch lives in
# the policy file, which ships with it empty, and the kit's never-shipped twin
# is what turns it on here.
#
# The shipped policy file is what answers below: no TRACE_CONFIG is set, so the
# hook discovers scripts/trace.config.sh exactly as scripts/trace.sh does from
# the same directory. That is the consumer's case, tested against the real file
# rather than a fixture of it.
TSESSION=a09ab9f2-8320-4e3b-8247-42e4c7f2b0d1
TUSE=toolu_01XTkTiAfuhWc79ZjF1HK9i7
TUSE_FAIL=toolu_01ULrFzD48yvC1ekTWobKfZZ
# The two payloads a tool call is made of, verbatim from the fixture: this is
# what `git hash-object` is asked about below, and the hook must store these
# bytes and no others.
TIN='{"command":"cat file.txt","description":"Print contents of file.txt"}'
TOUT='{"stdout":"hello","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":false}'
TERR='"Exit code 1\ncat: /nonexistent/nope: No such file or directory"'

# hash_of <text> — git's content hash of exactly those bytes, no trailing
# newline. The same hash scripts/trace.sh's blob store names a payload by, and
# the acceptance the ticket states.
hash_of() { printf '%s' "$1" | (unset GIT_DIR GIT_WORK_TREE && git hash-object --stdin); }

# blob_file <hash> — where a stored blob sits under the trace directory.
blob_file() { printf '%s/blobs/%s/%s' "$TDIR" "$(printf '%.2s' "$1")" "$1"; }

# tool_post <env…> — the hook, on the success fixture unless PAYLOAD says else.
tool_post() { t_exec env "$@" sh "$HOOKS/tool-post.sh" <"$PAYLOAD"; }

PAYLOAD="$FIX/tool-post.payload.json"

new_trace
tool_post TRACE_DIR="$TDIR"
[ "$T_STATUS" = 0 ] && pass "the hook exits 0 with the switch unset" ||
	fail "the hook exited $T_STATUS with the switch unset: $T_ERR"
[ -z "$T_OUT" ] && [ -z "$T_ERR" ] &&
	pass "and is silent on both streams — an unasked-for switch is not a nudge" ||
	fail "the hook spoke with the switch unset — out: '$T_OUT' err: '$T_ERR'"
[ -z "$(events)" ] &&
	pass "and appended NOTHING: the shipped policy file leaves TRACE_TOOLS empty" ||
	fail "the switch is off and an event was written anyway: $(events)"
[ ! -d "$TDIR/blobs" ] && pass "and stored no blob" ||
	fail "the switch is off and a blob was stored: $(find "$TDIR/blobs" -type f)"
grep -q "^TRACE_TOOLS=''" "$KIT/scripts/trace.config.sh" &&
	pass "scripts/trace.config.sh ships the switch empty" ||
	fail "scripts/trace.config.sh does not ship TRACE_TOOLS=''"
grep -q "^TRACE_TOOLS=1" "$KIT/scripts/trace.kit.config.sh" &&
	pass "and the kit's own twin turns it on for this repo" ||
	fail "scripts/trace.kit.config.sh does not set TRACE_TOOLS=1"

if [ "$HAVE_NODE" = 1 ]; then
	# The twin, read through the same seam the settings file uses.
	new_trace
	tool_post TRACE_DIR="$TDIR" TRACE_CONFIG="$KIT/scripts/trace.kit.config.sh"
	[ "$T_STATUS" = 0 ] && pass "with the kit's twin answering, the hook still exits 0" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	[ "$(ev_of tool.use | wc -l | tr -d ' ')" = 1 ] &&
		pass "and the twin's TRACE_TOOLS=1 produces one tool.use event" ||
		fail "expected one tool.use event through the twin, got $(ev_of tool.use | wc -l)"

	# The environment beats the file, both ways — the same precedence
	# scripts/trace.sh gives TRACE_DIR, so a suite and an operator can flip the
	# switch for one process without editing policy.
	new_trace
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	[ "$(ev_of tool.use | wc -l | tr -d ' ')" = 1 ] &&
		pass "TRACE_TOOLS=1 in the environment turns it on over an empty file" ||
		fail "the environment did not turn the switch on: $(events)"
	new_trace
	tool_post TRACE_DIR="$TDIR" TRACE_CONFIG="$KIT/scripts/trace.kit.config.sh" TRACE_TOOLS=
	[ -z "$(events)" ] &&
		pass "and TRACE_TOOLS= in the environment turns it off over a file that says 1" ||
		fail "the environment's OFF lost to the file: $(events)"
else
	echo "  skip  node is not on PATH — the capture legs need the payload reader"
fi

# ---------------------------------------------------------------------------
banner "18. One tool call is ONE event with TWO blobs"
# ---------------------------------------------------------------------------
# The shape the ticket states: the tool, its use id and the head of its input
# on the line; the FULL input and the FULL result in the blob store, named by
# git's hash of the bytes that were stored. One event per call, because a
# reader joining two half-events per tool call is the volume this switch exists
# to contain.
if [ "$HAVE_NODE" = 1 ]; then
	new_trace
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	[ "$T_STATUS" = 0 ] && pass "the hook exits 0" || fail "the hook exited $T_STATUS: $T_ERR"
	[ -z "$T_OUT" ] && pass "and says nothing on stdout — the agent harness reads that stream" ||
		fail "the hook printed on stdout: $T_OUT"
	[ "$(events | wc -l | tr -d ' ')" = 1 ] &&
		pass "exactly one event was appended, of any kind" ||
		fail "expected one event, got $(events | wc -l): $(events)"
	T=$(ev_of tool.use | sed -n '1p')
	[ -n "$T" ] && pass "and it is a tool.use event" || fail "no tool.use event: $(events)"
	[ "$(str "$T" subject)" = "session:$TSESSION" ] &&
		pass "its subject is the session, so \`show session:<id>\` reads the call" ||
		fail "subject is '$(str "$T" subject)', not session:$TSESSION"
	[ "$(str "$T" session)" = "$TSESSION" ] && pass "and it carries the session field too" ||
		fail "session is '$(str "$T" session)'"
	[ "$(str "$T" outcome)" = ok ] && pass "a PostToolUse payload records outcome=ok" ||
		fail "outcome is '$(str "$T" outcome)'"
	[ "$(str "$T" harness)" = claude-code ] && pass "and names the agent harness it came from" ||
		fail "harness is '$(str "$T" harness)'"
	[ "$(str "$T" tool)" = Bash ] && pass "data.tool is the tool's name" ||
		fail "data.tool is '$(str "$T" tool)'"
	[ "$(str "$T" tool_use_id)" = "$TUSE" ] && pass "data.tool_use_id is the payload's id" ||
		fail "data.tool_use_id is '$(str "$T" tool_use_id)'"

	# THE HEAD, inline: the input's first bytes, escaped by the trace's own
	# rules — which is why the assertion looks for the ESCAPED quotes.
	printf '%s\n' "$T" | grep -qF '"input_head":"{\"command\":\"cat file.txt' &&
		pass "data.input_head carries the head of the input, escaped" ||
		fail "data.input_head is not the escaped input: $T"

	# THE TWO BLOBS. Their names are git's hash of the payloads, and the stored
	# bytes are the payloads — both halves asserted, because a hash that
	# matches a file nobody can find is not a record of anything.
	IH=$(hash_of "$TIN")
	RH=$(hash_of "$TOUT")
	[ "$(str "$T" input_blob)" = "$IH" ] &&
		pass "data.input_blob is git's hash of the payload's tool_input" ||
		fail "data.input_blob is '$(str "$T" input_blob)', git says $IH"
	[ "$(str "$T" result_blob)" = "$RH" ] &&
		pass "data.result_blob is git's hash of the payload's tool_response" ||
		fail "data.result_blob is '$(str "$T" result_blob)', git says $RH"
	[ "$(cat "$(blob_file "$IH")" 2>/dev/null)" = "$TIN" ] &&
		pass "and the input blob holds those bytes, under blobs/<first two>/<hash>" ||
		fail "the input blob at $(blob_file "$IH") does not hold the input"
	[ "$(cat "$(blob_file "$RH")" 2>/dev/null)" = "$TOUT" ] &&
		pass "and the result blob holds the result's bytes" ||
		fail "the result blob at $(blob_file "$RH") does not hold the result"
	# A data value is a STRING in schema 1, so the size reads back as one.
	[ "$(str "$T" result_bytes)" = "$(printf '%s' "$TOUT" | wc -c | tr -d ' ')" ] &&
		pass "data.result_bytes is the result's size, so a reader knows before it opens" ||
		fail "data.result_bytes is '$(str "$T" result_bytes)', the result is $(printf '%s' "$TOUT" | wc -c | tr -d ' ') bytes"
	# Identical content is stored ONCE (craft §11), the store's whole promise.
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	[ "$(find "$TDIR/blobs" -type f | wc -l | tr -d ' ')" = 2 ] &&
		pass "the same call captured twice stores two blobs, not four" ||
		fail "re-capturing stored $(find "$TDIR/blobs" -type f | wc -l) blobs, expected 2"
else
	echo "  skip  node is not on PATH — the capture legs need the payload reader"
fi

# ---------------------------------------------------------------------------
banner "19. The adapter keeps no blob store of its own: it asks the shared script's"
# ---------------------------------------------------------------------------
# A tool call has two payloads and one event, and `emit` carries one blob — so
# the first cut of this hook landed both payloads itself, a second writer of a
# content-addressed store with its own staging, mode and hashing, and the review
# of PR #295 found three defects in exactly that duplication. Ticket #306 gave
# the shared script a `blob` subcommand (store, print `<hash> <bytes>`, write no
# event), and the hook now calls it. Two halves, both asserted: the hook's names
# are what `blob` prints for the same bytes, and nothing under the adapter still
# hashes a payload or names the store's layout.
if [ "$HAVE_NODE" = 1 ]; then
	new_trace
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	T19=$(ev_of tool.use | sed -n '1p')
	OWN=$(mktemp -d "$SCRATCH/trace-own.XXXXXX") || exit 2
	printf '%s' "$TIN" >"$SCRATCH/tool-input-252"
	OWNSAYS=$(env TRACE_DIR="$OWN" TRACE_CONFIG="$KIT/scripts/trace.config.sh" \
		sh "$TRACE" blob "$SCRATCH/tool-input-252" 2>/dev/null)
	[ -n "$OWNSAYS" ] && [ "${OWNSAYS%% *}" = "$(str "$T19" input_blob)" ] &&
		pass "the hook's input_blob is the name \`trace.sh blob\` prints for the same bytes: ${OWNSAYS%% *}" ||
		fail "the two disagree — the hook recorded '$(str "$T19" input_blob)', trace.sh blob printed '$OWNSAYS'"
	OWNREL=$(find "$OWN/blobs" -type f 2>/dev/null | sed -n '1p')
	OWNREL=${OWNREL#"$OWN"/}
	HOOKREL=$(blob_file "$(str "$T19" input_blob)")
	HOOKREL=${HOOKREL#"$TDIR"/}
	[ -n "$OWNREL" ] && [ "$OWNREL" = "$HOOKREL" ] &&
		pass "and it sits at the same path under both trace directories: $OWNREL" ||
		fail "the hook's blob is at '$HOOKREL', trace.sh stored it at '$OWNREL'"
else
	echo "  skip  node is not on PATH — the coupling leg needs the payload reader"
fi
# The store code is GONE from the adapter, not merely unused: the old helper
# or a `blobs/` path anywhere under hooks/, or a hash in the tool hook, is a
# second writer waiting to drift again. (hook.lib.sh still hashes one thing —
# the toplevel path the pointer file is keyed by, which is hook_pointer's
# coupling and not a payload.)
# `-e` twice rather than a BRE `\|`, which is a GNU extension: a grep without
# it would match nothing, and nothing is this check's PASS. For the same reason
# the files it reads must exist before an empty answer means anything.
[ -f "$HOOKS/tool-post.sh" ] && [ -f "$HOOKS/hook.lib.sh" ] && [ -f "$HOOKS/tool-payload.mjs" ] ||
	fail "the store-code check cannot read the adapter's hooks under $HOOKS"
STORE_CODE=$(grep -n -e 'blobs/' -e 'hook_blob' "$HOOKS"/*.sh "$HOOKS"/*.mjs
	grep -n 'git.*hash-object' "$HOOKS/tool-post.sh")
[ -z "$STORE_CODE" ] &&
	pass "no file under the adapter's hooks lands a payload, names the store's layout, or hashes a tool payload" ||
	fail "the adapter still carries blob store code: $STORE_CODE"

# ---------------------------------------------------------------------------
banner "20. A tool that failed says so, and its error is the result"
# ---------------------------------------------------------------------------
# PostToolUseFailure is a different event with a different payload: there is no
# `tool_response` on it at all, and the result is the `error` the agent harness
# recorded. One script serves both events, because the only difference is the
# outcome and which key the result came from.
if [ "$HAVE_NODE" = 1 ]; then
	new_trace
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	[ "$T_STATUS" = 0 ] && pass "the hook exits 0 on a failure payload" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	[ "$(events | wc -l | tr -d ' ')" = 1 ] && pass "and appends exactly one event" ||
		fail "expected one event, got $(events | wc -l)"
	FT=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$FT" outcome)" = fail ] && pass "whose outcome is fail" ||
		fail "outcome is '$(str "$FT" outcome)': $FT"
	[ "$(str "$FT" tool_use_id)" = "$TUSE_FAIL" ] && pass "and whose id is the failed call's" ||
		fail "data.tool_use_id is '$(str "$FT" tool_use_id)'"
	EH=$(hash_of "$TERR")
	[ "$(str "$FT" result_blob)" = "$EH" ] &&
		pass "the result blob is the error the agent harness recorded" ||
		fail "data.result_blob is '$(str "$FT" result_blob)', git says $EH for the error"
	[ "$(cat "$(blob_file "$EH")" 2>/dev/null)" = "$TERR" ] &&
		pass "and it holds the error's bytes, newline escape and all" ||
		fail "the result blob does not hold the error text"
	PAYLOAD="$FIX/tool-post.payload.json"
else
	echo "  skip  node is not on PATH — the failure leg needs the payload reader"
fi

# ---------------------------------------------------------------------------
banner "21. A payload far over the line cap still produces an event"
# ---------------------------------------------------------------------------
# The cap is craft §11's single write made checkable: scripts/trace.sh REFUSES
# an event over 4000 bytes rather than splitting it across two writes. A tool
# input is unbounded — a heredoc, a 40 KB patch — so a hook that put it on the
# line would lose the whole event for the calls that matter most. The blob is
# the answer, and this is the leg that proves the line stays short while
# nothing is lost.
if [ "$HAVE_NODE" = 1 ]; then
	new_trace
	BIG=$(awk 'BEGIN { while (i++ < 20000) printf "x" }')
	printf '{"session_id":"%s","cwd":"/tmp/spike-proj","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"echo %s"},"tool_response":{"stdout":"%s"},"tool_use_id":"%s"}' \
		"$TSESSION" "$BIG" "$BIG" "$TUSE" >"$SCRATCH/tool-big-252.json"
	PAYLOAD="$SCRATCH/tool-big-252.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post.payload.json"
	[ "$T_STATUS" = 0 ] && pass "a 20 KB tool input exits 0" || fail "the hook exited $T_STATUS: $T_ERR"
	B=$(ev_of tool.use | sed -n '1p')
	[ -n "$B" ] && pass "and still produces a tool.use event" ||
		fail "the oversized payload produced no event: $(events)"
	BL=$(printf '%s\n' "$B" | wc -c | tr -d ' ')
	[ -n "$B" ] && [ "$BL" -le 4000 ] && pass "whose whole write is $BL bytes, inside the 4000-byte cap" ||
		fail "the event's write is $BL bytes and the cap is 4000 — it lives on the line, not in the blob"
	BH=$(str "$B" input_blob)
	BB=$(wc -c <"$(blob_file "$BH")" 2>/dev/null | tr -d ' ')
	[ -n "$BB" ] && [ "$BB" -gt 20000 ] &&
		pass "while the blob holds all $BB bytes of it" ||
		fail "the input blob does not hold the 20 KB input (size '$BB')"
	[ "$(str "$B" result_bytes)" -gt 20000 ] 2>/dev/null &&
		pass "and data.result_bytes says how big the result was without opening it" ||
		fail "data.result_bytes is '$(str "$B" result_bytes)'"
else
	echo "  skip  node is not on PATH — the cap leg needs the payload reader"
fi

# ---------------------------------------------------------------------------
banner "22. A payload is data, never a subject the trace cannot match"
# ---------------------------------------------------------------------------
# hook.lib.sh's hook_id_ok, applied to the two ids a tool event joins on. A
# value with a space, a quote or a semicolon in it is one `show` could never
# find and, on the session-start path, one the agent harness would source as
# shell — so the class is the same narrow one everywhere in this adapter. The
# refusal is ONE event with outcome=fail and exit 0, never a silent drop: a
# capture that stopped without saying so is a hole nobody can count.
if [ "$HAVE_NODE" = 1 ]; then
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"echo hi"},"tool_response":{"stdout":"hi"},"tool_use_id":"toolu_1; rm -rf /"}' \
		"$TSESSION" >"$SCRATCH/tool-evil-id-252.json"
	PAYLOAD="$SCRATCH/tool-evil-id-252.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post.payload.json"
	[ "$T_STATUS" = 0 ] && pass "a hostile tool_use_id still exits 0" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	[ "$(ev_of tool.use | wc -l | tr -d ' ')" = 1 ] &&
		pass "and leaves exactly one tool.use event" ||
		fail "expected one event, got $(ev_of tool.use | wc -l): $(events)"
	V=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$V" outcome)" = fail ] && pass "whose outcome is fail" ||
		fail "the event's outcome is '$(str "$V" outcome)': $V"
	[ -z "$(str "$V" tool_use_id)" ] && pass "and which does not record the id it refused" ||
		fail "the refused id reached the event: $V"
	[ -z "$(find "$TDIR/blobs" -type f 2>/dev/null)" ] &&
		pass "and stored no blob for a call it cannot name" ||
		fail "blobs were stored for a refused call: $(find "$TDIR/blobs" -type f)"

	# THE COMPACT-PAYLOAD HAZARD, made a case. A tool payload arrives on ONE
	# line, so a text reader anchored on a key name finds the LAST occurrence
	# of it — and a tool result can quote anything, including this very trace's
	# own field names. A result that names another session must not re-file the
	# event under it.
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"cat payload.json"},"tool_response":{"stdout":"{\\"session_id\\":\\"ffffffff-0000-0000-0000-000000000000\\"}"},"tool_use_id":"%s"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-quoting-252.json"
	PAYLOAD="$SCRATCH/tool-quoting-252.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post.payload.json"
	Q=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$Q" session)" = "$TSESSION" ] &&
		pass "a result that quotes another session_id does not re-file the event" ||
		fail "the event was filed under '$(str "$Q" session)' — the payload's own text answered"
else
	echo "  skip  node is not on PATH — the refusal legs need the payload reader"
fi

# ---------------------------------------------------------------------------
banner "23. No node: a recorded reason, never a silent gap"
# ---------------------------------------------------------------------------
# The kit's core is sh and git only, and a tool payload needs a real parser for
# the reason transcript-usage.mjs gives: a tool result can contain the literal
# text of any key this hook reads. So the capture has a runtime, and a machine
# without it gets the same shape the usage path gets — one event, outcome=fail,
# naming node.
if env PATH="$NONODE" sh -c 'command -v node >/dev/null 2>&1'; then
	echo "  skip  the scrubbed PATH still finds node — the leg would prove nothing"
else
	new_trace
	tool_post PATH="$NONODE" TRACE_DIR="$TDIR" TRACE_TOOLS=1
	[ "$T_STATUS" = 0 ] && pass "the hook exits 0 with no node on PATH" ||
		fail "the hook exited $T_STATUS with no node: $T_ERR"
	NN=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$NN" outcome)" = fail ] && pass "and emits tool.use with outcome=fail" ||
		fail "the event's outcome is '$(str "$NN" outcome)': $NN"
	case $NN in *node*) pass "whose reason names node" ;;
	*) fail "the reason does not name node: $NN" ;; esac
	[ -z "$(find "$TDIR/blobs" -type f 2>/dev/null)" ] &&
		pass "and stores no blob it could not read" ||
		fail "a blob was stored without the reader: $(find "$TDIR/blobs" -type f)"
fi

# ---------------------------------------------------------------------------
banner "24. Shape drift in a tool payload is a failure with a reason"
# ---------------------------------------------------------------------------
# The same contract transcript-usage.mjs keeps: exit 2 and say which key, never
# a best-effort blob of the wrong thing. A payload with neither tool_response
# nor error has no result to store, and that is drift rather than an empty
# result — an empty blob would read as "the tool returned nothing".
if [ "$HAVE_NODE" = 1 ]; then
	printf '{"session_id":"%s","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"echo hi"},"tool_use_id":"%s"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-drift-252.json"
	mkdir -p "$SCRATCH/tool-drift-dir-252"
	t_exec sh -c 'node "$1" "$2" <"$3"' probe "$HOOKS/tool-payload.mjs" "$SCRATCH/tool-drift-dir-252" "$SCRATCH/tool-drift-252.json"
	[ "$T_STATUS" = 2 ] && pass "the reader exits 2 when a payload carries no result at all" ||
		fail "the reader exited $T_STATUS on a payload with no result (stdout: $T_OUT)"
	case $T_ERR in *tool_response*) pass "and names the key on stderr" ;;
	*) fail "stderr does not name the key: $T_ERR" ;; esac

	new_trace
	PAYLOAD="$SCRATCH/tool-drift-252.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post.payload.json"
	[ "$T_STATUS" = 0 ] && pass "the hook still exits 0 — a trace failure is never a session failure" ||
		fail "the hook exited $T_STATUS on a drifted payload"
	D=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$D" outcome)" = fail ] && pass "and records tool.use outcome=fail" ||
		fail "the event's outcome is '$(str "$D" outcome)': $D"
	case $D in *tool_response*) pass "whose reason names the key that was missing" ;;
	*) fail "the reason does not name the key: $D" ;; esac

	# A CONTROL CHARACTER IN THE HEAD would make scripts/trace.sh refuse the
	# whole event (a value may carry no control character but a tab), which
	# would turn a captured call into no line at all. JSON's own escaping keeps
	# every character below 0x20 out of the text, but DEL is not escaped by it
	# and a shell command can carry one — so the head is scrubbed, and this is
	# the case that says so.
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"printf a\177b"},"tool_response":{"stdout":"ok"},"tool_use_id":"%s"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-del-252.json"
	PAYLOAD="$SCRATCH/tool-del-252.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post.payload.json"
	C=$(ev_of tool.use | sed -n '1p')
	[ -n "$C" ] && [ "$(str "$C" outcome)" = ok ] &&
		pass "a DEL byte in the input still produces the event" ||
		fail "a control character in the input cost the whole event: $(events)"
	if [ -z "$C" ]; then
		fail "there is no event to look for a control character in"
	elif printf '%s' "$C" | LC_ALL=C grep -q '[[:cntrl:]]'; then
		fail "the event line carries a control character, which no reader can parse back"
	else
		pass "and the line carries no control character — the head was scrubbed, the blob kept the bytes"
	fi
	CH=$(str "$C" input_blob)
	LC_ALL=C grep -q "$(printf 'a\177b')" "$(blob_file "$CH")" 2>/dev/null &&
		pass "the blob holds the byte the head could not" ||
		fail "the input blob lost the DEL byte"
else
	echo "  skip  node is not on PATH — the drift legs need the payload reader"
fi

# ---------------------------------------------------------------------------
banner "25. What the independent review of PR #295 found"
# ---------------------------------------------------------------------------
# Four probes an author does not think to run, each one now a regression. They
# are gathered in one section because they share a cause: a second writer of the
# blob store has to keep every promise the first one keeps, and three of these
# are places where it did not.
if [ "$HAVE_NODE" = 1 ]; then
	# H-1. A BLOB IS PRIVATE DATA. The shared script stages through `mktemp`,
	# which is 0600, and the rename preserves it; a payload written with a
	# plain create is 0644 under the usual umask, so every local user who can
	# traverse the trace directory reads every command and every file this
	# session touched. The umask is pinned here rather than inherited: the
	# claim is about the mode the writer asks for, not about the machine the
	# suite happens to run on.
	new_trace
	t_exec env TRACE_DIR="$TDIR" TRACE_TOOLS=1 \
		sh -c 'umask 022; exec sh "$1"' probe "$HOOKS/tool-post.sh" <"$PAYLOAD"
	[ "$T_STATUS" = 0 ] && pass "the hook exits 0 under a 022 umask" || fail "the hook exited $T_STATUS"
	P25=$(ev_of tool.use | sed -n '1p')
	IH=$(hash_of "$TIN")
	MODE=$(ls -l "$(blob_file "$IH")" 2>/dev/null | cut -c1-10)
	[ "$MODE" = '-rw-------' ] &&
		pass "a stored blob is readable by its owner alone ($MODE)" ||
		fail "a stored blob's mode is '$MODE', so a tool result is world-readable"
	[ -n "$P25" ] && pass "and the event is there beside it" || fail "no event: $(events)"

	# M-1. AN ID CAN BE THE THING THAT BREAKS THE CAP. The class check says
	# nothing about length, and `scripts/trace.sh` refuses an event over 4000
	# bytes — so a 5000-character id that is otherwise perfectly well formed
	# stored two blobs and produced NO line at all, which is the one outcome
	# this hook promises never to have.
	new_trace
	LONGID=$(awk 'BEGIN { while (i++ < 5000) printf "a" }')
	printf '{"session_id":"%s","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"echo hi"},"tool_response":{"stdout":"hi"},"tool_use_id":"%s"}' \
		"$TSESSION" "$LONGID" >"$SCRATCH/tool-longid-252.json"
	PAYLOAD="$SCRATCH/tool-longid-252.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post.payload.json"
	[ "$T_STATUS" = 0 ] && pass "a 5000-character tool_use_id exits 0" || fail "the hook exited $T_STATUS"
	[ "$(ev_of tool.use | wc -l | tr -d ' ')" = 1 ] &&
		pass "and leaves exactly one tool.use event rather than none" ||
		fail "expected one event, got $(ev_of tool.use | wc -l) — an id over the cap lost the line"
	L25=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$L25" outcome)" = fail ] && pass "whose outcome is fail" ||
		fail "the event's outcome is '$(str "$L25" outcome)'"
	[ "$(printf '%s\n' "$L25" | wc -c | tr -d ' ')" -le 4000 ] &&
		pass "and whose own write is inside the cap" ||
		fail "the refusal event is itself over the cap"
	[ -z "$(find "$TDIR/blobs" -type f 2>/dev/null)" ] &&
		pass "and no blob was stored for a call that cannot be named" ||
		fail "blobs were stored for an over-long id: $(find "$TDIR/blobs" -type f)"

	# M-2. THE NAME MUST NOT DEPEND ON WHERE THE HOOK WAS STANDING. `git
	# hash-object` answers in the object format of the repository it runs in,
	# and the agent harness chooses the cwd — so a hook that hashed there would
	# name a payload sha256 while the shared script, which runs from the
	# adapter's own repository, names it sha1. Two names for one payload in one
	# store is the store's whole promise broken.
	new_trace
	S256=$(mktemp -d "$SCRATCH/sha256.XXXXXX") || exit 2
	if git init -q --object-format=sha256 "$S256" 2>/dev/null; then
		t_exec env TRACE_DIR="$TDIR" TRACE_TOOLS=1 \
			sh -c 'cd "$1" || exit 1; exec sh "$2"' probe "$S256" "$HOOKS/tool-post.sh" <"$PAYLOAD"
		[ "$T_STATUS" = 0 ] && pass "the hook exits 0 when it is run from another repository" ||
			fail "the hook exited $T_STATUS from a foreign cwd: $T_ERR"
		G=$(ev_of tool.use | sed -n '1p')
		[ "$(str "$G" input_blob)" = "$(hash_of "$TIN")" ] &&
			pass "and names the blob what the shared script names it, not what the cwd's object format would" ||
			fail "data.input_blob is '$(str "$G" input_blob)' from a sha256 cwd, expected $(hash_of "$TIN")"
	else
		echo "  skip  this git cannot create a sha256 repository — the object-format leg needs one"
	fi

	# M-3. A BLOB IS PUBLISHED BY RENAME OR NOT AT ALL. Staging outside the
	# trace directory would make the landing a copy across filesystems, which
	# can expose half a payload at the address its whole content will have. So
	# when the trace's own scratch cannot be made, the answer is the recorded
	# failure, never a staging area somewhere else. `tmp` is made a FILE here,
	# which is the cheapest way to fail one mkdir while leaving the event file
	# writable.
	new_trace
	: >"$TDIR/tmp"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	[ "$T_STATUS" = 0 ] && pass "a trace directory that cannot stage exits 0" ||
		fail "the hook exited $T_STATUS"
	S25=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$S25" outcome)" = fail ] &&
		pass "and records one tool.use outcome=fail instead of staging elsewhere" ||
		fail "the event's outcome is '$(str "$S25" outcome)': $(events)"
	[ -z "$(find "$TDIR/blobs" -type f 2>/dev/null)" ] &&
		pass "with no blob landed from outside the trace's own filesystem" ||
		fail "a blob was landed from foreign scratch: $(find "$TDIR/blobs" -type f)"
	rm -f "$TDIR/tmp"

	# A STORE THAT REFUSES IS ONE fail EVENT (review of PR #317). Since #306 the
	# hook stages fine and it is the shared script's `blob` that is refused, which
	# answers with nothing on stdout — so `blobs` is made a FILE here, the
	# cheapest way to fail the store's own mkdir while leaving tmp/ and the
	# event file writable.
	new_trace
	: >"$TDIR/blobs"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	[ "$T_STATUS" = 0 ] && pass "a blob store that refuses the bytes exits 0" ||
		fail "the hook exited $T_STATUS"
	[ "$(ev_of tool.use | wc -l | tr -d ' ')" = 1 ] &&
		[ "$(str "$(ev_of tool.use | sed -n '1p')" outcome)" = fail ] &&
		pass "and records exactly one tool.use outcome=fail rather than an event naming blobs nobody can open" ||
		fail "expected one fail event, got: $(events)"
	[ -z "$(find "$TDIR/tmp" -mindepth 1 2>/dev/null)" ] &&
		pass "and sweeps its scratch and the shared script's" ||
		fail "scratch survives under $TDIR/tmp: $(find "$TDIR/tmp" -mindepth 1)"
	rm -f "$TDIR/blobs"
else
	echo "  skip  node is not on PATH — the review's regression legs need the payload reader"
fi

# ---------------------------------------------------------------------------
banner "26. A resumed session's usage is counted once, however many ends it had"
# ---------------------------------------------------------------------------
# Ticket #307. `claude -p --resume <id>` keeps the session id and APPENDS to the
# one transcript, and SessionEnd fires at the end of every run — so a hook that
# re-reads the whole file at each end records the first run's tokens twice, and
# `summary` totals them twice (tests/fixtures/claude-code/README.md, "The third
# capture"). The fixture is that session as the second end found it; its first
# 25 lines are the file as the first end found it. The oracle is the rollup the
# agent harness wrote at each end — line 25, then line 34, which is cumulative.
RFIX="$FIX/resumed-transcript.redacted.jsonl"
RSESSION=8b4bc828-f171-457e-9b1c-36fbc3814818
RMODEL=claude-haiku-4-5-20251001
RMSG1=msg_011CfZUaaukeMZhpc1dwr6cP
RMSG2=msg_011CfZUbi2QmUtjefTNH55Qb

# rrollup <line> <key> — one number from the resumed fixture's cost-state line.
rrollup() {
	sed -n "$1p" "$RFIX" | sed -n 's/.*"'"$RMODEL"'":{\([^}]*\)}.*/\1/p' |
		sed -n 's/.*"'"$2"'":\([0-9]*\).*/\1/p'
}

# model_row <model> — the four token columns of that model's `summary --by
# model` row, space-separated, or nothing.
model_row() {
	env TRACE_DIR="$TDIR" TRACE_QUIET=1 sh "$TRACE" summary --by model 2>/dev/null |
		awk -v m="$1" '$1 == m { print $3, $4, $5, $6 }'
}

# data_of <line> <key> — a data-map value, or empty.
data_of() { printf '%s\n' "$1" | sed -n 's/.*,"data":{.*"'"$2"'":"\([^"]*\)".*/\1/p'; }

R25="$(rrollup 25 inputTokens) $(rrollup 25 outputTokens) $(rrollup 25 cacheCreationInputTokens) $(rrollup 25 cacheReadInputTokens)"
R34="$(rrollup 34 inputTokens) $(rrollup 34 outputTokens) $(rrollup 34 cacheCreationInputTokens) $(rrollup 34 cacheReadInputTokens)"
[ "$R25" = "10 41 10151 13796" ] && [ "$R34" = "20 72 10239 37743" ] &&
	pass "the fixture's two rollups are the ones its README records" ||
	fail "the fixture's rollups moved: line 25 '$R25', line 34 '$R34'"

if [ "$HAVE_NODE" = 1 ]; then
	# THE EXTRACTOR, ASKED FOR WHAT IS NEW. Given the last message id a previous
	# read counted, it counts only what came after, and says where it stopped.
	t_exec node "$EXTRACTOR" --after "$RMSG1" "$RFIX"
	[ "$T_STATUS" = 0 ] && pass "the extractor takes --after <message id>" ||
		fail "the extractor exited $T_STATUS with --after: $T_ERR"
	[ "$T_OUT" = "$RMODEL 10 31 88 23947 1 $RMSG2" ] &&
		pass "and counts only the resume's one response: line 34's rollup less line 25's" ||
		fail "--after $RMSG1 printed '$T_OUT'"
	t_exec node "$EXTRACTOR" "$RFIX"
	[ "$T_OUT" = "$RMODEL 20 72 10239 37743 2 $RMSG2" ] &&
		pass "without it, the whole file: two messages, the last one named" ||
		fail "the whole-file read printed '$T_OUT'"
	t_exec node "$EXTRACTOR" --after "$RMSG2" "$RFIX"
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
		pass "an anchor on the last message is nothing new: exit 0, no row" ||
		fail "--after the last message: status $T_STATUS, stdout '$T_OUT'"
	# An anchor the file does not hold means the file is not the append-only
	# transcript the anchor was read from. Counting "everything" would be the
	# double count again, and counting nothing would hide spend — so it is drift.
	t_exec node "$EXTRACTOR" --after msg_nowhere "$RFIX"
	[ "$T_STATUS" = 2 ] && pass "an anchor the transcript does not hold is exit 2" ||
		fail "an unknown anchor exited $T_STATUS (stdout: $T_OUT)"
	case $T_ERR in *msg_nowhere*) pass "and names the anchor it could not find" ;;
	*) fail "stderr does not name the anchor: $T_ERR" ;; esac
	[ -z "$T_OUT" ] && pass "and prints no numbers" || fail "printed numbers anyway: $T_OUT"
	sed 's/"output_tokens":/"output_tokenz":/g' "$RFIX" >"$SCRATCH/resumed-drift-307.jsonl"
	t_exec node "$EXTRACTOR" --after "$RMSG1" "$SCRATCH/resumed-drift-307.jsonl"
	[ "$T_STATUS" = 2 ] && pass "shape drift is still exit 2 with --after, even before the anchor" ||
		fail "drift with --after exited $T_STATUS"

	# TWO ENDS OF ONE SESSION, through the hook and the shared script's summary.
	new_trace
	head -25 "$RFIX" >"$SCRATCH/resumed-307.jsonl"
	set_key transcript_path "$SCRATCH/resumed-307.jsonl" <"$FIX/session-end.payload.json" |
		set_key session_id "$RSESSION" >"$SCRATCH/end-resumed-307.json"
	# Another session's usage event naming this session's last message must not
	# anchor it: the anchor is read under this session's subject only.
	env TRACE_DIR="$TDIR" TRACE_QUIET=1 sh "$TRACE" emit kind=session.usage subject=session:other-307 \
		session=other-307 model="$RMODEL" tok_in=1 data.last_msg="$RMSG1" data.msgs=1
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-resumed-307.json"
	[ "$T_STATUS" = 0 ] && pass "the first end exits 0" || fail "the first end exited $T_STATUS: $T_ERR"
	U1=$(ev_of session.usage | grep -F "\"subject\":\"session:$RSESSION\"" | sed -n '1p')
	[ "$(num "$U1" tok_in) $(num "$U1" tok_out) $(num "$U1" tok_cache_w) $(num "$U1" tok_cache_r)" = "$R25" ] &&
		pass "the first end records the first run: line 25's rollup ($R25)" ||
		fail "the first end recorded: $U1"
	[ "$(data_of "$U1" last_msg)" = "$RMSG1" ] && [ "$(data_of "$U1" msgs)" = 1 ] &&
		pass "and says how far it read: data.last_msg=$RMSG1, data.msgs=1" ||
		fail "the first usage event does not say how far it read: $U1"

	cp "$RFIX" "$SCRATCH/resumed-307.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-resumed-307.json"
	[ "$T_STATUS" = 0 ] && pass "the second end, after the resume, exits 0" ||
		fail "the second end exited $T_STATUS: $T_ERR"
	[ "$(ev_of session.usage | grep -F "\"subject\":\"session:$RSESSION\"" | sed -n '1p')" = "$U1" ] &&
		pass "and the first usage event is still byte for byte what it was — never rewritten" ||
		fail "the first usage event changed"
	U2=$(ev_of session.usage | grep -F "\"subject\":\"session:$RSESSION\"" | sed -n '2p')
	[ "$(data_of "$U2" last_msg)" = "$RMSG2" ] && [ "$(data_of "$U2" msgs)" = 1 ] &&
		pass "the second says it read one more message, up to $RMSG2" ||
		fail "the second usage event: $U2"
	# The other session's one token is on the same model row, so take it off.
	GOT=$(model_row "$RMODEL" | awk '{ print $1 - 1, $2, $3, $4 }')
	[ "$GOT" = "$R34" ] &&
		pass "summary --by model totals the session at line 34's rollup ($R34), not twice the first run" ||
		fail "summary --by model totals '$GOT' for the session, the rollup says '$R34'"

	# A third end with nothing new — a resume that was ended before it answered.
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-resumed-307.json"
	[ "$T_STATUS" = 0 ] && pass "a third end with nothing new exits 0" || fail "the third end exited $T_STATUS"
	GOT=$(model_row "$RMODEL" | awk '{ print $1 - 1, $2, $3, $4 }')
	[ "$GOT" = "$R34" ] && pass "and adds nothing to the total" || fail "the total moved to '$GOT'"
	U3=$(ev_of session.usage | grep -F "\"subject\":\"session:$RSESSION\"" | sed -n '3p')
	[ -n "$U3" ] && [ "$(str "$U3" outcome)" != fail ] && [ -z "$(num "$U3" tok_in)" ] &&
		[ "$(data_of "$U3" last_msg)" = "$RMSG2" ] &&
		pass "while still leaving one usage event, not a failure, that says where it stands" ||
		fail "the nothing-new end left: $U3"

	# A transcript that no longer holds the anchor is drift, recorded and exit 0.
	grep -v "$RMSG1" "$RFIX" >"$SCRATCH/resumed-307.jsonl"
	new_trace
	env TRACE_DIR="$TDIR" TRACE_QUIET=1 sh "$TRACE" emit kind=session.usage subject="session:$RSESSION" \
		session="$RSESSION" model="$RMODEL" tok_in=10 data.last_msg="$RMSG1" data.msgs=1
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-resumed-307.json"
	[ "$T_STATUS" = 0 ] && pass "a transcript that lost its anchor still exits 0" || fail "exited $T_STATUS"
	F26=$(ev_of session.usage | sed -n '2p')
	[ "$(str "$F26" outcome)" = fail ] && [ -z "$(num "$F26" tok_in)" ] &&
		pass "and records one usage event, outcome=fail, carrying no tokens" ||
		fail "the lost-anchor end left: $(ev_of session.usage)"
	case $F26 in *"$RMSG1"*) pass "whose reason names the anchor" ;; *) fail "the reason does not name the anchor: $F26" ;; esac

	# M-1, review of PR #316: an id the anchor cannot carry is drift at the
	# extractor, never a row whose anchor the next end drops in silence and so
	# falls back to the whole-file read — the double count again.
	sed "s/$RMSG1/msg:one/g; s/$RMSG2/msg:two/g" "$RFIX" >"$SCRATCH/resumed-colon-307.jsonl"
	t_exec node "$EXTRACTOR" "$SCRATCH/resumed-colon-307.jsonl"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] &&
		pass "a message id outside letters, digits, dot, dash, underscore is exit 2 with no row" ||
		fail "an id with a colon: status $T_STATUS, stdout '$T_OUT'"
	case $T_ERR in *msg:one*) pass "and the refusal names the id" ;; *) fail "stderr does not name the id: $T_ERR" ;; esac
	new_trace
	set_key transcript_path "$SCRATCH/resumed-colon-307.jsonl" <"$SCRATCH/end-resumed-307.json" >"$SCRATCH/end-colon-307.json"
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-colon-307.json" >/dev/null 2>&1
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-colon-307.json" >/dev/null 2>&1
	[ "$(ev_of session.usage | grep -c '"outcome":"fail"')" = 2 ] && [ "$(sum_tok tok_in session.usage)" = 0 ] &&
		pass "so two ends over such ids record two failures and no tokens, not a double count" ||
		fail "two ends over unusable ids left: $(ev_of session.usage)"

	# M-2, review of PR #316: a FAIL event between two good ends is passed over —
	# the anchor is the last read that succeeded, so the third end counts the
	# resume once and the total is still the rollup.
	new_trace
	head -25 "$RFIX" >"$SCRATCH/resumed-307.jsonl"
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-resumed-307.json" >/dev/null 2>&1
	sed 's/"output_tokens":/"output_tokenz":/g' "$RFIX" >"$SCRATCH/resumed-307.jsonl"
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-resumed-307.json" >/dev/null 2>&1
	cp "$RFIX" "$SCRATCH/resumed-307.jsonl"
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-resumed-307.json" >/dev/null 2>&1
	[ "$(ev_of session.usage | grep -c '"outcome":"fail"')" = 1 ] &&
		pass "a drifted end between two good ones records its failure" ||
		fail "the drifted end left: $(ev_of session.usage)"
	[ "$(model_row "$RMODEL")" = "$R34" ] &&
		pass "and the end after it still totals the rollup ($R34) — the anchor skipped the failure" ||
		fail "ok, drift, ok totals '$(model_row "$RMODEL")', the rollup says '$R34'"

	# M-2: more than one model under --after. The message count is per model,
	# and so is the last id since #408 (section 39): each row names its own
	# model's last message. A third message on a second model is appended to
	# the fixture for this.
	sed -n '30,31p' "$RFIX" | sed "s/$RMSG2/msg_three307/; s/$RMODEL/claude-other-307/g" >"$SCRATCH/third-307.jsonl"
	cat "$RFIX" "$SCRATCH/third-307.jsonl" >"$SCRATCH/two-models-307.jsonl"
	t_exec node "$EXTRACTOR" --after "$RMSG1" "$SCRATCH/two-models-307.jsonl"
	[ "$T_OUT" = "$RMODEL 10 31 88 23947 1 $RMSG2
claude-other-307 10 31 88 23947 1 msg_three307" ] &&
		pass "two models after the anchor: one row each, one message each, each its own last id" ||
		fail "two models after the anchor printed: $T_OUT"

	# A FRESH single-end session is unchanged, apart from saying how far it read.
	new_trace
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end.json" >/dev/null 2>&1
	F1=$(ev_of session.usage | sed -n '1p')
	[ "$(num "$F1" tok_in) $(num "$F1" tok_out) $(num "$F1" tok_cache_w) $(num "$F1" tok_cache_r)" = "34 287 10793 37519" ] &&
		pass "a fresh session's one end still records 34 / 287 / 10793 / 37519" ||
		fail "a fresh session's end recorded: $F1"
	[ "$(data_of "$F1" msgs)" = 2 ] && [ "$(data_of "$F1" last_msg)" = msg_011CfLYV2YMEW5if4Ghh8U3S ] &&
		pass "and says it read two messages, up to the last one" ||
		fail "a fresh session's end does not say how far it read: $F1"
else
	echo "  skip  node is not on PATH — the resumed-session legs need the extractor"
fi

# ---------------------------------------------------------------------------
banner "27. SubagentStop waits, within a bound, for the subagent's final message"
# ---------------------------------------------------------------------------
# The policy file's own comment on the bound is held here, beside the behaviour
# it describes (#401).
# Since PR #434 the wait may run past its bound by one poll (hook_wait_final,
# below), so the shipped policy file may not promise "never longer".
WAIT_CONFIG="$KIT/scripts/trace.config.sh"
assert_file_lacks "$WAIT_CONFIG" "and never longer" "the wait may run past the bound by one poll"
assert_file_has "$WAIT_CONFIG" "the actual wait may" "the comment admits the overrun"
assert_file_has "$WAIT_CONFIG" "one whole-second nap and a check" "and names the hook's own bound on it, a nap AND a check"

# Ticket #308. Live, SubagentStop can run BEFORE the subagent's transcript holds
# its final assistant line: two of seven stops in the ticket's own measurement
# found the file present and the last line 170 and 223 ms away. Read then, the
# hook either finds no usage at all or — worse — sums the turns that WERE there
# and records a confident undercount. So the hook waits for the transcript to
# END ON A FINAL MESSAGE (its last user-or-assistant line is an assistant line
# with a stop_reason other than tool_use or null), polling, never past the
# bound TRACE_AGENT_WAIT_MS names. Empty is no wait: today's behaviour, and
# what the shipped policy file says.
#
# TIMING WITHOUT FLAKES. Wall time is read with `date +%s`, whole seconds, and
# floor(end) - floor(start) is never less than the whole seconds that really
# passed — so "at least the bound" is asserted exactly. Nothing asserts a TIGHT
# upper limit on wall time, because a loaded machine (this section was written
# at load average 29) stretches every hook run: "no wait" is proved instead by
# a `sleep` on PATH that logs each nap it is asked for, and "stopped early" by
# the wait the event itself reports. The appearing transcript is written by a
# background writer one second in, against a ten-second bound: a machine that
# stalls long enough for the writer to finish first still yields the tokens,
# which is the claim.
#
# THE STAGES, cut from the subagent fixture at its natural seam: its first 19
# lines end on the tool_result user line, after one assistant turn that used a
# tool — exactly the live shape that yields a partial sum.
head -n 19 "$FIX/subagent-transcript.redacted.jsonl" >"$SCRATCH/sub-head-308.jsonl"
sed -n '20,$p' "$FIX/subagent-transcript.redacted.jsonl" >"$SCRATCH/sub-tail-308.jsonl"
[ -s "$SCRATCH/sub-tail-308.jsonl" ] && pass "the fixture splits before its final message" ||
	fail "the subagent fixture has no line 20 — the stage cut moved"

# THE POLICY, shipped and kit. The shipped file names the variable and leaves
# it empty — no wait, the behaviour a consumer had before this bound existed;
# the kit's twin sets its own, from the measurement.
grep -q "^TRACE_AGENT_WAIT_MS=''$" "$KIT/scripts/trace.config.sh" &&
	pass "scripts/trace.config.sh ships TRACE_AGENT_WAIT_MS empty" ||
	fail "scripts/trace.config.sh does not ship TRACE_AGENT_WAIT_MS=''"
grep -qE "^TRACE_AGENT_WAIT_MS='[1-9][0-9]{0,4}'$" "$KIT/scripts/trace.kit.config.sh" &&
	pass "scripts/trace.kit.config.sh sets a bound the hook accepts" ||
	fail "scripts/trace.kit.config.sh sets no well-formed TRACE_AGENT_WAIT_MS"

# stop_on <transcript> — the SubagentStop payload, pointed at that transcript.
stop_on() {
	set_key transcript_path "$SCRATCH/main.jsonl" <"$FIX/subagent-stop.payload.json" |
		set_key agent_transcript_path "$1" >"$SCRATCH/stop-308.json"
}

# late_writer <transcript> [seconds] [tail] — in the background, append the
# final turn (the tail file, default section 27's) to that transcript once the
# hook has taken its first nap, and that many seconds after it (default none,
# a fraction allowed). Driven by the nap log, never by a clock, so
# a slow preamble cannot let the turn land before the hook first looks. Clears
# the nap log first; sets LATE_WRITER to the writer's pid, for the caller to
# wait on. Sections 27, 44 and 54 race the hook with it.
late_writer() {
	: >"$SCRATCH/naps-308.log"
	(
		_w=0
		while [ ! -s "$SCRATCH/naps-308.log" ] && [ "$_w" -lt 600 ]; do
			sleep 0.05 2>/dev/null || sleep 1
			_w=$((_w + 1))
		done
		# A sleep that refuses a fraction rounds it up to the next whole second.
		[ -z "${2:-}" ] || sleep "$2" 2>/dev/null || sleep "$((${2%%.*} + 1))"
		cat "${3:-$SCRATCH/sub-tail-308.jsonl}" >>"$1"
	) &
	LATE_WRITER=$!
}

# THE STUBS. A `sleep` that logs each nap and then really sleeps; one that
# also refuses a fraction, as a POSIX-only sleep may; and a `date` with no
# sub-second field, as POSIX date has none. Each is found first on PATH and
# hands everything else to the real command.
REAL_SLEEP=$(command -v sleep)
REAL_DATE=$(command -v date)
mkdir -p "$SCRATCH/naps-308" "$SCRATCH/whole-308" "$SCRATCH/noclock-308"
printf '#!/bin/sh\necho "$1" >>"%s/naps-308.log"\nexec "%s" "$@"\n' "$SCRATCH" "$REAL_SLEEP" >"$SCRATCH/naps-308/sleep"
printf '#!/bin/sh\necho "$1" >>"%s/naps-308.log"\ncase $1 in *.*) exit 1 ;; esac\nexec "%s" "$@"\n' "$SCRATCH" "$REAL_SLEEP" >"$SCRATCH/whole-308/sleep"
printf '#!/bin/sh\ncase "$*" in *%%N*) echo "$("%s" +%%s)N" ;; *) exec "%s" "$@" ;; esac\n' "$REAL_DATE" "$REAL_DATE" >"$SCRATCH/noclock-308/date"
chmod +x "$SCRATCH/naps-308/sleep" "$SCRATCH/whole-308/sleep" "$SCRATCH/noclock-308/date"

# timed <env assignments…> — run the hook on the staged payload with the
# logging sleep first on PATH ($STUBS, default the plain logger, overrides
# it), and set ELAPSED to the whole seconds it took and NAPS to how many naps
# it asked for.
timed() {
	: >"$SCRATCH/naps-308.log"
	_t0=$(date +%s)
	t_exec env PATH="${STUBS:-$SCRATCH/naps-308}:$PATH" "$@" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/stop-308.json"
	ELAPSED=$(($(date +%s) - _t0))
	NAPS=$(wc -l <"$SCRATCH/naps-308.log" | tr -d ' ')
}

if [ "$HAVE_NODE" = 1 ]; then
	# THE RACE, WON. The file is there, one turn short; the last turn lands once
	# the hook has taken its first nap, inside a ten-second bound. The writer is
	# driven by the nap log rather than by a clock, so a slow preamble cannot let
	# the turn land before the hook first looks — which would let a hook that
	# checks once and never polls pass this leg (review of PR #323).
	new_trace
	cp "$SCRATCH/sub-head-308.jsonl" "$SCRATCH/sub-late-308.jsonl"
	stop_on "$SCRATCH/sub-late-308.jsonl"
	late_writer "$SCRATCH/sub-late-308.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=10000
	wait "$LATE_WRITER"
	[ "$T_STATUS" = 0 ] && pass "the hook exits 0 while it waits" || fail "the hook exited $T_STATUS: $T_ERR"
	[ -z "$T_OUT" ] && pass "and says nothing on stdout" || fail "stdout carried: $T_OUT"
	W=$(ev_of agent.stop | sed -n '1p')
	for pair in tok_in=34 tok_out=156 tok_cache_w=17138 tok_cache_r=14968; do
		f=${pair%=*}
		want=${pair#*=}
		got=$(num "$W" "$f")
		[ "$got" = "$want" ] && pass "$f is $want — the final turn was waited for, not the partial sum" ||
			fail "$f is '$got', expected $want: $W"
	done
	[ -n "$(str "$W" waited_ms)" ] && pass "and data.waited_ms says how long it waited ($(str "$W" waited_ms) ms)" ||
		fail "no data.waited_ms on the event: $W"
	[ "$NAPS" -ge 1 ] && [ "$(str "$W" waited_ms)" -gt 0 ] 2>/dev/null &&
		pass "and it really polled: $NAPS nap(s) before the turn landed" ||
		fail "the hook took $NAPS naps and reported waited_ms '$(str "$W" waited_ms)' — it did not poll"
	[ "$(str "$W" waited_ms)" -lt 10000 ] 2>/dev/null &&
		pass "and it stopped waiting once the turn landed, inside the 10000 ms bound" ||
		fail "data.waited_ms is '$(str "$W" waited_ms)' — it waited out the bound instead of polling"

	# THE RACE, LOST. The final turn never lands: the absence is recorded as
	# before, with the wait it gave — after the bound, and not before.
	new_trace
	stop_on "$SCRATCH/sub-head-308.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=2000
	[ "$T_STATUS" = 0 ] && pass "a transcript that never completes still exits 0" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	[ "$ELAPSED" -ge 2 ] && pass "and only after the 2000 ms bound (${ELAPSED}s)" ||
		fail "the hook gave up after ${ELAPSED}s, before its 2000 ms bound"
	[ "$NAPS" -le 41 ] && pass "and it asked for no more naps than the bound holds ($NAPS of at most 41)" ||
		fail "the hook asked for $NAPS naps against a 2000 ms bound of 50 ms naps"
	[ "$ELAPSED" -le 30 ] && pass "and not without end (${ELAPSED}s — the slack is for a loaded machine, the catch is a hang)" ||
		fail "the hook took ${ELAPSED}s against a 2000 ms bound — it blocks past the bound"
	L=$(ev_of agent.stop | sed -n '1p')
	[ "$(ev_of agent.stop | wc -l | tr -d ' ')" = 1 ] && pass "one agent.stop event, as ever" ||
		fail "expected one agent.stop, got $(ev_of agent.stop | wc -l)"
	[ "$(str "$L" outcome)" = fail ] && pass "with outcome=fail" ||
		fail "the event's outcome is '$(str "$L" outcome)': $L"
	[ -z "$(num "$L" tok_out)" ] && pass "and no partial sum of the turns that were there" ||
		fail "the event carried tokens from an unfinished transcript: $L"
	[ "$(str "$L" waited_ms)" -ge 2000 ] 2>/dev/null && pass "and data.waited_ms is the wait it gave, at least the bound ($(str "$L" waited_ms))" ||
		fail "data.waited_ms is '$(str "$L" waited_ms)': $L"

	# EMPTY IS NO WAIT — from the environment, and from a policy file. Today's
	# behaviour exactly: read what is there, now, and say nothing of a wait.
	for how in env zero file; do
		new_trace
		if [ "$how" = env ]; then
			timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=
		elif [ "$how" = zero ]; then
			timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=0
		else
			printf "TRACE_AGENT_WAIT_MS=''\n" >"$SCRATCH/policy-308.sh"
			timed TRACE_DIR="$TDIR" TRACE_CONFIG="$SCRATCH/policy-308.sh"
		fi
		E=$(ev_of agent.stop | sed -n '1p')
		[ "$T_STATUS" = 0 ] && [ "$NAPS" = 0 ] &&
			pass "an empty bound ($how) is no wait: exit 0, not one nap" ||
			fail "an empty bound ($how) napped $NAPS times, exit $T_STATUS"
		[ -n "$E" ] && [ -z "$(str "$E" waited_ms)" ] && pass "and the event claims no wait ($how)" ||
			fail "the event with an empty bound ($how): $E"
	done

	# A BOUND FROM THE POLICY FILE is the kit's own case: its twin sets one.
	new_trace
	printf "TRACE_AGENT_WAIT_MS='1000'\n" >"$SCRATCH/policy-308.sh"
	timed TRACE_DIR="$TDIR" TRACE_CONFIG="$SCRATCH/policy-308.sh"
	[ "$ELAPSED" -ge 1 ] && [ "$(str "$(ev_of agent.stop | sed -n '1p')" waited_ms)" -ge 1000 ] 2>/dev/null &&
		pass "a bound in the policy file is read and waited (${ELAPSED}s, 1000 ms)" ||
		fail "the policy file's 1000 ms bound was not waited: ${ELAPSED}s, $(events)"

	# A MALFORMED BOUND IS REFUSED, like every other policy value: named on
	# stderr, on the event, and never waited — but still exit 0, because a hook
	# never fails a session. A leading zero is refused with the rest: sh
	# arithmetic reads 0100 as octal.
	for bad in soon 1.5 -5 0100 1000000; do
		new_trace
		timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS="$bad"
		B=$(ev_of agent.stop | sed -n '1p')
		[ "$T_STATUS" = 0 ] && [ "$NAPS" = 0 ] &&
			pass "TRACE_AGENT_WAIT_MS='$bad' exits 0 without a nap" ||
			fail "TRACE_AGENT_WAIT_MS='$bad' napped $NAPS times, exit $T_STATUS"
		case $T_ERR in *TRACE_AGENT_WAIT_MS*"$bad"*) pass "and is refused on stderr, naming the value" ;;
		*) fail "no refusal on stderr for '$bad': $T_ERR" ;; esac
		[ "$(str "$B" wait_refused)" = "$bad" ] && [ -z "$(str "$B" waited_ms)" ] &&
			pass "and on the event, which claims no wait" ||
			fail "the event for '$bad' does not carry the refusal: $B"
	done

	# NO FILE AT ALL IS NOT WAITED FOR. In every measured stop the transcript
	# already existed; in the kit's own trace every stop that named a missing
	# file named one that never appeared. Waiting for those would cost every
	# such stop the whole bound and buy nothing.
	new_trace
	stop_on "$SCRATCH/never-there-308.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=5000
	[ "$T_STATUS" = 0 ] && [ "$NAPS" = 0 ] &&
		pass "a transcript that does not exist is not waited for" ||
		fail "a missing transcript napped $NAPS times against a 5000 ms bound"
	# What it records instead — nothing — is section 29's claim (#344).

	# TRACING OFF IS NO WAIT, whatever the bound: there is nothing to write.
	stop_on "$SCRATCH/sub-head-308.jsonl"
	timed TRACE_DIR= TRACE_AGENT_WAIT_MS=5000
	[ "$T_STATUS" = 0 ] && [ "$NAPS" = 0 ] && [ -z "$T_ERR" ] &&
		pass "with tracing off a 5000 ms bound is not waited, and the hook is silent" ||
		fail "with tracing off the hook napped $NAPS times, exit $T_STATUS, stderr '$T_ERR'"

	# NO MILLISECOND CLOCK: the wait is counted instead of clocked. POSIX date
	# stops at seconds, so without %N the figure is the sum of the naps — here
	# six 50 ms naps against a 300 ms bound, exactly.
	new_trace
	stop_on "$SCRATCH/sub-head-308.jsonl"
	STUBS="$SCRATCH/noclock-308:$SCRATCH/naps-308" timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
	C=$(ev_of agent.stop | sed -n '1p')
	[ "$T_STATUS" = 0 ] && [ "$(str "$C" waited_ms)" = 300 ] && [ "$NAPS" = 6 ] &&
		pass "with no millisecond clock the wait is six counted 50 ms naps, reported as 300" ||
		fail "no-clock wait: exit $T_STATUS, $NAPS naps, event $C"

	# NO FRACTIONAL SLEEP: whole-second naps while a whole second remains, and
	# the wait ends short of the bound rather than past it — and never spins.
	new_trace
	STUBS="$SCRATCH/noclock-308:$SCRATCH/whole-308" timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=2500
	H=$(ev_of agent.stop | sed -n '1p')
	[ "$T_STATUS" = 0 ] && [ "$(str "$H" waited_ms)" = 2000 ] &&
		pass "a sleep that refuses fractions naps whole seconds and stops at 2000 of a 2500 ms bound" ||
		fail "whole-second wait: exit $T_STATUS, event $H"
	[ "$NAPS" = 3 ] && pass "in three asks: one refused fraction, then two whole seconds" ||
		fail "the hook asked for $NAPS naps: $(tr '\n' ' ' <"$SCRATCH/naps-308.log")"

	# FROM THE REVIEW OF PR #323 — each a regression now.
	#
	# A CLOCK THAT STEPS BACK must not stretch the wait. `date +%s%N` is the
	# realtime clock; the stub answers once with the real time and from then on
	# with the real time two seconds EARLIER, so read naively the wait is two
	# seconds longer than its bound — the review reproduced 3566 ms for a 500.
	mkdir -p "$SCRATCH/backclock-308"
	printf '#!/bin/sh\ncase "$*" in *%%N*) if [ -f "%s/back-308.seen" ]; then echo $(($("%s" +%%s%%N) - 2000000000)); else : >"%s/back-308.seen"; exec "%s" +%%s%%N; fi ;; *) exec "%s" "$@" ;; esac\n' \
		"$SCRATCH" "$REAL_DATE" "$SCRATCH" "$REAL_DATE" "$REAL_DATE" >"$SCRATCH/backclock-308/date"
	chmod +x "$SCRATCH/backclock-308/date"
	rm -f "$SCRATCH/back-308.seen"
	new_trace
	stop_on "$SCRATCH/sub-head-308.jsonl"
	STUBS="$SCRATCH/backclock-308:$SCRATCH/naps-308" timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
	K=$(ev_of agent.stop | sed -n '1p')
	[ "$T_STATUS" = 0 ] && [ "$NAPS" -le 7 ] && [ "$(str "$K" waited_ms)" = 300 ] &&
		pass "a clock stepping back still ends the wait at the bound ($NAPS naps, waited_ms 300)" ||
		fail "a backwards clock: exit $T_STATUS, $NAPS naps, event $K"

	# A SUB-SECOND BOUND IS NOT SERVED BY A WHOLE-SECOND SLEEP: the first
	# fraction is refused, no whole second fits in 500 ms, and the hook returns
	# without a nap — one ask, the refused one, and well under a second.
	new_trace
	stop_on "$SCRATCH/sub-head-308.jsonl"
	STUBS="$SCRATCH/whole-308" timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=500
	U=$(ev_of agent.stop | sed -n '1p')
	[ "$T_STATUS" = 0 ] && [ "$NAPS" = 1 ] && [ "$(str "$U" waited_ms)" -lt 1000 ] 2>/dev/null &&
		pass "a 500 ms bound with a whole-second sleep returns without a nap ($(str "$U" waited_ms) ms, $NAPS ask)" ||
		fail "a 500 ms bound with a whole-second sleep: exit $T_STATUS, $NAPS asks, event $U"

	# The legs below need a millisecond clock; on a host without one they would
	# pass or fail on nothing, so they say so instead.
	case $("$REAL_DATE" +%s%N) in
	*[!0-9]*) HAVE_MS_CLOCK=0 ;;
	*) HAVE_MS_CLOCK=1 ;;
	esac
	if [ "$HAVE_MS_CLOCK" = 0 ]; then
		note "no millisecond clock on this host: the real-clock whole-second legs did not run"
	else
		# A MILLISECOND CLOCK WITH A WHOLE-SECOND SLEEP waits a 1000 ms bound
		# out (the kit's own bound until #479): one refused fraction, then the
		# whole second.
		new_trace
		stop_on "$SCRATCH/sub-head-308.jsonl"
		STUBS="$SCRATCH/whole-308" timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=1000
		J=$(ev_of agent.stop | sed -n '1p')
		[ "$T_STATUS" = 0 ] && [ "$(str "$J" waited_ms)" -ge 1000 ] 2>/dev/null && [ "$NAPS" = 2 ] &&
			pass "a real clock and a whole-second sleep wait a 1000 ms bound out ($(str "$J" waited_ms) ms, $NAPS asks)" ||
			fail "a real clock and a whole-second sleep: exit $T_STATUS, $NAPS asks, event $J"

		# THE READINESS CHECK IS SPENT INSIDE THE BOUND (#403). On a loaded host
		# the first check alone cost just over 50 ms, and the hook gave up at
		# waited_ms 51 without one nap. A `tail` that costs 60 ms makes that host
		# deterministic, and one whose own fractional sleep fails says so rather
		# than quietly costing nothing.
		REAL_TAIL=$(command -v tail)
		mkdir -p "$SCRATCH/slowcheck-403"
		printf '#!/bin/sh\n"%s" 0.06 || { : >"%s/slowcheck-403.broken"; exit 1; }\nexec "%s" "$@"\n' \
			"$REAL_SLEEP" "$SCRATCH" "$REAL_TAIL" >"$SCRATCH/slowcheck-403/tail"
		chmod +x "$SCRATCH/slowcheck-403/tail"
		rm -f "$SCRATCH/slowcheck-403.broken"
		new_trace
		stop_on "$SCRATCH/sub-head-308.jsonl"
		STUBS="$SCRATCH/slowcheck-403:$SCRATCH/whole-308" timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=1000
		W=$(ev_of agent.stop | sed -n '1p')
		[ "$T_STATUS" = 0 ] && [ "$(str "$W" waited_ms)" -ge 1000 ] 2>/dev/null && [ "$NAPS" = 2 ] &&
			[ ! -e "$SCRATCH/slowcheck-403.broken" ] &&
			pass "a readiness check costing 60 ms still waits a 1000 ms bound out ($(str "$W" waited_ms) ms, $NAPS asks)" ||
			fail "a 60 ms readiness check cut the wait short: exit $T_STATUS, $NAPS asks, event $W"

		# THE OVERRUN IS BOUNDED. In whole-second mode the wait reaches the bound
		# and may pass it by at most one whole-second nap plus a check: a 2500 ms
		# bound with the same 60 ms check takes two whole seconds and no third,
		# and reports no more than 2500 + 1000 + the check's cost (60 ms and the
		# process it runs in, 200 ms in all).
		new_trace
		stop_on "$SCRATCH/sub-head-308.jsonl"
		STUBS="$SCRATCH/slowcheck-403:$SCRATCH/whole-308" timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=2500
		O=$(ev_of agent.stop | sed -n '1p')
		[ "$T_STATUS" = 0 ] && [ "$NAPS" = 3 ] && [ "$(str "$O" waited_ms)" -le 3700 ] 2>/dev/null &&
			[ ! -e "$SCRATCH/slowcheck-403.broken" ] &&
			pass "a 2500 ms bound overruns by at most one nap and a check ($(str "$O" waited_ms) ms, $NAPS asks)" ||
			fail "a 2500 ms whole-second wait overran its ceiling: exit $T_STATUS, $NAPS asks, event $O"
	fi

	# THE READINESS RULE, half by half (hook_final's comment calls each one
	# load-bearing, so each has a leg that fails without it). Built from the
	# fixture: line 11 is a user line, line 20 the final assistant line.
	sed -n '20p' "$FIX/subagent-transcript.redacted.jsonl" >"$SCRATCH/final-line-308.jsonl"
	sed -n '11p' "$FIX/subagent-transcript.redacted.jsonl" >"$SCRATCH/user-line-308.jsonl"
	# final <label> <file> <expect: final|not> — run the hook with a short bound
	# and read which way it went.
	final() {
		new_trace
		stop_on "$2"
		timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
		_f=$(ev_of agent.stop | sed -n '1p')
		if [ "$3" = final ]; then
			[ -n "$(num "$_f" tok_out)" ] && pass "$1 reads as final" || fail "$1 did not read as final: $_f"
		else
			[ "$(str "$_f" outcome)" = fail ] && [ -z "$(num "$_f" tok_out)" ] &&
				pass "$1 is not final" || fail "$1 read as final: $_f"
		fi
	}
	cat "$FIX/subagent-transcript.redacted.jsonl" "$SCRATCH/user-line-308.jsonl" >"$SCRATCH/resumed-308.jsonl"
	final "an old end_turn followed by the user line that resumed the subagent" "$SCRATCH/resumed-308.jsonl" not
	{ cat "$SCRATCH/sub-head-308.jsonl"; sed 's/"stop_reason":"end_turn"/"stop_reason":null/' "$SCRATCH/final-line-308.jsonl"; } >"$SCRATCH/null-308.jsonl"
	final "a last assistant line with stop_reason null (a streamed block before its last)" "$SCRATCH/null-308.jsonl" not
	{ cat "$SCRATCH/sub-head-308.jsonl"; sed 's/"stop_reason":"end_turn"/"stop_reason":"max_tokens"/' "$SCRATCH/final-line-308.jsonl"; } >"$SCRATCH/max-308.jsonl"
	final "a last assistant line that stopped on max_tokens" "$SCRATCH/max-308.jsonl" final
	sed 's/"type":"\(user\|assistant\)"/"type": "\1"/g; s/"stop_reason":"/"stop_reason": "/g' \
		"$FIX/subagent-transcript.redacted.jsonl" >"$SCRATCH/spaced-308.jsonl"
	grep -q '"type": "assistant"' "$SCRATCH/spaced-308.jsonl" &&
		final "a transcript serialised with a space after each colon" "$SCRATCH/spaced-308.jsonl" final ||
		fail "the spaced fixture was not built"

	# A MALFORMED BOUND WITH TRACING OFF says nothing: there is nothing to wait
	# for and nowhere to write, so a typo must not speak on every stop.
	stop_on "$SCRATCH/sub-head-308.jsonl"
	timed TRACE_DIR= TRACE_AGENT_WAIT_MS=soon
	[ "$T_STATUS" = 0 ] && [ -z "$T_ERR" ] && [ "$NAPS" = 0 ] &&
		pass "with tracing off a malformed bound is not refused aloud" ||
		fail "with tracing off a malformed bound: exit $T_STATUS, $NAPS naps, stderr '$T_ERR'"
else
	echo "  skip  node is not on PATH — the wait legs read tokens with the extractor"
fi

# ---------------------------------------------------------------------------
banner "28. The field reader on a compact payload, the shape a live hook gets"
# ---------------------------------------------------------------------------
# The checked-in payloads are pretty-printed because the REDACTION reformatted
# them; a live hook's stdin is compact JSON on one line (#309). `hook_field`'s
# greedy `.*` means the LAST match on a line wins, so on the live shape every
# key the hooks read must occur exactly once at top level — and the text a
# model wrote into `last_assistant_message`, which arrives after the ids and
# may quote them, must never answer for one. JSON escapes every quote inside a
# string, so a quoted `"agent_id":"…"` there is `\"agent_id\":\"…\"` and the
# anchor never sees a bare `,"` before it.
COMPACT='{"session_id":"'"$SESSION"'","transcript_path":"/p/main.jsonl","cwd":"/tmp/spike-proj","prompt_id":"fbfc3940-88d4-4de5-93bf-4acc79bb4f61","permission_mode":"bypassPermissions","agent_id":"'"$AGENT"'","agent_type":"general-purpose","effort":{"level":"high"},"hook_event_name":"SubagentStop","stop_hook_active":false,"agent_transcript_path":"/p/sub.jsonl","last_assistant_message":"done, {\"agent_id\":\"evil\",\"session_id\":\"evil\",\"transcript_path\":\"/evil\"}","background_tasks":[],"session_crons":[],"reason":"other","source":"startup"}'
printf '%s' "$COMPACT" | grep -c '' | grep -qx 1 && pass "the compact payload is one line" ||
	fail "the compact fixture is not one line"
field() {
	printf '%s' "$COMPACT" | (cd "$HOOKS" && sh -c '. ./hook.lib.sh; hook_read; hook_field "$1"' hook-field-case "$1")
}
for pair in session_id="$SESSION" agent_id="$AGENT" agent_type=general-purpose \
	transcript_path=/p/main.jsonl agent_transcript_path=/p/sub.jsonl cwd=/tmp/spike-proj \
	reason=other source=startup; do
	k=${pair%%=*}
	want=${pair#*=}
	got=$(field "$k")
	[ "$got" = "$want" ] && pass "hook_field $k reads '$want' on the compact line" ||
		fail "hook_field $k read '$got' on the compact line, expected '$want'"
done
[ "$(field level)" = high ] &&
	pass "a nested key reads as if top-level — the limit the comment names, harmless while no hook reads one" ||
	fail "hook_field level read '$(field level)' — the comment's account of a nested key is wrong"
# The two READMEs beside the hooks tell the same story as the comment: every
# live payload is compact, and the session fixtures are pretty only because
# the redaction reformatted them (review of PR #315, M-2).
for doc in "$FIX/README.md" "$KIT/adapters/claude-code/README.md"; do
	d=$(tr '\n' ' ' <"$doc" | tr -s ' ' | tr '[:upper:]' '[:lower:]')
	case $d in
	*"unlike the pretty-printed session payloads"*)
		fail "${doc#"$KIT"/} still says the session payloads arrive pretty-printed — every live payload is compact" ;;
	*"every live payload arrives compact"*) pass "${doc#"$KIT"/} says every live payload arrives compact" ;;
	*) fail "${doc#"$KIT"/} does not say every live payload arrives compact" ;;
	esac
done

# ---------------------------------------------------------------------------
banner "29. One message id, two usage blocks: the last one is the message's usage"
# ---------------------------------------------------------------------------
# Ticket #343, retro 20261001T093317Z finding F5c. A response that opens with a
# thinking block is written as a line carrying a PARTIAL usage snapshot, then
# as the tool-use or text line carrying the final one — same message.id, same
# requestId, a different output_tokens. The byte-identical-usage decision did
# not hold, and the drift refusal turned 60 real subagent stops into `fail`.
# The fixture pair is one real captured session (2.1.285) with one subagent;
# its cost-state line is the oracle, exactly as section 5's is: the session's
# usage plus the subagent's must equal it, and that holds only if the LAST
# block per id is the one counted (the first gives tok_out 307, not 419).
TFIX="$FIX/thinking-transcript.redacted.jsonl"
TSUB="$FIX/thinking-subagent-transcript.redacted.jsonl"
TMODEL=claude-haiku-4-5-20251001
TSESSION343=bb589627-2e22-472c-a3fc-92fa18e27ce4
TAGENT343=acfe6f1fbadd45fac
# The premise, checked rather than assumed: one id, two different tok_out.
tdup=$(grep -o '"id":"msg_011CfZXyUJMx7CpnvxyFG4X1"' "$TSUB" | wc -l | tr -d ' ')
[ "$tdup" = 2 ] && grep -q '"output_tokens":1,' "$TSUB" && grep -q '"output_tokens":113,' "$TSUB" &&
	pass "premise: the subagent fixture carries one id twice, output_tokens 1 then 113" ||
	fail "premise: the fixture no longer carries the two-block id"
# trollup <key> — one number from the thinking fixture's cost-state line.
trollup() {
	sed -n '$p' "$TFIX" | sed -n 's/.*"'"$TMODEL"'":{\([^}]*\)}.*/\1/p' |
		sed -n 's/.*"'"$1"'":\([0-9]*\).*/\1/p'
}
if [ "$HAVE_NODE" = 1 ]; then
	t_exec node "$EXTRACTOR" "$TSUB"
	[ "$T_STATUS" = 0 ] && pass "the extractor reads the two-block transcript (exit 0)" ||
		fail "the extractor exited $T_STATUS on the two-block transcript: $T_ERR"
	[ "$T_OUT" = "$TMODEL 18 158 15600 13892 2 msg_011CfZXycwXfJKUZUXVPyGsv" ] &&
		pass "one row: the last block per id, two messages, nothing from the superseded block" ||
		fail "the row is '$T_OUT'"

	# The demo: the subagent-stop hook over the fixture.
	new_trace
	set_key transcript_path "$SCRATCH/thinking-main-343.jsonl" <"$FIX/subagent-stop.payload.json" |
		set_key agent_transcript_path "$SCRATCH/thinking-sub-343.jsonl" |
		set_key session_id "$TSESSION343" | set_key agent_id "$TAGENT343" >"$SCRATCH/thinking-stop-343.json"
	cp "$TFIX" "$SCRATCH/thinking-main-343.jsonl"
	cp "$TSUB" "$SCRATCH/thinking-sub-343.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/thinking-stop-343.json"
	[ "$T_STATUS" = 0 ] && pass "the subagent-stop hook exits 0" || fail "the hook exited $T_STATUS: $T_ERR"
	[ "$(ev_of agent.stop | wc -l | tr -d ' ')" = 1 ] && pass "exactly one agent.stop event" ||
		fail "expected one agent.stop, got: $(ev_of agent.stop)"
	A=$(ev_of agent.stop | sed -n '1p')
	[ "$(str "$A" outcome)" != fail ] && [ -n "$(num "$A" tok_out)" ] &&
		pass "it carries tokens, not a fail" || fail "the agent.stop is: $A"
	[ "$(str "$A" model)" = "$TMODEL" ] && pass "and names $TMODEL" || fail "model is '$(str "$A" model)'"

	# The oracle: session.usage + agent.stop = the rollup, all four counts.
	set_key transcript_path "$SCRATCH/thinking-main-343.jsonl" <"$FIX/session-end.payload.json" |
		set_key session_id "$TSESSION343" >"$SCRATCH/thinking-end-343.json"
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/thinking-end-343.json" >/dev/null 2>&1
	for pair in tok_in:inputTokens tok_out:outputTokens \
		tok_cache_w:cacheCreationInputTokens tok_cache_r:cacheReadInputTokens; do
		f=${pair%:*}
		key=${pair#*:}
		want=$(trollup "$key")
		got=$(($(sum_tok "$f" session.usage) + $(sum_tok "$f" agent.stop)))
		[ -n "$want" ] && [ "$got" = "$want" ] &&
			pass "$f: session.usage + agent.stop = $want, the rollup's $key" ||
			fail "$f: the trace totals $got, the rollup says '$want'"
	done

	# The superseded block is still READ: shape drift on it is still drift.
	sed '12s/"output_tokens":/"output_tokenz":/' "$TSUB" >"$SCRATCH/thinking-drift-343.jsonl"
	t_exec node "$EXTRACTOR" "$SCRATCH/thinking-drift-343.jsonl"
	[ "$T_STATUS" = 2 ] && case $T_ERR in *output_tokens*) true ;; *) false ;; esac &&
		pass "a renamed usage key on the superseded line still exits 2, naming the key" ||
		fail "a renamed key on the superseded line: exit $T_STATUS, '$T_ERR'"
	sed '13s/"model":"[^"]*"/"model":"claude-other-1"/' "$TSUB" >"$SCRATCH/thinking-model-343.jsonl"
	t_exec node "$EXTRACTOR" "$SCRATCH/thinking-model-343.jsonl"
	[ "$T_STATUS" = 2 ] && case $T_ERR in *"different model"*) true ;; *) false ;; esac &&
		pass "the same id under a different model is still drift, and says so" ||
		fail "a changed model under one id: exit $T_STATUS, '$T_ERR'"
	sed '13s/"requestId":"[^"]*"/"requestId":"req_other"/' "$TSUB" >"$SCRATCH/thinking-req-343.jsonl"
	t_exec node "$EXTRACTOR" "$SCRATCH/thinking-req-343.jsonl"
	[ "$T_STATUS" = 2 ] && case $T_ERR in *"different requestId"*) true ;; *) false ;; esac &&
		pass "the same id under a different requestId is still drift, and says so" ||
		fail "a changed requestId under one id: exit $T_STATUS, '$T_ERR'"
	sed '13s/"model":"[^"]*",//' "$TSUB" >"$SCRATCH/thinking-nomodel-343.jsonl"
	t_exec node "$EXTRACTOR" "$SCRATCH/thinking-nomodel-343.jsonl"
	[ "$T_STATUS" = 2 ] && case $T_ERR in *"message.model"*) true ;; *) false ;; esac &&
		pass "a missing model on the final block is still drift, naming the key" ||
		fail "a missing model: exit $T_STATUS, '$T_ERR'"

	# THE SUPERSEDING RULE IS NARROW (review of PR #363, M-1). Only a later
	# block that GROWS output_tokens with the other three counts equal is the
	# final snapshot. The same pair written final-first would sum 46 where the
	# truth is 158 — so a shrinking output, or any change in the input or cache
	# counts, is still drift: exit 2, naming the id and the field.
	sed -n '13p' "$TSUB" >"$SCRATCH/thinking-l13-343.jsonl"
	{ sed -n '1,11p' "$TSUB"; cat "$SCRATCH/thinking-l13-343.jsonl"; sed -n '12p;14,$p' "$TSUB"; } >"$SCRATCH/thinking-swap-343.jsonl"
	t_exec node "$EXTRACTOR" "$SCRATCH/thinking-swap-343.jsonl"
	[ "$T_STATUS" = 2 ] && case $T_ERR in *msg_011CfZXyUJMx7CpnvxyFG4X1*tok_out*) true ;; *) false ;; esac &&
		pass "the pair written final-first (output 113 then 1) is drift, naming the id and tok_out" ||
		fail "the final-first pair: exit $T_STATUS, row '$T_OUT', '$T_ERR'"
	for pair in tok_in:input_tokens tok_cache_w:cache_creation_input_tokens tok_cache_r:cache_read_input_tokens; do
		f=${pair%:*}
		key=${pair#*:}
		sed '13s/"'"$key"'":\([0-9]*\)/"'"$key"'":9\1/' "$TSUB" >"$SCRATCH/thinking-$f-343.jsonl"
		t_exec node "$EXTRACTOR" "$SCRATCH/thinking-$f-343.jsonl"
		[ "$T_STATUS" = 2 ] && case $T_ERR in *msg_011CfZXyUJMx7CpnvxyFG4X1*"$f"*) true ;; *) false ;; esac &&
			pass "a later block whose $f differs is drift, naming the id and $f" ||
			fail "a later block with a different $f: exit $T_STATUS, row '$T_OUT', '$T_ERR'"
	done

	# A delta read anchored on the two-block id counts it once, in the earlier
	# read, and the anchor's later block is not a new message.
	t_exec node "$EXTRACTOR" --after msg_011CfZXyUJMx7CpnvxyFG4X1 "$TSUB"
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$TMODEL 8 45 1708 13892 1 msg_011CfZXycwXfJKUZUXVPyGsv" ] &&
		pass "--after the two-block id counts only the message after it" ||
		fail "--after the two-block id: exit $T_STATUS, '$T_OUT'"
else
	echo "  skip  node is not on PATH — the two-block legs need the extractor"
fi

# ---------------------------------------------------------------------------
banner "30. No node: the reason names the fix, and the README says where it goes (#350)"
# ---------------------------------------------------------------------------
# Section 7 holds that a hook without node records a reason naming node. The
# retro of 2026-10-01 (finding F5a) found 4 of 4 session.usage and 41 agent.stop
# events in one window failing exactly that way, in a repository whose node is
# managed per user and lives nowhere the hooks' PATH reaches. The reason said
# what was missing and nothing about what to do; the fix is a personal,
# uncommitted settings entry in the agent harness — never a committed machine
# path — and the event is where an operator first meets the gap. So the reason
# names that file, and points at the adapter README section that gives the
# entry's shape — by its heading, which this section reads back out of the
# reason and looks up, so a renamed heading is a red suite rather than a
# pointer at nothing. Driven RED first against the section-7 reason and a
# README with no such section. Section 7 already asserts the session-end leg
# exits 0 and names node; here that pair is asserted on the subagent leg only.
#
# A MACHINE PATH, for both the reason and the README section: anything rooted
# at a directory that is one machine's or one platform's. One pattern for the
# two, so they cannot drift apart (review of PR #367, M-2).
MACHINE_PATH='(^|[^A-Za-z0-9_])/(home|Users|root|opt|usr|nix|var)/'
ADAPTER_README="$KIT/adapters/claude-code/README.md"
if env PATH="$NONODE" sh -c 'command -v node >/dev/null 2>&1'; then
	fail "the scrubbed PATH still finds node — the leg would prove nothing"
else
	for h in session-end subagent-stop; do
		case $h in
		session-end) P="$SCRATCH/end.json" K=session.usage ;;
		*) P="$SCRATCH/sub-stop.json" K=agent.stop ;;
		esac
		new_trace
		t_exec env PATH="$NONODE" TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS= sh "$HOOKS/$h.sh" <"$P"
		F=$(ev_of "$K" | sed -n '1p')
		R=$(str "$F" reason)
		if [ "$h" = subagent-stop ]; then
			[ "$T_STATUS" = 0 ] && pass "$h.sh exits 0 with no node on PATH" ||
				fail "$h.sh exited $T_STATUS with no node: $T_ERR"
			case $R in
			*node*) pass "$K's reason names node" ;;
			*) fail "$K's reason does not name node: $F" ;;
			esac
		fi
		case $R in
		*settings.local.json*) pass "$K's reason names the personal settings file the path goes in" ;;
		*) fail "$K's reason does not say where the path goes (no settings.local.json): $F" ;;
		esac
		case $R in
		*adapters/claude-code/README.md*) pass "and points at the adapter README for the entry's shape" ;;
		*) fail "$K's reason does not point at adapters/claude-code/README.md: $F" ;;
		esac
		if printf '%s\n' "$R" | grep -Eq "$MACHINE_PATH"; then
			fail "$K's reason carries a machine path: $F"
		else
			pass "and carries no machine path of its own"
		fi
		# The heading the reason cites is the one the README has — read out of
		# the event, never typed here twice.
		H=$(printf '%s\n' "$R" | sed -n 's/.*adapters\/claude-code\/README\.md: \([^)]*\)).*/\1/p')
		if [ -z "$H" ]; then
			fail "$K's reason names the README but no section heading after it: $F"
		elif grep -Fxq "### $H" "$ADAPTER_README"; then
			pass "and the heading it cites, '$H', is a section of the README"
		else
			fail "$K's reason cites a README heading that does not exist: '$H'"
		fi
	done
fi

# The README section the reason points at. Its heading names the case (node
# managed per user); its body gives the settings file, the env block and the
# PATH key; and it holds no absolute machine path — a path that is right on
# one machine is wrong on every other, and a reader copies the nearest
# example. The section is the heading through to the next heading.
SECTION=$(awk '
	/^#+ / && found { exit }
	/^#+ / && tolower($0) ~ /node/ && tolower($0) ~ /per user/ { found = 1 }
	found { print }
' "$ADAPTER_README")
if [ -n "$SECTION" ]; then
	pass "adapters/claude-code/README.md has a section on node managed per user"
	for want in settings.local.json '"env"' PATH; do
		case $SECTION in
		*"$want"*) pass "and the section names $want" ;;
		*) fail "the section never names $want" ;;
		esac
	done
	case $SECTION in
	*uncommitted* | *"not committed"* | *"never committed"*) pass "and says the entry is uncommitted" ;;
	*) fail "the section does not say the entry stays uncommitted" ;;
	esac
	if printf '%s\n' "$SECTION" | grep -Eq "$MACHINE_PATH"; then
		fail "the section names an absolute machine path: $(printf '%s\n' "$SECTION" | grep -E "$MACHINE_PATH" | sed -n '1p')"
	else
		pass "and names no absolute machine path"
	fi
else
	fail "adapters/claude-code/README.md has no heading naming node managed per user"
fi

banner "31. A phantom stop writes nothing; an unreadable transcript is a named failure"
# ---------------------------------------------------------------------------
# Ticket #344 (retro 20261001T093317Z, F5b). A payload naming a transcript
# that does not exist is a phantom and writes no event; one naming a file that
# exists and cannot be read is a real stop whose usage is lost, recorded
# outcome=fail at once, naming the cause. The adapter README holds the why.
#
# None of these legs needs node: neither shape reaches the extractor.

# stop_on and timed are section 27's, defined outside its node guard.

# THE PHANTOM, with no bound and with one: nothing in the day file, nothing on
# either stream, no nap.
for bound in '' 5000; do
	new_trace
	stop_on "$SCRATCH/never-there-344.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS="$bound"
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] && [ "$NAPS" = 0 ] &&
		pass "a phantom stop (bound '${bound:-none}') exits 0, silent, without a nap" ||
		fail "a phantom stop (bound '${bound:-none}'): exit $T_STATUS, $NAPS naps, stdout '$T_OUT', stderr '$T_ERR'"
	[ -z "$(ev_of agent.stop)" ] &&
		pass "and writes no agent.stop event" ||
		fail "a phantom stop was recorded: $(ev_of agent.stop)"
	case $(events) in *'"outcome":"fail"'*) fail "a phantom stop put a fail line in the day file: $(events)" ;;
	*) pass "and the day file gains no fail line" ;; esac
done

# THE UNREADABLE FILE, with no bound and with one. Root reads a mode-000 file,
# so the leg cannot be driven there and says so.
if [ "$(id -u)" = 0 ]; then
	echo "  skip  running as root — a mode-000 file is readable, so the unreadable leg cannot be driven"
else
	cp "$FIX/subagent-transcript.redacted.jsonl" "$SCRATCH/unreadable-344.jsonl"
	chmod 000 "$SCRATCH/unreadable-344.jsonl"
	for bound in '' 5000; do
		new_trace
		stop_on "$SCRATCH/unreadable-344.jsonl"
		timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS="$bound"
		U=$(ev_of agent.stop)
		[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] && [ "$NAPS" = 0 ] &&
			pass "an unreadable transcript (bound '${bound:-none}') exits 0, silent, without a nap" ||
			fail "an unreadable transcript (bound '${bound:-none}'): exit $T_STATUS, $NAPS naps, stdout '$T_OUT', stderr '$T_ERR'"
		[ "$(printf '%s\n' "$U" | grep -c .)" = 1 ] && [ "$(str "$U" outcome)" = fail ] && [ -z "$(num "$U" tok_out)" ] &&
			pass "and records one agent.stop outcome=fail with no tokens" ||
			fail "an unreadable transcript recorded: $U"
		case $(str "$U" reason) in *'cannot be read'*) pass "whose reason names the cause" ;;
		*) fail "the reason does not say the transcript cannot be read: $(str "$U" reason)" ;; esac
	done
	chmod 600 "$SCRATCH/unreadable-344.jsonl"
fi

# THE RECORD. The adapter README says which shape a phantom takes.
d=$(tr '\n' ' ' <"$KIT/adapters/claude-code/README.md" | tr -s ' ' | tr '[:upper:]' '[:lower:]')
case $d in *"a phantom stop writes no event"*) pass "the adapter README records that a phantom stop writes no event" ;;
*) fail "the adapter README does not record the phantom stop's shape" ;; esac

# ---------------------------------------------------------------------------
banner "32. SessionStart records how far its checkout is behind origin/main (#384)"
# ---------------------------------------------------------------------------
# Retro 20261001T150216Z, finding G1. The kit's hooks execute the checkout they
# live in, and that checkout sat ~140 commits behind main for four hours with
# nothing saying so: every adapter fix of the wave was inert for the kit's own
# trace. The session-start hook now records the lag as data.behind — read with
# plain git from the LAST FETCHED origin/main, never a fetch of its own — and,
# past the policy threshold TRACE_BEHIND_WARN, says so once on stderr. With no
# origin/main it records nothing and still exits 0.
#
# A hook measures the checkout it LIVES in, so each leg copies the hooks and
# the shared script into a scratch repository with a real remote, and runs the
# copy. None of these legs needs node.

# behind_copy <dir> — the hooks and trace.sh, copied where a checkout would hold them.
behind_copy() {
	mkdir -p "$1/adapters/claude-code/hooks" "$1/scripts"
	cp "$HOOKS"/*.sh "$HOOKS"/*.mjs "$1/adapters/claude-code/hooks/"
	cp "$KIT/scripts/trace.sh" "$KIT/scripts/trace.config.sh" "$1/scripts/"
}

# behind_kit <dir> — a scratch checkout holding that copy, one commit, no
# remote yet.
behind_kit() {
	behind_copy "$1"
	t_git_identity "$1" "Behind Fixture" "behind@example.invalid"
	git -C "$1" add -A >/dev/null
	git -C "$1" commit -q -m "chore: the checkout the hooks run from"
}

# behind_remote <dir> <commits ahead> — give <dir> an origin whose main is
# <commits ahead> past its HEAD, FETCHED, so the lag is in the last fetched ref.
behind_remote() {
	git init -q --bare -b main "$1.remote.git"
	git -C "$1" remote add origin "$1.remote.git"
	git -C "$1" push -q origin main 2>/dev/null
	git clone -q "$1.remote.git" "$1.other" 2>/dev/null
	t_git_identity "$1.other" "Behind Fixture" "behind@example.invalid" >/dev/null 2>&1
	_br_i=0
	while [ "$_br_i" -lt "$2" ]; do
		_br_i=$((_br_i + 1))
		git -C "$1.other" commit -q --allow-empty -m "feat: main moves on $_br_i"
	done
	git -C "$1.other" push -q origin main 2>/dev/null
	git -C "$1" fetch -q origin 2>/dev/null
}

# start_in <dir> [env assignments…] — run <dir>'s copy of the session-start hook
# on the fixture payload, into a fresh trace. Sets S_* and START.
start_in() {
	_si_dir=$1
	shift
	new_trace
	t_exec env TRACE_DIR="$TDIR" "$@" \
		sh "$_si_dir/adapters/claude-code/hooks/session-start.sh" <"$SCRATCH/start.json"
	START=$(ev_of session.start | sed -n '1p')
}

# behind_notes — how many stderr lines of the last run say the checkout is behind.
behind_notes() { printf '%s\n' "$T_ERR" | grep -c 'behind origin/main' || :; }

# BEHIND BY TWO: the field says 2; past a threshold of 1 the note prints ONCE.
B2="$SCRATCH/behind-two-384"
behind_kit "$B2"
behind_remote "$B2" 2
start_in "$B2"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	pass "a checkout two behind: the hook exits 0, silent on stdout" ||
	fail "a checkout two behind: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
[ "$(str "$START" behind)" = 2 ] &&
	pass "and its session.start carries data.behind=2" ||
	fail "a checkout two behind recorded: $START"
[ "$(behind_notes)" = 0 ] &&
	pass "with no threshold set, nothing is said on stderr — the shipped default is silence" ||
	fail "with no threshold the hook still said: $T_ERR"
start_in "$B2" TRACE_BEHIND_WARN=1
[ "$T_STATUS" = 0 ] && [ "$(str "$START" behind)" = 2 ] &&
	pass "past a threshold of 1: still exit 0, still data.behind=2 (stdout's object is section 35's)" ||
	fail "past the threshold: exit $T_STATUS, stdout '$T_OUT', event $START"
[ "$(behind_notes)" = 1 ] &&
	pass "and stderr says so exactly once" ||
	fail "past the threshold stderr said it $(behind_notes) times: $T_ERR"
case $T_ERR in *'is 2 commits behind'*'TRACE_BEHIND_WARN=1'*) pass "the note names the count and the threshold's variable" ;;
*) fail "the note does not name the count and TRACE_BEHIND_WARN: $T_ERR" ;; esac
start_in "$B2" TRACE_BEHIND_WARN=2
[ "$(behind_notes)" = 0 ] &&
	pass "AT the threshold (2 behind, threshold 2) nothing is said — the note is for MORE than it" ||
	fail "at the threshold the hook still said: $T_ERR"

# THE POLICY FILE, not only the environment: the kit's twin is how this repo
# sets it, so the file has to be read the way TRACE_AGENT_WAIT_MS is.
printf "TRACE_BEHIND_WARN='1'\n" >"$SCRATCH/behind-policy-384.sh"
start_in "$B2" TRACE_CONFIG="$SCRATCH/behind-policy-384.sh"
[ "$(behind_notes)" = 1 ] &&
	pass "a threshold the policy file names is read too" ||
	fail "the policy file's TRACE_BEHIND_WARN=1 produced: '$T_ERR'"
start_in "$B2" TRACE_CONFIG="$SCRATCH/behind-policy-384.sh" TRACE_BEHIND_WARN=
[ "$(behind_notes)" = 0 ] &&
	pass "and an environment value of '' turns it off even when the file names one" ||
	fail "an empty environment threshold still printed: $T_ERR"

# A MALFORMED THRESHOLD is refused, named, and never a failure — the values
# section 27 drives for TRACE_AGENT_WAIT_MS, the leading zero (sh reads 0100 as
# octal) and six digits among them.
for bad in ten 1.5 -5 0100 1000000; do
	start_in "$B2" TRACE_BEHIND_WARN="$bad"
	[ "$T_STATUS" = 0 ] && [ "$(behind_notes)" = 0 ] && [ "$(str "$START" behind)" = 2 ] &&
		pass "a malformed threshold '$bad': exit 0, no behind note, the field still recorded" ||
		fail "a malformed threshold '$bad': exit $T_STATUS, event $START, stderr '$T_ERR'"
	case $T_ERR in *TRACE_BEHIND_WARN*"'$bad'"*) pass "and the refused '$bad' is named on stderr" ;;
	*) fail "the malformed threshold '$bad' was not named: $T_ERR" ;; esac
done

# NEVER A FETCH: main moves again on the remote, unfetched; the hook still
# reads the last fetched ref, so the count does not move.
git -C "$B2.other" commit -q --allow-empty -m "feat: main moves, unfetched"
git -C "$B2.other" push -q origin main 2>/dev/null
start_in "$B2"
[ "$(str "$START" behind)" = 2 ] &&
	pass "a commit pushed but not fetched does not count — the hook never fetches" ||
	fail "after an unfetched push the hook recorded: $START"

# LEVEL: the field says 0, and no threshold makes a note of it.
L0="$SCRATCH/level-384"
behind_kit "$L0"
behind_remote "$L0" 0
start_in "$L0" TRACE_BEHIND_WARN=0
[ "$T_STATUS" = 0 ] && [ "$(str "$START" behind)" = 0 ] &&
	pass "a checkout level with origin/main records data.behind=0" ||
	fail "a level checkout: exit $T_STATUS, event $START"
[ "$(behind_notes)" = 0 ] &&
	pass "and says nothing, even at threshold 0" ||
	fail "a level checkout still said: $T_ERR"

# NO REMOTE: no field, exit 0, nothing on either stream about it.
N0="$SCRATCH/no-remote-384"
behind_kit "$N0"
start_in "$N0" TRACE_BEHIND_WARN=0
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -n "$START" ] &&
	pass "a checkout with no origin/main: exit 0, silent, the session.start still written" ||
	fail "no remote: exit $T_STATUS, stdout '$T_OUT', event '$START', stderr '$T_ERR'"
case $START in *'"behind"'*) fail "a checkout with no origin/main recorded a behind field: $START" ;;
*) pass "and it carries no behind field" ;; esac
[ "$(behind_notes)" = 0 ] &&
	pass "and nothing is said about a lag it cannot read" ||
	fail "with no remote the hook still said: $T_ERR"

# NOT A REPOSITORY AT ALL: the hooks copied somewhere git does not answer.
NG="$SCRATCH/no-git-384"
behind_copy "$NG"
start_in "$NG" GIT_CEILING_DIRECTORIES="$SCRATCH" TRACE_BEHIND_WARN=0
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	case $START in *'"behind"'*) false ;; *) true ;; esac &&
	pass "outside any repository: exit 0, silent, no behind field" ||
	fail "outside a repository: exit $T_STATUS, stdout '$T_OUT', event '$START'"

# A LINKED WORKTREE MEASURES THE ROOT. The kit's hooks execute from the root
# checkout, so a session opened in worktree/<slug> must report the ROOT's lag
# — the working tree of git's common directory, the derivation scripts/trace.sh
# uses — and never its own feature branch's, where being behind is normal.
WR="$SCRATCH/wt-root-384"
behind_kit "$WR"
WBASE=$(git -C "$WR" rev-parse HEAD)
behind_remote "$WR" 2
git -C "$WR" merge -q --ff-only origin/main
git -C "$WR" worktree add -q -b feat/wt-384 "$WR.wt" "$WBASE" 2>/dev/null
start_in "$WR.wt" TRACE_BEHIND_WARN=1
[ "$T_STATUS" = 0 ] && [ "$(str "$START" behind)" = 0 ] &&
	pass "from a worktree two behind on its feature branch, a level ROOT records data.behind=0" ||
	fail "a level root seen from a worktree: exit $T_STATUS, event $START"
[ "$(str "$START" behind_of)" = root ] &&
	pass "and the event says what was measured: data.behind_of=root" ||
	fail "no data.behind_of=root on: $START"
[ "$(behind_notes)" = 0 ] &&
	pass "and says nothing about the feature branch" ||
	fail "a level root still drew a note from the worktree: $T_ERR"
git -C "$WR" reset -q --hard "$WBASE"
start_in "$WR.wt" TRACE_BEHIND_WARN=1
[ "$(str "$START" behind)" = 2 ] &&
	pass "a root two behind records data.behind=2 from inside the worktree" ||
	fail "a root two behind, seen from the worktree: $START"
case $T_ERR in *"$WR is 2 commits behind"*) pass "and the note names the root's path, not the worktree's" ;;
*) fail "the note does not name the root path $WR: $T_ERR" ;; esac

# THE POLICY. The shipped file documents the variable and leaves it empty; the
# kit's twin sets it.
grep -q "^TRACE_BEHIND_WARN=''$" "$KIT/scripts/trace.config.sh" &&
	pass "scripts/trace.config.sh documents TRACE_BEHIND_WARN and ships it empty" ||
	fail "scripts/trace.config.sh has no empty TRACE_BEHIND_WARN line"
grep -qE "^TRACE_BEHIND_WARN='[1-9][0-9]*'$" "$KIT/scripts/trace.kit.config.sh" &&
	pass "the kit's own policy file sets a threshold" ||
	fail "scripts/trace.kit.config.sh sets no TRACE_BEHIND_WARN"

# THE RECORD. The adapter README documents the field and the switch beside
# their siblings.
d=$(tr '\n' ' ' <"$KIT/adapters/claude-code/README.md" | tr -s ' ')
case $d in *'data.behind'*'TRACE_BEHIND_WARN'*) pass "the adapter README documents data.behind and TRACE_BEHIND_WARN" ;;
*) fail "the adapter README does not document data.behind and TRACE_BEHIND_WARN" ;; esac

# THE READER. /housekeeping's checklist names the value and where it comes from.
d=$(tr '\n' ' ' <"$KIT/.agents/skills/housekeeping/CHECKLIST.md" | tr -s ' ')
case $d in *'session.start'*'data.behind'*) pass "the housekeeping checklist names the last session.start's data.behind" ;;
*) fail "the housekeeping checklist does not name session.start's data.behind" ;; esac

# ---------------------------------------------------------------------------
banner "33. A wait-bound stop says why: the transcript's last line, its age, its length"
# ---------------------------------------------------------------------------
# Ticket #387 (retro 20261001T150216Z, G4). 158 subagent stops in one window
# hit the ready-wait bound and said only that the transcript "did not end on a
# final message within the bound" — which cannot tell a bound too short (a
# young last line, still streaming) from an agent that never wrote a final
# message (an old one). So the fail event carries data.last_kind (the last
# line's top-level `type`, as the agent harness names it), data.last_age_ms
# (how old that line was when the bound elapsed) and data.lines. A transcript
# that ends inside the bound records tokens and none of the three.
#
# THE FIXTURE NEVER ENDS: section 27's first 19 lines, then one assistant line
# that called a tool — not final — written so that neither the first nor the
# last "type" on it is the top-level one, with an unbalanced brace and an
# escaped quoted key inside strings. Its mtime is set 30 s in the past: the
# age is the file's, since the last write is the last line landing.
{
	cat "$SCRATCH/sub-head-308.jsonl"
	printf '%s\n' '{"message":{"type":"message","role":"assistant","content":[{"type":"text","text":"a { brace and \"type\":\"fake\""},{"type":"tool_use","id":"t1","name":"Bash","input":{}}],"stop_reason":"tool_use"},"note":"\"type\":\"decoy\"","type":"assistant","toolUseResult":{"type":"text"},"uuid":"u-387"}'
} >"$SCRATCH/never-387.jsonl"
AGO_387=$(($(date +%s) - 30))
touch -d "@$AGO_387" "$SCRATCH/never-387.jsonl" 2>/dev/null ||
	touch -t "$(date -r "$AGO_387" +%Y%m%d%H%M.%S)" "$SCRATCH/never-387.jsonl"

new_trace
stop_on "$SCRATCH/never-387.jsonl"
timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=50
G=$(ev_of agent.stop)
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ "$(printf '%s\n' "$G" | grep -c .)" = 1 ] &&
	[ "$(str "$G" outcome)" = fail ] && [ -z "$(num "$G" tok_out)" ] &&
	pass "a transcript that never ends, 50 ms bound: exit 0, one agent.stop outcome=fail, no tokens" ||
	fail "never-ending transcript: exit $T_STATUS, stdout '$T_OUT', events: $G"
[ "$(str "$G" last_kind)" = assistant ] &&
	pass "data.last_kind is the last line's top-level type (assistant), not a nested one" ||
	fail "data.last_kind is '$(str "$G" last_kind)', expected assistant: $G"
[ "$(str "$G" lines)" = 20 ] && pass "data.lines is the transcript's 20 lines" ||
	fail "data.lines is '$(str "$G" lines)', expected 20: $G"
AGE_387=$(str "$G" last_age_ms)
[ "$AGE_387" -ge 30000 ] 2>/dev/null && [ "$AGE_387" -lt 150000 ] &&
	pass "data.last_age_ms is the last line's age when the bound elapsed (${AGE_387} ms, written 30 s before)" ||
	fail "data.last_age_ms is '$AGE_387', expected 30000 and up (slack for a loaded machine): $G"

# WHAT CANNOT BE READ IS LEFT OUT, never guessed (review of PR #394, M-1). A
# last line whose top-level type is not a plain word names no last_kind — not
# an empty one, not a placeholder, and not the nested "assistant" beneath it —
# while the other two keys still arrive.
{
	cat "$SCRATCH/sub-head-308.jsonl"
	printf '%s\n' '{"message":{"type":"assistant","stop_reason":"tool_use"},"type":"a b;c","uuid":"u-387b"}'
} >"$SCRATCH/oddkind-387.jsonl"
touch -d "@$AGO_387" "$SCRATCH/oddkind-387.jsonl" 2>/dev/null ||
	touch -t "$(date -r "$AGO_387" +%Y%m%d%H%M.%S)" "$SCRATCH/oddkind-387.jsonl"
new_trace
stop_on "$SCRATCH/oddkind-387.jsonl"
timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=50
O=$(ev_of agent.stop)
case $O in *'"last_kind"'*) fail "an unreadable top-level type still named a last_kind: $O" ;;
*) pass "a top-level type that is not a plain word names no last_kind" ;; esac
[ "$(str "$O" lines)" = 20 ] && [ "$(str "$O" last_age_ms)" -ge 30000 ] 2>/dev/null &&
	pass "and lines and last_age_ms still arrive" ||
	fail "lines or last_age_ms missing beside an unreadable kind: $O"

# NO MILLISECOND CLOCK: the age falls back to the file's whole seconds.
new_trace
stop_on "$SCRATCH/never-387.jsonl"
STUBS="$SCRATCH/noclock-308:$SCRATCH/naps-308" timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=50
N=$(ev_of agent.stop)
AGE_387=$(str "$N" last_age_ms)
[ "$AGE_387" -ge 30000 ] 2>/dev/null && [ $((AGE_387 % 1000)) = 0 ] &&
	pass "with no millisecond clock the age is whole seconds, still the file's (${AGE_387} ms)" ||
	fail "no-clock age is '$AGE_387', expected a whole-second multiple of at least 30000: $N"

# A TRANSCRIPT THAT ENDS INSIDE THE BOUND records tokens and none of the keys.
if [ "$HAVE_NODE" = 1 ]; then
	new_trace
	stop_on "$FIX/subagent-transcript.redacted.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=50
	F=$(ev_of agent.stop)
	[ "$(num "$F" tok_out)" = 156 ] && [ -z "$(str "$F" outcome)" ] &&
		pass "a transcript final inside the bound records its tokens" ||
		fail "a final transcript did not record its tokens: $F"
	case $F in *'"last_kind"'* | *'"last_age_ms"'* | *'"lines"'*)
		fail "a final transcript carried a wait-bound key: $F" ;;
	*) pass "and none of last_kind, last_age_ms, lines" ;; esac
else
	echo "  skip  node is not on PATH — the final-transcript leg reads tokens with the extractor"
fi

# ---------------------------------------------------------------------------
banner "34. PostToolUseFailure records the first line of the error as reason"
# ---------------------------------------------------------------------------
# A failed tool call's error may span many lines. The event's reason holds its
# first non-empty line, as written — quotes, dollar signs, backticks and
# backslashes included, since trace.sh escapes for JSON and nothing else needs
# to — with every character the trace refuses turned into a space and at most
# 300 characters kept; the full error stays in the result blob (#388).
# reason_of <event line> — the event's reason, DECODED from its JSON string, so
# a leg compares the text a reader gets back rather than the escaped bytes.
reason_of() {
	printf '%s\n' "$1" | node -e 'process.stdout.write(JSON.parse(require("fs").readFileSync(0, "utf8")).reason ?? "")'
}
if [ "$HAVE_NODE" = 1 ]; then
	# A simple error with multiple lines: first line as reason, full error in blob
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cat /nope"},"tool_use_id":"%s","error":"Exit code 1\\ncat: /nope: No such file or directory"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-fail-reason-388.json"
	PAYLOAD="$SCRATCH/tool-fail-reason-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	[ "$T_STATUS" = 0 ] && pass "a PostToolUseFailure with multiline error exits 0" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	[ "$(ev_of tool.use | grep -c '')" = 1 ] && [ "$(events | grep -c '')" = 1 ] &&
		pass "the failure writes exactly one event, a tool.use" ||
		fail "the failure wrote $(events | grep -c '') line(s): $(events)"
	VOUT=$(TRACE_DIR="$TDIR" sh "$KIT/scripts/trace.sh" verify 2>&1) &&
		pass "and trace.sh verify accepts the day file it was written to" ||
		fail "trace.sh verify refuses the day file: $VOUT"
	E=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$E" outcome)" = fail ] && pass "the event records outcome=fail" ||
		fail "the outcome is '$(str "$E" outcome)': $E"
	REASON=$(str "$E" reason)
	[ "$REASON" = "Exit code 1" ] && pass "the reason is the first line of the error: '$REASON'" ||
		fail "the reason is '$REASON', expected 'Exit code 1'"
	# Verify the full error is in the result blob
	ERH=$(str "$E" result_blob)
	FULL_ERR=$(cat "$(blob_file "$ERH")" 2>/dev/null)
	case $FULL_ERR in *"No such file or directory"*) pass "the result blob holds the full error" ;;
	*) fail "the result blob does not hold the full error: $FULL_ERR" ;; esac

	# An error with a single quote in the first line (should still be quote-safe)
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cmd"},"tool_use_id":"%s","error":"Can'"'"'t do it\\nmore details"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-fail-quote-388.json"
	PAYLOAD="$SCRATCH/tool-fail-quote-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	[ "$T_STATUS" = 0 ] && pass "an error with a quote in first line exits 0" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	EQ=$(ev_of tool.use | sed -n '1p')
	QREASON=$(str "$EQ" reason)
	[ -n "$QREASON" ] && [ "$QREASON" = "Can't do it" ] &&
		pass "the reason with a quote is: '$QREASON'" ||
		fail "the reason with quote is '$QREASON', expected \"Can't do it\""
	# Verify no newline ended up in the reason
	case $EQ in *"$QREASON"*) pass "the event line contains the reason" ;;
	*) fail "the reason was not found in the event: $EQ" ;; esac

	# An error with nothing after the first line (single-line error)
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cmd"},"tool_use_id":"%s","error":"Something went wrong"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-fail-single-388.json"
	PAYLOAD="$SCRATCH/tool-fail-single-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	ES=$(ev_of tool.use | sed -n '1p')
	SR=$(str "$ES" reason)
	[ "$SR" = "Something went wrong" ] && pass "a single-line error's first line is: '$SR'" ||
		fail "a single-line error's reason is '$SR', expected 'Something went wrong'"

	# An error with double quotes (shell metacharacter)
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cmd"},"tool_use_id":"%s","error":"%s"}' \
		"$TSESSION" "$TUSE" 'Error opening \"config.json\"' >"$SCRATCH/tool-fail-dquote-388.json"
	PAYLOAD="$SCRATCH/tool-fail-dquote-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	[ "$T_STATUS" = 0 ] && pass "an error with double quotes exits 0" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	EDQ=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$EDQ" outcome)" = fail ] && pass "the event records the double-quote error" ||
		fail "the outcome is not fail: $EDQ"
	[ "$(reason_of "$EDQ")" = 'Error opening "config.json"' ] && pass "the reason holds the double-quote error as written" ||
		fail "the reason of the double-quote error decodes to '$(reason_of "$EDQ")'"

	# An error with dollar sign (shell variable expansion metacharacter)
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cmd"},"tool_use_id":"%s","error":"Invalid value: $VAR"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-fail-dollar-388.json"
	PAYLOAD="$SCRATCH/tool-fail-dollar-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	[ "$T_STATUS" = 0 ] && pass "an error with dollar sign exits 0" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	EDL=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$EDL" outcome)" = fail ] && pass "the event records the dollar-sign error" ||
		fail "the outcome is not fail: $EDL"
	[ "$(reason_of "$EDL")" = 'Invalid value: $VAR' ] && pass "the reason holds the dollar-sign error as written" ||
		fail "the reason of the dollar-sign error decodes to '$(reason_of "$EDL")'"

	# An error with backtick (shell command substitution metacharacter)
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cmd"},"tool_use_id":"%s","error":"Failed: `whoami`"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-fail-backtick-388.json"
	PAYLOAD="$SCRATCH/tool-fail-backtick-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	[ "$T_STATUS" = 0 ] && pass "an error with backtick exits 0" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	EBK=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$EBK" outcome)" = fail ] && pass "the event records the backtick error" ||
		fail "the outcome is not fail: $EBK"
	[ "$(reason_of "$EBK")" = 'Failed: `whoami`' ] && pass "the reason holds the backtick error as written" ||
		fail "the reason of the backtick error decodes to '$(reason_of "$EBK")'"

	# An error with backslash (shell escape character)
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cmd"},"tool_use_id":"%s","error":"Path: C:\\\\Users\\\\file"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-fail-backslash-388.json"
	PAYLOAD="$SCRATCH/tool-fail-backslash-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	[ "$T_STATUS" = 0 ] && pass "an error with backslash exits 0" ||
		fail "the hook exited $T_STATUS: $T_ERR"
	EBS=$(ev_of tool.use | sed -n '1p')
	[ "$(str "$EBS" outcome)" = fail ] && pass "the event records the backslash error" ||
		fail "the outcome is not fail: $EBS"
	[ "$(reason_of "$EBS")" = 'Path: C:\Users\file' ] && pass "the reason holds the backslash error as written" ||
		fail "the reason of the backslash error decodes to '$(reason_of "$EBS")'"

	# Every character trace_json_str's [[:cntrl:]] refuses under a UTF-8 locale
	# — C0, DEL, C1 (U+0085 among them), U+2028 and U+2029 — becomes a space: a
	# reason carrying one would be refused by trace.sh and lose the event.
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cmd"},"tool_use_id":"%s","error":"a\\u0001b\\u007fc\\u0085d\\u009fe\\u2028f\\u2029g"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-fail-cntrl-388.json"
	PAYLOAD="$SCRATCH/tool-fail-cntrl-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	ECT=$(ev_of tool.use | sed -n '1p')
	[ "$(reason_of "$ECT")" = 'a b c d e f g' ] &&
		pass "every control character the trace refuses, U+0085 U+2028 U+2029 included, becomes a space" ||
		fail "the scrubbed reason decodes to '$(reason_of "$ECT")': $ECT"

	# The cap is 300 CHARACTERS, counted by code point: a character outside the
	# BMP at the boundary is kept whole, never split into half a surrogate pair.
	LONG=$(printf '%0299d' 0 | tr 0 x)
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cmd"},"tool_use_id":"%s","error":"%s\\ud83d\\ude00yyyy"}' \
		"$TSESSION" "$TUSE" "$LONG" >"$SCRATCH/tool-fail-cap-388.json"
	PAYLOAD="$SCRATCH/tool-fail-cap-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	ECP=$(ev_of tool.use | sed -n '1p')
	[ "$(reason_of "$ECP")" = "$LONG$(printf '\360\237\230\200')" ] &&
		pass "the reason is capped at 300 characters, the last one kept whole" ||
		fail "the capped reason decodes to '$(reason_of "$ECP")'"

	# An error that OPENS with an empty line: the reason is the first line that
	# says something, not the empty one and not nothing.
	new_trace
	printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"cmd"},"tool_use_id":"%s","error":"\\n\\r\\nPermission denied\\nmore"}' \
		"$TSESSION" "$TUSE" >"$SCRATCH/tool-fail-blankfirst-388.json"
	PAYLOAD="$SCRATCH/tool-fail-blankfirst-388.json"
	tool_post TRACE_DIR="$TDIR" TRACE_TOOLS=1
	PAYLOAD="$FIX/tool-post-failure.payload.json"
	EBF=$(ev_of tool.use | sed -n '1p')
	[ "$(reason_of "$EBF")" = 'Permission denied' ] &&
		pass "an error opening with an empty line records its first non-empty line" ||
		fail "the reason after an empty first line decodes to '$(reason_of "$EBF")'"
else
	echo "  skip  node is not on PATH — the tool failure reason legs need the payload reader"
fi

# ---------------------------------------------------------------------------
banner "35. PreToolUse: a spawned sub-agent cannot signal processes by name"
# ---------------------------------------------------------------------------
# Ticket #414 (retro 20261001T150216Z, the reviewer that killed suites). During
# PR #393's review a sub-agent ran `pkill -f` on two suite names and may have
# killed sibling sessions' runs. tool-pre-guard.sh refuses a Bash command that
# signals by NAME — pkill, killall, kill fed by pgrep, kill given a name — when
# the payload carries `agent_type`, which the agent harness sets on a spawned
# sub-agent's calls only. It exits 2, the agent harness's block status, with
# the rule named on stderr, and records one `note` (outcome=denied) on the
# session. The operator's own session (no agent_type) and a signal to a job or
# a pid pass through, exit 0 and silent.
GUARD="$HOOKS/tool-pre-guard.sh"
# guard_payload <agent_type or empty> <command> — a compact PreToolUse payload
# for a Bash call, the command JSON-escaped (backslash, then double quote).
guard_payload() {
	_gp_cmd=$(printf '%s' "$2" | sed 's/\\/\\\\/g; s/"/\\"/g')
	_gp_at=
	[ -n "$1" ] && _gp_at=",\"agent_id\":\"a1b2c3d4e5f60718\",\"agent_type\":\"$1\""
	printf '{"session_id":"%s","cwd":"/tmp/x","permission_mode":"default","hook_event_name":"PreToolUse"%s,"tool_name":"Bash","tool_input":{"command":"%s","description":"d"},"tool_use_id":"%s"}' \
		"$TSESSION" "$_gp_at" "$_gp_cmd" "$TUSE"
}
# guard <agent_type or empty> <command> [env…] — run the hook on that payload.
guard() {
	_g_at=$1
	_g_cmd=$2
	shift 2
	guard_payload "$_g_at" "$_g_cmd" >"$SCRATCH/guard-414.json"
	t_exec env TRACE_DIR="$TDIR" "$@" sh "$GUARD" <"$SCRATCH/guard-414.json"
}
if [ -f "$GUARD" ]; then
	expect_exit 0 "adapters/claude-code/hooks/tool-pre-guard.sh parses under sh -n" -- sh -n "$GUARD"
else
	fail "adapters/claude-code/hooks/tool-pre-guard.sh does not exist"
fi

new_trace
guard general-purpose 'pkill -f tests/x'
[ "$T_STATUS" = 2 ] && pass "a spawned sub-agent's 'pkill -f tests/x' is blocked with exit 2" ||
	fail "a spawned sub-agent's pkill exited $T_STATUS, not 2: $T_ERR"
# Anchored at the start: this very worktree's path holds the rule's name, and
# a "No such file" error quoting it must not read as the rule named.
case $T_ERR in kill-guard:*) pass "and stderr names the rule, kill-guard" ;;
*) fail "stderr does not name the rule: $T_ERR" ;; esac
[ -z "$T_OUT" ] && pass "and says nothing on stdout" || fail "the guard printed on stdout: $T_OUT"
[ "$(events | grep -c '')" = 1 ] && [ "$(ev_of note | grep -c '')" = 1 ] &&
	pass "the refusal is recorded as exactly one note" ||
	fail "the refusal wrote $(events | grep -c '') line(s): $(events)"
GN=$(ev_of note | sed -n '1p')
[ "$(str "$GN" outcome)" = denied ] && [ "$(str "$GN" subject)" = "session:$TSESSION" ] &&
	[ "$(str "$GN" rule)" = kill-guard ] && [ "$(str "$GN" tool_use_id)" = "$TUSE" ] &&
	pass "the note is outcome=denied on the session, naming the rule and the call" ||
	fail "the note is not denied/session/rule/call: $GN"

# The operator's own session carries no agent_type and is never refused.
new_trace
guard '' 'pkill -f tests/x'
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$(events)" ] &&
	pass "the operator's own 'pkill -f tests/x' passes through, exit 0, nothing recorded" ||
	fail "the operator's own pkill exited $T_STATUS or wrote: $T_OUT $(events)"

# Signalling a job or a pid the sub-agent holds passes through.
for c in 'kill %1' 'kill 12345' 'kill -9 12345' 'kill -s TERM 12345' 'sleep 30 & kill $!' \
	'grep -n pkill adapters/claude-code/hooks/tool-pre-guard.sh' "rg 'pkill|killall' ." \
	'git log --grep=killall' 'kill $pid 2>/dev/null' 'kill 123 >/dev/null 2>&1' 'kill 123 > /dev/null' \
	'kill $! # stop it' 'xargs kill < pids'; do
	new_trace
	guard general-purpose "$c"
	[ "$T_STATUS" = 0 ] && [ -z "$(events)" ] &&
		pass "a spawned sub-agent's '$c' passes through" ||
		fail "a spawned sub-agent's '$c' exited $T_STATUS: $T_ERR"
done

# Signalling by name, in each shape, is blocked.
for c in 'killall node' '/usr/bin/pkill -f vitest' 'cd tests && pkill -f x' 'sudo pkill x' \
	'kill -9 $(pgrep -f tests/x)' 'pgrep -f tests/x | xargs kill' 'kill -TERM vitest' \
	'timeout 5 killall sh' 'true; pkill x' 'sudo -u nobody pkill x' \
	'echo "a'"'"'b"; pkill -f x; echo "'"'"'"'; do
	new_trace
	guard general-purpose "$c"
	[ "$T_STATUS" = 2 ] && pass "a spawned sub-agent's '$c' is blocked" ||
		fail "a spawned sub-agent's '$c' exited $T_STATUS, not 2: $T_ERR"
done

# A tool that is not Bash is not the guard's business, whatever its input says.
new_trace
guard_payload general-purpose 'pkill x' | sed 's/"tool_name":"Bash"/"tool_name":"Grep"/' >"$SCRATCH/guard-grep-414.json"
t_exec env TRACE_DIR="$TDIR" sh "$GUARD" <"$SCRATCH/guard-grep-414.json"
[ "$T_STATUS" = 0 ] && pass "a Grep call whose input names pkill passes through" ||
	fail "a non-Bash call exited $T_STATUS"

# Tracing off still blocks: the refusal is the guard, the note is a record.
new_trace
guard_payload general-purpose 'pkill -f tests/x' >"$SCRATCH/guard-414.json"
t_exec env TRACE_DIR= TRACE_CONFIG="$KIT/scripts/trace.config.sh" sh "$GUARD" <"$SCRATCH/guard-414.json"
[ "$T_STATUS" = 2 ] && [ -z "$(events)" ] && pass "with tracing off the pkill is still blocked, and nothing is written" ||
	fail "with tracing off the guard exited $T_STATUS"

# WITHOUT NODE it fails CLOSED for a sub-agent: a payload naming a kill-by-name
# word is blocked rather than waved through unread.
new_trace
guard general-purpose 'pkill -f tests/x' PATH="$(no_node_path)"
[ "$T_STATUS" = 2 ] && pass "with node off PATH a sub-agent's pkill is still blocked" ||
	fail "with node off PATH the guard exited $T_STATUS: $T_ERR"
new_trace
guard general-purpose 'kill %1' PATH="$(no_node_path)"
[ "$T_STATUS" = 0 ] && pass "and its 'kill %1' still passes" ||
	fail "with node off PATH 'kill %1' exited $T_STATUS: $T_ERR"

# THE WIRING: the kit's settings file runs the guard on PreToolUse for Bash.
if [ "$HAVE_NODE" = 1 ]; then
	PRE=$(node -e 'const s = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
		for (const g of (s.hooks.PreToolUse || [])) for (const h of g.hooks || []) console.log(g.matcher + " " + h.command);' "$SETTINGS")
	case $PRE in Bash\ *tool-pre-guard.sh*) pass "the settings file wires tool-pre-guard.sh on PreToolUse, matcher Bash" ;;
	*) fail "the settings file does not wire the guard on PreToolUse for Bash: $PRE" ;; esac
else
	echo "  skip  node is not on PATH — the PreToolUse wiring check needs a JSON parser"
fi

# ---------------------------------------------------------------------------
banner "36. The behind note reaches the operator: one JSON object on stdout (#427)"
# ---------------------------------------------------------------------------
# Ticket #427, from the live check of #384. On the agent harness as it is, a
# SessionStart hook's stderr on exit 0 reaches nobody: the note of section 32
# landed only in the transcript's own records. Two channels do reach a reader,
# and the adapter README records the probe that chose them: a top-level
# `systemMessage`, which the agent harness documents as shown to the user and
# an interactive session prints under its banner, and
# `hookSpecificOutput.additionalContext`, which the model reads and relays —
# the one that reaches a non-interactive run's output. So past the threshold
# the hook prints exactly one JSON object carrying both, still exits 0, and
# still says the line on stderr. Under the threshold stdout stays empty.

# behind_json_ok <stdout> <needle> — node parses the object: systemMessage and
# additionalContext both hold <needle>, the event name is SessionStart. Status 0
# for yes. Without node the caller skips the leg.
behind_json_ok() {
	printf '%s' "$1" | node -e '
		let s = ""; process.stdin.on("data", (d) => (s += d)).on("end", () => {
			const o = JSON.parse(s), n = process.argv[1], h = o.hookSpecificOutput || {};
			const ok = typeof o.systemMessage === "string" && o.systemMessage.includes(n) &&
				h.hookEventName === "SessionStart" &&
				typeof h.additionalContext === "string" && h.additionalContext.includes(n);
			process.exit(ok ? 0 : 1);
		});' "$2" 2>/dev/null
}

J2="$SCRATCH/behind-json-427"
behind_kit "$J2"
behind_remote "$J2" 2
start_in "$J2" TRACE_BEHIND_WARN=1
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 1 ] &&
	case $T_OUT in '{'*'}') true ;; *) false ;; esac &&
	pass "past the threshold: exit 0, and stdout is exactly one line holding one JSON object" ||
	fail "past the threshold: exit $T_STATUS, stdout '$T_OUT'"
case $T_OUT in *'"systemMessage":"'*'is 2 commits behind origin/main'*'"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"'*'is 2 commits behind origin/main'*)
	pass "the object carries the note as systemMessage and as SessionStart additionalContext" ;;
*) fail "the object does not carry the note in both fields: $T_OUT" ;; esac
[ "$(behind_notes)" = 1 ] && [ "$(str "$START" behind)" = 2 ] &&
	pass "and the stderr line and data.behind=2 are both still there" ||
	fail "stderr said it $(behind_notes) times, event $START"
if [ "$HAVE_NODE" = 1 ]; then
	behind_json_ok "$T_OUT" 'is 2 commits behind origin/main' &&
		pass "the object parses as JSON, both fields holding the note" ||
		fail "the object does not parse or lacks the note: $T_OUT"
else
	echo "  skip  node is not on PATH — the JSON parse leg needs it"
fi

start_in "$J2" TRACE_BEHIND_WARN=2
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	pass "AT the threshold stdout stays empty — no object when there is nothing to say" ||
	fail "at the threshold stdout held: '$T_OUT'"
start_in "$J2"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	pass "with no threshold stdout stays empty" ||
	fail "with no threshold stdout held: '$T_OUT'"
start_in "$J2" TRACE_BEHIND_WARN=ten
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	pass "a malformed threshold is refused on stderr only — stdout stays empty" ||
	fail "a malformed threshold put on stdout: '$T_OUT'"

# A ROOT PATH THAT NEEDS ESCAPING: a quote and a backslash in the directory
# name still make one valid object — the path is data, not JSON.
JQ="$SCRATCH/behind \"q\\427"
behind_kit "$JQ"
behind_remote "$JQ" 3
start_in "$JQ" TRACE_BEHIND_WARN=1
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 1 ] &&
	pass "a root path holding a quote and a backslash: exit 0, one line on stdout" ||
	fail "an escaping root path: exit $T_STATUS, stdout '$T_OUT'"
if [ "$HAVE_NODE" = 1 ]; then
	behind_json_ok "$T_OUT" "$JQ is 3 commits behind origin/main" &&
		pass "and it parses, the path read back exactly as written" ||
		fail "the escaping root path broke the object: $T_OUT"
fi

# THE RECORD. The adapter README says which channel and why.
d=$(tr '\n' ' ' <"$KIT/adapters/claude-code/README.md" | tr -s ' ')
case $d in *'#427'*'systemMessage'*'additionalContext'*'rule 1'*) pass "the adapter README records the channel: systemMessage, additionalContext, and the ticket" ;;
*) fail "the adapter README does not record the behind note's channel" ;; esac
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
banner "37. The phantom-stop count survives on session.end (#410)"
# ---------------------------------------------------------------------------
# Ticket #410 (a known gap of 2026-10-01, origin #344). A phantom stop still
# writes no event (section 31), but it now adds one line to a per-session
# counter in the adapter's own claude-code/ directory under the trace, and the
# session-end hook
# records the count as data.phantoms on session.end — 0 when there were none —
# and takes the counter with it, so a resumed session's next end counts only
# what came after. None of these legs needs node: a phantom never reaches the
# extractor, and session.end is written whether the usage read worked or not.

# phantom_of <session id> — a SubagentStop payload for that session, naming a
# subagent transcript that does not exist.
phantom_of() {
	set_key session_id "$1" <"$FIX/subagent-stop.payload.json" |
		set_key transcript_path "$SCRATCH/main.jsonl" |
		set_key agent_transcript_path "$SCRATCH/never-there-410.jsonl" >"$SCRATCH/phantom-410.json"
	env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/phantom-410.json" >/dev/null 2>&1
}

# end_of <session id> — the SessionEnd hook for that session.
end_of() {
	set_key session_id "$1" <"$FIX/session-end.payload.json" |
		set_key transcript_path "$SCRATCH/main.jsonl" >"$SCRATCH/end-410.json"
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-410.json" >/dev/null 2>&1
}

# end_line <session id> — that session's session.end lines.
end_line() { ev_of session.end | grep -F "\"subject\":\"session:$1\"" || :; }

S410A=sess-410-a
S410B=sess-410-b
new_trace
phantom_of "$S410A"
phantom_of "$S410A"
phantom_of "$S410B"
phantom_of "$S410A"
[ -z "$(ev_of agent.stop)" ] && pass "four phantom stops still write no agent.stop event" ||
	fail "a phantom stop was recorded: $(ev_of agent.stop)"
[ "$(find "$TDIR/claude-code" -name '*.phantoms' 2>/dev/null | wc -l | tr -d ' ')" = 2 ] &&
	pass "the stops are counted in the adapter's own claude-code/ directory, one counter per session" ||
	fail "expected two counters under claude-code/, found: $(find "$TDIR" -type f ! -path '*/events/*' 2>/dev/null)"
[ -z "$(find "$TDIR/current" -name '*.phantoms*' 2>/dev/null)" ] &&
	pass "and none in current/, whose layout the shared trace script owns" ||
	fail "a counter landed in current/: $(find "$TDIR/current" -name '*.phantoms*')"
end_of "$S410A"
EA=$(end_line "$S410A")
[ "$(data_of "$EA" phantoms)" = 3 ] &&
	pass "three phantoms then a session end: session.end carries phantoms=3" ||
	fail "session.end for $S410A carries phantoms='$(data_of "$EA" phantoms)': $EA"
end_of "$S410B"
EB=$(end_line "$S410B")
[ "$(data_of "$EB" phantoms)" = 1 ] &&
	pass "the counter is per session: the other session reads its own one" ||
	fail "session.end for $S410B carries phantoms='$(data_of "$EB" phantoms)': $EB"

# NONE, and a resumed session's second end: 0, written rather than left out.
end_of "$S410A"
EA2=$(end_line "$S410A" | sed -n '2p')
[ "$(data_of "$EA2" phantoms)" = 0 ] &&
	pass "a second end of the same session counts only what came after it: phantoms=0" ||
	fail "the second session.end for $S410A carries phantoms='$(data_of "$EA2" phantoms)': $EA2"
end_of sess-410-none
[ "$(data_of "$(end_line sess-410-none)" phantoms)" = 0 ] &&
	pass "a session with no phantom stops records phantoms=0" ||
	fail "a session with none recorded: $(end_line sess-410-none)"
[ -z "$(find "$TDIR" -name '*.phantoms*' 2>/dev/null)" ] &&
	pass "and every ended session's counter is gone from the trace directory" ||
	fail "a counter outlived its session's end: $(find "$TDIR" -name '*.phantoms*')"

# A REFUSED ID — hostile, traversing, or absent — is never a path: no counter
# lands anywhere, and that session's end carries no phantoms key at all.
new_trace
for bad in 'abc; touch PWNED-410' '../../escape-410'; do
	phantom_of "$bad"
	end_of "$bad"
done
set_key agent_transcript_path "$SCRATCH/never-there-410.jsonl" <"$FIX/subagent-stop.payload.json" |
	grep -v '"session_id"' >"$SCRATCH/phantom-noid-410.json"
env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/phantom-noid-410.json" >/dev/null 2>&1
grep -v '"session_id"' <"$FIX/session-end.payload.json" >"$SCRATCH/end-noid-410.json"
env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-noid-410.json" >/dev/null 2>&1
LEFT=$(
	find "$TDIR" -name '*.phantoms*' 2>/dev/null
	find "$SCRATCH" "$(dirname "$SCRATCH")" -maxdepth 1 \( -name 'escape-410*' -o -name 'PWNED-410*' \) 2>/dev/null
)
[ -z "$LEFT" ] &&
	pass "a hostile, traversing or missing session id leaves no counter anywhere" ||
	fail "a refused id left files: $LEFT"
case $(ev_of session.end) in *'"phantoms"'*) fail "a session end with a refused or missing id carried a phantoms key: $(ev_of session.end)" ;;
*) [ -n "$(ev_of session.end)" ] && pass "and its session.end carries no phantoms key" ||
	fail "no session.end was written for the refused ids" ;; esac

# TRACING OFF — no TRACE_DIR and the shipped, empty policy file: the counter
# has nowhere to go, and the hook still exits 0 and says nothing.
t_exec env -u TRACE_DIR TRACE_CONFIG="$KIT/scripts/trace.config.sh" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/phantom-410.json"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] &&
	pass "with tracing off a phantom stop exits 0 and says nothing" ||
	fail "with tracing off: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"

# THE RECORD. The adapter README says what a session with none writes.
d=$(tr '\n' ' ' <"$KIT/adapters/claude-code/README.md" | tr -s ' ' | tr '[:upper:]' '[:lower:]')
case $d in *"a session with no phantom stops records \`phantoms=0\`"*) pass "the adapter README records that a session with none writes 0" ;;
*) fail "the adapter README does not say what a session with no phantom stops records" ;; esac

# ---------------------------------------------------------------------------
banner "38. A compaction's summary call is counted: the rollup gap becomes an event (#407)"
# ---------------------------------------------------------------------------
# The call that writes a compaction summary leaves NO assistant line, so its
# tokens reach the agent harness's own rollup and no message-by-message sum
# (tests/fixtures/claude-code/README.md, "The fifth capture"). The session-end
# hook now reads the rollup beside the sums and records the difference, per
# model, as one more `session.usage` event with data.via=rollup and
# data.reason=compaction — so the plain sum of the events IS the rollup. The
# compacted fixture is the #307 session in full: three runs, a /compact, two
# more answers; its first 34 lines are the resumed fixture's session.
CFIX="$FIX/compacted-transcript.redacted.jsonl"
KFIX="$FIX/forked-transcript.redacted.jsonl"
CLAST=msg_011CfZUqmQSnMv2oo8z5oPGf
CGAP="$RMODEL 1473 453 38 24035 rollup compaction"

# crollup <line> — the four rollup numbers of that cost-state line, in event order.
crollup() {
	_cr=$(sed -n "$1p" "$CFIX" | sed -n 's/.*"'"$RMODEL"'":{\([^}]*\)}.*/\1/p')
	for _k in inputTokens outputTokens cacheCreationInputTokens cacheReadInputTokens; do
		printf '%s\n' "$_cr" | sed -n 's/.*"'"$_k"'":\([0-9]*\).*/\1/p'
	done | paste -sd' ' -
}
R85=$(crollup 85)
[ "$R85" = "1521 744 17305 128201" ] && [ "$(crollup 58)" = "1503 556 10354 85813" ] &&
	pass "the compacted fixture's rollups are the ones its README records" ||
	fail "the compacted fixture's rollups moved: line 58 '$(crollup 58)', line 85 '$R85'"
grep -q '"subtype":"compact_boundary"' "$CFIX" && pass "and it holds the compact boundary" ||
	fail "the compacted fixture holds no compact boundary"

if [ "$HAVE_NODE" = 1 ]; then
	# THE EXTRACTOR, asked to judge the rollup. Without the flag nothing moves:
	# the subagent-stop hook reads a subagent's file, which carries no rollup.
	t_exec node "$EXTRACTOR" "$CFIX"
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$RMODEL 48 291 17267 104166 5 $CLAST" ] &&
		pass "without --rollup the compacted file is its five messages, as before" ||
		fail "the plain read printed '$T_OUT' (status $T_STATUS)"
	t_exec node "$EXTRACTOR" --rollup "$CFIX" </dev/null
	[ "$T_STATUS" = 0 ] && pass "the extractor takes --rollup" ||
		fail "--rollup exited $T_STATUS: $T_ERR"
	[ "$(printf '%s\n' "$T_OUT" | sed -n '1p')" = "$RMODEL 48 291 17267 104166 5 $CLAST" ] &&
		pass "the message row is unchanged under --rollup" ||
		fail "the message row under --rollup: $(printf '%s\n' "$T_OUT" | sed -n '1p')"
	[ "$(printf '%s\n' "$T_OUT" | sed -n '2p')" = "$CGAP" ] &&
		pass "and one more row is the gap: line 85's rollup less the messages ($CGAP)" ||
		fail "the gap row is '$(printf '%s\n' "$T_OUT" | sed -n '2p')', expected '$CGAP'"
	[ "$(printf '%s\n' "$T_OUT" | grep -c '')" = 2 ] && pass "and nothing else" ||
		fail "--rollup printed: $T_OUT"
	t_exec node "$EXTRACTOR" --rollup --after "$RMSG2" "$CFIX" </dev/null
	[ "$(printf '%s\n' "$T_OUT" | sed -n '$p')" = "$CGAP" ] &&
		pass "the gap is the whole file's, whatever the anchor: an anchor counts messages, not the gap" ||
		fail "--rollup --after $RMSG2 printed '$T_OUT'"

	# EQUAL IS NO EVENT. The resumed session's rollup is its messages exactly.
	t_exec node "$EXTRACTOR" --rollup "$RFIX" </dev/null
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$RMODEL 20 72 10239 37743 2 $RMSG2" ] &&
		pass "a rollup equal to the sum adds no row" ||
		fail "the resumed fixture under --rollup: status $T_STATUS, '$T_OUT'"
	# NO BOUNDARY, NO GAP. The first capture's rollup also counts its subagent,
	# whose events the subagent-stop hook writes: a gap here would count it twice.
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/main.jsonl" </dev/null
	[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c ' rollup ')" = 0 ] &&
		pass "a transcript with no compact boundary is never judged against its rollup" ||
		fail "the uncompacted transcript under --rollup: status $T_STATUS, '$T_OUT'"
	# A FORK carries the parent's rollup and the parent's messages with their
	# usage zeroed, so its gap would be the parent's whole spend a second time.
	t_exec node "$EXTRACTOR" --rollup "$KFIX" </dev/null
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$RMODEL 10 39 6725 17813 2 msg_011CfZUgBT2SxFuAbdAdifgs" ] &&
		pass "a forked transcript (copied messages, usage zeroed) records no gap" ||
		fail "the forked fixture under --rollup: status $T_STATUS, '$T_OUT'"
	# A STALE ROLLUP: messages after the last cost-state line mean the rollup
	# does not describe this end, so nothing is judged against it.
	head -83 "$CFIX" >"$SCRATCH/compacted-stale-407.jsonl"
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/compacted-stale-407.jsonl" </dev/null
	[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c ' rollup ')" = 0 ] &&
		pass "a rollup older than the last message is never judged" ||
		fail "the stale rollup: status $T_STATUS, '$T_OUT'"

	# A GAP ALREADY RECORDED is read back from the trace on stdin, so a later
	# end of the same session never records it twice.
	printf '%s\n' '{"kind":"session.usage","model":"'"$RMODEL"'","tok_in":1473,"tok_out":453,"tok_cache_w":38,"tok_cache_r":24035,"data":{"via":"rollup","reason":"compaction"}}' \
		>"$SCRATCH/recorded-407.jsonl"
	t_exec node "$EXTRACTOR" --rollup "$CFIX" <"$SCRATCH/recorded-407.jsonl"
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$RMODEL 48 291 17267 104166 5 $CLAST" ] &&
		pass "a gap the trace already holds is not a gap again" ||
		fail "with the gap recorded: status $T_STATUS, '$T_OUT'"

	# THE SUBAGENTS' FILES are what the rollup counts beside the session's
	# lines, so they are taken off before the gap is judged.
	mkdir -p "$SCRATCH/compacted-sub-407/subagents"
	cp "$FIX/thinking-subagent-transcript.redacted.jsonl" "$SCRATCH/compacted-sub-407/subagents/agent-a1.jsonl"
	sed '$s/"inputTokens":1521,"outputTokens":744,"thinkingTokens":599,"cacheReadInputTokens":128201,"cacheCreationInputTokens":17305/"inputTokens":1539,"outputTokens":902,"thinkingTokens":599,"cacheReadInputTokens":142093,"cacheCreationInputTokens":32905/' \
		"$CFIX" >"$SCRATCH/compacted-sub-407.jsonl"
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/compacted-sub-407.jsonl" </dev/null
	[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sed -n '$p')" = "$CGAP" ] &&
		pass "a subagent's tokens in the rollup are its own events', never the gap's" ||
		fail "with a subagent: status $T_STATUS, '$T_OUT' ($T_ERR)"

	# SMALLER THAN THE SUM is drift — but the message rows are facts the
	# rollup cannot unmake, so they are still printed, and the exit is 3.
	sed '$s/"inputTokens":1521,/"inputTokens":21,/' "$CFIX" >"$SCRATCH/compacted-short-407.jsonl"
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/compacted-short-407.jsonl" </dev/null
	[ "$T_STATUS" = 3 ] && pass "a rollup smaller than the sum exits 3" ||
		fail "a short rollup exited $T_STATUS: $T_OUT"
	[ "$T_OUT" = "$RMODEL 48 291 17267 104166 5 $CLAST" ] &&
		pass "and still prints the message rows, with no gap row" ||
		fail "a short rollup printed '$T_OUT'"
	case $T_ERR in *"x transcript-usage:"*tok_in*) pass "and names the field that came up short" ;;
	*) fail "a short rollup's stderr: $T_ERR" ;; esac

	# THROUGH THE HOOK, end by end as the session ran: three runs, the
	# /compact run, then the last — the files as each end found them.
	new_trace
	set_key transcript_path "$SCRATCH/compacted-407.jsonl" <"$FIX/session-end.payload.json" |
		set_key session_id "$RSESSION" >"$SCRATCH/end-compacted-407.json"
	for n in 25 34 42 58 85; do
		head -"$n" "$CFIX" >"$SCRATCH/compacted-407.jsonl"
		t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-compacted-407.json"
		[ "$T_STATUS" = 0 ] || fail "the end at line $n exited $T_STATUS: $T_ERR"
	done
	[ "$(model_row "$RMODEL")" = "$R85" ] &&
		pass "five ends later, summary --by model totals the session at line 85's rollup ($R85)" ||
		fail "summary --by model totals '$(model_row "$RMODEL")', the rollup says '$R85'"
	GAPS=$(ev_of session.usage | grep -F '"via":"rollup"')
	[ "$(printf '%s\n' "$GAPS" | grep -c .)" = 1 ] && pass "with exactly one rollup-gap event" ||
		fail "rollup-gap events: $GAPS"
	[ "$(num "$GAPS" tok_in) $(num "$GAPS" tok_out) $(num "$GAPS" tok_cache_w) $(num "$GAPS" tok_cache_r)" = "1473 453 38 24035" ] &&
		[ "$(str "$GAPS" model)" = "$RMODEL" ] && [ "$(data_of "$GAPS" reason)" = compaction ] &&
		pass "on the model, with the compaction's counts and data.reason=compaction" ||
		fail "the rollup-gap event: $GAPS"
	[ -z "$(data_of "$GAPS" last_msg)" ] && [ -z "$(data_of "$GAPS" msgs)" ] &&
		pass "and no last_msg or msgs: it counts no message, so it never anchors a read" ||
		fail "the gap event carries an anchor: $GAPS"
	ULAST=$(ev_of session.usage | grep -F '"last_msg"' | sed -n '$p')
	[ "$(data_of "$ULAST" last_msg)" = "$CLAST" ] && [ "$(data_of "$ULAST" msgs)" = 2 ] &&
		pass "the last end's anchor is still the last message it counted: $CLAST, two messages" ||
		fail "the anchor after the last end: $ULAST"
	[ -z "$(ev_of session.usage | grep -F '"outcome":"fail"')" ] && pass "and no end recorded a failure" ||
		fail "an end failed: $(ev_of session.usage | grep -F '"outcome":"fail"')"
	# One more end with nothing new adds nothing.
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-compacted-407.json"
	[ "$(model_row "$RMODEL")" = "$R85" ] && pass "a sixth end with nothing new leaves the total at the rollup" ||
		fail "a sixth end moved the total to '$(model_row "$RMODEL")'"

	# One end over the whole file: the same total, from one read.
	new_trace
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-compacted-407.json"
	[ "$(model_row "$RMODEL")" = "$R85" ] && pass "a single end over the whole file totals the rollup too" ||
		fail "a single end totals '$(model_row "$RMODEL")'"

	# Through the hook, a short rollup: the messages are recorded and the
	# refusal is its own failure event, and the hook still exits 0.
	new_trace
	cp "$SCRATCH/compacted-short-407.jsonl" "$SCRATCH/compacted-407.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-compacted-407.json"
	[ "$T_STATUS" = 0 ] && pass "a short rollup through the hook exits 0" || fail "the hook exited $T_STATUS"
	[ "$(model_row "$RMODEL")" = "48 291 17267 104166" ] && pass "and the messages are still recorded" ||
		fail "with a short rollup the total is '$(model_row "$RMODEL")'"
	SHORT=$(ev_of session.usage | grep -F '"outcome":"fail"')
	[ "$(printf '%s\n' "$SHORT" | grep -c .)" = 1 ] && [ "$(data_of "$SHORT" via)" = rollup ] &&
		pass "beside one failure event, data.via=rollup, that says why no gap was recorded" ||
		fail "the short-rollup failure: $SHORT"

	# FROM THE REVIEW OF PR #438 — each a regression now.
	# H-1: a rollup key's context-window suffix names the same model.
	sed '$s/"'"$RMODEL"'":{"inputTokens"/"'"$RMODEL"'[1m]":{"inputTokens"/' "$CFIX" >"$SCRATCH/compacted-suffix-407.jsonl"
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/compacted-suffix-407.jsonl" </dev/null
	[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sed -n '$p')" = "$CGAP" ] &&
		pass "a rollup key with a context-window suffix ([1m]) is the message's model" ||
		fail "the suffixed rollup key: status $T_STATUS, '$T_OUT'"
	# H-1: drift in a subagent file refuses the rollup, names the file, keeps the rows.
	mkdir -p "$SCRATCH/compacted-subdrift-407/subagents"
	sed 's/"output_tokens":/"output_tokenz":/g' "$FIX/thinking-subagent-transcript.redacted.jsonl" \
		>"$SCRATCH/compacted-subdrift-407/subagents/agent-x.jsonl"
	cp "$CFIX" "$SCRATCH/compacted-subdrift-407.jsonl"
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/compacted-subdrift-407.jsonl" </dev/null
	[ "$T_STATUS" = 3 ] && [ "$T_OUT" = "$RMODEL 48 291 17267 104166 5 $CLAST" ] &&
		case $T_ERR in *"subagents/agent-x.jsonl: "*) true ;; *) false ;; esac &&
		pass "a subagent file's drift refuses the rollup (exit 3), names the file and keeps the rows" ||
		fail "subagent drift: status $T_STATUS, '$T_OUT', '$T_ERR'"
	# H-1: a modelUsage that is not an object, and a recorded line that is not JSON.
	sed '$s/"modelUsage":{/"modelUsage":[{/; $s/}},"hasUnknownModelCost"/}}],"hasUnknownModelCost"/' "$CFIX" >"$SCRATCH/compacted-arr-407.jsonl"
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/compacted-arr-407.jsonl" </dev/null
	[ "$T_STATUS" = 3 ] && pass "a modelUsage that is not an object is refused (exit 3)" ||
		fail "an array modelUsage: status $T_STATUS, '$T_OUT', '$T_ERR'"
	t_exec sh -c 'printf "not json\n" | node "$1" --rollup "$2"' rollup-case "$EXTRACTOR" "$CFIX"
	[ "$T_STATUS" = 3 ] && pass "a recorded event that is not JSON is refused (exit 3)" ||
		fail "a non-JSON recorded line: status $T_STATUS, '$T_OUT'"
	# H-2: a rollup key an event cannot record unambiguously is refused, never a shifted row.
	sed '$s/"modelUsage":{/"modelUsage":{"bad model":{"inputTokens":900,"outputTokens":10,"cacheReadInputTokens":0,"cacheCreationInputTokens":0},/' \
		"$CFIX" >"$SCRATCH/compacted-space-407.jsonl"
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/compacted-space-407.jsonl" </dev/null
	[ "$T_STATUS" = 3 ] && [ "$T_OUT" = "$RMODEL 48 291 17267 104166 5 $CLAST" ] &&
		pass "a rollup key with whitespace is refused (exit 3), never a row with shifted columns" ||
		fail "a rollup key with a space: status $T_STATUS, '$T_OUT'"
	# M-1: an unreadable subagents directory or stdin is a refusal, never "nothing there".
	cp "$CFIX" "$SCRATCH/compacted-notdir-407.jsonl"
	: >"$SCRATCH/compacted-notdir-407"
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/compacted-notdir-407.jsonl" </dev/null
	[ "$T_STATUS" = 3 ] && pass "a subagents path that cannot be listed is refused (exit 3)" ||
		fail "an unlistable subagents path: status $T_STATUS, '$T_OUT'"
	t_exec node "$EXTRACTOR" --rollup "$CFIX" <"$SCRATCH"
	[ "$T_STATUS" = 3 ] && pass "a stdin that cannot be read is refused (exit 3), not read as no gap recorded" ||
		fail "an unreadable stdin: status $T_STATUS, '$T_OUT'"
else
	echo "  skip  node is not on PATH — the rollup-gap legs need the extractor"
fi

# ---------------------------------------------------------------------------
banner "39. A multi-model session end killed partway loses nothing: one anchor per model (#408)"
# ---------------------------------------------------------------------------
# Ticket #408 (a known gap of 2026-10-01, origin #307 L-1). The session-end hook
# writes one session.usage event per model. Until this ticket every one of them
# carried the SAME resume anchor — the last message of the whole read — so an
# end killed after the first model's event left the trace saying "read up to
# here" for a model whose event was never written, and the next end started
# after messages nobody recorded. Now each model's event carries that model's
# own last message, and the next end resumes each model from the trace's last
# anchor FOR THAT MODEL; a model with no anchor is read from the start.
#
# The kill is simulated by cutting the trace after the end's first usage event:
# exactly what a SIGKILL between two emits leaves, and deterministic. The
# transcript is synthetic — two models, one message each per run, distinct
# counts — so a message counted twice or not at all moves a total visibly.
S408=c0ffee00-0408-4000-8000-000000000408
MA=claude-alpha-408
MB=claude-beta-408

# asst408 <id> <model> <in> <out> <cache w> <cache r> — one assistant line.
asst408() {
	printf '{"type":"assistant","requestId":"req_%s","message":{"id":"%s","model":"%s","usage":{"input_tokens":%s,"output_tokens":%s,"cache_creation_input_tokens":%s,"cache_read_input_tokens":%s}}}\n' \
		"$1" "$1" "$2" "$3" "$4" "$5" "$6"
}

# cut_after_first_usage — the trace as a kill after this end's first usage
# event leaves it: every line after that event, the session.end included, gone.
# <n> is how many usage events of this session the trace held before the end.
cut_after_first_usage() {
	for _f in "$TDIR"/events/*.jsonl; do
		awk -v n="$1" -v s="\"subject\":\"session:$S408\"" '
			index($0, "\"kind\":\"session.usage\"") && index($0, s) { u += 1 }
			{ print } u > n { exit }' "$_f" >"$_f.cut" && mv "$_f.cut" "$_f"
	done
}

usage408() { ev_of session.usage | grep -F "\"subject\":\"session:$S408\"" || :; }

{
	asst408 msg_a1 "$MA" 1 10 100 1000
	asst408 msg_b1 "$MB" 4 40 400 4000
} >"$SCRATCH/run1-408.jsonl"
{
	cat "$SCRATCH/run1-408.jsonl"
	asst408 msg_a2 "$MA" 2 20 200 2000
	asst408 msg_b2 "$MB" 8 80 800 8000
} >"$SCRATCH/run2-408.jsonl"
set_key transcript_path "$SCRATCH/t-408.jsonl" <"$FIX/session-end.payload.json" |
	set_key session_id "$S408" >"$SCRATCH/end-408.json"

if [ "$HAVE_NODE" = 1 ]; then
	# THE EXTRACTOR: each row's last id is its own model's last message.
	t_exec node "$EXTRACTOR" "$SCRATCH/run2-408.jsonl"
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$MA 3 30 300 3000 2 msg_a2
$MB 12 120 1200 12000 2 msg_b2" ] &&
		pass "the extractor's last-id column is per model: msg_a2 for alpha, msg_b2 for beta" ||
		fail "a two-model read printed '$T_OUT' (status $T_STATUS)"

	# --resume: the anchors come from the recorded events on stdin, per model.
	printf '%s\n' \
		'{"kind":"session.usage","model":"'"$MA"'","tok_in":1,"data":{"msgs":"1","last_msg":"msg_a1"}}' \
		>"$SCRATCH/rec-a-408.jsonl"
	t_exec sh -c 'node "$1" --resume "$2" <"$3"' resume-case "$EXTRACTOR" "$SCRATCH/run2-408.jsonl" "$SCRATCH/rec-a-408.jsonl"
	# The rows are compared as a set: their order is not a contract (L-4,
	# review of PR #447).
	[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sort)" = "$MA 2 20 200 2000 1 msg_a2
$MB 12 120 1200 12000 2 msg_b2" ] &&
		pass "--resume reads alpha after its anchor and beta, anchorless, from the start" ||
		fail "--resume with alpha's anchor only printed '$T_OUT' (status $T_STATUS: $T_ERR)"
	t_exec sh -c 'node "$1" --resume "$2" </dev/null' resume-case "$EXTRACTOR" "$SCRATCH/run2-408.jsonl"
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$MA 3 30 300 3000 2 msg_a2
$MB 12 120 1200 12000 2 msg_b2" ] &&
		pass "--resume with nothing recorded is the whole file" ||
		fail "--resume with an empty stdin printed '$T_OUT' (status $T_STATUS)"
	printf '%s\n' '{"kind":"session.usage","model":"'"$MB"'","data":{"msgs":"1","last_msg":"msg_gone"}}' \
		>"$SCRATCH/rec-gone-408.jsonl"
	t_exec sh -c 'node "$1" --resume "$2" <"$3"' resume-case "$EXTRACTOR" "$SCRATCH/run2-408.jsonl" "$SCRATCH/rec-gone-408.jsonl"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] && case $T_ERR in *msg_gone*) true ;; *) false ;; esac &&
		pass "a model's anchor the transcript does not hold is drift: exit 2, no row, the anchor named" ||
		fail "a lost per-model anchor: status $T_STATUS, '$T_OUT', '$T_ERR'"
	# Under --resume the recorded events ARE the anchors: a line that is not
	# JSON, or no stdin to read, is exit 2 — never "nothing recorded", which
	# would be the whole-file read and the double count.
	t_exec sh -c 'printf "not json\n" | node "$1" --resume "$2"' resume-case "$EXTRACTOR" "$SCRATCH/run2-408.jsonl"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] &&
		pass "a recorded line that is not JSON is exit 2 under --resume, no row" ||
		fail "a non-JSON recorded line under --resume: status $T_STATUS, '$T_OUT'"
	t_exec node "$EXTRACTOR" --resume "$SCRATCH/run2-408.jsonl" <"$SCRATCH"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] &&
		pass "a stdin that cannot be read is exit 2 under --resume, no row" ||
		fail "an unreadable stdin under --resume: status $T_STATUS, '$T_OUT'"
	# M-1, review of PR #447: hook_tokens --after WITHOUT --resume is still the
	# one anchor for every model, never silently a whole-file read.
	new_trace
	t_exec env TRACE_DIR="$TDIR" sh -c '. "$0"; hook_tokens "$1" agent.stop --after msg_a1 subject=agent:m1-408' \
		"$HOOKS/hook.lib.sh" "$SCRATCH/run2-408.jsonl"
	[ "$T_STATUS" = 0 ] && [ "$(sum_tok tok_in agent.stop)" = 14 ] &&
		pass "hook_tokens --after alone still anchors every model: b1, a2, b2 counted (14), a1 not" ||
		fail "hook_tokens --after alone counted tok_in $(sum_tok tok_in agent.stop): $(ev_of agent.stop)"
	t_exec node "$EXTRACTOR" --resume --after msg_a1 "$SCRATCH/run2-408.jsonl" </dev/null
	[ "$T_STATUS" = 2 ] && pass "--resume and --after together is a usage error: two answers to one question" ||
		fail "--resume with --after: status $T_STATUS, '$T_OUT'"

	# THE KILL. End 1 over run 1, cut after its first usage event; then a full
	# end over run 2. Every message counted exactly once, per model.
	new_trace
	cp "$SCRATCH/run1-408.jsonl" "$SCRATCH/t-408.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-408.json"
	[ "$T_STATUS" = 0 ] && pass "the two-model first end exits 0" || fail "the first end exited $T_STATUS: $T_ERR"
	UA=$(usage408 | grep -F "\"model\":\"$MA\"")
	UB=$(usage408 | grep -F "\"model\":\"$MB\"")
	[ "$(data_of "$UA" last_msg)" = msg_a1 ] && [ "$(data_of "$UB" last_msg)" = msg_b1 ] &&
		pass "each model's event carries its own anchor: msg_a1 on alpha, msg_b1 on beta" ||
		fail "the per-model anchors: alpha '$(data_of "$UA" last_msg)', beta '$(data_of "$UB" last_msg)'"
	cut_after_first_usage 0
	[ "$(usage408 | grep -c .)" = 1 ] && [ -z "$(ev_of session.end)" ] &&
		pass "the kill leaves one usage event and no session.end" ||
		fail "the cut trace holds: $(events)"
	cp "$SCRATCH/run2-408.jsonl" "$SCRATCH/t-408.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-408.json"
	[ "$T_STATUS" = 0 ] && pass "the full end after the kill exits 0" || fail "exited $T_STATUS: $T_ERR"
	[ "$(model_row "$MA")" = "3 30 300 3000" ] && [ "$(model_row "$MB")" = "12 120 1200 12000" ] &&
		pass "summary --by model: alpha 3/30/300/3000, beta 12/120/1200/12000 — every message once" ||
		fail "after the kill alpha totals '$(model_row "$MA")', beta '$(model_row "$MB")'"
	[ -z "$(usage408 | grep -F '"outcome":"fail"')" ] &&
		pass "and no usage event of the two ends is a failure" ||
		fail "a failure was recorded: $(usage408 | grep -F '"outcome":"fail"')"

	# A THIRD END WITH NOTHING NEW: one event, no tokens, the totals unmoved.
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-408.json"
	N3=$(usage408 | sed -n '$p')
	[ "$T_STATUS" = 0 ] && [ -z "$(num "$N3" tok_in)" ] && [ "$(str "$N3" outcome)" != fail ] &&
		[ "$(data_of "$N3" msgs)" = 0 ] &&
		[ "$(model_row "$MA")" = "3 30 300 3000" ] && [ "$(model_row "$MB")" = "12 120 1200 12000" ] &&
		pass "a third end with nothing new leaves one tokenless event and moves no total" ||
		fail "the nothing-new end: '$N3', alpha '$(model_row "$MA")', beta '$(model_row "$MB")'"
	# AND IT ANCHORS NOBODY (L-3, review of PR #447): it names no model, so a
	# fourth end with one new message per model counts exactly those two.
	{
		asst408 msg_a3 "$MA" 16 160 1600 16000
		asst408 msg_b3 "$MB" 32 320 3200 32000
	} >>"$SCRATCH/t-408.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-408.json"
	[ "$T_STATUS" = 0 ] && [ "$(model_row "$MA")" = "19 190 1900 19000" ] &&
		[ "$(model_row "$MB")" = "44 440 4400 44000" ] &&
		pass "a fourth end after it counts each model's one new message, no more" ||
		fail "the fourth end: alpha '$(model_row "$MA")', beta '$(model_row "$MB")'"

	# A TRACE THE OLD HOOK WROTE: both events carried the whole read's last id,
	# and the kill took beta's. Alpha's anchor is a POSITION in the file, so it
	# still counts alpha's messages after it; beta has none and starts over.
	new_trace
	cp "$SCRATCH/run2-408.jsonl" "$SCRATCH/t-408.jsonl"
	env TRACE_DIR="$TDIR" TRACE_QUIET=1 sh "$TRACE" emit kind=session.usage subject="session:$S408" \
		session="$S408" model="$MA" tok_in=1 tok_out=10 tok_cache_w=100 tok_cache_r=1000 \
		data.msgs=1 data.last_msg=msg_b1
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-408.json"
	[ "$T_STATUS" = 0 ] && [ "$(model_row "$MA")" = "3 30 300 3000" ] && [ "$(model_row "$MB")" = "12 120 1200 12000" ] &&
		pass "a trace the old hook wrote and a kill cut recovers too: every message once" ||
		fail "from an old-style anchor alpha totals '$(model_row "$MA")', beta '$(model_row "$MB")'"

	# A SINGLE-MODEL SESSION IS UNCHANGED: section 26's two ends, again.
	new_trace
	head -25 "$RFIX" >"$SCRATCH/resumed-307.jsonl"
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-resumed-307.json" >/dev/null 2>&1
	cp "$RFIX" "$SCRATCH/resumed-307.jsonl"
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-resumed-307.json" >/dev/null 2>&1
	[ "$(ev_of session.usage | sed -n 's/.*"last_msg":"\([^"]*\)".*/\1/p' | paste -sd' ' -)" = "$RMSG1 $RMSG2" ] &&
		[ "$(model_row "$RMODEL")" = "$R34" ] &&
		pass "a single-model session: the same two anchors and the same total ($R34)" ||
		fail "the single-model session: $(ev_of session.usage)"
else
	echo "  skip  node is not on PATH — the per-model anchor legs need the extractor"
fi

# ---------------------------------------------------------------------------
banner "40. A denied tool call is visible: a pending marker swept at session end (#409)"
# ---------------------------------------------------------------------------
# Ticket #409 (a known gap of 2026-10-01, origin #252). A call the operator
# denies fires PreToolUse and nothing after it, so tool-post.sh never sees it.
# The pre-tool hook now writes a pending marker in the adapter's own
# claude-code/ directory, keyed by session and tool-use id; the post-tool hook
# removes it; the session-end hook sweeps what is left into one
# `tool.use outcome=denied` each, the tool name and the input head on it.
# Behind TRACE_TOOLS, the switch tool-post.sh reads: a marker no post hook
# would ever remove would read every call as denied.

# pre_of <session> <tool_use_id> <command> — the PreToolUse hook on a compact
# payload, the live shape, with tool capture on.
pre_of() {
	printf '{"session_id":"%s","transcript_path":"%s","cwd":"/tmp/spike-proj","permission_mode":"default","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"%s"},"tool_use_id":"%s"}' \
		"$1" "$SCRATCH/main.jsonl" "$3" "$2" >"$SCRATCH/pre-409.json"
	env TRACE_DIR="$TDIR" TRACE_TOOLS=1 sh "$HOOKS/tool-pre.sh" <"$SCRATCH/pre-409.json"
}

# post_of <session> <tool_use_id> <command> — the PostToolUse hook for that call.
post_of() {
	printf '{"session_id":"%s","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"%s"},"tool_response":{"stdout":"hi"},"tool_use_id":"%s"}' \
		"$1" "$3" "$2" >"$SCRATCH/post-409.json"
	env TRACE_DIR="$TDIR" TRACE_TOOLS=1 sh "$HOOKS/tool-post.sh" <"$SCRATCH/post-409.json" >/dev/null 2>&1
}

# denied_of <session> — that session's tool.use events with outcome=denied.
denied_of() { ev_of tool.use | grep -F "\"subject\":\"session:$1\"" | grep -F '"outcome":"denied"' || :; }

# markers — every pending marker under the trace directory.
markers() { find "$TDIR" -path '*.pending*' -type f 2>/dev/null; }

if [ -f "$HOOKS/tool-pre.sh" ]; then
	expect_exit 0 "adapters/claude-code/hooks/tool-pre.sh parses under sh -n" -- sh -n "$HOOKS/tool-pre.sh"
else
	fail "adapters/claude-code/hooks/tool-pre.sh does not exist"
fi

if [ "$HAVE_NODE" = 1 ]; then
	S409=sess-409-a
	new_trace
	# THE DENIAL: a pre-tool event with no post-tool event, then the end.
	t_exec pre_of "$S409" toolu_409_denied 'rm -rf build'
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
		pass "the pre-tool hook exits 0 and says nothing on stdout" ||
		fail "tool-pre.sh: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
	[ -z "$(ev_of tool.use)" ] && pass "and writes no event of its own — the marker is not a record yet" ||
		fail "the pre-tool hook wrote an event: $(ev_of tool.use)"
	M=$(markers)
	[ "$(printf '%s\n' "$M" | grep -c .)" = 1 ] &&
		case $M in "$TDIR/claude-code/$S409.pending/toolu_409_denied") true ;; *) false ;; esac &&
		pass "one marker, in the adapter's claude-code/ directory, keyed by session and tool-use id" ||
		fail "expected claude-code/$S409.pending/toolu_409_denied, found: $M"
	case $(ls -l "$M" 2>/dev/null) in -rw-------*) pass "and owner-only: it holds the command's head" ;;
	*) fail "the marker is not mode 600: $(ls -l "$M" 2>/dev/null)" ;; esac
	end_of "$S409"
	D=$(denied_of "$S409")
	[ "$(printf '%s\n' "$D" | grep -c .)" = 1 ] &&
		pass "a pre-tool event with no post-tool event, then a session end: one tool.use outcome=denied" ||
		fail "expected one denied tool.use for $S409, got: $D"
	[ "$(data_of "$D" tool)" = Bash ] && [ "$(data_of "$D" tool_use_id)" = toolu_409_denied ] &&
		pass "naming the tool and the call's id" || fail "the denial lacks tool or id: $D"
	# Matched on the line itself: the head is JSON inside a JSON string, so
	# its quotes are escaped and data_of's plain-string reader stops at one.
	case $D in *'"input_head":"{\"command\":\"rm -rf build\"}"'*) pass "and carrying the input head the marker kept" ;;
	*) fail "the denial does not carry the input head: $D" ;; esac
	[ "$(str "$D" session)" = "$S409" ] && [ "$(str "$D" harness)" = claude-code ] &&
		pass "filed under the session, from the claude-code agent harness" || fail "the denial's session or harness is wrong: $D"
	# Inside the session: the denial is written before session.end.
	_order=$(events | grep -F "session:$S409" | sed -n 's/.*"kind":"\([a-z.]*\)".*/\1/p' | tr '\n' ' ')
	case $_order in *tool.use*session.end*) pass "and written before the session.end it belongs to" ;;
	*) fail "the order of $S409's events is: $_order" ;; esac
	[ -z "$(markers)" ] && pass "the swept marker is gone" || fail "a marker outlived the sweep: $(markers)"
	t_exec env TRACE_DIR="$TDIR" sh "$TRACE" show "session:$S409" --kind tool.use
	case $T_OUT in *denied*toolu_409_denied*) pass "show session:<id> --kind tool.use prints the denial — the ticket's demo" ;;
	*) fail "show did not print the denial: $T_OUT" ;; esac

	# A MATCHED PAIR: the post-tool hook removes the marker, and the end
	# sweeps nothing.
	S409B=sess-409-b
	pre_of "$S409B" toolu_409_ok 'echo hi' >/dev/null 2>&1
	post_of "$S409B" toolu_409_ok 'echo hi'
	[ -z "$(markers)" ] && pass "the post-tool hook removes the call's marker" || fail "a matched call left a marker: $(markers)"
	end_of "$S409B"
	[ -z "$(denied_of "$S409B")" ] && pass "a matched pre and post, then a session end: no denied event" ||
		fail "a call that completed was swept as denied: $(denied_of "$S409B")"
	ev_of tool.use | grep -F "session:$S409B" | grep -q '"outcome":"ok"' &&
		pass "and the call's own ok event stands" || fail "the matched call has no ok event: $(ev_of tool.use)"

	# NO END YET: the marker stays on disk, and the next end of the session
	# sweeps it — once.
	S409C=sess-409-c
	pre_of "$S409C" toolu_409_late 'git push --force' >/dev/null 2>&1
	pre_of "$S409B" toolu_409_other 'make' >/dev/null 2>&1
	[ "$(markers | grep -c "$S409C.pending/toolu_409_late")" = 1 ] &&
		pass "a marker with no session end stays on disk" || fail "the marker is not on disk: $(markers)"
	end_of "$S409C"
	[ "$(denied_of "$S409C" | grep -c .)" = 1 ] && pass "and the next end sweeps it" ||
		fail "the next end swept: $(denied_of "$S409C")"
	end_of "$S409C"
	[ "$(denied_of "$S409C" | grep -c .)" = 1 ] && pass "a second end of the same session sweeps nothing again" ||
		fail "a second end recorded the denial twice: $(denied_of "$S409C")"
	[ "$(markers | grep -c "$S409B.pending/toolu_409_other")" = 1 ] &&
		pass "and another session's marker is left alone — its call may still be running" ||
		fail "a session end swept another session's marker: $(markers)"

	# A REFUSED ID is never a path: a hostile or traversing session or
	# tool-use id writes no marker anywhere.
	new_trace
	pre_of 'abc; touch PWNED-409' toolu_409_x 'ls' >/dev/null 2>&1
	pre_of sess-409-d '../../escape-409' 'ls' >/dev/null 2>&1
	pre_of sess-409-d '..' 'ls' >/dev/null 2>&1
	pre_of '..' toolu_409_y 'ls' >/dev/null 2>&1
	LEFT=$(
		find "$TDIR" -path '*.pending*' 2>/dev/null
		find "$SCRATCH" "$(dirname "$SCRATCH")" -maxdepth 1 \( -name 'escape-409*' -o -name 'PWNED-409*' \) 2>/dev/null
	)
	[ -z "$LEFT" ] && pass "a hostile or traversing session or tool-use id leaves no marker anywhere" ||
		fail "a refused id left files: $LEFT"

	# THE SWITCH: tool capture off, or tracing off — no marker, exit 0, silent.
	new_trace
	t_exec env TRACE_DIR="$TDIR" TRACE_TOOLS= sh "$HOOKS/tool-pre.sh" <"$SCRATCH/pre-409.json"
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$(markers)" ] &&
		pass "with tool capture off the pre-tool hook writes no marker and exits 0" ||
		fail "TRACE_TOOLS off: exit $T_STATUS, stdout '$T_OUT', markers $(markers)"
	t_exec env -u TRACE_DIR TRACE_TOOLS=1 TRACE_CONFIG="$KIT/scripts/trace.config.sh" sh "$HOOKS/tool-pre.sh" <"$SCRATCH/pre-409.json"
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] &&
		pass "with tracing off it exits 0 and says nothing" ||
		fail "tracing off: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"

	# REVIEW OF PR #446. H-1: a post payload the reader refuses still drops
	# the call's marker — the call returned, so it was not denied.
	new_trace
	pre_of sess-409-e toolu_409_drift 'echo hi' >/dev/null 2>&1
	printf '{"session_id":"sess-409-e","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"echo hi"},"tool_use_id":"toolu_409_drift"}' |
		env TRACE_DIR="$TDIR" TRACE_TOOLS=1 sh "$HOOKS/tool-post.sh" >/dev/null 2>&1
	[ -z "$(markers)" ] && ev_of tool.use | grep -q '"outcome":"fail"' &&
		pass "a post payload the reader refuses records its fail and still drops the marker (review of PR #446, H-1)" ||
		fail "after a refused post payload: markers '$(markers)', events $(ev_of tool.use)"
	end_of sess-409-e
	[ -z "$(denied_of sess-409-e)" ] && pass "and the session end records no denial for it" ||
		fail "a call whose post payload drifted was swept as denied: $(denied_of sess-409-e)"

	# M-1: a sweep that died after taking the directory aside left
	# <sid>.pending.<pid>; the next end of that session sweeps it too.
	new_trace
	mkdir -p "$TDIR/claude-code/sess-409-f.pending.4242"
	printf 'Bash\n{"command":"rm -rf x"}\n' >"$TDIR/claude-code/sess-409-f.pending.4242/toolu_409_orphan"
	mkdir -p "$TDIR/claude-code/sess-409-g.pending.4243"
	printf 'Bash\n{}\n' >"$TDIR/claude-code/sess-409-g.pending.4243/toolu_409_notmine"
	end_of sess-409-f
	[ "$(denied_of sess-409-f | grep -c toolu_409_orphan)" = 1 ] &&
		pass "a directory an interrupted sweep took aside is swept by the session's next end (review of PR #446, M-1)" ||
		fail "the orphaned taken-aside directory was not swept: $(denied_of sess-409-f)"
	[ ! -e "$TDIR/claude-code/sess-409-f.pending.4242" ] && [ -e "$TDIR/claude-code/sess-409-g.pending.4243/toolu_409_notmine" ] &&
		pass "and it is removed, while another session's is left alone" ||
		fail "orphans after the end: $(find "$TDIR/claude-code" 2>/dev/null)"

	# L-4: the kill guard refuses a sub-agent's call, the marker hook ran on
	# the same payload, the session ends: the guard's note AND one denial.
	new_trace
	printf '{"session_id":"sess-409-h","hook_event_name":"PreToolUse","agent_type":"general-purpose","tool_name":"Bash","tool_input":{"command":"pkill -f suite"},"tool_use_id":"toolu_409_guard"}' >"$SCRATCH/guard-409.json"
	env TRACE_DIR="$TDIR" sh "$HOOKS/tool-pre-guard.sh" <"$SCRATCH/guard-409.json" >/dev/null 2>&1
	_g409=$?
	env TRACE_DIR="$TDIR" TRACE_TOOLS=1 sh "$HOOKS/tool-pre.sh" <"$SCRATCH/guard-409.json" >/dev/null 2>&1
	end_of sess-409-h
	[ "$_g409" = 2 ] && ev_of note | grep -q 'kill-guard' && [ "$(denied_of sess-409-h | grep -c toolu_409_guard)" = 1 ] &&
		pass "a call the kill guard refused is the guard's note and one swept tool.use denied (review of PR #446, L-4)" ||
		fail "guard exit $_g409; note $(ev_of note); denials $(denied_of sess-409-h)"
else
	echo "  skip  node is not on PATH — the marker needs the payload reader's input head"
fi

# THE WIRING AND THE RECORD.
grep -q 'hooks/tool-pre.sh' "$SETTINGS" && pass "the kit's settings file wires tool-pre.sh" ||
	fail "the kit's settings file does not wire tool-pre.sh"
d=$(tr '\n' ' ' <"$KIT/adapters/claude-code/README.md" | tr -s ' ' | tr '[:upper:]' '[:lower:]')
case $d in *"swept into one \`tool.use\` with \`outcome=denied\`"*) pass "the adapter README records the sweep" ;;
*) fail "the adapter README does not say a leftover marker is swept into one tool.use with outcome=denied" ;; esac

# ---------------------------------------------------------------------------
banner "41. A stop carries the run of the checkout the subagent worked in (#421)"
# ---------------------------------------------------------------------------
# Retro finding H4 (#417): 0 of 28 priced agent.stop events carried an
# implement or review run. The hooks execute from the ROOT checkout, so the
# shared script keyed the run stack on the root's toplevel — while the session
# whose spend it was had run `begin` in a linked worktree, whose stack is keyed
# on the worktree's toplevel. The hook now reads the stack of the checkout the
# payload's cwd names (the process's own cwd when the payload names none),
# provided it is a checkout of the same repository, and the root's otherwise.
#
# Each leg runs the ROOT's copy of the hook, the way the kit's wiring does.

R421="$SCRATCH/run-root-421"
behind_kit "$R421"
git -C "$R421" worktree add -q -b feat/wt-421 "$R421.wt" 2>/dev/null
HOOK421="$R421/${HOOKS#"$KIT"/}/subagent-stop.sh"
new_trace
# The runs are the payload's session's, as a session's own begins are since
# #453 keyed the stack by session (section 42).
ROOTRUN=$(cd "$R421" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh begin implement 2>/dev/null)
WTOUTER=$(cd "$R421.wt" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh begin implement 2>/dev/null)
WTINNER=$(cd "$R421.wt" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh begin review-pr 2>/dev/null)
[ -n "$ROOTRUN" ] && [ -n "$WTOUTER" ] && [ -n "$WTINNER" ] &&
	pass "a run is open at the root and two nested runs are open in its linked worktree" ||
	fail "the fixture runs did not open: root '$ROOTRUN', worktree '$WTOUTER' / '$WTINNER'"

# stop_from <cwd or ''> [env assignments…] — the root's hook on the fixture
# payload with its cwd field set to <cwd> (removed when empty), run from the
# kit's own directory. Sets S_* and STOP, the agent.stop this run wrote — and
# fails the leg unless exactly one was added, so no leg can pass on the event
# an earlier leg left behind (M-4, local review of PR #449). The payload's
# subagent transcript is STOP_TRANSCRIPT when that is set (empty names none),
# the fixture's otherwise — so section 42 can drive every branch through it.
stop_from() {
	_sf_cwd=$1
	shift
	if [ -n "$_sf_cwd" ]; then
		set_key cwd "$_sf_cwd" <"$FIX/subagent-stop.payload.json"
	else
		grep -v '"cwd":' "$FIX/subagent-stop.payload.json"
	fi | set_key agent_transcript_path "${STOP_TRANSCRIPT-$SCRATCH/sub.jsonl}" >"$SCRATCH/stop-421.json"
	_sf_before=$(ev_of agent.stop | grep -c '')
	t_exec env TRACE_DIR="$TDIR" GIT_CEILING_DIRECTORIES="$SCRATCH" "$@" \
		sh "$HOOK421" <"$SCRATCH/stop-421.json"
	_sf_added=$(($(ev_of agent.stop | grep -c '') - _sf_before))
	[ "$_sf_added" = 1 ] ||
		fail "a stop from '$_sf_cwd' wrote $_sf_added agent.stop events, want exactly 1"
	STOP=$(ev_of agent.stop | sed -n '$p')
}

stop_from "$R421.wt"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] && pass "a stop from the linked worktree exits 0, silent on stdout and stderr" ||
	fail "a stop from the worktree: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
[ "$(str "$STOP" run)" = "$WTINNER" ] &&
	pass "it carries the worktree's open run, not the root's" ||
	fail "a stop from the worktree carries run '$(str "$STOP" run)', want $WTINNER (root's is $ROOTRUN)"
[ "$(str "$STOP" parent)" = "$WTOUTER" ] &&
	pass "and that run's parent, the run below it on the worktree's stack" ||
	fail "a stop from the worktree carries parent '$(str "$STOP" parent)', want $WTOUTER"

mkdir -p "$R421.wt/scripts/deeper"
stop_from "$R421.wt/scripts/deeper"
[ "$(str "$STOP" run)" = "$WTINNER" ] &&
	pass "a cwd deep inside the worktree names the same checkout" ||
	fail "a stop from below the worktree's top carries run '$(str "$STOP" run)', want $WTINNER"

stop_from "$R421"
[ "$(str "$STOP" run)" = "$ROOTRUN" ] && [ -z "$(str "$STOP" parent)" ] &&
	pass "a stop from the root carries the root's run" ||
	fail "a stop from the root carries run '$(str "$STOP" run)' parent '$(str "$STOP" parent)', want $ROOTRUN"

mkdir -p "$SCRATCH/nowhere-421"
stop_from "$SCRATCH/nowhere-421"
[ "$(str "$STOP" run)" = "$ROOTRUN" ] &&
	pass "a stop from outside any checkout falls back to the root's run" ||
	fail "a stop from outside a checkout carries run '$(str "$STOP" run)', want $ROOTRUN"

stop_from "$SCRATCH/never-there-421"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$ROOTRUN" ] &&
	pass "a cwd that does not exist falls back to the root's run, exit 0" ||
	fail "a missing cwd: exit $T_STATUS, run '$(str "$STOP" run)', want $ROOTRUN"

OTHER421="$SCRATCH/other-repo-421"
mkdir -p "$OTHER421"
git init -q "$OTHER421"
stop_from "$OTHER421"
[ "$(str "$STOP" run)" = "$ROOTRUN" ] &&
	pass "a cwd in an UNRELATED repository is not a checkout of this one: the root's run" ||
	fail "a stop from an unrelated repository carries run '$(str "$STOP" run)', want $ROOTRUN"

# A GIT_DIR / GIT_WORK_TREE pair pinned to another repository — git exports
# them into hooks — answers for nothing here: every lookup scrubs them, and the
# stop still carries the worktree's run (M-3, local review of PR #449).
stop_from "$R421.wt" GIT_DIR="$OTHER421/.git" GIT_WORK_TREE="$OTHER421"
[ "$(str "$STOP" run)" = "$WTINNER" ] && [ "$(str "$STOP" parent)" = "$WTOUTER" ] &&
	pass "a pinned GIT_DIR/GIT_WORK_TREE for another repository does not move the run" ||
	fail "with GIT_DIR pinned elsewhere the stop carries run '$(str "$STOP" run)' parent '$(str "$STOP" parent)', want $WTINNER / $WTOUTER"

# No cwd in the payload: the hook's own working directory answers. The hook is
# run from the worktree in THIS shell, not a subshell, so T_STATUS and T_ERR
# survive to be asserted on (L, review of PR #449).
_here421=$PWD
cd "$R421.wt" || fail "cannot enter the fixture worktree $R421.wt"
stop_from ''
cd "$_here421" || fail "cannot return to $_here421"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$WTINNER" ] &&
	pass "a payload with no cwd field: the hook's own working directory names the checkout, exit 0" ||
	fail "with no cwd field, a hook run inside the worktree: exit $T_STATUS, run '$(str "$STOP" run)', want $WTINNER"

# The environment still beats every stack, as it does for the shared script.
stop_from "$R421.wt" TRACE_RUN=run-from-env-421
[ "$(str "$STOP" run)" = run-from-env-421 ] && [ -z "$(str "$STOP" parent)" ] &&
	pass "a TRACE_RUN in the environment still wins over the worktree's stack" ||
	fail "with TRACE_RUN set the stop carries run '$(str "$STOP" run)' parent '$(str "$STOP" parent)'"

# A TRACE_PARENT alone is kept, and the run still comes from the worktree's
# stack: the parent is the caller's to say, the run is not (M, review of PR #449).
stop_from "$R421.wt" TRACE_PARENT=parent-from-env-421
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$WTINNER" ] && [ "$(str "$STOP" parent)" = parent-from-env-421 ] &&
	pass "a TRACE_PARENT with no TRACE_RUN: the worktree's run, the environment's parent" ||
	fail "with only TRACE_PARENT set the stop carries run '$(str "$STOP" run)' parent '$(str "$STOP" parent)', want $WTINNER / parent-from-env-421"

# A stack that EXISTS and cannot be read is said, on stderr, and the stop
# carries no run — never the root's (H-1, review of PR #449). Root reads a
# mode-000 file, so the leg cannot be driven there and says so.
if [ "$(id -u)" = 0 ]; then
	echo "  skip  running as root — a mode-000 file is readable, so the unreadable-stack leg cannot be driven"
else
	STACK421=$(grep -lF "$WTINNER" "$TDIR"/current/*.runs 2>/dev/null)
	[ -f "$STACK421" ] && pass "the worktree's run stack is where the leg looks for it" ||
		fail "no run stack at $STACK421"
	chmod 000 "$STACK421"
	stop_from "$R421.wt"
	chmod 600 "$STACK421"
	[ "$T_STATUS" = 0 ] && [ -n "$STOP" ] && [ -z "$(str "$STOP" run)" ] && [ -z "$(str "$STOP" parent)" ] &&
		pass "an unreadable worktree stack: exit 0, the stop carries no run and no parent, not the root's" ||
		fail "an unreadable worktree stack: exit $T_STATUS, run '$(str "$STOP" run)' parent '$(str "$STOP" parent)', event '$STOP'"
	case $T_ERR in *"$STACK421 exists and cannot be read"*) pass "and stderr names the stack that could not be read" ;;
	*) fail "an unreadable worktree stack says nothing on stderr naming it: '$T_ERR'" ;; esac
fi

# A worktree with NO run open says so: it never borrows the root's.
(cd "$R421.wt" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh end "$WTINNER" >/dev/null 2>&1 &&
	env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh end "$WTOUTER" >/dev/null 2>&1)
stop_from "$R421.wt"
[ "$T_STATUS" = 0 ] && [ -z "$(str "$STOP" run)" ] && [ -n "$STOP" ] &&
	pass "a worktree with no open run: the stop carries no run, not the root's" ||
	fail "a worktree with no open run: exit $T_STATUS, run '$(str "$STOP" run)', event '$STOP'"

# THE RECORD: the adapter README's row for the hook says all of it — the
# parent from the same stack, and an idle checkout's stop carrying no run
# (M, review of PR #449).
ROW421=$(grep -F '| `hooks/subagent-stop.sh` |' "$KIT/adapters/claude-code/README.md")
case $ROW421 in *"parent from the same checkout's stack"*) pass "the README row says the parent comes from the same checkout's stack" ;;
*) fail "the README row for subagent-stop.sh does not say the parent comes from the same checkout's stack" ;; esac
case $ROW421 in *"a checkout with no run open makes a stop that carries no run, never the root's"*) pass "the README row says an idle checkout's stop carries no run" ;;
*) fail "the README row for subagent-stop.sh does not say a checkout with no run open makes a stop that carries no run" ;; esac
case $ROW421 in *"the hook's own working directory when the payload names no \`cwd\`"*) pass "the README row names the no-cwd fallback" ;;
*) fail "the README row for subagent-stop.sh does not name the hook's own working directory as the no-cwd fallback" ;; esac
case $ROW421 in *"a \`TRACE_RUN\` already in the environment wins, with its parent; a \`TRACE_PARENT\` alone is kept"*) pass "the README row names the environment's precedence" ;;
*) fail "the README row for subagent-stop.sh does not say a TRACE_RUN in the environment wins and a TRACE_PARENT alone is kept" ;; esac

# ---------------------------------------------------------------------------
banner "42. A stop reads its own session's stack in that checkout (#453)"
# ---------------------------------------------------------------------------
# Since #453 the shared script keys the run stack by session as well as by
# toplevel, so two sessions in one checkout never read each other's runs. The
# stop hook repeats the stack's path (hook_current_of), so it keys it the same
# way: the payload's session_id names the stack; a payload with none reads the
# per-toplevel one, as the script does for a session with no id.
R453="$SCRATCH/run-root-453"
behind_kit "$R453"
git -C "$R453" worktree add -q -b feat/wt-453 "$R453.wt" 2>/dev/null
HOOK453="$R453/${HOOKS#"$KIT"/}/subagent-stop.sh"
new_trace
OWN453=$(cd "$R453.wt" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh begin implement 2>/dev/null)
NOID453=$(cd "$R453.wt" && env TRACE_DIR="$TDIR" sh scripts/trace.sh begin retro 2>/dev/null)
OTHER453=$(cd "$R453.wt" && env TRACE_DIR="$TDIR" TRACE_SESSION=other-session-453 sh scripts/trace.sh begin merge-train 2>/dev/null)
[ -n "$OWN453" ] && [ -n "$NOID453" ] && [ -n "$OTHER453" ] &&
	pass "this session, an id-less caller and another session each have a run open in one worktree" ||
	fail "the fixture runs did not open: '$OWN453' / '$NOID453' / '$OTHER453'"
stop453() {
	set_key cwd "$R453.wt" <"$FIX/subagent-stop.payload.json" |
		set_key agent_transcript_path "$SCRATCH/sub.jsonl" >"$SCRATCH/stop-453.json"
	[ "${1:-}" = no-session ] && grep -v '"session_id":' "$SCRATCH/stop-453.json" >"$SCRATCH/stop-453.nosid.json" &&
		mv "$SCRATCH/stop-453.nosid.json" "$SCRATCH/stop-453.json"
	t_exec env TRACE_DIR="$TDIR" GIT_CEILING_DIRECTORIES="$SCRATCH" sh "$HOOK453" <"$SCRATCH/stop-453.json"
	STOP=$(ev_of agent.stop | sed -n '$p')
}
stop453
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$OWN453" ] &&
	pass "a stop carries its own session's run, though another session opened one after it in the same worktree" ||
	fail "a stop for session $SESSION carries run '$(str "$STOP" run)', want $OWN453 (the other session's is $OTHER453, the id-less one $NOID453)"
stop453 no-session
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$NOID453" ] &&
	pass "a payload with no session id reads the per-toplevel stack, as before" ||
	fail "a stop with no session id carries run '$(str "$STOP" run)', want $NOID453"
ROW453=$(grep -F '| `hooks/subagent-stop.sh` |' "$KIT/adapters/claude-code/README.md")
case $ROW453 in *"that session's stack"*) pass "the README row says the stack read is the payload session's" ;;
*) fail "the README row for subagent-stop.sh does not say it reads that session's stack" ;; esac

# ---------------------------------------------------------------------------
banner "43. A stop records the payload's cwd as data.cwd (#478)"
# ---------------------------------------------------------------------------
# Retro finding F3 (#477): 0 of 453 agent.stop events recorded the cwd the
# stop payload named, so whether the agent tool reports a subagent's worktree
# or the root checkout was inferred, never measured (#464). The hook writes the
# payload's cwd as data.cwd — the value it resolved the run against — and writes
# no data.cwd when the payload names none. How it resolves the run is #421's
# section above, and nothing here changes it.

# Every leg goes through section 41's stop_from — the root's hook, one
# agent.stop per leg, git bounded by GIT_CEILING_DIRECTORIES (M-1, review of
# PR #486) — on a fresh trace.
new_trace

CWD478="$SCRATCH/cwd-478"
mkdir -p "$CWD478"
stop_from "$CWD478"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] && [ -n "$STOP" ] &&
	pass "a stop whose payload names a cwd exits 0, silent on stdout and stderr, and writes its agent.stop" ||
	fail "a stop naming a cwd: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR', event '$STOP'"
[ "$(str "$STOP" cwd)" = "$CWD478" ] &&
	pass "the agent.stop carries the payload's cwd as data.cwd" ||
	fail "the agent.stop carries cwd '$(str "$STOP" cwd)', want $CWD478: '$STOP'"

# The value recorded is the EXPANDED one the run was resolved against: a cwd
# the payload writes as ~/… is recorded under the home directory, not as the
# raw ~/… session.start keeps (M-2, review of PR #486).
HOME478="$SCRATCH/home-478"
mkdir -p "$HOME478/work"
stop_from '~/work' HOME="$HOME478"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" cwd)" = "$HOME478/work" ] &&
	pass "a ~-prefixed payload cwd is recorded expanded, as $HOME478/work" ||
	fail "a ~/work payload cwd: exit $T_STATUS, data.cwd '$(str "$STOP" cwd)', want $HOME478/work"

stop_from ''
[ "$T_STATUS" = 0 ] && [ -n "$STOP" ] &&
	pass "a stop whose payload names no cwd still writes its agent.stop" ||
	fail "a stop naming no cwd: exit $T_STATUS, event '$STOP'"
case $STOP in *'"cwd":'*) fail "a payload with no cwd wrote a cwd key anyway: '$STOP'" ;;
*) pass "a payload with no cwd writes no data.cwd — the hook's own directory is not recorded" ;; esac

# EVERY BRANCH that writes an agent.stop carries it (L, review of PR #486): no
# transcript named, a transcript that is not a readable file, a bounded wait
# that ends on a final message, and one that runs out. The plain read is the
# first leg above; a phantom writes no event at all (section 29).
mkdir -p "$SCRATCH/dir-478"
for leg478 in "no-transcript||" "unreadable|$SCRATCH/dir-478|" \
	"wait-final|$SCRATCH/sub.jsonl|2000" "wait-ran-out|$SCRATCH/sub-head-308.jsonl|1"; do
	name478=${leg478%%|*}
	rest478=${leg478#*|}
	STOP_TRANSCRIPT=${rest478%|*}
	stop_from "$CWD478" TRACE_AGENT_WAIT_MS="${rest478#*|}"
	[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" cwd)" = "$CWD478" ] &&
		pass "the $name478 branch's agent.stop carries data.cwd" ||
		fail "the $name478 branch: exit $T_STATUS, data.cwd '$(str "$STOP" cwd)', want $CWD478: '$STOP'"
done
unset STOP_TRANSCRIPT

# The README row, read once by section 41 as ROW421, names the field and says
# which value it is.
case $ROW421 in *'`data.cwd`'*) pass "the README row for the subagent-stop hook names data.cwd" ;;
*) fail "the README row for subagent-stop.sh does not name data.cwd" ;; esac
case $ROW421 in *'`data.cwd`, the expanded value'*'`session.start` records the raw one'*)
	pass "the README row says data.cwd is the expanded value, and session.start's the raw one" ;;
*) fail "the README row for subagent-stop.sh does not say data.cwd is the expanded value and session.start records the raw one" ;; esac


# ---------------------------------------------------------------------------
banner "44. The kit's wait bound covers the measured lag of a final message (#479)"
# ---------------------------------------------------------------------------
# Retro finding F4 (#477): 235 of 453 agent.stop events (52 %) gave up at the
# kit's 1000 ms bound and carry no tokens; 234 of them ended on a user line
# aged 1,029 / 1,137 / 1,471 ms at p10 / p50 / p90. Section 27's bound, sized
# in #308 on seven stops, is shorter than the lag it waits out. Here the final
# turn lands about 2 s after the hook starts waiting — past the measured p90,
# a whole second clear of the old bound and of the new one — and the hook
# reads the KIT'S OWN policy file, the way its wiring does.
#
# The writer is section 27's late_writer, so the 2 s run from the hook's first
# nap, never from a clock a slow preamble could eat. An inherited
# TRACE_AGENT_WAIT_MS would override the policy file; tests/lib.sh unsets it.
# lag479 <policy file> — the hook on a transcript one turn short, whose final
# turn lands 2 s into the wait, under that policy file. Sets S_*, NAPS and
# LAG479, the agent.stop it wrote.
lag479() {
	new_trace
	cp "$SCRATCH/sub-head-308.jsonl" "$SCRATCH/sub-lag-479.jsonl"
	stop_on "$SCRATCH/sub-lag-479.jsonl"
	late_writer "$SCRATCH/sub-lag-479.jsonl" 2
	timed TRACE_DIR="$TDIR" TRACE_CONFIG="$1"
	wait "$LATE_WRITER"
	LAG479=$(ev_of agent.stop | sed -n '1p')
}

if [ "$HAVE_NODE" = 1 ]; then
	lag479 "$KIT/scripts/trace.kit.config.sh"
	# A priced stop writes no outcome key at all; only a give-up says fail.
	[ "$T_STATUS" = 0 ] && [ "$(str "$LAG479" outcome)" != fail ] && [ "$(num "$LAG479" tok_out)" = 156 ] &&
		pass "under the kit's policy a final turn 2 s late is waited for and priced (waited_ms $(str "$LAG479" waited_ms))" ||
		fail "under the kit's policy a final turn 2 s late was given up on: exit $T_STATUS, event $LAG479"

	# The legs below compare a wait to the old bound, so they need section
	# 27's millisecond clock: without one the hook counts its naps instead, a
	# figure that falls short of the time that passed.
	if [ "$HAVE_MS_CLOCK" = 0 ]; then
		note "no millisecond clock on this host: the kit-bound legs against 1000 ms did not run"
	else
		# THE PRICED STOP REALLY WAITED PAST THE OLD BOUND — a turn that
		# landed early would price under 1000 ms too, and prove nothing.
		[ "$(str "$LAG479" waited_ms)" -ge 1000 ] 2>/dev/null &&
			pass "and it waited past the old 1000 ms bound to price it (waited_ms $(str "$LAG479" waited_ms))" ||
			fail "the priced stop waited '$(str "$LAG479" waited_ms)' ms — the turn landed inside the old bound"

		# THE OLD BOUND LOSES THE SAME RACE — the fixture really is past 1000 ms.
		printf "TRACE_AGENT_WAIT_MS='1000'\n" >"$SCRATCH/policy-479.sh"
		lag479 "$SCRATCH/policy-479.sh"
		[ "$T_STATUS" = 0 ] && [ "$(str "$LAG479" outcome)" = fail ] && [ -z "$(num "$LAG479" tok_out)" ] &&
			pass "under the old 1000 ms bound the same stop gives up, unpriced" ||
			fail "under a 1000 ms bound the 2 s-late turn was read — the fixture no longer exceeds the old bound: $LAG479"
	fi
else
	note "node is not on PATH: the kit-bound lag legs did not run"
fi

# ---------------------------------------------------------------------------
banner "45. Tracing off spawns no git, and a hook asks for the trace directory once (#463)"
# ---------------------------------------------------------------------------
# PR #449's review, M-2 and L-5: the stop hook resolved a checkout's run by
# spawning git before it had learned whether tracing was on, and the library's
# helpers each asked for the trace directory again, against hook_dir's own
# "ask it once" rule. Two recorders on PATH count what a hook spawns: `git`,
# which with tracing off must stay unrun, and `sh`, whose `scripts/trace.sh
# dir` calls are the asks and whose every other `scripts/trace.sh` call is
# trace work tracing off must not reach. The policy file is named by an
# absolute TRACE_CONFIG, so the shared script's own discovery spawns no git
# either: what is counted is the hook's.
SHIM463="$SCRATCH/shim-463"
LOG463="$SCRATCH/spawned-463.log"
mkdir -p "$SHIM463"
SH463=$(command -v sh)
for bin463 in git sh; do
	real463=$(command -v "$bin463")
	printf '#!%s\nprintf "%s %%s\\n" "$*" >>"%s"\nexec "%s" "$@"\n' \
		"$SH463" "$bin463" "$LOG463" "$real463" >"$SHIM463/$bin463"
	chmod +x "$SHIM463/$bin463"
done
# spawned_in <hooks dir> <hook> <payload> [env assignments…] — run that copy of
# the hook with the recorders first on PATH; sets S_* and leaves the log in
# LOG463, with no behind note on stdout to mistake for trace output. spawned
# is the same for the hooks in place.
spawned_in() {
	_sp_dir=$1 _sp_hook=$2 _sp_payload=$3
	shift 3
	: >"$LOG463"
	t_exec env PATH="$SHIM463:$PATH" TRACE_CONFIG="$KIT/scripts/trace.config.sh" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" TRACE_BEHIND_WARN= "$@" sh "$_sp_dir/$_sp_hook" <"$_sp_payload"
}
spawned() { spawned_in "$HOOKS" "$@"; }
asks463() { grep -c '^sh .*scripts/trace\.sh dir$' "$LOG463"; }
# traced463 — the last run's calls into the shared script other than the ask.
traced463() { grep '^sh .*scripts/trace\.sh ' "$LOG463" | grep -v 'scripts/trace\.sh dir$' || :; }
# stray_gits463 [<repo>] — the last run's git spawns, less the behind note's
# two lookups exactly as the hooks living in <repo> make them, when a repo is
# named: its common directory asked from <repo>, and the lag counted in the
# root checkout that directory belongs to. Any other git, the same lookup for
# another path included, is stray.
stray_gits463() {
	if [ -n "${1:-}" ]; then
		_sg_repo=$(cd "$1" && pwd -P)
		_sg_root=$( (unset GIT_DIR GIT_WORK_TREE &&
			git -C "$_sg_repo" rev-parse --path-format=absolute --git-common-dir) 2>/dev/null) || _sg_root=
		_sg_root=$(dirname "${_sg_root:-/}")
		grep '^git ' "$LOG463" | grep -v -x -F \
			-e "git -C $_sg_repo rev-parse --path-format=absolute --git-common-dir" \
			-e "git -C $_sg_root rev-list --count HEAD..refs/remotes/origin/main" || :
	else
		grep '^git ' "$LOG463" || :
	fi
}
# quiet463 [<repo>] — the last run, tracing off, did nothing for the trace: one
# ask, no other call into the shared script, no git but the behind note's.
quiet463() {
	[ "$(asks463)" = 1 ] && [ -z "$(traced463)" ] && [ -z "$(stray_gits463 "${1:-}")" ]
}
# spent463 — what the last run spawned, on one line, for a fail message.
spent463() { tr '\n' ';' <"$LOG463"; }

set_key cwd "$KIT" <"$FIX/subagent-stop.payload.json" |
	set_key agent_transcript_path "$SCRATCH/sub.jsonl" >"$SCRATCH/stop-463.json"
set_key cwd "$KIT" <"$FIX/subagent-stop.payload.json" |
	set_key agent_transcript_path "$SCRATCH/absent-463.jsonl" >"$SCRATCH/phantom-463.json"
# The start and end payloads are section 2's and section 3's, $SCRATCH/start.json
# and $SCRATCH/end.json, written once and never rewritten.
set_key session_id 'not;an;id' <"$SCRATCH/start.json" >"$SCRATCH/refused-463.json"

# TRACING OFF: the stop hook, from a checkout of this repository with a wait
# bound set (the two places it asked), and a phantom; the end hook.
for leg463 in "subagent-stop.sh|stop-463" "subagent-stop.sh|phantom-463" "session-end.sh|end"; do
	spawned "${leg463%|*}" "$SCRATCH/${leg463#*|}.json" TRACE_DIR= TRACE_AGENT_WAIT_MS=1
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] &&
		pass "tracing off: ${leg463%|*} on ${leg463#*|} exits 0 and says nothing on either stream" ||
		fail "tracing off: ${leg463%|*} on ${leg463#*|} exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
	quiet463 && pass "tracing off: ${leg463%|*} on ${leg463#*|} asks once, and spawns no git and no trace work" ||
		fail "tracing off: ${leg463%|*} on ${leg463#*|} asked $(asks463) times and spawned: $(spent463)"
done
# The start hook's behind note is about the code the hooks run, not the trace,
# and is said whether or not tracing is on: its two lookups are the only git
# it may spawn — never the pointer's. A refused session id takes the refusal's
# path, which with tracing off writes no refusal either.
for leg463 in start refused-463; do
	spawned session-start.sh "$SCRATCH/$leg463.json" TRACE_DIR=
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
		pass "tracing off: session-start.sh on $leg463 exits 0, silent on stdout" ||
		fail "tracing off: session-start.sh on $leg463 exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
	quiet463 "$KIT" &&
		pass "tracing off: session-start.sh on $leg463 asks once, and spawns no trace work and no git but the behind note's" ||
		fail "tracing off: session-start.sh on $leg463 asked $(asks463) times and spawned: $(spent463)"
done
# The export is not the trace's, and tracing off keeps it (local review M-1,
# PR #518).
: >"$SCRATCH/env-463.sh"
spawned session-start.sh "$SCRATCH/start.json" TRACE_DIR= CLAUDE_ENV_FILE="$SCRATCH/env-463.sh"
[ "$T_STATUS" = 0 ] && grep -qxF "export TRACE_SESSION='$SESSION'" "$SCRATCH/env-463.sh" &&
	pass "tracing off: session-start.sh still writes the session's export" ||
	fail "tracing off: session-start.sh exit $T_STATUS, the env file holds '$(cat "$SCRATCH/env-463.sh")'"

# EACH GUARD IS LOAD-BEARING. A hook's copy with one guard taken out must turn
# the check above red: the end and the stop hooks carry on past the ask, the
# start hook writes its event, or its refusal, with nothing to write it to.
# guard_off463 <name> <hook> <payload> <sed program> [<repo>] — the hooks
# copied, that one edited, run with tracing off; passes when the edit took and
# the check fails on the copy.
guard_off463() {
	_go_copy="$SCRATCH/guard-off-463-$1"
	behind_copy "$_go_copy"
	sed "$4" "$HOOKS/$2" >"$_go_copy/adapters/claude-code/hooks/$2"
	if cmp -s "$HOOKS/$2" "$_go_copy/adapters/claude-code/hooks/$2"; then
		fail "guard off ($1): the edit did not change $2 — the guard has moved"
		return
	fi
	spawned_in "$_go_copy/adapters/claude-code/hooks" "$2" "$SCRATCH/$3.json" TRACE_DIR=
	if [ "$T_STATUS" = 0 ] && ! quiet463 "$_go_copy"; then
		pass "guard off ($1): $2 spawns trace work with tracing off, and the check goes red"
	else
		fail "guard off ($1): $2 with the guard removed still passes the check — it holds nothing"
	fi
}
guard_off463 end session-end.sh end 's/^tdir=$(hook_dir) || exit 0$/tdir=$(hook_dir) || tdir=/'
guard_off463 stop subagent-stop.sh stop-463 's/^tdir=$(hook_dir) || exit 0$/tdir=$(hook_dir) || tdir=/'
guard_off463 start session-start.sh start 's/^if \[ -n "\$tdir" \]; then$/if :; then/'
guard_off463 refusal session-start.sh refused-463 's/^	if \[ -n "\$tdir" \]; then$/	if :; then/'

# A BROKEN POLICY IS NOT TRACING OFF. Off is the ask answering nothing, and the
# hook stops quietly; a policy file the shared script refuses is an error, and
# the hook still exits 0 — it never fails its agent harness — but says the
# shared script's own line on stderr, once, as the emit it no longer reaches
# used to (H-1, review of PR #518).
printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='Not-a-type'\n" "$SCRATCH/broken-463" >"$SCRATCH/broken-463.sh"
for leg463 in "session-start.sh|start" "subagent-stop.sh|stop-463" "session-end.sh|end"; do
	spawned "${leg463%|*}" "$SCRATCH/${leg463#*|}.json" TRACE_CONFIG="$SCRATCH/broken-463.sh"
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
		[ "$(printf '%s\n' "$T_ERR" | grep -c "^x trace: TRACE_NUMBERED_TYPES word 'Not-a-type'")" = 1 ] &&
		pass "a broken policy: ${leg463%|*} exits 0, silent on stdout, and says the shared script's line once" ||
		fail "a broken policy: ${leg463%|*} exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
done
# The tool hooks run on every tool call, and the session hooks have said it:
# they stay quiet on a broken policy, as they were before (local review M-2).
for hook463 in tool-pre.sh tool-post.sh; do
	spawned "$hook463" "$FIX/tool-post.payload.json" TRACE_TOOLS=1 TRACE_CONFIG="$SCRATCH/broken-463.sh"
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] &&
		pass "a broken policy: $hook463 exits 0 and says nothing on either stream" ||
		fail "a broken policy: $hook463 exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
done

# TRACING ON: the same hooks, one ask each, and what they write unchanged.
new_trace
stops463=
for leg463 in "session-start.sh|start" "subagent-stop.sh|stop-463" "subagent-stop.sh|phantom-463" "session-end.sh|end"; do
	spawned "${leg463%|*}" "$SCRATCH/${leg463#*|}.json" TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=1
	[ "$T_STATUS" = 0 ] && [ "$(asks463)" = 1 ] &&
		pass "tracing on: ${leg463%|*} on ${leg463#*|} exits 0 and asks for the trace directory once" ||
		fail "tracing on: ${leg463%|*} on ${leg463#*|} exit $T_STATUS, asked $(asks463) times"
	stops463="$stops463 $(ev_of agent.stop | grep -c '')"
done
[ -n "$(ev_of session.start)" ] && pass "tracing on: the start is written" ||
	fail "tracing on: no session.start in $TDIR"
# The running count of agent.stop after each leg: none after the start, one
# after the stop, still one after the phantom and the end.
[ "$stops463" = " 0 1 1 1" ] && pass "tracing on: the stop is written, and the phantom writes none" ||
	fail "tracing on: agent.stop events after each leg (start, stop, phantom, end):$stops463"
[ "$(data_of "$(ev_of session.end)" phantoms)" = 1 ] && pass "tracing on: the end is written, counting the phantom" ||
	fail "tracing on: the end is '$(ev_of session.end)', not one counting a phantom"


# ---------------------------------------------------------------------------
banner "46. A stop reads its checkout's run through the shared script's stack subcommand (#472)"
# ---------------------------------------------------------------------------
# The stack's format was known in two places: the shared script, which owns
# it, and hook_run_of, which repeated its path, its one-run-per-line layout and
# its exists-but-unreadable rule. `sh scripts/trace.sh stack <dir>` is the
# read now, and the adapter keeps no copy: sections 41 and 42 hold what a stop
# carries, unchanged; this section holds WHO reads the stack.
R472="$SCRATCH/run-root-472"
behind_kit "$R472"
git -C "$R472" worktree add -q -b feat/wt-472 "$R472.wt" 2>/dev/null
new_trace
RUN472=$(cd "$R472.wt" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh begin implement 2>/dev/null)
# The fixture root's script, wrapped: every `stack` call is logged, then the
# real script answers it.
LOG472="$SCRATCH/stack-calls-472.log"
mv "$R472/scripts/trace.sh" "$R472/scripts/trace.real.sh"
printf '#!/bin/sh\n[ "${1:-}" = stack ] && printf "%%s\\n" "$*" >>"%s"\nexec sh "$(dirname "$0")/trace.real.sh" "$@"\n' "$LOG472" >"$R472/scripts/trace.sh"
set_key cwd "$R472.wt" <"$FIX/subagent-stop.payload.json" |
	set_key agent_transcript_path "$SCRATCH/sub.jsonl" >"$SCRATCH/stop-472.json"
t_exec env TRACE_DIR="$TDIR" GIT_CEILING_DIRECTORIES="$SCRATCH" \
	sh "$R472/${HOOKS#"$KIT"/}/subagent-stop.sh" <"$SCRATCH/stop-472.json"
STOP=$(ev_of agent.stop | sed -n '$p')
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$RUN472" ] &&
	pass "a stop from the worktree still carries the worktree's run" ||
	fail "a stop through the wrapped script: exit $T_STATUS, run '$(str "$STOP" run)', want $RUN472; stderr '$T_ERR'"
grep -qxF "stack $R472.wt session=$SESSION" "$LOG472" 2>/dev/null &&
	pass "and the run was read by the shared script's stack subcommand, naming the checkout and the session" ||
	fail "the hook did not ask 'stack $R472.wt session=$SESSION' of the shared script; calls: '$(cat "$LOG472" 2>/dev/null)'"
# A RELATIVE payload cwd is resolved against ONE base — the hook's own working
# directory — before the hook checks it and before it asks the script, which
# runs from the root checkout: `.` from the worktree is the worktree, in both.
set_key cwd "." <"$SCRATCH/stop-472.json" >"$SCRATCH/stop-472-dot.json"
: >"$LOG472"
t_exec sh -c 'cd "$1" && shift && exec env "$@"' _ "$R472.wt" TRACE_DIR="$TDIR" \
	GIT_CEILING_DIRECTORIES="$SCRATCH" sh "$R472/${HOOKS#"$KIT"/}/subagent-stop.sh" <"$SCRATCH/stop-472-dot.json"
STOP=$(ev_of agent.stop | sed -n '$p')
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$RUN472" ] &&
	pass "a payload cwd of '.' from the worktree carries the worktree's run, not the root's" ||
	fail "cwd '.': exit $T_STATUS, run '$(str "$STOP" run)', want $RUN472; calls '$(cat "$LOG472")'; stderr '$T_ERR'"
# A payload with NO session id reads the per-toplevel stack even when the hook
# inherits a TRACE_SESSION (session-start exports one into the agent harness's
# environment): the hook asks with TRACE_SESSION empty, never the inherited one.
NOID472=$(cd "$R472.wt" && env TRACE_DIR="$TDIR" TRACE_SESSION= sh scripts/trace.sh begin implement 2>/dev/null)
OTHER472=$(cd "$R472.wt" && env TRACE_DIR="$TDIR" TRACE_SESSION=other-472 sh scripts/trace.sh begin review-pr 2>/dev/null)
set_key session_id "" <"$SCRATCH/stop-472.json" >"$SCRATCH/stop-472-noid.json"
t_exec env TRACE_DIR="$TDIR" TRACE_SESSION=other-472 GIT_CEILING_DIRECTORIES="$SCRATCH" \
	sh "$R472/${HOOKS#"$KIT"/}/subagent-stop.sh" <"$SCRATCH/stop-472-noid.json"
STOP=$(ev_of agent.stop | sed -n '$p')
[ "$T_STATUS" = 0 ] && [ -n "$NOID472" ] && [ "$(str "$STOP" run)" = "$NOID472" ] &&
	pass "a payload with no session id, under an inherited TRACE_SESSION, carries the per-toplevel run" ||
	fail "no session id, TRACE_SESSION=other-472: run '$(str "$STOP" run)', want $NOID472 (not $OTHER472); stderr '$T_ERR'"
# THE ADAPTER KEEPS NO COPY of the stack's format: no stack path, no reader.
LIB472="$HOOKS/hook.lib.sh"
_ro472=$(awk '/^hook_run_of\(\) \{/,/^\}/' "$LIB472")
[ -n "$_ro472" ] && pass "hook_run_of is found" || fail "no hook_run_of in $LIB472"
case $_ro472 in *awk* | *hook_current_of*) fail "hook_run_of still reads the stack itself (awk or hook_current_of)" ;;
*) pass "and reads no stack file of its own" ;; esac
grep -n '\.runs' "$LIB472" >/dev/null &&
	fail "hook.lib.sh still names the stack's path: $(grep -n '\.runs' "$LIB472")" ||
	pass "hook.lib.sh names no stack path (.runs) anywhere"

# ---------------------------------------------------------------------------
banner "47. The run handed over at spawn wins over the payload's cwd (#474)"
# ---------------------------------------------------------------------------
# #478 measured what #421 assumed: the agent tool reports the session's own
# working directory as a stop's cwd, not the worktree the subagent worked in,
# so a hook that resolves the run from the payload's cwd files a subagent's
# spend under the root's run. The run reaches a hook through a channel fixed
# at spawn time instead: the spawn prompt's FIRST line, `Trace-Run: <run id>`,
# which the hook reads back from the transcript of the agent the event belongs
# to — held to the run id's shape and never executed. With the line absent,
# malformed or not first, today's resolution holds. ADR-0008 clause 5's #474
# amendment is the record.
#
# Every leg runs the ROOT's copy of a hook, from the root, on a payload whose
# cwd is the root — the shape the agent tool produces.
R474="$SCRATCH/run-root-474"
behind_kit "$R474"
git -C "$R474" worktree add -q -b feat/wt-474 "$R474.wt" 2>/dev/null
H474="$R474/${HOOKS#"$KIT"/}"
new_trace
# Two deep at the root, so the fallback carries a parent the channel must not.
OUT474=$(cd "$R474" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh begin merge-train 2>/dev/null)
ROOT474=$(cd "$R474" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh begin pr-iterate 2>/dev/null)
WT474=$(cd "$R474.wt" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh begin implement 2>/dev/null)
[ -n "$OUT474" ] && [ -n "$ROOT474" ] && [ -n "$WT474" ] &&
	pass "two nested runs are open at the root and another in a linked worktree" ||
	fail "the fixture runs did not open: root '$ROOT474', worktree '$WT474'"

# prompt474 <src> <dest> <prompt> — <src> with its first user line's prompt
# replaced by <prompt>, which is JSON-string text (a newline is spelled \\n).
prompt474() {
	sed '/"type":"user"/s|"content":"\[REDACTED text, [0-9]* chars\]"|"content":"'"$3"'"|' "$1" >"$2"
}
CH474="Trace-Run: $WT474\\\\nRun the suite and report."
# The subagent's transcript where the agent harness keeps it: beside the
# session's own, under <session id>/subagents/ (the #246 spike's layout).
TR474="$SCRATCH/proj-474"
mkdir -p "$TR474/$SESSION/subagents"
prompt474 "$SCRATCH/sub.jsonl" "$TR474/$SESSION/subagents/agent-$AGENT.jsonl" "$CH474"
prompt474 "$SCRATCH/main.jsonl" "$TR474/$SESSION.jsonl" "$CH474"
cp "$SCRATCH/main.jsonl" "$TR474/plain-main.jsonl"
grep -qF "\"content\":\"Trace-Run: $WT474\\nRun the suite" "$TR474/$SESSION/subagents/agent-$AGENT.jsonl" &&
	pass "the fixture subagent transcript opens on the channel line" ||
	fail "the fixture subagent transcript does not carry the channel line"

# stop474 <agent transcript> [env…] — the root's stop hook, cwd the root.
stop474() {
	_s4_t=$1
	shift
	set_key cwd "$R474" <"$FIX/subagent-stop.payload.json" |
		set_key agent_transcript_path "$_s4_t" >"$SCRATCH/stop-474.json"
	# Counted before and after, as stop_from does: a leg whose hook wrote
	# nothing must not be judged on the stop an earlier leg left last.
	_s4_before=$(ev_of agent.stop | grep -c '')
	t_exec sh -c 'cd "$1" && shift && exec env "$@"' _ "$R474" TRACE_DIR="$TDIR" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" "$@" sh "$H474/subagent-stop.sh" <"$SCRATCH/stop-474.json"
	_s4_added=$(($(ev_of agent.stop | grep -c '') - _s4_before))
	[ "$_s4_added" = 1 ] ||
		fail "a stop from '$_s4_t' wrote $_s4_added agent.stop events, want exactly 1"
	STOP=$(ev_of agent.stop | sed -n '$p')
}
stop474 "$TR474/$SESSION/subagents/agent-$AGENT.jsonl"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$WT474" ] &&
	pass "agent.stop carries the run its spawn prompt handed over, not the root's" ||
	fail "agent.stop with the channel: exit $T_STATUS, run '$(str "$STOP" run)', want $WT474 (root's $ROOT474); stderr '$T_ERR'"
[ -z "$(str "$STOP" parent)" ] &&
	pass "and no parent: a run named from elsewhere takes no edge from the root's stack" ||
	fail "agent.stop with the channel carries parent '$(str "$STOP" parent)', want none"
stop474 "$SCRATCH/sub.jsonl"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$ROOT474" ] && [ "$(str "$STOP" parent)" = "$OUT474" ] &&
	pass "with the channel empty, agent.stop resolves from the payload's cwd, as before" ||
	fail "agent.stop without the channel: run '$(str "$STOP" run)', want $ROOT474"
stop474 "$TR474/$SESSION/subagents/agent-$AGENT.jsonl" TRACE_RUN=from-the-env-474
[ "$(str "$STOP" run)" = from-the-env-474 ] &&
	pass "a TRACE_RUN already in the hook's environment still wins over the channel" ||
	fail "agent.stop under TRACE_RUN=from-the-env-474 carries run '$(str "$STOP" run)'"
# The line is held to the run id's shape, whole, on the prompt's first line.
# The shape is the trace's, judged by its `id --check`, whose own cases in
# tests/trace.test.sh hold every rejection (#746); here, only that the hook
# asks it — of the run and of the parent — and the hook's own bound: an id
# past 64 characters whose every part has the shape (a pid of 50 digits).
STAMP474=${WT474%%Z-*}Z
HEX474=${WT474##*-}
for bad in 'Trace-Run: $(touch pwned-474)' "Trace-Run: $WT474 and more" "trace-run: $WT474" \
	"Run the suite.\\\\nTrace-Run: $WT474" "Trace-Run: ${WT474%-*}" \
	"Trace-Run: $STAMP474-12345678901234567890123456789012345678901234567890-$HEX474" \
	"Trace-Run: $WT474 ${OUT474%-*}" "Trace-Run: $WT474 $OUT474 $OUT474" \
	"Trace-Run: $WT474\\\\tFORGED tail"; do
	prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/bad-474.jsonl" "$bad"
	stop474 "$SCRATCH/bad-474.jsonl"
	[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$ROOT474" ] &&
		pass "a prompt opening '$bad' hands over nothing: today's resolution holds" ||
		fail "a prompt opening '$bad' carried run '$(str "$STOP" run)', want $ROOT474"
done
[ ! -e "$R474/pwned-474" ] && [ ! -e "$SCRATCH/pwned-474" ] &&
	pass "and no prompt line was ever executed: the command substitution touched nothing" ||
	fail "a prompt line was executed: pwned-474 exists"

# The parent rides on the same line, after one space: the run the spawner's
# own prompt handed it, which its run nests in (ticket #474: TRACE_RUN, with
# TRACE_PARENT). Held to the same shape; absent, the parent is empty.
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/parent-474.jsonl" "Trace-Run: $WT474 $OUT474\\\\nRun the suite."
stop474 "$SCRATCH/parent-474.jsonl"
[ "$(str "$STOP" run)" = "$WT474" ] && [ "$(str "$STOP" parent)" = "$OUT474" ] &&
	pass "a channel line naming a parent hands over the run with that parent" ||
	fail "agent.stop with a parent on the line: run '$(str "$STOP" run)' parent '$(str "$STOP" parent)', want $WT474 / $OUT474"
stop474 "$SCRATCH/parent-474.jsonl" TRACE_PARENT=kept-474
[ "$(str "$STOP" run)" = "$WT474" ] && [ "$(str "$STOP" parent)" = kept-474 ] &&
	pass "a TRACE_PARENT already in the hook's environment is kept beside the handed run" ||
	fail "agent.stop under TRACE_PARENT=kept-474: run '$(str "$STOP" run)' parent '$(str "$STOP" parent)'"
stop474 "$TR474/$SESSION/subagents/agent-$AGENT.jsonl" TRACE_PARENT=kept-474
[ "$(str "$STOP" run)" = "$WT474" ] && [ "$(str "$STOP" parent)" = kept-474 ] &&
	pass "and so it is when the line names no parent" ||
	fail "agent.stop under TRACE_PARENT=kept-474, no parent on the line: parent '$(str "$STOP" parent)'"

# M-3, review of PR #524: the read is bounded — the first user record's first
# 4096 bytes and no more — so a 200 KB prompt costs one bounded line, and a
# channel past the bound is no channel. Held by size, not by the clock.
PAD474=$(awk 'BEGIN { while (n++ < 5000) printf "x" }')
sed '/"type":"user"/s|"type":"user"|"type":"user","pad":"'"$PAD474"'"|' "$TR474/$SESSION/subagents/agent-$AGENT.jsonl" >"$SCRATCH/far-474.jsonl"
stop474 "$SCRATCH/far-474.jsonl"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$ROOT474" ] &&
	pass "a channel past the first 4096 bytes of the first user record is not read" ||
	fail "a channel 5000 bytes into the record was read: run '$(str "$STOP" run)', want $ROOT474"
# Built inside awk: one argument of 200 KB is past what exec will pass.
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/big-mark-474.jsonl" "Trace-Run: $WT474\\\\nBIG474"
awk 'BEGIN { big = "y"; while (length(big) < 200000) big = big big }
	!done && /"type":"user"/ { sub(/BIG474/, big); done = 1 } { print }' \
	"$SCRATCH/big-mark-474.jsonl" >"$SCRATCH/big-474.jsonl"
[ "$(sed -n '/"type":"user"/{p;q;}' "$SCRATCH/big-474.jsonl" | wc -c)" -gt 200000 ] &&
	pass "the fixture's first user record is past 200 KB" ||
	fail "the 200 KB fixture was not built"
stop474 "$SCRATCH/big-474.jsonl"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" run)" = "$WT474" ] &&
	pass "a 200 KB prompt still hands its run over from its first line" ||
	fail "a 200 KB prompt: exit $T_STATUS, run '$(str "$STOP" run)', want $WT474"

# L-12, review of PR #524: the first user record only — one past the first
# fifty lines is not read, and a later record's line never answers for a first
# that carried none — and the message's own content, never a nested one.
awk 'BEGIN { while (n++ < 50) print "{\"type\":\"system\",\"n\":" n "}" } { print }' \
	"$TR474/$SESSION/subagents/agent-$AGENT.jsonl" >"$SCRATCH/late-474.jsonl"
stop474 "$SCRATCH/late-474.jsonl"
[ "$(str "$STOP" run)" = "$ROOT474" ] &&
	pass "a first user record past the transcript's first fifty lines hands nothing over" ||
	fail "a user record on line 51 was read: run '$(str "$STOP" run)', want $ROOT474"
{ cat "$SCRATCH/sub.jsonl"; sed -n '/"type":"user"/{p;q;}' "$TR474/$SESSION/subagents/agent-$AGENT.jsonl"; } >"$SCRATCH/second-474.jsonl"
stop474 "$SCRATCH/second-474.jsonl"
[ "$(str "$STOP" run)" = "$ROOT474" ] &&
	pass "a later user record's Trace-Run line never answers for a first record without one" ||
	fail "a second user record was read: run '$(str "$STOP" run)', want $ROOT474"
sed '/"type":"user"/s|"type":"user"|"type":"user","toolUseResult":{"content":"Trace-Run: '"$WT474"'"}|' \
	"$SCRATCH/sub.jsonl" >"$SCRATCH/nested-474.jsonl"
stop474 "$SCRATCH/nested-474.jsonl"
[ "$(str "$STOP" run)" = "$ROOT474" ] &&
	pass "a nested content field naming a run is not the message's content, and hands nothing over" ||
	fail "a nested content field was read as the channel: run '$(str "$STOP" run)', want $ROOT474"

# L, review of PR #524: a prompt the agent harness writes as content blocks,
# not a string, carries the channel in its first text block.
sed '/"type":"user"/s|"content":"\[REDACTED text, [0-9]* chars\]"|"content":[{"type":"text","text":"Trace-Run: '"$WT474"'\\nRun it."}]|' \
	"$SCRATCH/sub.jsonl" >"$SCRATCH/blocks-474.jsonl"
stop474 "$SCRATCH/blocks-474.jsonl"
[ "$(str "$STOP" run)" = "$WT474" ] &&
	pass "a prompt written as content blocks hands its run over from the first text block" ||
	fail "a content-block prompt: run '$(str "$STOP" run)', want $WT474"

# end474 <session transcript> — the root's session-end hook, cwd the root.
end474() {
	set_key transcript_path "$1" <"$FIX/session-end.payload.json" |
		set_key cwd "$R474" >"$SCRATCH/end-474.json"
	_e4_before=$(events | grep -c '')
	t_exec sh -c 'cd "$1" && shift && exec env "$@"' _ "$R474" TRACE_DIR="$TDIR" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" sh "$H474/session-end.sh" <"$SCRATCH/end-474.json"
	END474=$(events | sed -n "$((_e4_before + 1)),\$p")
}
end474 "$TR474/$SESSION.jsonl"
_e4_end=$(printf '%s\n' "$END474" | grep -F '"kind":"session.end"')
_e4_use=$(printf '%s\n' "$END474" | grep -F '"kind":"session.usage"' | sed -n '1p')
[ "$T_STATUS" = 0 ] && [ "$(str "$_e4_end" run)" = "$WT474" ] &&
	pass "session.end carries the run its session's own prompt handed over" ||
	fail "session.end with the channel: exit $T_STATUS, run '$(str "$_e4_end" run)', want $WT474; stderr '$T_ERR'"
[ "$(str "$_e4_use" run)" = "$WT474" ] &&
	pass "and so does its session.usage" ||
	fail "session.usage with the channel carries run '$(str "$_e4_use" run)', want $WT474"
end474 "$TR474/plain-main.jsonl"
_e4_end=$(printf '%s\n' "$END474" | grep -F '"kind":"session.end"')
[ "$T_STATUS" = 0 ] && [ "$(str "$_e4_end" run)" = "$ROOT474" ] &&
	pass "with the channel empty, session.end carries the run the shared script resolves, as before" ||
	fail "session.end without the channel: run '$(str "$_e4_end" run)', want $ROOT474"
# M-4, review of PR #524: the denials the end sweeps are calls of an agent the
# marker does not name — the session's or any subagent's — so the run handed
# to the session is not theirs: they resolve as before, while the session's
# own usage and end beside them carry the handed run.
mkdir -p "$TDIR/claude-code/$SESSION.pending"
printf 'Bash\nls\n' >"$TDIR/claude-code/$SESSION.pending/toolu_474"
end474 "$TR474/$SESSION.jsonl"
_e4_end=$(printf '%s\n' "$END474" | grep -F '"kind":"session.end"')
_e4_den=$(printf '%s\n' "$END474" | grep -F '"kind":"tool.use"' | grep -F '"outcome":"denied"')
[ -n "$_e4_den" ] && [ "$(str "$_e4_den" run)" = "$ROOT474" ] && [ "$(str "$_e4_end" run)" = "$WT474" ] &&
	pass "a denial swept at the end does not carry the run handed to the session; the end beside it does" ||
	fail "the swept denial carries run '$(str "$_e4_den" run)' (want $ROOT474), session.end '$(str "$_e4_end" run)' (want $WT474): $_e4_den"

# tool474 <session transcript> [<agent id>] — the root's tool-post hook, cwd
# the root, tool capture on; the payload names the subagent when given one.
tool474() {
	sed -e "s|\"session_id\":\"[^\"]*\"|\"session_id\":\"$SESSION\"${2:+,\"agent_id\":\"$2\",\"agent_type\":\"general-purpose\"}|" \
		-e "s|\"transcript_path\":\"[^\"]*\"|\"transcript_path\":\"$1\"|" \
		-e "s|\"cwd\":\"[^\"]*\"|\"cwd\":\"$R474\"|" "$FIX/tool-post.payload.json" >"$SCRATCH/tool-474.json"
	_t4_before=$(ev_of tool.use | grep -c '')
	t_exec sh -c 'cd "$1" && shift && exec env "$@"' _ "$R474" TRACE_DIR="$TDIR" TRACE_TOOLS=1 \
		GIT_CEILING_DIRECTORIES="$SCRATCH" sh "$H474/tool-post.sh" <"$SCRATCH/tool-474.json"
	_t4_added=$(($(ev_of tool.use | grep -c '') - _t4_before))
	[ "$_t4_added" = 1 ] ||
		fail "a tool call for '$1' wrote $_t4_added tool.use events, want exactly 1"
	TOOL=$(ev_of tool.use | sed -n '$p')
}
if [ "$HAVE_NODE" = 1 ]; then
	# L-10, review of PR #524: the session's transcript carries a channel here,
	# so a fallback to it in place of the agent's own would show.
	tool474 "$TR474/$SESSION.jsonl" c9ff0000aa0000001
	[ "$T_STATUS" = 0 ] && [ "$(str "$TOOL" run)" = "$ROOT474" ] &&
		pass "a subagent's tool call with no transcript of its own to read resolves as before, never its session's" ||
		fail "tool.use, no subagent transcript: exit $T_STATUS, run '$(str "$TOOL" run)', want $ROOT474; stderr '$T_ERR'"
	tool474 "$TR474/$SESSION.jsonl" "$AGENT"
	[ "$T_STATUS" = 0 ] && [ "$(str "$TOOL" run)" = "$WT474" ] &&
		pass "a subagent's tool.use carries the run handed to that subagent, read from its own transcript" ||
		fail "tool.use for agent $AGENT: exit $T_STATUS, run '$(str "$TOOL" run)', want $WT474; stderr '$T_ERR'"
	# A second agent, handed nothing, beside the first: the legs stay
	# independent, and no fixture is overwritten under a later leg.
	AGENT2=b8ee6236aa8603f17
	cp "$SCRATCH/sub.jsonl" "$TR474/$SESSION/subagents/agent-$AGENT2.jsonl"
	tool474 "$TR474/$SESSION.jsonl" "$AGENT2"
	[ "$(str "$TOOL" run)" = "$ROOT474" ] &&
		pass "a subagent handed no run does not borrow its session's: the agent's transcript answers, not the session's" ||
		fail "tool.use for an agent with no channel carries run '$(str "$TOOL" run)', want $ROOT474"
	tool474 "$TR474/$SESSION.jsonl"
	[ "$(str "$TOOL" run)" = "$WT474" ] &&
		pass "the session's own tool.use carries the run its own prompt handed over" ||
		fail "tool.use for the session: run '$(str "$TOOL" run)', want $WT474"
	tool474 "$TR474/plain-main.jsonl"
	[ "$(str "$TOOL" run)" = "$ROOT474" ] &&
		pass "and with the channel empty, the session's tool.use resolves as before" ||
		fail "tool.use without the channel: run '$(str "$TOOL" run)', want $ROOT474"
	tool474 "$TR474/$SESSION.jsonl" '../../etc'
	[ "$T_STATUS" = 0 ] && [ "$(str "$TOOL" run)" = "$ROOT474" ] &&
		pass "an agent id outside the identifier class names no transcript" ||
		fail "tool.use with agent_id '../../etc': exit $T_STATUS, run '$(str "$TOOL" run)', want $ROOT474"
	# The reader refuses a newline in either new key, as it does in the others:
	# exit non-zero and no row, never a second row forged.
	for key474 in agent_id transcript_path; do
		printf '{"session_id":"%s","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"ls"},"tool_use_id":"toolu_474","tool_response":{"stdout":"x"},"%s":"a\\nsession b"}' \
			"$SESSION" "$key474" >"$SCRATCH/nl-474.json"
		mkdir -p "$SCRATCH/nl-dir-474"
		t_exec sh -c 'node "$1" "$2" <"$3"' probe "$TOOLREADER" "$SCRATCH/nl-dir-474" "$SCRATCH/nl-474.json"
		[ "$T_STATUS" != 0 ] && [ -z "$T_OUT" ] && case $T_ERR in *"'$key474'"*newline*) true ;; *) false ;; esac &&
			pass "the tool payload reader refuses a newline in $key474, naming it, with no row" ||
			fail "a newline in $key474: status $T_STATUS, stdout '$T_OUT'"
	done
else
	skip "the tool-post legs need node, which is not on PATH"
fi

# H-2, review of PR #524: every branch of hook_agent_transcript, one leg each.
# at474 <session transcript> [<agent id>] — its answer and status.
at474() {
	t_exec sh -c '. "$0"; hook_agent_transcript "$@"' "$HOOKS/hook.lib.sh" "$@"
}
at474 ''
[ "$T_STATUS" = 1 ] && [ -z "$T_OUT" ] &&
	pass "no session transcript named: no transcript at all, not an empty one answered as found" ||
	fail "an empty session transcript: status $T_STATUS, '$T_OUT'"
at474 "$TR474/$SESSION.jsonl"
[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$TR474/$SESSION.jsonl" ] &&
	pass "no agent named: the session's own transcript" ||
	fail "no agent: status $T_STATUS, '$T_OUT'"
at474 "$TR474/$SESSION.jsonl" '../x'
[ "$T_STATUS" = 1 ] && [ -z "$T_OUT" ] &&
	pass "an agent id outside the identifier class: no transcript" ||
	fail "agent '../x': status $T_STATUS, '$T_OUT'"
at474 "$TR474/$SESSION/subagents/agent-$AGENT.jsonl" "$AGENT"
[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$TR474/$SESSION/subagents/agent-$AGENT.jsonl" ] &&
	pass "a payload already naming the agent's own transcript is taken as given" ||
	fail "the agent's own file: status $T_STATUS, '$T_OUT'"
at474 "$TR474/$SESSION.log" "$AGENT"
[ "$T_STATUS" = 1 ] && [ -z "$T_OUT" ] &&
	pass "a session transcript that is not a .jsonl names no subagent directory" ||
	fail "a .log session transcript: status $T_STATUS, '$T_OUT'"
at474 "$TR474/$SESSION.jsonl" "$AGENT"
[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$TR474/$SESSION/subagents/agent-$AGENT.jsonl" ] &&
	pass "an agent named: its transcript under the session transcript's own stem, subagents/" ||
	fail "agent $AGENT: status $T_STATUS, '$T_OUT'"
for h474 in subagent-stop session-end tool-post; do
	_r4=$(grep -F "| \`hooks/$h474.sh\` |" "$KIT/adapters/claude-code/README.md")
	case $_r4 in *"Trace-Run: <run id>"*"#474"*) pass "the README row for $h474.sh names the run handed over at spawn" ;;
	*) fail "the README row for $h474.sh does not name the Trace-Run line (#474)" ;; esac
done

# ---------------------------------------------------------------------------
banner "48. A run that ends on a turn-ending tool is final, and a later stop reads only what is new (#565)"
# ---------------------------------------------------------------------------
# Retro finding (question 5, retro-20261006T080718Z): after #479 tripled the
# wait to 3000 ms, 59 % of stops still gave up on a user line aged about the
# wait. The diagnosis, from the transcripts on the capturing machine (ADR-0008,
# the #565 amendment): 222 of the 257 give-ups ended, as they stood at the
# stop, on the tool_result of a SubagentHandback call — a user line carrying
# "toolEndsTurn":true, after an assistant tool_use line whose stop_reason is
# null. The run ends THERE: no assistant line follows, ever, so no bound is
# long enough. The fixture is one of them, redacted (the fixtures README's
# sixth capture). And 128 of 301 agents stopped more than once — an end_turn,
# then a handback — so the second stop must read past the first one's anchor,
# or finding the handback would count the first stop's messages twice.
HB="$FIX/handback-subagent-transcript.redacted.jsonl"
[ "$(sed -n '$p' "$HB" | grep -c '"type":"user".*"toolEndsTurn":true')" = 1 ] &&
	[ "$(sed -n '18p' "$HB" | grep -c '"name":"SubagentHandback".*"stop_reason":null')" = 1 ] &&
	[ "$(grep -c '"type":"assistant"' "$HB")" = 4 ] &&
	pass "premise: the fixture ends on a handback's result, after a tool_use line with stop_reason null" ||
	fail "premise: the handback fixture no longer has the observed shape"

if [ "$HAVE_NODE" = 1 ]; then
	# THE OBSERVED SHAPE IS FINAL AT ONCE — no wait spent, every message read.
	new_trace
	stop_on "$HB"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
	H=$(ev_of agent.stop | sed -n '1p')
	[ "$T_STATUS" = 0 ] && [ "$(str "$H" outcome)" != fail ] &&
		[ "$(num "$H" tok_in)/$(num "$H" tok_out)/$(num "$H" tok_cache_w)/$(num "$H" tok_cache_r)" = 20/301/10929/10582 ] &&
		[ "$(str "$H" msgs)" = 2 ] &&
		pass "a transcript ending on a turn-ending tool's result reads as final, both messages counted" ||
		fail "the handback-ended transcript was not read as final: exit $T_STATUS, event $H"
	[ "$(str "$H" waited_ms)" = 0 ] && [ "$NAPS" = 0 ] &&
		pass "and it is final before the first nap (waited_ms 0)" ||
		fail "the handback-ended stop waited: $NAPS naps, waited_ms '$(str "$H" waited_ms)'"
	[ "$(str "$H" final)" = tool ] &&
		pass "and data.final=tool says the run ended on a tool, whose last usage block is the streamed one" ||
		fail "the handback-ended stop does not say data.final=tool: $H"

	# AN END_TURN SAYS SO TOO, so a retro can split the two.
	head -n 14 "$HB" >"$SCRATCH/hb-head-565.jsonl"
	new_trace
	stop_on "$SCRATCH/hb-head-565.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
	H=$(ev_of agent.stop | sed -n '1p')
	[ "$(str "$H" final)" = message ] && [ "$(num "$H" tok_out)" = 299 ] &&
		pass "a transcript ending on an end_turn reads as final with data.final=message" ||
		fail "the end_turn stop: event $H"

	# A SECOND STOP OF THE SAME AGENT READS PAST THE FIRST ONE'S ANCHOR. Same
	# trace: the end_turn stop above, then the handback stop — which counts the
	# handback's message alone, never the end_turn's again.
	stop_on "$HB"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
	H2=$(ev_of agent.stop | sed -n '2p')
	[ "$(num "$H2" tok_in)/$(num "$H2" tok_out)/$(num "$H2" tok_cache_w)/$(num "$H2" tok_cache_r)" = 10/2/347/10582 ] &&
		[ "$(str "$H2" msgs)" = 1 ] && [ "$(str "$H2" last_msg)" = msg_011CfknNNwj5Qd2EqtwG3CgZ ] &&
		pass "the agent's second stop counts only the message after its first stop's anchor" ||
		fail "the second stop double-counted or failed: $H2"
	[ "$(sum_tok tok_out agent.stop)" = 301 ] &&
		pass "and the agent's two stops sum to the whole transcript (tok_out 301)" ||
		fail "the agent's stops sum to tok_out '$(sum_tok tok_out agent.stop)', not 301"
	# A third stop with nothing new carries the anchor forward and counts nothing.
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
	H3=$(ev_of agent.stop | sed -n '3p')
	[ "$(str "$H3" outcome)" != fail ] && [ -z "$(num "$H3" tok_out)" ] && [ "$(str "$H3" msgs)" = 0 ] &&
		pass "a stop with nothing new since the last one records nothing new, not a failure" ||
		fail "the nothing-new stop: $H3"
	# Another agent's anchor is never this one's: the same transcript under
	# another agent id counts everything.
	sed 's/"agent_id": "[^"]*"/"agent_id": "a0ther565agent00"/' "$SCRATCH/stop-308.json" >"$SCRATCH/stop-other-565.json"
	t_exec env TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300 sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/stop-other-565.json"
	H4=$(ev_of agent.stop | grep -F '"subject":"agent:a0ther565agent00"' | sed -n '1p')
	[ "$(num "$H4" tok_out)" = 301 ] &&
		pass "another agent's anchors never shorten this agent's read" ||
		fail "another agent's stop read '$(num "$H4" tok_out)', not 301: $H4"

	# A STOP THAT GAVE UP LEAVES NO ANCHOR, so the next one counts it all: the
	# first stop sees the end_turn and the prompt after it, never final; the
	# second sees the handback and counts both messages.
	head -n 16 "$HB" >"$SCRATCH/hb-meta-565.jsonl"
	new_trace
	stop_on "$SCRATCH/hb-meta-565.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=50
	stop_on "$HB"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
	G1=$(ev_of agent.stop | sed -n '1p')
	G2=$(ev_of agent.stop | sed -n '2p')
	[ "$(str "$G1" outcome)" = fail ] && [ "$(num "$G2" tok_out)" = 301 ] &&
		pass "after a stop that gave up, the next stop counts every message — nothing lost" ||
		fail "after a give-up: first $G1, second $G2"

	# WHAT IS NOT FINAL STAYS NOT FINAL. A turn-ending result followed by the
	# prompt that resumed the agent; a result whose flag is false; and a result
	# whose TEXT quotes the key, escaped, with the real key gone.
	{ cat "$HB"; sed -n '16p' "$HB"; } >"$SCRATCH/hb-resumed-565.jsonl"
	final "a turn-ending result followed by the prompt that resumed the agent" "$SCRATCH/hb-resumed-565.jsonl" not
	sed '$s/"toolEndsTurn":true/"toolEndsTurn":false/' "$HB" >"$SCRATCH/hb-false-565.jsonl"
	final "a tool result whose toolEndsTurn is false" "$SCRATCH/hb-false-565.jsonl" not
	sed '$s/"toolEndsTurn":true,//; $s/"content":"\[REDACTED content/"content":"\\"toolEndsTurn\\":true [REDACTED content/' \
		"$HB" >"$SCRATCH/hb-quoted-565.jsonl"
	grep -q '\\"toolEndsTurn\\":true' "$SCRATCH/hb-quoted-565.jsonl" &&
		final "a tool result whose text quotes the key, escaped" "$SCRATCH/hb-quoted-565.jsonl" not ||
		fail "the quoted-key fixture was not built"
	sed 's/"toolEndsTurn":true/"toolEndsTurn" : true/' "$HB" >"$SCRATCH/hb-spaced-565.jsonl"
	final "a turn-ending result serialised with spaces around the colon" "$SCRATCH/hb-spaced-565.jsonl" final

	# THE NO-WAIT PATH READS THE SAME WAY (M-3, review of PR #606): with no
	# bound the hook reads at once, and still says how the run ended and
	# still reads past the agent's own anchor.
	new_trace
	stop_on "$SCRATCH/hb-head-565.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=
	stop_on "$HB"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=
	N1=$(ev_of agent.stop | sed -n '1p')
	N2=$(ev_of agent.stop | sed -n '2p')
	[ "$(str "$N1" final)" = message ] && [ "$(str "$N2" final)" = tool ] && [ -z "$(str "$N2" waited_ms)" ] &&
		[ "$(num "$N2" tok_out)" = 2 ] && [ "$(str "$N2" msgs)" = 1 ] &&
		pass "with no wait bound a stop still records data.final and reads past the agent's anchor" ||
		fail "the no-wait path: first $N1, second $N2"
	# Read at once, a transcript that has not ended is priced without the key:
	# data.final is said only of a run that ended.
	new_trace
	stop_on "$SCRATCH/hb-meta-565.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=
	N3=$(ev_of agent.stop | sed -n '1p')
	[ -n "$(num "$N3" tok_out)" ] && [ -z "$(str "$N3" final)" ] &&
		pass "with no wait bound a run that has not ended carries no data.final" ||
		fail "the no-wait read of an unended run: $N3"

	# NO USABLE AGENT ID, NO ANCHOR (M-4): a payload whose agent id is empty
	# or outside the identifier class names no subject to read anchors from,
	# so each stop reads the whole file — never another agent's anchors.
	for bad565 in '' '../x'; do
		new_trace
		stop_on "$SCRATCH/hb-head-565.jsonl"
		sed 's|"agent_id": "[^"]*"|"agent_id": "'"$bad565"'"|' "$SCRATCH/stop-308.json" >"$SCRATCH/stop-bad-565.json"
		t_exec env TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300 sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/stop-bad-565.json"
		stop_on "$HB"
		sed 's|"agent_id": "[^"]*"|"agent_id": "'"$bad565"'"|' "$SCRATCH/stop-308.json" >"$SCRATCH/stop-bad-565.json"
		t_exec env TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300 sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/stop-bad-565.json"
		B2=$(ev_of agent.stop | sed -n '2p')
		[ "$T_STATUS" = 0 ] && [ "$(num "$B2" tok_out)" = 301 ] &&
			pass "an agent id of '$bad565' reads no anchor: the second stop counts the whole file" ||
			fail "an agent id of '$bad565': status $T_STATUS, second stop $B2"
	done

	# A STALE ANCHOR IS A NAMED FAILURE, NEVER A RE-COUNT (M-5): an earlier
	# event of this agent naming a message the transcript does not hold is
	# refused by the extractor as drift — no tokens. One whose value is not an
	# identifier at all never reaches the command line as --after.
	for anchor565 in msg_011CfknNOTHERE000000000 'msg x;y'; do
		new_trace
		(cd "$KIT" && TRACE_DIR="$TDIR" sh scripts/trace.sh emit kind=agent.stop subject="agent:$AGENT" \
			model=claude-haiku-4-5-20251001 tok_in=1 tok_out=1 tok_cache_w=0 tok_cache_r=0 \
			data.msgs=1 data.last_msg="$anchor565" reason='a seeded earlier stop') >/dev/null 2>&1
		stop_on "$HB"
		timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
		A2=$(ev_of agent.stop | sed -n '2p')
		[ "$T_STATUS" = 0 ] && [ -n "$A2" ] && [ "$(str "$A2" outcome)" = fail ] && [ -z "$(num "$A2" tok_out)" ] &&
			pass "an earlier anchor of '$anchor565' the transcript does not hold is a failure, no tokens" ||
			fail "an anchor of '$anchor565': status $T_STATUS, event $A2, stderr $T_ERR"
	done
else
	skip "the handback legs read tokens with the extractor, which needs node"
fi

# ---------------------------------------------------------------------------
banner "49. A message whose line was written mid-stream carries a snapshot, and the event says tok_out is a lower bound (#608)"
# ---------------------------------------------------------------------------
# Finding from #606's diagnosis, confirmed for #608 (ADR-0008, the #608
# amendment): a SUBAGENT transcript writes each assistant line as its content
# block closes, before the response's closing usage arrives, and nothing
# rewrites it — so a message whose last line says stop_reason null carries an
# output_tokens snapshot, not the closing count. No later line for the id, no
# usage-only record and no other field carries the closing count: 4,988 of
# 5,585 messages in 221 subagent transcripts on CLI 2.1.287 ended so, none of
# them ever moved. The fixture is the smallest 2.1.287 subagent run that mixes
# both shapes (the fixtures README's seventh capture). The extractor cannot
# read a count the file does not hold, so it says how many messages it
# counted from a snapshot, and the event carries data.out_snapshot.
SNAP="$FIX/snapshot-subagent-transcript.redacted.jsonl"
SNAP_LAST=msg_011CfkimJPYvGZQsVMkfRS3G
SNAP_MODEL=claude-sonnet-5-5
[ "$(grep -c '' "$SNAP")" = 57 ] && [ "$(grep -c '"version":"2.1.287"' "$SNAP")" = 57 ] &&
	[ "$(grep -c '"role":"assistant".*"stop_reason":null' "$SNAP")" = 12 ] &&
	[ "$(sed -n '42p' "$SNAP" | grep -c '"name":"Write","input":"\[REDACTED input, 1408 chars\]".*"stop_reason":null.*"output_tokens":3,')" = 1 ] &&
	[ "$(sed -n '$p' "$SNAP" | grep -c '"stop_reason":"end_turn"')" = 1 ] &&
	pass "premise: a 2.1.287 subagent run whose tool turns were written mid-stream — a 1408-char Write at output_tokens 3" ||
	fail "premise: the snapshot fixture no longer has the observed shape"

if [ "$HAVE_NODE" = 1 ]; then
	# THE EXTRACTOR: the row says how many of its messages are snapshots — an
	# eighth field, present only when there is one.
	t_exec node "$EXTRACTOR" "$SNAP"
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$SNAP_MODEL 26 624 52403 616704 12 $SNAP_LAST 8" ] &&
		pass "the extractor's row counts 8 of its 12 messages as streamed snapshots" ||
		fail "the snapshot fixture's row is '$T_OUT' (status $T_STATUS: $T_ERR)"
	# A message is a snapshot by its LAST line: a thinking line's null that a
	# later line of the same id closes is no snapshot (#343's shape).
	t_exec node "$EXTRACTOR" "$TSUB"
	[ "$T_OUT" = "$TMODEL 18 158 15600 13892 2 msg_011CfZXycwXfJKUZUXVPyGsv" ] &&
		pass "a null on a superseded line, closed by the id's last line, is no snapshot" ||
		fail "the two-block transcript's row is '$T_OUT'"
	# Under an anchor, only the fresh messages are counted, snapshots included.
	t_exec node "$EXTRACTOR" --after msg_011Cfkidudtc7txQaZQe5qZY "$SNAP"
	[ "$T_OUT" = "$SNAP_MODEL 8 300 4977 191539 3 $SNAP_LAST 1" ] &&
		pass "after an anchor the snapshot count is the fresh messages' own" ||
		fail "the anchored read is '$T_OUT'"

	# THE HOOK: the agent.stop event carries data.out_snapshot beside tok_out.
	new_trace
	stop_on "$SNAP"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
	P=$(ev_of agent.stop | sed -n '1p')
	[ "$T_STATUS" = 0 ] && [ "$(num "$P" tok_out)" = 624 ] && [ "$(str "$P" out_snapshot)" = 8 ] &&
		pass "the subagent-stop event says 8 messages' output is a snapshot: tok_out 624 is a lower bound" ||
		fail "the snapshot stop: exit $T_STATUS, event $P"
	# A run whose every message closed says nothing of the kind.
	new_trace
	stop_on "$TSUB"
	timed TRACE_DIR="$TDIR" TRACE_AGENT_WAIT_MS=300
	P=$(ev_of agent.stop | sed -n '1p')
	[ -n "$(num "$P" tok_out)" ] && [ -z "$(str "$P" out_snapshot)" ] &&
		pass "a run whose every message closed carries no data.out_snapshot" ||
		fail "the closed run's event: $P"

	# THE GAP ABSORBS THE SHORTFALL. The rollup counts each response's closing
	# count, so a subagent snapshot's shortfall lands in the compaction gap: the
	# gap row says how many snapshot messages it was judged against. Built from
	# #407's subagent case with the subagent's last line turned mid-stream.
	mkdir -p "$SCRATCH/compacted-snap-608/subagents"
	sed '$s/"stop_reason":"end_turn"/"stop_reason":null/' "$FIX/thinking-subagent-transcript.redacted.jsonl" \
		>"$SCRATCH/compacted-snap-608/subagents/agent-a1.jsonl"
	cp "$SCRATCH/compacted-sub-407.jsonl" "$SCRATCH/compacted-snap-608.jsonl"
	t_exec node "$EXTRACTOR" --rollup "$SCRATCH/compacted-snap-608.jsonl" </dev/null
	[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sed -n '$p')" = "$CGAP 1" ] &&
		pass "a gap judged against a subagent snapshot says so: its tok_out holds that shortfall" ||
		fail "the gap beside a snapshot: status $T_STATUS, '$T_OUT' ($T_ERR)"
	new_trace
	set_key transcript_path "$SCRATCH/compacted-snap-608.jsonl" <"$FIX/session-end.payload.json" |
		set_key session_id "$RSESSION" >"$SCRATCH/end-snap-608.json"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-snap-608.json"
	G=$(ev_of session.usage | grep -F '"via":"rollup"' | sed -n '1p')
	[ "$(str "$G" out_snapshot)" = 1 ] && [ "$(str "$G" reason)" = compaction ] &&
		pass "and the session-end hook records it on the gap event as data.out_snapshot" ||
		fail "the gap event beside a snapshot: $G"
else
	skip "the snapshot legs read tokens with the extractor, which needs node"
fi

# ---------------------------------------------------------------------------
banner "50. The spawn's attribution rides on the prompt's second line (#583)"
# ---------------------------------------------------------------------------
# Under the Trace-Run first line, a spawn prompt's SECOND line,
# `Trace-Spawn: tier=<tier> domain=<domain|none> skill=<skill> ticket=<#N|none>`,
# names what the spawn served; the subagent-stop hook writes it into the
# trace's tier, domain and skill columns and relates the ticket. Read in the
# same bounded read that finds the run, held to an exact shape, never executed.
# A stop with no such line, or one that does not match exactly, is tier
# `unattributed` — a row the summary shows, never one it drops.
new_trace
SP583="Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=content skill=implement ticket=#583\\\\nBuild it."
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/spawn-583.jsonl" "$SP583"
stop474 "$SCRATCH/spawn-583.jsonl"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" tier)" = implementer ] && [ "$(str "$STOP" domain)" = content ] &&
	[ "$(str "$STOP" skill)" = implement ] && [ "$(str "$STOP" run)" = "$WT474" ] &&
	pass "agent.stop carries the tier, domain and skill its spawn prompt's second line named, beside the handed run" ||
	fail "agent.stop with a Trace-Spawn line: exit $T_STATUS, '$STOP', stderr '$T_ERR'"
case " $(str "$STOP" related) " in
*" ticket:#583 "*) case " $(str "$STOP" related) " in *" session:$SESSION "*) pass "the ticket is a related subject, beside the session" ;;
	*) fail "the session left related: '$(str "$STOP" related)'" ;; esac ;;
*) fail "agent.stop's related is '$(str "$STOP" related)', want ticket:#583 among it" ;;
esac
EXP583=$(env TRACE_DIR="$TDIR" sh "$TRACE" export --csv 2>/dev/null | sed -n '1p;$p')
case $EXP583 in *tier*domain*implementer*content*) pass "export carries the tier and domain columns the line filled" ;;
*) fail "export did not carry the attribution: '$EXP583'" ;; esac
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/spawn-583n.jsonl" "Trace-Run: $WT474\\\\nTrace-Spawn: tier=reviewer domain=none skill=review-pr ticket=none\\\\nReview it."
stop474 "$SCRATCH/spawn-583n.jsonl"
[ "$(str "$STOP" tier)" = reviewer ] && [ -z "$(str "$STOP" domain)" ] && [ "$(str "$STOP" skill)" = review-pr ] &&
	[ "$(str "$STOP" related)" = "session:$SESSION" ] &&
	pass "domain=none and ticket=none leave the domain absent and relate no ticket" ||
	fail "a none/none line: '$STOP'"
# The read is the run channel's own: a TRACE_RUN in the environment does not
# skip it, a line past the first 4096 bytes is not read, and a transcript that
# cannot be read is unattributed beside its failure (review of PR #600).
stop474 "$SCRATCH/spawn-583.jsonl" TRACE_RUN=from-the-env-583
[ "$(str "$STOP" run)" = from-the-env-583 ] && [ "$(str "$STOP" tier)" = implementer ] &&
	pass "a TRACE_RUN in the environment wins the run and the Trace-Spawn line is still read" ||
	fail "under TRACE_RUN: run '$(str "$STOP" run)' tier '$(str "$STOP" tier)'"
sed '/"type":"user"/s|"type":"user"|"type":"user","pad":"'"$PAD474"'"|' "$SCRATCH/spawn-583.jsonl" >"$SCRATCH/far-583.jsonl"
stop474 "$SCRATCH/far-583.jsonl"
[ "$(str "$STOP" tier)" = unattributed ] &&
	pass "a Trace-Spawn line past the first 4096 bytes of the first user record is not read" ||
	fail "a Trace-Spawn line 5000 bytes in gave tier '$(str "$STOP" tier)'"
mkdir -p "$SCRATCH/dir-583.jsonl"
stop474 "$SCRATCH/dir-583.jsonl"
[ "$(str "$STOP" outcome)" = fail ] && [ "$(str "$STOP" tier)" = unattributed ] &&
	pass "a transcript that cannot be read as a file is unattributed, beside its failure" ||
	fail "an unreadable transcript: outcome '$(str "$STOP" outcome)' tier '$(str "$STOP" tier)'"
# Not an exact match: no attribution, tier unattributed.
for bad583 in "Trace-Run: $WT474\\\\nBuild it." \
	"Trace-Run: $WT474\\\\nBuild it.\\\\nTrace-Spawn: tier=implementer domain=content skill=implement ticket=#583" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=content skill=implement ticket=#583 extra=1" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=content skill=implement\\\\tticket=#583" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=content skill=implement ticket=#583\\\\tx" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer  domain=content skill=implement ticket=#583" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: domain=content tier=implementer skill=implement ticket=#583" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: tier=wizard domain=content skill=implement ticket=#583" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=Content skill=implement ticket=#583" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=content skill=\$(touch pwned-583) ticket=#583" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=content skill=implement ticket=583" \
	"Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=content skill=implement ticket=#0583" \
	"Trace-Run: not-a-run\\\\nTrace-Spawn: tier=implementer domain=content skill=implement ticket=#583"; do
	prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/bad-583.jsonl" "$bad583"
	stop474 "$SCRATCH/bad-583.jsonl"
	[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" tier)" = unattributed ] && [ -z "$(str "$STOP" domain)" ] &&
		[ -z "$(str "$STOP" skill)" ] && [ "$(str "$STOP" related)" = "session:$SESSION" ] &&
		pass "a prompt '$bad583' attributes nothing: tier unattributed" ||
		fail "a prompt '$bad583' gave tier '$(str "$STOP" tier)' domain '$(str "$STOP" domain)' skill '$(str "$STOP" skill)' related '$(str "$STOP" related)'"
done
[ ! -e "$R474/pwned-583" ] && [ ! -e "$SCRATCH/pwned-583" ] &&
	pass "and no Trace-Spawn value was ever executed" || fail "a Trace-Spawn value was executed: pwned-583 exists"
# The summary prices each tier, and shows the unattributed row.
if [ "$HAVE_NODE" = 1 ]; then
	P583="$SCRATCH/policy-583.sh"
	{ printf "TRACE_DIR='%s'\n" "$TDIR"; printf "TRACE_PRICE_CLAUDE_FABLE_5_1='3,15,3.75,0.30'\n"; } >"$P583"
	t_exec env TRACE_CONFIG="$P583" TRACE_QUIET=1 sh "$TRACE" summary --by tier
	ROW583=$(printf '%s\n' "$T_OUT" | awk '$1 == "implementer" { print $2, $7 }')
	UN583=$(printf '%s\n' "$T_OUT" | awk '$1 == "unattributed" { print $2, $7 }')
	case $ROW583 in "2 "[0-9]*.[0-9]*) pass "summary --by tier prices the attributed stop under its tier ($ROW583)" ;;
	*) fail "summary --by tier implementer row '$ROW583'; stdout '$T_OUT'" ;; esac
	case $UN583 in "15 "[0-9]*.[0-9]*) pass "and shows the unattributed row, priced ($UN583)" ;;
	*) fail "summary --by tier unattributed row '$UN583'; stdout '$T_OUT'" ;; esac
	t_exec env TRACE_CONFIG="$P583" TRACE_QUIET=1 sh "$TRACE" summary --by domain
	case $(printf '%s\n' "$T_OUT" | awk '$1 == "content" { print $2 }') in 2) pass "summary --by domain groups the stop under its domain" ;;
	*) fail "summary --by domain: '$T_OUT'" ;; esac
else
	skip "summary --by tier pricing (node is not on PATH, so no stop carried tokens)"
fi
case $(grep -F "| \`hooks/subagent-stop.sh\` |" "$KIT/adapters/claude-code/README.md") in
*"Trace-Spawn: tier=<tier>"*"#583"*) pass "the README row for subagent-stop.sh names the Trace-Spawn line (#583)" ;;
*) fail "the README row for subagent-stop.sh does not name the Trace-Spawn line (#583)" ;; esac

# A prompt that OPENS with the Trace-Spawn line, no Trace-Run above it, is the
# spawn of a session with no run open (#627): it is attributed all the same.
new_trace
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/spawn-627.jsonl" "Trace-Spawn: tier=implementer domain=content skill=implement ticket=#627\\\\nBuild it."
stop474 "$SCRATCH/spawn-627.jsonl"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" tier)" = implementer ] && [ "$(str "$STOP" skill)" = implement ] &&
	pass "a prompt opening with the Trace-Spawn line, no run handed, is attributed (#627)" ||
	fail "a Trace-Spawn first line: exit $T_STATUS, '$STOP'"

# A factory ticket id rides the line as an issue number does (runtime/R240,
# #964): `ticket=T-07` relates the stop to `ticket:T-07`, under a trace policy
# that pairs `ticket` with the factory's `T` prefix (ADR-0040). A spelling
# that is not the canonical id — `T-7`, `T-007` — is no line: unattributed.
new_trace
P964="$SCRATCH/policy-964.sh"
printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='ticket'\nTRACE_FACTORY_IDS='ticket=T'\n" "$TDIR" >"$P964"
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/spawn-964.jsonl" "Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=none skill=implement ticket=T-07\\\\nBuild it."
stop474 "$SCRATCH/spawn-964.jsonl" TRACE_CONFIG="$P964"
[ "$T_STATUS" = 0 ] && [ "$(str "$STOP" tier)" = implementer ] &&
	pass "a Trace-Spawn line naming ticket=T-07 attributes the stop" ||
	fail "a ticket=T-07 line: exit $T_STATUS, '$STOP', stderr '$T_ERR'"
case " $(str "$STOP" related) " in
*" ticket:T-07 "*) pass "…and relates it to ticket:T-07, as ticket=#N relates ticket:#N" ;;
*) fail "a ticket=T-07 stop's related is '$(str "$STOP" related)', want ticket:T-07 among it" ;;
esac
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/spawn-964n.jsonl" "Trace-Spawn: tier=implementer domain=none skill=implement ticket=T-07\\\\nBuild it."
stop474 "$SCRATCH/spawn-964n.jsonl" TRACE_CONFIG="$P964"
[ "$T_STATUS" = 0 ] && [ "$(data_of "$STOP" ticket)" = T-07 ] &&
	pass "with no run handed, a factory id is the stop's data.ticket, as #N is" ||
	fail "a ticket=T-07 stop with no run carries no data.ticket T-07: '$STOP'"
for bad964 in T-7 T-007 T-07x t-07 'T-'; do
	prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/bad-964.jsonl" "Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=none skill=implement ticket=$bad964\\\\nBuild it."
	stop474 "$SCRATCH/bad-964.jsonl" TRACE_CONFIG="$P964"
	[ "$(str "$STOP" tier)" = unattributed ] && [ "$(str "$STOP" related)" = "session:$SESSION" ] &&
		pass "a line naming ticket=$bad964 attributes nothing: not a canonical factory id" ||
		fail "a ticket=$bad964 line gave tier '$(str "$STOP" tier)' related '$(str "$STOP" related)'"
done

# ---------------------------------------------------------------------------
banner "51. A spawn whose prompt carries no well-formed Trace-Spawn line is refused (#627)"
# ---------------------------------------------------------------------------
# After #615, 43 of 108 subagent stops were still unattributed: a spawn made
# outside the chain's spawn sites carried no Trace-Spawn line and nothing made
# it. spawn-guard.sh, on PreToolUse for the agent harness's spawn tool, refuses
# — exit 2, the wanted line named on stderr — a spawn whose prompt does not
# carry the line where the stop hook reads it: the second line under a
# well-formed Trace-Run first line, or the first line when no run is handed.
# Tracing off, it never blocks: there is no trace to attribute a stop in.
SGUARD="$HOOKS/spawn-guard.sh"
SG_RUN=20261008T120000Z-123-0123abcd
SG_LINE='Trace-Spawn: tier=implementer domain=none skill=implement ticket=#627'
# sg_payload <tool> <prompt as JSON-string text> — a compact PreToolUse payload,
# its agent type $SG_TYPE (general-purpose when unset; no key at all when set
# empty, the agent harness's default type).
sg_payload() {
	_sgp_type=${SG_TYPE-general-purpose}
	[ -n "$_sgp_type" ] && _sgp_type=",\"subagent_type\":\"$_sgp_type\""
	printf '{"session_id":"%s","transcript_path":"/nowhere.jsonl","cwd":"/tmp/x","permission_mode":"default","hook_event_name":"PreToolUse","tool_name":"%s","tool_input":{"description":"d","prompt":"%s"%s},"tool_use_id":"%s"}' \
		"$TSESSION" "$1" "$2" "$_sgp_type" "$TUSE"
}
# sg <tool> <prompt> [env…] — run the hook on that payload, tracing on.
sg() {
	_sg_tool=$1
	_sg_p=$2
	shift 2
	sg_payload "$_sg_tool" "$_sg_p" >"$SCRATCH/sg-627.json"
	t_exec env TRACE_DIR="$TDIR" "$@" sh "$SGUARD" <"$SCRATCH/sg-627.json"
}
if [ -f "$SGUARD" ]; then
	expect_exit 0 "adapters/claude-code/hooks/spawn-guard.sh parses under sh -n" -- sh -n "$SGUARD"
else
	fail "adapters/claude-code/hooks/spawn-guard.sh does not exist"
fi

# Missing: refused, the wanted line named, one note recorded.
new_trace
sg Agent 'Review PR 12.'
[ "$T_STATUS" = 2 ] && pass "a spawn whose prompt has no Trace-Spawn line is refused with exit 2" ||
	fail "a spawn with no Trace-Spawn line exited $T_STATUS, not 2: $T_ERR"
case $T_ERR in spawn-guard:*'Trace-Spawn: tier=<'*'domain=<'*'skill=<'*'ticket=<'*) pass "and stderr names the rule and the line it wants" ;;
*) fail "stderr does not name the rule and the wanted line: $T_ERR" ;; esac
[ -z "$T_OUT" ] && pass "and says nothing on stdout" || fail "the spawn guard printed on stdout: $T_OUT"
SGN=$(ev_of note | sed -n '1p')
[ "$(events | grep -c '')" = 1 ] && [ "$(str "$SGN" outcome)" = denied ] && [ "$(str "$SGN" rule)" = spawn-guard ] &&
	[ "$(str "$SGN" subject)" = "session:$TSESSION" ] && [ "$(str "$SGN" tool_use_id)" = "$TUSE" ] &&
	pass "the refusal is one note, outcome=denied on the session, naming the rule and the call" ||
	fail "the refusal's record: $(events)"

# Malformed, in each shape the stop hook would read as unattributed: refused.
for bad627 in \
	'Trace-Spawn: tier=wizard domain=none skill=implement ticket=#627\nGo.' \
	'Trace-Spawn: tier=implementer domain=none skill=implement\nGo.' \
	'Trace-Spawn: tier=implementer domain=none skill=implement ticket=#627 extra=1' \
	'Trace-Spawn: domain=none tier=implementer skill=implement ticket=#627' \
	'Trace-Spawn: tier=implementer domain=none skill=$(touch pwned-627) ticket=#627' \
	'Trace-Spawn: tier=implementer domain=none skill=implement ticket=627' \
	'Trace-Spawn: tier=implementer domain=none skill=implement ticket=T-7' \
	'Trace-Spawn: tier=implementer domain=none skill=implement ticket=T-007' \
	'Trace-Spawn: tier=implementer domain=none skill=implement ticket=T-07x' \
	"Trace-Run: $SG_RUN\\nGo.\\n$SG_LINE" \
	"Trace-Run: not-a-run\\n$SG_LINE" \
	"Go.\\n$SG_LINE" \
	" $SG_LINE"; do
	new_trace
	sg Agent "$bad627"
	[ "$T_STATUS" = 2 ] && pass "a prompt '$bad627' is refused" ||
		fail "a prompt '$bad627' exited $T_STATUS, not 2"
done
[ ! -e "$SCRATCH/pwned-627" ] && [ ! -e "$KIT/pwned-627" ] &&
	pass "and no Trace-Spawn value was ever executed" || fail "a Trace-Spawn value was executed: pwned-627 exists"

# Well-formed: allowed, silent, nothing recorded — under a Trace-Run line,
# with a parent run, or opening the prompt when no run is open.
for good627 in \
	"Trace-Run: $SG_RUN\\n$SG_LINE\\nBuild it." \
	"Trace-Run: $SG_RUN $SG_RUN\\nTrace-Spawn: tier=planner domain=self-implemented skill=review-pr ticket=none\\nReview it." \
	"Trace-Run: $SG_RUN\\nTrace-Spawn: tier=implementer domain=none skill=implement ticket=T-07\\nBuild it." \
	"Trace-Spawn: tier=implementer domain=none skill=implement ticket=T-123456\\nBuild it." \
	"$SG_LINE\\nBuild it." \
	"$SG_LINE"; do
	new_trace
	sg Agent "$good627"
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] && [ -z "$(events)" ] &&
		pass "a prompt '$good627' is allowed, silently" ||
		fail "a prompt '$good627' exited $T_STATUS: $T_ERR $(events)"
done

# The older name of the spawn tool is held the same; any other tool is not
# the guard's business.
new_trace
sg Task 'Review PR 12.'
[ "$T_STATUS" = 2 ] && pass "a Task spawn with no Trace-Spawn line is refused too" ||
	fail "a Task spawn with no line exited $T_STATUS"
new_trace
sg Bash 'Review PR 12.'
[ "$T_STATUS" = 0 ] && [ -z "$(events)" ] && pass "a call to any other tool passes through" ||
	fail "a Bash call exited $T_STATUS"

# A payload with no prompt to judge passes: a guard that cannot read is not a
# guard that refuses.
new_trace
sg_payload Agent 'Review PR 12.' | sed 's/"prompt":/"brief":/' >"$SCRATCH/sg-np-627.json"
t_exec env TRACE_DIR="$TDIR" sh "$SGUARD" <"$SCRATCH/sg-np-627.json"
[ "$T_STATUS" = 0 ] && [ -z "$T_ERR" ] && [ -z "$(events)" ] &&
	pass "a spawn payload with no prompt key passes, silently" ||
	fail "a spawn payload with no prompt key exited $T_STATUS: $T_ERR"

# Tracing off: every spawn is allowed, nothing written.
for off627 in 'Review PR 12.' 'Trace-Spawn: tier=wizard'; do
	new_trace
	sg Agent "$off627" TRACE_DIR= TRACE_CONFIG="$KIT/scripts/trace.config.sh"
	[ "$T_STATUS" = 0 ] && [ -z "$T_ERR" ] && [ -z "$(events)" ] &&
		pass "with tracing off a spawn prompt '$off627' is allowed" ||
		fail "with tracing off a spawn prompt '$off627' exited $T_STATUS: $T_ERR"
done
# A trace policy the shared script refuses is not a reason to block a spawn.
printf 'TRACE_DIR=$(nope)\n' >"$SCRATCH/bad-policy-627.sh"
sg_payload Agent 'Review PR 12.' >"$SCRATCH/sg-627.json"
t_exec env -u TRACE_DIR TRACE_CONFIG="$SCRATCH/bad-policy-627.sh" sh "$SGUARD" <"$SCRATCH/sg-627.json"
[ "$T_STATUS" = 0 ] && pass "a trace policy the script refuses never blocks a spawn" ||
	fail "under a refused policy the spawn guard exited $T_STATUS: $T_ERR"

# A tier=reviewer spawn runs on the reviewer agent type and no other (#834).
# 66 of 177 reviewer-tier stops ran on wider types — planner, implementer,
# general-purpose — whose Bash, Edit and Agent undo the offline reviewer
# contract. A lens returns raise lines its parent emits (/review-pr's
# LENS-RETURN.md), so no reviewer needs a wider type; the guard makes that a
# mechanism. It holds only where the project wires a reviewer type: a type that
# does not exist is not one a session can be refused for missing.
SG_REV="Trace-Run: $SG_RUN\\nTrace-Spawn: tier=reviewer domain=none skill=review-pr ticket=#834\\nAudit it."
for type834 in planner general-purpose implementer claude ''; do
	new_trace
	SG_TYPE=$type834 sg Agent "$SG_REV"
	[ "$T_STATUS" = 2 ] && pass "a tier=reviewer spawn on the '${type834:-default}' agent type is refused with exit 2" ||
		fail "a tier=reviewer spawn on the '${type834:-default}' agent type exited $T_STATUS, not 2: $T_ERR"
done
case $T_ERR in spawn-guard:*'tier=reviewer'*'reviewer agent type'*) pass "and stderr names the rule and the type it wants" ;;
*) fail "the refusal of a reviewer spawn on another type does not name the type it wants: $T_ERR" ;; esac
new_trace
SG_TYPE=planner sg Agent "$SG_REV"
SGT=$(ev_of note | sed -n '1p')
[ "$(events | grep -c '')" = 1 ] && [ "$(str "$SGT" outcome)" = denied ] && [ "$(str "$SGT" rule)" = spawn-guard ] &&
	[ "$(str "$SGT" agent_type)" = planner ] &&
	pass "the refusal is one note, outcome=denied, naming the rule and the type it ran on" ||
	fail "the reviewer-type refusal's record: $(events)"
for ok834 in "$SG_REV" 'Trace-Spawn: tier=reviewer domain=none skill=review-pr ticket=none'; do
	new_trace
	SG_TYPE=reviewer sg Agent "$ok834"
	[ "$T_STATUS" = 0 ] && [ -z "$T_ERR" ] && [ -z "$(events)" ] &&
		pass "a tier=reviewer spawn on the reviewer agent type is allowed, silently" ||
		fail "a tier=reviewer spawn on the reviewer type exited $T_STATUS: $T_ERR $(events)"
done
# The type is read off the payload, never off the prompt: a prompt quoting the
# key cannot name its own type.
new_trace
SG_TYPE=planner sg Agent "$SG_REV"' \"subagent_type\":\"reviewer\"'
[ "$T_STATUS" = 2 ] && pass "a prompt that quotes a reviewer subagent_type is still refused on the planner type" ||
	fail "a prompt quoting the key passed the guard on the planner type: exit $T_STATUS"
unset SG_TYPE
# Unwired: a copy of the kit with no reviewer agent type — tracing on, proven
# by the refusal of a spawn with no line — lets a tier=reviewer spawn through.
SGK="$SCRATCH/sg-834-kit"
mkdir -p "$SGK/adapters/claude-code" "$SGK/scripts"
cp -R "$HOOKS" "$SGK/adapters/claude-code/hooks"
cp "$KIT"/scripts/trace.sh "$KIT"/scripts/trace.config.sh "$KIT"/scripts/vocab.sh "$KIT"/scripts/vocab.config.sh "$SGK/scripts/"
new_trace
sg_payload Agent 'Review PR 12.' >"$SCRATCH/sg-834.json"
t_exec env TRACE_DIR="$TDIR" sh "$SGK/adapters/claude-code/hooks/spawn-guard.sh" <"$SCRATCH/sg-834.json"
if [ "$T_STATUS" = 2 ]; then
	new_trace
	SG_TYPE=planner sg_payload Agent "$SG_REV" >"$SCRATCH/sg-834.json"
	t_exec env TRACE_DIR="$TDIR" sh "$SGK/adapters/claude-code/hooks/spawn-guard.sh" <"$SCRATCH/sg-834.json"
	[ "$T_STATUS" = 0 ] && [ -z "$(events)" ] &&
		pass "where no reviewer agent type is wired, a tier=reviewer spawn on another type passes" ||
		fail "with no reviewer type wired, a tier=reviewer spawn exited $T_STATUS: $T_ERR"
	# Wired (review of #844): the kit's own .claude/agents/reviewer.md, copied
	# into that same copy and nothing else, is what turns the refusal on.
	mkdir -p "$SGK/.claude/agents"
	cp "$KIT/.claude/agents/reviewer.md" "$SGK/.claude/agents/reviewer.md"
	new_trace
	t_exec env TRACE_DIR="$TDIR" sh "$SGK/adapters/claude-code/hooks/spawn-guard.sh" <"$SCRATCH/sg-834.json"
	[ "$T_STATUS" = 2 ] && [ "$(str "$(ev_of note | sed -n '1p')" agent_type)" = planner ] &&
		pass "the wired .claude/agents/reviewer.md itself turns the refusal on: the same copy now refuses that spawn" ||
		fail "with the kit's reviewer.md wired into the copy, a tier=reviewer spawn on the planner type exited $T_STATUS: $T_ERR"
else
	fail "premise: the unwired kit copy does not trace — a spawn with no line exited $T_STATUS: $T_ERR"
fi

# THE WIRING, and the README.
if [ "$HAVE_NODE" = 1 ]; then
	# $PRE is section 35's listing of the PreToolUse wiring.
	case $PRE in *"Agent|Task "*'TRACE_CONFIG=scripts/trace.kit.config.sh'*spawn-guard.sh*) pass "the settings file wires spawn-guard.sh on PreToolUse, matcher Agent|Task" ;;
	*) fail "the settings file does not wire spawn-guard.sh on PreToolUse for Agent|Task: $PRE" ;; esac
else
	skip "the spawn guard's wiring check needs a JSON parser"
fi
case $(grep -F "| \`hooks/spawn-guard.sh\` |" "$KIT/adapters/claude-code/README.md") in
*"Trace-Spawn"*"#627"*) pass "the README row for spawn-guard.sh names the line it wants (#627)" ;;
*) fail "the adapter README has no row for spawn-guard.sh naming the Trace-Spawn line (#627)" ;; esac
grep -q '^### The spawn guard' "$KIT/adapters/claude-code/README.md" &&
	pass "the README says how a session satisfies the spawn guard" ||
	fail "the adapter README has no 'The spawn guard' section"

# ---------------------------------------------------------------------------
banner "52. A resumed run records what the run before it never ended (#632)"
# ---------------------------------------------------------------------------
# Ticket #632 (retro-20261007T151351Z, F5). A run the agent harness kills or
# restarts never fires SessionEnd, so its usage and its phantom count were
# recorded by nobody: a session with three session.start lines and no
# session.end at all. The resume is the first moment anything sees that session
# again, so the SessionStart hook, on source=resume, closes the run before it
# when the trace's last word on the session is a start: the usage the earlier
# end would have read (anchored as always, so the next real end counts only
# what is new) and a session.end carrying the phantoms and data.recovered.
S632=8b4bc828-f171-457e-9b1c-36fbc3814818
start_632() {
	set_key session_id "$S632" <"$FIX/session-start.payload.json" |
		set_key transcript_path "$SCRATCH/resumed-632.jsonl" |
		set_key source "$1" >"$SCRATCH/start-632.json"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/session-start.sh" <"$SCRATCH/start-632.json"
}
end_632() {
	set_key session_id "$S632" <"$FIX/session-end.payload.json" |
		set_key transcript_path "$SCRATCH/resumed-632.jsonl" >"$SCRATCH/end-632.json"
	env TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end-632.json" >/dev/null 2>&1
}
phantom_632() {
	set_key session_id "$S632" <"$FIX/subagent-stop.payload.json" |
		set_key transcript_path "$SCRATCH/resumed-632.jsonl" |
		set_key agent_transcript_path "$SCRATCH/never-there-632.jsonl" >"$SCRATCH/phantom-632.json"
	env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/phantom-632.json" >/dev/null 2>&1
}
# usage_632 — the four session.usage token sums, space-separated.
usage_632() { echo "$(sum_tok tok_in session.usage) $(sum_tok tok_out session.usage) $(sum_tok tok_cache_w session.usage) $(sum_tok tok_cache_r session.usage)"; }
# kinds_632 — the session lifecycle and usage kinds, in the order written.
kinds_632() { events | sed -n 's/.*"kind":"\(session\.[a-z]*\)".*/\1/p' | tr '\n' ' '; }

new_trace
head -25 "$RFIX" >"$SCRATCH/resumed-632.jsonl"
start_632 startup
phantom_632
phantom_632
# The agent harness is killed here: no SessionEnd. Then `claude --resume`.
start_632 resume
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "the resume's start hook exits 0, silent on stdout" ||
	fail "the resume's start hook: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
E632=$(end_line "$S632")
[ "$(printf '%s\n' "$E632" | grep -c .)" = 1 ] &&
	pass "the run the agent harness never ended gets one session.end at the resume" ||
	fail "expected one session.end for the killed run, got: $E632"
[ "$(data_of "$E632" phantoms)" = 2 ] &&
	pass "and it carries the killed run's two phantoms" ||
	fail "the recovered session.end carries phantoms='$(data_of "$E632" phantoms)': $E632"
[ "$(data_of "$E632" recovered)" = resume ] &&
	pass "and says it was recorded at the resume (data.recovered=resume)" ||
	fail "the recovered session.end carries no data.recovered=resume: $E632"
[ -z "$(find "$TDIR" -name '*.phantoms*' 2>/dev/null)" ] &&
	pass "and the phantom counter was taken with it" ||
	fail "a counter outlived the recovered end: $(find "$TDIR" -name '*.phantoms*')"
if [ "$HAVE_NODE" = 1 ]; then
	case $(kinds_632) in "session.start session.usage session.end session.start ")
		pass "the killed run's usage and end land before the resume's own start" ;;
	*) fail "the lifecycle order is '$(kinds_632)'" ;; esac
	[ "$(usage_632)" = "$R25" ] &&
		pass "the recovered session.usage is the killed run's rollup ($R25)" ||
		fail "the recovered usage sums to '$(usage_632)', the rollup was '$R25'"
	# The resumed run ends cleanly: it counts only what came after.
	cp "$RFIX" "$SCRATCH/resumed-632.jsonl"
	end_632
	[ "$(usage_632)" = "$R34" ] &&
		pass "the resumed run's own end counts only what is new: the session totals its rollup ($R34)" ||
		fail "after the clean end the usage sums to '$(usage_632)', the rollup was '$R34'"
else
	skip "the recovered usage legs (node is not on PATH)"
	end_632
fi

# A RESUME AFTER A CLEAN END recovers nothing: the trace's last word is an end.
N632=$(end_line "$S632" | grep -c .)
start_632 resume
[ "$(end_line "$S632" | grep -c .)" = "$N632" ] &&
	pass "a resume after a clean end writes no recovered session.end" ||
	fail "a resume after a clean end wrote: $(end_line "$S632" | sed -n '$p')"
# A COMPACTION is inside a run, never after one: it recovers nothing either.
start_632 compact
[ "$(end_line "$S632" | grep -c .)" = "$N632" ] &&
	pass "a compaction's start writes no recovered session.end" ||
	fail "a compaction's start wrote: $(end_line "$S632" | sed -n '$p')"

# ---------------------------------------------------------------------------
banner "53. The chain's waits are bounded by their own timeout and pass the kill guard (#637)"
# ---------------------------------------------------------------------------
# Retro 20261007T151351Z, F8: four times in one wave a spawned sub-agent asked
# for pkill and section 35's guard refused it. What it was killing, read from
# the transcripts: a background `until gh pr checks … | grep -q pending; do
# sleep 30; done` (the shape /pr-iterate's step 5 printed as "bounded" while
# carrying no bound), two `until [ -s <task output> ]` waiters, and a full
# suite run. A wait that never ends on its own is one somebody has to kill. So
# every wait /merge-train and /pr-iterate print — a fenced line that watches
# or loops — opens with `timeout <duration>`, and every one of them passes the
# guard as a spawned sub-agent's call.
# waits_637 <skill file> — each non-comment line of its fenced blocks that
# waits: a watch, or a loop that sleeps, at any indent.
waits_637() {
	awk '/^```/ { f = !f; next } f && !/^[ \t]*#/ && /--watch|run watch|(^|[ \t;])(until|while) .*sleep/ { sub(/^[ \t]+/, ""); print }' "$1"
}
# bounded_637 <line> — exit 0 when the line opens with its own timeout.
bounded_637() { printf '%s\n' "$1" | grep -qE '^timeout [1-9][0-9]*[smhd]? '; }
N637=0
for f in "$KIT/.agents/skills/merge-train/SKILL.md" "$KIT/.agents/skills/pr-iterate/SKILL.md"; do
	waits_637 "$f" >"$SCRATCH/waits-637"
	while IFS= read -r w; do
		N637=$((N637 + 1))
		bounded_637 "$w" && pass "$(basename "$(dirname "$f")")'s wait is bounded: $w" ||
			fail "$(basename "$(dirname "$f")")'s wait has no timeout of its own: $w"
		new_trace
		guard general-purpose "$w"
		[ "$T_STATUS" = 0 ] && [ -z "$(events)" ] &&
			pass "and the kill guard lets a spawned sub-agent run it" ||
			fail "the kill guard refused a spawned sub-agent's '$w' (exit $T_STATUS): $T_ERR"
	done <"$SCRATCH/waits-637"
done
[ "$N637" -ge 3 ] && pass "the two skills print $N637 waits (4b, 4d and pr-iterate's step 5 at least)" ||
	fail "the two skills print $N637 waits; the probe found fewer than the three it holds"
# The probe can go red: the unbounded shapes the retro's sub-agents ran.
for w in 'gh pr checks "$PR" --watch' 'timeout 0 gh pr checks "$PR" --watch' "until ! gh pr checks \"\$PR\" 2>&1 | grep -qE 'pending'; do sleep 30; done"; do
	bounded_637 "$w" && fail "the bound probe passed an unbounded wait — the check is vacuous: $w" ||
		pass "the bound probe rejects an unbounded wait: $w"
done

# ---------------------------------------------------------------------------
banner "54. A transcript finalised just past the kit's wait bound is read by the agent's next stop (#674)"
# ---------------------------------------------------------------------------
# Retro 20261009T112925Z saw give-ups whose last line was aged about the
# kit's 3000 ms bound and asked for a longer one. #674 read the trace and the
# transcripts: that age is the agent harness's hand-back nudge (an `isMeta`
# user line after an end_turn), and the line that ends the run lands seconds
# to minutes later. The figures, and the ruling that keeps the bound, sit
# beside the value in scripts/trace.kit.config.sh — one copy, not two.
#
# So this is the case the ticket names, in the shape the trace measured: the
# hand-back lands half a second past the kit's own bound. The first stop
# gives up, recorded — never silent — and leaves no anchor (ADR-0008's #565
# amendment); the agent's next stop reads the transcript the late line
# finalised, and counts every message. Nothing the late line closed is lost.
# Section 48 drives the same give-up on a 50 ms bound; what this one adds is
# the bound read from the kit's own policy and a line landing past it in real
# time.
#
# The bound is pinned here, not read and trusted (#709, PR #703's M-2): the
# half-second margin below was chosen against 3000 ms, and a delay derived
# from whatever the policy says would follow a changed bound silently. A new
# bound fails this leg until the case is re-read against it.
B674_PINNED=3000
D674=$((B674_PINNED + 500))
B674=$(sed -n "s/^TRACE_AGENT_WAIT_MS='\([1-9][0-9]*\)'$/\1/p" "$KIT/scripts/trace.kit.config.sh")
[ "$B674" = "$B674_PINNED" ] && pass "the kit's policy names the wait bound this case is built on ($B674_PINNED ms)" ||
	fail "scripts/trace.kit.config.sh names TRACE_AGENT_WAIT_MS '$B674', not the $B674_PINNED ms this case's $D674 ms delay is built on — re-read the case against the new bound"
assert_file_has "$KIT/scripts/trace.kit.config.sh" "(#674)" "the kit's bound carries the #674 measurement beside it"
# A bound that is not the pinned one has failed above; the legs below would
# only fail again, blaming the transcript for what the bound did.
if [ "$HAVE_NODE" = 1 ] && [ "$B674" = "$B674_PINNED" ]; then
	head -n 16 "$HB" >"$SCRATCH/hb-late-674.jsonl"
	sed -n '17,$p' "$HB" >"$SCRATCH/hb-tail-674.jsonl"
	[ "$(sed -n '$p' "$SCRATCH/hb-late-674.jsonl" | grep -c '"isMeta":true')" = 1 ] &&
		[ "$(sed -n '14p' "$SCRATCH/hb-late-674.jsonl" | grep -c '"stop_reason":"end_turn"')" = 1 ] &&
		pass "premise: the first stop sees an end_turn, then the harness's prompt — the measured shape" ||
		fail "premise: the hand-back fixture's line 16 is no longer the harness's isMeta prompt"
	new_trace
	stop_on "$SCRATCH/hb-late-674.jsonl"
	late_writer "$SCRATCH/hb-late-674.jsonl" "$(printf '%d.%03d' $((D674 / 1000)) $((D674 % 1000)))" "$SCRATCH/hb-tail-674.jsonl"
	timed TRACE_DIR="$TDIR" TRACE_CONFIG="$KIT/scripts/trace.kit.config.sh"
	S1674=$T_STATUS
	wait "$LATE_WRITER"
	timed TRACE_DIR="$TDIR" TRACE_CONFIG="$KIT/scripts/trace.kit.config.sh"
	F1=$(ev_of agent.stop | sed -n '1p')
	F2=$(ev_of agent.stop | sed -n '2p')
	[ "$(ev_of agent.stop | wc -l | tr -d ' ')" = 2 ] && [ "$S1674" = 0 ] && [ "$T_STATUS" = 0 ] &&
		pass "both stops are recorded, neither one silent" ||
		fail "expected two agent.stop events, got $(ev_of agent.stop | wc -l): $(events)"
	[ "$(str "$F2" outcome)" != fail ] && [ "$(str "$F2" final)" = tool ] &&
		pass "the stop after the late hand-back reads it as final (data.final=tool)" ||
		fail "the stop after the late hand-back did not read it as final: $F2"
	[ "$(sum_tok tok_out agent.stop)" = 301 ] && [ "$(sum_tok tok_in agent.stop)" = 20 ] &&
		pass "and the agent's stops price the whole transcript (tok_in 20, tok_out 301) — nothing lost past the bound" ||
		fail "the agent's stops sum to tok_in '$(sum_tok tok_in agent.stop)', tok_out '$(sum_tok tok_out agent.stop)', not 20/301"
	# The first stop's legs need section 27's millisecond clock, as section
	# 44's do: without one the hook counts its naps, which fall short of the
	# time that passed, so its wait can outrun the half-second margin and
	# price the first stop. The legs above hold on any clock.
	if [ "$HAVE_MS_CLOCK" = 1 ]; then
		# The line really landed past the bound: one that landed inside it
		# would price the first stop, and the legs above would pass vacuously.
		[ "$(str "$F1" outcome)" = fail ] && [ -z "$(num "$F1" tok_out)" ] && [ -z "$(str "$F1" last_msg)" ] &&
			pass "the first stop gave up, unpriced, and left no anchor" ||
			fail "the first stop did not give up without an anchor — the line landed inside the bound: $F1"
		[ "$(str "$F1" waited_ms)" -ge "$B674_PINNED" ] 2>/dev/null &&
			pass "and it gave up at the bound (waited_ms $(str "$F1" waited_ms))" ||
			fail "the first stop waited '$(str "$F1" waited_ms)' ms, short of the $B674_PINNED ms bound: $F1"
	else
		note "no millisecond clock on this host: the first stop's give-up at the bound was not asserted"
	fi
else
	note "node is not on PATH, or the kit's bound is not the pinned one: the late hand-back legs did not run"
fi

# ---------------------------------------------------------------------------
banner "55. A failing version-manager shim first on PATH does not fail the hook legs (#771)"
# ---------------------------------------------------------------------------
# The suite resolves a node that runs before it drives anything; a shim that
# answers `command -v` and then errors must not become a leg's failure reason.
if [ "$HAVE_NODE" = 1 ]; then
	SHIMDIR="$SCRATCH/badshim"
	mkdir -p "$SHIMDIR"
	printf '#!/bin/sh\necho "mise ERROR: config parse failed" >&2\nexit 1\n' >"$SHIMDIR/node"
	chmod +x "$SHIMDIR/node"
	SHIMMED="$SHIMDIR:$PATH"
	if env PATH="$SHIMMED" node -e 0 >/dev/null 2>&1; then
		fail "the planted shim does not fail — the leg would prove nothing"
	else
		pass "the planted shim fails when it is first on PATH"
		FIXED=$(PATH="$SHIMMED"; working_node_path)
		env PATH="$FIXED" node -e 0 >/dev/null 2>&1 &&
			pass "the suite's PATH resolution puts a node that runs first" ||
			fail "the resolved PATH still reaches the failing shim"
		new_trace
		t_exec env PATH="$FIXED" TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end.json"
		[ "$T_STATUS" = 0 ] && [ -n "$(ev_of session.usage)" ] &&
			case $(ev_of session.usage) in *'"outcome":"fail"'*) false ;; *) true ;; esac &&
			pass "a hook driven with the resolved PATH records its usage, not the shim's error" ||
			fail "the hook leg tripped on the shim: $T_ERR $(ev_of session.usage)"
	fi
	# mise's own shape: a shim that runs under the real HOME and fails once a
	# leg fakes it. Only the pin to the binary it execs gets past this one.
	REAL_NODE=$(node -p process.execPath)
	HOMESHIM="$SCRATCH/homeshim"
	FAKEHOME55="$SCRATCH/home-55"
	mkdir -p "$HOMESHIM" "$FAKEHOME55"
	printf '#!/bin/sh\n[ "$HOME" = "%s" ] || { echo "mise ERROR: config parse failed" >&2; exit 1; }\nexec "%s" "$@"\n' \
		"$HOME" "$REAL_NODE" >"$HOMESHIM/node"
	chmod +x "$HOMESHIM/node"
	if env PATH="$HOMESHIM:$PATH" node -e 0 >/dev/null 2>&1 &&
		! env PATH="$HOMESHIM:$PATH" HOME="$FAKEHOME55" node -e 0 >/dev/null 2>&1; then
		pass "premise: the HOME-bound shim runs under the real HOME and fails under a faked one"
		FIXED=$(PATH="$HOMESHIM:$PATH"; working_node_path)
		new_trace
		t_exec env PATH="$FIXED" HOME="$FAKEHOME55" TRACE_DIR="$TDIR" sh "$HOOKS/session-end.sh" <"$SCRATCH/end.json"
		[ "$T_STATUS" = 0 ] && [ -n "$(ev_of session.usage)" ] &&
			case $(ev_of session.usage) in *'"outcome":"fail"'*) false ;; *) true ;; esac &&
			pass "a hook under a faked HOME, past a HOME-bound shim, records its usage — the binary is pinned" ||
			fail "the HOME-bound shim reached the hook under a faked HOME: $T_ERR $(ev_of session.usage)"
	else
		fail "premise: the HOME-bound shim does not behave as mise's does — the leg would prove nothing"
	fi
else
	echo "  skip  node is not on PATH — the shim leg needs a node to resolve"
fi

# ---------------------------------------------------------------------------
banner "56. SessionStart exports the harness and, where the payload carries it, the model (ticket #798)"
# ---------------------------------------------------------------------------
# runtime/R29. The trace's begin records model and harness only where the
# agent harness exposes them; under Claude Code the session hook is what
# exposes them — the harness's own name always, the model only when the
# payload names one, and never a value that is not a plain id, because the
# env file is sourced as shell.
CTXF="$SCRATCH/context-env.sh"
# start_with_model <model> — a fresh trace and env file, then the hook run on
# the start payload with "model" set to <model>, written as given. A fixture
# that carried no model would prove nothing about the filter, so the payload
# is checked to carry it before the hook reads it.
start_with_model() {
	new_trace
	: >"$CTXF"
	sed 's|^{$|{\n  "model": "'"$(printf '%s' "$1" | sed 's/[|&\\]/\\&/g')"'",|' "$SCRATCH/start.json" >"$SCRATCH/start-model.json"
	grep -qF "\"model\": \"$1\"" "$SCRATCH/start-model.json" ||
		fail "the fixture edit put no model of $1 in the payload"
	t_exec env TRACE_DIR="$TDIR" CLAUDE_ENV_FILE="$CTXF" sh "$HOOKS/session-start.sh" <"$SCRATCH/start-model.json"
}
start_with_model claude-opus-5-5
[ "$T_STATUS" = 0 ] && pass "the hook exits 0 with a model in the payload" || fail "the hook exited $T_STATUS: $T_ERR"
grep -qx "export TRACE_MODEL='claude-opus-5-5'" "$CTXF" &&
	pass "the payload's model is exported as TRACE_MODEL, single-quoted (runtime/R29)" ||
	fail "no export of TRACE_MODEL in $CTXF: $(cat "$CTXF")"
grep -qx "export TRACE_HARNESS='claude-code'" "$CTXF" &&
	pass "and the harness's own name as TRACE_HARNESS (runtime/R29)" ||
	fail "no export of TRACE_HARNESS in $CTXF: $(cat "$CTXF")"
[ "$(str "$(ev_of session.start | sed -n '1p')" model)" = claude-opus-5-5 ] &&
	pass "and session.start records the model the payload named" ||
	fail "session.start carries no model: $(ev_of session.start)"
# The coupling: a begin under that environment records both.
t_exec sh -c ". '$CTXF' && TRACE_DIR='$TDIR' TRACE_CONFIG='$KIT/scripts/trace.config.sh' TRACE_SESSION=ctx-798 sh '$TRACE' begin implement subject=ticket:#1"
RS=$(ev_of run.start | sed -n '1p')
[ "$(str "$RS" model)" = claude-opus-5-5 ] && [ "$(str "$RS" harness)" = claude-code ] &&
	pass "a begin in a shell that sourced the env file records the model and the harness (runtime/R29)" ||
	fail "run.start under the sourced env file: $RS"

new_trace
: >"$CTXF"
t_exec env TRACE_DIR="$TDIR" CLAUDE_ENV_FILE="$CTXF" sh "$HOOKS/session-start.sh" <"$SCRATCH/start.json"
grep -q 'TRACE_MODEL' "$CTXF" &&
	fail "a payload with no model exported one: $(cat "$CTXF")" ||
	pass "a payload with no model exports none — never guessed (runtime/R29)"
grep -qx "export TRACE_HARNESS='claude-code'" "$CTXF" &&
	pass "and still exports the harness" || fail "no TRACE_HARNESS export: $(cat "$CTXF")"

rm -f "$SCRATCH/PWNED-798"
start_with_model "opus'; touch $SCRATCH/PWNED-798; '"
[ "$T_STATUS" = 0 ] && pass "a hostile model still exits 0" || fail "the hook exited $T_STATUS"
sh -c ". '$CTXF'" >/dev/null 2>&1 || :
[ -e "$SCRATCH/PWNED-798" ] && fail "sourcing the env file executed the payload's model" ||
	pass "a model that is not a plain id is never written to the sourced file"
grep -q 'TRACE_MODEL' "$CTXF" && fail "the hostile model was exported: $(cat "$CTXF")" ||
	pass "and no TRACE_MODEL is exported for it"

# The filter's own text is held to POSIX, not to the shell that runs it here:
# a backslash inside a bracket expression is undefined in a POSIX pattern, so
# a shell that reads `\]` as the bracket's end widens the class to whatever
# follows — and the class is all that stands between a payload and the env
# file. `]` first and `-` last is the portable spelling.
MFILTER=$(grep -n 'case \$model in' "$HOOKS/session-start.sh")
[ -n "$MFILTER" ] || fail "no model filter found in session-start.sh"
printf '%s\n' "$MFILTER" | grep -q '\[[^]]*\\' &&
	fail "the model filter escapes inside a bracket expression, undefined in POSIX: $MFILTER" ||
	pass "the model filter's bracket expressions carry no backslash — portable POSIX"
# And every hostile shape a plain id excludes stays out of the sourced file.
# One past the 128 the trace's own plain-id rule allows is out too (review of
# PR #809, M-1): the two filters keep the same ids.
for HOSTILE in 'opus`touch PWNED`' 'opus$(touch PWNED)' 'opus\\x' 'opus]'"'"'x' 'opus;x' '-opus' '[opus' "$(printf 'm%0128d' 0)"; do
	start_with_model "$HOSTILE"
	grep -q 'TRACE_MODEL' "$CTXF" && fail "the hostile model $(printf "%.24s" "$HOSTILE") was exported: $(cat "$CTXF")" ||
		pass "a model of $(printf "%.24s" "$HOSTILE") is not exported"
done
# The portable spelling keeps what the old one kept: a bracketed suffix is a plain id.
start_with_model 'claude-opus-4-6[1m]'
grep -qx "export TRACE_MODEL='claude-opus-4-6\[1m\]'" "$CTXF" &&
	pass "a model with a bracketed suffix is still a plain id, and exported" ||
	fail "the bracketed model was not exported: $(cat "$CTXF")"
start_with_model "$(printf 'm%0127d' 0)"
grep -qx "export TRACE_MODEL='$(printf 'm%0127d' 0)'" "$CTXF" &&
	pass "a model of exactly 128 characters is still a plain id, and exported" ||
	fail "the 128-character model was not exported: $(cat "$CTXF")"

# ---------------------------------------------------------------------------
banner "57. The Bash guard refuses a pgrep -f wait loop and names the bounded alternative (#849)"
# ---------------------------------------------------------------------------
# Retro 20261023T103804Z, R4: `until ! pgrep -f "<command>"` matches its own
# shell's command line — the pattern is in it — so the loop never exits. Ten
# such loops ran in one window; one, waiting on `gh pr checks 841 --watch`,
# held a worktree "live" until somebody killed it by hand at wrap-up, twice.
# tool-pre-guard.sh refuses a `while` or `until` loop that polls `pgrep -f`,
# for the operator's own session as much as for a spawned sub-agent — the
# hazard is the loop, not who typed it — and its refusal names the bounded
# alternatives. A `timeout` bounds a loop only when the loop is what it runs —
# the script of its `sh -c` — never a loop that merely follows it on the line
# (ruling 3 on PR #853): `timeout 5 true; until ! pgrep -f x; …` is refused.
if [ "$HAVE_NODE" = 1 ]; then
	for at in '' general-purpose; do
		for c in 'until ! pgrep -f "x"; do sleep 5; done' \
			'while pgrep -f "gh pr checks 841 --watch" >/dev/null; do sleep 10; done' \
			'until ! pgrep -af x >/dev/null 2>&1; do sleep 5; done' \
			'while [ -n "$(pgrep --full x)" ]; do sleep 5; done' \
			'cd /tmp && until ! /usr/bin/pgrep -f x; do sleep 5; done' \
			'timeout 5 true; until ! pgrep -f x; do sleep 1; done' \
			'timeout 30m true && while pgrep -f x; do sleep 1; done'; do
			new_trace
			guard "$at" "$c"
			[ "$T_STATUS" = 2 ] && pass "${at:-the operator}'s '$c' is refused with exit 2" ||
				fail "${at:-the operator}'s '$c' exited $T_STATUS, not 2: $T_ERR"
		done
	done
	new_trace
	guard '' 'until ! pgrep -f "x"; do sleep 5; done'
	case $T_ERR in wait-guard:*) pass "and stderr names the rule, wait-guard" ;;
	*) fail "stderr does not name the rule: $T_ERR" ;; esac
	case $T_ERR in *'timeout <n>'*) pass "and names the bounded alternative, a foreground timeout <n>" ;;
	*) fail "the refusal does not name timeout <n>: $T_ERR" ;; esac
	case $T_ERR in *notification*) pass "and names the harness's notification when a background command ends" ;;
	*) fail "the refusal does not name the background notification: $T_ERR" ;; esac
	[ -z "$T_OUT" ] && pass "and says nothing on stdout" || fail "the guard printed on stdout: $T_OUT"
	GN=$(ev_of note | sed -n '1p')
	[ "$(events | grep -c '')" = 1 ] && [ "$(str "$GN" outcome)" = denied ] &&
		[ "$(str "$GN" rule)" = wait-guard ] && [ "$(str "$GN" tool_use_id)" = "$TUSE" ] &&
		pass "the refusal is one note, outcome=denied, naming the rule and the call" ||
		fail "the refusal is not one denied wait-guard note: $(events)"

	# Bounded waits, and pgrep that does not loop, pass — for either caller.
	for at in '' general-purpose; do
		for c in 'timeout 30m gh pr checks 841 --watch' \
			"timeout 30m sh -c 'until ! pgrep -f \"x\"; do sleep 5; done'" \
			'timeout -k 5 600 sh -c "until ! pgrep -f x; do sleep 5; done"' \
			'pgrep -f x' 'pgrep -fl node | head' \
			'while read -r l; do echo "$l"; done < f' \
			'until ! pgrep x; do sleep 5; done' \
			"grep -n 'until ! pgrep -f' adapters/claude-code/hooks/tool-pre-guard.sh" \
			'for i in 1 2 3; do pgrep -f x || break; sleep 5; done'; do
			new_trace
			guard "$at" "$c"
			[ "$T_STATUS" = 0 ] && [ -z "$(events)" ] &&
				pass "${at:-the operator}'s '$c' passes through" ||
				fail "${at:-the operator}'s '$c' exited $T_STATUS: $T_ERR"
		done
	done
	# A heredoc's body is read as commands, so a loop fed to `timeout <n> sh` on
	# stdin is in sight and is not an `sh -c` script: refused whatever the bound,
	# which errs closed. The newlines go into the payload JSON-escaped, as the
	# harness sends them.
	for b in 0 10m; do
		new_trace
		guard_payload '' "timeout $b sh <<EOF@NL@until ! pgrep -f x; do sleep 5; done@NL@EOF" |
			sed 's/@NL@/\\n/g' >"$SCRATCH/wait-849.json"
		t_exec env TRACE_DIR="$TDIR" sh "$GUARD" <"$SCRATCH/wait-849.json"
		[ "$T_STATUS" = 2 ] && pass "a heredoc loop fed to 'timeout $b sh' is refused: it is in sight" ||
			fail "a heredoc loop fed to 'timeout $b sh' exited $T_STATUS: $T_ERR"
	done
else
	SKIPPED=$((SKIPPED + 1))
	printf '  --    skipped: section 57 reads the command through node, absent here\n'
fi
# WITHOUT NODE the command cannot be read: the operator's session is let through
# (it never was refused before #849, and a guard that blocks what it cannot read
# would block every Bash call), while a sub-agent's call naming pgrep is refused
# unread, as section 35 already holds.
new_trace
guard '' 'until ! pgrep -f "x"; do sleep 5; done' PATH="$(no_node_path)"
[ "$T_STATUS" = 0 ] && pass "with node off PATH the operator's pgrep loop is let through, unread" ||
	fail "with node off PATH the operator's loop exited $T_STATUS: $T_ERR"
new_trace
guard general-purpose 'until ! pgrep -f "x"; do sleep 5; done' PATH="$(no_node_path)"
[ "$T_STATUS" = 2 ] && pass "and a sub-agent's is refused unread" ||
	fail "with node off PATH a sub-agent's loop exited $T_STATUS: $T_ERR"

# ---------------------------------------------------------------------------
banner "58. A last line still being written is left for the next read, and its stop says so; a bad line before it is drift (#848, #862)"
# ---------------------------------------------------------------------------
# A subagent's transcript can be read while the agent harness is still writing
# its last line: eleven reviewer stops on one PR went unpriced, each reason
# "line N is not JSON". An UNTERMINATED last line that does not parse is a
# write in progress, not drift — the complete lines before it are priced. A
# bad line anywhere else, or a bad last line that IS terminated, is complete
# and wrong, and stays drift.
if [ "$HAVE_NODE" = 1 ]; then
	cp "$SCRATCH/sub.jsonl" "$SCRATCH/sub-partial-848.jsonl"
	printf '%s' '{"parentUuid":"x","type":"assistant","message":{"id":"msg_01' >>"$SCRATCH/sub-partial-848.jsonl"
	[ -n "$(tail -c 1 "$SCRATCH/sub-partial-848.jsonl")" ] &&
		pass "the half-written fixture ends without a newline" ||
		fail "the half-written fixture ends in a newline — nothing to test"

	t_exec node "$EXTRACTOR" "$SCRATCH/sub-partial-848.jsonl"
	[ "$T_STATUS" = 0 ] && pass "the extractor exits 0 on a half-written last line" ||
		fail "the extractor exited $T_STATUS on a half-written last line: $T_ERR"

	new_trace
	stop_on "$SCRATCH/sub-partial-848.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/stop-308.json"
	[ "$T_STATUS" = 0 ] && pass "the stop hook exits 0" || fail "the stop hook exited $T_STATUS: $T_ERR"
	A=$(ev_of agent.stop | sed -n '1p')
	[ "$(str "$A" model)" = "$MODEL" ] && pass "the stop names its model" ||
		fail "the stop carries model '$(str "$A" model)': $A"
	for pair in tok_in=34 tok_out=156 tok_cache_w=17138 tok_cache_r=14968; do
		f=${pair%=*}
		want=${pair#*=}
		got=$(num "$A" "$f")
		[ "$got" = "$want" ] && pass "$f is $want, priced from the complete lines" ||
			fail "$f is '$got', expected $want: $A"
	done
	# AND THE STOP SAYS IT WAS PRICED SHORT (#862): a stop priced past a
	# half-written line records data.partial=yes, so /retro can tell it from a
	# stop whose whole transcript was read — and count how often it happens.
	[ "$(data_of "$A" partial)" = yes ] &&
		pass "the stop priced past a half-written line records data.partial=yes" ||
		fail "the stop priced past a half-written line carries no data.partial=yes: $A"
	new_trace
	stop_on "$SCRATCH/sub.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/stop-308.json"
	A=$(ev_of agent.stop | sed -n '1p')
	[ -n "$(num "$A" tok_out)" ] && [ -z "$(data_of "$A" partial)" ] &&
		pass "a stop whose whole transcript was read records no data.partial" ||
		fail "a whole transcript's stop: $A"
	# THE NOTHING-NEW PATH SAYS SO TOO (#862 review): the same agent stops again
	# with only a half-written line past the anchor the stop above left. The
	# read prices nothing new, and still records that it skipped a line.
	stop_on "$SCRATCH/sub-partial-848.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/stop-308.json"
	A=$(ev_of agent.stop | sed -n '2p')
	[ "$(str "$A" msgs)" = 0 ] && [ -z "$(num "$A" tok_out)" ] && [ "$(data_of "$A" partial)" = yes ] &&
		pass "a nothing-new stop past a half-written line records data.partial=yes" ||
		fail "the nothing-new stop past a half-written line: $A"

	# A malformed MIDDLE line is still drift, named by its line number.
	sed '5s/.*/{"type":"assistant","message":{"id":"msg_01/' "$SCRATCH/sub.jsonl" >"$SCRATCH/sub-middle-848.jsonl"
	t_exec node "$EXTRACTOR" "$SCRATCH/sub-middle-848.jsonl"
	[ "$T_STATUS" = 2 ] && pass "a malformed middle line is still exit 2" ||
		fail "a malformed middle line exited $T_STATUS"
	case $T_ERR in *"line 5 is not JSON"*) pass "and names line 5" ;;
	*) fail "stderr does not name line 5: $T_ERR" ;; esac
	[ -z "$T_OUT" ] && pass "and prints no numbers" || fail "a malformed middle line printed: $T_OUT"
	new_trace
	stop_on "$SCRATCH/sub-middle-848.jsonl"
	t_exec env TRACE_DIR="$TDIR" sh "$HOOKS/subagent-stop.sh" <"$SCRATCH/stop-308.json"
	A=$(ev_of agent.stop | sed -n '1p')
	[ "$(str "$A" outcome)" = fail ] && [ -z "$(num "$A" tok_out)" ] &&
		pass "and its stop is recorded as a failure with no tokens, as before" ||
		fail "a malformed middle line's stop: $A"

	# A malformed last line that IS terminated is complete, so it is drift too.
	cp "$SCRATCH/sub.jsonl" "$SCRATCH/sub-badlast-848.jsonl"
	printf '%s\n' '{"type":"assistant","message":{"id":"msg_01' >>"$SCRATCH/sub-badlast-848.jsonl"
	t_exec node "$EXTRACTOR" "$SCRATCH/sub-badlast-848.jsonl"
	[ "$T_STATUS" = 2 ] && pass "a malformed last line ended by a newline is still exit 2" ||
		fail "a terminated malformed last line exited $T_STATUS"
else
	echo "  skip  node is not on PATH — the half-written line legs need the extractor"
fi

# ---------------------------------------------------------------------------
banner "59. A stop with no run handed records the ticket its Trace-Spawn line names (#847)"
# ---------------------------------------------------------------------------
# A session with no run open spawns with the Trace-Spawn line alone. The stop
# then has no run of its own: it is filed under none, or under whatever run
# the checkout's stack holds — a merge train's, in the window #847 measured.
# The ticket the spawn served is the one join left, so the stop records it as
# data.ticket. A stop whose prompt handed a run is unchanged.
new_trace
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/spawn-847.jsonl" "Trace-Spawn: tier=implementer domain=none skill=implement ticket=#7\\\\nBuild it."
stop474 "$SCRATCH/spawn-847.jsonl"
[ "$T_STATUS" = 0 ] && [ "$(data_of "$STOP" ticket)" = '#7' ] &&
	pass "a stop with no Trace-Run line records data.ticket=#7 from its Trace-Spawn line" ||
	fail "a stop with no run handed: exit $T_STATUS, '$STOP', stderr '$T_ERR'"
# The checkout's stack holds a run — the train's, in #847's window — and the
# stop falls back to it; the ticket is recorded all the same.
TRAIN847=$(cd "$R474" && env TRACE_DIR="$TDIR" TRACE_SESSION="$SESSION" sh scripts/trace.sh begin merge-train 2>/dev/null)
stop474 "$SCRATCH/spawn-847.jsonl"
[ -n "$TRAIN847" ] && [ "$(str "$STOP" run)" = "$TRAIN847" ] && [ "$(data_of "$STOP" ticket)" = '#7' ] &&
	pass "a stop filed under the checkout's run, none handed, still records data.ticket" ||
	fail "a fallback-run stop: run '$(str "$STOP" run)' want '$TRAIN847', '$STOP'"
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/spawn-847r.jsonl" "Trace-Run: $WT474\\\\nTrace-Spawn: tier=implementer domain=none skill=implement ticket=#7\\\\nBuild it."
stop474 "$SCRATCH/spawn-847r.jsonl"
[ "$(str "$STOP" run)" = "$WT474" ] && [ -z "$(data_of "$STOP" ticket)" ] &&
	pass "a stop whose prompt handed a run is unchanged: no data.ticket" ||
	fail "a handed-run stop: '$STOP'"
prompt474 "$SCRATCH/sub.jsonl" "$SCRATCH/spawn-847n.jsonl" "Trace-Spawn: tier=reviewer domain=none skill=review-pr ticket=none\\\\nReview it."
stop474 "$SCRATCH/spawn-847n.jsonl"
[ -z "$(data_of "$STOP" ticket)" ] &&
	pass "ticket=none records no data.ticket" ||
	fail "a ticket=none stop: '$STOP'"

if [ "$SKIPPED" -gt 0 ]; then
	printf '  --    %s case(s) skipped above — this host proved less than one with node and a millisecond clock would\n' "$SKIPPED"
fi
t_done "trace hooks"
