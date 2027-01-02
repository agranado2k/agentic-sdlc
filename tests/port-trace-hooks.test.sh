#!/bin/sh
# tests/port-trace-hooks.test.sh — wave 5's trace hooks, moved into the
# program (PRD-18, T-128; port/R1, port/R2, port/R3): session-start,
# session-end, subagent-stop, spawn-guard, tool-pre, tool-pre-guard, tool-post.
#
# WHAT IT HOLDS.
#
# - THE PROGRAM DOES WHAT EACH SH HOOK DID (port/R3). `agentic-sdlc <hook>`
#   takes the sh hook's standard input and environment and gives its stdout,
#   stderr and exit status byte for byte, and leaves the same state: the trace
#   events, field for field in the same order, the session pointer, the pending
#   markers and phantom counters with their modes, the blobs, the env file the
#   agent harness sources, and no scratch. THE REFERENCE is each hook and its
#   library as they stood before the port: the adapter's `hooks/` at REF_COMMIT
#   (main, T-127 landed), extracted with git.
#
#   Each side is a throwaway repository — the hooks, the trace and its policy
#   files, a linked worktree, an origin/main two commits ahead — and every run
#   stands at one same path, with a FRESH trace, home, TMPDIR and case
#   directory, so every path is equal and nothing one case wrote reaches
#   another. Only run ids, event ids, timestamps and the two measured times
#   (data.waited_ms, data.last_age_ms) are written out, an id as its rank of
#   first appearance, so WHICH run an event carries is still compared. Both
#   sides' traces are written by this tree's scripts/trace.sh and this tree's
#   program: a change to the trace moves both alike.
#
#   Each case also says what the reference must do — its last exit status and
#   the kinds it writes — so no case passes because neither side did anything.
#
# - EACH FORWARD PASSES THE PROGRAM THROUGH (port/R3): the same cases, run
#   through this tree's hook files, against the same reference.
#
# - EACH FILE IS THE FORWARD (port/R2): a shebang, comments, blanks and one
#   code line that opens with ruling 5's guard, so with no program on PATH it
#   prints the install line, exits 127 and does nothing else (port/R4). That
#   answer is settled, by port/R4 and ruling 5; the agent harness reads 127 as
#   a hook error that lets the call through (docs/specs/port.md). The two
#   guards' line is ruling 5's, byte for byte.
#
# - THE SUITES THAT DRIVE THE HOOKS PASS AGAINST THE FORWARD (port/R1).
#
# ASSUMPTIONS, which the operator confirms by approving this suite.
#
# 1. A PROGRAM TOO OLD TO KNOW THE HOOK NEVER LOCKS A SESSION. Such a program
#    answers its usage and exit 2, and 2 is the agent harness's BLOCK status.
#    Ruling 5's plain line would hand it on: tool-pre runs before every tool
#    call, so every call would be refused until the operator updated the
#    program from a shell of their own, and a refused SubagentStop keeps the
#    subagent going. hook.lib.sh's first rule says a hook that only observes
#    never fails a session. docs/specs/port.md says what an older program
#    prints, not what these hooks make of it. The safest reading is written:
#    the five OBSERVERS (session-start, session-end, subagent-stop, tool-pre,
#    tool-post) then exit neither 0 nor 2, with a stderr line naming
#    install.sh, nothing on stdout and nothing written. Their one line
#    therefore may differ from ruling 5's after its guard, as the commit gate's
#    does, and the inventory checker learns it. The two GUARDS (spawn-guard,
#    tool-pre-guard) keep ruling 5's line, so they refuse on an older program
#    as the root guard beside them does (T-127).
# 2. WHETHER hook.lib.sh STAYS IS NOT SETTLED HERE. T-128 says the library is
#    removed; the ported root guard loads it at run time, and suites T-128
#    says pass unchanged read it. That is the operator's ruling to make, so no
#    check of this suite's own asks for the library or for its absence: the
#    sandbox copies whatever the hooks' directory holds, the inventory is held
#    to the seven hooks and to the tree as it stands, and a nested suite is
#    run as the tree has it, with whatever that ruling makes of it.
# 3. tests/trace-hooks.test.sh HAS FIVE CHECKS THAT READ A HOOK'S SH SOURCE:
#    section 45 takes one guard line out of session-end, subagent-stop and
#    session-start (twice) with sed, and section 56 greps session-start's model
#    filter. A forward holds no such line, so those FAIL lines, SOURCE_FAILS
#    below, cannot go away without changing that suite. It is accepted when its
#    FAIL lines are those alone, or none, as T-125's suite does for its baits.
# 4. Policy files in the cases hold assignments only: a policy file holding a
#    command is refused by a ported tool (port/R6) and was run by the sh hook.
#
# HERMETIC. Every run is `env -i` with only what the case names: a scratch
# HOME, TMPDIR and trace, AGENTIC_SDLC_FEED=off, git held below the scratch
# directory, and a stand-in for every agent CLI first on PATH, which fails the
# suite if called. The program is built here, from this tree, by tests/lib.sh's
# t_build_program: no cargo, or a failed build, FAILS every case naming why —
# never a skip. node is needed, as the hooks need it; REF_COMMIT must be
# reachable: a shallow clone fails the reference banner. No network.
#
# One banner per acceptance test, each named on T-128's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-trace-hooks.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=67660662b60307d742b541f78c5ba708ecdb6ec6
HOOKS_REL=adapters/claude-code/hooks
OBSERVERS="session-start session-end subagent-stop tool-pre tool-post"
GUARDS="spawn-guard tool-pre-guard"
STEMS="$OBSERVERS $GUARDS"
FIXD="$ROOT/tests/fixtures/claude-code"
BASE_PATH=$PATH

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
if NODE=$(node -p process.execPath 2>/dev/null) && [ -x "$NODE" ]; then
	pass "node runs: $NODE"
else
	fail "node does not run, and the hooks read transcripts and tool payloads with it"
	NODE=/nonexistent/node
fi

# path_hiding <name> <path> — <path> with <name> in no directory: one that
# holds it is replaced by a directory of links to everything else it holds, so
# a tool that lives beside it is not lost with it.
path_hiding() {
	_ph_out=
	_ph_n=0
	_ph_ifs=$IFS
	IFS=:
	for _ph_d in $2; do
		[ -n "$_ph_d" ] || continue
		if [ -e "$_ph_d/$1" ] || [ -L "$_ph_d/$1" ]; then
			_ph_n=$((_ph_n + 1))
			_ph_s="$SCRATCH/hide-$1/$_ph_n"
			mkdir -p "$_ph_s"
			for _ph_f in "$_ph_d"/*; do
				[ "${_ph_f##*/}" = "$1" ] || ln -s "$_ph_f" "$_ph_s/${_ph_f##*/}" 2>/dev/null
			done
			_ph_d=$_ph_s
		fi
		_ph_out="${_ph_out:+$_ph_out:}$_ph_d"
	done
	IFS=$_ph_ifs
	printf '%s\n' "$_ph_out"
}

# The stand-ins for every agent CLI, first on PATH.
AGENT_CALLS="$SCRATCH/agent-calls"
STUBS="$SCRATCH/stubs"
mkdir -p "$STUBS" "$SCRATCH/progbin" "$SCRATCH/oldbin" "$SCRATCH/nodebin"
for a in claude codex gemini opencode cursor-agent aider; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$a" "$AGENT_CALLS" >"$STUBS/$a"
	chmod +x "$STUBS/$a"
done
ln -s "$BIN" "$SCRATCH/progbin/agentic-sdlc"
ln -s "$NODE" "$SCRATCH/nodebin/node"
# A program from just before this port: it knows the trace and every command
# of its day, and answers these seven with its usage, exit 2.
cat >"$SCRATCH/oldbin/agentic-sdlc" <<END
#!/bin/sh
case \${1-} in
session-start | session-end | subagent-stop | spawn-guard | tool-pre | tool-pre-guard | tool-post)
	echo "usage: agentic-sdlc version" >&2
	echo "       agentic-sdlc trace emit kind=<kind>" >&2
	exit 2
	;;
esac
exec '$BIN' "\$@"
END
chmod +x "$SCRATCH/oldbin/agentic-sdlc"
NOPROG_BASE=$(path_hiding agentic-sdlc "$BASE_PATH")
NOPROG_PATH="$STUBS:$SCRATCH/nodebin:$NOPROG_BASE"
WITHPROG_PATH="$SCRATCH/progbin:$NOPROG_PATH"
OLDPROG_PATH="$SCRATCH/oldbin:$NOPROG_PATH"
NONODE_PATH="$SCRATCH/progbin:$STUBS:$(path_hiding node "$NOPROG_BASE")"
# A nested suite keeps this machine's own PATH, the built program first.
SUITE_PATH="$SCRATCH/progbin:$STUBS:$BASE_PATH"

