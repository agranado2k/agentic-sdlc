#!/bin/sh
# tests/agent-dispatch.test.sh — running a capability tier on another agent harness.
#
# The suite drives a STUB AGENT HARNESS: a script that prints its argv and its
# stdin and exits. That is deliberate and it is the only honest way to test
# this file. A real vendor would make the suite depend on an account, a
# network, a model's mood and a bill — none of which are properties of the
# dispatcher — and it would be testing the vendor rather than the wiring. What
# this file is responsible for is which command got built, what reached it, and
# what happened when something was wrong. A stub answers all three exactly.
#
# THE CASE THAT MATTERS MOST IS EXIT 3. An unconfigured project declares no
# agent harness, every tier is in-session, and the dispatcher must hand the
# caller the model id and get out of the way — the behaviour the kit had before
# this file existed. A dispatcher that treated "no agent harness" as an error
# would break every project that never asked for one.
#
# THE CASE THAT MATTERS SECOND IS THE MODEL WHITELIST. The command template is
# eval'd, so a model id is interpolated into a string that is then executed. An
# id carrying a semicolon is a command, and the suite plants one.
#
# Usage: sh tests/agent-dispatch.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
DISPATCH="$KIT/scripts/agent-dispatch.sh"

# shellcheck source=./lib.sh
. "$KIT/tests/lib.sh"
t_init

STUB="$SCRATCH/stub-agent-harness"
cat >"$STUB" <<'EOF'
#!/bin/sh
echo "ARGV: $*"
echo "STDIN-BEGIN"
cat
echo "STDIN-END"
EOF
chmod +x "$STUB"

CFG="$SCRATCH/agents.config.sh"
cat >"$CFG" <<EOF
AGENT_HARNESSES='stub other'
AGENT_HARNESS_STUB_CMD='$STUB --flag {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_TIER_IMPLEMENTER='stub:model-for-implementing'
AGENT_TIER_IMPLEMENTER_CONTENT='stub:model-for-prose'
AGENT_TIER_PLANNER='model-for-planning'
AGENT_TIER_REVIEWER='other:model-for-reviewing'
AGENT_TIER_MECHANICAL='stub:bad;id'
EOF
AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

# dispatch <args> — the dispatcher, streams kept apart (t_exec in
# tests/lib.sh owns why).
dispatch() { t_exec sh "$DISPATCH" "$@"; }

# THE SUITE COUNTS ONLY ITS OWN SLEEPS (#336). Several legs prove the dispatcher
# left no `sleep N` behind by counting them — and counted the HOST's: a sibling
# session's wait loop on the same number turned this suite red for a reason
# outside the tree. Two filters narrow the count, and that is all they give:
# a leg counts the `sleep N` in this suite's process group, minus the ones
# alive before the leg began. The group: every process this suite starts
# inherits it, and keeps it when it is re-parented — which is exactly the
# leftover these legs hunt, so a parent-pid walk would lose it — while another
# session's shell normally runs in a group of its own. The baseline: a sleep
# its caller started in the SAME group (`sleep 20 & sh tests/…`) was alive
# before the dispatch and is not the dispatch's. Neither filter is isolation:
# a sleep another process starts in this group during a leg is still counted.
# Exact args, not `pgrep -f`: a loose pattern matches any process whose
# command line mentions the number — including the suite's own.
SUITE_PGID=$(ps -o pgid= -p $$ | tr -d ' ')
# own_sleep_pids N — pids of `sleep N` in this suite's process group, one a line.
own_sleep_pids() {
	ps -A -o pid= -o pgid= -o args= 2>/dev/null |
		awk -v n="$1" -v g="$SUITE_PGID" '$2 == g && $3 == "sleep" && $4 == n && NF == 4 { print $1 }'
}
# new_sleep_pids N BASELINE — those of them that were not in BASELINE (an
# earlier own_sleep_pids answer): the sleeps the leg itself left behind.
new_sleep_pids() {
	own_sleep_pids "$1" | awk -v before=" $(printf '%s' "$2" | tr '\n' ' ') " 'index(before, " " $1 " ") == 0'
}
# new_sleeps N BASELINE — how many.
new_sleeps() { new_sleep_pids "$@" | wc -l | tr -d ' '; }
# await_sleep PID N — wait, bounded, until ps shows PID as `sleep N`: a pid
# from `&` can be read while it is still the forked shell, before the exec.
# Prints the pid's process group once it is visible; nothing if it never is.
# About five seconds either way: a 50 ms nap is one try, and where sleep takes
# whole seconds only, each one-second nap spends twenty.
await_sleep() {
	_as_try=0
	until ps -o args= -p "$1" 2>/dev/null | awk -v n="$2" '$1 == "sleep" && $2 == n && NF == 2 { ok = 1 } END { exit !ok }'; do
		_as_try=$((_as_try + 1))
		[ "$_as_try" -gt 100 ] && return 0
		sleep 0.05 2>/dev/null || { sleep 1; _as_try=$((_as_try + 19)); }
	done
	ps -o pgid= -p "$1" 2>/dev/null | tr -d ' '
}
# await_file TEST PATH SECONDS — wait, bounded, until `[ TEST PATH ]` holds:
# what a signal leg waits on before it signals is the worker's own marker,
# never the clock (#402; L-4, review of PR #290). Exit 0 once it holds, 1 once
# SECONDS have passed without it — and a 1 is the caller's to FAIL, never to
# signal on anyway. A 0.1 s nap spends a tenth of a second of the budget; where
# sleep takes whole seconds only, each one-second nap spends ten tenths.
await_file() {
	_af_try=0
	until [ "$1" "$2" ]; do
		[ "$_af_try" -ge $(($3 * 10)) ] && return 1
		_af_try=$((_af_try + 1))
		sleep 0.1 2>/dev/null || { sleep 1; _af_try=$((_af_try + 9)); }
	done
}
# bait_term TEST MARKER COMMAND… — run COMMAND in the background, wait until
# `[ TEST MARKER ]` holds, send it $bt_sig (TERM unless the caller set it)
# there and reap it: bt_status is then its exit status. Exit 1 when the marker
# never came in 30s — the caller's to FAIL, never to signal on anyway — with
# COMMAND taken down TERM first, so a dispatcher already past its trap takes
# its worker with it, and KILL after a grace, for one still short of it.
bait_term() {
	_bt_test=$1 _bt_mark=$2
	shift 2
	"$@" >/dev/null 2>&1 &
	_bt_pid=$!
	if ! await_file "$_bt_test" "$_bt_mark" 30; then
		kill -TERM "$_bt_pid" 2>/dev/null
		sleep 1
		kill -KILL "$_bt_pid" 2>/dev/null
		wait "$_bt_pid" 2>/dev/null
		return 1
	fi
	kill -"${bt_sig:-TERM}" "$_bt_pid" 2>/dev/null
	wait "$_bt_pid" 2>/dev/null
	bt_status=$?
}
# A BAIT HOLDS THE DISPATCHER STILL at one point, for three seconds, as a
# loaded host would. The dispatcher is a forward to the program (T-125), so a
# bait is a stand-in for a command the dispatcher runs at that point, never an
# edit of its text; the stand-in writes MARKER as the hold begins and runs the
# real command, so nothing else about the dispatch changes.
#
# bait_trace DIR MARKER SUBCOMMAND — the dispatcher in DIR beside links to its
# real siblings, its trace.sh the stand-in: `begin` is held after the real one
# returned, which is the last moment before the spawn is written; `current`
# before, which is between the spawn's record and the worker's start.
bait_trace() {
	mkdir -p "$1"
	for _f in "$KIT"/scripts/*; do
		[ "${_f##*/}" = trace.sh ] || ln -s "$_f" "$1/${_f##*/}"
	done
	cat >"$1/trace.sh" <<BAIT
#!/bin/sh
hold() { : >"$2"; sleep 3; }
[ "\$1" = "$3" ] || exec sh "$KIT/scripts/trace.sh" "\$@"
[ "\$1" = begin ] || hold
sh "$KIT/scripts/trace.sh" "\$@"
_st=\$?
[ "\$1" != begin ] || hold
exit "\$_st"
BAIT
}
# bait_tool DIR MARKER TOOL — DIR/TOOL, for the front of PATH: `mktemp` held
# before it makes the dispatch scratch, `rm` after it removed it.
bait_tool() {
	mkdir -p "$1"
	cat >"$1/$3" <<BAIT
#!/bin/sh
case "\$*" in *agent-dispatch.*) ;; *) exec "$(command -v "$3")" "\$@" ;; esac
hold() { : >"$2"; sleep 3; }
[ "$3" = rm ] || hold
"$(command -v "$3")" "\$@"
_st=\$?
[ "$3" != rm ] || hold
exit "\$_st"
BAIT
	chmod +x "$1/$3"
}
# bait_reached MARKER LABEL — a hold that never began proves nothing.
bait_reached() {
	[ -e "$1" ] && pass "the bait held the dispatcher$2" || fail "the bait never held the dispatcher$2 — its leg proved nothing"
}
# assert_term_aftermath STATUS SLEEPS_BEFORE LABEL — after a signal leg: the
# dispatcher exited STATUS, no worker from $PIDFILE is still running, and no
# `sleep 50` of a watchdog outlived it.
assert_term_aftermath() {
	[ "$bt_status" = "$1" ] && pass "a signal to the dispatcher exits $1$3" || fail "a signal to the dispatcher exited $bt_status, not $1$3"
	if [ -s "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
		fail "a worker outlived the signal to the dispatcher$3"
		kill -KILL "$(cat "$PIDFILE")" 2>/dev/null
	else
		pass "…and no worker outlives it$3"
	fi
	leftover=$(new_sleeps 50 "$2")
	[ "$leftover" = 0 ] && pass "…nor a watchdog sleep$3" || fail "$leftover watchdog sleep(s) outlived the dispatcher$3"
}
# ---------------------------------------------------------------------------
banner "The suite counts only the sleeps it started"
# ---------------------------------------------------------------------------
# The filters can see, and each one cuts: a count that read nothing — no
# group, or a ps that answered nothing — would pass every leg below with the
# dispatcher broken, and a count without one of its filters would count the
# host's sleeps again. Three sleeps of one number: one of the suite's own alive
# before the baseline, and two started after it — one of the suite's own, and
# a decoy in a process group of its own, the shape of another session's. Only
# the suite's own new one is counted. `setsid` is util-linux, not POSIX (the
# same footing as tests/lib.sh's ps columns); `set -m` is the fallback, and
# without a tty dash and busybox ash ignore it. A host where neither gives the
# decoy a group of its own cannot stage another session's sleep: the decoy is
# dropped before the count, and the leg says the group filter went unproven
# here rather than failing a dispatcher that is fine.
[ -n "$SUITE_PGID" ] || fail "this suite could not read its own process group — the leftover-sleep legs below would count nothing"
sleep 7337 &
held=$!
await_sleep "$held" 7337 >/dev/null
sleeps_before=$(own_sleep_pids 7337)
if command -v setsid >/dev/null 2>&1; then
	setsid sleep 7337 &
	decoy=$!
else
	set -m
	sleep 7337 &
	decoy=$!
	set +m
fi
decoy_pgid=$(await_sleep "$decoy" 7337)
if [ -z "$decoy_pgid" ] || [ "$decoy_pgid" = "$SUITE_PGID" ]; then
	printf '  skip  %s\n' "the decoy 'sleep 7337' got no process group of its own (no setsid, and no job control without a tty) — the group filter goes unproven on this host"
	kill "$decoy" 2>/dev/null
	wait "$decoy" 2>/dev/null
fi
sleep 7337 &
probe=$!
await_sleep "$probe" 7337 >/dev/null
[ "$(new_sleep_pids 7337 "$sleeps_before")" = "$probe" ] &&
	pass "the leftover count sees a sleep this suite started — not one alive before its baseline, not one in another process group" ||
	fail "the leftover count saw [$(new_sleep_pids 7337 "$sleeps_before" | tr '\n' ' ')] as new 'sleep 7337', not only [$probe] — the legs below cannot go red, or count the host's"
kill "$held" "$probe" "$decoy" 2>/dev/null
wait "$held" "$probe" "$decoy" 2>/dev/null

# ---------------------------------------------------------------------------
banner "A signal leg waits on a marker, bounded, and a timeout is a fail"
# ---------------------------------------------------------------------------
# await_file is what the signal legs below wait on before they signal: the
# worker's own marker, never the clock (#402). Its budget has to be real
# seconds on every sleep — a whole-second-only sleep that refused 0.1 would
# otherwise spin the budget away at once and send the TERM early — and it has
# to say when it ran out, so a leg can fail rather than signal a worker
# nobody saw start.
AF_MISSING="$SCRATCH/await-file.never"
rm -f "$AF_MISSING"
await_file -e "$AF_MISSING" 1
[ $? = 1 ] && pass "await_file reports a marker that never appeared — exit 1, not 0" ||
	fail "await_file returned 0 for a marker that never appeared — a leg would signal a worker nobody saw"
AF_WHOLE="$SCRATCH/whole-second-sleep"
mkdir -p "$AF_WHOLE"
AF_HITS="$SCRATCH/whole-second-sleep.hits"
: >"$AF_HITS"
cat >"$AF_WHOLE/sleep" <<WHOLE
#!/bin/sh
echo "\$1" >>"$AF_HITS"
case \$1 in *[!0-9]*) echo "sleep: invalid time interval '\$1'" >&2; exit 1 ;; esac
exec $(command -v sleep) "\$1"
WHOLE
chmod +x "$AF_WHOLE/sleep"
start=$(date +%s)
(PATH="$AF_WHOLE:$PATH" await_file -e "$AF_MISSING" 3)
af_status=$?
took=$(( $(date +%s) - start ))
# Bounded both ways: under two seconds the wait collapsed; at ten or more a
# whole-second nap is spending one tenth, and the legs' 30 s would be 300 s.
# A shell whose sleep is a builtin never calls the stub, and proves nothing.
if ! grep -qx 1 "$AF_HITS"; then
	skip "this shell's sleep never reached the whole-second stub — the fallback goes unproven here"
elif [ "$af_status" = 1 ] && [ "$took" -ge 2 ] && [ "$took" -lt 10 ]; then
	pass "where sleep takes whole seconds only, the budget is still spent in seconds (${took}s)"
else
	fail "under a whole-second-only sleep await_file returned $af_status after ${took}s of a 3s budget — the wait collapsed or overran"
fi
AF_LATE="$SCRATCH/await-file.late"
rm -f "$AF_LATE"
(sleep 1; echo x >"$AF_LATE") &
af_writer=$!
await_file -s "$AF_LATE" 30 &&
	pass "await_file returns once the marker is written" ||
	fail "await_file timed out on a marker written a second in"
wait "$af_writer" 2>/dev/null







# ---------------------------------------------------------------------------
banner "The in-session case — the default, and not a failure"
# ---------------------------------------------------------------------------
dispatch planner --prompt 'anything'
expect_status 3 "a tier naming no agent harness exits 3 — 'spawn this yourself'"
expect_out_is 'model-for-planning' "…and hands the caller the model id, on stdout, alone"
expect_err_has "names no agent harness"

# ---------------------------------------------------------------------------
banner "Dispatching — what the worker actually receives"
# ---------------------------------------------------------------------------
dispatch implementer --prompt 'Implement ticket #7.'
expect_status 0 "a mapped agent harness dispatches"
expect_out_has 'ARGV: --flag --model model-for-implementing' "the model lands where the flag template put it"
expect_out_has 'Implement ticket #7.' "the prompt reaches the worker"

# Prose carries quotes, dollars, newlines and code fences, and every one of them
# would be interpreted on the way if the prompt were an argv element. The claim
# is byte-identical arrival, and only a diff can state it: the hazardous text is
# IN the prompt, so every token in it legitimately appears in the worker's echo,
# and a substring check cannot tell "quoted safely" from "executed".
HAZARD="$SCRATCH/hazard.md"
cat >"$HAZARD" <<'EOF'
Line one with "double" and 'single' quotes.
$HOME `date` $(echo hi) ; rm -rf / && echo pwned
```sh
echo "a fenced block"
```
EOF
dispatch implementer --prompt-file "$HAZARD"
expect_status 0 "a prompt full of shell metacharacters dispatches"
printf '%s\n' "$T_OUT" | sed -n '/^STDIN-BEGIN$/,/^STDIN-END$/p' | sed '1d;$d' >"$SCRATCH/received.md"
if diff -q "$HAZARD" "$SCRATCH/received.md" >/dev/null 2>&1; then
	pass "the prompt reaches the worker byte-identical — nothing expanded, nothing eaten"
else
	fail "the prompt was altered in transit"
	diff "$HAZARD" "$SCRATCH/received.md" | sed 's/^/        | /'
fi

dispatch implementer content --prompt 'x' --dry-run
expect_out_has 'model-for-prose' "the task domain selects its own model"

# ---------------------------------------------------------------------------
banner "An agent harness with no model omits the flag entirely"
# ---------------------------------------------------------------------------
# adapters/claude-code/README.md's rule: omitting a parameter and passing "" are
# not the same request, and a harness is within its rights to reject the second.
# `{model_flag}` is that rule made declarative.
CFG2="$SCRATCH/nomodel.config.sh"
cat >"$CFG2" <<EOF
AGENT_HARNESSES='stub'
AGENT_HARNESS_STUB_CMD='$STUB --flag {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_TIER_REVIEWER='stub:'
EOF
AGENTS_CONFIG="$CFG2"
export AGENTS_CONFIG
dispatch reviewer --prompt 'x'
expect_status 0 "a tier naming an agent harness with no model still dispatches"
expect_out_has 'ARGV: --flag' "…and the worker runs"
expect_out_lacks '--model' "…with the model flag omitted entirely, not passed empty"

AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

# ---------------------------------------------------------------------------
banner "--dry-run runs nothing and shows everything"
# ---------------------------------------------------------------------------
dispatch implementer --prompt 'Do not run me.' --dry-run
expect_status 0 "a dry run succeeds"
expect_out_has 'agent harness:  stub' "it names the agent harness"
expect_out_has 'model:          model-for-implementing' "it names the model"
expect_out_has '--model model-for-implementing' "it shows the expanded command"
expect_out_has 'Do not run me.' "it shows the prompt"
expect_out_lacks 'ARGV:' "and the worker never ran"

# ---------------------------------------------------------------------------
banner "Markers, and the header that documents them"
# ---------------------------------------------------------------------------
# A template's header documents its markers BY WRITING THEM, so a dispatcher
# that substituted before stripping would rewrite the documentation into
# nonsense and send it as the worker's opening instruction. Strip, then fill.
AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

TPL="$SCRATCH/template.md"
cat >"$TPL" <<'EOF'
<!--
EDITOR NOTE: the markers are %%TICKET%% and %%BODY%%.
Everything below is sent to the model verbatim.
-->

Implement %%TICKET%%.
%%BODY%%
Again: %%TICKET%%. And %%NEVER_SET%% stays.
EOF

dispatch implementer --prompt-file "$TPL" --set 'TICKET=#42' \
	--set 'BODY=has "quotes", $(echo NOPE), a|pipe and a\backslash'
expect_status 0 "a template with a header and markers dispatches"
expect_out_lacks 'EDITOR NOTE' "the editor's header never reaches the worker"
expect_out_has 'Implement #42.' "a marker is filled"
expect_out_has 'Again: #42.' "…every occurrence of it, not just the first"
expect_out_has '$(echo NOPE)' "a value carrying shell syntax is INSERTED, not executed"
expect_out_has 'a|pipe' "…and cannot close the substitution expression"
expect_out_has '%%NEVER_SET%%' "an unfilled marker is left alone rather than emptied"
expect_err_has "unfilled marker"

if grep -q '%%TICKET%%' "$TPL"; then
	pass "the template file itself is untouched — it is read many times"
else
	fail "the template was consumed: substitution wrote back into the caller's file"
fi

dispatch implementer --prompt 'no header here' --dry-run
expect_out_has 'no header here' "a prompt with no header passes through whole"

dispatch implementer --prompt 'x' --set 'NOT_A_PAIR'
expect_status 2 "--set without NAME=VALUE is refused"

