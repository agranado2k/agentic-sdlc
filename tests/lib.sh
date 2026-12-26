#!/bin/sh
# tests/lib.sh — the kit's tiny test harness. Sourced, never executed. Every
# suite runs INSIDE THE WORKER BUDGET from the moment it sources this file —
# "the budget" below says how, and how to turn it off.
#
# The kit's core is POSIX sh and git, so its tests are too: no runner, no
# package.json, no install. `sh tests/<name>.test.sh` is the whole invocation.
#
# The guards under test read git history and produce a verdict about it, so
# every fixture here is a REAL throwaway repository with real commits and a real
# `git diff`. Faking the history would fake the test.
#
# Fixtures are hermetic: their own identity, no signing, and hooksPath pointed
# at nothing — otherwise a developer's global GPG requirement or hook manager
# would fail these tests for reasons that have nothing to do with the guards.

failures=0
# note() counts into SKIPPED; bound here so a suite under set -u that never
# initialised it does not die at its first skip (#709, #716).
SKIPPED=0

# Collation is the developer's, and the suites are full of `sort`s whose output
# is compared against strings written in one order. Under en_US.UTF-8 a
# leading `.` is ignored, so `adapters/` sorts before `.agents/`; under C it
# does not. self-host's delta probe failed on exactly that for the whole of a
# release wave and was set aside as pre-existing each time.
#
# Pinned HERE, at source time, not in t_init: seven suites never call t_init,
# and a pin that a suite has to opt into is the coupling this is removing.
# Three of them (adapters-demo, setup-demo, kit-demo) keep their own scratch
# and trap, and take only the pin, the budget and the assertion helpers here. The
# same posture t_git_identity takes for signing and hooks paths — a
# developer's environment does not decide what a test asserts — and
# tests/fixture-builders.test.sh holds this one the way it holds those. A
# suite that means to test a locale sets LC_ALL on the command itself, as
# agents-tiers does, and a prefix still wins over an export.
LC_ALL=C
export LC_ALL

# The agentic-sdlc program's release nudge is OFF in every suite, at source time
# for the same reason: a suite that runs the program, the landing script or a
# bootstrapped project's post-merge hook without naming a feed would otherwise
# ask the real forge (distribution/R12, R24). A suite that tests the nudge
# names its own local feed on the command itself; tests/nudge-off.test.sh
# holds this line.
AGENTIC_SDLC_FEED=off
export AGENTIC_SDLC_FEED

# The trace's identity and policy are scrubbed at the same moment, for the
# same reason. A kit session's hooks export TRACE_SESSION to every tool call,
# so a suite run inside one inherited it: the trace suite's emits carried a
# session its assertions did not expect, red for the operator and green in CI
# — a suite whose verdict depends on who ran it is no longer an oracle (#303).
# Session, run and parent are the identity; TRACE_DIR and TRACE_CONFIG the
# policy overrides scripts/trace.sh reads before its policy file, and
# TRACE_AGENT_WAIT_MS the one the subagent-stop hook reads before it; TRACE_QUIET
# its unconfigured-note switch; TRACE_HARNESS and TRACE_MODEL the session's
# own facts, which the session-start hook exports and a run's begin records —
# inherited, they turned the fixture-builders and suite-budget suites red in
# every agent shell and left CI green (#861). Unset here, above the budget, so
# the run re-executed inside it starts without them too. A suite that needs one
# sets it on the command itself, as tests/trace.test.sh does with TRACE_CONFIG.
unset TRACE_SESSION TRACE_RUN TRACE_PARENT TRACE_DIR TRACE_CONFIG TRACE_QUIET TRACE_AGENT_WAIT_MS TRACE_HARNESS TRACE_MODEL

# The repo root, derived once from the suite that sourced this harness; every
# helper below anchors on it rather than on the working directory.
T_ROOT=$(cd "$(dirname "$0")/.." && pwd)

# Every suite's git reads the harness's own config, never the running user's
# global or system files, and can never open an editor (T-215). A developer
# with `tag.gpgsign true` globally saw a fixture's plain `git tag pb` become a
# signed tag that needs a message: git opened the editor and gate-mode hung
# with no output, while CI — whose runners carry no global config — stayed
# green. t_git_identity's per-repo switches cover only the repos built through
# it; these exports cover every git call a suite and the programs it runs
# make. tests/fixtures/suite.gitconfig holds a fallback identity and nothing
# else; GIT_EDITOR=false turns an editor git would wait on into a failure,
# and GIT_MERGE_AUTOEDIT=no keeps a merge from asking for one on a terminal,
# as it never does in CI. Exported here, at source time, above the budget, for
# the reason the pins above are; the developer's own git outside a suite is
# untouched. A suite that means its own config sets GIT_CONFIG_GLOBAL itself,
# as setup-demo does. tests/git-isolation.test.sh holds these lines.
GIT_CONFIG_GLOBAL="$T_ROOT/tests/fixtures/suite.gitconfig"
GIT_CONFIG_NOSYSTEM=1
GIT_EDITOR=false
GIT_MERGE_AUTOEDIT=no
export GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM GIT_EDITOR GIT_MERGE_AUTOEDIT

# --- the budget --------------------------------------------------------------
# EVERY SUITE RUNS INSIDE THE BUDGET A DISPATCHED WORKER GETS (ADR-0006, #209):
# a task ceiling and a memory ceiling on its whole process tree, derived from
# this host by the Budget library the dispatcher calls — this file sources
# scripts/budget.lib.sh and confines the suite through its four functions,
# budget_derive, budget_run, budget_verdict and budget_inherited_bounds, so a
# suite and a worker cannot disagree about a number (#742, #748) — and
# applied down the library's ladder, the one a worker gets: a transient
# scope under the user service manager, else rlimits in the suite's own
# shell (weaker, and said so on stderr), else a loud no-op. This file holds
# no ladder of its own; it renders the library's record into its own lines.
# Found live: a runaway suite filled the login session's task ceiling and
# froze the host three times (#205). Inside the
# scope a runaway fails at its ceiling instead, and after the suite exits a
# wrapper reads the scope's pids.events / memory.events (builtins only: at the
# task ceiling a fork of its own would be refused) and turns a hit into
#
#   FAIL  <suite> hit its TASK ceiling (N tasks) …   exit 71 (EX_OSERR)
#
# whatever the suite itself printed — a suite that hit a ceiling did not run
# whole — while the calling shell forks on. On the rlimit rung a hit is not
# observable (the ADR says why): it shows as the shell's own fork or
# allocation error and the suite's own status, never as a FAIL line, and
# the rung's note says so before the suite runs.
#
# HOW A SUITE GETS THERE WITHOUT A RUNNER. The first time this file is sourced
# it derives the budget and runs `sh "$0" "$@"` — the suite again, from its
# first line — inside it, with AGENT_SUITE_BUDGET set to what was applied; the
# second sourcing sees that and carries on into the suite. That marker is the
# recursion bound (#206's lesson): a run that lost it would derive again and
# open a second scope — a SIBLING under the user manager, never a child — so
# nothing here leans on an outer scope as a backstop, and no suite should.
# A second bound survives a lost marker on the scope rung: the inner run's
# own cgroup is the suite-<name>-<pid>.scope this file opened, and a run
# that finds itself there without the marker is refused, exit 2, rather
# than opening a sibling per re-execution until the host refuses to fork.
# The lines above a suite's source line run in both runs, so keep them free
# of side effects; the outer run's own EXIT trap still fires when it exits
# with the inner run's status.
#
# AGENT_SUITE_BUDGET is the one switch:
#   unset (or empty)   derive and apply — the default
#   off                the suite runs bare, as before #209; said on stderr
#   applied: …         set by this file for the inner run; never set it yourself
# Anything else is refused, exit 2: a typo must not read as "inside". Inside a
# dispatched worker (AGENT_DISPATCH_BUDGET_TASKS set) the suite is already
# inside that worker's budget and opens none of its own (ADR-0006 clause 7).
# The same when the cgroup this shell already sits in bounds the suite — an
# operator's own `systemd-run --user --scope -p TasksMax=…`, whose pids.max
# is the tightest on the path or whose pids.max / memory.max the derived
# ceilings would exceed: a scope opened from there is a sibling outside it,
# so the suite runs in place under that cgroup's ceilings, marker `rung
# inherited`, and the note names the cgroup.
# The policy the budget is derived under is the kit's own,
# scripts/agents.kit.config.sh, never the environment's $AGENTS_CONFIG — the
# defaults today, and the place to tighten the suite's budget if a clamp is
# ever reached in ordinary running. AGENT_DISPATCH_HOST_ROOT reaches the
# derivation as it reaches the library: tests/suite-budget.test.sh hands
# stub suites a small fake host through it.

# _sb_note <line> — one stderr line; every line the test harness says about the
# budget is prefixed `tests/lib.sh:` so it reads as the test harness's, not the
# suite's. The library's own lines carry the same prefix: BUDGET_WHO below.
_sb_note() { echo "$1" >&2; }

# _sb_field <record-file> <key> — one field of a record the library printed
# (budget_derive's, or budget_inherited_bounds'), or nothing.
_sb_field() { sed -n "s/^$2=//p" "$1"; }

# _sb_launch_text — the program the suite starts under, inside whatever rung
# budget_run opened. Its arguments: the verdict file, the task and memory
# ceilings, the ulimit flag the record names, then the suite and its own
# arguments. It reads the rung budget_run wrote beside the verdict — after
# the scope's pre-flight, so a scope that refused and fell to rlimits is
# named as rlimit — sets the marker naming it, says what that rung promises,
# and execs the suite. Builtins only before the exec: on the rlimit rung it
# already runs under the ceiling.
_sb_launch_text() {
	cat <<'LAUNCH'
_r=""
read -r _r <"$1.rung" 2>/dev/null
AGENT_SUITE_BUDGET="applied: tasks $2, memory $3 MiB, rung $_r"
export AGENT_SUITE_BUDGET
case "$_r" in
scope-tasks) echo "i  tests/lib.sh: the memory controller is not delegated to the user manager on this host — the memory ceiling ($3 MiB) is announced and not applied; the task ceiling ($2) is" >&2 ;;
rlimit) echo "i  tests/lib.sh: budget tasks $2, memory $3 MiB — applied by rlimits (ulimit $4, ulimit -d), the weaker rung: no user service manager answered, or it has no pids controller delegated; per process, and the task count is the user's, not the tree's. A ceiling hit on this rung shows as the shell's own error — a refused fork, a failed allocation — and the suite's own status, never a FAIL line naming the ceiling (ADR-0006 clause 6)." >&2 ;;
none) echo "!  tests/lib.sh: no user service manager and no rlimit on this host — the budget (tasks $2, memory $3 MiB) is announced and not applied. The suite runs unbounded, as before." >&2 ;;
esac
shift 4
exec sh "$@"
LAUNCH
}

