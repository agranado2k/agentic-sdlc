#!/bin/sh
# tests/gate-mode.test.sh — a gate reads its mode from the gates policy at the
# base branch and records its verdict by mode (PRD-19, factory ticket T-133).
#
# The mode switch is one program command,
#
#   agentic-sdlc gate check <gate> --subject <type:ref> --branch <name>
#                           --reason <cause> [--base <ref>]
#
# which a gate calls on a change it would block. It reads the gate's line,
# GATE_<NAME>=off|observe|enforce (the name upper-cased, `-` written `_`),
# from scripts/gates.config.sh AS THE BASE HAS IT, through the policy reader,
# and acts on the mode:
#
# - gates/R1: the kit keeps one gates policy, a judging file, each gate line
#   naming one of the three modes;
# - gates/R2: the mode is read at the base, never from the branch; with no
#   --base the base is POLICY_BASE, then origin/HEAD, then a local main, then
#   master (operator ruling Q3, 2026-12-15);
# - gates/R3: a policy missing or unreadable at the base, a mode word outside
#   the three, or no base at all runs the gate as `enforce`, and one stderr
#   line says so;
# - gates/R4: `off` exits 0 and records nothing — and so does a readable
#   policy with no line for the gate (operator ruling Q2, 2026-12-15);
# - gates/R5: `observe` exits 0 and records exactly one `gate.observe`;
# - gates/R6: `enforce` exits 1 and records exactly one `gate.block`.
#
# The trace accepts the new kinds with their declared outcomes and refuses any
# other outcome (exit 2, nothing written), and the cause is closed to the six
# the PRD names (operator ruling Q5, 2026-12-15).
#
# THE SEAMS: the BUILT program, driven through a fixture gate script in a
# fixture repository whose gates policy is committed at the base; the exit
# status, the stderr lines and the trace directory afterwards. Nothing reads
# the program's internals. The trace is configured by a scratch policy named
# in TRACE_CONFIG, and the program writes through the fixture's own
# scripts/trace.sh, as it does in a consumer.
#
# The program is built here, from this tree, by tests/lib.sh's
# t_build_program: no cargo, or a failed build, FAILS every case naming why —
# never a skip.
#
# One banner per acceptance test, each named on T-133's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/gate-mode.test.sh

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
	BUILD_WHY=''
else
	BUILD_WHY=$BIN BIN=''
	fail "$BUILD_WHY"
fi

# The program first on PATH: the fixture's trace.sh forwards its emits to it.
PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR"
ln -s "${BIN:-/nonexistent/agentic-sdlc}" "$PROGDIR/agentic-sdlc"
GATE_PATH="$PROGDIR:$PATH"
HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# The fixture gate: it judges every change blocked, for the cause `missing`,
# and hands the verdict to the mode switch. Extra arguments go to the switch.
GATE="$SCRATCH/gate.sh"
cat >"$GATE" <<'EOF'
#!/bin/sh
subject=$1 branch=$2
shift 2
exec agentic-sdlc gate check fixture-gate --subject "$subject" --branch "$branch" --reason missing "$@"
EOF

# hermetic <cmd…> — the command with this suite's environment: no inherited
# trace identity, no inherited base, the release feed off, the scratch trace.
hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u POLICY_BASE -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID \
		PATH="$GATE_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" AGENTIC_SDLC_FEED=off \
		TRACE_CONFIG="$TPOLICY" "$@"
}

# new_trace <name> — a fresh trace directory and the trace policy naming it.
new_trace() {
	TDIR="$SCRATCH/trace-$1"
	TPOLICY="$SCRATCH/tpolicy-$1.sh"
	rm -rf "$TDIR"
	printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
}

# events — every event line under TDIR; count <kind> — how many of a kind.
events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }
count() { events | grep -c "\"kind\":\"$1\"" || :; }

# fixture_scripts <repo> — the kit scripts a consumer's checkout carries that
# the mode switch reaches: the policy reader and the trace writer with its
# checkers. No gates policy: each case commits its own.
fixture_scripts() {
	mkdir -p "$1/scripts"
	for _fs in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_fs" "$1/scripts/$_fs"
	done
}

# fixture <name> <base policy body|NONE> — a repository on main whose base
# commit holds that gates policy (NONE: no gates policy at all), and a branch
# feat/x checked out from it. Sets FIX, SUBJECT and new_trace's TDIR.
fixture() {
	t_repo
	FIX=$REPO
	fixture_scripts "$FIX"
	[ "$2" = NONE ] || t_write "$FIX" scripts/gates.config.sh "$2"
	t_commit "$FIX" "chore: base" >/dev/null
	git -C "$FIX" checkout -q -b feat/x
	SUBJECT="tree:$(git -C "$FIX" write-tree)"
	new_trace "$1"
}

