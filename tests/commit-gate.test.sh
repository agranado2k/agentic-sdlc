#!/bin/sh
# tests/commit-gate.test.sh — the commit gate records each commit's
# Verified-by stamp and hands a missing or unknown one to its mode (PRD-19,
# factory ticket T-134).
#
# - gates/R10: a commit message carries one `Verified-by:` trailer whose words
#   come from the closed list `suite acceptance review verifier manual none`;
#   the field joins the vocabulary checker's fields, in the shipped policy
#   and in the checker's built-in defaults;
# - gates/R11: on every commit it judges, the commit gate records one
#   `commit.stamp` naming the commit's tree, `tree:<id>`, and the stamp's
#   words, or `missing`; in `off` it records nothing, `commit.stamp` included;
# - gates/R12: in `enforce` a missing stamp, or a word outside the list, is
#   refused, with one `gate.block` of cause `missing` or `unknown`;
# - gates/R14: the stamp `none` passes in every mode;
# - gates/R15: the shipped gates policy sets the commit gate to `observe`;
# - gates/R24: it judges every commit, an agent-harness marker set or not.
#
# THE SEAM: the commit-gate seam — `git commit` in a fixture repository whose
# hooks path holds this tree's `.githooks/commit-msg`, the one-line forward to
# the BUILT program, and whose base commit holds the gates policy; the
# commit's exit status, whether HEAD moved, and the trace directory
# afterwards. Nothing reads the program's internals, and no program
# subcommand is spelled here: the hook is the interface. The gate is named
# `commit-stamp` (GATE_COMMIT_STAMP, ADR-0058 clause 1's own example).
#
# Only commit-msg is wired in the fixture: the kit's pre-commit refuses an
# agent's commit from a main working copy, a rule this suite does not test.
#
# The program is built here, from this tree, by tests/lib.sh's
# t_build_program: no cargo, or a failed build, FAILS every case naming why —
# never a skip. Every agent CLI is shadowed on PATH by a stand-in that logs
# and exits 99; the suite fails if any is called.
#
# One banner per acceptance test, each named on T-134's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/commit-gate.test.sh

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
HOOK="$ROOT/.githooks/commit-msg"

banner "The commit gate is a commit-msg hook on the kit's hooks path"
[ -f "$HOOK" ] && pass ".githooks/commit-msg exists" || fail ".githooks/commit-msg is missing"
[ -x "$HOOK" ] && pass ".githooks/commit-msg is executable" || fail ".githooks/commit-msg is not executable"

# MARKER is empty for a human's commit, or an agent-harness marker assignment.
MARKER=''

# hermetic <cmd…> — the command with this suite's environment: no inherited
# trace identity, base or marker (MARKER adds one back), the release feed
# off, the scratch trace.
hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u GEMINI_CLI \
		-u CODEX_SANDBOX -u CODEX_SANDBOX_NETWORK_DISABLED -u CODEX_THREAD_ID \
		PATH="$GATE_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$TPOLICY" $MARKER "$@"
}

events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }
of() { events | grep "\"kind\":\"$1\"" || :; }
count() { of "$1" | grep -c . || :; }

# fixture <name> <base gates policy body|SHIPPED> — a repository on main whose
# base commit holds the kit scripts the gate reaches and that gates policy
# (SHIPPED: this tree's scripts/gates.config.sh), a branch feat/x checked out
# from it with this tree's commit-msg hook on its hooks path, and a fresh
# trace.
fixture() {
	t_repo
	FIX=$REPO
	mkdir -p "$FIX/scripts"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$FIX/scripts/$_fs"
	done
	if [ "$2" = SHIPPED ]; then
		cp "$ROOT/scripts/gates.config.sh" "$FIX/scripts/gates.config.sh"
	else
		t_write "$FIX" scripts/gates.config.sh "$2"
	fi
	t_commit "$FIX" "chore: base" >/dev/null
	git -C "$FIX" checkout -q -b feat/x
	mkdir -p "$FIX/.githooks"
	[ -f "$HOOK" ] && cp "$HOOK" "$FIX/.githooks/commit-msg" && chmod +x "$FIX/.githooks/commit-msg"
	git -C "$FIX" config core.hooksPath .githooks
	TDIR="$SCRATCH/trace-$1"
	TPOLICY="$SCRATCH/tpolicy-$1.sh"
	rm -rf "$TDIR"
	printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
	N=0
}