# t_suite_under_budget <record-file> <scratch dir> <suite> [args…] — run the
# suite inside the budget budget_derive wrote to the record, through
# budget_run: the rung, its pre-flight and its fall to rlimits are the
# library's, exactly as a dispatched worker gets them. Called in the subshell
# that sourced the library, and exits with the suite's status, or 71 when
# budget_verdict names the ceiling the run hit.
t_suite_under_budget() {
	_sb_record=$1 _sb_dir=$2
	shift 2
	_sb_tasks=$(_sb_field "$_sb_record" tasks)
	_sb_memory=$(_sb_field "$_sb_record" memory_mib)
	_sb_from="$(_sb_field "$_sb_record" tasks_from)$(_sb_field "$_sb_record" memory_from)"
	case "$_sb_from" in
	*"below the floor"*)
		_sb_note "!  tests/lib.sh: this host is small — a derived budget was raised to the floor (tasks $_sb_tasks: $(_sb_field "$_sb_record" tasks_from); memory $_sb_memory MiB: $(_sb_field "$_sb_record" memory_from))"
		;;
	esac
	# The scope is named after the suite so a stray one can be listed — and so
	# the second recursion bound below can recognise it from inside.
	_sb_unit="suite-$(printf '%s' "${1##*/}" | sed 's/\.sh$//; s/[^A-Za-z0-9-]/-/g')-$$"
	budget_run "$_sb_record" "$_sb_dir/verdict" --unit "$_sb_unit" -- \
		sh -c "$(_sb_launch_text)" suite-under-budget "$_sb_dir/verdict" "$_sb_tasks" "$_sb_memory" "$(_sb_field "$_sb_record" nproc_flag)" "$@"
	_sb_st=$?
	# An unreadable verdict is its own outcome, said aloud by the library,
	# with the run's status passed through — never a silent zero (ADR-0006,
	# driver 4) — in the dispatcher's own words.
	_sb_hit=$(budget_verdict "$_sb_dir/verdict") || {
		_sb_note "   The budget verdict cannot be read; the run's own status ($_sb_st) passes through."
		exit "$_sb_st"
	}
	case "$_sb_hit" in
	tasks)
		printf '  FAIL  %s hit its TASK ceiling (%s tasks): a fork in its process tree was refused — whatever it printed above, it did not run whole. Exit 71 (EX_OSERR).\n' "$1" "$_sb_tasks"
		exit 71
		;;
	memory)
		printf '  FAIL  %s hit its MEMORY ceiling (%s MiB): a process in its tree was OOM-killed inside its cgroup — whatever it printed above, it did not run whole. Exit 71 (EX_OSERR).\n' "$1" "$_sb_memory"
		exit 71
		;;
	esac
	exit "$_sb_st"
}

case "${AGENT_SUITE_BUDGET:-}" in
"applied: "*) ;;
off)
	_sb_note "!  tests/lib.sh: AGENT_SUITE_BUDGET=off — $0 runs with NO budget. A runaway suite then takes the session's whole task ceiling and memory with it."
	;;
'')
	if [ -n "${AGENT_DISPATCH_BUDGET_TASKS:-}" ]; then
		_sb_note "i  tests/lib.sh: inside a dispatched worker's budget (tasks $AGENT_DISPATCH_BUDGET_TASKS, memory ${AGENT_DISPATCH_BUDGET_MEMORY_MIB:-?} MiB) — $0 runs there and opens none of its own"
	else
		(
			_budget_here="$T_ROOT/scripts"
			[ -f "$_budget_here/budget.lib.sh" ] || {
				_sb_note "x  tests/lib.sh: cannot find budget.lib.sh in $_budget_here — the suite cannot run inside the budget without it. Restore scripts/budget.lib.sh, or run with AGENT_SUITE_BUDGET=off."
				exit 2
			}
			# shellcheck source=../scripts/budget.lib.sh
			. "$T_ROOT/scripts/budget.lib.sh"
			BUDGET_WHO=tests/lib.sh
			# The second recursion bound, read through the library's host seam so
			# a stub suite on a fake host is judged by that host's cgroup, not by
			# the scope the suite driving it runs in.
			_sb_own=$(sed -n 's/^0:://p' "${AGENT_DISPATCH_HOST_ROOT:-}/proc/self/cgroup" 2>/dev/null)
			case "$_sb_own" in
			*/suite-*.scope)
				_sb_note "x  tests/lib.sh: $0 is already inside a suite scope (${_sb_own##*/}) and AGENT_SUITE_BUDGET is not set — the marker was lost on the way in (an env -i, a wrapper that scrubs its environment?), and deriving again would open a sibling scope per run. Refused. Run the suite from outside that scope, or with AGENT_SUITE_BUDGET=off."
				exit 2
				;;
			esac
			_sb_dir=$(mktemp -d) || exit 2
			trap 'rm -rf "$_sb_dir"' EXIT
			# The kit's policy file, for the derivation only, in a subshell of its
			# own: the suite must then see the environment it was started with — a
			# suite that resolves tiers would otherwise resolve them through the
			# kit's own mapping.
			(
				AGENTS_CONFIG="$T_ROOT/scripts/agents.kit.config.sh"
				export AGENTS_CONFIG
				budget_derive
			) >"$_sb_dir/record" || exit 2
			if budget_inherited_bounds "$_sb_dir/record" >"$_sb_dir/bounds"; then
				_sb_own_mem=$(_sb_field "$_sb_dir/bounds" memory_mib)
				[ "$_sb_own_mem" = max ] || _sb_own_mem="$_sb_own_mem MiB"
				_sb_own_limits="tasks $(_sb_field "$_sb_dir/bounds" tasks), memory $_sb_own_mem"
				_sb_note "i  tests/lib.sh: already inside a bounded cgroup ($(_sb_field "$_sb_dir/bounds" cgroup): $_sb_own_limits) — a transient scope opened from here would be a sibling outside it, above its ceilings (ADR-0006 clause 7). $0 runs in place, under that cgroup's ceilings; a hit there is that cgroup's refusal, not a FAIL line from this file."
				AGENT_SUITE_BUDGET="applied: $_sb_own_limits, rung inherited"
				export AGENT_SUITE_BUDGET
				rm -rf "$_sb_dir"
				exec sh "$0" "$@"
			fi
			t_suite_under_budget "$_sb_dir/record" "$_sb_dir" "$0" "$@"
		)
		exit $?
	fi
	;;
*)
	_sb_note "x  tests/lib.sh: AGENT_SUITE_BUDGET takes 'off' or nothing, got '$AGENT_SUITE_BUDGET' — unset it to run under the budget, or set it to off to run bare"
	exit 2
	;;
esac

# --- the expect_* family -----------------------------------------------------
# The one assertion family for a command's streams and status;
# tests/fixture-builders.test.sh holds that the two it replaced stay deleted.
#
# t_exec <cmd...> — run it with stdout, stderr and the exit status kept apart,
# in T_OUT, T_ERR and T_STATUS. Always returns 0. Needs SCRATCH (t_init).
t_exec() {
	_te_err=$(mktemp "$SCRATCH/err.XXXXXX") || exit 2
	T_OUT=$("$@" 2>"$_te_err")
	T_STATUS=$?
	T_ERR=$(cat "$_te_err")
	rm -f "$_te_err"
	return 0
}

# _t_expect <held: 0|1> <label> <why> — the one verdict every expect_* reaches:
# a pass, or one FAIL line followed by both streams, stdout under '>' and
# stderr under '|', an empty stream left out.
_t_expect() {
	if [ "$1" = 0 ]; then
		pass "$2"
		return 0
	fi
	fail "$2 — $3"
	[ -n "$T_OUT" ] && printf '%s\n' "$T_OUT" | sed 's/^/        > /'
	[ -n "$T_ERR" ] && printf '%s\n' "$T_ERR" | sed 's/^/        | /'
	return 0
}

# _t_has <haystack> <needle> — 0 when the needle is in it.
_t_has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }

# expect_status <n> <label> — the last t_exec exited n.
expect_status() {
	[ "$T_STATUS" = "$1" ]
	_t_expect $? "$2" "expected status $1, got $T_STATUS"
}

# expect_exit <n> <label> -- <cmd...> — t_exec the command, then expect_status.
expect_exit() {
	if [ "${3:-}" != "--" ]; then
		T_OUT='' T_ERR='' T_STATUS=''
		fail "expect_exit $1 '$2' — no '--' before the command"
		return 0
	fi
	_ee_n=$1
	_ee_label=$2
	shift 3
	t_exec "$@"
	expect_status "$_ee_n" "$_ee_label"
}

# expect_out_is <expected> <label> — exactly that stdout, whatever the status.
expect_out_is() {
	[ "$T_OUT" = "$1" ]
	_t_expect $? "$2" "expected stdout exactly '$1'"
}