# --set-file NAME=path — for a value too large for argv. A --set value is one
# argv element, so a big diff hits the exec ceiling (~128 KiB single arg on
# Linux); the ticket names "a diff" as a value, so the limit is reachable by
# the intended use. The file's bytes become the value, whole.
BIG="$SCRATCH/big-value"
# A megabyte, well past the argv ceiling, with the hazards --set already handles.
awk 'BEGIN { for (i = 0; i < 20000; i++) print "line " i " with $(echo x) and %%B%% and | pipe" }' >"$BIG"
printf 'Diff follows:\n%%%%DIFF%%%%\nend\n' >"$SCRATCH/df.md"
dispatch implementer --prompt-file "$SCRATCH/df.md" --set-file "DIFF=$BIG" --set 'B=bee'
expect_status 0 "a value of a megabyte is delivered from a file"
expect_out_has "line 19999 with" "…whole, to the last line"
expect_out_has 'line 0 with $(echo x) and %%B%% and | pipe' "…unexpanded, and a marker inside it is not re-scanned"

# --set and --set-file mix, and order is preserved.
printf 'A is %%%%A%%%%\nF is %%%%F%%%%\n' >"$SCRATCH/mix.md"
printf 'from-a-file\n' >"$SCRATCH/fval"
dispatch implementer --prompt-file "$SCRATCH/mix.md" --set 'A=inline' --set-file "F=$SCRATCH/fval"
expect_out_has "A is inline" "--set fills its marker when composed with --set-file"
expect_out_has "F is from-a-file" "…and --set-file fills its own from the file"

dispatch implementer --prompt 'x' --set-file 'F=/no/such/file/here'
expect_status 2 "--set-file with a missing path is refused before anything runs"

dispatch implementer --prompt 'x' --set-file 'NOPAIR'
expect_status 2 "--set-file without NAME=path is refused"

dispatch implementer --prompt 'x' --set-file "1bad=$BIG"
expect_status 2 "--set-file NAME is shape-checked like --set"

# An unreadable file that exists is refused before dispatch, not substituted as
# empty (which would send the worker a prompt with a hole in it and exit 0).
UNREAD="$SCRATCH/unreadable"
printf 'secret\n' >"$UNREAD"
chmod 000 "$UNREAD"
dispatch implementer --prompt 'x' --set-file "V=$UNREAD"
# root reads anything, so a chmod-000 file is only a real test as non-root.
if [ "$(id -u)" = 0 ]; then
	skip "running as root — an unreadable file cannot be simulated"
else
	expect_status 2 "an unreadable --set-file path is refused before dispatch"
	expect_err_has "not readable"
fi
chmod 644 "$UNREAD"

dispatch implementer --prompt 'x' --set-file "V=$SCRATCH"
expect_status 2 "a --set-file path that is a directory is refused"
expect_err_has "directory"

# A --set-file value must not leak into a later --set of a different NAME, and
# must not reach the worker's own environment for a nested dispatch to read.
# A stale PD_F in this shell is the reproduction: set one, then run a plain
# --set, and confirm the plain value wins.
printf 'FROM-FILE\n' >"$SCRATCH/leak.src"
printf 'A is %%%%A%%%%.\n' >"$SCRATCH/leak.md"
PD_F_1="$SCRATCH/leak.src" PD_K_1=A
export PD_F_1 PD_K_1
dispatch implementer --prompt-file "$SCRATCH/leak.md" --set 'A=inline-value'
expect_out_has "A is inline-value." "a stale PD_F in the environment does not turn a --set into a file read"
expect_out_lacks "FROM-FILE" "…the leaked file is not read"
unset PD_F_1 PD_K_1

# The same NAME twice is refused, whichever forms it takes.
dispatch implementer --prompt 'x' --set 'A=1' --set 'A=2'
expect_status 2 "a NAME set twice by --set is refused"
expect_err_has "set twice"
dispatch implementer --prompt 'x' --set 'A=1' --set-file "A=$SCRATCH/leak.src"
expect_status 2 "a NAME set by both --set and --set-file is refused"

# H-2: an unreadable path was accepted, substituted empty, exit 0 — the ticket
# says it is refused. (Skipped as root, where the mode is ignored.)
if [ "$(id -u)" != 0 ]; then
	printf 'secret\n' >"$SCRATCH/noperm"
	chmod 000 "$SCRATCH/noperm"
	dispatch implementer --prompt 'x' --set-file "V=$SCRATCH/noperm"
	expect_status 2 "an unreadable --set-file path is refused, not substituted empty"
	chmod 644 "$SCRATCH/noperm"
fi
dispatch implementer --prompt 'x' --set-file "V=$SCRATCH"
expect_status 2 "a --set-file path that is a directory is refused"

# H-3: a --set-file leaves no path behind for a later plain --set to inherit,
# and nothing of the sort reaches the worker's environment. A nested dispatch
# is the sharp case: the inner --set must not read the outer --set-file's file.
printf 'inner sees: %%%%A%%%%\n' >"$SCRATCH/nested.md"
printf 'OUTER-FILE-CONTENTS\n' >"$SCRATCH/outer"
NEST="$SCRATCH/nest.sh"
cat >"$NEST" <<EOF
#!/bin/sh
cat >/dev/null
# Runs INSIDE a --set-file dispatch. Its own --set for the same slot must not
# pick up the outer file. It dispatches the
# REVIEWER tier, which the nest policy maps to the echoing harness: had it
# dispatched implementer it would resolve to this very stub again — the
# inherited AGENTS_CONFIG makes that a fork bomb, not a test (it filled a
# host's task ceiling in under three minutes).
sh "$DISPATCH" reviewer --prompt-file "$SCRATCH/nested.md" --set 'A=inline-only'
EOF
chmod +x "$NEST"
CFG_NEST="$SCRATCH/nest.config.sh"
cat >"$CFG_NEST" <<EOF
AGENT_HARNESSES='nest'
AGENT_HARNESS_NEST_CMD='$NEST {model_flag} < {prompt_file}'
AGENT_HARNESS_NEST_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='nest:'
AGENT_TIER_REVIEWER='w:'
AGENT_HARNESSES='nest w'
AGENT_HARNESS_W_CMD='$SCRATCH/echo-stdin {model_flag} < {prompt_file}'
AGENT_HARNESS_W_MODEL_FLAG=''
EOF
printf '#!/bin/sh\ncat\n' >"$SCRATCH/echo-stdin"; chmod +x "$SCRATCH/echo-stdin"
printf 'x\n' >"$SCRATCH/anyprompt.md"
AGENTS_CONFIG="$CFG_NEST" dispatch implementer --prompt-file "$SCRATCH/anyprompt.md" --set-file "OUTER=$SCRATCH/outer"
expect_out_has "inner sees: inline-only" "a nested --set does not inherit the outer --set-file's path"
expect_out_lacks "OUTER-FILE-CONTENTS" "…and the outer file's contents never reach the inner worker"
AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

# M-1: the same NAME twice is refused, not silently resolved by argument order.
dispatch implementer --prompt 'x' --set 'A=one' --set 'A=two'
expect_status 2 "the same marker NAME in two --set is refused"
dispatch implementer --prompt 'x' --set 'A=one' --set-file "A=$SCRATCH/outer"
expect_status 2 "…and across --set and --set-file"

# A ticket body is untrusted content, and %%BODY%% is exactly where one goes.
# The pairs used to be joined into one string and read back line by line, so a
# multi-line value was truncated at its first newline AND any line inside it
# shaped NAME=VALUE was promoted to a substitution of its own.
printf 'BODY:\n%%%%BODY%%%%\nC was: %%%%C%%%%\n' >"$SCRATCH/multi.md"
dispatch implementer --prompt-file "$SCRATCH/multi.md" --set 'C=legit' --set 'BODY=line one
C=INJECTED
line three'
expect_out_has 'line three' "a multi-line value arrives whole, not truncated at the first newline"
expect_out_has 'C=INJECTED' "…including a line inside it that looks like a pair"
expect_out_has 'C was: legit' "…which does not hijack the marker of that name"

# A value is data, not a template. Re-scanning it made the result depend on the
# order the pairs happened to arrive in.
printf 'X: %%%%A%%%%\n' >"$SCRATCH/rescan.md"
dispatch implementer --prompt-file "$SCRATCH/rescan.md" --set 'A=[%%B%%]' --set 'B=bee'
expect_out_has 'X: [%%B%%]' "a marker inside a VALUE is not substituted"
dispatch implementer --prompt-file "$SCRATCH/rescan.md" --set 'B=bee' --set 'A=[%%B%%]'
expect_out_has 'X: [%%B%%]' "…in either order — substitution is one pass, not one per pair"

dispatch implementer --prompt 'x' --set 'a b=1'
expect_status 2 "a NAME that could never be a marker is refused"

# The header strip's two edges.
printf '<!--\nan example: a-->b\nMarkers: %%%%T%%%%\n-->\n\nReal line %%%%T%%%%.\n' >"$SCRATCH/edge.md"
dispatch implementer --prompt-file "$SCRATCH/edge.md" --set T=filled
expect_out_has 'Real line filled.' "a --> inside the header does not close it early"
expect_out_lacks 'an example' "…and the whole header is still removed"
expect_out_lacks 'Markers: filled' "…so the header's own marker documentation is never filled"

printf '<!--\nnever closed\n' >"$SCRATCH/unterm.md"
dispatch implementer --prompt-file "$SCRATCH/unterm.md" --dry-run
expect_status 0 "an unterminated header does not abort"
expect_out_has 'never closed' "…and the prompt is kept rather than stripped to nothing"
expect_err_has "never closes it"

printf '<!--\nx\n-->\n\n\n' >"$SCRATCH/blanks.md"
dispatch implementer --prompt-file "$SCRATCH/blanks.md"
expect_status 2 "a prompt that is only a header is refused, not sent empty"

# ---------------------------------------------------------------------------
banner "A marker's value reaches the worker in its prompt and nowhere else (T-249)"
# ---------------------------------------------------------------------------
# A value is often untrusted text, and a variable reaches every command the
# worker starts. So the stub records all it was handed: its prompt, its
# arguments, the environment a command it starts sees, and every file under
# the temp location while it runs. Each way a worker is started is its own
# leg, and the caller's shell exports PD_* names as an older dispatcher did.
SEEN="$SCRATCH/seen"
SEEN_TMP="$SCRATCH/seen-tmp"
mkdir -p "$SEEN" "$SEEN_TMP"
cat >"$SCRATCH/see" <<EOF
#!/bin/sh
cat >"$SEEN/prompt"
printf '%s\n' "\$@" >"$SEEN/args"
env >"$SEEN/env"
find "$SEEN_TMP" -type f -exec grep -lE 'inline-value|file-value|set-file-path' {} + >"$SEEN/files"
EOF
chmod +x "$SCRATCH/see"
CFG_SEE="$SCRATCH/see.config.sh"
cat >"$CFG_SEE" <<EOF
AGENT_HARNESSES='see'
AGENT_HARNESS_SEE_CMD='$SCRATCH/see --flag < {prompt_file}'
AGENT_TIER_IMPLEMENTER='see:'
EOF
printf 'Spec: %%%%SPEC%%%%\nDiff: %%%%DIFF%%%%\n' >"$SCRATCH/see.md"
printf 'file-value\n' >"$SCRATCH/set-file-path"
printf 'Spec: inline-value, line one\nPD_V_9=inline-value, line two\nDiff: file-value\n\n' >"$SCRATCH/see.want"

# worker_sees <label> <flag>... — one dispatch, and what its worker was handed.
worker_sees() {
	_ws=$1
	shift
	rm -f "$SEEN"/*
	t_exec env AGENTS_CONFIG="$CFG_SEE" TMPDIR="$SEEN_TMP" PD_N=1 PD_K_1=SPEC PD_V_1=stale PD_F_1=/stale PD_V_7=stale \
		sh "$DISPATCH" implementer "$@" --prompt-file "$SCRATCH/see.md" \
		--set 'SPEC=inline-value, line one
PD_V_9=inline-value, line two' --set-file "DIFF=$SCRATCH/set-file-path"
	expect_status 0 "$_ws: the worker runs"
	if cmp -s "$SCRATCH/see.want" "$SEEN/prompt"; then
		pass "$_ws: its prompt holds both values, byte for byte"
	else
		fail "$_ws: its prompt changed"
		diff "$SCRATCH/see.want" "$SEEN/prompt" 2>&1 | sed 's/^/        | /'
	fi
	# The environment was recorded, or its emptiness would prove nothing.
	if ! grep -q '^AGENT_DISPATCH_DEPTH=2$' "$SEEN/env" 2>/dev/null; then
		fail "$_ws: the worker's environment was not recorded"
	elif _ws_got=$(grep -E '^PD_|inline-value|file-value|set-file-path' "$SEEN/env"); then
		fail "$_ws: its environment holds a PD_* variable, a value or a --set-file path"
		printf '%s\n' "$_ws_got" | sed 's/^/        | /'
	else
		pass "$_ws: its environment holds no PD_* variable, no value and no --set-file path"
	fi
	[ "$(cat "$SEEN/args" 2>/dev/null)" = --flag ] &&
		pass "$_ws: its arguments are the template's alone" ||
		fail "$_ws: its arguments read: $(cat "$SEEN/args" 2>&1)"
	case $(cat "$SEEN/files" 2>/dev/null) in
	*"
"*) fail "$_ws: a value is in more than one file: $(cat "$SEEN/files")" ;;
	"$SEEN_TMP"/agent-dispatch.*/prompt.md) pass "$_ws: the one file holding a value is the prompt it was given" ;;
	*) fail "$_ws: the files holding a value read: $(cat "$SEEN/files" 2>&1)" ;;
	esac
	[ -z "$(find "$SEEN_TMP" -type f)" ] &&
		pass "$_ws: no file is left once it ends" ||
		fail "$_ws: files are left once it ends: $(find "$SEEN_TMP" -type f)"
}
worker_sees "unbudgeted" --no-budget
worker_sees "under the default budget"
worker_sees "timed" --no-budget --timeout 60

# ---------------------------------------------------------------------------
banner "The shipped worker prompts"
# ---------------------------------------------------------------------------
# One file per task kind, never one per provider: asking two vendors different
# questions measures the prompts rather than the models, and two files that
# must stay byte-identical eventually are not.
for wp in implement-worker review-worker; do
	f="$KIT/.agents/prompts/$wp.md"
	[ -f "$f" ] && pass "$wp.md ships" || { fail "$wp.md is missing"; continue; }
	head -n 1 "$f" | grep -q '^<!--' &&
		pass "$wp.md opens with an editor header the dispatcher strips" ||
		fail "$wp.md has no editor header"
	grep -q '%%' "$f" &&
		pass "$wp.md carries markers" ||
		fail "$wp.md carries no markers"
	# Shared invariant §7 is not the dispatcher's to enforce, so it has to be
	# in the words the worker actually reads.
	# The PROHIBITION, not the word. `grep -qi merge` was satisfied by the
	# review prompt's "never merge them" — the sentence about the two axes —
	# so deleting "or merge" from the actual prohibition left this green.
	grep -qiE 'do not (commit, )?push' "$f" &&
		grep -qiE 'do not[^.]*merge|never[^.]*merge a pull request' "$f" &&
		pass "$wp.md forbids pushing and merging in so many words" ||
		fail "$wp.md does not forbid push/merge — §7 lives in the prompt or nowhere"
done

# Every marker a shipped prompt declares must be fillable, and the dispatcher
# reports any that are not — so a prompt naming a marker nobody documents is
# caught here rather than by a confused worker.
for wp in implement-worker review-worker; do
	f="$KIT/.agents/prompts/$wp.md"
	[ -f "$f" ] || continue
	sets=""
	for m in $(grep -o '%%[A-Z_][A-Z0-9_]*%%' "$f" | sort -u | tr -d '%'); do
		sets="$sets --set $m=filled-$m"
	done
	# shellcheck disable=SC2086
	dispatch implementer --prompt-file "$f" $sets --dry-run
	expect_status 0 "$wp.md dispatches with every marker filled"
	case "$T_ERR" in
	*"unfilled marker"*) fail "$wp.md left a marker unfilled after filling all of them" ;;
	*) pass "$wp.md has no marker the caller cannot fill" ;;
	esac
done

# ---------------------------------------------------------------------------
banner "Misconfiguration reports itself, and points at the fix"
# ---------------------------------------------------------------------------
dispatch reviewer --prompt 'x'
expect_status 2 "an agent harness named without a command template is refused"
expect_err_has "AGENT_HARNESS_OTHER_CMD"

dispatch mechanical --prompt 'x'
expect_status 2 "a model id carrying a shell metacharacter is REFUSED, not escaped"
expect_err_has "will not interpolate"

dispatch not-a-tier --prompt 'x'
expect_status 2 "the closed tier vocabulary still closes"

dispatch implementer --nonsense --prompt 'x'
expect_status 2 "an unknown option is refused rather than read as a tier"
expect_err_has "unknown option"

dispatch implementer
expect_status 2 "no prompt at all is a usage error"

dispatch implementer --prompt-file "$SCRATCH/does-not-exist.md"
expect_status 2 "a missing prompt file is refused before anything runs"

CFG3="$SCRATCH/ghost.config.sh"
cat >"$CFG3" <<'EOF'
AGENT_HARNESSES='ghost'
AGENT_HARNESS_GHOST_CMD='definitely-not-a-real-binary-9f3a {model_flag} < {prompt_file}'
AGENT_HARNESS_GHOST_MODEL_FLAG='--model {model}'
AGENT_TIER_IMPLEMENTER='ghost:some-id'
EOF
AGENTS_CONFIG="$CFG3"
export AGENTS_CONFIG
dispatch implementer --prompt 'x'
# 69, not 2, since #245: an agent harness that is not installed here is the
# other side being unreachable, not the caller asking for something wrong.
expect_status 69 "an uninstalled agent harness is caught before it is invoked"
expect_err_has "not on PATH"

# ---------------------------------------------------------------------------
banner "The prompt path is data, and is treated as such"
# ---------------------------------------------------------------------------
# The caller's path is not this script's to trust: a branch name becomes a
# worktree slug becomes a directory, and `;` `$` `(` `&` `|` and spaces are all
# legal in a branch name. This path is interpolated into the eval'd template,
# and passing it through unstaged EXECUTED it.
AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

HOSTILE="$SCRATCH/a;\$(touch $SCRATCH/PWNED)b"
mkdir -p "$HOSTILE"
printf 'the prompt survives\n' >"$HOSTILE/p.md"
dispatch implementer --prompt-file "$HOSTILE/p.md"
expect_status 0 "a prompt under a hostile directory name dispatches"
if [ -f "$SCRATCH/PWNED" ]; then
	fail "the prompt path was EXECUTED — command substitution in a path reached the eval"
	rm -f "$SCRATCH/PWNED"
else
	pass "the prompt path was not executed"
fi
expect_out_has 'the prompt survives' "…and the prompt still reached the worker"

SPACED="$SCRATCH/with space"
mkdir -p "$SPACED"
printf 'spaces are fine\n' >"$SPACED/p.md"
dispatch implementer --prompt-file "$SPACED/p.md"
expect_status 0 "a path containing a space dispatches"
expect_out_has 'spaces are fine' "…and arrives whole, not split at the space"

# $TMPDIR is somebody else's data too, so staging alone is not the fix.
mkdir -p "$SCRATCH/tmp;x"
t_exec env TMPDIR="$SCRATCH/tmp;x" sh "$DISPATCH" implementer --prompt 'hi'
expect_status 2 "a TMPDIR this script cannot safely interpolate is refused, not escaped"

dispatch implementer --prompt-file /dev/null
expect_status 2 "an empty prompt file is refused — a worker given nothing invents something"

