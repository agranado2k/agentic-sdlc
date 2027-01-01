#!/bin/sh
# tests/root-guard-open.test.sh — the root guard's three fail-open cases are
# one gate, `root-guard-open`, run in its mode (PRD-19, factory ticket T-139).
#
# - gates/R16: a tool call the guard cannot parse, a root it cannot resolve and
#   a library it cannot load are handed to the mode switch with the causes
#   `unparsed`, `unresolved` and `unloaded`: let through with one
#   `gate.observe` in `observe`, refused with exit 2 and one `gate.block` in
#   `enforce`, let through with nothing recorded in `off`. The mode is read at
#   the base; the shipped gates policy sets it to `observe`; and the gate
#   escapes, a call the guard reads being its pass (the kit's ADR-0058,
#   clauses 2 and 8);
# - gates/R17: a refusal the guard makes by its own rules is made in every
#   mode, and is no case of this gate;
# - gates/R23: the guard's own suite, tests/root-guard.test.sh, passes with the
#   gate in `observe`.
#
# THE SEAM: the root-guard seam of tests/root-guard.test.sh — the adapter's
# hook, `adapters/claude-code/hooks/root-guard.sh`, run with a tool payload on
# stdin; its exit status, its streams and the trace afterwards. The hook is the
# forward to the BUILT program, and nothing reads the program's internals.
#
# Every call is made from inside the fixture repository that holds both the
# hook and the gates policy, so this suite does not say from which of the two
# places a builder finds the policy — but for one case: a root that cannot be
# resolved needs a hook that lies in no repository, and there the policy is
# the one of the checkout the caller stands in (ADR-0058 clause 2).
#
# ASSUMPTIONS, where the ticket and the specs leave a spelling open:
# - "a call it cannot parse" is a payload that is not a JSON value: text that
#   is no JSON, nothing at all, and an object cut off before its tool's name
#   ends. A truncated payload whose fields the guard can still read is left
#   out, as is a JSON object with no tool name.
# - a tool the guard does not know is a call it read: no case of this gate.
# - the event's subject is not held here: no record names it.
# - a library that is missing and one that does not parse are both `unloaded`.
#
# The program is built here, from this tree, by tests/lib.sh's
# t_build_program: no cargo, or a failed build, FAILS every case naming why —
# never a skip. Every agent CLI is shadowed on PATH by a stand-in that logs
# and exits 99; the suite fails if any is called. Each case has a repository
# and a trace of its own.
#
# One banner per acceptance test, each named on T-139's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/root-guard-open.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=''
fi

PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR"
ln -s "${BIN:-/nonexistent/agentic-sdlc}" "$PROGDIR/agentic-sdlc"

# Agent CLIs shadowed: a stand-in that logs its name and exits 99.
SHADOW="$SCRATCH/shadow"
AGENT_LOG="$SCRATCH/agent-calls.log"
mkdir -p "$SHADOW"
: >"$AGENT_LOG"
for _cli in claude codex gemini opencode cursor-agent aider; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$_cli" "$AGENT_LOG" >"$SHADOW/$_cli"
	chmod +x "$SHADOW/$_cli"
done

GATE_PATH="$SHADOW:$PROGDIR:$PATH"
HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"
HOOKS=adapters/claude-code/hooks

# hermetic <cmd…> — the command with this suite's environment: no inherited
# trace identity, base or marker, the release feed off, the scratch trace.
hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u GEMINI_CLI \
		-u CODEX_SANDBOX -u CODEX_SANDBOX_NETWORK_DISABLED -u CODEX_THREAD_ID \
		PATH="$GATE_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$TPOLICY" "$@"
}

events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }
of() { events | grep "\"kind\":\"$1\"" || :; }
count() { of "$1" | grep -c . || :; }

