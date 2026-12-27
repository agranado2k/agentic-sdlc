#!/bin/sh
# tests/port-agent-dispatch.test.sh — wave 4's agent dispatcher, moved into
# the program (PRD-18, T-125; port/R1, port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM PRINTS THE DISPATCHER'S LINES (port/R3). `agentic-sdlc
#   agent-dispatch` takes the sh dispatcher's arguments and gives its stdout,
#   stderr and exit status byte for byte — and beside the streams, what it
#   did: the stand-in worker's and service manager's calls, the decision
#   trace it wrote, and the scratch it left (none). THE REFERENCE is the sh
#   dispatcher as it was before the port: `scripts/` at REF_COMMIT (main, T-105
#   landed, before T-125), extracted with git into a fixture root of its own.
#   The program runs directly from a second fixture root, a copy of this
#   tree's `scripts/`, AGENTIC_SDLC_SCRIPT set as the forward sets it, so it
#   finds the tier resolver, the trace and the policy beside the file.
#
#   The cases: every caller error the argument loop and the policy reads can
#   give, the tier resolution (in-session exit 3, an agent harness with no
#   command, a model id outside the whitelist, a model with no flag, the
#   unreachable crossing, exit 69), every dry run's budget lines (derived on
#   the scope, scope-tasks and rlimit rungs, inherited, disabled, raised to the
#   floor, held to the ceiling, an explicit override), the prompt's assembly
#   (an editor header, an unclosed one, markers, unfilled markers, a --set-file),
#   the depth refusal (exit 4), and real dispatches: the worker's own status,
#   the budget verdicts (71 for a task or a memory ceiling, an unreadable
#   verdict, a scope refused at its pre-flight), the rlimit rung, a disabled and
#   an inherited budget, the timeout (124), the prompt kept as a trace blob, and
#   a stale scratch swept.
#
# - THE BUDGET RUNS IN THE PROGRAM (port/R3, T-125's "the budget library's
#   checks run in the program"). The budget cases again, the program run from
#   a fixture root whose `scripts/` holds NO budget.lib.sh, against the sh
#   dispatcher from a full one: the program reads its budget from the host and
#   the policy itself, never by sourcing the library.
#
# - THE FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh scripts/agent-dispatch.sh`
#   gives what the program run directly gives, on the same cases.
#
# - THE DISPATCHER'S FILE IS THE FORWARD (port/R2): its shebang, comments,
#   blanks, any one-line literal assignments, and ruling 5's one guarded exec
#   line last; with no program on PATH it prints the install line and exits
#   127. The inventory lists it `4 rust` and holds the tree.
#
# - THE BUDGET LIBRARY STAYS (the operator must confirm this reading — T-125
#   says the library "is removed" and that its "one sh caller is the agent
#   dispatcher"). tests/lib.sh sources scripts/budget.lib.sh for EVERY suite,
#   and exits 2 when the file is missing, so removing it turns every suite red
#   (port/R1 forbids changing tests/lib.sh). Nor can it become a function
#   forward: tests/lib.sh sets BUDGET_WHO and _budget_here as unexported shell
#   variables, which a program never sees, so `x tests/lib.sh:` lines would
#   become `x budget:`. So the library stays a sourceable sh file with its four
#   public functions, listed exactly `scripts/budget.lib.sh 4 sh` (the
#   inventory suite's R7 banner pins wave 4), until the operator rules where it
#   ends; its own suites still pass.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). Each suite that drives the
#   dispatcher or the library runs unchanged with the program first on PATH,
#   once the dispatcher is the forward. ONE READING the operator must confirm:
#   tests/agent-dispatch.test.sh has five bait legs that rewrite the sh
#   dispatcher's source with awk and FAIL when the line they hook is not there
#   ("the bait was not planted — …"). A forward has no such lines, so those
#   five FAIL lines cannot go away without changing the suite. This suite
#   accepts the dispatcher's suite when its FAIL lines are exactly those five
#   bait lines, or none — every other leg must pass. tests/trace.test.sh scans
#   the dispatcher's FILE TEXT for its `_dispatch_exit <n> <word>` and emit
#   words; a forward passes it only by keeping those words in its comments.
#
# HERMETIC. Every run is `env -i` with only what the case names: a scratch
# HOME, TMPDIR and TRACE_DIR emptied before each run, AGENTIC_SDLC_FEED=off, a
# fake host under AGENT_DISPATCH_HOST_ROOT, and stand-ins first on PATH for
# the agent harness (`worker`), the user service manager (`systemctl`,
# `systemd-run`, which open no scope) — no network, no model, no real scope.
# Run ids, timestamps and the scratch's random suffix are written as
# placeholders on both sides alike. The program is built here, from this tree,
# by tests/lib.sh's t_build_program: no cargo, or a failed build, FAILS every
# case naming why — never a skip. REF_COMMIT must be reachable: a shallow
# clone fails the reference banner, naming why.
#
# One banner per acceptance test, each named on T-125's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-agent-dispatch.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=dcf68f8b7c64b07c789da8c6c5b2c6434aa2c664
BASE_PATH=$PATH

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi

# path_without <name> [<path>] — <path> (BASE_PATH by default) with every
# directory holding an executable <name> taken out.
path_without() {
	_pw_out=
	_pw_ifs=$IFS
	IFS=:
	for _pw_d in ${2:-$BASE_PATH}; do
		[ -n "$_pw_d" ] || continue
		[ -x "$_pw_d/$1" ] && continue
		_pw_out="${_pw_out:+$_pw_out:}$_pw_d"
	done
	IFS=$_pw_ifs
	printf '%s\n' "$_pw_out"
}
# Any installed program is never reached. The host's own service manager is
# shadowed, never removed: every run puts a stand-in systemctl first on PATH,
# and only the stand-in manager's case reaches systemd-run (its own, first).
NOPROG_PATH=$(path_without agentic-sdlc)
PROGDIR="$SCRATCH/progbin"
mkdir -p "$PROGDIR"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
WITHPROG_PATH="$PROGDIR:$(path_without agentic-sdlc)"

HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# --- the reference: the sh dispatcher before the port ---------------------------
banner "Extract the sh dispatcher as it was before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts | tar -x -C "$REF"; then
	pass "scripts/ at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for f in agent-dispatch.sh budget.lib.sh; do
	[ -f "$REF/scripts/$f" ] && ! grep -q 'exec agentic-sdlc' "$REF/scripts/$f" &&
		pass "the reference $f is an sh body" || fail "no sh body for $f at REF_COMMIT"
done
# The program's roots: this tree's scripts/, and the same with no library.
PROG="$SCRATCH/prog"
NOLIB="$SCRATCH/nolib"
mkdir -p "$PROG" "$NOLIB"
cp -R "$ROOT/scripts" "$PROG/scripts"
cp -R "$ROOT/scripts" "$NOLIB/scripts"
rm -f "$NOLIB/scripts/budget.lib.sh"

# --- the stand-ins ----------------------------------------------------------------
STUB="$SCRATCH/stub"
mkdir -p "$STUB/bin" "$STUB/sd" "$STUB/nosd"
CALLS="$SCRATCH/calls"
# The agent harness: its argv, what the dispatcher handed it, its stdin.
cat >"$STUB/bin/worker" <<EOF
#!/bin/sh
printf 'worker %s\n' "\$*" >>'$CALLS'
echo "ARGV: \$*"
echo "depth=\${AGENT_DISPATCH_DEPTH-unset} tasks=\${AGENT_DISPATCH_BUDGET_TASKS-unset} memory=\${AGENT_DISPATCH_BUDGET_MEMORY_MIB-unset}"
echo "run=\${TRACE_RUN-unset} parent=\${TRACE_PARENT-unset} who=\${BUDGET_WHO-unset}"
echo "STDIN-BEGIN"
cat
echo "STDIN-END"
[ -z "\${W_SLEEP:-}" ] || sleep "\$W_SLEEP"
exit "\${W_EXIT:-0}"
EOF
# A user service manager that answers every probe and opens no scope: its
# systemd-run logs the call (the wrapper's text written <wrapper>), runs the
# command in place and writes the verdict the case asks for.
cat >"$STUB/sd/systemctl" <<EOF
#!/bin/sh
printf 'systemctl %s\n' "\$*" >>'$CALLS'
exit 0
EOF
cat >"$STUB/sd/systemd-run" <<EOF
#!/bin/sh
_log= _prev=
for _a; do
	if [ "\$_prev" = -c ]; then _log="\$_log <wrapper>"; else _log="\$_log \$_a"; fi
	_prev=\$_a
done
printf 'systemd-run%s\n' "\$_log" >>'$CALLS'
for _a; do _started=\${_verdict-}; _verdict=\${_cmd-}; _cmd=\$_a; done
if [ "\$_cmd" = true ]; then
	[ "\${SD_PROBE:-0}" = 0 ] && exit 0
	echo "Failed to start transient scope unit: refused by fixture" >&2
	exit 1
fi
: >"\$_started"
eval "\$_cmd"
_st=\$?
[ -n "\${SD_NOVERDICT:-}" ] || printf '%s %s %s\n' "\${SD_PM:-0}" "\${SD_OOM:-0}" "\$_st" >"\$_verdict"
exit "\$_st"
EOF
# No user service manager: the ladder falls to rlimits.
printf '#!/bin/sh\nprintf "systemctl %%s\\n" "$*" >>"%s"\nexit 1\n' "$CALLS" >"$STUB/nosd/systemctl"
chmod +x "$STUB/bin/worker" "$STUB/sd/systemctl" "$STUB/sd/systemd-run" "$STUB/nosd/systemctl"