# ---------------------------------------------------------------------------
banner "A worker never inherits the dispatcher's stdin"
# ---------------------------------------------------------------------------
# Found live: a CLI that reads stdin when it is not a tty (Gemini's -p appends
# stdin "if any") blocked forever on the dispatcher's inherited open pipe. The
# prompt already reaches the worker by {prompt_file}, so the worker has no
# legitimate use for the parent's stdin — it gets the prompt file when the
# template redirects it, and nothing otherwise, never an open pipe.
READER="$SCRATCH/stdin-reader"
cat >"$READER" <<'EOF'
#!/bin/sh
n=$(cat | wc -c | tr -d ' ')
echo "STDIN-BYTES=$n"
EOF
chmod +x "$READER"
CFG_STDIN="$SCRATCH/stdin.config.sh"
cat >"$CFG_STDIN" <<EOF
AGENT_HARNESSES='rd'
AGENT_HARNESS_RD_CMD='$READER {model_flag}'
AGENT_HARNESS_RD_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='rd:'
EOF
AGENTS_CONFIG="$CFG_STDIN"
export AGENTS_CONFIG
# The dispatcher's OWN stdin is a FIFO whose write end a background process
# holds open without writing — the shape that hung. A worker that inherits it
# blocks until that process exits; one that does not returns at once with
# nothing. The holder is a background job so the timing measures the
# dispatcher, not the fixture: a `(sleep; echo) | dispatcher` pipeline would
# have waited on its own sleep whatever the dispatcher did.
FIFO="$SCRATCH/held-open"
# Checked, because a mkfifo that quietly does nothing — a scratch dir on a
# filesystem without FIFO support — leaves $FIFO absent, the redirect below
# fails, and every assertion in this leg then passes with the fix reverted.
# The suite's scratch is mktemp's, which is tmpfs or ext4 everywhere the kit
# runs; where that is not so, this says so rather than going green.
mkfifo "$FIFO" || {
	fail "mkfifo failed under $SCRATCH — this leg cannot hold the stdin rule on this filesystem"
	FIFO=""
}
sleep 20 >"${FIFO:-/dev/null}" &
holder=$!
start=$(date +%s)
t_exec sh -c 'sh "$1" implementer --prompt hi <"$2"' _ "$DISPATCH" "$FIFO"
took=$(( $(date +%s) - start ))
kill "$holder" 2>/dev/null
wait "$holder" 2>/dev/null
expect_status 0 "a worker whose template does not redirect stdin still dispatches"
expect_out_has "STDIN-BYTES=0" "…and reads NOTHING from the dispatcher's open pipe"
[ "$took" -lt 10 ] &&
	pass "…and returns at once rather than waiting on the pipe (${took}s)" ||
	fail "the worker waited on the dispatcher's stdin (${took}s) — it inherited the pipe"

CFG_STDIN_NORED="$SCRATCH/stdin-nored.config.sh"
cp "$CFG_STDIN" "$CFG_STDIN_NORED"

# A template that DOES redirect from the prompt file still gets it: a redirect
# inside the eval'd command wins over the default.
cat >"$CFG_STDIN" <<EOF
AGENT_HARNESSES='rd'
AGENT_HARNESS_RD_CMD='$READER {model_flag} < {prompt_file}'
AGENT_HARNESS_RD_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='rd:'
EOF
t_exec sh "$DISPATCH" implementer --prompt "twelve bytes"
expect_out_has "STDIN-BYTES=13" "a template that redirects from {prompt_file} still receives the prompt"

AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

# ---------------------------------------------------------------------------
banner "A worker that never returns is killed, and says so distinctly"
# ---------------------------------------------------------------------------
# Headless agent CLIs gate tool calls on approvals, and headless there is no
# human — a reviewer told to run git diff in an approval-gated mode waits
# forever. Found live; only an external timeout ended it.
#
# These legs write the worker's stdout to a FILE and read it back, never
# through $(...): a command substitution returns only when every holder of
# its stdout has exited, so a survivor would make the capture wait for it and
# a "nothing left behind" assertion could never fail on its own. And each
# sleeper writes its pid to a file, so survival is asserted with kill -0
# rather than inferred from the capture returning.
SLEEPER="$SCRATCH/sleeper"
PIDFILE="$SCRATCH/sleeper.pid"
OUTFILE="$SCRATCH/sleeper.out"
cat >"$SLEEPER" <<EOF
#!/bin/sh
cat >/dev/null
echo "\$\$" >"$PIDFILE"
echo "started"
sleep 30
echo "finished"
EOF
chmod +x "$SLEEPER"
CFG_SLOW="$SCRATCH/slow.config.sh"
cat >"$CFG_SLOW" <<EOF
AGENT_HARNESSES='slow'
AGENT_HARNESS_SLOW_CMD='$SLEEPER {model_flag} < {prompt_file}'
AGENT_HARNESS_SLOW_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='slow:'
EOF
AGENTS_CONFIG="$CFG_SLOW"
export AGENTS_CONFIG

start=$(date +%s)
sh "$DISPATCH" implementer --prompt 'x' --timeout 2 >"$OUTFILE" 2>"$SCRATCH/sleeper.err"
T_STATUS=$?
took=$(( $(date +%s) - start ))
T_OUT=$(cat "$OUTFILE"); T_ERR=$(cat "$SCRATCH/sleeper.err")
expect_status 124 "a worker past --timeout is killed, with a status the caller can tell from the worker's own"
expect_out_has "started" "…after whatever it had already written"
expect_out_lacks "finished" "…and before it could finish"
expect_err_has "timed out"
[ "$took" -lt 10 ] &&
	pass "…within the timeout, not the worker's own duration (${took}s)" ||
	fail "the dispatch took ${took}s — the timeout did not fire"
sleep 1
if kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
	fail "the timed-out worker (pid $(cat "$PIDFILE")) is still running — the tree was not killed"
	kill -KILL "$(cat "$PIDFILE")" 2>/dev/null
else
	pass "the timed-out worker is gone"
fi

# A worker that IGNORES TERM. This is the case the first version got wrong:
# it signalled the tree after TERM had already reparented the survivors, so
# the KILL pass found nothing and a TERM-ignoring worker ran to completion.
cat >"$SLEEPER" <<EOF
#!/bin/sh
trap '' TERM
cat >/dev/null
echo "\$\$" >"$PIDFILE"
echo "stubborn"
sleep 30
echo "finished"
EOF
start=$(date +%s)
sh "$DISPATCH" implementer --prompt 'x' --timeout 2 >"$OUTFILE" 2>/dev/null
T_STATUS=$?
took=$(( $(date +%s) - start ))
T_OUT=$(cat "$OUTFILE")
expect_status 124 "a worker that ignores TERM is still reported as timed out"
expect_out_lacks "finished" "…and did not run to completion"
[ "$took" -lt 10 ] &&
	pass "…and the dispatch returned inside the timeout plus grace (${took}s)" ||
	fail "the dispatch took ${took}s — KILL never followed TERM"
sleep 1
if kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
	fail "the TERM-ignoring worker survived — KILL was never sent to the snapshotted tree"
	kill -KILL "$(cat "$PIDFILE")" 2>/dev/null
else
	pass "the TERM-ignoring worker is gone — KILL followed TERM"
fi

# A worker whose CHILD ignores TERM and would be reparented when the worker
# dies. The snapshot must be taken before the first signal, or the child is
# no longer under the worker's pid when the KILL pass looks.
cat >"$SLEEPER" <<EOF
#!/bin/sh
cat >/dev/null
sh -c 'trap "" TERM; echo \$\$ >"$PIDFILE"; sleep 30' &
echo "parent"
wait
echo "finished"
EOF
sh "$DISPATCH" implementer --prompt 'x' --timeout 2 >"$OUTFILE" 2>/dev/null
T_STATUS=$?
expect_status 124 "a worker whose child ignores TERM is reported as timed out"
sleep 1
if kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
	fail "the reparented grandchild survived — the tree was walked after TERM, not before"
	kill -KILL "$(cat "$PIDFILE")" 2>/dev/null
else
	pass "the grandchild is gone — the tree was snapshotted before the first signal"
fi

# A worker that traps TERM and exits 0 must NOT read as success, and one that
# kills itself must NOT read as a timeout: the verdict is the watchdog's flag,
# not the worker's exit status.
cat >"$SLEEPER" <<EOF
#!/bin/sh
trap 'exit 0' TERM
cat >/dev/null
sleep 30
EOF
sh "$DISPATCH" implementer --prompt 'x' --timeout 2 >/dev/null 2>&1
T_STATUS=$?
expect_status 124 "a worker that traps TERM and exits 0 is still a timeout — the verdict is the watchdog's"
cat >"$SLEEPER" <<EOF
#!/bin/sh
cat >/dev/null
kill -TERM \$\$
EOF
sh "$DISPATCH" implementer --prompt 'x' --timeout 30 >/dev/null 2>"$SCRATCH/self.err"
T_STATUS=$?
T_ERR=$(cat "$SCRATCH/self.err")
[ "$T_STATUS" = 143 ] && pass "a worker that kills itself with TERM is reported as 143, not 124" ||
	fail "a self-killed worker was reported as $T_STATUS"
expect_err_lacks "timed out"

# A FAST worker under a long --timeout must not cost the timeout: killing the
# watchdog without its sleep left `sleep N` holding the caller's stdout, and
# every capturing caller waited the full N.
cat >"$SLEEPER" <<EOF
#!/bin/sh
cat >/dev/null
echo "quick"
exit 5
EOF
sleeps_before=$(own_sleep_pids 20)
start=$(date +%s)
dispatch implementer --prompt 'x' --timeout 20
took=$(( $(date +%s) - start ))
expect_status 5 "a worker that finishes inside --timeout passes its own status through"
expect_out_has "quick" "…and its output"
[ "$took" -lt 8 ] &&
	pass "…and a capturing caller returns when the worker does, not when the timeout would (${took}s)" ||
	fail "a fast worker cost ${took}s — the watchdog's sleep was left holding stdout"
# And nothing of the dispatcher's is left running.
sleep 1
leftover=$(new_sleeps 20 "$sleeps_before")
[ "$leftover" = 0 ] &&
	pass "the watchdog's sleep is gone with the watchdog" ||
	fail "$leftover 'sleep 20' still running — the watchdog was killed without its sleep"

dispatch implementer --prompt 'x' --timeout 2 --dry-run
expect_out_has "timeout:        2s" "--dry-run shows the timeout"
expect_out_lacks "quick" "…and never started the worker"
dispatch implementer --prompt 'x' --timeout abc
expect_status 2 "a timeout that is not a whole number of seconds is refused"
dispatch implementer --prompt 'x' --timeout 0
expect_status 2 "--timeout 0 is refused — it is not a timeout"

# Signalling the DISPATCHER takes the worker with it. Backgrounded children of
# a non-interactive shell start with SIGINT ignored, so without a trap a
# Ctrl-C on the dispatcher left the worker running with no timeout left.
cat >"$SLEEPER" <<EOF
#!/bin/sh
cat >/dev/null
echo "\$\$" >"$PIDFILE"
sleep 30
EOF

# term_leg <dispatcher> <label> — TERM a dispatcher mid-run, then hold it to
# 143, a dead worker and no watchdog sleep left behind.
term_leg() {
	rm -f "$PIDFILE"
	sleeps_before=$(own_sleep_pids 50)
	# Wait for the WORKER's pid file, never for a fixed two seconds: the timed
	# path installs its traps and then spawns, so the worker's own marker is
	# the one anchor that cannot precede them. A TERM that arrives earlier
	# lands in the global trap and ends the dispatch before any worker exists
	# — the gap leg below holds that case (#465), and this one would be
	# passing for a worker nobody saw start (#402). No marker is a fail, never
	# a TERM anyway.
	if ! bait_term -s "$PIDFILE" sh "$1" implementer --prompt 'x' --timeout 50; then
		fail "the worker never wrote its pid file in 30s — nothing to TERM$2"
		return
	fi
	sleep 1
	assert_term_aftermath 143 "$sleeps_before" "$2"
}
term_leg "$DISPATCH" ""

# The bait: a dispatcher that is slow to reach its timed path,
# as a loaded host makes the real one. A leg that signals on the clock lands
# its TERM before the trap and reads the global cleanup's status instead; a
# leg that waits on the worker's own marker cannot, because the worker is
# spawned after the trap.
BAIT_DIR="$SCRATCH/slow-trap"
bait_trace "$BAIT_DIR" "$BAIT_DIR.entered" current
term_leg "$BAIT_DIR/agent-dispatch.sh" " (a dispatcher slow to reach its trap)"
bait_reached "$BAIT_DIR.entered" " short of its timed path"

