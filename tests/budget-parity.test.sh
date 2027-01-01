#!/bin/sh
# tests/budget-parity.test.sh — the worker Budget's two homes say the same.
#
# The program derives and judges a dispatch's budget (src/budget.rs, T-125),
# and scripts/budget.lib.sh does both for the test harness, which confines
# every suite with it (docs/specs/port.md, ruling 11). T-125's own suite
# compares the program with the dispatcher at a frozen commit, so it cannot
# see today's library move. This one runs TODAY's library and the program on
# the same fake hosts, policies and counters, and compares the numbers, the
# refusals, the verdicts, the scope properties, the counters the scope's
# wrapper reads and the rlimits: one of those changed in one home alone is red.
#
# The program is the agentic-sdlc on PATH, as for every suite whose tool is a
# forward. No leg opens a real scope or starts an agent CLI.
#
# Usage: sh tests/budget-parity.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=./lib.sh
. "$KIT/tests/lib.sh"
t_init
unset AGENT_DISPATCH_BUDGET_TASKS AGENT_DISPATCH_BUDGET_MEMORY_MIB

WORKER="$SCRATCH/worker"
printf '#!/bin/sh\ncat >/dev/null\nexit 5\n' >"$WORKER"
NOSD="$SCRATCH/sd-no"
t_no_user_manager "$NOSD"
SD="$SCRATCH/sd-yes"
mkdir -p "$SD"
printf '#!/bin/sh\nexit 0\n' >"$SD/systemctl"
# The scope's wrapper, cut short unless OWN_CGROUP names a fake one: log the properties the scope was asked for,
# run the command, then leave FAKE_VERDICT as
# the counters it read. Its last three arguments are the marker, the verdict
# file and the command; the pre-flight's last is `true`.
cat >"$SD/systemd-run" <<'EOF'
#!/bin/sh
for _a; do _started=${_verdict:-}; _verdict=${_cmd:-}; _cmd=$_a; done
_p=; for _a; do [ "$_p" != -p ] || printf '%s\n' "$_a"; _p=$_a; done >"$SCOPE_LOG"
[ "$_cmd" = true ] && exit 0
if [ -n "${OWN_CGROUP:-}" ]; then
	# The wrapper itself, its cgroup files the fixture's.
	while [ "$1" != --quiet ]; do shift; done
	_w=$(printf '%s\n' "$4" | sed -e "s|/proc/self/cgroup|$OWN_CGROUP/self|" -e "s|/sys/fs/cgroup|$OWN_CGROUP|")
	sh -c "$_w" budget-run "$_started" "$_verdict" "$_cmd"
	_st=$?
	{ [ -e "$_started" ] && echo started; cat "$_verdict"; } >"$OWN_CGROUP/left"
	exit "$_st"
fi
: >"$_started"
eval "$_cmd"
_st=$?
printf '%s\n' "$FAKE_VERDICT" >"$_verdict"
exit "$_st"
EOF
SCOPE_LOG="$SCRATCH/scope-properties"
export SCOPE_LOG
chmod +x "$WORKER" "$SD/systemctl" "$SD/systemd-run"