# on_branch <policy body> — the branch changes the gates policy, committed and
# in the working tree.
on_branch() {
	t_write "$FIX" scripts/gates.config.sh "$1"
	t_commit "$FIX" "chore: branch policy" >/dev/null
}

# run_gate [<switch argument>…] — the fixture gate in FIX, its streams and
# status kept by t_exec.
run_gate() {
	t_exec hermetic sh -c 'cd "$1" && shift && exec sh "$@"' _ "$FIX" "$GATE" "$SUBJECT" feat/x "$@"
}

# enforce_said — how many stderr lines say the gate fell back to enforce.
enforce_said() { printf '%s\n' "$T_ERR" | grep -c 'runs enforce' || :; }

expect_events() { # <kind> <n> <label>
	_ee_n=$(count "$1")
	[ "$_ee_n" = "$2" ] && pass "$3" || fail "$3 — expected $2 $1, found $_ee_n: $(events)"
}
expect_no_events() { # <label>
	[ -z "$(events)" ] && pass "$1" || fail "$1 — the trace holds: $(events)"
}

# --- R1 ----------------------------------------------------------------------------
banner "R1 the-shipped-gates-policy-is-a-judging-file-whose-every-gate-line-names-one-of-the-three-modes"
SHIPPED="$ROOT/scripts/gates.config.sh"
if [ -f "$SHIPPED" ]; then
	pass "R1: scripts/gates.config.sh exists"
	sh -n "$SHIPPED" 2>/dev/null && pass "R1: it parses as sh" || fail "R1: scripts/gates.config.sh fails sh -n"
	bad=$(sed -n 's/^\(GATE_[A-Z0-9_]*\)=//p' "$SHIPPED" | tr -d "'\"" | grep -vxE 'off|observe|enforce' || :)
	[ -z "$bad" ] && pass "R1: every GATE_ line names off, observe or enforce" ||
		fail "R1: a GATE_ line names a mode outside the three: $bad"
	other=$(grep -E '^[A-Za-z_][A-Za-z0-9_]*=' "$SHIPPED" | grep -vE '^GATE_[A-Z0-9_]+=' || :)
	[ -z "$other" ] && pass "R1: it assigns nothing but GATE_ lines" ||
		fail "R1: it assigns something other than a gate's mode: $other"
else
	fail "R1: scripts/gates.config.sh is missing"
fi
[ ! -e "$ROOT/scripts/gates.kit.config.sh" ] && pass "R1: the gates policy has no kit twin" ||
	fail "R1: scripts/gates.kit.config.sh exists — the gates policy has no kit twin"
# The policy reader takes it as a judging file at a base.
t_repo
fixture_scripts "$REPO"
[ -f "$SHIPPED" ] && cp "$SHIPPED" "$REPO/scripts/gates.config.sh"
t_commit "$REPO" "chore: shipped policy" >/dev/null
t_exec sh -c 'cd "$1" && sh scripts/policy.sh read scripts/gates.config.sh --base main' _ "$REPO"
expect_status 0 "R1: the policy reader reads the shipped gates policy at the base"

# --- R2 ----------------------------------------------------------------------------
banner "R2 the-mode-is-read-at-the-base-and-a-policy-changed-only-on-the-branch-does-not-change-it"
fixture r2-observe "GATE_FIXTURE_GATE=observe
"
on_branch "GATE_FIXTURE_GATE=off
"
run_gate --base main
expect_status 0 "R2: base observe, branch off: the change passes"
expect_events gate.observe 1 "R2: base observe, branch off: one gate.observe — the base's mode"

fixture r2-off "GATE_FIXTURE_GATE=off
"
on_branch "GATE_FIXTURE_GATE=enforce
"
run_gate --base main
expect_status 0 "R2: base off, branch enforce: the change passes"
expect_no_events "R2: base off, branch enforce: nothing is recorded — the base's mode"

fixture r2-dirty "GATE_FIXTURE_GATE=observe
"
t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=enforce
"
run_gate --base main
expect_status 0 "R2: an uncommitted enforce in the working tree does not change the base's observe"