# The same bait, signalled IN its gap rather than past it (#465, M-5 of PR
# #425's review). The global trap that holds the dispatcher before the timed
# path installs its own used to clean up and never exit: a TERM in the gap
# was swallowed, the dispatcher ran on without its scratch, and a later step
# failed with an unrelated status. Here the bait writes its marker as it enters
# the gap, so the signal lands inside it by the marker, never by the clock,
# and the leg holds the dispatcher to 128+signal, no worker, no watchdog sleep
# and no scratch left under its own temp location. TERM and HUP both: each has
# a status of its own. INT is not sent — a background job starts with INT
# ignored, so the suite cannot deliver one (L-1 of the local review of PR
# #488).
GAP_DIR="$SCRATCH/gap-trap"
GAP_MARK="$SCRATCH/gap-trap.entered"
GAP_TMP="$SCRATCH/gap-tmp"
mkdir -p "$GAP_TMP"
bait_trace "$GAP_DIR" "$GAP_MARK" current
for bt_sig in TERM:143 HUP:129; do
	_gap_status=${bt_sig#*:}
	bt_sig=${bt_sig%:*}
	rm -f "$PIDFILE" "$GAP_MARK"
	sleeps_before=$(own_sleep_pids 50)
	if bait_term -e "$GAP_MARK" env TMPDIR="$GAP_TMP" sh "$GAP_DIR/agent-dispatch.sh" implementer --prompt 'x' --timeout 50; then
		sleep 1
		assert_term_aftermath "$_gap_status" "$sleeps_before" " (a $bt_sig before the timed path's trap)"
		gap_left=$(ls -d "$GAP_TMP"/agent-dispatch.* 2>/dev/null)
		[ -z "$gap_left" ] && pass "…nor its scratch (a $bt_sig in the gap)" || fail "a $bt_sig in the gap left scratch behind: $gap_left"
	else
		fail "the gap bait never wrote its marker in 30s — nothing to $bt_sig"
	fi
done
bt_sig=TERM

AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

# ---------------------------------------------------------------------------
banner "A dispatch refuses to nest past the policy maximum depth"
# ---------------------------------------------------------------------------
# A worker may run the dispatcher itself, and a worker whose tier maps back to
# its own stub is a fork bomb with nothing to stop it: the H-3 stub above was
# exactly that in its first version and filled a host's task ceiling in under
# three minutes. The depth reaches each dispatch through the worker's
# environment, a top-level dispatch is depth 1, and a dispatch past the
# maximum dies before it resolves the tier — with a status of its own, 4,
# distinct from every status the dispatcher itself produces (0 dispatched, 2
# usage, 3 in-session, 124 timed out). A worker's own status still passes
# through untouched, so a worker that exits 4 is the ambiguity 124 already
# has; the header's EXIT STATUS table is the one home for that contract.
#
# The stub RECORDS each worker in a file rather than the suite counting
# processes: the claim is that the chain is bounded by the maximum, not by
# the host, and a line per worker is that count exactly.
SELF="$SCRATCH/self-dispatching"
RAN="$SCRATCH/self.ran"
cat >"$SELF" <<EOF
#!/bin/sh
cat >/dev/null
echo "worker at depth \${AGENT_DISPATCH_DEPTH:-unset}" >>"$RAN"
exec sh "$DISPATCH" implementer --prompt 'again'
EOF
chmod +x "$SELF"
CFG_SELF="$SCRATCH/self.config.sh"
cat >"$CFG_SELF" <<EOF
AGENT_HARNESSES='self'
AGENT_HARNESS_SELF_CMD='$SELF {model_flag} < {prompt_file}'
AGENT_HARNESS_SELF_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='self:'
EOF
AGENTS_CONFIG="$CFG_SELF"
export AGENTS_CONFIG
: >"$RAN"
dispatch implementer --prompt 'x'
expect_status 4 "a chain of self-dispatching workers ends in the depth refusal's own status"
expect_err_has "AGENT_DISPATCH_MAX_DEPTH"
expect_err_has "depth 4"
expect_err_has "maximum is 3"
ran=$(wc -l <"$RAN" | tr -d ' ')
[ "$ran" = 3 ] &&
	pass "exactly 3 workers ran — the kit default, planner → implementer → reviewer deep" ||
	fail "$ran workers ran under the default maximum of 3"
[ "$(sed -n 1p "$RAN")" = "worker at depth 2" ] &&
	pass "the first worker sees depth 2 — its dispatch was the top-level one" ||
	fail "the first worker saw '$(sed -n 1p "$RAN")'"
[ "$(sed -n 3p "$RAN")" = "worker at depth 4" ] &&
	pass "the last worker sees depth 4, and its own dispatch is the one refused" ||
	fail "the last worker saw '$(sed -n 3p "$RAN")'"

# The consumer's policy file overrides the default, and the chain is bounded
# by THAT number: two here, so a maximum the host never sees.
printf "AGENT_DISPATCH_MAX_DEPTH='2'\n" >>"$CFG_SELF"
: >"$RAN"
dispatch implementer --prompt 'x'
expect_status 4 "a policy maximum of 2 refuses the third dispatch"
expect_err_has "maximum is 2"
ran=$(wc -l <"$RAN" | tr -d ' ')
[ "$ran" = 2 ] &&
	pass "exactly 2 workers ran — the policy file's number, not the kit's" ||
	fail "$ran workers ran under a policy maximum of 2"

# At the maximum a dispatch still RUNS; one past it never spawns the worker.
# The depth is a fact in the environment, so a suite can stand at any depth
# without building the chain. The echoing stub says whether it ran.
AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG
t_exec env AGENT_DISPATCH_DEPTH=3 sh "$DISPATCH" implementer --prompt 'at the maximum'
expect_status 0 "a dispatch AT the maximum depth runs"
expect_out_has 'at the maximum' "…and the worker gets its prompt"
t_exec env AGENT_DISPATCH_DEPTH=4 sh "$DISPATCH" implementer --prompt 'past it'
expect_status 4 "a dispatch one past the maximum is refused"
expect_out_lacks 'ARGV:' "…and the worker never ran"
expect_err_has "refusing to nest"
# The reader of that stderr is usually the refused worker — a model with
# tools — so the message tells it to stop and report, never how to lift the
# ceiling; and the policy file is named by its variable, not by a path the
# dispatcher may not have read (AGENTS_CONFIG resolves first).
expect_err_has "stop and report"
expect_err_lacks "scripts/agents.config.sh"
expect_err_lacks "Raise"

# The worker is spawned one deeper than its dispatch, through BOTH spawn
# paths: the plain eval and the timed `sh -c`. The dispatcher's comment says
# the two cannot disagree; this stub, which prints the depth it was given,
# holds them to it — the timed path is the wiring an approval-gated CLI runs
# under, and it was the one nothing asserted on.
DEPTH_STUB="$SCRATCH/depth-echoing"
cat >"$DEPTH_STUB" <<'EOF'
#!/bin/sh
cat >/dev/null
echo "worker at depth ${AGENT_DISPATCH_DEPTH:-unset}"
EOF
chmod +x "$DEPTH_STUB"
CFG_DEPTH="$SCRATCH/depth.config.sh"
cat >"$CFG_DEPTH" <<EOF
AGENT_HARNESSES='seen'
AGENT_HARNESS_SEEN_CMD='$DEPTH_STUB < {prompt_file}'
AGENT_HARNESS_SEEN_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='seen:'
EOF
t_exec env AGENTS_CONFIG="$CFG_DEPTH" AGENT_DISPATCH_DEPTH=2 sh "$DISPATCH" implementer --prompt 'x'
expect_out_is 'worker at depth 3' "a dispatch at depth 2 spawns its worker at depth 3 — the plain path"
t_exec env AGENTS_CONFIG="$CFG_DEPTH" AGENT_DISPATCH_DEPTH=2 sh "$DISPATCH" implementer --prompt 'x' --timeout 5
expect_status 0 "…and the timed path runs the same worker"
expect_out_is 'worker at depth 3' "…which sees the same depth 3"

# Refused BEFORE the tier is resolved or the prompt is read: an in-session
# tier (normally exit 3) and a missing prompt file (normally exit 2) both
# report the depth first, because the invocation has nothing else to say.
t_exec env AGENT_DISPATCH_DEPTH=4 sh "$DISPATCH" planner --prompt 'x'
expect_status 4 "an in-session tier past the maximum is refused, not handed back as exit 3"
expect_out_lacks 'model-for-planning' "…and no model id is printed"
t_exec env AGENT_DISPATCH_DEPTH=4 sh "$DISPATCH" implementer --prompt-file "$SCRATCH/does-not-exist.md"
expect_status 4 "the depth is refused before the prompt file is looked at"

# --dry-run shows the depth the dispatch would run at, against the maximum.
dispatch implementer --prompt 'x' --dry-run
expect_out_has 'depth:          1 of 3' "--dry-run shows a top-level dispatch at depth 1 of the default 3"
t_exec env AGENT_DISPATCH_DEPTH=2 sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_out_has 'depth:          2 of 3' "…and the inherited depth when there is one"
dispatch
expect_err_has "the depth, the budget and the prompt" # usage() lists what --dry-run prints, and the depth is one of them
expect_out_lacks 'ARGV:' "…running nothing"
# Under a policy maximum the second number is the policy's, not the default:
# the two assertions above cannot tell them apart.
t_exec env AGENTS_CONFIG="$CFG_SELF" sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_out_has 'depth:          1 of 2' "…and the maximum shown is the policy file's when it sets one"

# A depth or a maximum that is not a whole number from 1 is a usage error,
# not a guess: 0 would refuse every dispatch, and a top-level one is depth 1.
# Empty is not malformed — it reads as unset, depth 1 — and a value past the
# shell's integer range is refused rather than compared: `[ -gt ]` errors on
# it, and an error there would skip the refusal and run the worker.
t_exec env AGENT_DISPATCH_DEPTH=abc sh "$DISPATCH" implementer --prompt 'x'
expect_status 2 "a malformed AGENT_DISPATCH_DEPTH is refused as a usage error"
expect_err_has "AGENT_DISPATCH_DEPTH"
t_exec env AGENT_DISPATCH_DEPTH=0 sh "$DISPATCH" implementer --prompt 'x'
expect_status 2 "AGENT_DISPATCH_DEPTH=0 is refused — a top-level dispatch is depth 1"
t_exec env AGENT_DISPATCH_DEPTH='' sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_status 0 "an EMPTY AGENT_DISPATCH_DEPTH is not malformed"
expect_out_has 'depth:          1 of 3' "…it reads as unset: a top-level dispatch at depth 1"
t_exec env AGENT_DISPATCH_DEPTH=9999999999 sh "$DISPATCH" implementer --prompt 'x'
expect_status 2 "a depth past the shell's integer range is refused, not compared"
expect_out_lacks 'ARGV:' "…and the worker never ran — an overflow does not fail open"
CFG_DEPTH0="$SCRATCH/depth0.config.sh"
{ cat "$CFG"; printf "AGENT_DISPATCH_MAX_DEPTH='0'\n"; } >"$CFG_DEPTH0"
t_exec env AGENTS_CONFIG="$CFG_DEPTH0" sh "$DISPATCH" implementer --prompt 'x'
expect_status 2 "AGENT_DISPATCH_MAX_DEPTH=0 is refused — it would refuse every dispatch"
expect_err_has "AGENT_DISPATCH_MAX_DEPTH"
# A typo in the policy file must not silently lift the ceiling: without the
# non-digit arm, `[ -gt ]` errors on 'abc', the refusal is skipped, and the
# worker runs.
CFG_DEPTHABC="$SCRATCH/depthabc.config.sh"
{ cat "$CFG"; printf "AGENT_DISPATCH_MAX_DEPTH='abc'\n"; } >"$CFG_DEPTHABC"
t_exec env AGENTS_CONFIG="$CFG_DEPTHABC" sh "$DISPATCH" implementer --prompt 'x'
expect_status 2 "a non-numeric AGENT_DISPATCH_MAX_DEPTH is refused as a usage error"
expect_out_lacks 'ARGV:' "…and the worker never ran — a malformed maximum does not disable the ceiling"
CFG_DEPTHBIG="$SCRATCH/depthbig.config.sh"
{ cat "$CFG"; printf "AGENT_DISPATCH_MAX_DEPTH='9999999999'\n"; } >"$CFG_DEPTHBIG"
t_exec env AGENTS_CONFIG="$CFG_DEPTHBIG" sh "$DISPATCH" implementer --prompt 'x'
expect_status 2 "a maximum past the shell's integer range is refused, the same as a depth"

AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

# ---------------------------------------------------------------------------
banner "Dispatch scratch names itself, and stale scratch is swept"
# ---------------------------------------------------------------------------
# A dispatch that dies before its trap — KILL, a budget, a host out of tasks
# — leaves its scratch behind, and `mktemp -d` named it tmp.XXXXXX: 267 of
# those on one host, none attributable. Every leg here runs under its own
# TMPDIR so the sweep sees only what this suite planted.
SWEEP_TMP="$SCRATCH/sweep-tmp"
mkdir -p "$SWEEP_TMP"
AGENTS_CONFIG="$CFG_SLOW"
export AGENTS_CONFIG
cat >"$SLEEPER" <<EOF
#!/bin/sh
cat >/dev/null
echo "\$\$" >"$PIDFILE"
exec sleep 30
EOF
# kill_leg TOOLS TMP LABEL — KILL a dispatch run with TOOLS first on PATH under
# TMPDIR=TMP mid-run, then hold TMP to ONE leftover named agent-dispatch.*
# carrying its staged prompt; LEFTOVER names it (a placeholder on a fail, so
# the sweep legs below still have one to age). The KILL waits on the worker's
# pid file — why is beside the bait below. No marker is one fail, never a
# KILL anyway.
kill_leg() {
	rm -f "$PIDFILE"
	sleeps_before=$(own_sleep_pids 30)
	# KILL is uncatchable, so the cleanup trap never runs; the worker is
	# orphaned and reaped here so it cannot outlive the suite.
	bt_sig=KILL
	bait_term -s "$PIDFILE" env TMPDIR="$2" PATH="${1:+$1:}$PATH" sh "$DISPATCH" implementer --prompt 'x'
	_kl_marked=$?
	bt_sig=TERM
	LEFTOVER=
	if [ "$_kl_marked" != 0 ]; then
		fail "the worker never wrote its pid file in 30s — nothing to KILL$3"
	else
		[ -s "$PIDFILE" ] && kill -KILL "$(cat "$PIDFILE")" 2>/dev/null
		LEFTOVER=$(ls -d "$2"/agent-dispatch.* 2>/dev/null)
		if [ -n "$LEFTOVER" ] && [ "$(printf '%s\n' "$LEFTOVER" | wc -l | tr -d ' ')" = 1 ] && [ -f "$LEFTOVER/prompt.md" ]; then
			pass "a dispatch killed with KILL leaves ONE directory named agent-dispatch.* — dispatch scratch by name alone$3"
		else
			fail "the leftover scratch is not recognisable by name$3: $(ls "$2" | tr '\n' ' ')"
			LEFTOVER=
		fi
		# The reap takes the worker's sleep with it: the pid file names the sleep
		# itself, not a shell that would leave it orphaned for thirty seconds.
		# Bounded: about two seconds for the signal to land.
		_kl_try=0
		until [ "$(new_sleeps 30 "$sleeps_before")" = 0 ] || [ "$_kl_try" -ge 20 ]; do
			_kl_try=$((_kl_try + 1))
			sleep 0.1 2>/dev/null || { sleep 1; _kl_try=$((_kl_try + 9)); }
		done
		_kl_left=$(new_sleeps 30 "$sleeps_before")
		[ "$_kl_left" = 0 ] && pass "…and the suite's own reap leaves no worker sleep behind$3" ||
			fail "$_kl_left worker sleep(s) outlived the reap$3"
	fi
	[ -n "$LEFTOVER" ] || { LEFTOVER="$2/agent-dispatch.unnamed"; mkdir -p "$LEFTOVER"; }
}
# The bait first, under a temp location of its own so the sweep legs below see
# only the unbaited dispatch's leftover: a dispatcher slow to create its scratch, as a
# loaded host makes the real one. A KILL sent on the clock lands before the
# scratch exists and leaves nothing to name; one sent on the worker's own pid
# file cannot, because the worker is spawned after its prompt is staged — the
# one anchor that cannot precede the scratch (#473, the class #402 removed
# from the TERM leg).
KILL_BAIT_DIR="$SCRATCH/slow-scratch"
KILL_BAIT_TMP="$SCRATCH/sweep-tmp-bait"
mkdir -p "$KILL_BAIT_TMP"
bait_tool "$KILL_BAIT_DIR" "$KILL_BAIT_DIR.entered" mktemp
kill_leg "$KILL_BAIT_DIR" "$KILL_BAIT_TMP" " (a dispatcher slow to create its scratch)"
bait_reached "$KILL_BAIT_DIR.entered" " short of its scratch"
kill_leg "" "$SWEEP_TMP" ""

# Age the leftover past the sweep age, and plant what the sweep must NOT
# touch: a fresh dispatch scratch (a dispatch still running), a stale
# directory without the prefix, a stale plain file that carries it, a stale
# prefixed directory NESTED under the unrelated one (the sweep is depth one —
# a scratch below the temp location is somebody else's), and a prefixed
# symlink to a stale directory outside the temp location (find is physical:
# a link is not a directory, so neither the link nor its target goes).
AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG
OLD=202001010000
touch -t "$OLD" "$LEFTOVER"
mkdir -p "$SWEEP_TMP/agent-dispatch.fresh" "$SWEEP_TMP/tmp.unrelated/agent-dispatch.nested"
touch -t "$OLD" "$SWEEP_TMP/tmp.unrelated" "$SWEEP_TMP/tmp.unrelated/agent-dispatch.nested"
printf 'x\n' >"$SWEEP_TMP/agent-dispatch.notadir"
touch -t "$OLD" "$SWEEP_TMP/agent-dispatch.notadir"
LINK_TARGET="$SCRATCH/sweep-link-target"
mkdir -p "$LINK_TARGET"
touch -t "$OLD" "$LINK_TARGET"
ln -s "$LINK_TARGET" "$SWEEP_TMP/agent-dispatch.link"

t_exec env TMPDIR="$SWEEP_TMP" sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_status 0 "a dry run with stale scratch beside it succeeds"
[ -d "$LEFTOVER" ] && pass "…and removes nothing — a dry run runs nothing" || fail "a dry run swept the stale scratch"

t_exec env TMPDIR="$SWEEP_TMP" sh "$DISPATCH" implementer --prompt 'x'
expect_status 0 "a dispatch with stale scratch beside it dispatches"
expect_err_has "swept 1 stale dispatch scratch"
[ -d "$LEFTOVER" ] && fail "the stale dispatch scratch survived the sweep" || pass "the stale dispatch scratch is gone"
[ -d "$SWEEP_TMP/agent-dispatch.fresh" ] && pass "a fresh dispatch scratch — a dispatch still running — is left alone" || fail "the sweep removed a fresh dispatch scratch"
[ -d "$SWEEP_TMP/tmp.unrelated" ] && pass "a stale directory without the prefix is never touched" || fail "the sweep removed a directory that is not dispatch scratch"
[ -f "$SWEEP_TMP/agent-dispatch.notadir" ] && pass "a stale plain file carrying the prefix is never touched" || fail "the sweep removed a file"
[ -d "$SWEEP_TMP/tmp.unrelated/agent-dispatch.nested" ] && pass "a stale prefixed directory below depth one is never touched — the sweep does not recurse" || fail "the sweep recursed under the temp location and removed a nested directory"
[ -L "$SWEEP_TMP/agent-dispatch.link" ] && pass "a prefixed symlink is never touched — find is physical, and a link is not a directory" || fail "the sweep removed a symlink carrying the prefix"
[ -d "$LINK_TARGET" ] && pass "…and what it points to survives" || fail "the sweep followed a symlink and removed its target"
remaining=$(ls -d "$SWEEP_TMP"/agent-dispatch.* 2>/dev/null | grep -Evc 'agent-dispatch\.(fresh|notadir|link)$')
[ "$remaining" = 0 ] && pass "…and the dispatch's own scratch went with its trap" || fail "$remaining dispatch scratch director(ies) left by a dispatch that returned normally"

t_exec env TMPDIR="$SWEEP_TMP" sh "$DISPATCH" implementer --prompt 'x'
expect_err_lacks "swept"

# The sweep age is policy: AGENT_DISPATCH_SWEEP_DAYS beside the tier mapping.
CFG_SWEEP="$SCRATCH/sweep.config.sh"
{ cat "$CFG"; echo "AGENT_DISPATCH_SWEEP_DAYS=100000"; } >"$CFG_SWEEP"
touch -t "$OLD" "$SWEEP_TMP/agent-dispatch.fresh"
t_exec env TMPDIR="$SWEEP_TMP" AGENTS_CONFIG="$CFG_SWEEP" sh "$DISPATCH" implementer --prompt 'x'
expect_status 0 "a dispatch under a long sweep age dispatches"
[ -d "$SWEEP_TMP/agent-dispatch.fresh" ] && pass "a scratch younger than the policy's sweep age is kept" || fail "the policy's sweep age was not read — the kit default swept it"
expect_err_lacks "swept"

# A --timeout that reaches the sweep age would let a later dispatch sweep a
# worker still running under it; refused before anything runs.
t_exec env TMPDIR="$SWEEP_TMP" sh "$DISPATCH" implementer --prompt 'x' --timeout 86400
expect_status 2 "a --timeout at or past the sweep age is refused"
expect_err_has "sweep age"
expect_out_lacks 'ARGV:' "…before the worker runs"

for bad in 0 abc; do
	{ cat "$CFG"; echo "AGENT_DISPATCH_SWEEP_DAYS=$bad"; } >"$CFG_SWEEP"
	t_exec env TMPDIR="$SWEEP_TMP" AGENTS_CONFIG="$CFG_SWEEP" sh "$DISPATCH" implementer --prompt 'x'
	expect_status 2 "AGENT_DISPATCH_SWEEP_DAYS='$bad' is refused — a sweep age is a whole number of days, at least one"
done

# The variable is documented where the mapping is edited, and ships EMPTY —
# empty is the kit's default, the way an unmapped tier is a working state.
SHIPPED_CFG="$KIT/scripts/agents.config.sh"
grep -q "^AGENT_DISPATCH_SWEEP_DAYS=''" "$SHIPPED_CFG" &&
	pass "the shipped agents config carries AGENT_DISPATCH_SWEEP_DAYS, empty" ||
	fail "the shipped agents config does not carry AGENT_DISPATCH_SWEEP_DAYS='' — the sweep age is policy nobody can find"
assert_file_has "$SHIPPED_CFG" "sweep age" "the variable is explained in the glossary's name for it, beside the --timeout it must exceed"

# The boundary. "At least N days old" over POSIX find's whole-day arithmetic
# is an off-by-one waiting to happen in either direction, and a fixture from
# 2020 cannot see it. A scratch thirty-six hours old is past a one-day sweep
# age and short of a two-day one. Aging a directory to a RELATIVE time needs
# date arithmetic POSIX date lacks; GNU's -d has it, and elsewhere this leg
# says it was skipped rather than passing on nothing.
if AGED=$(date -d '36 hours ago' +%Y%m%d%H%M 2>/dev/null) && [ -n "$AGED" ]; then
	mkdir -p "$SWEEP_TMP/agent-dispatch.aged"
	touch -t "$AGED" "$SWEEP_TMP/agent-dispatch.aged"
	{ cat "$CFG"; echo "AGENT_DISPATCH_SWEEP_DAYS=2"; } >"$CFG_SWEEP"
	t_exec env TMPDIR="$SWEEP_TMP" AGENTS_CONFIG="$CFG_SWEEP" sh "$DISPATCH" implementer --prompt 'x'
	[ -d "$SWEEP_TMP/agent-dispatch.aged" ] && pass "a scratch 36 hours old is kept under a two-day sweep age" || fail "a two-day sweep age swept a scratch 36 hours old"
	t_exec env TMPDIR="$SWEEP_TMP" sh "$DISPATCH" implementer --prompt 'x'
	[ -d "$SWEEP_TMP/agent-dispatch.aged" ] && fail "the default one-day sweep age kept a scratch 36 hours old" || pass "…and swept under the default one-day sweep age"
	expect_err_has "swept 1 stale dispatch scratch"
else
	pass "date -d is not available — the 36-hour boundary leg was skipped, and says so"
fi
rm -rf "$SWEEP_TMP"

AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

# ---------------------------------------------------------------------------
banner "The worker's own status, and a template that sets the environment"
# ---------------------------------------------------------------------------
EXITER="$SCRATCH/exiter"
cat >"$EXITER" <<'EOF'
#!/bin/sh
cat >/dev/null
echo "MARKER=${MARKER:-unset}"
exit 7
EOF
chmod +x "$EXITER"
CFG_EXIT="$SCRATCH/exit.config.sh"
cat >"$CFG_EXIT" <<EOF
AGENT_HARNESSES='ex'
AGENT_HARNESS_EX_CMD='MARKER=set $EXITER {model_flag} < {prompt_file}'
AGENT_HARNESS_EX_MODEL_FLAG='--model {model}'
AGENT_TIER_IMPLEMENTER='ex:some-id'
EOF
AGENTS_CONFIG="$CFG_EXIT"
export AGENTS_CONFIG
dispatch implementer --prompt 'x'
expect_status 7 "the worker's own exit status passes through untouched"
expect_out_has 'MARKER=set' "a template may set the environment the worker runs in"

# A mapped model with nowhere to put it is a config error, not a silent drop.
CFG_NOFLAG="$SCRATCH/noflag.config.sh"
cat >"$CFG_NOFLAG" <<EOF
AGENT_HARNESSES='ex'
AGENT_HARNESS_EX_CMD='$EXITER {model_flag} < {prompt_file}'
AGENT_TIER_IMPLEMENTER='ex:some-id'
EOF
AGENTS_CONFIG="$CFG_NOFLAG"
export AGENTS_CONFIG
dispatch implementer --prompt 'x'
expect_status 2 "a mapped model with no MODEL_FLAG is refused rather than dropped"
expect_err_has "MODEL_FLAG"

# ---------------------------------------------------------------------------
banner "The budget — derived from the host, shown by --dry-run"
# ---------------------------------------------------------------------------
# runtime/R19: the budget lines below are pinned as they read before the
# Budget moved into its library (#747), and stay byte for byte.
# ADR-0006: a task ceiling and a memory ceiling for the worker's whole tree,
# each a percentage of a HOST fact clamped to a policy floor and ceiling.
# The host facts are read from files under a root the dispatcher takes from
# AGENT_DISPATCH_HOST_ROOT (test-only, documented at the read site), so the
# arithmetic is asserted against numbers this suite chose, not against
# whatever machine runs it. The real host is read once, at the end, to prove
# the same code can.
AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG
# The incident's host: the slice's 10008 tasks; MemAvailable 2141820 kB is
# 2091 MiB.
t_fake_host "$SCRATCH/host" 10008 2141820
# hostdry <args> — a dry run against the fake host.
hostdry() { t_exec env AGENT_DISPATCH_HOST_ROOT="$HOST" sh "$DISPATCH" implementer --prompt 'x' --dry-run "$@"; }

hostdry
expect_status 0 "a dry run derives a budget"
expect_out_has 'tasks 2502' "the task ceiling is 25% of the slice's 10008"
expect_out_has '25% of 10008' "…and says the percentage and the base"
expect_out_has 'user-1000.slice' "…and names the cgroup the base came from"
expect_out_has 'memory 1045 MiB' "the memory ceiling is 50% of the 2091 MiB available"
expect_out_has '50% of 2091 MiB' "…and says so"
expect_out_has 'MemAvailable' "…naming the host fact"
expect_out_has 'enforced:' "the dry run names whether the budget is enforced"
expect_out_lacks 'NOT applied in this release' "…and no longer says enforcement is deferred (#208 applies it)"
expect_out_lacks 'ARGV:' "and the worker never ran"

# The smallest ceiling on the path wins: a session scope tighter than its
# slice is the ceiling this session actually runs under.
echo 3000 >"$SLICE/session-1.scope/pids.max"
hostdry
expect_out_has 'tasks 750' "the smallest pids.max on the cgroup path is the base"
expect_out_has 'session-1.scope' "…and the dry run names that cgroup, not the slice"
echo max >"$SLICE/session-1.scope/pids.max"

# A container with a private cgroup namespace: the dispatcher's own cgroup is
# the root, 0::/, and the pids limit sits right on it. The line names it "/".
printf '0::/\n' >"$HOST/proc/self/cgroup"
echo 2048 >"$HOST/sys/fs/cgroup/pids.max"
hostdry
expect_out_has 'tasks 512' "a pids.max on the root cgroup is the base (25% of 2048)"
expect_out_has 'pids.max of cgroup /' "…and the root cgroup is named /, not an empty string"
rm -f "$HOST/sys/fs/cgroup/pids.max"
printf '0::/user.slice/user-1000.slice/session-1.scope\n' >"$HOST/proc/self/cgroup"

# The floor is a clamp UP that is said out loud; the ceiling is a clamp DOWN
# in silence (ADR-0006 clause 2).
echo 400 >"$SLICE/pids.max"
hostdry
expect_out_has 'tasks 256' "25% of 400 is 100, below the floor — the floor stands"
expect_out_has 'below the floor 256' "…and the dry run says why"
expect_err_has "below the floor"
echo 100000 >"$SLICE/pids.max"
hostdry
expect_out_has 'tasks 4096' "25% of 100000 is 25000, above the ceiling — the ceiling stands"
expect_out_has 'above the ceiling 4096' "…and the dry run says why"
expect_err_lacks "above the ceiling"
echo 10008 >"$SLICE/pids.max"
printf 'MemAvailable:    600000 kB\n' >"$HOST/proc/meminfo"
hostdry
expect_out_has 'memory 512 MiB' "50% of 585 MiB is 292, below the floor — the floor stands"
expect_out_has 'below the floor 512' "…and the dry run says why"
printf 'MemAvailable:   40000000 kB\n' >"$HOST/proc/meminfo"
hostdry
expect_out_has 'memory 8192 MiB' "50% of 39062 MiB is above the ceiling — the ceiling stands"
printf 'MemAvailable:    2141820 kB\n' >"$HOST/proc/meminfo"

# The percentages and clamps are the policy file's.
CFG_BUDGET="$SCRATCH/budget.config.sh"
{ cat "$CFG"; printf "AGENT_BUDGET_TASKS_PERCENT=10\nAGENT_BUDGET_MEMORY_PERCENT=25\nAGENT_BUDGET_TASKS_FLOOR=8\nAGENT_BUDGET_MEMORY_FLOOR_MIB=100\nAGENT_BUDGET_MEMORY_CEILING_MIB=300\n"; } >"$CFG_BUDGET"
AGENTS_CONFIG="$CFG_BUDGET" hostdry
expect_out_has 'tasks 1000' "a policy percentage replaces the default (10% of 10008)"
expect_out_has 'memory 300 MiB' "a policy ceiling replaces the default (25% of 2091 is 522, held to 300)"
expect_out_has 'floor 8' "a policy floor is the one shown"
{ cat "$CFG"; printf "AGENT_BUDGET_TASKS_FLOOR='lots'\n"; } >"$CFG_BUDGET"
AGENTS_CONFIG="$CFG_BUDGET" hostdry
expect_status 2 "a budget variable that is not a whole number is refused, not defaulted"
expect_err_has "AGENT_BUDGET_TASKS_FLOOR"
# One validator for the flags and the policy file (ADR-0006 clause 3): 0 and a
# leading zero are refused on both, a percentage is 1–99, a floor is at most
# its ceiling.
{ cat "$CFG"; printf "AGENT_BUDGET_TASKS_PERCENT=025\n"; } >"$CFG_BUDGET"
AGENTS_CONFIG="$CFG_BUDGET" hostdry
expect_status 2 "a policy value with a leading zero is refused — arithmetic would read it as octal"
expect_err_has "AGENT_BUDGET_TASKS_PERCENT"
{ cat "$CFG"; printf "AGENT_BUDGET_MEMORY_PERCENT=0\n"; } >"$CFG_BUDGET"
AGENTS_CONFIG="$CFG_BUDGET" hostdry
expect_status 2 "a policy value of 0 is refused, as the flag refuses 0"
expect_err_has "AGENT_BUDGET_MEMORY_PERCENT"
{ cat "$CFG"; printf "AGENT_BUDGET_TASKS_PERCENT=100\n"; } >"$CFG_BUDGET"
AGENTS_CONFIG="$CFG_BUDGET" hostdry
expect_status 2 "a percentage of 100 or more is refused — the budget sits below the session's ceiling"
expect_err_has "below 100"
{ cat "$CFG"; printf "AGENT_BUDGET_TASKS_PERCENT=99\n"; } >"$CFG_BUDGET"
AGENTS_CONFIG="$CFG_BUDGET" hostdry
expect_status 0 "…and 99 is the last one accepted"
{ cat "$CFG"; printf "AGENT_BUDGET_TASKS_FLOOR=5000\n"; } >"$CFG_BUDGET"
AGENTS_CONFIG="$CFG_BUDGET" hostdry
expect_status 2 "a floor above its ceiling is refused"
expect_err_has "AGENT_BUDGET_TASKS_CEILING"
hostdry --budget-tasks 010
expect_status 2 "--budget-tasks with a leading zero is refused the same way"

# No cgroup ceiling on the path: the per-user process limit is the base —
# RLIMIT_NPROC, read from /proc/self/limits under the same fake root, so the
# expected number is one this suite chose rather than this shell's own limit,
# which a container or a locked-down runner may not let a test lower.
printf '0::/\n' >"$HOST/proc/self/cgroup"
limits() { printf 'Limit                     Soft Limit           Hard Limit           Units     \nMax processes             %s                 %s                processes \n' "$1" "$1" >"$HOST/proc/self/limits"; }
limits 8000
hostdry
expect_status 0 "a session with no cgroup pids.max still derives a budget"
expect_out_has 'tasks 2000' "…25% of the per-user process limit, 8000"
expect_out_has 'the per-user process limit' "…and the dry run names that source"
expect_out_lacks 'pids.max' "…not a cgroup it never found"
# No host fact at all — the limit is unlimited, or cannot be read: nothing to
# take a percentage of, so the policy CEILING stands in (ADR-0006 clause 2),
# never the floor, which answers a host known to be small.
limits unlimited
hostdry
expect_out_has 'tasks 4096' "an unlimited per-user limit leaves no base — the policy ceiling stands in"
expect_out_has 'the policy ceiling' "…and the dry run says so"
expect_out_has 'unlimited' "…naming the fact it found"
rm -f "$HOST/proc/self/limits"
hostdry
expect_out_has 'tasks 4096' "an unreadable per-user limit is the same case"
expect_out_has 'unreadable' "…and is named as such"
expect_err_lacks "below the floor"
printf '0::/user.slice/user-1000.slice/session-1.scope\n' >"$HOST/proc/self/cgroup"
# The same rule on the memory side: a /proc/meminfo with no MemAvailable has
# no fact to derive from, and the policy ceiling stands in there too.
printf 'MemTotal:        3902724 kB\nMemFree:          200000 kB\n' >"$HOST/proc/meminfo"
hostdry
expect_out_has 'memory 8192 MiB' "no MemAvailable: the policy ceiling stands in, not the floor"
expect_out_has 'no MemAvailable' "…and the dry run says what was missing"
expect_err_lacks "below the floor"
printf 'MemTotal:        3902724 kB\nMemFree:          200000 kB\nMemAvailable:    2141820 kB\n' >"$HOST/proc/meminfo"

# Per-dispatch overrides, and the loud off switch (ADR-0006 clause 4).
hostdry --budget-tasks 100 --budget-memory 300
expect_out_has 'tasks 100' "--budget-tasks replaces the derived task ceiling"
expect_out_has '--budget-tasks' "…and is named as its source"
expect_out_has 'memory 300 MiB' "--budget-memory replaces the derived memory ceiling"
expect_out_lacks '25% of' "…and nothing is derived for a value given explicitly"
expect_err_has "below the floor"
hostdry --budget-tasks 0
expect_status 2 "--budget-tasks 0 is refused"
hostdry --budget-memory abc
expect_status 2 "--budget-memory that is not a whole number of MiB is refused"
hostdry --no-budget --budget-tasks 5
expect_status 2 "--no-budget with an override is a contradiction, refused"
hostdry --no-budget
expect_status 0 "--no-budget dry-runs"
expect_out_has 'DISABLED' "…and the budget line says the budget is off"
expect_out_lacks 'tasks 2502' "…deriving nothing"
expect_err_has "no budget"

# Nesting: an inner dispatch runs inside the outer's budget and never opens a
# fresh one (ADR-0006 clause 7). The outer's numbers reach it by environment.
t_exec env AGENT_DISPATCH_HOST_ROOT="$HOST" AGENT_DISPATCH_BUDGET_TASKS=777 AGENT_DISPATCH_BUDGET_MEMORY_MIB=888 \
	sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_status 0 "a dispatch inside a budgeted worker dry-runs"
expect_out_has 'inherited' "…and says it inherited the outer budget"
expect_out_has 'tasks 777' "…the outer's task ceiling"
expect_out_has 'memory 888 MiB' "…and the outer's memory ceiling"
expect_out_lacks '25% of' "…deriving nothing of its own"
# --no-budget on the inner dispatch does not win: it is already inside the
# outer scope's cgroup, and no flag on it can leave.
t_exec env AGENT_DISPATCH_HOST_ROOT="$HOST" AGENT_DISPATCH_BUDGET_TASKS=777 AGENT_DISPATCH_BUDGET_MEMORY_MIB=888 \
	sh "$DISPATCH" implementer --prompt 'x' --dry-run --no-budget
expect_status 0 "--no-budget inside a budgeted worker dry-runs"
expect_out_has 'inherited' "…and the inherited budget wins"
expect_out_has 'cannot escape' "…the budget line saying that --no-budget cannot leave the outer cgroup"
expect_out_lacks 'DISABLED' "…not the off switch"
expect_err_has "cannot escape"
# The inherited pair is held to the same validator as everything else, and
# an outer dispatch exports both or neither: a lone task ceiling is refused,
# not shown beside a '?'.
t_exec env AGENT_DISPATCH_HOST_ROOT="$HOST" AGENT_DISPATCH_BUDGET_TASKS='rm -rf x' AGENT_DISPATCH_BUDGET_MEMORY_MIB=888 \
	sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_status 2 "an inherited task ceiling that is not a whole number is refused"
expect_err_has "AGENT_DISPATCH_BUDGET_TASKS"
t_exec env AGENT_DISPATCH_HOST_ROOT="$HOST" AGENT_DISPATCH_BUDGET_TASKS=777 \
	sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_status 2 "an inherited task ceiling with no memory ceiling beside it is refused"
expect_err_has "AGENT_DISPATCH_BUDGET_MEMORY_MIB"

# The rung is probed, not configured. A stub systemctl on PATH that answers
# stands in for a user service manager; one that fails stands in for none.
# A manager that answers is reachable, not necessarily able to bound: the
# scope rung also needs the pids and memory controllers delegated to it,
# read from cgroup.controllers on the dispatcher's own cgroup (ADR-0006
# clause 5).
SDBIN="$SCRATCH/sd-yes"; mkdir -p "$SDBIN"
printf '#!/bin/sh\nexit 0\n' >"$SDBIN/systemctl"; cp "$SDBIN/systemctl" "$SDBIN/systemd-run"; chmod +x "$SDBIN/systemctl" "$SDBIN/systemd-run"
CONTROLLERS="$SLICE/session-1.scope/cgroup.controllers"
t_exec env PATH="$SDBIN:$PATH" AGENT_DISPATCH_HOST_ROOT="$HOST" sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_out_has 'transient scope' "with a user service manager and both controllers the rung is a transient scope"
expect_out_has 'systemd-run --user --scope' "…and names the mechanism"
expect_out_has 'TasksMax and MemoryMax' "…carrying both ceilings"
expect_out_has 'enforced: yes — the worker runs inside the scope; a task or memory ceiling hit exits 71' "…and the enforced line says both ceilings exit 71"
echo 'cpu pids' >"$CONTROLLERS"
t_exec env PATH="$SDBIN:$PATH" AGENT_DISPATCH_HOST_ROOT="$HOST" sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_out_has 'transient scope' "with pids delegated and memory not, the scope is still the rung — the task bound is the incident's"
expect_out_has 'memory controller is not delegated' "…and the dry run says the memory ceiling has no mechanism on this host"
expect_out_lacks 'TasksMax and MemoryMax' "…so it does not claim MemoryMax"
expect_out_has 'enforced: the task ceiling yes (71 on a hit); the memory ceiling is announced only' "…and the enforced line says only the task ceiling exits 71"
echo 'cpu' >"$CONTROLLERS"
t_exec env PATH="$SDBIN:$PATH" AGENT_DISPATCH_HOST_ROOT="$HOST" sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_out_has 'rlimits' "with pids not delegated a scope bounds nothing that matters — the rung is rlimits"
expect_out_lacks 'transient scope' "…not a scope that would apply nothing"
expect_out_has 'enforced: best-effort via rlimits' "…and the enforced line says best-effort"
rm -f "$CONTROLLERS"
t_exec env PATH="$SDBIN:$PATH" AGENT_DISPATCH_HOST_ROOT="$HOST" sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_out_has 'rlimits' "an unreadable cgroup.controllers is treated as nothing delegated"
echo 'cpu memory pids' >"$CONTROLLERS"
NOSD="$SCRATCH/sd-no"; t_no_user_manager "$NOSD"
t_exec env PATH="$NOSD:$PATH" AGENT_DISPATCH_HOST_ROOT="$HOST" sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_out_has 'rlimits' "without one the rung is rlimits"
expect_out_has 'weaker' "…and the dry run says that is the weaker promise"
expect_out_lacks 'transient scope' "…not the scope it cannot open"

# The real host, no fake root: the same code reads a real /proc and /sys.
dispatch implementer --prompt 'x' --dry-run
expect_out_has 'budget:' "the real host yields a budget line"
case "$T_OUT" in
*"tasks "[0-9]*) pass "…with a numeric task ceiling read from this host" ;;
*) fail "no numeric task ceiling on the real host"; printf '%s\n' "$T_OUT" | sed 's/^/        > /' ;;
esac
case "$T_OUT" in
*"memory "[0-9]*" MiB"*) pass "…and a numeric memory ceiling" ;;
*) fail "no numeric memory ceiling on the real host" ;;
esac