# fixture <name> <mode|SHIPPED> — a repository on main whose base commit holds
# the hook and its library, the kit scripts the mode switch reaches, a tracked
# README.md and the gates policy, root-guard-open in that mode (SHIPPED: this
# tree's scripts/gates.config.sh); its main working tree on feat/x, cut from
# it; a linked worktree at worktree/x on feat/wt; and a trace no other case
# names.
fixture() {
	t_repo
	FIX=$(cd "$REPO" && pwd -P)
	mkdir -p "$FIX/scripts" "$FIX/$HOOKS"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$FIX/scripts/$_fs"
	done
	cp "$ROOT/$HOOKS/root-guard.sh" "$ROOT/$HOOKS/hook.lib.sh" "$FIX/$HOOKS/"
	GUARD="$FIX/$HOOKS/root-guard.sh"
	if [ "$2" = SHIPPED ]; then
		cp "$ROOT/scripts/gates.config.sh" "$FIX/scripts/gates.config.sh"
	else
		t_write "$FIX" scripts/gates.config.sh "GATE_ROOT_GUARD_OPEN=$2
"
	fi
	t_write "$FIX" README.md "readme
"
	t_write "$FIX" .gitignore "worktree/
"
	t_commit "$FIX" "chore: base" >/dev/null
	git -C "$FIX" worktree add -q "$FIX/worktree/x" -b feat/wt 2>/dev/null
	git -C "$FIX" checkout -q -b feat/x
	TDIR="$SCRATCH/trace-$1"
	TPOLICY="$SCRATCH/tpolicy-$1.sh"
	printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
}

# payload <tool> <key> <value> — one compact PreToolUse payload from the
# fixture's root. No value used here needs a JSON escape.
payload() {
	printf '{"session_id":"s-1","transcript_path":"/nowhere.jsonl","cwd":"%s","permission_mode":"default","hook_event_name":"PreToolUse","tool_name":"%s","tool_input":{"%s":"%s"},"tool_use_id":"toolu_1"}' \
		"$FIX" "$1" "$2" "$3"
}

# guard_on <payload> — the hook GUARD names, run from the fixture's root with
# the payload on stdin; T_OUT, T_ERR and T_STATUS as t_exec sets them.
guard_on() {
	printf '%s' "$1" >"$SCRATCH/payload.json"
	t_exec hermetic sh -c 'cd "$1" && exec sh "$2"' _ "$FIX" "$GUARD" <"$SCRATCH/payload.json"
}

NOT_JSON='not json at all'

expect_count() { # <n> <kind> <label>
	_ec_n=$(count "$2")
	[ "$_ec_n" = "$1" ] && pass "$3" || fail "$3 — expected $1 $2, found $_ec_n: $(events)"
}
# expect_last_has <kind> <needle> <label> — the last event of that kind.
expect_last_has() {
	_el=$(of "$1" | tail -n 1)
	_t_has "$_el" "$2" && pass "$3" || fail "$3 — the last $1 lacks $2: ${_el:-none recorded}"
}

# expect_observed <cause> <label> — let through, one gate.observe of the cause.
expect_observed() {
	expect_status 0 "$2: in observe, it is let through, exit 0"
	expect_out_is "" "$2: and stdout stays empty"
	expect_count 1 gate.observe "$2: exactly one gate.observe"
	expect_last_has gate.observe '"gate":"root-guard-open"' "$2: it names the gate root-guard-open"
	expect_last_has gate.observe "\"cause\":\"$1\"" "$2: its cause is $1"
	expect_count 0 gate.block "$2: and no gate.block"
}

# expect_blocked <cause> <label> — refused with exit 2, one gate.block of the
# cause naming the branch, and a line on stderr naming the gate.
expect_blocked() {
	expect_status 2 "$2: in enforce, it is refused, exit 2"
	expect_out_is "" "$2: and stdout stays empty"
	expect_err_has root-guard-open "$2: stderr names the gate"
	expect_count 1 gate.block "$2: exactly one gate.block"
	expect_last_has gate.block '"gate":"root-guard-open"' "$2: it names the gate root-guard-open"
	expect_last_has gate.block "\"cause\":\"$1\"" "$2: its cause is $1"
	expect_last_has gate.block '"branch":"feat/x"' "$2: and it names the branch"
	expect_count 0 gate.observe "$2: and no gate.observe"
}

# expect_silent <label> — let through, nothing recorded.
expect_silent() {
	expect_status 0 "$1: in off, it is let through, exit 0"
	expect_out_is "" "$1: and stdout stays empty"
	[ -z "$(events)" ] && pass "$1: and nothing is recorded" || fail "$1: in off, the trace holds: $(events)"
}

# expect_mode <mode> <cause> <label> — the verdict that mode gives a case.
expect_mode() {
	case $1 in
	observe) expect_observed "$2" "$3" ;;
	enforce) expect_blocked "$2" "$3" ;;
	off) expect_silent "$3" ;;
	esac
}