banner "R2 with-no-base-named-the-mode-is-read-at-POLICY_BASE-then-origin-HEAD-then-main-then-master"
# POLICY_BASE, when no --base is named.
fixture r2-pb "GATE_FIXTURE_GATE=observe
"
git -C "$FIX" checkout -q -b side main
t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=enforce
"
t_commit "$FIX" "chore: side policy" >/dev/null
git -C "$FIX" tag pb
git -C "$FIX" checkout -q feat/x
t_exec hermetic env POLICY_BASE=pb sh -c 'cd "$1" && shift && exec sh "$@"' _ "$FIX" "$GATE" "$SUBJECT" feat/x
expect_status 1 "R2: POLICY_BASE=pb (enforce there) is the base when no --base is named"
expect_events gate.block 1 "R2: and the block is recorded"
new_trace r2-pb-named
t_exec hermetic env POLICY_BASE=pb sh -c 'cd "$1" && shift && exec sh "$@"' _ "$FIX" "$GATE" "$SUBJECT" feat/x --base main
expect_status 0 "R2: a named --base main (observe) wins over POLICY_BASE"
expect_events gate.observe 1 "R2: and the base's observe is recorded"

# origin/HEAD before a local main.
t_repo
UP=$REPO
fixture_scripts "$UP"
t_write "$UP" scripts/gates.config.sh "GATE_FIXTURE_GATE=observe
"
t_commit "$UP" "chore: upstream policy" >/dev/null
FIX="$SCRATCH/clone"
git clone -q "$UP" "$FIX"
git -C "$FIX" config user.name "Guard Fixture"
git -C "$FIX" config user.email "fixture@example.invalid"
git -C "$FIX" config commit.gpgsign false
git -C "$FIX" config core.hooksPath .git/no-such-hooks
t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=off
"
t_commit "$FIX" "chore: local main policy" >/dev/null
git -C "$FIX" checkout -q -b feat/x
SUBJECT="tree:$(git -C "$FIX" write-tree)"
new_trace r2-origin
run_gate
expect_status 0 "R2: origin/HEAD (observe) is the base over a local main (off): the change passes"
expect_events gate.observe 1 "R2: origin/HEAD's observe is recorded, not the local main's off"

# A local main, with no origin.
fixture r2-main "GATE_FIXTURE_GATE=observe
"
run_gate
expect_status 0 "R2: with no origin, the local main (observe) is the base"
expect_events gate.observe 1 "R2: the local main's observe is recorded"

# main before master.
fixture r2-main-master "GATE_FIXTURE_GATE=observe
"
git -C "$FIX" branch master main
git -C "$FIX" checkout -q master
t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=off
"
t_commit "$FIX" "chore: master policy" >/dev/null
git -C "$FIX" checkout -q feat/x
run_gate
expect_events gate.observe 1 "R2: main (observe) is the base over master (off)"

# master, when there is no main.
FIX=$(mktemp -d "$SCRATCH/master.XXXXXX")
git -C "$FIX" init -q -b master
git -C "$FIX" config user.name "Guard Fixture"
git -C "$FIX" config user.email "fixture@example.invalid"
git -C "$FIX" config commit.gpgsign false
git -C "$FIX" config core.hooksPath .git/no-such-hooks
fixture_scripts "$FIX"
t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=observe
"
t_commit "$FIX" "chore: master base" >/dev/null
git -C "$FIX" checkout -q -b feat/x
SUBJECT="tree:$(git -C "$FIX" write-tree)"
new_trace r2-master
run_gate
expect_status 0 "R2: with no origin and no main, master (observe) is the base"
expect_events gate.observe 1 "R2: master's observe is recorded"

# --- R3 ----------------------------------------------------------------------------
banner "R3 a-policy-missing-unreadable-or-naming-a-bad-mode-runs-the-gate-as-enforce-and-says-so-on-stderr"
# r3_case <name> <label> — after the fixture is set up: enforce, one block,
# one stderr line saying so.
r3_case() {
	run_gate "$@"
	expect_status 1 "R3: $R3_LABEL: the gate runs as enforce"
	expect_events gate.block 1 "R3: $R3_LABEL: one gate.block"
	_r3_n=$(enforce_said)
	[ "$_r3_n" = 1 ] && pass "R3: $R3_LABEL: one stderr line says the gate runs enforce" ||
		fail "R3: $R3_LABEL: expected one 'runs enforce' line on stderr, found $_r3_n: $T_ERR"
	_t_has "$T_ERR" fixture-gate && pass "R3: $R3_LABEL: the line names the gate" ||
		fail "R3: $R3_LABEL: stderr does not name fixture-gate: $T_ERR"
}

fixture r3-missing NONE
on_branch "GATE_FIXTURE_GATE=off
"
R3_LABEL="the policy is missing at the base (present only on the branch)"
r3_case --base main