# --- the reference: the sh hooks before the port ----------------------------------
banner "Extract the sh hooks as they were before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" "$HOOKS_REL" .claude/settings.json | tar -x -C "$REF"; then
	pass "$HOOKS_REL/ at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for s in $STEMS; do
	[ -f "$REF/$HOOKS_REL/$s.sh" ] && ! grep -q 'agentic-sdlc' "$REF/$HOOKS_REL/$s.sh" ||
		fail "no sh body for $s.sh at REF_COMMIT"
done

# ================================================================================
# The sandbox: both sides stand at one path, one at a time
# ================================================================================
R="$SCRATCH/repo"   # the side's repository, moved in for its run
W="$SCRATCH/work"   # the transcripts, read only
BOX="$SCRATCH/box"  # one run's own directory, moved aside after it
T="$BOX/trace"
B="$BOX/case"
PAY="$SCRATCH/pay"
mkdir -p "$PAY" "$W" "$SCRATCH/used"

# build_side <ref|prog> — the side's repository, built at $R and moved aside.
# Its plain/ is a second copy of the hooks and the trace with no reviewer agent
# type wired.
build_side() {
	if [ "$1" = ref ]; then _bs_s=$REF; else _bs_s=$ROOT; fi
	mkdir -p "$R/.claude/agents"
	t_git_identity "$R" "Port Fixture" "fixture@example.invalid"
	for _bs_d in "$R" "$R/plain"; do
		mkdir -p "$_bs_d/$HOOKS_REL" "$_bs_d/scripts"
		cp "$_bs_s/$HOOKS_REL"/* "$_bs_d/$HOOKS_REL/"
		for _bs_f in trace.sh trace.config.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
			cp "$ROOT/scripts/$_bs_f" "$_bs_d/scripts/"
		done
		printf "TRACE_DIR='%s'\n" "$T" >"$_bs_d/scripts/on.config.sh"
	done
	echo 'the reviewer agent type' >"$R/.claude/agents/reviewer.md"
	printf 'worktree/\n' >"$R/.gitignore"
	printf "TRACE_DIR='%s'\nTRACE_TOOLS=1\n" "$T" >"$R/scripts/tools.config.sh"
	printf "# a comment\n\nTRACE_DIR='%s'\nTRACE_TOOLS='1'\nTRACE_AGENT_WAIT_MS=150\nTRACE_BEHIND_WARN=\"1\"\n" "$T" >"$R/scripts/full.config.sh"
	printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='Not-a-type'\nTRACE_TOOLS=1\n" "$T" >"$R/scripts/broken.config.sh"
	git -C "$R" add -A
	git -C "$R" commit -q -m "chore: the fixture"
	git -C "$R" checkout -q -b upstream
	git -C "$R" commit -q --allow-empty -m "feat: one"
	git -C "$R" commit -q --allow-empty -m "feat: two"
	git -C "$R" update-ref refs/remotes/origin/main upstream
	git -C "$R" checkout -q main
	git -C "$R" worktree add -q -b feat/x "$R/worktree/x" main 2>/dev/null
	mv "$R" "$SCRATCH/side.$1"
}
build_side ref
build_side prog

# The transcripts: the checked-in captures, whole and cut, and ones whose
# first user line hands over a run and says what the spawn served.
RUN_A=20261101T000000Z-4242-0a1b2c3d
RUN_B=20261101T000001Z-4243-1a2b3c4d
for f in transcript subagent-transcript resumed-transcript thinking-transcript thinking-subagent-transcript \
	compacted-transcript forked-transcript handback-subagent-transcript snapshot-subagent-transcript; do
	cp "$FIXD/$f.redacted.jsonl" "$W/$f.jsonl"
done
sed -n '1,25p' "$W/resumed-transcript.jsonl" >"$W/resumed-first.jsonl"
sed -n '26,$p' "$W/resumed-transcript.jsonl" >"$W/resumed-rest.jsonl"
sed -n '1,19p' "$W/subagent-transcript.jsonl" >"$W/sub-head.jsonl"
sed -n '20,$p' "$W/subagent-transcript.jsonl" >"$W/sub-tail.jsonl"
sed 's/"output_tokens":/"tokens_out":/g' "$W/subagent-transcript.jsonl" >"$W/drift.jsonl"
printf '{"type":"user","message":{"role":"user","content":"hi"}}\n' >"$W/no-usage.jsonl"
mkdir -p "$W/a-directory.jsonl" "$W/h-run/subagents"
# handed <name> <prompt, a newline written as two characters> — the subagent
# capture under a first user line holding that prompt.
handed() {
	{
		printf '%s%s%s\n' '{"type":"user","message":{"role":"user","content":"' "$2" '"}}'
		cat "$W/subagent-transcript.jsonl"
	} >"$W/$1.jsonl"
}
SPAWN='Trace-Spawn: tier=implementer domain=content skill=implement ticket=#627'
handed h-run "Trace-Run: $RUN_A"'\n'"$SPAWN"'\nGo.'
handed h-run-parent "Trace-Run: $RUN_A $RUN_B"'\nTrace-Spawn: tier=reviewer domain=none skill=review-pr ticket=none\nGo.'
handed h-first 'Trace-Spawn: tier=planner domain=none skill=to-tickets ticket=T-128\nGo.'
handed h-bad-run 'Trace-Run: not-a-run\n'"$SPAWN"
handed h-bad-spawn "Trace-Run: $RUN_A"'\nTrace-Spawn: tier=boss domain=none skill=x ticket=none'
handed h-late 'Go.\n'"Trace-Run: $RUN_A"'\n'"$SPAWN"
{
	printf '%s%s%s\n' '{"type":"user","message":{"role":"user","content":[{"type":"text","text":"' \
		"Trace-Run: $RUN_A"'\n'"$SPAWN" '"}]}}'
	cat "$W/subagent-transcript.jsonl"
} >"$W/h-blocks.jsonl"
cp "$W/h-first.jsonl" "$W/h-run/subagents/agent-none9.jsonl"
cp "$W/h-run-parent.jsonl" "$W/h-run/subagents/agent-a9.jsonl"

# hermetic <cmd…> — the command with the case's environment and nothing else;
# the policy is named relative to the repository, as the settings file names it.
hermetic() {
	# shellcheck disable=SC2086
	env -i PATH="$C_PATH" HOME="$BOX/home" TMPDIR="$BOX/tmp" LC_ALL=C AGENTIC_SDLC_FEED=off \
		GIT_CEILING_DIRECTORIES="$SCRATCH" GIT_CONFIG_NOSYSTEM=1 \
		TRACE_CONFIG=scripts/on.config.sh $C_ENV "$@"
}

# normal — run and event ids as ranks of first appearance; the day, the times
# and the two measured waits written out.
normal() {
	sed -e 's/"ts":"[^"]*"/"ts":"TS"/g' -e 's/"waited_ms":"[0-9][0-9]*"/"waited_ms":"N"/g' \
		-e 's/"last_age_ms":"[0-9][0-9]*"/"last_age_ms":"N"/g' \
		-e 's/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\.jsonl/DAY.jsonl/g' |
		awk '
		BEGIN {
			d = "[0-9]"; x = "[0-9a-f]"
			id = d d d d d d d d "T" d d d d d d "Z-" d d "*-" x x x x x x x x
		}
		{
			out = ""; s = $0
			while (match(s, id)) {
				k = substr(s, RSTART, RLENGTH)
				if (!(k in rank)) rank[k] = ++n
				out = out substr(s, 1, RSTART - 1) "ID" rank[k]
				s = substr(s, RSTART + RLENGTH)
			}
			print out s
		}'
}

# left — what the run left behind, in one fixed order: the events, every other
# file of the trace with its mode (the run registry aside, the trace's own), the
# env file, and any scratch.
left() {
	cat "$T"/events/*.jsonl 2>/dev/null
	(cd "$T" 2>/dev/null && find . ! -path './runs*' ! -name . | LC_ALL=C sort) | while IFS= read -r _l_f; do
		printf '%s %s\n' "$(ls -ld "$T/$_l_f" | cut -c1-10)" "$_l_f"
		case $_l_f in
		./current/* | ./claude-code/*) [ ! -f "$T/$_l_f" ] || sed 's/^/  | /' "$T/$_l_f" ;;
		esac
	done
	[ ! -f "$B/env.sh" ] || { echo "env file:"; cat "$B/env.sh"; }
	(cd "$BOX/tmp" && find . ! -name . | LC_ALL=C sort) | sed 's/^/scratch left: /'
}

# run_side <ref|prog|fwd> <prefix> <step>… — the case's steps, run in the
# side's repository with a fresh box: <prefix>.got, every step's stdout, stderr
# and status and what they left; <prefix>.status, the last hook's status. A
# step is `<hook>:<payload name>`, or `!<sh text>` run in the same environment
# at the repository's top, with R, W, B and T set.
run_side() {
	_rs_side=$1 _rs_p=$2
	shift 2
	case $_rs_side in ref) _rs_from="$SCRATCH/side.ref" ;; *) _rs_from="$SCRATCH/side.prog" ;; esac
	mv "$_rs_from" "$R"
	mkdir -p "$BOX/home" "$BOX/tmp" "$B"
	: >"$_rs_p.raw"
	echo none >"$_rs_p.status"
	for _rs_step; do
		case $_rs_step in
		!*)
			(cd "$R" && hermetic R="$R" W="$W" B="$B" T="$T" sh -c "${_rs_step#!}") </dev/null >/dev/null 2>&1
			continue
			;;
		esac
		_rs_stem=${_rs_step%%:*}
		_rs_f="$C_AT/$HOOKS_REL/$_rs_stem.sh"
		case $_rs_side in
		prog) set -- env AGENTIC_SDLC_SCRIPT="$_rs_f" agentic-sdlc "$_rs_stem" ;;
		*) set -- sh "$_rs_f" ;;
		esac
		(cd "$C_CWD" && hermetic "$@") <"$PAY/${_rs_step#*:}.json" >"$SCRATCH/step.out" 2>"$SCRATCH/step.err"
		_rs_st=$?
		[ "$C_ERR" = 1 ] || : >"$SCRATCH/step.err"
		echo "$_rs_st" >"$_rs_p.status"
		{
			echo "$_rs_step stdout:"
			cat "$SCRATCH/step.out"
			echo "$_rs_step stderr:"
			cat "$SCRATCH/step.err"
			echo "$_rs_step status $_rs_st"
		} >>"$_rs_p.raw"
	done
	# One pass over both, so an id said on a stream and written is one rank.
	{
		cat "$_rs_p.raw"
		echo "=== left"
		left
	} | normal >"$_rs_p.got"
	mv "$R" "$_rs_from"
	mv "$BOX" "$SCRATCH/used/$(basename "$_rs_p")"
}

# kinds <file> — the kinds the run wrote, in order, comma-joined, or `-`.
kinds() {
	_k=$(sed -n 's/^{"v":[0-9]*,.*"kind":"\([a-z.]*\)".*/\1/p' "$1" | tr '\n' ',')
	_k=${_k%,}
	printf '%s' "${_k:--}"
}