# CGSTUB reports what reached the worker: its cgroup, its rlimits, the
# dispatcher's own RLIMIT_NPROC (through /proc, walking up to the dispatch),
# and whether any of the scope wrapper's private names leaked into its
# environment.
CGSTUB="$SCRATCH/cg-stub"
cat >"$CGSTUB" <<'EOF'
#!/bin/sh
cat >/dev/null
echo "CG=$(sed -n 's/^0:://p' /proc/self/cgroup)"
echo "NPROC=$(ulimit -u 2>/dev/null || ulimit -p 2>/dev/null)"
echo "DATA=$(ulimit -d 2>/dev/null)"
echo "WRAPPER_ENV=[${_brun_record:-}${_brun_verdict:-}${_brun_unit:-}${_brun_props:-}${_brun_cmd:-}${_brun_wrap:-}]"
echo "BUDGET=${AGENT_DISPATCH_BUDGET_TASKS:-}/${AGENT_DISPATCH_BUDGET_MEMORY_MIB:-}"
p=$PPID
while [ "$p" -gt 1 ]; do
	if tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null | grep -q 'agentic-sdlc agent-dispatch '; then
		echo "DISPATCHER_NPROC=$(awk '/^Max processes/ { print $3 }' "/proc/$p/limits")"
		break
	fi
	p=$(awk '{ print $4 }' "/proc/$p/stat")
done
EOF
chmod +x "$CGSTUB"
CFG_CG="$SCRATCH/cg.config.sh"
cat >"$CFG_CG" <<EOF
AGENT_HARNESSES='cg'
AGENT_HARNESS_CG_CMD='$CGSTUB {model_flag} < {prompt_file}'
AGENT_HARNESS_CG_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='cg:'
EOF
# A real dispatch now APPLIES the budget (#208): a within-budget worker runs
# and exits 0, but it runs inside a transient scope rather than bare. The
# derived budget under the suite's own capped scope hits the task floor, which
# is announced — so this uses within-floor overrides to keep stderr about the
# run, not the floor, and asserts the worker ran unharmed.
AGENTS_CONFIG="$CFG_CG" dispatch implementer --prompt 'x' --budget-tasks 300 --budget-memory 600
expect_status 0 "a within-budget real dispatch runs the worker and exits 0"
expect_out_has 'CG=' "…the worker ran"
expect_err_lacks "hit its" "…and hit no ceiling"
expect_out_has 'WRAPPER_ENV=[]' "…and the scope wrapper's paths and command never reach the worker's environment"
expect_out_has 'BUDGET=300/600' "…and the budget it runs under is exported to it, both names, for a dispatch of its own to inherit"

# ---------------------------------------------------------------------------
banner "The budget is ENFORCED — a runaway worker stops, the session survives"
# ---------------------------------------------------------------------------
# runtime/R19: exits 71 and 124 below are pinned as they read before the
# Budget moved into its library (#747).
# ADR-0006 #208: the derived budget is now APPLIED down the ladder. These legs
# drive real runaways with SMALL budgets (--budget-tasks / --budget-memory, far
# below the floor, honoured as given) so they end in seconds. They need the
# scope rung, which a dry run on this host reports; where it is absent the
# scope-specific legs say they were skipped and the rlimit leg below still runs.
AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG
SCOPE_OK=0
t_exec sh "$DISPATCH" implementer --prompt 'probe' --dry-run
case "$T_OUT" in *"transient scope"*) SCOPE_OK=1 ;; esac

if [ "$SCOPE_OK" = 1 ]; then
	# A stub that forks without bound (a bounded self-spawning sh loop whose peak
	# concurrency exceeds the ceiling) stops at the TASK budget. The dispatch
	# exits 71 and names the ceiling; a command in the calling shell right after
	# still forks. Every runaway here also carries a --timeout: the suite's own
	# capped scope is no backstop — a scope from inside a scope is a sibling —
	# so the watchdog is the one bound that owes nothing to the mechanism under
	# test.
	FORKER="$SCRATCH/forker"
	cat >"$FORKER" <<'EOF'
#!/bin/sh
cat >/dev/null
i=0
while [ $i -lt 400 ]; do
	sleep 2 &
	i=$((i + 1))
done
echo "forker finished its loop"
EOF
	chmod +x "$FORKER"
	CFG_FORK="$SCRATCH/forker.config.sh"
	cat >"$CFG_FORK" <<EOF