# policy <line…> — a policy file mapping the implementer tier to the stub.
CFG="$SCRATCH/agents.config.sh"
policy() {
	{
		printf '%s\n' "AGENT_HARNESSES='stub'" "AGENT_TIER_IMPLEMENTER='stub:m'" \
			"AGENT_HARNESS_STUB_CMD='$WORKER {model_flag} < {prompt_file}'" "AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'"
		[ $# -eq 0 ] || printf '%s\n' "$@"
	} >"$CFG"
}
# lib <function> [args…] — one function of today's library, as a caller runs
# it; lib_err keeps its stderr.
LIBDIR="$KIT/scripts"
lib() { lib_err "$@" 2>/dev/null; }
lib_err() {
	AGENTS_CONFIG=$CFG AGENT_DISPATCH_HOST_ROOT=$HOST PATH=$BIN:$PATH \
		sh -c '_budget_here="$1"; . "$1/budget.lib.sh"; shift; "$@"' lib "$LIBDIR" "$@"
}
# dispatch [args…] — one dispatch by the program, through the forward.
dispatch() {
	AGENTS_CONFIG=$CFG AGENT_DISPATCH_HOST_ROOT=$HOST PATH=$BIN:$PATH TRACE_CONFIG="$SCRATCH/none" \
		sh "$KIT/scripts/agent-dispatch.sh" implementer --prompt x "$@" 2>&1
}

# by_library / by_program <derive flags…> — the derived budget in one shape.
by_library() {
	lib budget_derive "$@" | awk '
		{ k = $0; sub(/=.*/, "", k); v[k] = substr($0, length(k) + 2) }
		END { if (v["mode"] != "derived") exit
			print "tasks " v["tasks"] " — " v["tasks_from"] " (floor " v["tasks_floor"] ", ceiling " v["tasks_ceiling"] ")"
			print "memory " v["memory_mib"] " MiB — " v["memory_from"] " (floor " v["memory_floor_mib"] ", ceiling " v["memory_ceiling_mib"] ")"
			print "rung " v["rung"] }'
}
by_program() {
	_bp_t= _bp_m=
	while [ $# -gt 0 ]; do
		case $1 in --tasks) _bp_t=$2 ;; --memory) _bp_m=$2 ;; esac
		shift 2
	done
	dispatch --dry-run ${_bp_t:+--budget-tasks "$_bp_t"} ${_bp_m:+--budget-memory "$_bp_m"} | sed -n \
		-e 's/^budget:  *tasks /tasks /p' -e 's/^  *\(memory [0-9]* MiB —\)/\1/p' \
		-e 's/^  *rung: a transient scope under the user service manager (.*/rung scope/p' \
		-e 's/^  *rung: a transient scope under the user service manager for the task ceiling.*/rung scope-tasks/p' \
		-e 's/^  *rung: rlimits in .*/rung rlimit/p' -e 's/^  *rung: NONE.*/rung none/p'
}
# same_budget <label> [derive flags…]
same_budget() {
	_sb_label=$1
	shift
	_sb_lib=$(by_library "$@")
	_sb_prog=$(by_program "$@")
	if [ "$(printf '%s\n' "$_sb_lib" | wc -l | tr -d ' ')" = 3 ] && [ "$_sb_lib" = "$_sb_prog" ]; then
		pass "$_sb_label: the library and the program derive one budget"
	else
		fail "$_sb_label: the two homes of the budget rule differ"
		printf '%s\n' "$_sb_lib" | sed 's/^/        the library: /'
		printf '%s\n' "$_sb_prog" | sed 's/^/        the program: /'
	fi
}

banner "1. The derivation: defaults, clamps, overrides and the rung"
policy
BIN=$SD
t_fake_host "$SCRATCH/mid" 10008 8141820
same_budget "a mid-size host on the defaults"
same_budget "explicit ceilings below the floor" --tasks 9 --memory 8
t_fake_host "$SCRATCH/small" 400 300000
same_budget "a host under both floors"
t_fake_host "$SCRATCH/big" 900000 99141820
same_budget "a host over both ceilings"
echo max >"$SLICE/pids.max"
printf 'Max processes             7000                 9000                 processes \n' >"$HOST/proc/self/limits"
same_budget "no cgroup task ceiling, a per-user process limit"
rm -f "$HOST/proc/self/limits" "$HOST/proc/meminfo"
same_budget "no host fact at all"
t_fake_host "$SCRATCH/nomem" 10008 8141820
echo 'cpu pids' >"$SLICE/session-1.scope/cgroup.controllers"
same_budget "no memory controller delegated"
BIN=$NOSD
same_budget "no user service manager"
policy "AGENT_BUDGET_TASKS_PERCENT='7'" "AGENT_BUDGET_TASKS_FLOOR='11'" "AGENT_BUDGET_TASKS_CEILING='600'" \
	"AGENT_BUDGET_MEMORY_PERCENT='13'" "AGENT_BUDGET_MEMORY_FLOOR_MIB='17'" "AGENT_BUDGET_MEMORY_CEILING_MIB='900'"