# expect_resolved <expected> <label> — status 0 AND exactly that stdout.
expect_resolved() {
	[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$1" ]
	_t_expect $? "$2" "expected status 0 and stdout '$1', got status $T_STATUS"
}

# expect_out_has / expect_out_lacks / expect_err_has / expect_err_lacks
# <needle> [<label>] — the needle is (or is not) in that one stream.
expect_out_has() {
	_t_has "$T_OUT" "$1"
	_t_expect $? "${2:-stdout mentions '$1'}" "stdout lacks '$1'"
}
expect_out_lacks() {
	! _t_has "$T_OUT" "$1"
	_t_expect $? "${2:-stdout does not mention '$1'}" "stdout should NOT contain '$1'"
}
expect_err_has() {
	_t_has "$T_ERR" "$1"
	_t_expect $? "${2:-stderr mentions '$1'}" "stderr lacks '$1'"
}
expect_err_lacks() {
	! _t_has "$T_ERR" "$1"
	_t_expect $? "${2:-stderr does not mention '$1'}" "stderr should NOT contain '$1'"
}

# expect_said / expect_unsaid <needle> [<label>] — the needle is (or is not)
# in EITHER stream: the merged family's claim, made on split registers.
expect_said() {
	_t_has "$T_OUT" "$1" || _t_has "$T_ERR" "$1"
	_t_expect $? "${2:-output mentions '$1'}" "neither stream mentions '$1'"
}
expect_unsaid() {
	! { _t_has "$T_OUT" "$1" || _t_has "$T_ERR" "$1"; }
	_t_expect $? "${2:-output does not mention '$1'}" "output should NOT mention '$1'"
}

# t_mark <NAME> — the double-brace placeholder mark, e.g. `t_mark PROJECT_OWNER`.
#
# Assembled from variables so no suite contains a LITERAL mark. The kit repo is
# itself bootstrapped now (docs/adr/0001-the-kit-self-hosts-its-own-constitution.md),
# so `scripts/check.sh`'s placeholder rule runs over these scripts too — and
# that rule exempts only `*.template` sources, deliberately, because a gate with
# a hole shaped like its own tooling is not a gate. check.sh spells its own
# pattern the same way, for the same reason. Suites that must PLANT a mark to
# prove the gate catches it therefore spell it rather than write it.
#
# There are three copies of this helper, and at least one of them must stay a
# copy: `mark` in `bootstrap.sh` ships into a consumer tree that has no `tests/`
# to source from, so it cannot be deduplicated into this file at any price.
# `mark` in `tests/kit-demo.sh` is the third; that suite carries its own
# assertion helpers and sources this file for the pin and the budget alone. If
# you are here to remove duplication, remove that one — never bootstrap's.
_t_ob='{'
_t_cb='}'
t_mark() { printf '%s%s%s%s%s' "$_t_ob" "$_t_ob" "$1" "$_t_cb" "$_t_cb"; }

# SUITE SCRATCH NAMES ITSELF (#221), and abandoned scratch is swept.
#
# A suite that hits its budget ceiling (#209) is killed before its trap runs,
# by design — so its scratch outlives it. `mktemp -d` with no template names
# that survivor `tmp.XXXXXX`, indistinguishable from every other program's,
# and the 0.20.0 wave left 83 of them on one host in a single day: nobody
# could tell which were safe to remove, so none were.
#
# scripts/agent-dispatch.sh solved exactly this one layer down (#210) and
# this is the same answer, in the same shape: a PREFIX, so what a killed run
# leaves is identifiable by name alone, and a SWEEP at the next suite's start.
# The sweep judges by OWNER first (#676, below): scratch whose recorded owner
# is alive is kept, and ours whose owner is gone is removed at once. Only what
# names no owner this run can judge falls to the AGE rule, the dispatcher's:
# older than a run could plausibly still be. Every rule keeps the dispatcher's
# safety on a shared /tmp: only directories carrying the prefix, and nothing
# followed through a symlink.
#
# T_SCRATCH_SWEEP_DAYS is that fallback age, in whole days. The default is
# deliberately generous — a suite is minutes, not days, so a day-old directory
# is certainly abandoned — and an operator who runs suites that legitimately
# outlive it can raise it in their environment.
# The prefix is a CONSTANT, exactly as scripts/agent-dispatch.sh's is, and for
# the same reason: it is the `-name` of a `find … -exec rm -rf` on a directory
# every program on the host shares. An overridable one puts that removal on the
# far side of an environment variable — `T_SCRATCH_PREFIX='*'` would match
# every directory in $TMPDIR — and no suite has ever needed to change it.
T_SCRATCH_PREFIX='kit-suite.'

# The age IS overridable, because an operator who suspends a host mid-suite has
# a real reason to widen it — but it is arithmetic in a `$(( ))`, so it is
# validated the way the dispatcher validates its own (_whole_number): a whole
# number from 1, since 0 sweeps scratch a running suite may still be using and
# a leading zero is octal to every sh. A refusal falls back to the default
# rather than sweeping on a number nobody meant.
T_SCRATCH_SWEEP_DAYS_DEFAULT=1
case "${T_SCRATCH_SWEEP_DAYS:-$T_SCRATCH_SWEEP_DAYS_DEFAULT}" in
'' | *[!0-9]* | 0*)
	echo "!  tests/lib.sh: T_SCRATCH_SWEEP_DAYS='${T_SCRATCH_SWEEP_DAYS:-}' is not a whole number of days from 1 — using $T_SCRATCH_SWEEP_DAYS_DEFAULT" >&2
	T_SCRATCH_SWEEP_DAYS=$T_SCRATCH_SWEEP_DAYS_DEFAULT
	;;
*) T_SCRATCH_SWEEP_DAYS=${T_SCRATCH_SWEEP_DAYS:-$T_SCRATCH_SWEEP_DAYS_DEFAULT} ;;
esac

# SCRATCH NAMES ITS OWNER (#676), and a dead owner's is swept at once. The age
# above was the only rule, so two OOM-killed suites left ~900 MB that the day
# kept — on a quota'd /tmp every session's writes then failed until somebody
# swept it by hand. So the name carries the process that made it,
# `kit-suite.<pid>-<pid namespace>.XXXXXX`, and the next suite to start judges
# each directory one of three ways:
#
#   - its owner is recorded, in THIS pid namespace, and alive: kept, however
#     old — never delete scratch a live process owns;
#   - its owner is recorded, in this namespace, and gone, and the directory is
#     ours (same uid, so kill -0 answered about a process we could signal):
#     removed now, whatever its age;
#   - anything else — no owner in the name (scratch made before #676, a fixture,
#     another kit), another namespace, another user's: the age rule, as before.
#
# The record is the NAME, not a file inside: it exists the instant mktemp
# returns, so there is no window where a half-made scratch looks ownerless, and
# no suite that lists its own scratch finds a stranger in it. A reused pid only
# ever errs towards keeping, which the age rule then covers.

# t_scratch_owner — print this process's owner token, `<pid>-<ns>`. The
# namespace is the pid namespace's inode where /proc says so, and 0 where it
# does not (no /proc: one namespace is all the host has).
t_scratch_owner() {
	_to_ns=$(ls -l /proc/self/ns/pid 2>/dev/null | sed -n 's/.*pid:\[\([0-9][0-9]*\)\].*/\1/p')
	printf '%s-%s\n' "$$" "${_to_ns:-0}"
}

# _t_scratch_verdict <dir> <this namespace> <uid> — print live, dead or unknown.
_t_scratch_verdict() {
	_tv_rest=${1##*/}
	_tv_rest=${_tv_rest#"$T_SCRATCH_PREFIX"}
	_tv_tok=${_tv_rest%%.*}
	[ "$_tv_tok" != "$_tv_rest" ] || { echo unknown; return; }
	case $_tv_tok in
	[1-9]*-[0-9]*) ;;
	*) echo unknown; return ;;
	esac
	_tv_pid=${_tv_tok%%-*}
	_tv_ns=${_tv_tok#*-}
	case $_tv_pid$_tv_ns in *[!0-9]*) echo unknown; return ;; esac
	[ "$_tv_ns" = "$2" ] || { echo unknown; return; }
	[ -n "$(find "$1" -prune -user "$3" 2>/dev/null)" ] || { echo unknown; return; }
	if kill -0 "$_tv_pid" 2>/dev/null; then echo live; else echo dead; fi
}

# t_sweep_scratch — remove suite scratch under $TMPDIR whose owner is gone, or
# that is older than the sweep age and names no owner this run can judge; keep
# a live owner's; say how much went and why. Never touches a name without the
# prefix, never anything but a real directory.
t_sweep_scratch() {
	_ts_root=${TMPDIR:-/tmp}
	[ -d "$_ts_root" ] || return 0
	_ts_tok=$(t_scratch_owner)
	_ts_ns=${_ts_tok#*-}
	_ts_uid=$(id -u)
	_ts_dead=0
	_ts_aged=0
	for _ts_d in "$_ts_root/$T_SCRATCH_PREFIX"*; do
		# A real directory only: -d follows a link, so -L is what refuses a
		# planted `kit-suite.x -> ~`, and rm -rf on the link's own path never
		# follows it. A plain file carrying the prefix is not -d.
		[ -d "$_ts_d" ] && [ ! -L "$_ts_d" ] || continue
		case $(_t_scratch_verdict "$_ts_d" "$_ts_ns" "$_ts_uid") in
		live) continue ;;
		dead) rm -rf "$_ts_d" 2>/dev/null && [ ! -e "$_ts_d" ] && _ts_dead=$((_ts_dead + 1)) ;;
		*)
			# `-mtime +n` is true once the whole days elapsed exceed n, so "at
			# least N days" is +(N-1). A sibling owned by someone else fails at
			# rm on a sticky /tmp, so the count is of what actually went.
			[ -n "$(find "$_ts_d" -prune -mtime "+$((T_SCRATCH_SWEEP_DAYS - 1))" 2>/dev/null)" ] || continue
			rm -rf "$_ts_d" 2>/dev/null && [ ! -e "$_ts_d" ] && _ts_aged=$((_ts_aged + 1))
			;;
		esac
	done
	[ "$_ts_dead" -gt 0 ] &&
		echo "i  tests/lib.sh: swept $_ts_dead suite scratch under $_ts_root whose owner process is gone — killed before its trap" >&2
	[ "$_ts_aged" -gt 0 ] &&
		echo "i  tests/lib.sh: swept $_ts_aged stale suite scratch under $_ts_root — at least $T_SCRATCH_SWEEP_DAYS day(s) old, left by suites that never reached their trap" >&2
	return 0
}

# t_scratch — sweep, then make this suite's scratch, named for its owner, in
# the global SCRATCH. A suite that sets its own trap calls this; t_init is it
# plus the harness's trap.
t_scratch() {
	t_sweep_scratch
	SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/${T_SCRATCH_PREFIX}$(t_scratch_owner).XXXXXX") || exit 2
}

t_init() {
	t_scratch
	trap 't_cleanup' EXIT INT TERM HUP
}

t_cleanup() { [ -n "${SCRATCH:-}" ] && rm -rf "$SCRATCH"; }

banner() { printf '\n=== %s ===\n' "$*"; }
pass() { printf '  ok    %s\n' "$*"; }
# skip <text> — a case this host cannot run, said out loud and never counted.
skip() { printf '  skip  %s\n' "$*"; }
# note <text> — a visible line that is neither a pass nor a fail, counted in
# SKIPPED so the suite can say so again beside its final summary.
note() {
	printf '  --    %s\n' "$*"
	SKIPPED=$((SKIPPED + 1))
}
fail() {
	printf '  FAIL  %s\n' "$*"
	failures=$((failures + 1))
}

# T_AGENT_MARKERS — the environment variables `.githooks/pre-commit` reads as
# "an agent harness is committing" (#392). tests/root-guard.test.sh holds this
# list equal to the hook's own `agent_markers`, word for word.
T_AGENT_MARKERS='CLAUDECODE CLAUDE_CODE_SESSION_ID TRACE_SESSION GEMINI_CLI CODEX_SANDBOX CODEX_SANDBOX_NETWORK_DISABLED CODEX_THREAD_ID'

# t_as_human — unset every agent-harness marker in the calling shell, so what
# it runs next commits as a human would. A suite that models a consumer
# committing on main by hand calls it once, instead of taking the commit
# guard's bypass; an agent running that suite would otherwise be refused.
t_as_human() {
	for _ah_m in $T_AGENT_MARKERS; do unset "$_ah_m"; done
}

# t_repo — a fresh repo on `main` with one empty root commit.
#
# Sets the global REPO rather than echoing the path: a fixture builder that has
# to run inside `$(...)` runs in a SUBSHELL, so any sha or path it recorded on
# the way is lost to the caller. Setting globals keeps the builders composable.
t_repo() {
	REPO=$(mktemp -d "$SCRATCH/repo.XXXXXX") || exit 2
	git -C "$REPO" init -q -b main
	git -C "$REPO" config user.name "Guard Fixture"
	git -C "$REPO" config user.email "fixture@example.invalid"
	git -C "$REPO" config commit.gpgsign false
	git -C "$REPO" config core.hooksPath .git/no-such-hooks
	git -C "$REPO" commit -q --allow-empty -m "chore: root"
}

# t_write <repo> <relative-path> <contents>
t_write() {
	mkdir -p "$(dirname "$1/$2")"
	printf '%s' "$3" >"$1/$2"
}

# t_commit <repo> <subject> — stages everything and commits. Echoes the sha.
t_commit() {
	git -C "$1" add -A
	git -C "$1" commit -q --allow-empty -m "$2"
	git -C "$1" rev-parse HEAD
}

