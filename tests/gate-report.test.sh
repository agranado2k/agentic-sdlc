#!/bin/sh
# tests/gate-report.test.sh — the gate report lists a gate's would-have-
# blocked cases since its mode last changed, the operator rules on each, and
# the report says when the gate is ready for `enforce` (PRD-19, factory
# ticket T-140).
#
# - gates/R18: `agentic-sdlc gate report <gate>` lists each `gate.observe` of
#   that gate since its mode last changed in the gates policy at the base,
#   with its event, subject, reason, date and latest ruling;
# - gates/R19: `agentic-sdlc gate rule <event> right|wrong` records one
#   `gate.ruling` per event and outcome and nothing on a repeat; the latest
#   ruling of an event is the one the report shows; a ruling of an event that
#   is not a `gate.observe` is refused, exit 2;
# - gates/R20: the report's last line is `ready: enforce` only when every
#   listed case is ruled `right`, `not-ready: <n> wrong` when any is ruled
#   `wrong`, and `not-ready: <n> unruled` otherwise; the report changes no
#   policy.
#
# THE SEAM: the observe-report seam — the BUILT program's `gate report` and
# `gate rule`, run in a fixture repository whose gates policy has a history
# of commits on main with fixed dates, over a fixture trace: `gate.observe`
# events the mode switch writes now, and events written into the trace
# directory as fixture lines dated between those commits. The report's lines,
# its last line, the exit status of `gate rule` and the trace directory
# afterwards; nothing reads the program's internals.
#
# "Since its mode last changed" is read as: after the date of the newest
# commit on the base that changed the gate's own GATE_<NAME> value. A commit
# that changes another gate's line, or a branch commit not on the base, does
# not move it. The base is the switch's own default order (ADR-0058 clause
# 4): the fixture's branch has no remote, so the base is the local main.
# A case's line is found by its event id; the report's line format beyond
# that is the implementer's.
#
# The program is built here, from this tree, by tests/lib.sh's
# t_build_program: no cargo, or a failed build, FAILS every case naming why —
# never a skip. Every agent CLI is shadowed on PATH by a stand-in that logs
# and exits 99; the suite fails if any is called.
#
# One banner per acceptance test, each named on T-140's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/gate-report.test.sh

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

hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID \
		PATH="$GATE_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$TPOLICY" "$@"
}

# in_fix <cmd…> — the command, hermetic, from the fixture's top.
in_fix() { t_exec hermetic sh -c 'cd "$1" && shift && exec "$@"' _ "$FIX" "$@"; }

events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }
# rulings <event id> — how many gate.ruling events name that event.
rulings() { events | grep '"kind":"gate.ruling"' | grep -c "\"event\":\"$1\"" || :; }
all_rulings() { events | grep -c '"kind":"gate.ruling"' || :; }

# policy_commit <date> <body> — commit the gates policy on main at that date.
policy_commit() {
	t_write "$FIX" scripts/gates.config.sh "$2"
	git -C "$FIX" add -A
	GIT_AUTHOR_DATE="$1" GIT_COMMITTER_DATE="$1" git -C "$FIX" commit -q -m "chore: gates policy at $1"
}

# fixture <name> — a repository on main holding the kit scripts the switch
# reaches, its first gates policy commit dated 2026-01-01 naming fixture-gate
# and other-gate observe, and a fresh trace. The branch is left on main.
fixture() {
	t_repo
	FIX=$REPO
	mkdir -p "$FIX/scripts"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$FIX/scripts/$_fs"
	done
	policy_commit 2026-01-01T00:00:00Z "GATE_FIXTURE_GATE=observe
GATE_OTHER_GATE=observe
"
	TDIR="$SCRATCH/trace-$1"
	TPOLICY="$SCRATCH/tpolicy-$1.sh"
	rm -rf "$TDIR"
	printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
	N=0
}