# Fake hosts (tests/lib.sh's t_fake_host, then variations).
t_fake_host "$SCRATCH/host" 10008 2141820
H_SCOPE="$SCRATCH/host"
t_fake_host "$SCRATCH/host-tasks" 10008 2141820
echo 'cpu pids' >"$SCRATCH/host-tasks/sys/fs/cgroup/user.slice/user-1000.slice/session-1.scope/cgroup.controllers"
H_TASKS="$SCRATCH/host-tasks"
t_fake_host "$SCRATCH/host-big" 100000000 999999999
H_BIG="$SCRATCH/host-big"
t_fake_host "$SCRATCH/host-small" 100 100000
H_SMALL="$SCRATCH/host-small"
mkdir -p "$SCRATCH/host-bare/proc/self"
H_BARE="$SCRATCH/host-bare"

# --- the policies -----------------------------------------------------------------
CFGD="$SCRATCH/cfg"
mkdir -p "$CFGD"
cat >"$CFGD/base.sh" <<'EOF'
AGENT_HARNESSES='stub other gone envy'
AGENT_HARNESS_STUB_CMD='worker --flag {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_HARNESS_GONE_CMD='no-such-agent-cli {model_flag} < {prompt_file}'
AGENT_HARNESS_GONE_MODEL_FLAG='-m {model}'
AGENT_HARNESS_ENVY_CMD='FOO=1 BAR=2 worker {model_flag} < {prompt_file}'
AGENT_HARNESS_ENVY_MODEL_FLAG='--model={model}'
AGENT_TIER_IMPLEMENTER='stub:model-for-implementing'
AGENT_TIER_IMPLEMENTER_CONTENT='stub:model-for-prose'
AGENT_TIER_PLANNER='model-for-planning'
AGENT_TIER_REVIEWER='gone:model-for-reviewing'
AGENT_TIER_REVIEWER_JUDGE='envy:org/model-1.5:fast'
AGENT_TIER_MECHANICAL='stub:bad;id'
EOF
# cfg <name> <line>… — the base policy with lines added.
cfg() {
	_c_n=$1
	shift
	cp "$CFGD/base.sh" "$CFGD/$_c_n.sh"
	for _c_l; do printf '%s\n' "$_c_l" >>"$CFGD/$_c_n.sh"; done
}
cfg nocmd "AGENT_TIER_REVIEWER='other:model-x'"
cfg noflag "AGENT_HARNESS_STUB_MODEL_FLAG=''"
cfg nomodel "AGENT_TIER_IMPLEMENTER='stub:'"
cfg pct100 "AGENT_BUDGET_TASKS_PERCENT=100"
cfg floorhigh "AGENT_BUDGET_TASKS_FLOOR=5000" "AGENT_BUDGET_TASKS_CEILING=4000"
cfg membad "AGENT_BUDGET_MEMORY_PERCENT=half"
cfg memzero "AGENT_BUDGET_MEMORY_FLOOR_MIB=0"
cfg tuned "AGENT_BUDGET_TASKS_PERCENT=10" "AGENT_BUDGET_MEMORY_PERCENT=20" "AGENT_BUDGET_TASKS_CEILING=9000" "AGENT_BUDGET_MEMORY_CEILING_MIB=100000"
cfg maxzero "AGENT_DISPATCH_MAX_DEPTH=0"
cfg max5 "AGENT_DISPATCH_MAX_DEPTH=5"
cfg maxlong "AGENT_DISPATCH_MAX_DEPTH=1234567890"
cfg sweep2 "AGENT_DISPATCH_SWEEP_DAYS=2"
cfg sweepbad "AGENT_DISPATCH_SWEEP_DAYS=01"
cfg blob "AGENT_DISPATCH_TRACE_PROMPT=1"
cfg blobyes "AGENT_DISPATCH_TRACE_PROMPT=yes"

WORK="$SCRATCH/work"
mkdir -p "$WORK"
printf 'Do the one thing.\n' >"$WORK/prompt.md"
: >"$WORK/empty.md"
printf '<!--\neditor header\n-->\n\nThe body after the header.\n' >"$WORK/header.md"
printf '<!--\nan editor header that never closes\nThe body.\n' >"$WORK/header-open.md"
printf '<!--\nonly a header\n-->\n\n' >"$WORK/header-only.md"
printf 'Review %%%%BRANCH%%%% against %%%%BASE%%%%.\nThe diff:\n%%%%DIFF%%%%\nAnd %%%%LEFT%%%% unfilled.\n' >"$WORK/markers.md"
printf 'diff --git a/x b/x\n+one line\n' >"$WORK/diff.txt"
mkdir -p "$WORK/adir"

TMPD="$SCRATCH/tmp"
TD="$SCRATCH/trace"

# --- one run ----------------------------------------------------------------------
# The case's settings, read by run_to: C_CFG (a policy name), C_HOST, C_SD
# (sd or nosd — the stand-in service manager on PATH), C_ENV (assignments
# with no spaces), C_PREP (a function run first, after the reset).
# C_JOBNOISE=1 drops, from stderr, the job notice the shell prints when the
# timed path kills its worker ("Terminated" and the job's text after it, up
# to the next line of the dispatcher's own): it is the shell's, it races the
# kill, and it differs between two runs of the same sh dispatcher.
case_reset() { C_CFG=base C_HOST=$H_SCOPE C_SD=sd C_ENV= C_PREP= C_JOBNOISE=; }
case_reset