t_short() { git -C "$1" rev-parse --short "${2:-HEAD}"; }

# t_cpu_ms <command...> — the CPU milliseconds the command's children spent,
# user plus system as the shell's `times` reports them, or "unmeasured". The
# command runs in a subshell with both streams discarded. CPU time, never the
# wall clock: a loaded host stretches the second and leaves the first alone,
# so a bound read from it goes red only when the work grew.
t_cpu_ms() {
	(
		"$@" >/dev/null 2>&1
		times
	) | awk 'NR == 2 { for (i = 1; i <= 2; i++) { split($i, a, "m"); sub(/s$/, "", a[2]); sub(/,/, ".", a[2]); t += a[1] * 60 + a[2] }
	printf "%d", t * 1000; seen = 1 } END { if (!seen) printf "unmeasured" }'
}

# assert_file <path> / assert_no_file <path> — the path exists, or is gone.
assert_file() { [ -e "$1" ] && pass "$1 exists" || fail "$1 is missing"; }
assert_no_file() { [ -e "$1" ] && fail "$1 still exists" || pass "$1 is gone"; }

# assert_file_has <file> <literal> [<why>]
# assert_file_lacks <file> <literal> [<why>]
#
# Several suites in this kit assert about DOCUMENTS rather than about exit
# codes — a skill, a workflow template, a prompt. The assertion is always the
# same shape: does this file contain this literal string. `grep -F` and not a
# pattern, because the literals are real content (`--auto`, `AXIS 1 —
# STANDARDS`, `types: [opened, …]`) and regex metacharacters in them would
# silently change what is being checked.
#
# The optional third argument is the REASON the rule exists, not a replacement
# label: it is appended to both the pass and the fail line, so the output says
# why a check matters at the moment it fires — which is the only moment anyone
# reads it. A failing `lacks` also prints the offending lines with numbers,
# because "it is in there somewhere" is not an actionable failure.
assert_file_has() {
	if grep -qF -- "$2" "$1"; then
		pass "$1 says '$2'${3:+ ($3)}"
	else
		fail "$1 never says '$2'${3:+ — $3}"
	fi
}

# _t_file_lacks <grep flags> <file> <literal> [<why>] — the body of the two
# assertions below: a fixed-string search whose hit is the failure, each
# hit shown. The flags are the one difference between them.
_t_file_lacks() {
	if grep $1 -- "$3" "$2"; then
		fail "$2 contains '$3'${4:+ — $4}"
		grep -n${1#-q} -- "$3" "$2" | sed 's/^/        | /'
	else
		pass "no '$3' in $2${4:+ ($4)}"
	fi
}

assert_file_lacks() { _t_file_lacks -qF "$@"; }

# assert_file_lacks_any_case <file> <literal> [<why>] — the same, case-blind:
# a literal planted as `Claude -p` or `--TOOLS` is the literal still.
assert_file_lacks_any_case() { _t_file_lacks -qiF "$@"; }

t_done() {
	printf '\n'
	if [ "$failures" = 0 ]; then
		printf '  ALL GREEN — %s\n' "${1:-suite}"
		exit 0
	fi
	printf '  %s assertion(s) failed — %s\n' "$failures" "${1:-suite}"
	exit 1
}

# ---------------------------------------------------------------------------
# Fixture builders — the throwaway repos every demo makes, built one way.
#
# The deliberate CONTENT SURGERY that gives a fixture its meaning (a rollback
# of a shared article, a manifest rewritten to an older release, a wave's
# additions removed) stays at the call site, between the copy and the history:
# it is the fixture's whole point, and hiding it would hide the scenario.
# These hide only what is the same every time — the copy, the identity, the
# signing switches, the tag pair.
# ---------------------------------------------------------------------------

# t_kit_tree <kit> <dest> — a .git-free copy of the kit's working tree at
# <dest>, as git would hand it over: tracked files with their working changes,
# plus untracked files no ignore rule names, and nothing else (#690). An
# ignored directory — the trace, the retro folder, worktree/ — never arrives:
# "Use this template" hands nobody those, and the trace alone runs to hundreds
# of megabytes on a working machine. A tracked file deleted in the working tree
# is skipped, a source git cannot list is refused (exit 2), and no .git is
# ever listed, so none arrives. Nested worktrees are still stripped, for one
# checked out under a path no ignore rule covers. The source is resolved to its physical path
# first: git reports worktrees that way, and the strip matches on the prefix,
# so a symlinked source (macOS's /var → /private/var, say) would otherwise keep
# every nested worktree in silence.
t_kit_tree() {
	_kt_src=$(cd "$1" && pwd -P) || exit 2
	_kt_list=$(git -C "$_kt_src" -c core.quotePath=false ls-files -co --exclude-standard) || exit 2
	mkdir -p "$2"
	printf '%s\n' "$_kt_list" |
		while IFS= read -r _kt_path; do
			{ [ -e "$_kt_src/$_kt_path" ] || [ -L "$_kt_src/$_kt_path" ]; } && printf '%s\n' "$_kt_path"
		done | (cd "$_kt_src" && tar -cf - -T -) | (cd "$2" && tar -xf -) || exit 2
	strip_nested_worktrees "$_kt_src" "$2"
}

# t_git_identity <dir> <name> <email> — init a repo on main with a fixture
# identity, every signing switch off, and the machine's hooks out of reach,
# so a fixture commits and tags on any machine — the same neutralisation
# t_repo gives the small fixtures.
t_git_identity() {
	git -C "$1" init -q -b main
	git -C "$1" config user.name "$2"
	git -C "$1" config user.email "$3"
	git -C "$1" config commit.gpgsign false
	git -C "$1" config tag.gpgSign false
	git -C "$1" config tag.forceSignAnnotated false
	git -C "$1" config core.hooksPath .git/no-such-hooks
	# `tag.sort` is the same class of trap as the signing switches above, and it
	# bites somewhere worse: a developer with `-version:refname` set globally
	# sees `git tag --list` order the fixture's tags differently from CI, so
	# docs-demo reports UPDATING.md's pinned transcript STALE, and the honest
	# repair — re-paste what the run produced — pins the document to that one
	# machine and turns CI red for everybody else. Pinned to git's default so
	# the transcript means the same thing everywhere.
	git -C "$1" config tag.sort refname
}

# t_kit_history <hist> <old tree> <old tag> <new tree> <new tag> — one repo
# holding two releases as real tags: the old tree committed and tagged, then
# replaced wholesale by the new tree, committed and tagged. Passes or fails on
# both tags existing.
t_kit_history() {
	mkdir -p "$1"
	cp -R "$2/." "$1/"
	t_git_identity "$1" "Kit Release" "kit@example.invalid"
	git -C "$1" add -A >/dev/null
	git -C "$1" commit -q -m "release ${3#v}"
	git -C "$1" tag "$3"
	find "$1" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
	cp -R "$4/." "$1/"
	git -C "$1" add -A >/dev/null
	git -C "$1" commit -q -m "release ${5#v}"
	git -C "$1" tag "$5"
	if git -C "$1" rev-parse -q --verify "$3" >/dev/null && git -C "$1" rev-parse -q --verify "$5" >/dev/null; then
		pass "kit history built with tags $3 and $5"
	else
		fail "kit history tags were not created ($3, $5)"
	fi
}

# t_consumer_from <tree> <dest> <name> <email> [bootstrap args...] — a
# consumer bootstrapped from a kit tree: copy, identity, bootstrap with the
# given arguments, one commit. Leaves the shell in <dest>.
t_consumer_from() {
	_cf_tree=$1; _cf_dest=$2; _cf_name=$3; _cf_email=$4
	shift 4
	mkdir -p "$_cf_dest"
	cp -R "$_cf_tree/." "$_cf_dest/"
	rm -rf "$_cf_dest/.git"
	t_git_identity "$_cf_dest" "$_cf_name" "$_cf_email"
	cd "$_cf_dest" || exit 2
	sh bootstrap.sh "$@" >/dev/null 2>&1
	git add -A >/dev/null
	git commit -q -m "chore: bootstrap from agentic-sdlc"
}

# t_build_program <dir> <log> — build the agentic-sdlc program from the Cargo
# manifest at <dir>/Cargo.toml (`cargo build --release --quiet --bin
# agentic-sdlc`, cargo's output to <log>) and locate the binary under the
# target directory cargo reports. On success prints the binary's path, exit 0;
# otherwise prints ONE line naming why — no cargo on PATH, no manifest, a
# failed build (the log's last lines), no executable where the build put it —
# exit 1. Call it in a command substitution, `BIN=$(t_build_program …)`, so the
# caller keeps either answer; cargo's environment (CARGO_HOME,
# CARGO_TARGET_DIR) is the caller's, set as a prefix inside the substitution.
# The one copy of the build-and-locate block every program suite shares.
t_build_program() {
	if ! command -v cargo >/dev/null 2>&1; then
		echo 'the agentic-sdlc program is absent: cargo is not on PATH, so this suite cannot build it'
		return 1
	fi
	if [ ! -f "$1/Cargo.toml" ]; then
		echo "the agentic-sdlc program is absent: no Cargo.toml at '$1' to build it from"
		return 1
	fi
	if ! cargo build --release --quiet --bin agentic-sdlc --manifest-path "$1/Cargo.toml" >"$2" 2>&1; then
		echo "the agentic-sdlc program did not build: $(tail -5 "$2" | tr '\n' ' ')"
		return 1
	fi
	_bp_target=$(cargo metadata --no-deps --format-version 1 --manifest-path "$1/Cargo.toml" 2>/dev/null |
		sed -n 's/.*"target_directory":"\([^"]*\)".*/\1/p' | head -1)
	if [ -z "$_bp_target" ] || [ ! -x "$_bp_target/release/agentic-sdlc" ]; then
		echo "the build succeeded but no executable agentic-sdlc is at '${_bp_target:-?}/release/agentic-sdlc'"
		return 1
	fi
	echo "$_bp_target/release/agentic-sdlc"
}

# host_platform — this machine's platform in the release's names
# (linux|macos)-(x86_64|aarch64), or nothing on any other system or machine.
# Reads `uname`, so a suite's uname stub on PATH answers for it.
host_platform() {
	case "$(uname -s)" in
	Linux) _hp_os=linux ;;
	Darwin) _hp_os=macos ;;
	*) return 0 ;;
	esac
	case "$(uname -m)" in
	x86_64 | amd64) _hp_arch=x86_64 ;;
	aarch64 | arm64) _hp_arch=aarch64 ;;
	*) return 0 ;;
	esac
	printf '%s-%s\n' "$_hp_os" "$_hp_arch"
}

# sha256_of <file> — the file's SHA-256, hex, with whichever tool the machine
# has: sha256sum, else shasum -a 256.
sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	else
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