# set_case <words> — the case's environment: assignments, and `@nonode`,
# `@at=<dir>` (the hook files of that directory under the repository),
# `@cwd=<dir>` or `@nostderr` (the sh hook's stderr there is its interpreter's
# own message, script line and all, which no port can print).
set_case() {
	C_ENV='' C_PATH=$WITHPROG_PATH C_AT=$R C_CWD=$R C_ERR=1
	for _sc_w in $1; do
		case $_sc_w in
		@nonode) C_PATH=$NONODE_PATH ;;
		@nostderr) C_ERR=0 ;;
		@at=*) C_AT=$R/${_sc_w#@at=} ;;
		@cwd=*) C_CWD=${_sc_w#@cwd=} ;;
		*) C_ENV="$C_ENV $_sc_w" ;;
		esac
	done
}

# c <label> <want> <words> <step>… — one case. <want> is what the REFERENCE
# must do: `<last status> <kinds>`. PHASE is the side compared with it: `prog`
# runs the reference too, `fwd` takes what that run kept.
c() {
	_c_l=$1 _c_want=$2
	CASE_N=$((CASE_N + 1))
	set_case "$3"
	shift 3
	_c_p="$SCRATCH/$GROUP-$CASE_N"
	if [ ! -f "$_c_p.ref.got" ]; then
		run_side ref "$_c_p.ref" "$@"
		_c_did="$(cat "$_c_p.ref.status") $(kinds "$_c_p.ref.got")"
		[ "$_c_did" = "$_c_want" ] || {
			fail "$_c_l: the sh hook did '$_c_did', and this case is about '$_c_want'"
			head -12 "$_c_p.ref.got" | cut -c1-300 | sed 's/^/        | /'
		}
	fi
	run_side "$PHASE" "$_c_p.$PHASE" "$@"
	if cmp -s "$_c_p.ref.got" "$_c_p.$PHASE.got"; then
		pass "$_c_l ($_c_want)"
	else
		fail "$_c_l: the $PHASE_AS differs from the sh hook (< sh hook, > $PHASE_AS):"
		diff "$_c_p.ref.got" "$_c_p.$PHASE.got" | head -6 | cut -c1-300 | sed 's/^/        | /'
	fi
}

# --- the payloads ------------------------------------------------------------------
# p <name> <json> — one payload, compact, as a live hook receives it.
p() { printf '%s\n' "$2" >"$PAY/$1.json"; }
# json_str <text> — <text> as a JSON string's body.
json_str() {
	printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' |
		awk '{ gsub(/\t/, "\\t"); printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }'
}
S=8fd7c235-bd26-4c7a-9ffd-586578d4b54b
A=a7df5125ff7592e06
LONG=$(printf 'x%0300d' 0)
# start <name> <session id> <source> <transcript> [<more keys>]
start() {
	p "$1" "{\"session_id\":\"$2\",\"transcript_path\":\"$4\",\"cwd\":\"$R\",\"hook_event_name\":\"SessionStart\",\"source\":\"$3\"${5-}}"
}
# end <name> <session id> <transcript> <reason>
end() {
	p "$1" "{\"session_id\":\"$2\",\"transcript_path\":\"$3\",\"cwd\":\"$R\",\"hook_event_name\":\"SessionEnd\",\"reason\":\"$4\"}"
}
# stop <name> <agent transcript> [<cwd> [<session id> [<agent id>]]]
stop() {
	p "$1" "{\"session_id\":\"${4-$S}\",\"transcript_path\":\"$W/transcript.jsonl\",\"cwd\":\"${3-$R}\",\"agent_id\":\"${5-$A}\",\"agent_type\":\"general-purpose\",\"hook_event_name\":\"SubagentStop\",\"stop_hook_active\":false,\"agent_transcript_path\":\"$2\",\"last_assistant_message\":\"quoting \\\"agent_id\\\":\\\"other\\\"\"}"
}
# spawn <name> <tool> <prompt as JSON text> [<subagent_type>]
spawn() {
	p "$1" "{\"session_id\":\"$S\",\"transcript_path\":\"$W/transcript.jsonl\",\"cwd\":\"$R\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"$2\",\"tool_input\":{\"description\":\"d\",\"prompt\":\"$3\"${4:+,\"subagent_type\":\"$4\"}},\"tool_use_id\":\"toolu_s1\"}"
}
# bash_p <name> <agent type, or empty> <command>
bash_p() {
	p "$1" "{\"session_id\":\"$S\",\"transcript_path\":\"$W/transcript.jsonl\",\"cwd\":\"$R\",\"hook_event_name\":\"PreToolUse\"${2:+,\"agent_type\":\"$2\"},\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$(json_str "$3")\",\"description\":\"d\"},\"tool_use_id\":\"toolu_b1\"}"
}
LS='{"command":"ls -la"}'
# pre <name> <session id> <tool-use id> <tool> <input JSON>
pre() {
	p "$1" "{\"session_id\":\"$2\",\"transcript_path\":\"$W/transcript.jsonl\",\"cwd\":\"$R\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"$4\",\"tool_input\":$5,\"tool_use_id\":\"$3\"}"
}
OK_RESULT='"tool_response":{"stdout":"hello","stderr":""}'
# post <name> <event> <the result's key and value> <session id> <tool-use id> <tool> [<input JSON>]
post() {
	p "$1" "{\"session_id\":\"$4\",\"transcript_path\":\"$W/transcript.jsonl\",\"cwd\":\"$R\",\"hook_event_name\":\"$2\",\"tool_name\":\"$6\",\"tool_input\":${7-$LS},$3,\"tool_use_id\":\"$5\"}"
}

: >"$PAY/empty.json"
p not-json 'this is no JSON'
p empty-object '{}'