# norm <root> <file> — the file with the root, run ids, timestamps and the
# scratch's suffix written as placeholders.
norm() {
	[ -f "$2" ] || return 0
	sed -E -e "s#$1/#ROOT/#g" -e "s#$1\$#ROOT#g" \
		-e 's/[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9a-f]{8}/RUNID/g' \
		-e 's/"ts":"[^"]*"/"ts":"TS"/g' \
		-e 's/agent-dispatch([.-])[A-Za-z0-9]{6}/agent-dispatch\1XXXXXX/g' \
		"$2" >"$2.n" && mv "$2.n" "$2"
}

# run_to <prefix> <side: ref|prog|nolib|fwd> <args…> — one dispatch from the
# side's root, its streams, status, calls, trace and leftovers kept.
run_to() {
	_rt_p=$1 _rt_side=$2
	shift 2
	rm -rf "$TMPD" "$TD"
	mkdir -p "$TMPD" "$TD"
	: >"$CALLS"
	[ -z "$C_PREP" ] || "$C_PREP"
	case "$_rt_side" in
	ref) _rt_root=$REF ;;
	nolib) _rt_root=$NOLIB ;;
	*) _rt_root=$PROG ;;
	esac
	_rt_path="$STUB/$C_SD:$STUB/bin:$PROGDIR:$NOPROG_PATH"
	# shellcheck disable=SC2086 # C_ENV is a list of assignments
	case "$_rt_side" in
	ref | fwd)
		(cd "$WORK" && env -i PATH="$_rt_path" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" TMPDIR="$TMPD" \
			TRACE_DIR="$TD" AGENTS_CONFIG="$CFGD/$C_CFG.sh" AGENT_DISPATCH_HOST_ROOT="$C_HOST" LC_ALL=C \
			AGENTIC_SDLC_FEED=off GIT_CEILING_DIRECTORIES="$SCRATCH" AGENT_SUITE_BUDGET=off $C_ENV \
			sh "$_rt_root/scripts/agent-dispatch.sh" "$@") </dev/null >"$_rt_p.out" 2>"$_rt_p.err"
		;;
	*)
		(cd "$WORK" && env -i PATH="$_rt_path" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" TMPDIR="$TMPD" \
			TRACE_DIR="$TD" AGENTS_CONFIG="$CFGD/$C_CFG.sh" AGENT_DISPATCH_HOST_ROOT="$C_HOST" LC_ALL=C \
			AGENTIC_SDLC_FEED=off GIT_CEILING_DIRECTORIES="$SCRATCH" AGENT_SUITE_BUDGET=off $C_ENV \
			AGENTIC_SDLC_SCRIPT="$_rt_root/scripts/agent-dispatch.sh" "$BIN" agent-dispatch "$@") \
			</dev/null >"$_rt_p.out" 2>"$_rt_p.err"
		;;
	esac
	echo $? >"$_rt_p.status"
	cp "$CALLS" "$_rt_p.calls"
	cat "$TD"/events/*.jsonl >"$_rt_p.trace" 2>/dev/null || : >"$_rt_p.trace"
	(cd "$TD" && find . -type f | LC_ALL=C sort) >"$_rt_p.tfiles"
	(cd "$TMPD" && find . -mindepth 1 | LC_ALL=C sort) >"$_rt_p.left"
	for _rt_x in out err calls trace tfiles left; do norm "$_rt_root" "$_rt_p.$_rt_x"; done
	if [ -n "$C_JOBNOISE" ]; then
		awk '/^(Terminated|Killed)/ { skip = 1 } /^[ix!] +dispatch:/ { skip = 0 } !skip' "$_rt_p.err" >"$_rt_p.err.n" &&
			mv "$_rt_p.err.n" "$_rt_p.err"
	fi
	return 0
}

show() { sed 's/^/        > /' "$1" | head -12; }

SIDES="out err status calls trace tfiles left"
same_run() {
	for _sr_x in $SIDES; do cmp -s "$1.$_sr_x" "$2.$_sr_x" || return 1; done
	return 0
}
differ() {
	fail "$1: $2 and $4 differ (status $(cat "$3.status") vs $(cat "$5.status"))"
	for _df_s in $SIDES; do
		cmp -s "$3.$_df_s" "$5.$_df_s" && continue
		echo "        $2 $_df_s:"
		show "$3.$_df_s"
		echo "        $4 $_df_s:"
		show "$5.$_df_s"
	done
}

# c <label> <args…> — one case through PAIR_A and PAIR_B, compared, then the
# case settings reset.
PAIR_N=0
c() {
	_c_l=$1
	shift
	PAIR_N=$((PAIR_N + 1))
	run_to "$SCRATCH/p$PAIR_N.a" "$PAIR_A" "$@"
	run_to "$SCRATCH/p$PAIR_N.b" "$PAIR_B" "$@"
	if same_run "$SCRATCH/p$PAIR_N.a" "$SCRATCH/p$PAIR_N.b"; then
		pass "agent-dispatch: $_c_l (status $(cat "$SCRATCH/p$PAIR_N.a.status"))"
	else
		differ "agent-dispatch: $_c_l" "$PAIR_AN" "$SCRATCH/p$PAIR_N.a" "$PAIR_BN" "$SCRATCH/p$PAIR_N.b"
	fi
	REPLAYED=$((REPLAYED + 1))
	case_reset
}

stale_scratch() {
	mkdir -p "$TMPD/agent-dispatch.stale1" "$TMPD/agent-dispatch.fresh1" "$TMPD/unrelated.old"
	touch -t 200001010000 "$TMPD/agent-dispatch.stale1" "$TMPD/unrelated.old"
}

# budget_cases — every case whose answer the worker Budget decides.
budget_cases() {
	P='--prompt x'
	c "dry run, derived on the scope rung" implementer $P --dry-run
	C_HOST=$H_TASKS
	c "dry run, derived on the scope-tasks rung" implementer $P --dry-run
	C_SD=nosd
	c "dry run, derived on the rlimit rung" implementer $P --dry-run
	C_HOST=$H_BIG
	c "dry run, a host above both ceilings" implementer $P --dry-run
	C_HOST=$H_SMALL
	c "dry run, a host below both floors" implementer $P --dry-run
	C_HOST=$H_BARE C_SD=nosd
	c "dry run, a host with no cgroup and no meminfo" implementer $P --dry-run
	c "dry run, an explicit override" implementer $P --budget-tasks 300 --budget-memory 600 --dry-run
	c "dry run, an override below the floor" implementer $P --budget-tasks 10 --dry-run
	c "dry run, --no-budget" implementer $P --no-budget --dry-run
	C_ENV="AGENT_DISPATCH_BUDGET_TASKS=777 AGENT_DISPATCH_BUDGET_MEMORY_MIB=888"
	c "dry run, inherited from an outer dispatch" implementer $P --dry-run
	C_ENV="AGENT_DISPATCH_BUDGET_TASKS=777 AGENT_DISPATCH_BUDGET_MEMORY_MIB=888"
	c "dry run, inherited, and --no-budget cannot escape it" implementer $P --no-budget --dry-run
	C_ENV="AGENT_DISPATCH_BUDGET_TASKS=777"
	c "dry run, an outer budget with no memory" implementer $P --dry-run
	C_ENV="AGENT_DISPATCH_BUDGET_TASKS=7x7 AGENT_DISPATCH_BUDGET_MEMORY_MIB=888"
	c "an outer budget that is not a number" implementer $P --dry-run
	C_CFG=tuned
	c "dry run, a tuned budget policy" implementer $P --dry-run
	C_CFG=pct100
	c "a task percent of 100 is refused" implementer $P --dry-run
	C_CFG=floorhigh
	c "a floor above its ceiling is refused" implementer $P --dry-run
	C_CFG=membad
	c "a memory percent that is no number is refused" implementer $P --dry-run
	C_CFG=memzero
	c "a memory floor of 0 is refused" implementer $P --dry-run
	c "--budget-tasks 0" implementer $P --budget-tasks 0
	c "--budget-tasks 08" implementer $P --budget-tasks 08
	c "--budget-memory x" implementer $P --budget-memory x
	c "--budget-memory with no value" implementer $P --budget-memory
	c "--no-budget beside an override" implementer $P --no-budget --budget-tasks 300
	# Real dispatches, decided by the verdict.
	c "a dispatch on the scope rung, the worker's own 0" implementer --prompt 'Do it.'
	C_ENV=W_EXIT=7
	c "a dispatch on the scope rung, the worker's own 7" implementer --prompt 'Do it.'
	C_ENV=SD_PM=3
	c "a task ceiling hit is 71" implementer --prompt 'Do it.' --budget-tasks 300 --budget-memory 600
	C_ENV=SD_OOM=1
	c "a memory ceiling hit is 71" implementer --prompt 'Do it.' --budget-tasks 300 --budget-memory 600
	C_ENV="SD_NOVERDICT=1 W_EXIT=5"
	c "a verdict that cannot be read passes the worker's status" implementer --prompt 'Do it.'
	C_ENV="SD_PROBE=1"
	c "a scope refused at its pre-flight falls to the rlimit rung" implementer --prompt 'Do it.' --budget-tasks 100000 --budget-memory 65536
	C_HOST=$H_TASKS
	c "a dispatch on the scope-tasks rung" implementer --prompt 'Do it.'
	C_SD=nosd
	c "a dispatch on the rlimit rung" implementer --prompt 'Do it.' --budget-tasks 100000 --budget-memory 65536
	c "a dispatch with --no-budget" implementer --prompt 'Do it.' --no-budget
	C_ENV="AGENT_DISPATCH_BUDGET_TASKS=777 AGENT_DISPATCH_BUDGET_MEMORY_MIB=888"
	c "an inherited dispatch opens no scope" implementer --prompt 'Do it.'
	c "a timed dispatch that finishes in time" implementer --prompt 'Do it.' --timeout 30
	C_ENV="W_SLEEP=4" C_JOBNOISE=1
	c "a timed-out dispatch is 124" implementer --prompt 'Do it.' --no-budget --timeout 1
}

# dispatch_cases — every other case.
dispatch_cases() {
	P='--prompt x'
	# Caller errors.
	c "no arguments"
	c "an unknown option" implementer $P --frobnicate
	c "a third positional argument" implementer content extra $P
	c "no prompt" implementer
	c "--prompt with no value" implementer --prompt
	c "--prompt-file with no value" implementer --prompt-file
	c "--prompt-file and --prompt together" implementer --prompt-file "$WORK/prompt.md" $P
	c "a prompt file that does not exist" implementer --prompt-file "$WORK/absent.md"
	c "an empty prompt file" implementer --prompt-file "$WORK/empty.md"
	c "--set with no value" implementer $P --set
	c "--set with no =" implementer $P --set NAME
	c "--set with a bad name" implementer $P --set 1X=y
	c "--set twice for one name" implementer $P --set A=1 --set A=2
	c "--set-file with no =" implementer $P --set-file DIFF
	c "--set-file that does not exist" implementer $P --set-file "DIFF=$WORK/absent.txt"
	c "--set-file that is a directory" implementer $P --set-file "DIFF=$WORK/adir"
	c "--timeout with no value" implementer $P --timeout
	c "--timeout abc" implementer $P --timeout abc
	c "--timeout 0" implementer $P --timeout 0
	c "--timeout 007" implementer $P --timeout 007
	c "a --timeout that reaches the sweep age" implementer $P --timeout 86400
	C_CFG=sweep2
	c "a --timeout under a wider sweep age" implementer $P --timeout 86400 --dry-run
	C_CFG=sweepbad
	c "a sweep age with a leading zero" implementer $P --dry-run
	c "an unknown tier" architect $P
	c "an unknown domain" implementer nowhere $P --dry-run
	C_ENV="TMPDIR=/tmp/a;b"
	c "a temp location outside the allowed characters" implementer $P
	# Depth.
	C_ENV=AGENT_DISPATCH_DEPTH=abc
	c "a depth that is no number" implementer $P
	C_ENV=AGENT_DISPATCH_DEPTH=0
	c "depth 0" implementer $P
	C_ENV=AGENT_DISPATCH_DEPTH=2
	c "dry run at depth 2" implementer $P --dry-run
	C_ENV=AGENT_DISPATCH_DEPTH=3
	c "a dispatch at the maximum still runs" implementer --prompt 'Do it.'
	C_ENV=AGENT_DISPATCH_DEPTH=4
	c "one past the maximum is refused, exit 4, traced" implementer $P
	C_ENV=AGENT_DISPATCH_DEPTH=12345678901
	c "a depth of eleven digits" implementer $P
	C_CFG=maxzero
	c "a maximum depth of 0" implementer $P
	C_CFG=max5 C_ENV=AGENT_DISPATCH_DEPTH=5
	c "depth 5 under a maximum of 5" implementer $P --dry-run
	C_CFG=maxlong
	c "a maximum depth of ten digits" implementer $P
	# Resolution.
	c "a tier with no agent harness is exit 3 with its model" planner $P
	c "exit 3 in a domain" planner content $P
	c "a domain falling back to an unreachable harness, dry run" reviewer content $P --dry-run
	C_CFG=nocmd
	c "an agent harness the policy never says how to invoke" reviewer $P
	c "a model id outside the whitelist" mechanical $P
	C_CFG=noflag
	c "a model with no model flag" implementer $P
	C_CFG=nomodel
	c "an agent harness with no model" implementer $P --dry-run
	C_CFG=nomodel
	c "a dispatch with no model" implementer --prompt 'Do it.'
	c "the unreachable crossing is 69 with its model, traced" reviewer $P
	c "the unreachable crossing, dry run" reviewer $P --dry-run
	c "a command led by assignments, and a model with : and /" reviewer judge $P --dry-run
	c "a command led by assignments dispatches" reviewer judge --prompt 'Do it.'
	# The prompt.
	c "dry run, a domain" implementer content --prompt 'Write prose.' --dry-run
	c "dry run, a prompt file" implementer --prompt-file "$WORK/prompt.md" --dry-run
	c "dry run, an editor header stripped" implementer --prompt-file "$WORK/header.md" --dry-run
	c "dry run, an editor header never closed" implementer --prompt-file "$WORK/header-open.md" --dry-run
	c "a prompt that is only a header" implementer --prompt-file "$WORK/header-only.md"
	c "dry run, markers filled and one left" implementer --prompt-file "$WORK/markers.md" \
		--set BRANCH=feat/x --set 'BASE=main & more' --set-file "DIFF=$WORK/diff.txt" --dry-run
	c "a dispatch with markers" implementer --prompt-file "$WORK/markers.md" \
		--set BRANCH=feat/x --set BASE=main --set-file "DIFF=$WORK/diff.txt" --set LEFT=done
	c "dry run with a timeout" implementer $P --timeout 30 --dry-run
	# The trace.
	C_ENV="TRACE_RUN=run-of-the-skill TRACE_PARENT=run-of-the-grandparent"
	c "the worker is handed its run and this dispatch's" implementer content --prompt 'Trace this.'
	C_ENV=TRACE_RUN=run-of-the-skill
	c "a dispatch inside a run with no parent" implementer --prompt 'Trace this.'
	C_CFG=blob
	c "the prompt kept in the trace as a blob" implementer --prompt 'Keep this prompt.'
	C_CFG=blobyes
	c "a trace-prompt switch that is neither 1 nor empty" implementer $P
	C_PREP=stale_scratch
	c "a stale scratch is swept, a fresh one kept" implementer --prompt 'Do it.'
	C_PREP=stale_scratch
	c "a dry run sweeps nothing" implementer $P --dry-run
}

# --- R3 ------------------------------------------------------------------------
banner "R3 the-programs-agent-dispatch-prints-the-sh-dispatchers-lines-staged-files-and-trace"
PAIR_A=ref PAIR_AN="the sh dispatcher" PAIR_B=prog PAIR_BN="the program"
REPLAYED=0
dispatch_cases
budget_cases
[ "$REPLAYED" -ge 96 ] && pass "$REPLAYED cases replayed" || fail "only $REPLAYED cases replayed"
# The reference itself must have done the work, or every comparison above is
# two failures agreeing.
grep -q '^ARGV: --flag --model model-for-implementing' "$SCRATCH"/p*.a.out 2>/dev/null &&
	grep -q '"kind":"spawn.end"' "$SCRATCH"/p*.a.trace 2>/dev/null &&
	grep -q '^systemd-run --user --scope --unit=agent-dispatch-XXXXXX.scope' "$SCRATCH"/p*.a.calls 2>/dev/null &&
	pass "the reference dispatched a worker, traced its pair and opened a stand-in scope" ||
	fail "the reference never dispatched a worker, traced a spawn.end and opened a stand-in scope — the fixture is broken"

banner "R3 the-budget-runs-in-the-program-with-no-budget-library-beside-it"
PAIR_A=ref PAIR_AN="the sh dispatcher" PAIR_B=nolib PAIR_BN="the program with no budget.lib.sh"
REPLAYED=0
budget_cases
[ "$REPLAYED" -ge 30 ] && pass "$REPLAYED budget cases replayed" || fail "only $REPLAYED budget cases replayed"

banner "R3 the-dispatchers-forward-gives-what-the-program-gives"
PAIR_A=prog PAIR_AN="the program" PAIR_B=fwd PAIR_BN="the forward"
REPLAYED=0
dispatch_cases
budget_cases

# --- R2 ------------------------------------------------------------------------
INSTALL_NOTE="x agent-dispatch: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
FORWARD_EXEC='AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc agent-dispatch "$@"'

# is_forward <file> — 0 when the file is its shebang, comments, blanks, any
# one-line literal assignments and, last, ruling 5's one guarded exec line,
# with no function (the approved T-119 draft's rule, tests/port-trace.test.sh).
is_forward() {
	_if_f=$1
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	_if_last=$(printf '%s\n' "$_if_code" | tail -1)
	case $_if_last in *"$FORWARD_EXEC") ;; *) return 1 ;; esac
	case $_if_last in *"echo \"$INSTALL_NOTE\" >&2"*) ;; *) return 1 ;; esac
	case $_if_last in *'exit 127'*) ;; *) return 1 ;; esac
	printf '%s\n' "$_if_code" | grep -Eq '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)' && return 1
	printf '%s\n' "$_if_code" | sed '$d' | grep -Ev "^[A-Z_][A-Z0-9_]*=('[^']*'|[A-Za-z0-9_.:/-]*)\$" | grep -q . && return 1
	return 0
}

banner "R2 the-dispatchers-file-is-the-forward-and-its-sh-body-is-gone"
if is_forward "$ROOT/scripts/agent-dispatch.sh"; then
	pass "scripts/agent-dispatch.sh is the forward: one guarded exec line, no function"
else
	fail "scripts/agent-dispatch.sh is not the forward — its sh body is still there ($(grep -c '^[a-z_]*()' "$ROOT/scripts/agent-dispatch.sh") functions)"
fi
# With no program, the forward prints its install line and exits 127, and
# nothing reaches the stand-in worker.
: >"$CALLS"
(cd "$WORK" && env -i PATH="$STUB/nosd:$STUB/bin:$NOPROG_PATH" HOME="$HOMEDIR" TMPDIR="$TMPD" TRACE_DIR="$TD" \
	AGENTS_CONFIG="$CFGD/base.sh" AGENT_DISPATCH_HOST_ROOT="$H_SCOPE" AGENTIC_SDLC_FEED=off \
	sh "$ROOT/scripts/agent-dispatch.sh" implementer --prompt 'Do it.') </dev/null >"$SCRATCH/absent.out" 2>"$SCRATCH/absent.err"
st=$?
if [ "$st" = 127 ] && [ ! -s "$SCRATCH/absent.out" ] && [ "$(cat "$SCRATCH/absent.err")" = "$INSTALL_NOTE" ] && [ ! -s "$CALLS" ]; then
	pass "agent-dispatch.sh with no program: the one install line, exit 127, no worker run"
else
	fail "agent-dispatch.sh with no program: expected exit 127, the one line '$INSTALL_NOTE' and no worker run (got exit $st)"
	sed 's/^/        | /' "$SCRATCH/absent.err" | head -3
fi

banner "R2 the-inventory-lists-the-dispatcher-rust-and-the-budget-library-sh-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
grep -qx "scripts/agent-dispatch.sh 4 rust" "$INV" && pass "the inventory lists scripts/agent-dispatch.sh wave 4 rust" ||
	fail "the inventory does not list scripts/agent-dispatch.sh as '4 rust': $(grep '^scripts/agent-dispatch.sh ' "$INV")"
grep -qx "scripts/budget.lib.sh 4 sh" "$INV" && pass "the inventory still lists scripts/budget.lib.sh wave 4 sh" ||
	fail "the inventory does not list scripts/budget.lib.sh as '4 sh' — tests/lib.sh still sources it: $(grep '^scripts/budget.lib.sh ' "$INV")"
# The library stays: sourceable, its four public functions sh bodies.
if [ -f "$ROOT/scripts/budget.lib.sh" ] &&
	sh -c '_budget_here="$1"; . "$1/budget.lib.sh" && for f in budget_derive budget_run budget_verdict budget_inherited_bounds; do command -v "$f" >/dev/null || exit 1; done' lib "$ROOT/scripts" &&
	! grep -q 'agentic-sdlc budget-lib' "$ROOT/scripts/budget.lib.sh"; then
	pass "scripts/budget.lib.sh stays a sourceable sh library with its four functions"
else
	fail "scripts/budget.lib.sh is gone, does not define its four functions, or forwards to the program — tests/lib.sh sources it for every suite"
fi
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi

# --- R1 ------------------------------------------------------------------------
# The FAIL lines tests/agent-dispatch.test.sh prints when a bait leg finds no
# sh line to hook: the one leg family a forward cannot satisfy (see the header).
BAIT_FAILS="the bait was not planted — the timed path's INT trap line has moved
the gap bait was not planted — the timed path's INT trap line has moved
the bait was not planted — the dispatcher's scratch mktemp line has moved
the pre-spawn bait was not planted — _trace_spawn's write has moved
the post-end bait was not planted — the global EXIT trap line has moved"

# suite_against_forward <suite file> [bait] — the suite, unchanged, with the
# program first on PATH; it judges the program only once the dispatcher is
# the forward. With `bait`, a failing run whose FAIL lines are all bait lines
# is accepted.
suite_against_forward() {
	if ! is_forward "$ROOT/scripts/agent-dispatch.sh"; then
		fail "tests/$1: scripts/agent-dispatch.sh is not yet the forward, so the suite judges the sh body, not the program"
		return 0
	fi
	_sf_log="$SCRATCH/suite-$1.log"
	if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/$1" >"$_sf_log" 2>&1; then
		pass "tests/$1 passes, unchanged, against the forward"
		return 0
	fi
	if [ "${2:-}" = bait ]; then
		_sf_other=$(sed -n 's/^  FAIL  //p' "$_sf_log" | grep -vxF "$BAIT_FAILS")
		if [ -z "$_sf_other" ] && grep -q '^  FAIL  ' "$_sf_log"; then
			pass "tests/$1 fails, against the forward, only on its bait legs that rewrite the sh body"
			return 0
		fi
	fi
	fail "tests/$1 fails against the forward:"
	sed -n 's/^  FAIL  //p' "$_sf_log" | grep -vxF "$BAIT_FAILS" | head -8 | sed 's/^/        | /'
	tail -3 "$_sf_log" | sed 's/^/        | /'
}

banner "R1 the-dispatchers-and-the-budget-librarys-own-suites-pass-against-the-forward"
suite_against_forward agent-dispatch.test.sh bait
for s in budget-lib.test.sh suite-budget.test.sh; do suite_against_forward "$s"; done

banner "R1 each-suite-that-drives-the-dispatcher-passes-against-the-forward"
# The skill dispatcher's cascade and phase suites run it, the review replay's
# run, the vocabulary policy's usage check, and the trace's scan of its words.
for s in skill-cascade.test.sh skill-phase.test.sh replay-run.test.sh vocab-policy.test.sh trace.test.sh; do
	suite_against_forward "$s"
done

t_done