fixture r3-invalid "GATE_FIXTURE_GATE=observe
if then
"
R3_LABEL="the policy fails the policy reader (sh -n) at the base"
r3_case --base main

fixture r3-word "GATE_FIXTURE_GATE=audit
"
R3_LABEL="the policy names the mode word audit"
r3_case --base main

fixture r3-empty "GATE_FIXTURE_GATE=
"
R3_LABEL="the policy names an empty mode"
r3_case --base main

fixture r3-noref "GATE_FIXTURE_GATE=observe
"
R3_LABEL="the named base is no commit here"
r3_case --base no-such-ref

FIX=$(mktemp -d "$SCRATCH/trunk.XXXXXX")
git -C "$FIX" init -q -b trunk
git -C "$FIX" config user.name "Guard Fixture"
git -C "$FIX" config user.email "fixture@example.invalid"
git -C "$FIX" config commit.gpgsign false
git -C "$FIX" config core.hooksPath .git/no-such-hooks
fixture_scripts "$FIX"
t_write "$FIX" scripts/gates.config.sh "GATE_FIXTURE_GATE=observe
"
t_commit "$FIX" "chore: trunk base" >/dev/null
git -C "$FIX" checkout -q -b feat/x
SUBJECT="tree:$(git -C "$FIX" write-tree)"
new_trace r3-nobase
R3_LABEL="no --base, no POLICY_BASE, no origin/HEAD, main or master"
r3_case

fixture r3-ok "GATE_FIXTURE_GATE=enforce
"
run_gate --base main
_n=$(enforce_said)
[ "$_n" = 0 ] && pass "R3: a readable enforce says nothing about falling back" ||
	fail "R3: a readable enforce printed a 'runs enforce' line: $T_ERR"

# --- R4 ----------------------------------------------------------------------------
banner "R4 off-lets-the-change-through-and-records-nothing"
fixture r4-off "GATE_FIXTURE_GATE=off
"
run_gate --base main
expect_status 0 "R4: off exits 0"
expect_no_events "R4: off records nothing"
fixture r4-quoted "GATE_FIXTURE_GATE='off'
"
run_gate --base main
expect_status 0 "R4: a quoted 'off' exits 0"
expect_no_events "R4: a quoted 'off' records nothing"

banner "R4 a-readable-policy-with-no-line-for-the-gate-runs-it-off"
fixture r4-unlisted "# no gate is named here yet
GATE_OTHER_GATE=enforce
"
run_gate --base main
expect_status 0 "R4: a gate the readable policy names no line for exits 0"
expect_no_events "R4: and records nothing"
_n=$(enforce_said)
[ "$_n" = 0 ] && pass "R4: and says nothing about enforce" || fail "R4: an unlisted gate printed 'runs enforce': $T_ERR"

# --- R5 ----------------------------------------------------------------------------
banner "R5 observe-lets-the-change-through-and-records-one-gate-observe-naming-the-gate-the-subject-and-the-cause"
fixture r5-observe "GATE_FIXTURE_GATE=observe
"
run_gate --base main
expect_status 0 "R5: observe exits 0"
expect_events gate.observe 1 "R5: exactly one gate.observe"
expect_events gate.block 0 "R5: no gate.block"
[ "$(events | wc -l | tr -d ' ')" = 1 ] && pass "R5: and no other event" || fail "R5: more than one event: $(events)"
line=$(events | grep '"kind":"gate.observe"' || :)
for want in "\"subject\":\"$SUBJECT\"" '"outcome":"observed"' '"gate":"fixture-gate"' '"cause":"missing"'; do
	_t_has "$line" "$want" && pass "R5: the gate.observe carries $want" ||
		fail "R5: the gate.observe lacks $want: $line"
done