# strip_nested_worktrees <src_repo> <dest_tree> — drop any git worktree that
# lives INSIDE the source repo from a tree that was just copied out of it.
#
# Why this exists: the kit's own convention is to develop in worktrees checked
# out under the repo, and `cp -R` takes them along. A fixture built that way is
# testing whatever a sibling branch happens to have in it — /dogfood's suite
# went red on main because an unrelated branch's checkout mentioned the command
# the suite asserts is absent. "Use this template" never hands anyone a nested
# worktree, so neither should a fixture that simulates it.
strip_nested_worktrees() {
	_swt_src=$1
	_swt_dest=$2
	git -C "$_swt_src" worktree list --porcelain 2>/dev/null |
		sed -n 's/^worktree //p' |
		while IFS= read -r _swt_path; do
			case "$_swt_path" in
			"$_swt_src") ;;
			"$_swt_src"/*) rm -rf "$_swt_dest/${_swt_path#"$_swt_src"/}" ;;
			esac
		done
}

# t_kit_residue <kit> <tree> — print, one per line, every kit-only file that
# survived into a consumer <tree>: any name of the `*.kit.*` shape (the kit's
# own twins and wrappers, never shipped), any file carrying the kit-own
# sentinel, any record the kit keeps of itself — a numbered ADR or a
# living spec — under a name the kit's own docs/ holds, any file of the
# kit's own .factory/ under its own name (#812), and any `*.kit.*` name
# an ignore file carries, printed as `<file> names <name>`: a comment pointing
# a consumer at a file bootstrap deleted. A derived sweep, not a
# list, so a kit-only file nobody added to bootstrap's KIT_ONLY shows up here
# rather than in a consumer's tree (#562). Empty output is a clean tree.
t_kit_residue() {
	_kr_kit=$1 _kr_tree=$2
	(cd "$_kr_tree" && find . -path ./.git -prune -o -name '*.kit.*' -print) | sed 's#^\./##'
	grep -rlF --exclude-dir=.git "agentic-sdlc:kit-own" "$_kr_tree" 2>/dev/null | sed "s#^$_kr_tree/##"
	for _kr_rec in "$_kr_kit"/docs/adr/[0-9]*.md "$_kr_kit"/docs/specs/*.md; do
		[ -e "$_kr_rec" ] || continue
		_kr_rel=${_kr_rec#"$_kr_kit"/}
		[ "$_kr_rel" = docs/specs/README.md ] && continue
		[ -e "$_kr_tree/$_kr_rel" ] && printf '%s\n' "$_kr_rel"
	done
	[ -d "$_kr_kit/.factory" ] && (cd "$_kr_kit" && find .factory -type f) |
		while IFS= read -r _kr_rel; do
			[ -e "$_kr_tree/$_kr_rel" ] && printf '%s\n' "$_kr_rel"
		done
	(cd "$_kr_tree" && find . -path ./.git -prune -o -name .gitignore -type f -print) |
		while IFS= read -r _kr_ig; do
			grep -oE '[A-Za-z0-9_./-]+\.kit\.[A-Za-z0-9_.-]+' "$_kr_tree/$_kr_ig" 2>/dev/null |
				sed "s#^#${_kr_ig#./} names #"
		done
	return 0
}

# t_assert_no_kit_residue <kit> <tree> <what> — one assertion over
# t_kit_residue: pass on an empty sweep, fail naming every survivor.
t_assert_no_kit_residue() {
	_kr_out=$(t_kit_residue "$1" "$2" | sort -u)
	[ -z "$_kr_out" ] &&
		pass "no kit-only file or kit-own record survived $3" ||
		fail "kit-only files survived $3: $(printf '%s' "$_kr_out" | tr '\n' ' ')"
}

# t_kit_record_cites <tree> — print, one `<path>:<line>` per line, every line
# of a shipped <tree> that names a decision record as `ADR-<nnnn>` without
# saying it is the kit's. A consumer never receives the kit's records
# (bootstrap strips them, and t_kit_residue proves it), and numbers its own
# from 0001: a bare `ADR-0008` in a shipped file points at a record the
# project lacks, or at the project's own 0008, which says something else
# (#564). The one spelling a shipped file may use is `the kit's ADR-<nnnn>`,
# on one line, so a reader knows to look in the kit's repository. VERSION is
# exempt: it is the kit's own release ledger, every line of it the kit
# speaking of itself, and its notes are history that is not rewritten.
# Empty output is a clean tree.
t_kit_record_cites() {
	(cd "$1" && grep -rnE --exclude-dir=.git 'ADR-[0-9]{4}' . 2>/dev/null) |
		sed 's#^\./##' | grep -v '^VERSION:' |
		sed -E "s/[Tt]he kit's ADR-[0-9]{4}//g" | grep -E 'ADR-[0-9]{4}' |
		cut -d: -f1,2
	return 0
}

# t_assert_no_kit_record_cite <tree> <what> — one assertion over
# t_kit_record_cites: pass on an empty sweep, fail naming every line.
t_assert_no_kit_record_cite() {
	_rc_out=$(t_kit_record_cites "$1")
	[ -z "$_rc_out" ] &&
		pass "no file in $2 cites a kit decision record as if the project had it" ||
		fail "$2 cites a kit decision record without saying it is the kit's (spell it \`the kit's ADR-<nnnn>\`): $(printf '%s' "$_rc_out" | tr '\n' ' ')"
}

# t_fake_host <dir> <slice pids.max> <MemAvailable kB> — the host the
# dispatcher's derivation reads through AGENT_DISPATCH_HOST_ROOT, so a suite
# asserts the arithmetic against numbers it chose: this process in
# /user.slice/user-1000.slice/session-1.scope with both controllers
# delegated, the slice carrying the task ceiling, user.slice and the scope
# carrying none, and a /proc/meminfo with that MemAvailable. Sets HOST and
# SLICE. A leg that wants another shape edits the files after — the shape is
# the fixture's point and stays at the call site, as the section header says.
t_fake_host() {
	HOST=$1
	SLICE="$HOST/sys/fs/cgroup/user.slice/user-1000.slice"
	mkdir -p "$HOST/proc/self" "$SLICE/session-1.scope"
	printf '0::/user.slice/user-1000.slice/session-1.scope\n' >"$HOST/proc/self/cgroup"
	echo max >"$HOST/sys/fs/cgroup/user.slice/pids.max"
	echo "$2" >"$SLICE/pids.max"
	echo max >"$SLICE/session-1.scope/pids.max"
	echo 'cpu memory pids' >"$SLICE/session-1.scope/cgroup.controllers"
	printf 'MemTotal:        3902724 kB\nMemFree:          200000 kB\nMemAvailable:    %s kB\n' "$3" >"$HOST/proc/meminfo"
}

# t_no_user_manager <dir> — a systemctl that fails, to put first on PATH:
# stands in for a host with no user service manager, so the budget's ladder
# falls to rlimits wherever the suite runs.
t_no_user_manager() {
	mkdir -p "$1"
	printf '#!/bin/sh\nexit 1\n' >"$1/systemctl"
	chmod +x "$1/systemctl"
}

# t_uid_tasks — how many tasks this uid runs now. RLIMIT_NPROC counts the
# uid, not the tree, so a rlimit-rung leg sets its ceiling above this number
# and lets its own forks be what cross it. `ps -o nlwp=` is procps, not
# POSIX (the same footing as setsid): where ps has no nlwp column this
# prints 0 and the leg's margin is its whole ceiling.
t_uid_tasks() { ps -u "$(id -u)" -o nlwp= 2>/dev/null | awk '{ s += $1 } END { print s + 0 }'; }

# The manifest grammar, shared with the gate and bootstrap. Sourced here so
# every suite reads VERSION one way — and asserted, so a module that loads
# and defines nothing cannot turn manifest-driven loops into no-ops.
# shellcheck disable=SC1091
. "$T_ROOT/scripts/manifest.lib.sh"
command -v manifest_section >/dev/null 2>&1 || { echo "tests/lib.sh: scripts/manifest.lib.sh did not define manifest_section" >&2; exit 2; }

# The requirement-line grammar, shared with the gate's twin and the coverage
# check (#545): a suite that asks "is this a requirement line?" asks the home,
# never a pattern of its own — tests/requirement-grammar.test.sh holds that.
# The same home holds the fence rule (#557): a suite that asks "is this line
# inside a fence?" calls fence_strip.
# shellcheck disable=SC1091
. "$T_ROOT/scripts/requirement.lib.sh"
for _rl_fn in req_spec_lines fence_strip; do
	command -v "$_rl_fn" >/dev/null 2>&1 || { echo "tests/lib.sh: scripts/requirement.lib.sh did not define $_rl_fn" >&2; exit 2; }
done

# t_assert_skill_in_roster <name> — the three roster surfaces every shipped
# skill must appear on: VERSION's skills: manifest, the consumer manual
# template's quick-reference table, and the provenance file.
t_assert_skill_in_roster() {
	_sr_root="$T_ROOT"
	manifest_section skills <"$_sr_root/VERSION" | grep -qx -- "$1" &&
		pass "VERSION's skills manifest names $1" ||
		fail "VERSION's skills manifest does not name $1 — no consumer will ever be told it exists"
	grep -q "\`/$1\`" "$_sr_root/constitution/AGENTS.md.template" &&
		pass "the consumer manual template names /$1" ||
		fail "the consumer manual template never names /$1 — a stamped project cannot find it"
	grep -q -- "$1" "$_sr_root/.agents/skills/LICENSE-mattpocock-skills.md" &&
		pass "the provenance file accounts for $1" ||
		fail "the provenance file does not account for $1"
}

# t_ignored_commands — the slash commands the gate's policy file exempts from
# skill resolution (`claudeMdRefs.ignoreCommands` in config.mjs), one per line.
# Read from the file rather than mirrored: three hand-kept copies of that list
# had already drifted by the time this helper existed.
t_ignored_commands() {
	sed -n '/ignoreCommands: \[/,/\]/p' "$T_ROOT/scripts/docs-conformance/config.mjs" |
		grep -o '"/[a-z][a-z0-9-]*"' | tr -d '"'
}

# t_is_ignored_command <cmd> — true when the policy file exempts it.
t_is_ignored_command() { t_ignored_commands | grep -qx -- "$1"; }

# /review-pr's sub-agent roster — the one list every `data.agent` the chain
# writes is held to. Read from the skill file, never mirrored: two suites had
# each carried a copy of this reader (review of PR #441, M-1).
# t_roster_rows <skill file> — the rows of the one list, in file order.
t_roster_rows() { awk '/^\*\*The sub-agent roster\.\*\*/ { on = 1; next } on && /^- `/ { print } on && /^#/ { exit }' "$1"; }
# t_roster_of <skill file> — the rows' tokens, one per line.
t_roster_of() { t_roster_rows "$1" | sed -n 's/^- `\([^`]*\)` — .*/\1/p'; }

# The skill-suite scaffold (#223): four suites had each carried a hand copy of
# the tokeniser, the command and path resolution and the model-id ban, and the
# copies had drifted — one verdict weaker than the rest, one root list missing
# a root, every root list a hand mirror of the gate's pathRoots. Held once,
# here, the same way the roster block above and the ignored commands are.

# t_skill_label <file>... — the skill name(s) a message should blame: one
# directory name per file, deduplicated, joined by "/". A pair of skills
# tested together must not report the first one's name for the second one's
# dead reference.
t_skill_label() {
	for _sl_f; do basename "$(dirname "$_sl_f")"; done | sort -u | tr '\n' '/' | sed 's|/$||'
}

# t_skill_spans <file>... — code spans outside fenced blocks, one token per
# line: the same reading tests/kit-demo.sh gives the manual, applied to a
# skill and its sidecars. A missing file is skipped, not an error, so a suite
# can list an optional sidecar.
t_skill_spans() {
	for _ss_f; do
		[ -f "$_ss_f" ] || continue
		fence_strip "$_ss_f"
	done | grep -o '`[^`]*`' | tr -d '`' | tr ' \t' '\n\n'
}

# t_skill_path_roots — the gate's pathRoots, one per line, read from the
# policy file rather than mirrored.
t_skill_path_roots() {
	sed -n '/pathRoots: \[/,/\]/p' "$T_ROOT/scripts/docs-conformance/config.mjs" |
		grep -o '"[^"]*"' | tr -d '"'
}

# t_assert_skill_commands <min> <why> <file>... — every slash command the
# files' code spans name resolves to a skill on disk (minus the gate's
# exemptions), and at least <min> do; <why> completes the fail line when fewer
# resolve ("the skill should name at least …").
t_assert_skill_commands() {
	_sc_min=$1; _sc_why=$2; shift 2
	_sc_n=0
	for _sc_cmd in $(t_skill_spans "$@" | grep '^[([{"]*/[a-z]' | grep -o '/[a-z][a-z0-9-]*' | sort -u); do
		t_is_ignored_command "$_sc_cmd" && continue
		if [ -f "$T_ROOT/.agents/skills/${_sc_cmd#/}/SKILL.md" ]; then
			_sc_n=$((_sc_n + 1))
		else
			fail "$(t_skill_label "$@") names $_sc_cmd but .agents/skills/${_sc_cmd#/}/SKILL.md does not exist"
		fi
	done
	[ "$_sc_n" -ge "$_sc_min" ] &&
		pass "all $_sc_n slash commands in $(t_skill_label "$@") resolve" ||
		fail "only $_sc_n commands resolved — $_sc_why"
}

# t_skill_path_verdict <path> <file>... — why a repo path a skill names is not
# a dead reference: it exists in this tree, ships as a template, is a
# workflow bootstrap copies from templates/workflows/, is created by bootstrap
# (a line that creates or copies it — the KIT_ONLY deletion list and comments
# prove the opposite), or the skill names it conditionally
# ("when … exist"). Prints the verdict; returns 1 with nothing when none holds.
t_skill_path_verdict() {
	_pv_p=$1; shift
	[ -e "$T_ROOT/$_pv_p" ] && { echo "exists in this tree"; return 0; }
	[ -e "$T_ROOT/$_pv_p.template" ] && { echo "shipped as $_pv_p.template"; return 0; }
	# bootstrap copies templates/workflows/* into .github/workflows/ by a loop
	# that never names the file, so the copy source is the verdict.
	case "$_pv_p" in .github/workflows/*)
		[ -e "$T_ROOT/templates/workflows/$(basename "$_pv_p")" ] &&
			{ echo "copied from templates/workflows/ by bootstrap.sh"; return 0; } ;;
	esac
	grep -F -- "$_pv_p" "$T_ROOT/bootstrap.sh" | grep -v '^[[:space:]]*#' | grep -v '^KIT_ONLY=' |
		grep -Eq '(cp|mkdir|ln|stamp|printf|>|install)' &&
		{ echo "installed by bootstrap.sh"; return 0; }
	grep -F -- "$_pv_p" "$@" 2>/dev/null | grep -qi 'when .*exist' && { echo "named conditionally"; return 0; }
	return 1
}

# t_assert_skill_paths <min> <why> <file>... — every repo path under one of
# the gate's roots that the files' code spans name has a verdict, and at least
# <min> were checked; <why> completes the fail line when fewer were.
t_assert_skill_paths() {
	_sp_min=$1; _sp_why=$2; shift 2
	_sp_roots=$(t_skill_path_roots)
	_sp_n=0
	for _sp_tok in $(t_skill_spans "$@" | sed 's/[),.;:]*$//' | grep -v '[<>*$]' | grep '/' | sort -u); do
		_sp_hit=0
		for _sp_root in $_sp_roots; do
			case "$_sp_tok" in "$_sp_root"/*) _sp_hit=1; break ;; esac
		done
		[ "$_sp_hit" = 1 ] || continue
		_sp_n=$((_sp_n + 1))
		if _sp_why_ok=$(t_skill_path_verdict "$_sp_tok" "$@"); then
			pass "$_sp_tok — $_sp_why_ok"
		else
			fail "$_sp_tok is named by $(t_skill_label "$@") but resolves to nothing, in this tree or a bootstrapped one"
		fi
	done
	[ "$_sp_n" -ge "$_sp_min" ] && pass "$_sp_n repo paths checked" ||
		fail "only $_sp_n repo paths found — $_sp_why"
}

# t_assert_no_model_id <file>... — no model identifier anywhere: the tier
# resolves the model, and a skill or a ticket outlives the id.
t_assert_no_model_id() {
	if grep -Eiq 'claude-[a-z]+-[0-9]|gpt-[0-9]|gemini-[0-9]|\b(opus|sonnet|haiku) [0-9]' "$@"; then
		fail "$(t_skill_label "$@") names a model identifier — the tier resolves the model, a ticket outlives the id"
	else
		pass "no model identifier in $(t_skill_label "$@")"
	fi
}

# The trace-span helpers (M-4, review of PR #293): two suites had each carried
# a hand copy of the span tokeniser and the placeholder filler, and the copies
# had drifted on their first day — one knew a date placeholder, the other a
# blob file. Held once, here, the same way the skill-suite scaffold above is.

# t_trace_lines <file> — the lines that run the trace script, whatever the
# subcommand: the surface every trace rule reads.
t_trace_lines() { grep -E "sh scripts/trace\\.sh( |\`)" "$1" 2>/dev/null; }

# t_trace_spans <file> — the backticked `sh scripts/trace.sh …` spans, one per
# line, backticks stripped: the commands an agent following the document runs.
t_trace_spans() { grep -o '`sh scripts/trace\.sh[^`]*`' "$1" 2>/dev/null | tr -d '`'; }

# t_trace_runnable <span> [blob file] — the span an agent would type, with the
# document's placeholders made literal so the exit status is the script's own:
# a date placeholder becomes a date and a subject placeholder a subject FIRST
# (a read is exit 2 on `--since x`, and that would be the suite's fault);
# `[optional]` groups are dropped; `<one word>` becomes `x` and `<several
# words>` becomes `x y`, so a prose placeholder the document left unquoted
# breaks exactly as the real value would; an `a|b|c` choice becomes its first
# option; `$model` becomes `x`, an id the calling suite's agents policy must
# map (#569); `--blob x` becomes the file given, when one is; and the trailing
# `|| :` goes.
# A numbered reference `#<N>` becomes `#1`: a project that holds ticket, pr
# and prd to `<type>:#<digits>` refuses anything else (ticket #305).
# An iteration `data.iteration=<i>` becomes `1`: the script holds it to
# digits (ticket #420), and `x` would be the suite's fault, not the skill's;
# so do pr.iterate's counts, `data.applied=<count>` and its two siblings
# (ticket #466).
# The run an end names, `<the run id your begin printed>`, becomes the top of
# the stack the span runs against, read with `stack .` — the id the begin
# earlier in the document printed, as an agent would type it (ticket #543) —
# or, while a detached run is open in the registry, the newest one: a
# document's `begin --detached` pushes nothing, so its end names that run and
# not the stack's (ticket #782).
# A raise's id, `data.id='<its id, [CHML]-[0-9]+>'`, becomes `H-1` before the
# optional-group rule could read its bracket as one: the script holds it to
# that shape (ticket #567).
t_trace_runnable() {
	printf '%s\n' "$1" | sed \
		-e 's/ *|| *:$//' \
		-e "s/data\.id='<its id, \[CHML\]-\[0-9\]+>'/data.id='H-1'/g" \
		-e "s/<the run id your begin printed>/\"\$(sh scripts\/trace.sh runs | awk '\$2 == \"detached\" { print \$1 }' | sed -n '\$p' | grep . || sh scripts\/trace.sh stack . | sed -n 1p)\"/g" \
		-e 's/<YYYY-MM-DD>/2026-01-01/g' \
		-e 's/<type:ref>/pr:#1/g' \
		-e 's/ \[[^][]*\]//g' \
		-e 's/#<[^<>]*>/#1/g' \
		-e 's/data\.iteration=<[^<>]*>/data.iteration=1/g' \
		-e 's/data\.applied=<[^<>]*>/data.applied=1/g' \
		-e 's/data\.rejected=<[^<>]*>/data.rejected=1/g' \
		-e 's/data\.escalated=<[^<>]*>/data.escalated=1/g' \
		-e 's/data\.lenses=<[^<>]*>/data.lenses=6/g' \
		-e 's/data\.roster=<[^<>]*>/data.roster=6/g' \
		-e 's/<[^<>]* [^<>]*>/x y/g' -e 's/<[^<>]*>/x/g' \
		-e 's/<[^<>]* [^<>]*>/x y/g' -e 's/<[^<>]*>/x/g' \
		-e 's/=\([a-z][a-z0-9_-]*\)|[a-z0-9_|-]*/=\1/g' \
		-e 's/\$model/x/g' \
		-e "s|--blob x|--blob ${2:-x}|"
}

# t_assert_skill_frontmatter <skill dir> — the Agent Skills specification's
# frontmatter rules, held once for every skill suite: keys limited to the
# fields the specification defines (any case — an unexpected key is a finding
# whatever its case), name equal to the directory, description under 1024
# characters read to the next key, the body under 500 lines, supporting files
# one level deep.
t_assert_skill_frontmatter() {
	_sf_dir=$1
	_sf_file="$_sf_dir/SKILL.md"
	_sf_keys=$(awk 'NR == 1 { next } /^---/ { exit } /^[A-Za-z0-9_-]+:/ { sub(/:.*/, ""); print tolower($0) }' "$_sf_file")
	for _sf_k in $_sf_keys; do
		case "$_sf_k" in
		name | description | license | compatibility | metadata | allowed-tools) ;;
		*) fail "$_sf_file: frontmatter key '$_sf_k' is not one the Agent Skills specification defines — the kit ships vendor-neutral skills" ;;
		esac
	done
	printf '%s\n' "$_sf_keys" | grep -qx name && pass "$_sf_file carries name" || fail "$_sf_file lacks name"
	printf '%s\n' "$_sf_keys" | grep -qx description && pass "$_sf_file carries description" || fail "$_sf_file lacks description"
	_sf_name=$(awk 'NR == 1 { next } /^---/ { exit } /^name:/ { sub(/^name: */, ""); print; exit }' "$_sf_file")
	[ "$_sf_name" = "$(basename "$_sf_dir")" ] && pass "frontmatter name equals the directory name" ||
		fail "frontmatter name '$_sf_name' is not the directory name"
	_sf_desc=$(awk 'NR == 1 { next } /^---/ { exit } /^[A-Za-z0-9_-]+:/ { indesc = ($0 ~ /^description:/); if (indesc) { sub(/^description: */, ""); n += length($0) } ; next } indesc { n += length($0) + 1 } END { print n + 0 }' "$_sf_file")
	[ "${_sf_desc:-0}" -le 1024 ] && pass "description is $_sf_desc chars, within the specification's 1024" ||
		fail "description is $_sf_desc chars — the specification caps it at 1024"
	_sf_lines=$(wc -l <"$_sf_file" | tr -d ' ')
	[ "$_sf_lines" -le 500 ] && pass "SKILL.md is $_sf_lines lines, under the 500 the specification recommends" ||
		fail "SKILL.md is $_sf_lines lines — over the 500 the specification recommends; move reference material to a sidecar"
	_sf_deep=$(find "$_sf_dir" -mindepth 2 -type f | head -1)
	[ -z "$_sf_deep" ] && pass "supporting files are one level deep" || fail "a supporting file is nested deeper than one level: $_sf_deep"
}