start start "$S" startup "$W/transcript.jsonl" ',"model":"claude-opus-5-6[1m]"'
start start-plain "$S" startup "$W/transcript.jsonl"
start start-compact "$S" compact '~/p/main.jsonl'
start start-resume "$S" resume "$W/resumed-first.jsonl"
start start-resume-gone "$S" resume "$W/absent.jsonl"
start start-hostile 'x; touch PWNED' startup "$W/transcript.jsonl"
start start-noid '' startup "$W/transcript.jsonl"
start start-bad-model "$S" startup "$W/transcript.jsonl" ",\"model\":\"opus'; touch PWNED; '\""
start start-model-128 "$S" startup "$W/transcript.jsonl" ",\"model\":\"$(printf 'm%0127d' 0)\""
start start-model-129 "$S" startup "$W/transcript.jsonl" ",\"model\":\"$(printf 'm%0128d' 0)\""
sed 's/,"/,\
  "/g; s/^{/{\
  /' "$PAY/start.json" >"$PAY/start-pretty.json"

end end "$S" "$W/transcript.jsonl" other
end end-clear "$S" "$W/transcript.jsonl" ''
end end-first "$S" "$W/resumed-first.jsonl" prompt_input_exit
end end-growing "$S" "$B/growing.jsonl" other
end end-compacted "$S" "$W/compacted-transcript.jsonl" other
end end-forked "$S" "$W/forked-transcript.jsonl" other
end end-thinking "$S" "$W/thinking-transcript.jsonl" other
end end-drift "$S" "$W/drift.jsonl" other
end end-gone "$S" "$W/absent.jsonl" other
end end-none "$S" '' other
end end-no-usage "$S" "$W/no-usage.jsonl" other
end end-hostile 'a b' "$W/transcript.jsonl" other
end end-tilde "$S" '~/main.jsonl' other
end end-handed "$S" "$W/h-run-parent.jsonl" other

stop stop "$W/subagent-transcript.jsonl"
stop stop-wt "$W/subagent-transcript.jsonl" "$R/worktree/x"
stop stop-dot "$W/subagent-transcript.jsonl" .
stop stop-elsewhere "$W/subagent-transcript.jsonl" "$SCRATCH"
stop stop-nocwd "$W/subagent-transcript.jsonl" ''
stop stop-nosession "$W/subagent-transcript.jsonl" "$R/worktree/x" ''
stop stop-hostile "$W/subagent-transcript.jsonl" "$R" 'a b' 'c;d'
for f in h-run h-run-parent h-first h-bad-run h-bad-spawn h-late h-blocks; do stop "stop-$f" "$W/$f.jsonl"; done
stop stop-phantom "$W/absent.jsonl"
stop stop-none ''
stop stop-directory "$W/a-directory.jsonl"
stop stop-head "$W/sub-head.jsonl"
stop stop-growing "$B/growing.jsonl"
stop stop-handback "$W/handback-subagent-transcript.jsonl"
stop stop-snapshot "$W/snapshot-subagent-transcript.jsonl"
stop stop-thinking "$W/thinking-subagent-transcript.jsonl"
stop stop-drift "$W/drift.jsonl"
stop stop-no-usage "$W/no-usage.jsonl"

GOOD='Trace-Spawn: tier=implementer domain=none skill=implement ticket=#627'
REV='Trace-Spawn: tier=reviewer domain=judge skill=review-pr ticket=T-128\nReview it.'
spawn sp-good Agent "$GOOD"'\nGo.'
spawn sp-task Task 'Go and do it.'
spawn sp-none Agent 'Go and do it.'
spawn sp-read Read 'Go and do it.'
spawn sp-run Agent "Trace-Run: $RUN_A"'\n'"$GOOD"'\nGo.'
spawn sp-bad-run Agent 'Trace-Run: nope\n'"$GOOD"
spawn sp-second Agent 'Hello.\n'"$GOOD"
spawn sp-tier Agent 'Trace-Spawn: tier=boss domain=none skill=implement ticket=none'
spawn sp-extra Agent "$GOOD"' more=1'
spawn sp-tab Agent "$GOOD"'\tx'
spawn sp-zero Agent 'Trace-Spawn: tier=planner domain=none skill=x ticket=#007'
spawn sp-t1 Agent 'Trace-Spawn: tier=planner domain=none skill=x ticket=T-7'
spawn sp-t2 Agent 'Trace-Spawn: tier=planner domain=none skill=x ticket=T-07'
spawn sp-t7 Agent 'Trace-Spawn: tier=planner domain=none skill=x ticket=T-1234567'
spawn sp-skill32 Agent "Trace-Spawn: tier=planner domain=none skill=$(printf 'a%031d' 0) ticket=none"
spawn sp-skill33 Agent "Trace-Spawn: tier=planner domain=none skill=$(printf 'a%032d' 0) ticket=none"
spawn sp-rev Agent "$REV" reviewer
spawn sp-rev-planner Agent "$REV" planner
spawn sp-rev-default Agent "$REV"
spawn sp-rev-hostile Agent "$REV" 'Big Type;'
spawn sp-rev-quoted Agent "$REV"' \"subagent_type\":\"reviewer\"' planner
p sp-noprompt "{\"session_id\":\"$S\",\"tool_name\":\"Agent\",\"tool_input\":{\"description\":\"d\"},\"tool_use_id\":\"toolu_s1\"}"
p sp-noids '{"session_id":"a b","tool_name":"Agent","tool_input":{"prompt":"Go."},"tool_use_id":"c;d"}'

bash_p g-ls general-purpose 'ls -la'
bash_p g-pkill general-purpose 'pkill -f tests/trace.test.sh'
bash_p g-killall general-purpose 'sudo killall node'
bash_p g-kill-pgrep general-purpose 'kill $(pgrep -f suite)'
bash_p g-xargs general-purpose 'pgrep suite | xargs kill -9'
bash_p g-kill-name general-purpose 'kill -s TERM suite'
bash_p g-kill-own general-purpose 'kill %1; kill $!; kill -9 12345; kill "$pid" 2>/dev/null # suite'
bash_p g-quoted general-purpose "rg 'pkill|killall' \"a 'pkill' b\""
bash_p g-substituted general-purpose 'echo "$(pkill node)"'
bash_p g-path general-purpose 'FOO=1 nohup /usr/bin/pkill node'
bash_p g-multiline general-purpose 'cd x
	pkill "a\"b"