# --- R16 ----------------------------------------------------------------------------
banner "R16 a-call-it-cannot-parse-is-let-through-and-recorded-unparsed-in-observe-refused-with-exit-2-in-enforce-and-silent-in-off"
for _mode in observe enforce off; do
	fixture "unparsed-text-$_mode" "$_mode"
	guard_on "$NOT_JSON"
	expect_mode "$_mode" unparsed "R16 ($_mode): a payload that is not JSON"
	fixture "unparsed-empty-$_mode" "$_mode"
	guard_on ''
	expect_mode "$_mode" unparsed "R16 ($_mode): an empty payload"
	fixture "unparsed-cut-$_mode" "$_mode"
	guard_on '{"session_id":"s-1","hook_event_name":"PreToolUse","tool_name":"Wri'
	expect_mode "$_mode" unparsed "R16 ($_mode): JSON cut off inside the tool's name"
done

banner "R16 a-library-it-cannot-load-is-let-through-and-recorded-unloaded-in-observe-refused-with-exit-2-in-enforce-and-silent-in-off"
for _mode in observe enforce off; do
	fixture "unloaded-missing-$_mode" "$_mode"
	mv "$FIX/$HOOKS/hook.lib.sh" "$SCRATCH/hook.lib.sh.away"
	guard_on "$(payload Write file_path "$FIX/README.md")"
	expect_mode "$_mode" unloaded "R16 ($_mode): hook.lib.sh missing"
	fixture "unloaded-broken-$_mode" "$_mode"
	printf 'hook_root() {\n  if then\n' >"$FIX/$HOOKS/hook.lib.sh"
	guard_on "$(payload Write file_path "$FIX/README.md")"
	expect_mode "$_mode" unloaded "R16 ($_mode): a hook.lib.sh that does not parse"
done

banner "R16 a-root-it-cannot-resolve-is-let-through-and-recorded-unresolved-in-observe-refused-with-exit-2-in-enforce-and-silent-in-off"
# The adapter's hook and its whole library, in a directory no repository holds.
NOREPO="$SCRATCH/no-repository/$HOOKS"
mkdir -p "$NOREPO"
cp "$ROOT/$HOOKS/root-guard.sh" "$ROOT/$HOOKS/hook.lib.sh" "$NOREPO/"
git -C "$NOREPO" rev-parse --git-dir >/dev/null 2>&1 &&
	fail "R16: the scratch directory lies inside a repository, so the root would resolve" ||
	pass "R16: the hook lies in no repository, so it has no root to resolve"
for _mode in observe enforce off; do
	fixture "unresolved-$_mode" "$_mode"
	GUARD="$NOREPO/root-guard.sh"
	guard_on "$(payload Write file_path "$FIX/README.md")"
	expect_mode "$_mode" unresolved "R16 ($_mode): a hook with no repository around it"
done

banner "R16 a-call-it-reads-and-lets-through-is-no-case-of-the-gate-in-observe-or-enforce"
for _mode in observe enforce; do
	fixture "reads-$_mode" "$_mode"
	guard_on "$(payload Write file_path "$FIX/worktree/x/README.md")"
	expect_status 0 "R16 ($_mode): a Write in a linked worktree goes through"
	guard_on "$(payload Bash command 'cat README.md')"
	expect_status 0 "R16 ($_mode): a Bash read at the root goes through"
	guard_on "$(payload Read file_path "$FIX/README.md")"
	expect_status 0 "R16 ($_mode): a tool the guard does not judge goes through"
	[ -z "$(events)" ] && pass "R16 ($_mode): and none of the three records anything" ||
		fail "R16 ($_mode): a call the guard read was recorded: $(events)"
	guard_on "$NOT_JSON"
	expect_mode "$_mode" unparsed "R16 ($_mode): the next call, which it cannot parse"
done

banner "R16 the-mode-is-the-base-s-and-a-branch-cannot-loosen-it"
fixture base enforce
t_write "$FIX" scripts/gates.config.sh "GATE_ROOT_GUARD_OPEN=off
"
guard_on "$NOT_JSON"
expect_blocked unparsed "R16: an edit of the policy in the working tree to off"
fixture base-committed enforce
t_write "$FIX" scripts/gates.config.sh "GATE_ROOT_GUARD_OPEN=off
"
t_commit "$FIX" "chore: loosen the gate on the branch" >/dev/null
guard_on "$NOT_JSON"
expect_blocked unparsed "R16: a commit on the branch setting it to off"