# t_field_tokens <field-name> [<policy file>] — the value(s) of a field, as
# `sh scripts/vocab.sh fields` prints them. With no policy file, read from
# $FIELDS, which the suite set once from that same command; with one, the
# checker is run against that file here. Handles the optional (open) mark that
# vocabularies a consumer can extend carry.
t_field_tokens() {
	if [ $# -ge 2 ]; then
		VOCAB_CONFIG="$2" sh "$T_ROOT/scripts/vocab.sh" fields 2>/dev/null
	else
		printf '%s\n' "$FIELDS"
	fi | sed -n "s/^$1\( (open)\)\{0,1\}: //p"
}

# t_guards_config <repo> <contents> — the guards' policy file of a fixture
# repo, scripts/guards.config.sh, holding <contents> and a newline.
t_guards_config() { t_write "$1" "scripts/guards.config.sh" "$2
"; }

# t_write_config <path> <contents> — <contents> and a newline, written to
# <path>, its directory made first.
t_write_config() {
	mkdir -p "$(dirname "$1")"
	printf '%s\n' "$2" >"$1"
}

# t_resolve_tier <args> — scripts/agents.lib.sh, run as an agent runs it,
# streams kept apart (t_exec owns why).
t_resolve_tier() { t_exec sh "$T_ROOT/scripts/agents.lib.sh" "$@"; }

# t_line_of <file> <literal> — the number of the first line of <file> holding
# <literal> as a fixed string; empty when none does.
t_line_of() { grep -n -F -- "$2" "$1" | head -1 | cut -d: -f1; }

# t_text_has <text> <fixed string> <why> [<whose>] — one pass/fail per token
# held in a block of text a suite has already cut out, so a failure names the
# token that went missing rather than the whole block. <whose>, when given,
# names the block in the fail line ("the stamp bullet never says …").
t_text_has() {
	printf '%s\n' "$1" | grep -qF -- "$2" &&
		pass "'$2' — $3" ||
		fail "${4:+$4 }never says '$2' — $3"
}

# t_fence <file> <holds|opens> <needle> [<language>] — the body of the first
# fenced block of <file> opened with ```<language> (sh when omitted) that the
# needle picks, printed verbatim; nothing when none does, which the caller
# asserts on — it refuses to be vacuous. The two modes are the two ways a
# suite names the fence it runs:
#   holds — the body holds <needle> as a fixed string, anywhere. The needle is
#           usually a function's `name()`, so the fence that defines it is the
#           one lifted, to be sourced and run.
#   opens — the body's FIRST line matches <needle>, an ERE. The suites that run
#           a document's own fenced steps (UPDATING.md's recipe, SETUP.md's
#           spine, the adoption arm) name each step by how it opens.
# Either way a document's executable text is run, never a mirror of it, so an
# edit that breaks a fence breaks the suite instead of the next consumer.
# Any other mode is refused — status 2, a line on stderr, nothing printed —
# so a misspelt mode reads as a broken call, not as a missing fence.
t_fence() {
	case $2 in
	holds | opens) ;;
	*)
		echo "t_fence: mode '$2' is not holds|opens" >&2
		return 2
		;;
	esac
	awk -v mode="$2" -v needle="$3" -v lang="${4:-sh}" '
		$0 == "```" lang { on = 1; n = 0; buf = ""; hit = 0; next }
		on && /^```$/    { on = 0; if (hit || (mode == "holds" && index(buf, needle))) { printf "%s", buf; exit } next }
		on {
			n++
			if (mode == "opens" && n == 1 && $0 ~ needle) hit = 1
			buf = buf $0 "\n"
		}
	' "$1"
}

# t_lift_shape <file> <first-line ERE> <out> — a declared return shape: the
# first fenced block whose first line matches the pattern, from that line up
# to the next fence line, written to <out>. A shape is spelled ONCE, as a
# fence, so a reader's prompt can quote it and a suite can read it.
t_lift_shape() {
	awk -v pat="$2" '/^```/ { if (on) exit; hold = 1; next }
		hold { hold = 0; if ($0 ~ pat) on = 1 }
		on { print }' "$1" >"$3"
}

