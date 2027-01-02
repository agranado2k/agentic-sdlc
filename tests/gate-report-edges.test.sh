#!/bin/sh
# tests/gate-report-edges.test.sh — the gate report's edges beyond the
# approved acceptance suite, tests/gate-report.test.sh (factory ticket T-140,
# gates/R18 to R20; docs/specs/gates.md, "The gate report"):
#
# - a mode change made on a branch dates from the merge that brought it to
#   the base, not from the branch's commit (gates/R18);
# - a clone whose history does not reach the change lists every case and says
#   so; one that reaches it lists as a full clone does (gates/R18);
# - a policy commit the reader cannot read, a removal among them, is no mode
#   change (gates/R18);
# - right, wrong, right on one event records three rulings (gates/R19);
# - a ruling names who made it, `session` under an agent-harness marker and
#   `operator` otherwise, and only the operator's `right` readies a gate; a
#   ruling that names no one is not the operator's (gates/R19, gates/R20;
#   factory ticket T-247);
# - a ruling the report would not read back is not claimed: exit 1 (gates/R19);
# - a gate with no case is `not-ready: 0 unruled`, and a policy or a trace the
#   report cannot read gives no verdict line, exit 1 (gates/R20).
#
# THE SEAM: the built program's `gate report` and `gate rule` in a fixture
# repository, over a trace of dated fixture lines; no agent CLI is reached,
# and each is shadowed on PATH by a stand-in that logs its call.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/gate-report-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human

banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=''
fi
PROGDIR="$SCRATCH/prog"
AGENT_LOG="$SCRATCH/agent-calls.log"
mkdir -p "$PROGDIR" "$SCRATCH/home/state"
: >"$AGENT_LOG"
ln -s "${BIN:-/nonexistent/agentic-sdlc}" "$PROGDIR/agentic-sdlc"
for _cli in claude codex gemini opencode cursor-agent aider; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$_cli" "$AGENT_LOG" >"$PROGDIR/$_cli"
	chmod +x "$PROGDIR/$_cli"
done

# gate <report|rule> <argument…> — from $FIX, with the trace policy $TPOLICY,
# and with $MARKER, a NAME=value, in the environment when it is set.
MARKER=
gate() {
	t_exec env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID \
		PATH="$PROGDIR:$PATH" HOME="$SCRATCH/home" XDG_STATE_HOME="$SCRATCH/home/state" \
		AGENTIC_SDLC_FEED=off TRACE_CONFIG="$TPOLICY" ${MARKER:+"$MARKER"} \
		sh -c 'cd "$1" && shift && exec agentic-sdlc gate "$@"' _ "$FIX" "$@"
}

# at <date> <git argument…> — git in $FIX with both dates fixed.
at() {
	_at=$1
	shift
	GIT_AUTHOR_DATE="$_at" GIT_COMMITTER_DATE="$_at" git -C "$FIX" "$@"
}

# mode <date> <mode> — commit fixture-gate's mode on the current branch.
mode() {
	t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=$2
"
	git -C "$FIX" add -A
	at "$1" commit -q -m "chore: fixture-gate $2"
}

# observed <month> — one gate.observe of fixture-gate on that month's 15th.
observed() {
	mkdir -p "$TDIR/events"
	printf '{"v":1,"ts":"2026-%s-15T12:00:00Z","id":"2026%s15T120000Z-1-000000%s","kind":"gate.observe","subject":"tree:%s","outcome":"observed","data":{"gate":"fixture-gate","branch":"feat/x","cause":"missing"}}\n' \
		"$1" "$1" "$1" "$1" >>"$TDIR/events/2026-$1-15.jsonl"
}
id_of() { printf '2026%s15T120000Z-1-000000%s' "$1" "$1"; }

# fixture <name> — main holding the scripts the gate reaches and no gates
# policy yet, and a fresh trace.
fixture() {
	t_repo
	FIX=$REPO
	mkdir -p "$FIX/scripts"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$FIX/scripts/$_fs"
	done
	git -C "$FIX" add -A
	at 2026-01-01T00:00:00Z commit -q -m "chore: the kit's scripts"
	TDIR="$SCRATCH/trace-$1"
	TPOLICY="$SCRATCH/tpolicy-$1.sh"
	printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
}

# expect_cases <label> <month…> — the report lists exactly those cases.
expect_cases() {
	_ec_label=$1
	shift
	_ec_want=$(for _m in "$@"; do id_of "$_m"; echo; done)
	_ec_got=$(printf '%s\n' "$T_OUT" | sed -n 's/^\(2026[^ ]*\) .*/\1/p')
	[ "$_ec_got" = "$_ec_want" ] && pass "$_ec_label" ||
		fail "$_ec_label — listed: $(echo $_ec_got); stderr: $T_ERR"
}
expect_last() {
	_el=$(printf '%s\n' "$T_OUT" | tail -n1)
	[ "$_el" = "$1" ] && pass "$2" || fail "$2 — the last line is '$_el'; stderr: $T_ERR"
}