same_budget "a policy of its own"

# same_answer <label> <status> [derive flags…] — a refusal, or a budget that
# is not derived: the status, and the reason or the numbers, as both say them.
same_answer() {
	_sa_label=$1 _sa_want=$2
	shift 2
	_sa_lib=$(lib_err budget_derive "$@" 2>&1)
	_sa_lib_rc=$?
	_sa_lib=$(printf '%s\n' "$_sa_lib" | sed -n -e 's/^x budget: //p' -e 's/^mode=//p' -e 's/^tasks=//p' -e 's/^memory_mib=//p' | tr '\n' ' ')
	case " $* " in *' --off '*) set -- --no-budget ;; esac
	_sa_prog=$(dispatch --dry-run "$@")
	_sa_prog_rc=$?
	_sa_prog=$(printf '%s\n' "$_sa_prog" | sed -n -e 's/^x dispatch: //p' \
		-e 's/^budget:  *inherited from the outer dispatch — tasks \([0-9]*\), memory \([0-9]*\) MiB.*/inherited \1 \2/p' \
		-e 's/^budget:  *DISABLED.*/disabled  /p' | tr '\n' ' ')
	[ "$_sa_lib_rc" = "$_sa_want" ] && [ "$_sa_prog_rc" = "$_sa_want" ] && [ -n "$_sa_lib" ] && [ "$_sa_lib" = "$_sa_prog" ] &&
		pass "$_sa_label: both say '$_sa_lib', status $_sa_want" ||
		fail "$_sa_label: the library says '$_sa_lib' ($_sa_lib_rc), the program '$_sa_prog' ($_sa_prog_rc)"
}
for _bad in "TASKS_PERCENT='100'" "MEMORY_PERCENT='100'" "TASKS_FLOOR='5000'" "MEMORY_FLOOR_MIB='9000'" \
	"TASKS_PERCENT='x'" "MEMORY_CEILING_MIB='0'" "TASKS_CEILING='07'"; do
	policy "AGENT_BUDGET_$_bad"
	same_answer "a policy with $_bad" 2
done
policy
same_answer "the off switch" 0 --off
AGENT_DISPATCH_BUDGET_TASKS=41 AGENT_DISPATCH_BUDGET_MEMORY_MIB=43
export AGENT_DISPATCH_BUDGET_TASKS AGENT_DISPATCH_BUDGET_MEMORY_MIB
same_answer "an inherited pair" 0
same_answer "an inherited pair under the off switch" 0 --off
unset AGENT_DISPATCH_BUDGET_MEMORY_MIB
same_answer "half an inherited pair" 2
unset AGENT_DISPATCH_BUDGET_TASKS

# The policy each home finds by itself, AGENTS_CONFIG unset: the repository
# root's scripts/, a decoy beside the tools never read, then the one beside
# the tools outside any repository. The task ceiling names which was read.
# found <label> <tools directory> <expected tasks>
found() {
	_f_lib=$(env -u AGENTS_CONFIG AGENT_DISPATCH_HOST_ROOT="$HOST" PATH="$BIN:$PATH" \
		sh -c '_budget_here="$1"; . "$1/budget.lib.sh"; budget_derive' lib "$2" 2>/dev/null | sed -n 's/^tasks=//p')
	_f_prog=$(env -u AGENTS_CONFIG AGENT_DISPATCH_HOST_ROOT="$HOST" PATH="$BIN:$PATH" TRACE_CONFIG="$SCRATCH/none" \
		sh "$2/agent-dispatch.sh" implementer --prompt x --dry-run 2>&1)
	case $_f_prog in
	*"$WORKER"*"tasks $3 —"*) [ "$_f_lib" = "$3" ] && pass "$1: both read it" || fail "$1: the library derived '$_f_lib' tasks, expected $3" ;;
	*)
		fail "$1: the program did not read it"
		printf '%s\n' "$_f_prog" | sed 's/^/        > /'
		;;
	esac
}
t_repo
mkdir -p "$REPO/scripts" "$REPO/vendor" "$SCRATCH/plain"
for _d in "$REPO/vendor" "$SCRATCH/plain"; do
	cp "$KIT/scripts/agent-dispatch.sh" "$KIT/scripts/agents.lib.sh" "$KIT/scripts/budget.lib.sh" "$_d/"