# t_stub_gh <dir> <body file> [<prelude file>] — writes <dir>/gh, an
# executable stub of the forge CLI that prints <body file> (its path baked in
# at write time) whatever it is asked. The prelude's lines, when given, run
# first, verbatim: what a suite needs on top — a log of every call, a failure
# mode — stays the suite's own, and only the stub's frame is shared.
t_stub_gh() {
	mkdir -p "$1"
	{
		printf '#!/bin/sh\n'
		[ -z "${3:-}" ] || cat "$3"
		printf "cat '%s'\n" "$(printf '%s' "$2" | sed "s/'/'\\\\''/g")"
	} >"$1/gh"
	chmod +x "$1/gh"
}

# t_install_stubs <dir> — writes <dir>/uname, <dir>/wget and <dir>/curl, the
# no-network stand-ins install.sh's suites put first on PATH (T-108). Each
# reads the environment of the call, never of the write:
#
# - `uname`: `-s` and `-m` (and `-sm`, `-ms`, `-p`, no argument) answer
#   STUB_UNAME_S and STUB_UNAME_M when set, and the real uname otherwise —
#   `-sm` and `-ms` alike print the OS then the machine, the real one's order;
# - `wget`: logs `wget <args>` to STUB_LOG and always fails, so install.sh
#   downloads with curl;
# - `curl`: logs `curl <url>` to STUB_LOG, then serves the fake release in
#   STUB_RELEASE. A URL holding `releases/download/<STUB_TAG>/<file>` or
#   `releases/latest/download/<file>` gets the file (`-o <path>`, `-O`, or
#   stdout) and logs `fetched <file>`, or a 404 (exit 22) logging `missing
#   <url>`; any other URL holding `releases/latest` is the newest-release query,
#   answered the three ways GitHub does — the API's JSON `"tag_name"`, a `-I`
#   head's `location:` header, a `-w '%{url_effective}'` tag URL; every other
#   URL fails (exit 6) and logs `unmapped <url>`. STUB_OFFLINE=1 fails every
#   URL (exit 6) before any of that.
t_install_stubs() {
	mkdir -p "$1"
	_tis_uname=$(command -v uname)
	cat >"$1/uname" <<EOF
#!/bin/sh
# the platform probe, stubbed: STUB_UNAME_S / STUB_UNAME_M, else the real one.
if [ "\$#" = 1 ]; then
	case "\$1" in
	-s) [ -n "\${STUB_UNAME_S:-}" ] && { echo "\$STUB_UNAME_S"; exit 0; } ;;
	-m | -p) [ -n "\${STUB_UNAME_M:-}" ] && { echo "\$STUB_UNAME_M"; exit 0; } ;;
	-sm | -ms) [ -n "\${STUB_UNAME_S:-}" ] && { echo "\$STUB_UNAME_S \$STUB_UNAME_M"; exit 0; } ;;
	esac
elif [ "\$#" = 0 ] && [ -n "\${STUB_UNAME_S:-}" ]; then
	echo "\$STUB_UNAME_S"
	exit 0
fi
exec "$_tis_uname" "\$@"
EOF

	cat >"$1/wget" <<'EOF'
#!/bin/sh
# no network: wget is stubbed off.
echo "wget $*" >>"$STUB_LOG"
echo "wget: stubbed off by tests/lib.sh" >&2
exit 1
EOF

	cat >"$1/curl" <<'EOF'
#!/bin/sh
# no network: curl serves the fake release in STUB_RELEASE, tag STUB_TAG,
# logging to STUB_LOG; STUB_OFFLINE=1 fails every URL.
url='' out='' remote=0 head=0 wout='' odir=''
while [ "$#" -gt 0 ]; do
	case "$1" in
	-o | --output) out=$2; shift 2; continue ;;
	-O | --remote-name) remote=1 ;;
	-I | --head) head=1 ;;
	-w | --write-out) wout=$2; shift 2; continue ;;
	--output-dir) odir=$2; shift 2; continue ;;
	-H | --header | -A | --user-agent | -m | --max-time | --connect-timeout | --retry | --retry-delay | --retry-max-time | --proto | --proto-redir | -u | --user | -e | --referer | -X | --request | -d | --data | -r | --range | -K | --config | --tlsv1.2 | --tlsv1.3)
		case "$1" in --tlsv1.*) ;; *) shift ;; esac ;;
	*://*) url=$1 ;;
	--*) ;;
	-*)
		case "$1" in *I*) head=1 ;; esac
		case "$1" in *O*) remote=1 ;; esac
		case "$1" in
		*o) out=$2; shift ;;
		*w) wout=$2; shift ;;
		*H | *A | *m | *u | *e | *X | *d | *r | *K) shift ;;
		esac ;;
	esac
	shift
done
echo "curl $url" >>"$STUB_LOG"
if [ "${STUB_OFFLINE:-0}" = 1 ]; then
	echo "curl: (6) Could not resolve host (offline, stubbed by tests/lib.sh)" >&2
	exit 6