# try_commit <stamp|-> — stage a fresh change and commit it, with the trailer
# `Verified-by: <stamp>`, or with none for `-`. Keeps the status in T_STATUS,
# the tree the commit would carry in TREE, and whether HEAD moved in MOVED.
try_commit() {
	N=$((N + 1))
	printf 'change %s\n' "$N" >"$FIX/file-$N.txt"
	git -C "$FIX" add -A
	TREE=$(git -C "$FIX" write-tree)
	_tc_before=$(git -C "$FIX" rev-parse HEAD)
	if [ "$1" = - ]; then
		printf 'feat: change %s\n' "$N" >"$SCRATCH/msg"
	else
		printf 'feat: change %s\n\nVerified-by: %s\n' "$N" "$1" >"$SCRATCH/msg"
	fi
	t_exec hermetic git -C "$FIX" commit -q -F "$SCRATCH/msg"
	[ "$(git -C "$FIX" rev-parse HEAD)" = "$_tc_before" ] && MOVED=no || MOVED=yes
	[ "$MOVED" = no ] && git -C "$FIX" reset -q
	return 0
}

expect_count() { # <n> <label> <kind>
	_ec_n=$(count "$3")
	[ "$_ec_n" = "$1" ] && pass "$2" || fail "$2 — expected $1 $3, found $_ec_n: $(events)"
}

expect_landed() { # <label>
	[ "$T_STATUS" = 0 ] && [ "$MOVED" = yes ] && pass "$1" ||
		fail "$1 — status $T_STATUS, HEAD moved: $MOVED; $T_ERR"
}

expect_refused() { # <label>
	[ "$T_STATUS" != 0 ] && [ "$MOVED" = no ] && pass "$1" ||
		fail "$1 — status $T_STATUS, HEAD moved: $MOVED"
}

# expect_event_has <kind> <needle> <label> — the one event of that kind holds it.
expect_event_has() {
	_eh_line=$(of "$1")
	_t_has "$_eh_line" "$2" && pass "$3" || fail "$3 — the $1 lacks $2: ${_eh_line:-none recorded}"
}

# --- the cases, run as a human and again with a marker (gates/R24) --------------
# case_observe_missing <label prefix>
case_observe_missing() {
	fixture "$2-obs-missing" "GATE_COMMIT_STAMP=observe
"
	try_commit -
	expect_landed "$1: in observe, a commit with no stamp lands, exit 0"
	expect_count 1 "$1: exactly one gate.observe" gate.observe
	expect_event_has gate.observe '"gate":"commit-stamp"' "$1: the gate.observe names the gate commit-stamp"
	expect_event_has gate.observe '"cause":"missing"' "$1: the gate.observe's cause is missing"
	expect_count 1 "$1: exactly one commit.stamp" commit.stamp
	expect_event_has commit.stamp '"outcome":"missing"' "$1: the commit.stamp's outcome is missing"
	expect_event_has commit.stamp "\"subject\":\"tree:$(git -C "$FIX" rev-parse 'HEAD^{tree}')\"" \
		"$1: the commit.stamp names the committed tree"
}

case_enforce_missing() {
	fixture "$2-enf-missing" "GATE_COMMIT_STAMP=enforce
"
	try_commit -
	expect_refused "$1: in enforce, a commit with no stamp is refused and HEAD does not move"
	expect_count 1 "$1: exactly one gate.block" gate.block
	expect_event_has gate.block '"gate":"commit-stamp"' "$1: the gate.block names the gate commit-stamp"
	expect_event_has gate.block '"cause":"missing"' "$1: the gate.block's cause is missing"
	expect_event_has gate.block '"branch":"feat/x"' "$1: the gate.block names the branch"
}