done
policy "AGENT_BUDGET_TASKS_CEILING='301'"
cp "$CFG" "$REPO/scripts/agents.config.sh"
policy "AGENT_BUDGET_TASKS_CEILING='302'"
cp "$CFG" "$REPO/vendor/agents.config.sh"
cp "$CFG" "$SCRATCH/plain/agents.config.sh"
found "the policy at the repository root" "$REPO/vendor" 301
found "the policy beside the tools, outside a repository" "$SCRATCH/plain" 302
policy

banner "2. The verdict a scope's counters leave"
policy
BIN=$SD
t_fake_host "$SCRATCH/scope" 10008 8141820
# same_verdict <counters> — budget_verdict's answer against the dispatch's:
# 71 naming the ceiling, the worker's own 5, or 5 with the verdict unreadable.
same_verdict() {
	lib budget_derive >"$SCRATCH/record"
	rm -f "$SCRATCH/verdict"*
	FAKE_VERDICT=$1 lib budget_run "$SCRATCH/record" "$SCRATCH/verdict" -- "$WORKER" </dev/null >/dev/null
	_sv_lib=$(lib budget_verdict "$SCRATCH/verdict") || _sv_lib=unreadable
	_sv_out=$(FAKE_VERDICT=$1 dispatch)
	_sv_rc=$?
	case $_sv_rc:$_sv_out in
	71:*'TASK ceiling'*) _sv_prog=tasks ;;
	71:*'MEMORY ceiling'*) _sv_prog=memory ;;
	5:*'cannot be read'*) _sv_prog=unreadable ;;
	5:*) _sv_prog= ;;
	*) _sv_prog="exit $_sv_rc" ;;
	esac
	[ "$_sv_lib" = "$2" ] && [ "$_sv_prog" = "$2" ] &&
		pass "counters '$1' read as '${2:-no ceiling hit}' by both" ||
		fail "counters '$1': the library reads '$_sv_lib', the program '$_sv_prog', expected '$2'"
}
same_verdict '0 0 5' ''
same_verdict '3 0 5' tasks
same_verdict '0 2 5' memory
same_verdict '3 2 5' tasks
same_verdict '- 0 5' unreadable
same_verdict '0 - 5' unreadable
same_verdict 'garbage' unreadable
# What each home's wrapper leaves, run on a fake cgroup of its own: the marker,
# then the task refusals, the memory kills and the worker's status.
# same_left <label> <the line both leave>
OWN_CGROUP="$SCRATCH/own"
export OWN_CGROUP
mkdir -p "$OWN_CGROUP/u"
echo '0::/u' >"$OWN_CGROUP/self"
same_left() {
	lib budget_derive >"$SCRATCH/record"
	rm -f "$SCRATCH/verdict"* "$OWN_CGROUP/left"
	lib budget_run "$SCRATCH/record" "$SCRATCH/verdict" -- "$WORKER" </dev/null >/dev/null
	_sl_lib=$(cat "$OWN_CGROUP/left" 2>/dev/null)
	rm -f "$OWN_CGROUP/left"
	dispatch >/dev/null
	_sl_prog=$(cat "$OWN_CGROUP/left" 2>/dev/null)
	[ "$_sl_lib" = "started
$2" ] && [ "$_sl_prog" = "$_sl_lib" ] && pass "$1: both wrappers leave '$2'" ||
		fail "$1: the library's wrapper left '$_sl_lib', the program's '$_sl_prog', expected '$2'"
}
printf 'max 3\n' >"$OWN_CGROUP/u/pids.events"
printf 'low 0\nhigh 9\nmax 8\noom 7\noom_kill 2\noom_group_kill 6\n' >"$OWN_CGROUP/u/memory.events"
same_left "a scope with refusals and kills" '3 2 5'
rm -f "$OWN_CGROUP/u/memory.events"
same_left "a scope with no memory controller" '3 - 5'
unset OWN_CGROUP

banner "3. What each home confines the command with"
# confined <label> <the library's file> <the program's file>
confined() {
	[ -s "$2" ] && cmp -s "$2" "$3" && pass "$1: $(tr '\n' ' ' <"$2")" || {
		fail "$1: the two homes differ"
		sed 's/^/        the library: /' "$2"
		sed 's/^/        the program: /' "$3"
	}
}
for _controllers in 'cpu memory pids' 'cpu pids'; do
	echo "$_controllers" >"$SLICE/session-1.scope/cgroup.controllers"
	lib budget_derive >"$SCRATCH/record"
	FAKE_VERDICT='0 0 5' lib budget_run "$SCRATCH/record" "$SCRATCH/verdict" -- true >/dev/null
	cp "$SCOPE_LOG" "$SCRATCH/by-lib"
	rm -f "$SCOPE_LOG"
	FAKE_VERDICT='0 0 5' dispatch >/dev/null
	confined "the scope's properties with '$_controllers' delegated" "$SCRATCH/by-lib" "$SCOPE_LOG"
done
# The rlimit rung, read back from inside. A ceiling this host can set and no
# fork here reaches: one under the limit this suite already runs in.
BIN=$NOSD
LIMITS="$SCRATCH/limits"
printf '#!/bin/sh\ncat >/dev/null\n{ ulimit -u 2>/dev/null || ulimit -p; ulimit -d; } >"%s"\n' "$LIMITS" >"$WORKER"
_max=$(ulimit -u 2>/dev/null || ulimit -p)
case $_max in unlimited) _max=50000 ;; *) _max=$((_max - 1)) ;; esac
lib budget_derive --tasks "$_max" --memory 3000 >"$SCRATCH/record"
lib budget_run "$SCRATCH/record" "$SCRATCH/verdict" -- "$WORKER" </dev/null
mv "$LIMITS" "$SCRATCH/by-lib"
dispatch --budget-tasks "$_max" --budget-memory 3000 >/dev/null
grep -qx "$_max" "$SCRATCH/by-lib" && grep -qx 3072000 "$SCRATCH/by-lib" && pass "the rlimit rung set both ceilings" ||
	fail "the rlimit rung did not set $_max tasks and 3072000 KiB: $(tr '\n' ' ' <"$SCRATCH/by-lib")"
confined "the rlimits the command runs under" "$SCRATCH/by-lib" "$LIMITS"

banner "4. One home changed alone is caught"
# The same comparison, against a library whose default task share has moved.
policy
BIN=$SD
LIBDIR="$SCRATCH/drift"
mkdir -p "$LIBDIR"
cp "$KIT/scripts/agents.lib.sh" "$LIBDIR/"
sed 's/^BUDGET_DEFAULT_TASKS_PERCENT=25$/BUDGET_DEFAULT_TASKS_PERCENT=26/' "$KIT/scripts/budget.lib.sh" >"$LIBDIR/budget.lib.sh"
_drift=$(by_library)
case $_drift in
"tasks "*"26% of "*)
	[ "$_drift" != "$(by_program)" ] && pass "a library whose default task share moved no longer agrees with the program" ||
		fail "a library whose default task share moved still agrees with the program"
	;;
*) fail "the drift was not planted — the library spells its default task share another way" ;;
esac

t_done