ls'
bash_p g-hostile 'big type;' 'pkill node'
bash_p g-operator '' 'pkill -f node'
bash_p g-wait '' 'until ! pgrep -f "sh tests/x.sh"; do sleep 5; done'
bash_p g-wait-sub general-purpose 'while pgrep -af suite >/dev/null; do sleep 1; done'
bash_p g-wait-long '' 'timeout 5 true; while true; do pgrep --full x; done'
bash_p g-wait-for '' 'for i in 1 2; do pgrep -f x; done'
bash_p g-wait-name '' 'until pgrep node; do sleep 1; done'
bash_p g-wait-bounded '' "timeout 30m sh -c 'until ! pgrep -f x; do sleep 1; done'"
p g-read "{\"session_id\":\"$S\",\"agent_type\":\"x\",\"tool_name\":\"Read\",\"tool_input\":{\"file_path\":\"pkill\"},\"tool_use_id\":\"toolu_b1\"}"
p g-nocommand "{\"session_id\":\"$S\",\"agent_type\":\"x\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":[\"pkill\"]},\"tool_use_id\":\"toolu_b1\"}"
p g-truncated "{\"session_id\":\"$S\",\"agent_type\":\"x\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"pkill"

pre pre "$S" toolu_1 Bash "$LS"
pre pre-2 "$S" toolu_2 Write "{\"file_path\":\"$R/a\",\"content\":\"one\\ntwo \\\"q\\\"\"}"
pre pre-big "$S" toolu_big Bash "{\"command\":\"$LONG$LONG\"}"
pre pre-dot "$S" .hidden Bash "$LS"
pre pre-climb "$S" ../up Bash "$LS"
pre pre-long "$S" "$LONG" Bash "$LS"
pre pre-session '../s' toolu_1 Bash "$LS"
pre pre-tool "$S" toolu_1 'Ba sh' "$LS"
p pre-noinput "{\"session_id\":\"$S\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Bash\",\"tool_use_id\":\"toolu_1\"}"

post post PostToolUse "$OK_RESULT" "$S" toolu_1 Bash
post post-2 PostToolUse "$OK_RESULT" "$S" toolu_2 Write
post post-big PostToolUse "\"tool_response\":{\"stdout\":\"$LONG$LONG$LONG$LONG$LONG$LONG$LONG$LONG$LONG$LONG$LONG$LONG$LONG$LONG\"}" "$S" toolu_1 Bash "{\"command\":\"$LONG$LONG\"}"
post post-fail PostToolUseFailure '"error":"\n\r\nExit code 1\ncat: no \"such\" $FILE `x` '"it's"'","is_interrupt":false' "$S" toolu_1 Bash
post post-fail-long PostToolUseFailure "\"error\":\"$LONG$LONG\"" "$S" toolu_1 Bash
post post-fail-control PostToolUseFailure '"error":"a\u0001b\u007fc"' "$S" toolu_1 Bash
post post-fail-object PostToolUseFailure '"error":{"code":1}' "$S" toolu_1 Bash
post post-other SomethingElse "$OK_RESULT" "$S" toolu_1 Bash
post post-other-error SomethingElse '"error":"no"' "$S" toolu_1 Bash
post post-quoting PostToolUse '"tool_response":{"stdout":"{\"session_id\":\"other\",\"error\":\"no\"}"}' "$S" toolu_1 Bash
post post-del PostToolUse "$OK_RESULT" "$S" toolu_1 Bash '{"command":"printf a\u007fb"}'
post post-id PostToolUse "$OK_RESULT" "$S" 'toolu_1; rm x' Bash
post post-id-256 PostToolUse "$OK_RESULT" "$S" "$(printf 'x%0255d' 0)" Bash
post post-id-257 PostToolUse "$OK_RESULT" "$S" "$(printf 'x%0256d' 0)" Bash
post post-tool PostToolUse "$OK_RESULT" "$S" toolu_1 'Ba sh'
post post-tool-long PostToolUse "$OK_RESULT" "$S" toolu_1 "$LONG"
post post-session PostToolUse "$OK_RESULT" 'a b' toolu_1 Bash
post post-drift PostToolUse '"nothing":1' "$S" toolu_1 Bash
post post-newline PostToolUse "$OK_RESULT" 'a\nb' toolu_1 Bash
for f in none9 a9 'a;9'; do
	p "post-agent-$f" "{\"session_id\":\"$S\",\"transcript_path\":\"$W/h-run.jsonl\",\"cwd\":\"$R\",\"agent_id\":\"$f\",\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Bash\",\"tool_input\":$LS,$OK_RESULT,\"tool_use_id\":\"toolu_1\"}"
done
p post-handed "{\"session_id\":\"$S\",\"transcript_path\":\"$W/h-run.jsonl\",\"cwd\":\"$R\",\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Bash\",\"tool_input\":$LS,$OK_RESULT,\"tool_use_id\":\"toolu_1\"}"

# ================================================================================
# The cases
# ================================================================================
ENVF="CLAUDE_ENV_FILE=$B/env.sh"
TOOLS="TRACE_CONFIG=scripts/tools.config.sh"
OFF="TRACE_CONFIG=scripts/trace.config.sh"
BROKEN="TRACE_CONFIG=scripts/broken.config.sh"

session_start_cases() {
	GROUP=session-start CASE_N=0
	c "a startup, its model and the env file" "0 session.start" "$ENVF" session-start:start
	c "the same payload pretty-printed" "0 session.start" "$ENVF" session-start:start-pretty
	c "no env file named, no model" "0 session.start" "" session-start:start-plain
	c "an env file that already holds lines" "0 session.start" "$ENVF" '!echo "export KEPT=1" >"$B/env.sh"' session-start:start
	c "an env file that cannot be written, its stderr the shell's own words" "0 session.start" "@nostderr CLAUDE_ENV_FILE=$B/no/such/env.sh" session-start:start
	c "a compaction, its transcript under the home directory" "0 session.start" "$ENVF" session-start:start-compact
	c "a hostile session id reaches neither file" "0 session.start" "$ENVF" session-start:start-hostile
	c "no session id" "0 session.start" "$ENVF" session-start:start-noid
	c "a hostile model is not exported" "0 session.start" "$ENVF" session-start:start-bad-model
	c "a model of 128 characters" "0 session.start" "$ENVF" session-start:start-model-128
	c "a model of 129 characters" "0 session.start" "$ENVF" session-start:start-model-129
	c "behind by more than the threshold: both streams say it" "0 session.start" "TRACE_BEHIND_WARN=1" session-start:start
	c "behind by exactly the threshold: nothing said" "0 session.start" "TRACE_BEHIND_WARN=2" session-start:start
	c "a threshold of 0" "0 session.start" "TRACE_BEHIND_WARN=0" session-start:start
	c "a malformed threshold is named and ignored" "0 session.start" "TRACE_BEHIND_WARN=07" session-start:start
	c "a threshold from the policy file" "0 session.start" "TRACE_CONFIG=scripts/full.config.sh" session-start:start
	c "an empty environment threshold wins over the file's" "0 session.start" "TRACE_CONFIG=scripts/full.config.sh TRACE_BEHIND_WARN=" session-start:start
	c "the linked worktree's own hook names the root checkout" "0 session.start" "@at=worktree/x TRACE_BEHIND_WARN=1" session-start:start
	c "run from a directory outside the repository" "0 session.start" "@cwd=$SCRATCH $ENVF" session-start:start
	c "a resume after a killed run records that run's end" "0 session.start,session.usage,session.end,session.start" "" session-start:start-plain subagent-stop:stop-phantom session-start:start-resume
	c "a resume after a killed run whose transcript is gone" "0 session.start,session.usage,session.end,session.start" "" session-start:start-plain session-start:start-resume-gone
	c "a resume after a clean end records none" "0 session.start,session.usage,session.end,session.start" "" session-start:start-plain session-end:end-first session-start:start-resume
	c "a resume of a session the trace never saw" "0 session.start" "" session-start:start-resume
	c "an emit after the start carries its session" "0 session.start,note" "" session-start:start '!TRACE_QUIET=1 sh scripts/trace.sh emit kind=note reason=later'
	c "tracing off: the export and the behind note stay" "0 -" "$OFF $ENVF TRACE_BEHIND_WARN=1" session-start:start
	c "tracing off, a hostile id" "0 -" "$OFF $ENVF" session-start:start-hostile
	c "a policy the trace refuses, said once" "0 -" "$BROKEN $ENVF" session-start:start
	c "a run already in the environment" "0 session.start" "TRACE_RUN=$RUN_A TRACE_PARENT=$RUN_B" session-start:start
	for _x in empty not-json empty-object; do c "the payload $_x" "0 session.start" "$ENVF" "session-start:$_x"; done
}

session_end_cases() {
	GROUP=session-end CASE_N=0
	c "one session's usage, then its end" "0 session.usage,session.end" "" session-end:end
	c "a reason left unstated" "0 session.usage,session.end" "" session-end:end-clear
	c "a resumed session's second end counts only what is new" "0 session.usage,session.end,session.usage,session.end" "" \
		'!cp "$W/resumed-first.jsonl" "$B/growing.jsonl"' session-end:end-growing \
		'!cat "$W/resumed-rest.jsonl" >>"$B/growing.jsonl"' session-end:end-growing
	c "a second end with nothing new" "0 session.usage,session.end,session.usage,session.end" "" session-end:end-first session-end:end-first
	c "a compacted session's rollup gap" "0 session.usage,session.usage,session.end" "" session-end:end-compacted
	c "and the gap is not recorded twice" "0 session.usage,session.usage,session.end,session.usage,session.end" "" session-end:end-compacted session-end:end-compacted
	c "a forked session" "0 session.usage,session.end" "" session-end:end-forked
	c "a session with thinking blocks" "0 session.usage,session.end" "" session-end:end-thinking
	c "a last line still being written" "0 session.usage,session.end" "" \
		'!cp "$W/resumed-first.jsonl" "$B/growing.jsonl"; printf "{\"type\":\"assis" >>"$B/growing.jsonl"' session-end:end-growing
	c "a transcript whose shape drifted" "0 session.usage,session.end" "" session-end:end-drift
	c "a transcript that is gone" "0 session.usage,session.end" "" session-end:end-gone
	c "no transcript named" "0 session.usage,session.end" "" session-end:end-none
	c "a transcript with no usage yet" "0 session.usage,session.end" "" session-end:end-no-usage
	c "a transcript under the home directory" "0 session.usage,session.end" "" '!cp "$W/transcript.jsonl" "$HOME/main.jsonl"' session-end:end-tilde
	c "a session id show could never match" "0 session.usage,session.end" "" session-end:end-hostile
	c "no node" "0 session.usage,session.end" "@nonode" session-end:end
	c "phantom stops are counted once" "0 session.usage,session.end,session.usage,session.end" "" \
		subagent-stop:stop-phantom subagent-stop:stop-phantom session-end:end-first session-end:end-first
	c "calls that never returned are swept as denied" "0 session.usage,tool.use,tool.use,session.end" "$TOOLS" \
		tool-pre:pre tool-pre:pre-2 session-end:end
	c "an earlier end's unfinished sweep is finished" "0 session.usage,tool.use,session.end" "$TOOLS" \
		tool-pre:pre '!mv "$T/claude-code/'"$S"'.pending" "$T/claude-code/'"$S"'.pending.99"' session-end:end
	c "the run handed on the prompt's first line, and not to the denials" "0 session.usage,tool.use,session.end" "$TOOLS" tool-pre:pre session-end:end-handed
	c "a run in the environment wins over the one handed" "0 session.usage,session.end" "TRACE_RUN=$RUN_B" session-end:end-handed
	c "an empty run in the environment is no run" "0 session.usage,session.end" "TRACE_RUN=" session-end:end-handed
	c "the run open in the root checkout" "0 run.start,session.usage,session.end" "" '!sh scripts/trace.sh begin implement' session-end:end
	c "another session's pointer does not answer for this end" "0 session.start,session.usage,session.end" "" \
		'!echo "{\"session_id\":\"other-1\"}" >"$B/o.json"' session-start:start-resume session-end:end-first
	c "tracing off" "0 -" "$OFF" session-end:end
	c "a policy the trace refuses, said once" "0 -" "$BROKEN" session-end:end
	for _x in empty not-json empty-object; do c "the payload $_x" "0 session.usage,session.end" "" "session-end:$_x"; done
}

subagent_stop_cases() {
	GROUP=subagent-stop CASE_N=0
	WAIT="TRACE_AGENT_WAIT_MS"
	c "a stop with no spawn line" "0 agent.stop" "" subagent-stop:stop
	c "the run and the spawn line handed" "0 agent.stop" "" subagent-stop:stop-h-run
	c "a run with its parent, no domain and no ticket" "0 agent.stop" "" subagent-stop:stop-h-run-parent
	c "a spawn line with no run records its ticket" "0 agent.stop" "" subagent-stop:stop-h-first
	c "a malformed run line hides the line under it" "0 agent.stop" "" subagent-stop:stop-h-bad-run
	c "a malformed spawn line" "0 agent.stop" "" subagent-stop:stop-h-bad-spawn
	c "the lines further down the prompt" "0 agent.stop" "" subagent-stop:stop-h-late
	c "a prompt of content blocks" "0 agent.stop" "" subagent-stop:stop-h-blocks
	c "a run in the environment wins" "0 agent.stop" "TRACE_RUN=$RUN_B" subagent-stop:stop-h-run
	c "the run open in the worktree the cwd names, on this session's stack" "0 run.start,run.start,agent.stop" "" \
		'!sh scripts/trace.sh begin retro' '!cd worktree/x && TRACE_SESSION='"$S"' sh scripts/trace.sh begin implement' subagent-stop:stop-wt
	c "a nested run and its parent there" "0 run.start,run.start,agent.stop" "" \
		'!cd worktree/x && TRACE_SESSION='"$S"' sh scripts/trace.sh begin implement && TRACE_SESSION='"$S"' sh scripts/trace.sh begin tdd' subagent-stop:stop-wt
	c "an idle worktree never borrows the root's run" "0 run.start,agent.stop" "" '!sh scripts/trace.sh begin retro' subagent-stop:stop-wt
	c "another session's run there is not this stop's" "0 run.start,agent.stop" "" \
		'!cd worktree/x && TRACE_SESSION=other sh scripts/trace.sh begin implement' subagent-stop:stop-wt
	c "a payload with no session reads the checkout's own stack" "0 run.start,agent.stop" "TRACE_SESSION=inherited" \
		'!cd worktree/x && TRACE_SESSION= sh scripts/trace.sh begin implement' subagent-stop:stop-nosession
	c "a relative cwd is the hook's own directory" "0 run.start,agent.stop" "@cwd=$R/worktree/x" \
		'!cd worktree/x && TRACE_SESSION='"$S"' sh scripts/trace.sh begin implement' subagent-stop:stop-dot
	c "no cwd on the payload" "0 run.start,agent.stop" "@cwd=$R/worktree/x" \
		'!cd worktree/x && TRACE_SESSION='"$S"' sh scripts/trace.sh begin implement' subagent-stop:stop-nocwd
	c "a cwd outside the repository leaves the root's run" "0 run.start,agent.stop" "" '!TRACE_SESSION='"$S"' sh scripts/trace.sh begin retro' subagent-stop:stop-elsewhere
	c "ids show could never match" "0 agent.stop" "" subagent-stop:stop-hostile
	c "a phantom stop writes no event and is counted" "0 -" "" subagent-stop:stop-phantom subagent-stop:stop-phantom
	c "no transcript named" "0 agent.stop" "" subagent-stop:stop-none
	c "a transcript that is a directory" "0 agent.stop" "" subagent-stop:stop-directory
	c "a second stop counts past the first's anchor" "0 agent.stop,agent.stop" "" \
		'!cp "$W/sub-head.jsonl" "$B/growing.jsonl"' subagent-stop:stop-growing '!cat "$W/sub-tail.jsonl" >>"$B/growing.jsonl"' subagent-stop:stop-growing
	c "a second stop with nothing new" "0 agent.stop,agent.stop" "" subagent-stop:stop subagent-stop:stop
	c "a run that ends on the hand-back tool" "0 agent.stop" "$WAIT=5000" subagent-stop:stop-handback
	c "messages written mid-stream" "0 agent.stop" "" subagent-stop:stop-snapshot
	c "a thinking block" "0 agent.stop" "$WAIT=5000" subagent-stop:stop-thinking
	c "a final message already there" "0 agent.stop" "$WAIT=5000" subagent-stop:stop
	c "a final message that lands while it waits" "0 agent.stop" "$WAIT=60000" \
		'!cp "$W/sub-head.jsonl" "$B/growing.jsonl"; (sleep 2; cat "$W/sub-tail.jsonl" >>"$B/growing.jsonl") >/dev/null 2>&1 &' subagent-stop:stop-growing
	c "a final message that never lands" "0 agent.stop" "$WAIT=150" subagent-stop:stop-head
	c "the bound from the policy file" "0 agent.stop" "TRACE_CONFIG=scripts/full.config.sh" subagent-stop:stop-head
	c "an empty environment bound wins over the file's" "0 agent.stop" "TRACE_CONFIG=scripts/full.config.sh $WAIT=" subagent-stop:stop-head
	c "a bound of 0 is no wait" "0 agent.stop" "$WAIT=0" subagent-stop:stop-head
	for _x in 0100 1s 123456; do c "the malformed bound $_x is refused, and said" "0 agent.stop" "$WAIT=$_x" subagent-stop:stop-head; done
	c "a transcript whose shape drifted" "0 agent.stop" "" subagent-stop:stop-drift
	c "a transcript with no usage yet" "0 agent.stop" "" subagent-stop:stop-no-usage
	c "no node" "0 agent.stop" "@nonode" subagent-stop:stop
	c "tracing off: a malformed bound is not said" "0 -" "$OFF $WAIT=1s" subagent-stop:stop
	c "a policy the trace refuses, said once" "0 -" "$BROKEN" subagent-stop:stop
	for _x in empty not-json empty-object; do c "the payload $_x" "0 agent.stop" "" "subagent-stop:$_x"; done
}

spawn_guard_cases() {
	GROUP=spawn-guard CASE_N=0
	for _x in good run t2 skill32 rev; do c "the spawn $_x passes" "0 -" "" "spawn-guard:sp-$_x"; done
	c "a call that is no spawn passes" "0 -" "" spawn-guard:sp-read
	c "a spawn with no prompt passes" "0 -" "" spawn-guard:sp-noprompt
	for _x in none task bad-run second tier extra tab zero t1 t7 skill33 noids; do
		c "the spawn $_x is refused" "2 note" "" "spawn-guard:sp-$_x"
	done
	for _x in planner default hostile quoted; do
		c "a reviewer spawn on another type is refused: $_x" "2 note" "" "spawn-guard:sp-rev-$_x"
	done
	c "where no reviewer type is wired it passes" "0 -" "@at=plain" spawn-guard:sp-rev-planner
	c "and a spawn with no line there is still refused" "2 note" "@at=plain" spawn-guard:sp-none
	c "a refusal carries the run in the environment" "2 note" "TRACE_RUN=$RUN_A" spawn-guard:sp-none
	c "no node: the guard needs none" "2 note" "@nonode" spawn-guard:sp-none
	c "tracing off: every spawn passes" "0 -" "$OFF" spawn-guard:sp-none
	c "a policy the trace refuses: every spawn passes, silently" "0 -" "$BROKEN" spawn-guard:sp-none
	for _x in empty not-json empty-object; do c "the payload $_x passes" "0 -" "" "spawn-guard:$_x"; done
}

tool_pre_cases() {
	GROUP=tool-pre CASE_N=0
	c "a call leaves its marker" "0 -" "$TOOLS" tool-pre:pre
	c "two calls, two markers, the head scrubbed to one line" "0 -" "$TOOLS" tool-pre:pre tool-pre:pre-2
	c "a head cut at 512 bytes" "0 -" "$TOOLS" tool-pre:pre-big
	c "the switch in the environment" "0 -" "TRACE_TOOLS=1" tool-pre:pre
	c "the switch off, as shipped" "0 -" "" tool-pre:pre
	c "an empty switch in the environment wins over the file's" "0 -" "$TOOLS TRACE_TOOLS=" tool-pre:pre
	for _x in dot climb long session tool noinput; do c "the payload $_x leaves no marker" "0 -" "$TOOLS" "tool-pre:pre-$_x"; done
	c "no node, no marker" "0 -" "$TOOLS @nonode" tool-pre:pre
	c "run from a directory outside the repository" "0 -" "$TOOLS @cwd=$SCRATCH" tool-pre:pre
	c "tracing off" "0 -" "$OFF TRACE_TOOLS=1" tool-pre:pre
	c "a policy the trace refuses, silently" "0 -" "$BROKEN" tool-pre:pre
	for _x in empty not-json empty-object; do c "the payload $_x" "0 -" "$TOOLS" "tool-pre:$_x"; done
}

tool_pre_guard_cases() {
	GROUP=tool-pre-guard CASE_N=0
	for _x in ls kill-own quoted read nocommand truncated; do c "a sub-agent's $_x passes" "0 -" "" "tool-pre-guard:g-$_x"; done
	for _x in pkill killall kill-pgrep xargs kill-name substituted path multiline hostile; do
		c "a sub-agent's $_x is refused" "2 note" "" "tool-pre-guard:g-$_x"
	done
	c "the operator's own pkill passes" "0 -" "" tool-pre-guard:g-operator
	for _x in wait wait-sub wait-long; do c "the loop $_x is refused" "2 note" "" "tool-pre-guard:g-$_x"; done
	for _x in wait-for wait-name wait-bounded; do c "the command $_x passes" "0 -" "" "tool-pre-guard:g-$_x"; done
	c "no node: a sub-agent's call naming pkill is refused unread" "2 note" "@nonode" tool-pre-guard:g-quoted
	c "no node: a sub-agent's other call passes" "0 -" "@nonode" tool-pre-guard:g-ls
	c "no node: the operator's loop passes" "0 -" "@nonode" tool-pre-guard:g-wait
	c "tracing off still refuses" "2 -" "$OFF" tool-pre-guard:g-pkill
	c "a policy the trace refuses still refuses the call" "2 -" "$BROKEN" tool-pre-guard:g-pkill
	for _x in empty not-json empty-object; do c "the payload $_x passes" "0 -" "" "tool-pre-guard:$_x"; done
}

tool_post_cases() {
	GROUP=tool-post CASE_N=0
	c "a call: one event, two blobs" "0 tool.use" "$TOOLS" tool-post:post
	c "the call's own marker goes, and no other" "0 tool.use" "$TOOLS" tool-pre:pre tool-pre:pre-2 tool-post:post
	c "a result far over the line cap" "0 tool.use" "$TOOLS" tool-post:post-big
	c "a failed call: its first non-empty line is the reason" "0 tool.use" "$TOOLS" tool-post:post-fail
	c "a reason cut at 300 characters" "0 tool.use" "$TOOLS" tool-post:post-fail-long
	c "control characters in an error" "0 tool.use" "$TOOLS" tool-post:post-fail-control
	c "an error that is no text" "0 tool.use" "$TOOLS" tool-post:post-fail-object
	c "an unknown event with a result" "0 tool.use" "$TOOLS" tool-post:post-other
	c "an unknown event with an error" "0 tool.use" "$TOOLS" tool-post:post-other-error
	c "a result that quotes the payload's keys" "0 tool.use" "$TOOLS" tool-post:post-quoting
	c "a DEL in the input" "0 tool.use" "$TOOLS" tool-post:post-del
	for _x in id id-257 tool tool-long; do c "the payload $_x is refused in one event" "0 tool.use" "$TOOLS" "tool-post:post-$_x"; done
	c "an id of 256 characters is kept" "0 tool.use" "$TOOLS" tool-post:post-id-256
	c "a session id show could never match is left out" "0 tool.use" "$TOOLS" tool-post:post-session
	c "a payload with no result drops its marker and says so" "0 tool.use" "$TOOLS" tool-pre:pre tool-post:post-drift
	c "an id that carries a newline" "0 tool.use" "$TOOLS" tool-post:post-newline
	c "the run handed to the session" "0 tool.use" "$TOOLS" tool-post:post-handed
	c "a sub-agent's call carries its own run" "0 tool.use" "$TOOLS" tool-post:post-agent-a9
	c "a sub-agent handed none never borrows the session's" "0 tool.use" "$TOOLS" tool-post:post-agent-none9
	c "a sub-agent that cannot be named" "0 tool.use" "$TOOLS" "tool-post:post-agent-a;9"
	c "the run open in the root checkout" "0 run.start,tool.use" "$TOOLS" '!sh scripts/trace.sh begin implement' tool-post:post
	c "the switch in the environment" "0 tool.use" "TRACE_TOOLS=1" tool-post:post
	c "the switch off, as shipped" "0 -" "" tool-post:post
	c "no node, said on the event" "0 tool.use" "$TOOLS @nonode" tool-post:post
	c "tracing off" "0 -" "$OFF TRACE_TOOLS=1" tool-post:post
	c "a policy the trace refuses, silently" "0 -" "$BROKEN" tool-post:post
	for _x in empty not-json empty-object; do c "the payload $_x" "0 tool.use" "$TOOLS" "tool-post:$_x"; done
}

session_cases() {
	GROUP=session CASE_N=0
	c "a start, a run, a refused spawn, a denied call, two calls, two stops and the end" \
		"0 session.start,run.start,note,tool.use,tool.use,agent.stop,session.usage,tool.use,session.end" "$TOOLS $ENVF" \
		session-start:start '!TRACE_SESSION='"$S"' sh scripts/trace.sh begin implement' \
		tool-pre:pre spawn-guard:sp-none tool-post:post tool-pre:pre-2 tool-pre-guard:g-ls tool-post:post-2 \
		tool-pre:pre-big subagent-stop:stop-phantom subagent-stop:stop-h-first session-end:end
}

# --- R3 ------------------------------------------------------------------------
PHASE=prog PHASE_AS=program
banner "R3 the-programs-session-start-does-what-the-sh-hook-did"
session_start_cases
banner "R3 the-programs-session-end-does-what-the-sh-hook-did"
session_end_cases
banner "R3 the-programs-subagent-stop-does-what-the-sh-hook-did"
subagent_stop_cases
banner "R3 the-programs-spawn-guard-refuses-what-the-sh-hook-refused"
spawn_guard_cases
banner "R3 the-programs-tool-pre-does-what-the-sh-hook-did"
tool_pre_cases
banner "R3 the-programs-tool-pre-guard-refuses-what-the-sh-hook-refused"
tool_pre_guard_cases
banner "R3 the-programs-tool-post-does-what-the-sh-hook-did"
tool_post_cases
banner "R3 the-programs-hooks-together-trace-one-session-as-the-sh-hooks-did"
session_cases

# --- R2 helpers -----------------------------------------------------------------
install_line() { printf "x %s: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" "$1"; }
guard_of() { printf 'command -v agentic-sdlc >/dev/null 2>&1 || { echo "%s" >&2; exit 127; };' "$(install_line "$1")"; }
code_of() { sed '1d' "$1" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$'; }
# is_forward <stem> — 0 when the hook's file is its shebang, comments, blanks
# and one code line: ruling 5's for a guard; for an observer, one that opens
# with ruling 5's guard and runs `agentic-sdlc <stem>` (assumption 1).
is_forward() {
	_if_f="$ROOT/$HOOKS_REL/$1.sh"
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(code_of "$_if_f")
	[ "$(printf '%s\n' "$_if_code" | wc -l | tr -d ' ')" = 1 ] || return 1
	case " $GUARDS " in
	*" $1 "*) [ "$_if_code" = "$(guard_of "$1") AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $1 \"\$@\"" ] ;;
	*) case $_if_code in "$(guard_of "$1")"*"agentic-sdlc $1 \"\$@\""*) ;; *) return 1 ;; esac ;;
	esac
}
all_forward() {
	for _af in $STEMS; do is_forward "$_af" || return 1; done
}