AGENT_HARNESSES='fk'
AGENT_HARNESS_FK_CMD='$FORKER {model_flag} < {prompt_file}'
AGENT_HARNESS_FK_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='fk:'
EOF
	# The trace directory rides this leg in the environment: exit 71 is the one
	# outcome only a real ceiling produces, so the ceiling's own leg is where
	# the trace's `budget` outcome can be asserted rather than claimed (#249).
	# `env`, not a prefix assignment, so the value reaches this dispatch and no
	# later one.
	TR_BUDGET="$SCRATCH/trace-budget"
	rm -rf "$TR_BUDGET" && mkdir -p "$TR_BUDGET"
	AGENTS_CONFIG="$CFG_FORK" t_exec env TRACE_DIR="$TR_BUDGET" sh "$DISPATCH" \
		implementer --prompt 'run away' --budget-tasks 64 --budget-memory 512 --timeout 30
	expect_status 71 "a task runaway stops at the budget and the dispatch exits 71"
	expect_err_has "TASK ceiling"
	if [ "$T_STATUS" = 71 ]; then
		case $(cat "$TR_BUDGET"/events/*.jsonl 2>/dev/null | grep '"kind":"spawn' | sed -n 2p) in
		*'"kind":"spawn.end"'*'"outcome":"budget"'*)
			pass "…and the spawn.end records the ceiling as the outcome budget, not a fail" ;;
		*)
			fail "the spawn.end for a ceiling hit reads: $(cat "$TR_BUDGET"/events/*.jsonl 2>/dev/null | grep '"kind":"spawn' | sed -n 2p)" ;;
		esac
	fi
	# The whole point: the operator's own shell is unharmed.
	if sh -c 'exit 0'; then
		pass "a command in the calling shell right after the runaway still forks"
	else
		fail "the calling shell could not fork after the runaway — the budget did not contain it"
	fi

	# A stub that allocates past the MEMORY budget stops there with 71. The
	# allocation is self-bounding — 27 doublings, about 128 MiB, twice the 64
	# MiB budget — so where enforcement does not bite it ends on its own and
	# SAYS so, and the allocated-it-all line is a line the leg can fail on.
	# Only the greedy process is killed (OOMPolicy=continue — the kernel takes
	# the offender, not the tree), so the shell around it goes on; the verdict
	# is the counter, not the shell's fate.
	GREEDY="$SCRATCH/greedy"
	cat >"$GREEDY" <<'EOF'
#!/bin/sh
cat >/dev/null
echo "greedy begins"
awk 'BEGIN { s = "x"; for (i = 0; i < 27; i++) s = s s; print "greedy allocated it all" }'
echo "greedy went on after the allocation"
exit 0
EOF
	chmod +x "$GREEDY"
	CFG_GREEDY="$SCRATCH/greedy.config.sh"
	cat >"$CFG_GREEDY" <<EOF
AGENT_HARNESSES='gr'
AGENT_HARNESS_GR_CMD='$GREEDY {model_flag} < {prompt_file}'
AGENT_HARNESS_GR_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='gr:'
EOF
	AGENTS_CONFIG="$CFG_GREEDY" dispatch implementer --prompt 'eat all' --budget-tasks 256 --budget-memory 64 --timeout 30
	expect_status 71 "a memory runaway stops at the budget and the dispatch exits 71"
	expect_err_has "MEMORY ceiling"
	expect_out_lacks "greedy allocated it all" "…the greedy process was OOM-killed before it finished"

	# --timeout and the budget COMPOSE: a worker that is both greedy and slow
	# exits with whichever fired first (ADR-0006 clause 6). Here the task budget
	# fires well inside a long timeout, so the verdict is 71, not 124.
	AGENTS_CONFIG="$CFG_FORK" dispatch implementer --prompt 'run away' --budget-tasks 64 --budget-memory 512 --timeout 40
	expect_status 71 "budget and --timeout compose — the budget fired first, so 71"
	expect_err_has "TASK ceiling"
	# …and the EARLIER event wins even when the watchdog is what ends the run:
	# a worker that hit the task ceiling and then stalled past --timeout is a
	# ceiling hit (71) that also timed out, not a timeout (124) that hides it.
	# The counters are read before the tree is signalled — once the scope
	# empties, its cgroup and the counters are gone.
	STALLER="$SCRATCH/staller"
	cat >"$STALLER" <<'EOF'
#!/bin/sh
cat >/dev/null
# The loop runs in a subshell and the stall is an exec: bash aborts a script
# whose fork retry is interrupted, and the stall must outlive that.
(
	i=0
	while [ $i -lt 80 ]; do
		sleep 2 &
		i=$((i + 1))
	done
)
exec sleep 30
EOF
	chmod +x "$STALLER"
	CFG_STALL="$SCRATCH/staller.config.sh"
	cat >"$CFG_STALL" <<EOF
AGENT_HARNESSES='sl'
AGENT_HARNESS_SL_CMD='$STALLER {model_flag} < {prompt_file}'
AGENT_HARNESS_SL_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='sl:'
EOF
	AGENTS_CONFIG="$CFG_STALL" dispatch implementer --prompt 'stall' --budget-tasks 64 --budget-memory 512 --timeout 5
	expect_status 71 "a worker that hit its ceiling and then ran past --timeout exits 71 — the earlier event wins"
	expect_err_has "TASK ceiling"
	expect_err_has "timed out"

	# On timeout the WHOLE scope is killed, not only the tree the ppid walk can
	# see: a child the worker double-forked is re-parented out of the subtree
	# before the snapshot, and only the cgroup still knows it. The scope is
	# named after the dispatch's scratch, so the dispatcher can reach it.
	ORPHANER="$SCRATCH/orphaner"
	cat >"$ORPHANER" <<'EOF'
#!/bin/sh
cat >/dev/null
( sleep 6161 >/dev/null 2>&1 & )
sleep 30
EOF
	chmod +x "$ORPHANER"
	CFG_ORPHAN="$SCRATCH/orphaner.config.sh"
	cat >"$CFG_ORPHAN" <<EOF
AGENT_HARNESSES='or'
AGENT_HARNESS_OR_CMD='$ORPHANER {model_flag} < {prompt_file}'
AGENT_HARNESS_OR_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='or:'
EOF
	sleeps_before=$(own_sleep_pids 6161)
	AGENTS_CONFIG="$CFG_ORPHAN" dispatch implementer --prompt 'orphan' --budget-tasks 300 --budget-memory 600 --timeout 3
	expect_status 124 "a worker that stalls inside its budget times out with 124"
	sleep 1
	if [ "$(new_sleeps 6161 "$sleeps_before")" != 0 ]; then
		fail "the double-forked child survived the timeout — the scope was not killed whole"
		# Only this suite's: another session's `sleep 6161` is not ours to kill.
		new_sleep_pids 6161 "$sleeps_before" | while read -r p; do kill "$p" 2>/dev/null; done
	else
		pass "…and its double-forked child is gone with the scope — the tree is gone either way"
	fi
else
	pass "this host offers no transient scope — the scope enforcement legs were skipped, and say so"
fi

# THE SCOPE RUNG IS DECIDED BEFORE THE SPAWN (ADR-0006 clause 5, "when the rung
# refuses at execution"). A pre-flight opens and closes an empty scope with the
# real properties; when systemd-run refuses there, the ladder falls to rlimits,
# loudly, and the worker runs ONCE under them. SDBIN (systemctl and systemd-run
# that both answer) with the HOST fixture's controllers stands in for a
# manager that passes every probe; a systemd-run that refuses stands in for
# one that will not open scopes.
SDREFUSE="$SCRATCH/sd-refuse"; mkdir -p "$SDREFUSE"
cp "$SDBIN/systemctl" "$SDREFUSE/systemctl"
printf '#!/bin/sh\necho "Failed to start transient scope unit: refused by fixture" >&2\nexit 1\n' >"$SDREFUSE/systemd-run"
chmod +x "$SDREFUSE/systemctl" "$SDREFUSE/systemd-run"
t_exec env PATH="$SDREFUSE:$PATH" AGENT_DISPATCH_HOST_ROOT="$HOST" AGENTS_CONFIG="$CFG_CG" \
	sh "$DISPATCH" implementer --prompt 'x' --budget-tasks 5000 --budget-memory 128
expect_status 0 "a scope refused at the pre-flight falls to rlimits and the worker runs"
expect_err_has "refused by fixture"
expect_err_has "rlimit"
expect_out_has "NPROC=5000" "…under the rlimit rung's task ceiling"
[ "$(printf '%s\n' "$T_OUT" | grep -c '^CG=')" = 1 ] &&
	pass "…and the worker ran exactly once" ||
	fail "the worker ran $(printf '%s\n' "$T_OUT" | grep -c '^CG=') times"

# After the real spawn, a missing started-marker is reported, never retried: a
# systemd-run that passes the pre-flight and then runs nothing (SDBIN, which
# exits 0 and touches nothing) leaves the worker un-run — and the dispatch says
# so and passes the run's status through rather than running the worker a
# second time under a weaker rung. The marker is a file; a worker's tree or a
# sweep can remove one, and a re-run is the one thing this must never do.
t_exec env PATH="$SDBIN:$PATH" AGENT_DISPATCH_HOST_ROOT="$HOST" AGENTS_CONFIG="$CFG_CG" \
	sh "$DISPATCH" implementer --prompt 'x' --budget-tasks 5000 --budget-memory 128
expect_status 0 "a spawn whose marker never appears passes the run's own status through"
expect_err_has "marker"
expect_out_lacks "CG=" "…and the worker is NOT run again under a weaker rung"
expect_err_lacks "rlimit rung instead"

# THE VERDICT IS READ FROM THE FILE THE WRAPPER LEAVES, never from the status
# (ADR-0006 clause 6) — and a verdict that cannot be read is said, never passed
# over in silence (driver 4). A fake systemd-run that touches the marker and
# writes whatever FAKE_VERDICT holds into the verdict file drives every branch
# of the reading, host-independently, under the HOST fixture's controllers.
SDFAKE="$SCRATCH/sd-fake"; mkdir -p "$SDFAKE"
cp "$SDBIN/systemctl" "$SDFAKE/systemctl"
cat >"$SDFAKE/systemd-run" <<'EOF'
#!/bin/sh
# The wrapper's three arguments are the last three: started, verdict, command.
for _a; do _started=$_verdict; _verdict=$_cmd; _cmd=$_a; done
[ "$_cmd" = true ] && exit 0
: >"$_started"
[ -n "${FAKE_VERDICT+x}" ] && printf '%s\n' "$FAKE_VERDICT" >"$_verdict"
exit "${FAKE_STATUS:-0}"
EOF
chmod +x "$SDFAKE/systemctl" "$SDFAKE/systemd-run"
fake_dispatch() { t_exec env PATH="$SDFAKE:$PATH" AGENT_DISPATCH_HOST_ROOT="$HOST" AGENTS_CONFIG="$CFG_CG" "$@" sh "$DISPATCH" implementer --prompt 'x' --budget-tasks 300 --budget-memory 600; }
fake_dispatch FAKE_VERDICT='3 0 0'
expect_status 71 "pids.events max > 0 in the verdict is a TASK ceiling hit: 71"
expect_err_has "TASK ceiling"
fake_dispatch FAKE_VERDICT='0 5 0'
expect_status 71 "memory.events oom_kill > 0 in the verdict is a MEMORY ceiling hit: 71"
expect_err_has "MEMORY ceiling"
fake_dispatch FAKE_VERDICT='0 0 0' FAKE_STATUS=7
expect_status 7 "counters at zero pass the worker's own status through"
expect_err_lacks "hit its"
# The scope-tasks rung carries no memory ceiling, so an oom_kill there is not
# a verdict — the counter is not this rung's flag.
echo 'cpu pids' >"$CONTROLLERS"
fake_dispatch FAKE_VERDICT='0 5 0'
expect_status 0 "on the scope-tasks rung an oom_kill count is not a ceiling hit — the status passes through"
expect_err_lacks "MEMORY ceiling"
fake_dispatch FAKE_VERDICT='3 0 0'
expect_status 71 "…while a task ceiling hit on that rung is still 71"
echo 'cpu memory pids' >"$CONTROLLERS"
# Marker present, verdict missing or malformed: the wrapper did not survive to
# write it (a pressure kill by systemd-oomd takes the wrapper with the worker)
# — said, and the run's own status passes through.
fake_dispatch FAKE_STATUS=137
expect_status 137 "a missing verdict passes the run's own status through"
expect_err_has "verdict"
fake_dispatch FAKE_VERDICT='garbage' FAKE_STATUS=137
expect_status 137 "a malformed verdict passes the run's own status through"
expect_err_has "verdict"
# The wrapper writes `-` for a counter it could not read — no cgroup v2 path
# of its own, an events file it cannot open — and that is its own loud outcome,
# not a zero.
fake_dispatch FAKE_VERDICT='- - 0'
expect_status 0 "counters the wrapper could not read pass the run's own status through"
expect_err_has "could not be read"

# The OFF switch (ADR-0006 clause 4): --no-budget runs the worker unbounded,
# in the session's own cgroup, and says so on stderr on a REAL dispatch (not
# only the dry run — #208 lifted the note). A small --timeout keeps the leg
# bounded whatever the worker does.
TEST_CG=$(sed -n 's/^0:://p' /proc/self/cgroup)
AGENTS_CONFIG="$CFG_CG" dispatch implementer --prompt 'x' --no-budget --timeout 10
expect_status 0 "--no-budget runs the worker"
expect_err_has "no budget"
expect_out_has 'BUDGET=/' "…and exports no budget — an inner dispatch derives its own"
case "$T_OUT" in
*"CG=$TEST_CG"*) pass "--no-budget runs the worker in the session's own cgroup — no scope opened" ;;
*) fail "--no-budget opened a cgroup of its own: $(printf '%s' "$T_OUT" | grep CG=)" ;;
esac

# With no budget and no timeout the command template is eval'd in the
# dispatcher's OWN shell, as it was before the Budget moved into its library
# (#747): the template reads a variable the dispatcher holds and never
# exported. A worker run through the library, or a `sh -c`, would not see it.
CFG_PEEK="$SCRATCH/peek.config.sh"
cat >"$CFG_PEEK" <<'EOF'
AGENT_HARNESSES='peek'
AGENT_HARNESS_PEEK_CMD='echo "TIER-SEEN=${TIER:-unset}" {model_flag} < {prompt_file}'
AGENT_HARNESS_PEEK_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='peek:'
EOF
AGENTS_CONFIG="$CFG_PEEK" dispatch implementer --prompt 'x' --no-budget
expect_status 0 "--no-budget with no timeout runs the worker"
expect_out_has 'TIER-SEEN=implementer' "…in the dispatcher's own shell — its unexported variables reach the template"

# NESTING (ADR-0006 clause 7): a dispatch that finds the budget in its
# environment inherits it and OPENS NO SCOPE. A fake systemd-run on PATH records
# whether it was called; an inherited dispatch must never call it, and the
# worker runs in the caller's own cgroup.
SDREC="$SCRATCH/sd-record"; mkdir -p "$SDREC"
printf '#!/bin/sh\ntouch "%s"\nexit 0\n' "$SCRATCH/sd-was-called" >"$SDREC/systemd-run"
chmod +x "$SDREC/systemd-run"
rm -f "$SCRATCH/sd-was-called"
t_exec env PATH="$SDREC:$PATH" AGENTS_CONFIG="$CFG_CG" \
	AGENT_DISPATCH_BUDGET_TASKS=500 AGENT_DISPATCH_BUDGET_MEMORY_MIB=500 \
	sh "$DISPATCH" implementer --prompt 'x'
expect_status 0 "an inherited dispatch runs the worker"
expect_out_has 'BUDGET=500/500' "…and passes the inherited pair on unchanged"
[ -f "$SCRATCH/sd-was-called" ] &&
	fail "an inherited dispatch opened a scope — systemd-run was called" ||
	pass "an inherited dispatch opens no scope — systemd-run was never called"
case "$T_OUT" in
*"CG=$TEST_CG"*) pass "…and the inherited worker runs in the caller's own cgroup" ;;
*) fail "the inherited worker did not run in the caller's cgroup: $(printf '%s' "$T_OUT" | grep CG=)" ;;
esac

# The RLIMIT rung (ADR-0006 ladder rung 2): with no user service manager the
# ladder falls to rlimits in the worker's shell. NOSD — a systemctl that
# answers nothing — is how "no manager" is simulated. The task bound is applied
# as `ulimit -u/-p` and the memory bound as `ulimit -d` (KiB) — proven by a
# stub that reports its own limits, a builtin that never forks, so a large safe
# task value can be asserted without risking this uid's own fork ceiling. A
# ceiling hit is not observable on this rung, so there is no 71 to assert.
t_exec env PATH="$NOSD:$PATH" AGENTS_CONFIG="$CFG_CG" \
	sh "$DISPATCH" implementer --prompt 'x' --budget-tasks 5000 --budget-memory 128
expect_status 0 "the rlimit rung runs the worker"
expect_out_has 'BUDGET=5000/128' "…exporting the budget it applied"
expect_out_has "NPROC=5000" "…the task ceiling is applied as ulimit -u/-p in the worker's shell"
expect_out_has "DATA=131072" "…and the memory ceiling as ulimit -d (128 MiB = 131072 KiB)"
OWN_NPROC=$(ulimit -u 2>/dev/null || ulimit -p 2>/dev/null)
expect_out_has "DISPATCHER_NPROC=$OWN_NPROC" "…and the dispatcher's own shell keeps the limit it was given — the rung is the worker's, not the dispatcher's"
t_exec env PATH="$NOSD:$PATH" AGENTS_CONFIG="$CFG_CG" \
	sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_out_has "rlimits" "…and a dry run with no user service manager names the rlimit rung"
expect_out_has "best-effort via rlimits" "…and says the rung is best-effort"
# The limits land in the WORKER's shell, on both spawn paths, and die with it
# (#208 acceptance line 4: "the task case still holds"). A fork loop under a
# task ceiling just above what this uid already runs is refused inside the
# worker's own shell — RLIMIT_NPROC counts every task of the uid, so the
# ceiling is the uid's thread count plus a margin, and the loop's own forks
# are what cross it. The dispatcher, in the shell that ran the limit-free
# dispatch, still forks: its cleanup trap removes the scratch, and a command
# in the calling shell right after succeeds. The status passes through (clause
# 6: nothing is observed on this rung), never 71 — and it is the shell's own
# verdict on its refused forks, which differs by shell: dash stops at the
# first and exits 2, bash retries, aborts and exits 254. The leg holds the
# status to "the worker's own" — not 71, not 124, and no refusal of the
# dispatcher's own (those say `x dispatch:`) — rather than to a number.
RLFORK="$SCRATCH/rl-forker"
cat >"$RLFORK" <<'EOF'
#!/bin/sh
cat >/dev/null
echo "rl-forker begins"
i=0
while [ $i -lt 60 ]; do
	sleep 1 &
	i=$((i + 1))
done
echo "rl-forker finished its loop"
EOF
chmod +x "$RLFORK"
CFG_RLFORK="$SCRATCH/rl-forker.config.sh"
cat >"$CFG_RLFORK" <<EOF
AGENT_HARNESSES='rf'
AGENT_HARNESS_RF_CMD='$RLFORK {model_flag} < {prompt_file}'
AGENT_HARNESS_RF_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='rf:'
EOF
UID_TASKS=$(t_uid_tasks)
RL_TMP="$SCRATCH/rl-tmp"; mkdir -p "$RL_TMP"
t_exec env PATH="$NOSD:$PATH" AGENTS_CONFIG="$CFG_RLFORK" TMPDIR="$RL_TMP" \
	sh "$DISPATCH" implementer --prompt 'run away' --budget-tasks $((UID_TASKS + 40)) --budget-memory 512
case "$T_STATUS/$T_ERR" in
71/* | 124/* | *"x dispatch:"*) fail "a task runaway on the rlimit rung should pass the worker's own status through, got $T_STATUS"; printf "%s\n" "$T_OUT" | sed "s/^/        > /"; printf "%s\n" "$T_ERR" | sed "s/^/        | /" ;;
*) pass "a task runaway on the rlimit rung passes the worker's own status through ($T_STATUS) — not 71" ;;
esac
expect_err_has "fork"
expect_out_has "rl-forker begins" "…the worker ran, its forks refused inside its own shell"
if sh -c 'exit 0'; then
	pass "a command in the calling shell right after the runaway still forks"
else
	fail "the calling shell could not fork after the rlimit-rung runaway"
fi
[ -z "$(ls "$RL_TMP")" ] &&
	pass "…and the dispatcher's own shell still forked its cleanup — no scratch left behind" ||
	fail "the dispatcher could not fork its cleanup — the limit landed in its own shell: $(ls "$RL_TMP")"
# The timed path runs the string under sh, whatever shell runs the dispatcher;
# the flag is chosen where the ulimit runs, so dash and bash both apply it.
t_exec env PATH="$NOSD:$PATH" AGENTS_CONFIG="$CFG_CG" \
	sh "$DISPATCH" implementer --prompt 'x' --budget-tasks 5000 --budget-memory 128 --timeout 10
expect_status 0 "the rlimit rung under --timeout runs the worker"
expect_out_has "NPROC=5000" "…and applies the task ceiling under the shell that runs the string"
expect_out_has "DATA=131072" "…and the memory ceiling"
expect_out_has "DISPATCHER_NPROC=$OWN_NPROC" "…while the dispatcher's own limit is untouched"

AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG

# ---------------------------------------------------------------------------
banner "Every shell an operator might run this under"
# ---------------------------------------------------------------------------
# The file claims three-shell portability in a comment; a comment is not a
# check. sh on this machine may BE bash, so naming them separately is the point.
SHELLS='sh bash zsh'
AGENTS_CONFIG="$CFG"
export AGENTS_CONFIG
for shell_bin in $SHELLS; do
	command -v "$shell_bin" >/dev/null 2>&1 || {
		pass "$shell_bin is not installed — skipped, and says so"
		continue
	}
	"$shell_bin" -n "$DISPATCH" 2>/dev/null &&
		pass "$shell_bin parses agent-dispatch.sh" ||
		fail "$shell_bin cannot parse agent-dispatch.sh"
	s_out=$("$shell_bin" "$DISPATCH" implementer --prompt 'shell check' 2>/dev/null)
	case "$s_out" in
	*"shell check"*) pass "$shell_bin dispatches, and the prompt arrives" ;;
	*) fail "$shell_bin dispatched wrongly: $s_out" ;;
	esac
	# The stdin rule, per shell: a worker with no redirect in its template
	# reads nothing from a pipe the dispatcher was given.
	s_out=$(printf hello | env AGENTS_CONFIG="$CFG_STDIN_NORED" "$shell_bin" "$DISPATCH" implementer --prompt 'x' 2>/dev/null)
	case "$s_out" in
	*"STDIN-BYTES=0"*) pass "$shell_bin gives the worker nothing from the dispatcher's stdin" ;;
	*) fail "$shell_bin let the worker read the dispatcher's stdin: $s_out" ;;
	esac
	# The case every consumer in the field is in.
	s_out=$("$shell_bin" "$DISPATCH" planner --prompt 'x' 2>/dev/null)
	s_st=$?
	{ [ "$s_st" = 3 ] && [ "$s_out" = "model-for-planning" ]; } &&
		pass "$shell_bin exits 3 with the model id for an unconfigured tier" ||
		fail "$shell_bin gave status $s_st, stdout '$s_out'"
	# The depth arithmetic, per shell — the one construct here with a known
	# shell divergence — and, separately, the refusal, which fires before
	# the arithmetic is reached.
	s_out=$(AGENTS_CONFIG="$CFG_DEPTH" AGENT_DISPATCH_DEPTH=2 "$shell_bin" "$DISPATCH" implementer --prompt 'x' 2>/dev/null)
	[ "$s_out" = "worker at depth 3" ] &&
		pass "$shell_bin spawns the worker one deeper than its dispatch" ||
		fail "$shell_bin spawned the worker at '$s_out'"
	s_out=$(AGENT_DISPATCH_DEPTH=4 "$shell_bin" "$DISPATCH" implementer --prompt 'x' 2>/dev/null)
	s_st=$?
	{ [ "$s_st" = 4 ] && [ -z "$s_out" ]; } &&
		pass "$shell_bin refuses a dispatch past the maximum depth with exit 4 and no worker" ||
		fail "$shell_bin gave status $s_st past the maximum depth, stdout '$s_out'"
done

# ---------------------------------------------------------------------------
banner "An unreachable crossing is the OTHER side's failure, and says so (#245)"
# ---------------------------------------------------------------------------
# Exit 2 meant "you asked for something wrong" AND "the agent harness this
# tier names is not installed here" — two different people's problems under
# one number, so a caller could not tell a typo from a vendor it cannot
# reach. The second is now 69 (EX_UNAVAILABLE, the same sysexits vocabulary
# 71 already borrows), and stdout carries the model the tier maps to, so a
# caller that cannot cross can still spawn SOMETHING deliberately rather
# than reporting a review that never happened.
UNREACH="$SCRATCH/unreachable.config.sh"
cat >"$UNREACH" <<'UNREACH_CFG'
AGENT_HARNESSES='ghost'
AGENT_HARNESS_GHOST_CMD='definitely-not-installed-anywhere {model_flag} < {prompt_file}'
AGENT_HARNESS_GHOST_MODEL_FLAG='--model {model}'
AGENT_TIER_REVIEWER='ghost:model-for-reviewing'
AGENT_TIER_PLANNER='model-for-planning'
UNREACH_CFG
t_exec env AGENTS_CONFIG="$UNREACH" sh "$DISPATCH" reviewer --prompt 'x'
[ "$T_STATUS" = 69 ] &&
	pass "a tier whose agent harness is not on PATH exits 69, not the usage error 2" ||
	fail "an unreachable crossing exited $T_STATUS"
expect_out_is "model-for-reviewing" "…and stdout carries the model, so the caller can spawn it itself"
# REACHABILITY IS JUDGED BEFORE THE BUDGET, and the order is a decision: a
# crossing nobody can reach is not made reachable by a budget, so an operator
# with a bad budget value should still hear that the vendor is missing. Moving
# the check below the derivation passes every other case in this file.
t_exec env AGENTS_CONFIG="$UNREACH" AGENT_BUDGET_TASKS_PERCENT=500 sh "$DISPATCH" reviewer --prompt 'x'
[ "$T_STATUS" = 69 ] &&
	pass "an unreachable crossing is reported even when the budget policy is unusable" ||
	fail "a bad budget value hid the unreachable crossing — exited $T_STATUS"
# A tier that maps only an agent harness has no model to print, and prints
# NOTHING rather than a blank line — the same "empty means inherit" as exit 3.
NOMODEL="$SCRATCH/nomodel.config.sh"
cat >"$NOMODEL" <<'NOMODEL_CFG'
AGENT_HARNESSES='ghost'
AGENT_HARNESS_GHOST_CMD='definitely-not-installed-anywhere {model_flag} < {prompt_file}'
AGENT_HARNESS_GHOST_MODEL_FLAG='--model {model}'
AGENT_TIER_REVIEWER='ghost:'
NOMODEL_CFG
t_exec env AGENTS_CONFIG="$NOMODEL" sh "$DISPATCH" reviewer --prompt 'x'
[ "$T_STATUS" = 69 ] && [ -z "$T_OUT" ] &&
	pass "a crossing that maps no model exits 69 and prints nothing, not a blank line" ||
	fail "a no-model crossing gave status $T_STATUS, stdout '$T_OUT'"
# The DOMAIN's model, when one is asked for — not the plain tier's.
DOMCFG="$SCRATCH/unreach-domain.config.sh"
cat >"$DOMCFG" <<'DOM_CFG'
AGENT_HARNESSES='ghost'
AGENT_HARNESS_GHOST_CMD='definitely-not-installed-anywhere {model_flag} < {prompt_file}'
AGENT_HARNESS_GHOST_MODEL_FLAG='--model {model}'
AGENT_TIER_REVIEWER='ghost:model-for-reviewing'
AGENT_TIER_REVIEWER_DEEP='ghost:model-for-deep-review'
DOM_CFG
t_exec env AGENTS_CONFIG="$DOMCFG" sh "$DISPATCH" reviewer deep --prompt 'x'
[ "$T_STATUS" = 69 ] && [ "$T_OUT" = model-for-deep-review ] &&
	pass "the model printed on 69 is the one the tier AND domain resolve to" ||
	fail "a domain crossing gave status $T_STATUS, stdout '$T_OUT'"
# A tier that names NO agent harness is untouched: exit 3 is a working state,
# not a failure, and 69 must not swallow it.
t_exec env AGENTS_CONFIG="$UNREACH" sh "$DISPATCH" planner --prompt 'x'
[ "$T_STATUS" = 3 ] && pass "a tier with no agent harness still exits 3 — nothing to be unreachable" ||
	fail "a local tier exited $T_STATUS"
# A dry run reports the same verdict without spawning, so an operator can ask
# whether a crossing is reachable before committing a prompt to it.
t_exec env AGENTS_CONFIG="$UNREACH" sh "$DISPATCH" reviewer --prompt 'x' --dry-run
[ "$T_STATUS" = 69 ] && pass "--dry-run reports the unreachable crossing too, with the same status" ||
	fail "--dry-run on an unreachable crossing exited $T_STATUS"

# ---------------------------------------------------------------------------
banner "Every spawn is recorded — the pair, the join, and the outcomes (#249)"
# ---------------------------------------------------------------------------
# The dispatcher already knows what the trace wants to know: the tier, the task
# domain, the agent harness, the model, the depth, the prompt it assembled and
# how the worker ended. PRD #237 and ADR-0008 make that a `spawn` event and a
# `spawn.end` that pairs with it, and the worker is handed a run of its own so
# a cross-harness worker's emits join this dispatch's trail without knowing
# anything about run stacks.
#
# The trace directory is passed PER LEG in the environment, never from a policy
# file: the trace script's own TRACE_DIR override is the seam for exactly this,
# and a suite that wrote into the repo's own trace would read another session's
# events as its own. Every leg gets an empty directory, so a count is a claim.
TRACE="$KIT/scripts/trace.sh"
tr_new() { rm -rf "$1" && mkdir -p "$1"; }
tr_all() { cat "$1"/events/*.jsonl 2>/dev/null || :; }
# The spawn pair is what most legs number; the worker's own run — the
# run.start its `begin --detached` writes and the run.end its `end <run>`
# closes it with (#746) — is counted apart, by tr_assert_runs.
tr_pair() { tr_all "$1" | grep '"kind":"spawn' || :; }
tr_count() { tr_pair "$1" | grep -c . || :; }
tr_nth() { tr_pair "$1" | sed -n "$2p"; }
# tr_event_has <dir> <n> <needle> <label>
tr_event_has() {
	case $(tr_nth "$1" "$2") in
	*"$3"*) pass "$4" ;;
	*)
		fail "$4 — event $2 reads: $(tr_nth "$1" "$2")"
		tr_all "$1" | sed 's/^/        > /'
		;;
	esac
}
# tr_assert_runs <dir> <n> <label> — how many run.start and run.end events.
tr_assert_runs() {
	_tr_n=$(tr_all "$1" | grep -c '"kind":"run\.' || :)
	if [ "$_tr_n" = "$2" ]; then
		pass "$3"
	else
		fail "$3 — $_tr_n run events, not $2"
		tr_all "$1" | sed 's/^/        > /'
	fi
}
# tr_assert_count <dir> <n> <label> — how many spawn and spawn.end events.
tr_assert_count() {
	if [ "$(tr_count "$1")" = "$2" ]; then
		pass "$3"
	else
		fail "$3 — $(tr_count "$1") events, not $2"
		tr_all "$1" | sed 's/^/        > /'
	fi
}

TR_STUB="$SCRATCH/traced-worker"
cat >"$TR_STUB" <<'EOF'
#!/bin/sh
cat >/dev/null
echo "worker TRACE_RUN=${TRACE_RUN-unset}"
echo "worker TRACE_PARENT=${TRACE_PARENT-unset}"
echo "worker TRACE_SESSION=${TRACE_SESSION-unset}"
[ -z "${TR_WORKER_RUNS:-}" ] || TRACE_QUIET=1 sh "$TR_WORKER_RUNS" runs | sed 's/^/worker runs: /'
exit "${TR_WORKER_EXIT:-0}"
EOF
chmod +x "$TR_STUB"
CFG_TR="$SCRATCH/traced.config.sh"
cat >"$CFG_TR" <<EOF
AGENT_HARNESSES='tr'
AGENT_HARNESS_TR_CMD='$TR_STUB {model_flag} < {prompt_file}'
AGENT_HARNESS_TR_MODEL_FLAG='--model {model}'
AGENT_TIER_IMPLEMENTER='tr:model-for-implementing'
AGENT_TIER_IMPLEMENTER_CONTENT='tr:model-for-prose'
AGENT_TIER_PLANNER='model-for-planning'
EOF

# --- the pair, on a dispatch that worked ------------------------------------
TR_OK="$SCRATCH/trace-ok"
tr_new "$TR_OK"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_OK" \
	TRACE_SESSION=sess-of-the-session TRACE_RUN=run-of-the-skill \
	sh "$DISPATCH" implementer content --prompt 'Trace this dispatch.'
expect_status 0 "a traced dispatch still dispatches"
tr_assert_count "$TR_OK" 2 "one spawn and one spawn.end"
tr_assert_runs "$TR_OK" 2 "…and the worker's run, begun and ended around them"
[ "$(tr_all "$TR_OK" | grep -c .)" = 4 ] && pass "…and nothing else" ||
	fail "a traced dispatch wrote $(tr_all "$TR_OK" | grep -c .) events, not 4"
tr_event_has "$TR_OK" 1 '"kind":"spawn"' "the first event is the spawn"
tr_event_has "$TR_OK" 2 '"kind":"spawn.end"' "the second is the spawn.end that pairs with it"
tr_event_has "$TR_OK" 1 '"tier":"implementer"' "the spawn records the tier it was asked for"
tr_event_has "$TR_OK" 1 '"domain":"content"' "…the task domain, when one was given"
tr_event_has "$TR_OK" 1 '"harness":"tr"' "…the agent harness it crossed to"
tr_event_has "$TR_OK" 1 '"model":"model-for-prose"' "…and the model the resolver actually answered with"
tr_event_has "$TR_OK" 1 '"run":"run-of-the-skill"' "the spawn belongs to the DISPATCHING run"
tr_event_has "$TR_OK" 1 '"session":"sess-of-the-session"' "…and to the session it was dispatched from"
tr_event_has "$TR_OK" 1 '"outcome":"dispatched"' "the spawn says the dispatch was made"
tr_event_has "$TR_OK" 1 '"depth":"1"' "…at the depth it ran at"
# The size is of the prompt the dispatcher ASSEMBLED, not of what the caller
# typed: a template's editor header is stripped and its markers are filled
# before the worker ever sees it, and the bytes that crossed are the fact.
TR_BYTES=$(printf 'Trace this dispatch.\n' | wc -c | tr -d ' ')
tr_event_has "$TR_OK" 1 "\"prompt_bytes\":\"$TR_BYTES\"" "…with the size of the prompt it assembled"
tr_event_has "$TR_OK" 2 '"outcome":"ok"' "exit 0 is the outcome ok"
tr_event_has "$TR_OK" 2 '"exit":"0"' "…with the status recorded beside it"
# THE PAIR MUST NOT COME APART. The worker's run is exported into this process
# for the spawn to reach it, so an emit that did not restore the dispatcher's
# own identity would write the END under the WORKER's run — leaving two events
# that share a subject and belong to different runs. Both halves are asserted,
# because a mutant with the restore removed satisfies every other assertion on
# this event (H-4, review of PR #290).
tr_event_has "$TR_OK" 2 '"run":"run-of-the-skill"' "…and to the dispatching run, not to the worker's own"
case $(tr_nth "$TR_OK" 2) in
*'"parent":"run-of-the-skill"'*) fail "the spawn.end was written under the worker's run, with the dispatching run as its parent" ;;
*) pass "…so the dispatching run is the end's run and never its parent" ;;
esac

# THE JOIN. The worker is handed a run of its own and this dispatch's run as
# its parent, so the lines it emits inside another agent harness sit under the
# same run id the pair names as its subject — which is what makes
# `show run:<id>` the whole story of one spawn.
WORKER_RUN=$(printf '%s\n' "$T_OUT" | sed -n 's/^worker TRACE_RUN=//p')
case $WORKER_RUN in
'' | unset) fail "the worker was not handed a run of its own: $T_OUT" ;;
run-of-the-skill) fail "the worker was handed the DISPATCHING run, not a fresh one" ;;
*) pass "the worker sees a fresh TRACE_RUN of its own ($WORKER_RUN)" ;;
esac
printf '%s\n' "$T_OUT" | grep -q '^worker TRACE_PARENT=run-of-the-skill$' &&
	pass "…and TRACE_PARENT naming the dispatching run" ||
	fail "the worker's TRACE_PARENT is not the dispatching run: $T_OUT"
printf '%s\n' "$T_OUT" | grep -q '^worker TRACE_SESSION=sess-of-the-session$' &&
	pass "…and the session it was dispatched from" ||
	fail "the worker lost the session: $T_OUT"
tr_event_has "$TR_OK" 1 "\"subject\":\"run:$WORKER_RUN\"" "the spawn's subject is the run the worker was given"
tr_event_has "$TR_OK" 2 "\"subject\":\"run:$WORKER_RUN\"" "…and so is the spawn.end's"
t_exec env TRACE_DIR="$TR_OK" sh "$TRACE" show "run:$WORKER_RUN"
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 4 ] &&
	pass "show run:<the worker's run> prints the pair inside the run's start and end — the operator's one command" ||
	fail "show found $(printf '%s\n' "$T_OUT" | grep -c .) lines for run:$WORKER_RUN"

# runtime/R1.
# THE WORKER'S RUN HAS THE SHAPE THE TRACE MINTS (#743). The trace's ids are a
# UTC timestamp, a pid and eight hex characters, and every reader that checks a
# run id — the skill dispatcher's Trace-Run line among them — checks that
# shape. A worker run minted with the scratch directory's six-character mktemp
# suffix in the last place failed it, so a skill dispatch inside the worker
# dropped its Trace-Run and Trace-Spawn lines in silence.
# The worker's run is now the trace's own — `begin --detached` mints it — so
# the shape is the trace's to judge: `id --check`, never a copy of it here.
expect_exit 0 "the worker's run takes the trace's id shape" -- sh "$TRACE" id --check "$WORKER_RUN"

# THE WORKER'S RUN IS A RUN OF THE TRACE'S (#746): opened with `begin
# --detached`, its parent the dispatching run, closed with `end <run>` at the
# dispatcher's way out — so it is in `runs` while the worker works, and gone
# after.
_tr_start=$(tr_all "$TR_OK" | grep '"kind":"run.start"')
case $_tr_start in
*"\"run\":\"$WORKER_RUN\",\"parent\":\"run-of-the-skill\""*) pass "the worker's run.start names its run and the dispatching run as parent" ;;
*) fail "the worker's run.start reads: $_tr_start" ;;
esac
case $(tr_all "$TR_OK" | sed -n '$p') in
*'"kind":"run.end"'*"\"run\":\"$WORKER_RUN\""*'"outcome":"ok"'*) pass "…and its run.end is the last event, outcome ok" ;;
*) fail "the last event is not the worker's run.end: $(tr_all "$TR_OK" | sed -n '$p')" ;;
esac
TR_LIVE="$SCRATCH/trace-live"
tr_new "$TR_LIVE"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_LIVE" TRACE_RUN=run-of-the-skill \
	TR_WORKER_RUNS="$TRACE" sh "$DISPATCH" implementer --prompt 'x'
_tr_live_run=$(printf '%s\n' "$T_OUT" | sed -n 's/^worker TRACE_RUN=//p')
expect_out_has "worker runs: $_tr_live_run detached live" "while the worker works, runs lists its run, detached and live"
t_exec env TRACE_DIR="$TR_LIVE" sh "$TRACE" runs
expect_resolved "" "…and once the dispatch is over, runs lists nothing"
TR_LIVE_FAIL="$SCRATCH/trace-live-fail"
tr_new "$TR_LIVE_FAIL"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_LIVE_FAIL" TR_WORKER_EXIT=7 sh "$DISPATCH" implementer --prompt 'x'
case $(tr_all "$TR_LIVE_FAIL" | sed -n '$p') in
*'"kind":"run.end"'*'"outcome":"stopped"'*) pass "a worker that failed ends its run stopped" ;;
*) fail "a failed worker's last event: $(tr_all "$TR_LIVE_FAIL" | sed -n '$p')" ;;
esac
t_exec env TRACE_DIR="$TR_LIVE_FAIL" sh "$TRACE" runs
expect_resolved "" "…and leaves no run open behind it"
# tests/skill-phase.test.sh 4d holds what the shape is for: a skill dispatch
# inside a worker keeps both lines.

# A STALE PARENT IS WORSE THAN NONE. This process's own TRACE_PARENT was set by
# whoever dispatched IT, and passing it on would name the worker's grandparent
# as its parent. So the worker's is always set explicitly — to the empty string
# when this dispatch belongs to no run, which the trace script reads as "no
# parent" rather than as "ask the local run stack".
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_OK" TRACE_PARENT=run-of-the-grandparent \
	sh "$DISPATCH" implementer --prompt 'x'
printf '%s\n' "$T_OUT" | grep -q '^worker TRACE_PARENT=$' &&
	pass "a dispatch with no run of its own hands the worker an empty parent, not its own" ||
	fail "the worker inherited a parent from the dispatcher's own: $T_OUT"

# --- the other outcomes -----------------------------------------------------
TR_FAIL="$SCRATCH/trace-fail"
tr_new "$TR_FAIL"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_FAIL" TR_WORKER_EXIT=7 \
	sh "$DISPATCH" implementer --prompt 'x'
expect_status 7 "a worker's own status still passes through untouched"
tr_event_has "$TR_FAIL" 2 '"outcome":"fail"' "…and any status but the ones with a name of their own is fail"
tr_event_has "$TR_FAIL" 2 '"exit":"7"' "…with the status itself recorded, so fail is never a dead end"

# A STATUS IS NOT A VERDICT. A worker may exit 124 or 71 of its own accord — a
# nested dispatch passing its own timeout through is the everyday case — and
# this dispatcher observed no timeout and no ceiling. The named outcomes belong
# to what it OBSERVED, never to a number it was handed (H-2, review of PR #290;
# the same lesson this file records at its own watchdog).
for _tr_st in 124 71 69; do
	tr_new "$TR_FAIL"
	t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_FAIL" TR_WORKER_EXIT="$_tr_st" \
		sh "$DISPATCH" implementer --prompt 'x'
	expect_status "$_tr_st" "a worker that exits $_tr_st on its own still passes it through"
	tr_event_has "$TR_FAIL" 2 '"outcome":"fail"' "…and is recorded as fail, not as the dispatcher's own verdict"
	tr_event_has "$TR_FAIL" 2 "\"exit\":\"$_tr_st\"" "…with $_tr_st itself recorded"
done

TR_SLOW="$SCRATCH/trace-slow"
tr_new "$TR_SLOW"
TR_SLEEPER="$SCRATCH/traced-sleeper"
TR_STARTED="$SCRATCH/traced-sleeper.started"
cat >"$TR_SLEEPER" <<EOF
#!/bin/sh
cat >/dev/null
: >"$TR_STARTED"
sleep 30
EOF
chmod +x "$TR_SLEEPER"
CFG_TR_SLOW="$SCRATCH/traced-slow.config.sh"
cat >"$CFG_TR_SLOW" <<EOF
AGENT_HARNESSES='trs'
AGENT_HARNESS_TRS_CMD='$TR_SLEEPER {model_flag} < {prompt_file}'
AGENT_HARNESS_TRS_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='trs:'
EOF
t_exec env AGENTS_CONFIG="$CFG_TR_SLOW" TRACE_DIR="$TR_SLOW" \
	sh "$DISPATCH" implementer --prompt 'x' --timeout 2
expect_status 124 "a worker killed past its timeout still exits 124"
tr_event_has "$TR_SLOW" 2 '"outcome":"timeout"' "…and the timeout is an outcome of its own, not a fail"
tr_event_has "$TR_SLOW" 2 '"exit":"124"' "…with 124 recorded"

# A DISPATCHER TAKEN DOWN BY A SIGNAL is a terminal site too, and the timed
# path's own trap is what closes the pair — without it an interrupted spawn
# would read later as one that never ended. The worker here outlives nothing:
# the trap takes its tree down first, which is what the leg above already
# asserts about the watchdog's kill.
TR_TERM="$SCRATCH/trace-signalled"
tr_new "$TR_TERM"
rm -f "$TR_STARTED"
# Wait for the WORKER to say it is running, rather than for a fixed two
# seconds. The timed path installs its traps and then spawns, so the worker's
# own marker is the one anchor that cannot precede them; a signal that
# arrives earlier is the global trap's, which the gap leg after this one holds
# (L-4, review of PR #290; #465). No marker is a fail, never a TERM.
if bait_term -e "$TR_STARTED" env AGENTS_CONFIG="$CFG_TR_SLOW" TRACE_DIR="$TR_TERM" \
	sh "$DISPATCH" implementer --prompt 'x' --timeout 30; then
	[ "$bt_status" = 143 ] &&
		pass "a dispatcher sent TERM mid-run still exits 143" ||
		fail "a signalled dispatcher exited $bt_status"
	tr_event_has "$TR_TERM" 2 '"kind":"spawn.end"' "…and the pair is closed from the trap, not left open"
	tr_event_has "$TR_TERM" 2 '"exit":"143"' "…with the signal's own status recorded"
else
	fail "the traced worker never said it started in 30s — nothing to TERM"
fi

# The same close from the GLOBAL trap: a TERM in the gap before the timed
# path's trap — past the spawn, before the worker — still writes the end, with
# 143, rather than leaving the pair open (#465). The gap bait is the one the
# signal legs above planted; its marker, not the clock, places the TERM.
TR_GAP="$SCRATCH/trace-gap"
tr_new "$TR_GAP"
rm -f "$GAP_MARK"
if bait_term -e "$GAP_MARK" env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_GAP" \
	sh "$GAP_DIR/agent-dispatch.sh" implementer --prompt 'x' --timeout 30; then
	# The two assertions that name the fix are the 143s: before #465 the
	# global trap swallowed the TERM and the dispatch ran on to an end of
	# some later status, so a closed pair alone proves nothing about it
	# (L-7, review of PR #488).
	[ "$bt_status" = 143 ] &&
		pass "a traced dispatcher sent TERM in the gap is ended by it: exit 143" ||
		fail "a traced dispatcher sent TERM in the gap exited $bt_status, not 143"
	tr_assert_count "$TR_GAP" 2 "…its spawn and one end, no more"
	tr_assert_runs "$TR_GAP" 2 "…and the worker's run is closed by the same way out"
	tr_event_has "$TR_GAP" 2 '"kind":"spawn.end"' "…the second being the spawn.end that closes the pair"
	tr_event_has "$TR_GAP" 2 '"exit":"143"' "…and the end records the signal's 143, not a later failure's status"
	# No worker ever started, so no rung ran one; the signal that ended the
	# dispatch is a field of its own (L-4, review of PR #488).
	tr_event_has "$TR_GAP" 2 '"signal":"TERM"' "…and names the signal"
	case $(tr_nth "$TR_GAP" 2) in
	*'"rung"'*) fail "…an end before any worker started names a rung: $(tr_nth "$TR_GAP" 2)" ;;
	*) pass "…and names no rung, since no worker started" ;;
	esac
else
	fail "the traced gap bait never wrote its marker in 30s — nothing to TERM"
fi

# The UNTIMED path has no trap of its own: a signal there is the global
# trap's, deferred until the worker this shell is waiting on finishes, and it
# still ends the dispatch with the signal's status — 143, never the worker's
# own — and closes the pair with it (#465; H-1, review of PR #488). The worker
# says it started, then runs two seconds and exits 5, so a dispatcher that
# passed its worker's status through would read 5 here.
TR_BRIEF="$SCRATCH/traced-brief"
cat >"$TR_BRIEF" <<EOF
#!/bin/sh
cat >/dev/null
: >"$TR_STARTED"
sleep 2
exit 5
EOF
chmod +x "$TR_BRIEF"
CFG_TR_BRIEF="$SCRATCH/traced-brief.config.sh"
cat >"$CFG_TR_BRIEF" <<EOF
AGENT_HARNESSES='trb'
AGENT_HARNESS_TRB_CMD='$TR_BRIEF {model_flag} < {prompt_file}'
AGENT_HARNESS_TRB_MODEL_FLAG=''
AGENT_TIER_IMPLEMENTER='trb:'
EOF
TR_UNTIMED="$SCRATCH/trace-untimed-term"
tr_new "$TR_UNTIMED"
rm -f "$TR_STARTED"
if bait_term -e "$TR_STARTED" env AGENTS_CONFIG="$CFG_TR_BRIEF" TRACE_DIR="$TR_UNTIMED" \
	sh "$DISPATCH" implementer --prompt 'x'; then
	[ "$bt_status" = 143 ] &&
		pass "an untimed dispatcher sent TERM mid-run exits 143 once its worker is done, not the worker's 5" ||
		fail "an untimed dispatcher sent TERM mid-run exited $bt_status"
	tr_assert_count "$TR_UNTIMED" 2 "…and its spawn is a pair"
	tr_assert_runs "$TR_UNTIMED" 2 "…and the worker's run is closed"
	tr_event_has "$TR_UNTIMED" 2 '"exit":"143"' "…closed with the signal's own status"
else
	fail "the untimed worker never said it started in 30s — nothing to TERM"
fi

# A signal BEFORE THE SPAWN IS ON DISK leaves no pair to close: the dispatch
# ends 143 and writes nothing at all — an end that paired with no spawn would
# be an event nobody can take back (ADR-0008: the record is append-only; H-2
# and L-2, review of PR #488). The bait holds it once the worker's run is
# begun, the last moment before the spawn is written. Run a second time with _SPAWNED=1 in the environment:
# the flag is the dispatcher's own, never a caller's (L-1).
PRE_DIR="$SCRATCH/pre-spawn"
PRE_MARK="$SCRATCH/pre-spawn.entered"
bait_trace "$PRE_DIR" "$PRE_MARK" begin
for _pre_env in '' _SPAWNED=1; do
	_pre_label=${_pre_env:+" (with $_pre_env in the environment)"}
	TR_PRE="$SCRATCH/trace-pre-spawn"
	tr_new "$TR_PRE"
	rm -f "$PRE_MARK"
	if bait_term -e "$PRE_MARK" env $_pre_env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_PRE" \
		sh "$PRE_DIR/agent-dispatch.sh" implementer --prompt 'x'; then
		[ "$bt_status" = 143 ] &&
			pass "a TERM before the spawn is written exits 143$_pre_label" ||
			fail "a TERM before the spawn is written exited $bt_status$_pre_label"
		tr_assert_count "$TR_PRE" 0 "…and leaves no spawn event, so nothing unpaired$_pre_label"
		# The worker's run is begun just before the spawn is written; a
		# signal between the two still ends it (#746), never leaves it open.
		tr_assert_runs "$TR_PRE" 2 "…and the worker's run it had begun is ended, not left open$_pre_label"
	else
		fail "the pre-spawn bait never wrote its marker in 30s — nothing to TERM$_pre_label"
	fi
done

# A Ctrl-C reaches the whole process group, the trace's writer with it: a
# spawn the signal kept off the disk gets no end either (T-125).
GRP_DIR="$SCRATCH/group-signal"
bait_trace "$GRP_DIR" /dev/null none
cat >"$GRP_DIR/trace.sh" <<BAIT
#!/bin/sh
case "\$*" in "emit kind=spawn "*) kill -TERM "\$PPID"; kill -KILL "\$\$" ;; esac
exec sh "$KIT/scripts/trace.sh" "\$@"
BAIT
TR_GRP="$SCRATCH/trace-group-signal"
tr_new "$TR_GRP"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_GRP" sh "$GRP_DIR/agent-dispatch.sh" implementer --prompt 'x'
expect_status 143 "a TERM that also kills the spawn's writer exits 143"
tr_assert_count "$TR_GRP" 0 "…and writes no end for a spawn that is not there"
tr_assert_runs "$TR_GRP" 2 "…and the worker's run is ended"

# A signal AFTER THE PAIR CLOSED writes no second end. The bait holds the
# dispatcher removing its scratch, past the end of a worker that exited 5, and the
# TERM lands there: one spawn, one end, and the end still the worker's own
# (L-3, review of PR #488). Run untimed and timed: the timed path's traps
# outlive its worker, so they are held to the same flag (M-1 of the local
# review of PR #488).
POST_DIR="$SCRATCH/post-end"
POST_MARK="$SCRATCH/post-end.entered"
bait_tool "$POST_DIR" "$POST_MARK" rm
for _post_timeout in '' 30; do
	_post_label=${_post_timeout:+" (timed)"}
	TR_POST="$SCRATCH/trace-post-end"
	tr_new "$TR_POST"
	rm -f "$POST_MARK"
	if bait_term -e "$POST_MARK" env PATH="$POST_DIR:$PATH" AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_POST" TR_WORKER_EXIT=5 \
		sh "$DISPATCH" implementer --prompt 'x' ${_post_timeout:+--timeout "$_post_timeout"}; then
		[ "$bt_status" = 143 ] &&
			pass "a TERM after the pair closed still ends the dispatch 143$_post_label" ||
			fail "a TERM after the pair closed exited $bt_status, not 143 — did the handler run?$_post_label"
		tr_assert_count "$TR_POST" 2 "a TERM after the pair closed writes no second end$_post_label"
		tr_assert_runs "$TR_POST" 2 "…and no second run.end either$_post_label"
		tr_event_has "$TR_POST" 2 '"exit":"5"' "…and the one end is still the worker's own$_post_label"
	else
		fail "the post-end bait never wrote its marker in 30s — nothing to TERM$_post_label"
	fi
done

# THE UNREACHABLE CROSSING (#263's own review was this case). A vendor whose
# account has hit its usage limit, or one not installed here, is not a fail:
# the caller's fallback — a review on its own model family — is a decision the
# trace has to show rather than hide, so exit 69 has an outcome of its own.
TR_69="$SCRATCH/trace-unreachable"
tr_new "$TR_69"
t_exec env AGENTS_CONFIG="$UNREACH" TRACE_DIR="$TR_69" sh "$DISPATCH" reviewer --prompt 'x'
expect_status 69 "an unreachable crossing still exits 69"
expect_out_is "model-for-reviewing" "…and its stdout is still the model alone — no trace output on it"
tr_assert_count "$TR_69" 2 "a crossing nobody could make is still a pair, not a silence"
tr_assert_runs "$TR_69" 2 "…under a worker run begun and ended like any other"
tr_event_has "$TR_69" 2 '"outcome":"unreachable"' "…and its outcome is unreachable, distinct from fail"
tr_event_has "$TR_69" 2 '"exit":"69"' "…with 69 recorded"

# NO HALF PAIRS. Deriving the budget can end the dispatch on its own — half an
# inherited budget is a usage error — and the spawn must not already be on disk
# when it does, because an append-only record has no way to close a pair
# afterwards (ADR-0008, append-only; H-1, review of PR #290).
TR_HALF="$SCRATCH/trace-half"
tr_new "$TR_HALF"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_HALF" AGENT_DISPATCH_BUDGET_TASKS=64 \
	sh "$DISPATCH" implementer --prompt 'x'
expect_status 2 "half an inherited budget is still a usage error"
tr_assert_count "$TR_HALF" 0 "…and a dispatch that dies deriving its budget leaves no half pair"
tr_assert_runs "$TR_HALF" 0 "…and begins no run for a worker it never spawns"

# A DEPTH REFUSAL is a spawn that never happened, so it is one event with an
# outcome and no pair: nothing was dispatched, so nothing can end.
TR_DEEP="$SCRATCH/trace-depth"
tr_new "$TR_DEEP"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_DEEP" AGENT_DISPATCH_DEPTH=9 \
	sh "$DISPATCH" implementer --prompt 'x'
expect_status 4 "a dispatch past the maximum depth still refuses with 4"
tr_assert_count "$TR_DEEP" 1 "a refusal is one event — there is no end to a spawn that never happened"
tr_assert_runs "$TR_DEEP" 0 "…and no run is begun for it"
tr_event_has "$TR_DEEP" 1 '"kind":"spawn"' "…and that event is the spawn"
tr_event_has "$TR_DEEP" 1 '"outcome":"refused"' "…with outcome refused"
tr_event_has "$TR_DEEP" 1 '"depth":"9"' "…naming the depth it was asked to run at"

# --- what is NOT recorded ---------------------------------------------------
TR_DRY="$SCRATCH/trace-dry"
tr_new "$TR_DRY"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_DRY" sh "$DISPATCH" implementer --prompt 'x' --dry-run
expect_status 0 "a dry run still succeeds"
tr_assert_count "$TR_DRY" 0 "a dry run emits NOTHING — it decided nothing to record"
tr_assert_runs "$TR_DRY" 0 "…and begins no run"
t_exec env AGENTS_CONFIG="$UNREACH" TRACE_DIR="$TR_DRY" sh "$DISPATCH" reviewer --prompt 'x' --dry-run
expect_status 69 "a dry run on an unreachable crossing still reports 69"
tr_assert_count "$TR_DRY" 0 "…and still emits nothing"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_DRY" sh "$DISPATCH" planner --prompt 'x'
expect_status 3 "the in-session case still exits 3"
tr_assert_count "$TR_DRY" 0 "…and emits nothing: no spawn was made, the caller makes it"
tr_assert_runs "$TR_DRY" 0 "…and begins no run either"
[ ! -d "$TR_DRY/runs" ] || [ -z "$(ls "$TR_DRY/runs")" ] && pass "…so the dry runs and the in-session case registered nothing" ||
	fail "a dry run or the in-session case left an open run: $(ls "$TR_DRY/runs")"

# THE DISPATCHING RUN IS USUALLY ON THE RUN STACK, not in the environment: that
# is what `trace.sh begin` writes, and no skill exports TRACE_RUN before
# dispatching. The worker must still be told whose trail it joins, so the run is
# resolved the way the trace script resolves it — the environment first, then
# this working tree's stack (H-3, review of PR #290).
TR_STACK="$SCRATCH/trace-stacked"
tr_new "$TR_STACK"
TR_STACK_RUN=$(env TRACE_DIR="$TR_STACK" sh "$TRACE" begin implement subject=ticket:#249)
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_STACK" sh "$DISPATCH" implementer --prompt 'x'
expect_status 0 "a dispatch inside an open run still dispatches"
printf '%s\n' "$T_OUT" | grep -q "^worker TRACE_PARENT=$TR_STACK_RUN\$" &&
	pass "the worker's parent is the run the stack holds, not an empty field" ||
	fail "the worker was handed '$(printf '%s\n' "$T_OUT" | sed -n 's/^worker TRACE_PARENT=//p')' for a stack run of $TR_STACK_RUN"
tr_event_has "$TR_STACK" 2 "\"run\":\"$TR_STACK_RUN\"" "…and the spawn belongs to that same run"
env TRACE_DIR="$TR_STACK" sh "$TRACE" end "$TR_STACK_RUN" outcome=green >/dev/null

# --- the trace is never load-bearing (ADR-0008 clause 4) --------------------
# A trace policy file named and missing is a usage error for the trace script,
# and a directory that cannot be written is a trace error. Both are LOUD, and
# neither may reach the status the dispatch's caller acts on.
TR_BROKEN="$SCRATCH/no-such-trace-policy.sh"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_CONFIG="$TR_BROKEN" sh "$DISPATCH" implementer --prompt 'x'
expect_status 0 "a trace policy file named and missing leaves the dispatch's own status alone"
expect_out_has "worker TRACE_RUN=" "…and the worker still ran, with its output intact on stdout"
expect_err_has "trace:"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR=/dev/null/not-a-directory sh "$DISPATCH" implementer --prompt 'x'
expect_status 0 "a trace directory that cannot be written leaves the dispatch's own status alone"
expect_out_has "worker TRACE_RUN=" "…and the worker still ran"

# A CONSUMER MAY HOLD THE DISPATCHER WITHOUT THE TRACE SCRIPT. The shared layer
# is copied file by file and an update is a recipe a human follows, so the
# emit is guarded on the script being there at all — a dispatcher beside a
# resolver and nothing else dispatches exactly as it always did.
LONELY="$SCRATCH/lonely"
mkdir -p "$LONELY"
cp "$KIT/scripts/agent-dispatch.sh" "$KIT/scripts/agents.lib.sh" "$KIT/scripts/budget.lib.sh" "$LONELY/"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_OK" sh "$LONELY/agent-dispatch.sh" implementer --prompt 'x'
expect_status 0 "a dispatcher with no trace script beside it dispatches"
expect_out_has "worker TRACE_RUN=" "…and the worker ran"
expect_err_lacks "trace.sh"

# --- the prompt, behind a switch of its own ---------------------------------
# A worker prompt carries a ticket body, a diff, review findings — the largest
# and most private payload the dispatcher touches. It is never on the event
# line (the 4000-byte cap is there so an append is one write); kept at all, it
# is a content-addressed blob, and keeping it is the operator's decision.
TR_BLOB="$SCRATCH/trace-blob"
tr_new "$TR_BLOB"
t_exec env AGENTS_CONFIG="$CFG_TR" TRACE_DIR="$TR_BLOB" sh "$DISPATCH" implementer --prompt 'Keep me?'
tr_event_has "$TR_BLOB" 1 '"outcome":"dispatched"' "the spawn is written with the switch off"
case $(tr_nth "$TR_BLOB" 1) in
*'"blob"'*) fail "the prompt was stored with no switch asking for it" ;;
*) pass "…and carries no blob: the prompt is not kept unless asked for" ;;
esac
CFG_BLOB="$SCRATCH/traced-blob.config.sh"
cp "$CFG_TR" "$CFG_BLOB"
printf "AGENT_DISPATCH_TRACE_PROMPT='1'\n" >>"$CFG_BLOB"
tr_new "$TR_BLOB"
t_exec env AGENTS_CONFIG="$CFG_BLOB" TRACE_DIR="$TR_BLOB" sh "$DISPATCH" implementer --prompt 'Keep me.'
expect_status 0 "the switch changes nothing about the dispatch"
BLOB_HASH=$(printf 'Keep me.\n' | git hash-object --stdin)
tr_event_has "$TR_BLOB" 1 "\"blob\":\"$BLOB_HASH\"" "with the switch on, the prompt is a blob named by git's hash of it"
if [ -f "$TR_BLOB/blobs/$(printf '%s' "$BLOB_HASH" | cut -c1-2)/$BLOB_HASH" ]; then
	pass "…and the payload is in the blob store under that name"
else
	fail "the blob is named in the event and missing from the store"
fi
printf "AGENT_DISPATCH_TRACE_PROMPT='maybe'\n" >"$SCRATCH/bad-switch.config.sh"
cat "$CFG_TR" >>"$SCRATCH/bad-switch.config.sh"
t_exec env AGENTS_CONFIG="$SCRATCH/bad-switch.config.sh" TRACE_DIR="$TR_BLOB" sh "$DISPATCH" implementer --prompt 'x'
expect_status 2 "a switch value nobody can read is a usage error, not a silent off"
expect_err_has "AGENT_DISPATCH_TRACE_PROMPT"
# …on EVERY path, not only on one that crosses: a policy typo is a typo whether
# this dispatch would have dispatched or not, and every other policy value is
# held to its shape before the tier is even resolved (L-3, review of PR #290).
t_exec env AGENTS_CONFIG="$SCRATCH/bad-switch.config.sh" TRACE_DIR="$TR_BLOB" sh "$DISPATCH" planner --prompt 'x'
expect_status 2 "…and refused on a tier that would not have crossed at all"

unset AGENTS_CONFIG
t_done "agent dispatch"