banner "gates/R18: a mode changed on a branch dates from its merge into the base"
fixture merged
mode 2026-02-01T00:00:00Z enforce
git -C "$FIX" checkout -q -b chore/observe
mode 2026-03-01T00:00:00Z observe
git -C "$FIX" checkout -q main
at 2026-05-01T00:00:00Z merge -q --no-ff -m "Merge chore/observe" chore/observe
observed 04
observed 06
gate report fixture-gate
expect_status 0 "gates/R18: the report exits 0"
expect_cases "gates/R18: only the case after the merge is listed" 06

banner "gates/R18: a clone that does not reach the change lists every case and says so"
fixture shallow
mode 2026-02-01T00:00:00Z enforce
mode 2026-05-01T00:00:00Z observe
at 2026-07-01T00:00:00Z commit -q --allow-empty -m "chore: later work"
observed 04
observed 06
gate report fixture-gate
expect_cases "gates/R18: the full clone lists the case since the change" 06
FULL=$FIX
FIX="$SCRATCH/shallow-1"
git clone -q --depth 1 "file://$FULL" "$FIX"
gate report fixture-gate
expect_cases "gates/R18: the shallow clone lists both" 04 06
expect_last "not-ready: 2 unruled" "gates/R20: and counts both"
expect_err_has "does not reach fixture-gate's last mode change" "gates/R18: and says why on stderr"
FIX="$SCRATCH/shallow-3"
git clone -q --depth 3 "file://$FULL" "$FIX"
gate report fixture-gate
expect_cases "gates/R18: a shallow clone that reaches the change lists as the full one does" 06
[ -z "$T_ERR" ] && pass "gates/R18: and says nothing on stderr" || fail "gates/R18: stderr: $T_ERR"

banner "gates/R18: a policy that arrived in the repository's first commit dates from it"
fixture first
git -C "$FIX" checkout -q --orphan first
mode 2026-05-01T00:00:00Z observe
git -C "$FIX" branch -q -M first main
observed 04
observed 06
gate report fixture-gate
expect_cases "gates/R18: only the case since the first commit is listed" 06
[ -z "$T_ERR" ] && pass "gates/R18: and nothing is said of a history out of reach" || fail "gates/R18: stderr: $T_ERR"

banner "gates/R18: a policy commit the reader cannot read is no mode change"
fixture unreadable
mode 2026-02-01T00:00:00Z enforce
mode 2026-03-01T00:00:00Z observe
mode 2026-05-01T00:00:00Z "'unclosed"
mode 2026-05-10T00:00:00Z observe
git -C "$FIX" rm -q scripts/gates.config.sh
at 2026-07-01T00:00:00Z commit -q -m "chore: the policy removed"
mode 2026-07-10T00:00:00Z observe
observed 02
observed 04
observed 06
observed 08
gate report fixture-gate
expect_cases "gates/R18: the cases since the last readable change are listed" 04 06 08

banner "gates/R19: right, wrong, right on one event records three rulings"
fixture thrice
mode 2026-02-01T00:00:00Z observe
observed 04
for _o in right right wrong right; do gate rule "$(id_of 04)" "$_o"; done
[ "$(cat "$TDIR"/events/*.jsonl | grep -c '"kind":"gate.ruling"')" = 3 ] &&
	pass "gates/R19: three rulings, the repeat unrecorded" ||
	fail "gates/R19: the trace holds: $(cat "$TDIR"/events/*.jsonl)"
gate report fixture-gate
expect_last "ready: enforce" "gates/R20: the latest, right, is the one counted"
gate rule "$(id_of 04)" maybe
expect_status 2 "gates/R19: a word that is neither right nor wrong is refused"

# expect_rulings <month> <label> <"outcome by"…> — the case's rulings, in order.
expect_rulings() {
	_er_id=$(id_of "$1")
	_er_label=$2
	shift 2
	_er_want=$(printf '%s\n' "$@")
	_er_got=$(cat "$TDIR"/events/*.jsonl | grep '"kind":"gate.ruling"' | grep "\"event\":\"$_er_id\"" |
		sed 's/.*"outcome":"\([^"]*\)".*"by":"\([^"]*\)".*/\1 \2/')
	[ "$_er_got" = "$_er_want" ] && pass "$_er_label" || fail "$_er_label — the trace holds: $_er_got"
}
# expect_case <month> <ruling> <label> — the case's report line ends with it.
expect_case() {
	_xc=$(printf '%s\n' "$T_OUT" | grep "^$(id_of "$1") ")
	case $_xc in *" 2026-$1-15 $2") pass "$3" ;; *) fail "$3 — the line is '$_xc'" ;; esac
}