banner "R3 each-hooks-forward-gives-what-the-program-gives"
if all_forward; then
	PHASE=fwd PHASE_AS=forward
	session_start_cases
	session_end_cases
	subagent_stop_cases
	spawn_guard_cases
	tool_pre_cases
	tool_pre_guard_cases
	tool_post_cases
	session_cases
else
	fail "the seven hooks are not yet the forward, so their files run the sh bodies, not the program"
fi

# one_forward <stem> <path> — this tree's hook file on a payload it acts on,
# tracing on, with that PATH: sets OF_ST, and leaves $SCRATCH/of.out, of.err
# and, in OF_LEFT, whatever it left.
one_forward() {
	set_case "$TOOLS $ENVF"
	C_PATH=$2
	case $1 in
	session-start) _of_p=start ;;
	session-end) _of_p=end ;;
	subagent-stop) _of_p=stop ;;
	spawn-guard) _of_p=sp-none ;;
	tool-pre-guard) _of_p=g-pkill ;;
	*) _of_p=${1#tool-} ;;
	esac
	mv "$SCRATCH/side.prog" "$R"
	mkdir -p "$BOX/home" "$BOX/tmp" "$B"
	(cd "$R" && hermetic sh "$R/$HOOKS_REL/$1.sh") <"$PAY/$_of_p.json" >"$SCRATCH/of.out" 2>"$SCRATCH/of.err"
	OF_ST=$?
	OF_LEFT=$(left)
	mv "$R" "$SCRATCH/side.prog"
	OF_N=$((${OF_N:-0} + 1))
	mv "$BOX" "$SCRATCH/used/one-$OF_N"
}
of_said() { echo "exit $OF_ST, stdout '$(head -2 "$SCRATCH/of.out")', stderr '$(head -3 "$SCRATCH/of.err" | tr '\n' '|')', left '$(printf '%s' "$OF_LEFT" | head -3 | cut -c1-200)'"; }