# observe_now <gate> <cause> — one gate.observe written now by the mode
# switch, on feat/x, its subject a fresh tree; sets LAST_ID to its event id.
observe_now() {
	N=$((N + 1))
	_on_subject="tree:$(printf '%040d' "$N")"
	in_fix agentic-sdlc gate check "$1" --subject "$_on_subject" --branch feat/x --reason "$2" --base main
	LAST_ID=$(events | grep '"kind":"gate.observe"' | tail -n1 | sed -n 's/^{.*"id":"\([^"]*\)".*/\1/p')
	LAST_SUBJECT=$_on_subject
	LAST_DATE=$(events | grep '"kind":"gate.observe"' | tail -n1 | sed -n 's/^{.*"ts":"\([0-9-]*\)T.*/\1/p')
}

# fixture_event <date YYYY-MM-DD> <id> <kind> <outcome> <gate> <cause> <subject>
# — one event line, the writer's shape, in the trace's file for that date.
fixture_event() {
	mkdir -p "$TDIR/events"
	printf '{"v":1,"ts":"%sT12:00:00Z","id":"%s","kind":"%s","subject":"%s","outcome":"%s","data":{"gate":"%s","branch":"feat/x","cause":"%s"}}\n' \
		"$1" "$2" "$3" "$7" "$4" "$5" "$6" >>"$TDIR/events/$1.jsonl"
}

report() { in_fix agentic-sdlc gate report fixture-gate; }
last_line() { printf '%s\n' "$T_OUT" | tail -n1; }
line_of() { printf '%s\n' "$T_OUT" | grep -F -- "$1" || :; }

expect_listed() { # <id> <label>
	[ -n "$(line_of "$1")" ] && pass "$2" || fail "$2 — no report line names $1"
	[ -n "$(line_of "$1")" ] || { [ -n "$T_OUT" ] && printf '%s\n' "$T_OUT" | sed 's/^/        > /'; }
}
expect_unlisted() { # <id> <label>
	[ -z "$(line_of "$1")" ] && pass "$2" || fail "$2 — the report lists it: $(line_of "$1")"
}
expect_line_has() { # <id> <needle> <label>
	_lh=$(line_of "$1")
	_t_has "$_lh" "$2" && pass "$3" || fail "$3 — the line for $1 lacks '$2': ${_lh:-no line}"
}
expect_last() { # <want> <label>
	[ "$(last_line)" = "$1" ] && pass "$2" || fail "$2 — the last line is '$(last_line)'"
}

# --- R18 ----------------------------------------------------------------------------
banner "R18 only-the-cases-since-the-gates-mode-last-changed-at-the-base-are-listed-with-subject-reason-date-and-ruling"
fixture r18
observe_now fixture-gate missing
NOW_ID=$LAST_ID NOW_SUBJECT=$LAST_SUBJECT NOW_DATE=$LAST_DATE
observe_now other-gate missing
OTHER_NOW_ID=$LAST_ID
OLD_SUBJECT="tree:$(printf 'a%039d' 1)"
MID_SUBJECT="tree:$(printf 'b%039d' 2)"
fixture_event 2026-02-01 20260201T120000Z-1001-aaaa0001 gate.observe observed fixture-gate missing "$OLD_SUBJECT"
policy_commit 2026-03-01T00:00:00Z "GATE_FIXTURE_GATE=enforce
GATE_OTHER_GATE=observe
"
fixture_event 2026-04-01 20260401T120000Z-1002-aaaa0002 gate.block blocked fixture-gate missing "$OLD_SUBJECT"
policy_commit 2026-05-01T00:00:00Z "GATE_FIXTURE_GATE=observe
GATE_OTHER_GATE=observe
"
fixture_event 2026-06-01 20260601T120000Z-1003-aaaa0003 gate.observe observed fixture-gate unknown "$MID_SUBJECT"
policy_commit 2026-07-01T00:00:00Z "# another gate's line changes; fixture-gate's does not
GATE_FIXTURE_GATE=observe
GATE_OTHER_GATE=enforce
"
fixture_event 2026-08-01 20260801T120000Z-1004-aaaa0004 gate.observe observed other-gate missing "$MID_SUBJECT"
# A branch, off the base, that changes fixture-gate's mode: not the base.
git -C "$FIX" checkout -q -b feat/x
t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=enforce
GATE_OTHER_GATE=enforce
"
t_commit "$FIX" "chore: branch policy" >/dev/null