banner "R16 in-enforce-two-blocks-in-a-row-then-an-escape-and-a-call-it-reads-between-them-restarts-the-count"
fixture escape enforce
guard_on "$NOT_JSON"
expect_status 2 "R16: the first unparseable call is refused"
guard_on "$NOT_JSON"
expect_status 2 "R16: the second is refused"
guard_on "$NOT_JSON"
expect_status 0 "R16: the third in a row is let through"
expect_count 1 gate.escape "R16: with one gate.escape"
expect_last_has gate.escape '"gate":"root-guard-open"' "R16: which names the gate"
expect_count 2 gate.block "R16: in place of a third gate.block"
fixture passes enforce
guard_on "$NOT_JSON"
expect_status 2 "R16: a first unparseable call is refused"
guard_on "$(payload Bash command 'cat README.md')"
expect_status 0 "R16: a call the guard reads goes through"
expect_count 1 gate.pass "R16: and ends the run of blocks with one gate.pass"
guard_on "$NOT_JSON"
expect_status 2 "R16: the next unparseable call is refused"
guard_on "$NOT_JSON"
expect_status 2 "R16: and the one after it, the second of a new run"
expect_count 0 gate.escape "R16: no gate.escape: the two runs are not one"

banner "R16 the-shipped-gates-policy-sets-root-guard-open-to-observe"
if grep -qx 'GATE_ROOT_GUARD_OPEN=observe' "$ROOT/scripts/gates.config.sh"; then
	pass "R16: scripts/gates.config.sh ships GATE_ROOT_GUARD_OPEN=observe"
else
	fail "R16: scripts/gates.config.sh holds no line GATE_ROOT_GUARD_OPEN=observe"
fi
fixture shipped SHIPPED
guard_on "$NOT_JSON"
expect_observed unparsed "R16: an unparseable call under the shipped policy"

# --- R17 ----------------------------------------------------------------------------
banner "R17 a-call-the-guard-refuses-by-its-rules-is-refused-in-every-mode-and-is-no-case-of-the-gate"
# expect_ruled <label> — refused by the guard's own rule.
expect_ruled() {
	expect_status 2 "R17 ($_mode): $1 is refused, exit 2"
	expect_err_has "hard rule 1" "R17 ($_mode): by the guard's own rule"
}
for _mode in observe enforce off; do
	fixture "rules-$_mode" "$_mode"
	guard_on "$(payload Write file_path "$FIX/README.md")"
	expect_ruled "a Write at the root"
	guard_on "$(payload Bash command 'echo hi > README.md')"
	expect_ruled "a Bash redirect into a tracked file"
	guard_on "$(payload Bash command 'git commit --no-verify -m x')"
	expect_ruled "git commit --no-verify at the root"
	[ -z "$(events)" ] && pass "R17 ($_mode): and none of the three is recorded for the gate" ||
		fail "R17 ($_mode): a refusal by the guard's rules was recorded: $(events)"
	guard_on "$NOT_JSON"
	expect_mode "$_mode" unparsed "R17 ($_mode): the mode in force, shown by a call it cannot parse"
done

# --- R23 ----------------------------------------------------------------------------
banner "R23 the-root-guard-s-own-suite-passes-with-root-guard-open-in-observe"
# Run from a checkout whose base sets the mode to observe, shown first to be
# observing; the suite's own fixtures hold no gates policy.
fixture own-suite observe
guard_on "$NOT_JSON"
expect_observed unparsed "R23: the checkout the suite runs from"
t_exec hermetic sh -c 'cd "$1" && exec sh "$2"' _ "$FIX" "$ROOT/tests/root-guard.test.sh"
if [ "$T_STATUS" = 0 ]; then
	pass "R23: tests/root-guard.test.sh passes there"
else
	fail "R23: tests/root-guard.test.sh fails there, exit $T_STATUS"
	printf '%s\n' "$T_OUT" | grep 'FAIL' | sed 's/^/        > /'
fi

# --- no agent CLI ran ----------------------------------------------------------------
banner "No agent CLI was started"
[ -s "$AGENT_LOG" ] && fail "an agent CLI stand-in was called: $(cat "$AGENT_LOG")" ||
	pass "no stand-in for claude, codex, gemini, opencode, cursor-agent or aider was called"

t_done "root-guard-open"