banner "R3 a-program-too-old-to-know-an-observer-never-blocks-the-session"
for s in $OBSERVERS; do
	one_forward "$s" "$OLDPROG_PATH"
	if [ "$OF_ST" != 0 ] && [ "$OF_ST" != 2 ] && [ ! -s "$SCRATCH/of.out" ] && [ -z "$OF_LEFT" ] && grep -q 'install\.sh' "$SCRATCH/of.err"; then
		pass "$s.sh on an older program: exit $OF_ST, no block, the reinstall named, nothing written"
	else
		fail "$s.sh on an older program: want an exit other than 0 and 2, install.sh named on stderr, nothing on stdout, nothing written — got $(of_said)"
	fi
done
for s in $GUARDS; do
	one_forward "$s" "$OLDPROG_PATH"
	if [ "$OF_ST" = 2 ] && [ ! -s "$SCRATCH/of.out" ] && [ -z "$OF_LEFT" ] && grep -q '^usage: agentic-sdlc' "$SCRATCH/of.err"; then
		pass "$s.sh on an older program refuses with the program's usage, as the root guard does"
	else
		fail "$s.sh on an older program: want the program's own usage and exit 2, nothing written — got $(of_said)"
	fi
done

# --- R2 ------------------------------------------------------------------------
banner "R2 each-hooks-file-is-the-forward-and-with-no-program-names-the-install"
for s in $STEMS; do
	is_forward "$s" && pass "$s.sh is the forward: one guarded line, no sh body" ||
		fail "$s.sh is not the forward — its sh body is still there ($(code_of "$ROOT/$HOOKS_REL/$s.sh" | wc -l | tr -d ' ') code lines)"
	one_forward "$s" "$NOPROG_PATH"
	if [ "$OF_ST" = 127 ] && [ ! -s "$SCRATCH/of.out" ] && [ "$(cat "$SCRATCH/of.err")" = "$(install_line "$s")" ] && [ -z "$OF_LEFT" ]; then
		pass "$s.sh with no program: the one install line, exit 127, nothing written"
	else
		fail "$s.sh with no program: want exit 127, the one line '$(install_line "$s")' and nothing written — got $(of_said)"
	fi