report
expect_listed 20260601T120000Z-1003-aaaa0003 "R18: the gate.observe after the mode's last change at the base (2026-05-01) is listed"
expect_listed "$NOW_ID" "R18: the gate.observe written now is listed"
expect_unlisted 20260201T120000Z-1001-aaaa0001 "R18: the gate.observe before the mode last changed is not listed"
expect_unlisted 20260401T120000Z-1002-aaaa0002 "R18: a gate.block is not listed"
expect_unlisted 20260801T120000Z-1004-aaaa0004 "R18: another gate's gate.observe is not listed"
expect_unlisted "$OTHER_NOW_ID" "R18: another gate's gate.observe written now is not listed"
expect_line_has 20260601T120000Z-1003-aaaa0003 "$MID_SUBJECT" "R18: the case's line names its subject"
expect_line_has 20260601T120000Z-1003-aaaa0003 unknown "R18: the case's line names its reason"
expect_line_has 20260601T120000Z-1003-aaaa0003 2026-06-01 "R18: the case's line names its date"
expect_line_has "$NOW_ID" "$NOW_SUBJECT" "R18: the case written now names its subject"
expect_line_has "$NOW_ID" missing "R18: the case written now names its reason"
expect_line_has "$NOW_ID" "${NOW_DATE:-no-date}" "R18: the case written now names its date"
in_fix agentic-sdlc gate rule "$NOW_ID" wrong
report
expect_line_has "$NOW_ID" wrong "R18: a ruled case's line names its ruling"

# --- R19 ----------------------------------------------------------------------------
banner "R19 a-repeat-ruling-records-nothing-and-the-latest-ruling-is-the-one-the-report-shows"
fixture r19-repeat
git -C "$FIX" checkout -q -b feat/x
observe_now fixture-gate missing
E1=$LAST_ID
in_fix agentic-sdlc gate rule "$E1" right
expect_status 0 "R19: a first ruling exits 0"
[ "$(rulings "$E1")" = 1 ] && pass "R19: it records one gate.ruling naming the event" ||
	fail "R19: expected 1 gate.ruling for $E1, found $(rulings "$E1"): $(events)"
_r=$(events | grep '"kind":"gate.ruling"' | tail -n1)
_t_has "$_r" '"outcome":"right"' && pass "R19: the gate.ruling's outcome is right" ||
	fail "R19: the gate.ruling lacks outcome right: ${_r:-none}"
_t_has "$_r" '"subject":"gate:fixture-gate"' && pass "R19: the gate.ruling's subject is gate:fixture-gate" ||
	fail "R19: the gate.ruling lacks subject gate:fixture-gate: ${_r:-none}"
in_fix agentic-sdlc gate rule "$E1" right
[ "$(rulings "$E1")" = 1 ] && pass "R19: the same event and outcome again records nothing" ||
	fail "R19: a repeat ruling recorded: $(rulings "$E1") gate.ruling for $E1"
in_fix agentic-sdlc gate rule "$E1" wrong
[ "$(rulings "$E1")" = 2 ] && pass "R19: the other outcome for the event records one more gate.ruling" ||
	fail "R19: expected 2 gate.ruling for $E1, found $(rulings "$E1")"
report
expect_line_has "$E1" wrong "R19: the report shows the latest ruling, wrong"
expect_last "not-ready: 1 wrong" "R19: and counts the case as wrong"