case_enforce_unknown() {
	fixture "$2-enf-unknown" "GATE_COMMIT_STAMP=enforce
"
	try_commit tested
	expect_refused "$1: in enforce, Verified-by: tested is refused and HEAD does not move"
	expect_count 1 "$1: exactly one gate.block" gate.block
	expect_event_has gate.block '"cause":"unknown"' "$1: the gate.block's cause is unknown"
}

case_none_every_mode() {
	for _mode in observe enforce; do
		fixture "$2-none-$_mode" "GATE_COMMIT_STAMP=$_mode
"
		try_commit none
		expect_landed "$1: in $_mode, Verified-by: none lands, exit 0"
		expect_count 0 "$1: in $_mode, none records no gate.observe" gate.observe
		expect_count 0 "$1: in $_mode, none records no gate.block" gate.block
		expect_count 1 "$1: in $_mode, none records one commit.stamp" commit.stamp
		expect_event_has commit.stamp '"words":"none"' "$1: in $_mode, the commit.stamp's words are none"
	done
	fixture "$2-none-off" "GATE_COMMIT_STAMP=off
"
	try_commit none
	expect_landed "$1: in off, Verified-by: none lands, exit 0"
	[ -z "$(events)" ] && pass "$1: in off, none records nothing" || fail "$1: in off, none recorded: $(events)"
}

# --- R11 ----------------------------------------------------------------------------
banner "R11 in-observe-a-commit-with-no-stamp-exits-0-with-one-gate-observe-and-one-commit-stamp-missing"
case_observe_missing "R11" human

banner "R11 in-observe-a-known-stamp-records-one-commit-stamp-of-its-words-and-no-gate-observe"
fixture r11-known "GATE_COMMIT_STAMP=observe
"
try_commit review
expect_landed "R11: in observe, Verified-by: review lands, exit 0"
expect_count 0 "R11: a known stamp records no gate.observe" gate.observe
expect_count 1 "R11: exactly one commit.stamp" commit.stamp
expect_event_has commit.stamp '"outcome":"stamped"' "R11: the commit.stamp's outcome is stamped"
expect_event_has commit.stamp '"words":"review"' "R11: the commit.stamp's words are review"
expect_event_has commit.stamp "\"subject\":\"tree:$(git -C "$FIX" rev-parse 'HEAD^{tree}')\"" \
	"R11: the commit.stamp names the committed tree"

banner "R11 in-observe-an-unknown-word-exits-0-with-one-gate-observe-unknown-and-one-commit-stamp-unknown"
fixture r11-unknown "GATE_COMMIT_STAMP=observe
"
try_commit tested
expect_landed "R11: in observe, Verified-by: tested lands, exit 0"
expect_count 1 "R11: exactly one gate.observe" gate.observe
expect_event_has gate.observe '"cause":"unknown"' "R11: the gate.observe's cause is unknown"
expect_count 1 "R11: exactly one commit.stamp" commit.stamp
expect_event_has commit.stamp '"outcome":"unknown"' "R11: the commit.stamp's outcome is unknown"

banner "R11 in-off-or-with-no-gate-line-a-commit-with-no-stamp-exits-0-and-records-neither-event"
fixture r11-off "GATE_COMMIT_STAMP=off
"
try_commit -
expect_landed "R11: in off, a commit with no stamp lands, exit 0"
[ -z "$(events)" ] && pass "R11: in off, no gate.observe and no commit.stamp — nothing recorded" ||
	fail "R11: in off, the gate recorded: $(events)"