done

banner "R2 the-inventory-lists-each-hook-rust-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
for s in $STEMS; do
	grep -qx "$HOOKS_REL/$s\.sh 5 rust" "$INV" && pass "the inventory lists $s.sh wave 5 rust" ||
		fail "the inventory does not list $s.sh as '5 rust': $(grep "^$HOOKS_REL/$s\.sh " "$INV")"
done
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi

# suite <file> — the suite, as the tree has it, with the built program first on PATH and
# every agent CLI a stand-in; its FAIL lines are left in SUITE_FAILS.
suite() {
	_su_log="$SCRATCH/suite-$1.log"
	env PATH="$SUITE_PATH" AGENTIC_SDLC_FEED=off sh "$ROOT/tests/$1" >"$_su_log" 2>&1 </dev/null
	_su_st=$?
	SUITE_FAILS=$(sed -n 's/^  FAIL  //p' "$_su_log")
	return "$_su_st"
}
suite_why() {
	printf '%s\n' "$SUITE_FAILS" | head -8 | cut -c1-300 | sed 's/^/        | /'
	tail -3 "$_su_log" | cut -c1-300 | sed 's/^/        | /'
}

banner "R2 the-settings-call-each-hook-with-the-same-command-and-the-fragment-names-each"
cmds_of() { grep '"command"' "$1" | grep "/hooks/$2\.sh" | sed 's/^[[:space:]]*//; s/,$//'; }
for s in $STEMS; do
	was=$(cmds_of "$REF/.claude/settings.json" "$s")
	[ -n "$was" ] && [ "$was" = "$(cmds_of "$ROOT/.claude/settings.json" "$s")" ] && pass "the settings still run $s.sh with the same command" ||
		fail "the settings' command for $s.sh moved: '$was' at REF_COMMIT, '$(cmds_of "$ROOT/.claude/settings.json" "$s")' now"
done
# The release ticket folds the fragment into VERSION's history note and deletes
# it, so a released tree is judged by that note.
FRAG="$ROOT/.unreleased/T-128.md"
if [ -f "$FRAG" ]; then
	for s in $STEMS; do
		if grep -q "^  $HOOKS_REL/$s\.sh\$" "$ROOT/VERSION"; then
			grep -qx "Moves: $HOOKS_REL/$s.sh" "$FRAG"
		else
			grep '^Non-manifest:' "$FRAG" | grep -qF "$s.sh" && ! grep -q "^Moves: .*$s\.sh" "$FRAG"
		fi && pass "the fragment names $s.sh on the line its place in VERSION asks for" ||
			fail "the fragment does not name $s.sh — on a 'Moves:' line when VERSION lists it, a 'Non-manifest:' line when it does not"
	done
elif grep -q 'T-128' "$ROOT/VERSION"; then
	pass "the fragment is folded into the release: VERSION names T-128"
else
	fail ".unreleased/T-128.md is missing: the port changes seven shipped hooks and lands unreleased (the kit's ADR-0053)"
fi
suite self-host.test.sh && pass "tests/self-host.test.sh is green" || { fail "tests/self-host.test.sh is red:"; suite_why; }

# --- R1 ------------------------------------------------------------------------
# The FAIL lines tests/trace-hooks.test.sh prints when it finds no sh line to
# edit or read in a hook's file: see assumption 3.
SOURCE_FAILS="guard off (end): the edit did not change session-end.sh — the guard has moved
guard off (stop): the edit did not change subagent-stop.sh — the guard has moved
guard off (start): the edit did not change session-start.sh — the guard has moved
guard off (refusal): the edit did not change session-start.sh — the guard has moved
no model filter found in session-start.sh"

# against_forward <file> — that suite passes, judged only once it is the
# program it judges.
against_forward() {
	if ! all_forward; then
		fail "tests/$1: the hooks are not yet the forward, so the suite judges the sh bodies, not the program"
	elif suite "$1"; then
		pass "tests/$1 passes against the forward"
	elif [ "$1" = trace-hooks.test.sh ] && [ -n "$SUITE_FAILS" ] && ! printf '%s\n' "$SUITE_FAILS" | grep -qvxF "$SOURCE_FAILS"; then
		pass "tests/$1 fails, against the forward, only on its checks that read a hook's sh source"
	else
		fail "tests/$1 fails against the forward:"
		suite_why
	fi
}

banner "R1 the-trace-hook-and-agent-harness-suites-pass-against-the-forward"
for s in trace-hooks agent-harness; do against_forward "$s.test.sh"; done

banner "R1 each-other-suite-that-drives-or-reads-the-hooks-passes-against-the-forward"
# The spawn guard and the library's reader, the library's copy beside the root
# guard, the trace's scan of the hooks' words, the hooks in a bootstrapped
# project, and the inventory's own two suites.
for s in skill-phase.test.sh trace-skills.test.sh root-guard.test.sh acceptance-tripwires.test.sh trace.test.sh adapters-demo.sh \
	port-inventory.test.sh port-inventory-edges.test.sh; do
	against_forward "$s"
done

banner "No agent CLI was called"
[ ! -e "$AGENT_CALLS" ] && pass "none" || fail "an agent CLI was called: $(head -1 "$AGENT_CALLS")"

t_done "port-trace-hooks"