banner "R19 a-ruling-of-an-event-that-is-not-a-gate-observe-is-refused-exit-2-recording-nothing"
fixture r19-refused
git -C "$FIX" checkout -q -b feat/x
observe_now fixture-gate missing
OBS=$LAST_ID
fixture_event 2026-06-01 20260601T120000Z-2001-bbbb0001 gate.block blocked fixture-gate missing "tree:$(printf 'c%039d' 3)"
in_fix agentic-sdlc gate rule 20260601T120000Z-2001-bbbb0001 right
expect_status 2 "R19: ruling a gate.block is refused, exit 2"
in_fix agentic-sdlc gate rule 20260601T120000Z-2002-bbbb0002 right
expect_status 2 "R19: ruling an event id the trace does not hold is refused, exit 2"
# The control: in the same trace, ruling the gate.observe is taken, so the
# two refusals above are the rule's, not an unknown command's.
in_fix agentic-sdlc gate rule "$OBS" right
expect_status 0 "R19: the control — ruling the gate.observe in the same trace exits 0"
[ "$(all_rulings)" = 1 ] && [ "$(rulings "$OBS")" = 1 ] &&
	pass "R19: the trace holds the control's one gate.ruling and none for either refusal" ||
	fail "R19: expected only the control's gate.ruling, found: $(events | grep '"kind":"gate.ruling"')"

# --- R20 ----------------------------------------------------------------------------
banner "R20 every-listed-case-ruled-right-ends-ready-enforce-and-changes-no-policy"
fixture r20-ready
git -C "$FIX" checkout -q -b feat/x
observe_now fixture-gate missing
A=$LAST_ID
observe_now fixture-gate unknown
B=$LAST_ID
in_fix agentic-sdlc gate rule "$A" right
in_fix agentic-sdlc gate rule "$B" right
_before=$(git -C "$FIX" rev-parse HEAD)
report
expect_last "ready: enforce" "R20: both cases ruled right ends 'ready: enforce'"
[ "$(git -C "$FIX" rev-parse HEAD)" = "$_before" ] && [ -z "$(git -C "$FIX" status --porcelain)" ] &&
	[ "$(git -C "$FIX" show main:scripts/gates.config.sh)" = "$(cat "$FIX/scripts/gates.config.sh")" ] &&
	grep -qx 'GATE_FIXTURE_GATE=observe' "$FIX/scripts/gates.config.sh" &&
	pass "R20: the report changes no policy: no commit, a clean tree, fixture-gate still observe" ||
	fail "R20: the report moved the fixture: $(git -C "$FIX" status --porcelain)"

banner "R20 one-case-ruled-wrong-ends-not-ready-1-wrong"
fixture r20-wrong
git -C "$FIX" checkout -q -b feat/x
observe_now fixture-gate missing
A=$LAST_ID
observe_now fixture-gate unknown
B=$LAST_ID
in_fix agentic-sdlc gate rule "$A" right
in_fix agentic-sdlc gate rule "$B" wrong
report
expect_last "not-ready: 1 wrong" "R20: one right and one wrong ends 'not-ready: 1 wrong'"

banner "R20 two-unruled-cases-end-not-ready-2-unruled"
fixture r20-unruled
git -C "$FIX" checkout -q -b feat/x
observe_now fixture-gate missing
A=$LAST_ID
observe_now fixture-gate unknown
B=$LAST_ID
report
expect_listed "$A" "R20: the first unruled case is listed"
expect_listed "$B" "R20: the second unruled case is listed"
expect_last "not-ready: 2 unruled" "R20: two unruled cases end 'not-ready: 2 unruled'"

# --- no agent CLI ran ----------------------------------------------------------------
banner "No agent CLI was started"
[ -s "$AGENT_LOG" ] && fail "an agent CLI stand-in was called: $(cat "$AGENT_LOG")" ||
	pass "no stand-in for claude, codex, gemini, opencode, cursor-agent or aider was called"

t_done "gate-report"