fixture r11-noline "GATE_OTHER_GATE=enforce
"
try_commit -
expect_landed "R11: with no commit-stamp line, a commit with no stamp lands, exit 0"
[ -z "$(events)" ] && pass "R11: with no line the gate is off — nothing recorded" ||
	fail "R11: with no line, the gate recorded: $(events)"

# --- R12 ----------------------------------------------------------------------------
banner "R12 in-enforce-a-missing-stamp-is-refused-with-one-gate-block-missing"
case_enforce_missing "R12" human

banner "R12 in-enforce-an-unknown-word-is-refused-with-one-gate-block-unknown"
case_enforce_unknown "R12" human

# --- R14 ----------------------------------------------------------------------------
banner "R14 none-passes-in-every-mode-with-no-gate-observe-or-gate-block"
case_none_every_mode "R14" human

# --- R15 ----------------------------------------------------------------------------
banner "R15 the-shipped-gates-policy-sets-the-commit-gate-to-observe-and-an-unstamped-commit-lands-recording-commit-stamp-missing"
if grep -qx 'GATE_COMMIT_STAMP=observe' "$ROOT/scripts/gates.config.sh"; then
	pass "R15: scripts/gates.config.sh ships GATE_COMMIT_STAMP=observe"
else
	fail "R15: scripts/gates.config.sh holds no line GATE_COMMIT_STAMP=observe"
fi
fixture r15-shipped SHIPPED
try_commit -
expect_landed "R15: under the shipped gates policy, a commit with no stamp lands, exit 0"
expect_count 1 "R15: one commit.stamp" commit.stamp
expect_event_has commit.stamp '"outcome":"missing"' "R15: the commit.stamp's outcome is missing"
expect_count 1 "R15: one gate.observe, the shipped mode observing" gate.observe

# --- R24 ----------------------------------------------------------------------------
banner "R24 every-case-gives-the-same-verdict-with-an-agent-harness-marker-set"
MARKER='CLAUDECODE=1'
case_observe_missing "R24 (CLAUDECODE=1)" agent
case_enforce_missing "R24 (CLAUDECODE=1)" agent
case_enforce_unknown "R24 (CLAUDECODE=1)" agent
case_none_every_mode "R24 (CLAUDECODE=1)" agent
MARKER=''

# --- R10 ----------------------------------------------------------------------------
banner "R10 the-vocabulary-checker-refuses-verified-by-tested-naming-the-field-and-accepts-each-of-the-six-words"
mkdir -p "$SCRATCH/bare"
cp "$ROOT/scripts/vocab.sh" "$SCRATCH/bare/vocab.sh"
for _where in policy defaults; do
	if [ "$_where" = policy ]; then _checker="$ROOT/scripts/vocab.sh"; else _checker="$SCRATCH/bare/vocab.sh"; fi
	t_exec env PATH="$GATE_PATH" AGENTIC_SDLC_FEED=off sh "$_checker" 'Verified-by: tested'
	expect_status 2 "R10 ($_where): Verified-by: tested is refused, exit 2"
	expect_err_has "verified-by" "R10 ($_where): the refusal names the field verified-by"
	for _w in suite acceptance review verifier manual none; do
		t_exec env PATH="$GATE_PATH" AGENTIC_SDLC_FEED=off sh "$_checker" "Verified-by: $_w"
		expect_status 0 "R10 ($_where): Verified-by: $_w is accepted"
	done
	t_exec env PATH="$GATE_PATH" AGENTIC_SDLC_FEED=off sh "$_checker" fields
	_t_has "$T_OUT" "verified-by" && pass "R10 ($_where): 'fields' names verified-by" ||
		fail "R10 ($_where): 'fields' does not name verified-by"
done

# --- no agent CLI ran ----------------------------------------------------------------
banner "No agent CLI was started"
[ -s "$AGENT_LOG" ] && fail "an agent CLI stand-in was called: $(cat "$AGENT_LOG")" ||
	pass "no stand-in for claude, codex, gemini, opencode, cursor-agent or aider was called"

t_done "commit-gate"