banner "gates/R20: a session's right readies no gate, and the operator's after it does"
fixture ruler
mode 2026-02-01T00:00:00Z observe
observed 04
observed 06
for MARKER in CLAUDECODE=1 CODEX_THREAD_ID=t-1; do gate rule "$(id_of 04)" right; done
expect_status 0 "gates/R19: a session's ruling is taken"
gate rule "$(id_of 06)" right
expect_rulings 04 "gates/R19: under an agent-harness marker the ruling is by session, and its repeat unrecorded" "right session"
gate report fixture-gate
expect_case 04 "right session" "gates/R18: the case's line names the session as the ruler"
expect_last "not-ready: 2 unruled" "gates/R20: cases only a session ruled right count as unruled"
gate rule "$(id_of 04)" right operator
expect_status 2 "gates/R19: who ruled is never an argument"
MARKER=
gate rule "$(id_of 04)" right
expect_rulings 04 "gates/R19: the operator's same outcome after a session's is recorded" "right session" "right operator"
gate report fixture-gate
expect_case 04 "right operator" "gates/R18: the case's line names the operator"
expect_last "not-ready: 1 unruled" "gates/R20: the case only the session ruled is still unruled"
gate rule "$(id_of 06)" right
gate report fixture-gate
expect_last "ready: enforce" "gates/R20: every case ruled right by the operator is ready"
MARKER=CLAUDECODE=1
gate rule "$(id_of 04)" right
expect_rulings 04 "gates/R19: a session repeating the operator records nothing" "right session" "right operator"
gate rule "$(id_of 04)" wrong
gate report fixture-gate
expect_case 04 "wrong session" "gates/R18: a session's later wrong is the latest ruling"
expect_last "not-ready: 1 wrong" "gates/R20: and holds the gate back"
MARKER=

banner "gates/R20: a ruling that names no one is not the operator's"
fixture nobody
mode 2026-02-01T00:00:00Z observe
observed 04
printf '{"v":1,"ts":"2026-04-16T12:00:00Z","id":"20260416T120000Z-1-00000016","kind":"gate.ruling","subject":"gate:fixture-gate","outcome":"right","data":{"event":"%s"}}\n' \
	"$(id_of 04)" >>"$TDIR/events/2026-04-16.jsonl"
gate report fixture-gate
expect_case 04 "right unknown" "gates/R18: the case's line says the ruler is unknown"
expect_last "not-ready: 1 unruled" "gates/R20: and the case counts as unruled"
gate rule "$(id_of 04)" right
gate report fixture-gate
expect_case 04 "right operator" "gates/R19: the operator's same outcome after it is recorded"
expect_last "ready: enforce" "gates/R20: and readies the gate"

banner "gates/R19: a ruling that lands outside the trace the report reads is not claimed"
fixture elsewhere
printf "TRACE_DIR='%s'\n" "$TDIR" >"$FIX/scripts/trace.config.sh"
mode 2026-02-01T00:00:00Z observe
observed 04
git -C "$FIX" checkout -q -b feat/x
printf "TRACE_DIR='%s'\n" "$SCRATCH/trace-branch" >"$FIX/scripts/trace.config.sh"
TPOLICY=scripts/trace.config.sh
gate rule "$(id_of 04)" right
expect_status 1 "gates/R19: the branch's trace policy points elsewhere, so the command exits 1"
expect_err_has "was not recorded" "gates/R19: and says the ruling was not recorded"
gate report fixture-gate
expect_last "not-ready: 1 unruled" "gates/R20: and the case is still unruled"

banner "gates/R20: no case is not evidence, and no reading is no verdict"
fixture empty
mode 2026-02-01T00:00:00Z observe
mkdir -p "$TDIR/events"
gate report fixture-gate
expect_status 0 "gates/R20: a gate with no case is reported"
expect_last "not-ready: 0 unruled" "gates/R20: and is not ready"
observed 04
echo '{"v":1,"id":"torn","kind":"gate.observe","data":{"gate":"fixt' >>"$TDIR/events/2026-04-15.jsonl"
gate report fixture-gate
expect_status 1 "gates/R20: a torn gate event is no report"
expect_err_has "not JSON" "gates/R20: and stderr says so"
[ -z "$T_OUT" ] && pass "gates/R20: with no verdict line" || fail "gates/R20: stdout: $T_OUT"
rm "$TDIR/events/2026-04-15.jsonl"
observed 04
# A directory named as an event file cannot be read, by root either.
mkdir "$TDIR/events/2026-04-16.jsonl"
gate rule "$(id_of 04)" right
expect_status 1 "gates/R19: a trace with an event file it cannot read takes no ruling"
gate report fixture-gate
expect_status 1 "gates/R20: and gives no report"
expect_err_has "cannot read the trace" "gates/R20: and stderr says so"
[ -z "$T_OUT" ] && pass "gates/R20: with no verdict line on part of a trace" || fail "gates/R20: stdout: $T_OUT"
printf 'TRACE_DIR=\n' >"$TPOLICY"
gate report fixture-gate
expect_status 1 "gates/R20: an unconfigured trace is no report"
git -C "$FIX" rm -q scripts/gates.config.sh
at 2026-03-01T00:00:00Z commit -q -m "chore: the policy removed"
gate report fixture-gate
expect_status 1 "gates/R20: a policy the base does not hold is no report"
expect_err_has "missing scripts/gates.config.sh" "gates/R20: and stderr gives the reader's line"
gate report Fixture
expect_status 2 "gates/R18: a gate name out of shape is a caller error"

banner "No agent CLI was started"
[ -s "$AGENT_LOG" ] && fail "an agent CLI stand-in was called: $(cat "$AGENT_LOG")" || pass "no agent CLI stand-in was called"

t_done "gate-report-edges"