fi
name=${url##*/}
name=${name%%\?*}
serve() {
	if [ -n "$out" ] && [ "$out" != - ]; then
		cat "$1" >"$out"
	elif [ "$remote" = 1 ]; then
		cat "$1" >"${odir:-.}/$name"
	else
		cat "$1"
	fi
}
case "$url" in
*/releases/download/"$STUB_TAG"/* | */releases/latest/download/*)
	if [ -f "$STUB_RELEASE/$name" ]; then
		echo "fetched $name" >>"$STUB_LOG"
		serve "$STUB_RELEASE/$name"
		exit 0
	fi
	echo "missing $url" >>"$STUB_LOG"
	echo "curl: (22) The requested URL returned error: 404" >&2
	exit 22 ;;
*releases/latest*)
	tagurl="https://github.com/agranado2k/agentic-sdlc/releases/tag/$STUB_TAG"
	if [ "$head" = 1 ]; then
		printf 'HTTP/2 302\r\nlocation: %s\r\n\r\n' "$tagurl"
	elif [ -n "$wout" ]; then
		case "$wout" in *url_effective*) printf '%s' "$tagurl" ;; esac
	else
		printf '{\n  "url": "https://api.github.com/repos/agranado2k/agentic-sdlc/releases/1",\n  "tag_name": "%s",\n  "name": "%s",\n  "draft": false,\n  "prerelease": false\n}\n' "$STUB_TAG" "$STUB_TAG" >"${out:-/dev/stdout}"
	fi
	exit 0 ;;
esac
echo "unmapped $url" >>"$STUB_LOG"
echo "curl: (6) Could not resolve host (stubbed by tests/lib.sh)" >&2
exit 6
EOF
	chmod +x "$1/uname" "$1/wget" "$1/curl"
}

# t_check_run <check file> <function> <arg>... — one call of a check lifted
# out of a skill's fence (t_fence, holds), run where a consumer runs it: from
# $PROJECT/$WHERE (a project of the suite's own, holding scripts/vocab.sh and
# the shipped policy file), VOCAB_CONFIG unset unless POLICY_FOR names a
# policy file. Its streams land in $SCRATCH/verdict.out and verdict.err, for
# the assertions that read what a check printed; the status is the
# function's. A suite's `verdict` maps its own arguments onto this — the one
# frame both typed-return suites run their checks in.
t_check_run() {
	(cd "$PROJECT/${WHERE:-}" && unset VOCAB_CONFIG && { [ -z "${POLICY_FOR:-}" ] || export VOCAB_CONFIG="$POLICY_FOR"; } &&
		sh -c '. "$1"; shift; "$@"' _ "$@") >"$SCRATCH/verdict.out" 2>"$SCRATCH/verdict.err"
}

# t_verdict_is <accepted|refused> <label> <verdict arg>... — runs the suite's
# own `verdict` (over t_check_run) with the arguments given, and asserts the
# check's answer. A frame that cannot run the check is a fail either way, and
# says which part is missing: no `verdict` function, no lifted check ($CHECK
# empty or missing), or no $PROJECT directory to run it in. Each would
# otherwise read as a refusal — a missing function is status 127, a failed cd
# a non-zero subshell — and pass every `refused` assertion vacuously (review
# of PR #450, M-1). The streams are emptied before the run, so a fail line
# never quotes an earlier call's.
# Two knobs carry what the suites differ in. They are globals, not arguments,
# because a suite sets each once — at its top, or once per skill it holds —
# and never per call:
#   T_VERDICT_PREFIX  — put before every label (the skill under test, when one
#                       suite holds several)
#   T_VERDICT_REFUSED — a command given the label, prefix and all, after a
#                       refusal, for a suite that also holds WHAT a refusal
#                       printed; unset, the refusal itself is the pass
t_verdict_is() {
	_vi_want=$1 _vi_label="${T_VERDICT_PREFIX:-}$2"
	shift 2
	: >"$SCRATCH/verdict.out"
	: >"$SCRATCH/verdict.err"
	if ! command -v verdict >/dev/null 2>&1; then
		fail "$_vi_label — no verdict function defined: the suite never ran its check"
		return
	elif [ ! -s "${CHECK:-}" ]; then
		fail "$_vi_label — no lifted check at '${CHECK:-}': an absent check accepts nothing and refuses nothing"
		return
	elif [ -z "${PROJECT:-}" ] || [ ! -d "$PROJECT/${WHERE:-}" ]; then
		fail "$_vi_label — no project directory at '${PROJECT:-}/${WHERE:-}' to run the check in"
		return
	elif verdict "$@"; then _vi_got=accepted
	else _vi_got=refused
	fi
	case $_vi_want.$_vi_got in
	accepted.accepted) pass "$_vi_label" ;;
	accepted.*) fail "$_vi_label — refused: $(cat "$SCRATCH/verdict.out" "$SCRATCH/verdict.err" 2>/dev/null | tr '\n' ' ')" ;;
	refused.refused)
		if [ -n "${T_VERDICT_REFUSED:-}" ]; then "$T_VERDICT_REFUSED" "$_vi_label"; else pass "$_vi_label"; fi
		;;
	*) fail "$_vi_label — the documented check accepted it" ;;
	esac
}

# t_hold_reader_step <skill> <flat> <say-so words> [<label prefix>] — the
# reader step of a typed-return fence, held to one spawn order (ticket #406).
# <flat> is <skill> flattened one paragraph per line; the step is the
# paragraph opening '**A tool-restricted subagent reads'. The adapter says an
# in-session spawn withholds nothing — "no shell" in a prompt is a request,
# not a restriction — and documents a path through the agent CLI that does
# withhold, run from the scratch directory so the text and the return file
# are the reader's whole reach. So the step names that path first and the
# prompt-restricted subagent second, as the fallback — taken where the adapter
# documents no path, or where the run through it fails (review of PR #440,
# M-3) — and the fallback clause is held as ONE span: the subagent restricted
# by its prompt alone, the return directory made new first, the <say-so
# words>, and which trigger it was, named. One span, because four substring
# searches over the paragraph's tail tied none of them to the fallback (local
# review of PR #440, M-3 and M-4). The adapter names the command; the skill
# names none — skills ship unstamped and name no vendor — so a flag planted
# in the skill goes red, whatever its case and whether or not a code span
# wraps it (review of PR #440, M-4). One copy, for the two suites that hold
# the three skills (review of PR #440, M-1).
t_hold_reader_step() {
	_hr_skill=$1 _hr_flat=$2 _hr_p=${4:-}
	_hr_duty=$(printf '%s' "$3" | tr 'A-Z' 'a-z')
	_hr_reader=$(grep '^\*\*A tool-restricted subagent reads' "$_hr_flat")
	# Held case-blind, with one spelling of the fallback: a bait that capitalises
	# "Fall back" or writes "fallback" is the same order, and must go red the same.
	_hr_reader=$(printf '%s' "$_hr_reader" | tr 'A-Z' 'a-z' | sed 's/fallback/fall back/g')
	if [ -n "$_hr_reader" ]; then
		pass "${_hr_p}the reader step is one paragraph, found by its opening words"
	else
		fail "${_hr_p}the reader step no longer opens '**A tool-restricted subagent reads' — nothing below can find it"
		return 1
	fi
	_hr_before=${_hr_reader%%fall back*}
	# One arm for presence and order both: a step that never names the path
	# fails it the same way as one naming it after the fallback.
	case $_hr_before in
	*"restricted path"*) pass "${_hr_p}the reader step names the adapter's restricted path, before the fallback" ;;
	*) fail "${_hr_p}the reader step never names a restricted path, or names it after the fallback — the restricted path is the first spawn, not the alternative" ;;
	esac
	# The fallback's two triggers, both named before it: the adapter documents
	# no path, or the run through the path fails. A run that fails is not a
	# path that exists; "where no such path exists" alone left it uncovered.
	case $_hr_before in
	*"documents no such path"*) pass "${_hr_p}the fallback is taken where the adapter documents no such path" ;;
	*) fail "${_hr_p}the fallback's first trigger is unnamed — it is taken where the adapter documents no such path" ;;
	esac
	case $_hr_before in
	*"the run through it fails"*) pass "${_hr_p}…or where the run through it fails" ;;
	*) fail "${_hr_p}the fallback's second trigger is unnamed — a run through the restricted path that fails falls back too" ;;
	esac
	# The fallback clause, one span: what is fallen back to, the return
	# directory made new before it runs (a failed run's partial output is not
	# what the check reads), the say-so, and the trigger named in it.
	_hr_clause="fall back to a subagent restricted by its prompt alone, \`\$scratch/out\` made new first, and $_hr_duty — naming which trigger it was, no path documented or a run that failed"
	case $_hr_reader in
	*"$_hr_clause"*) pass "${_hr_p}…to a subagent restricted by its prompt alone, the return directory made new first, and it $_hr_duty naming which trigger it was — one clause" ;;
	*) fail "${_hr_p}the fallback clause moved — expected, after the triggers: '$_hr_clause'" ;;
	esac
	case $_hr_reader in
	*"the adapter names the command"*) pass "${_hr_p}the adapter names the command; the skill names none" ;;
	*) fail "${_hr_p}the reader step should say the adapter names the command — a skill ships unstamped and names no vendor's" ;;
	esac
	case $_hr_reader in
	*'run from `$scratch`'*) pass "${_hr_p}…run from the scratch directory, the one directory the reader reaches" ;;
	*) fail "${_hr_p}the reader step should run the restricted path from \`\$scratch\` — from anywhere else, the caller's tree is in reach" ;;
	esac
	# The generic net: a flag after a space, a backtick or a paren — a code
	# span or a parenthesis hides nothing — on the lower-cased step, so a
	# capitalised flag is caught too.
	if printf '%s' "$_hr_reader" | grep -q '[ `(]--[a-z]'; then
		fail "${_hr_p}the reader step carries a flag ($(printf '%s' "$_hr_reader" | sed 's/.*[ `(]\(--[a-z-]*\).*/\1/')) — the adapter names the command, the skill names no vendor's flag"
	else
		pass "${_hr_p}the reader step carries no flag of any name"
	fi
	# The named net, whole file, case-blind: a flag planted outside the step,
	# or spelled `Claude -p`, goes red the same. The one list, here.
	for _hr_flag in '--tools' '--restricted' '--strict-mcp-config' 'claude -p'; do
		assert_file_lacks_any_case "$_hr_skill" "$_hr_flag" "a vendor's flag or command is the adapter's to name, never the skill's"
	done
}

# t_adr_successor <records dir> <NNNN> — the path of the record that supersedes
# ADR-NNNN, found through the old record's own Status line, "Superseded by
# MMMM": the one hop a reader takes (ADR-0021 clause 3). Prints nothing when
# the record is not superseded or its successor has no file.
t_adr_successor() {
	_ts_old=$(ls "$1"/"$2"-*.md 2>/dev/null | head -1)
	[ -n "$_ts_old" ] || return 0
	_ts_next=$(sed -n 's/^- \*\*Status\*\*: Superseded by \([0-9][0-9][0-9][0-9]\)$/\1/p' "$_ts_old")
	[ -n "$_ts_next" ] || return 0
	ls "$1"/"$_ts_next"-*.md 2>/dev/null | head -1
}

# t_adr_clause <record> <N> — clause N of a record's Decision outcome,
# flattened to one line: from "N. **" to the next numbered clause or the next
# section. Nothing when the record or the clause is missing.
t_adr_clause() {
	awk -v n="$2" '
		/^## Decision outcome/ { d = 1; next }
		d && !on && $0 ~ "^" n "\\. \\*\\*" { on = 1; print; next }
		on && (/^[0-9]+\. / || /^## /) { exit }
		on' "${1:-/dev/null}" 2>/dev/null | tr '\n' ' ' | tr -s ' '
}

# t_adr_clause_title <record> <N> — the bold lead of clause N of a record's
# Decision outcome, without its closing full stop: "One event per line".
t_adr_clause_title() {
	t_adr_clause "$1" "$2" | sed -n 's/^[0-9]*\. \*\*\([^*]*\)\*\*.*/\1/p' | sed 's/[.:]$//'
}