banner "R5 the-trace-accepts-each-new-kind-with-its-declared-outcomes-and-refuses-another-outcome"
# Each new kind, an outcome it declares, and the fields it requires.
KINDS_OK='gate.observe|observed|subject=tree:0123456789abcdef0123456789abcdef01234567 data.gate=fixture-gate data.cause=missing
gate.block|blocked|subject=tree:0123456789abcdef0123456789abcdef01234567 data.gate=fixture-gate data.branch=feat/x data.cause=unbacked
gate.pass|passed|subject=tree:0123456789abcdef0123456789abcdef01234567 data.gate=fixture-gate data.branch=feat/x
gate.escape|escaped|subject=tree:0123456789abcdef0123456789abcdef01234567 data.gate=fixture-gate data.branch=feat/x data.blocks=20261215T000000Z-1-aaaaaaaa,20261215T000001Z-1-bbbbbbbb
gate.ruling|right|subject=gate:fixture-gate data.event=20261215T000000Z-1-aaaaaaaa
gate.ruling|wrong|subject=gate:fixture-gate data.event=20261215T000000Z-1-aaaaaaaa
commit.stamp|stamped|subject=tree:0123456789abcdef0123456789abcdef01234567 data.words=suite,review
commit.stamp|missing|subject=tree:0123456789abcdef0123456789abcdef01234567
commit.stamp|unknown|subject=tree:0123456789abcdef0123456789abcdef01234567 data.words=tested
suite.run|pass|subject=tree:0123456789abcdef0123456789abcdef01234567
suite.run|fail|subject=tree:0123456789abcdef0123456789abcdef01234567'
printf '%s\n' "$KINDS_OK" >"$SCRATCH/kinds"
while IFS='|' read -r kind outcome fields; do
	new_trace "kind-$kind-$outcome"
	# shellcheck disable=SC2086 # the fields are words on purpose
	t_exec hermetic sh "$ROOT/scripts/trace.sh" emit kind="$kind" outcome="$outcome" $fields
	expect_status 0 "R5: the trace accepts $kind outcome=$outcome"
	expect_events "$kind" 1 "R5: and writes one $kind"
	new_trace "kind-$kind-$outcome-bad"
	# shellcheck disable=SC2086
	t_exec hermetic sh "$ROOT/scripts/trace.sh" emit kind="$kind" outcome=bogus $fields
	expect_status 2 "R5: the trace refuses $kind outcome=bogus, exit 2"
	expect_err_has "$kind: outcome 'bogus' is not one of" "R5: the refusal is the outcome's, not the kind's"
	expect_no_events "R5: and writes nothing for $kind outcome=bogus"
done <"$SCRATCH/kinds"
new_trace kind-cause-bad
t_exec hermetic sh "$ROOT/scripts/trace.sh" emit kind=gate.observe outcome=observed \
	subject=tree:0123456789abcdef0123456789abcdef01234567 data.gate=fixture-gate data.cause=bogus
expect_status 2 "R5: the trace refuses a gate.observe whose cause is outside the six, exit 2"
expect_err_has "gate.observe: data.cause 'bogus' is not" "R5: the refusal is the cause's shape"
expect_no_events "R5: and writes nothing"

# --- R6 ----------------------------------------------------------------------------
banner "R6 enforce-refuses-the-change-and-records-one-gate-block-naming-the-gate-the-branch-and-the-cause"
fixture r6-enforce "GATE_FIXTURE_GATE=enforce
"
run_gate --base main
expect_status 1 "R6: enforce exits 1"
expect_events gate.block 1 "R6: exactly one gate.block"
expect_events gate.observe 0 "R6: no gate.observe"
[ "$(events | wc -l | tr -d ' ')" = 1 ] && pass "R6: and no other event" || fail "R6: more than one event: $(events)"
line=$(events | grep '"kind":"gate.block"' || :)
for want in '"outcome":"blocked"' '"gate":"fixture-gate"' '"branch":"feat/x"' '"cause":"missing"'; do
	_t_has "$line" "$want" && pass "R6: the gate.block carries $want" ||
		fail "R6: the gate.block lacks $want: $line"
done

banner "R6 a-cause-outside-the-closed-list-is-refused-exit-2-and-nothing-is-written"
fixture r6-cause "GATE_FIXTURE_GATE=enforce
"
t_exec hermetic sh -c 'cd "$1" && shift && exec "$@"' _ "$FIX" agentic-sdlc gate check fixture-gate \
	--subject "$SUBJECT" --branch feat/x --reason bogus --base main
expect_status 2 "R6: a cause outside missing, unknown, unbacked, unparsed, unresolved, unloaded is exit 2"
expect_err_has "bogus" "R6: the refusal names the cause"
expect_err_lacks "usage:" "R6: the refusal is the switch's, not the program's usage"
expect_no_events "R6: and nothing is written"
for cause in missing unknown unbacked unparsed unresolved unloaded; do
	new_trace "r6-cause-$cause"
	t_exec hermetic sh -c 'cd "$1" && shift && exec "$@"' _ "$FIX" agentic-sdlc gate check fixture-gate \
		--subject "$SUBJECT" --branch feat/x --reason "$cause" --base main
	expect_status 1 "R6: the cause $cause is accepted and blocked in enforce"
done

t_done "gate-mode"
