#!/bin/sh
# tests/port-skill-dispatch.test.sh — wave 4's skill dispatcher, moved into
# the program (PRD-18, T-124; port/R1, port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM PRINTS THE SH TOOL'S LINES (port/R3). `agentic-sdlc
#   skill-dispatch-kit` — ruling 5's subcommand for the file
#   `scripts/skill-dispatch.kit.sh`, its dots turned into hyphens — takes the
#   sh tool's arguments and gives its stdout, stderr and exit status byte for
#   byte, and leaves the same files behind: the hand-back states it stages
#   under the checkout's git dir (`skill-review/`, `skill-verify/`,
#   `skill-cascade/`, `skill-cascade-author`), the commits and the working
#   tree of the worktree a cascade ran in, and the trace events it wrote.
#   THE REFERENCE is the sh tool as it was before the port: `scripts/` at
#   REF_COMMIT (main, T-105 and T-116 landed, before T-124), extracted with
#   git.
#
#   The dispatcher finds everything from where ITS FILE lives — the tier
#   resolver, the agent dispatcher, the trace, the stamp reader, the skills
#   and the review worker's contract — so each side runs in a sandbox of its
#   own: `kit/` (the reference's `scripts/`, or this tree's, beside this
#   tree's `.agents/` and the same stand-in policy files), `proj/` (a fixture
#   repository with linked worktrees, built commit for commit alike on both
#   sides, so every sha matches) and `trace/`. The agent harness is a stand-in
#   that echoes its arguments and the prompt it was handed, and commits the
#   rung's work when a case asks it to; `gh` and `factory` are stand-ins too.
#   No network, no real model, no transient scope: the budget is inherited.
#   Both sides have the program first on PATH: the reference's own callees
#   (the stamp reader, the trace's writer, the check-table reader) forward
#   to it already. The sandbox's path is written `SB` on both sides, a
#   scratch name's random suffix `XXXXXX`, and in the trace a timestamp `TS`
#   and a run id `RUN`.
#
# - THE PROGRAM NEVER SOURCES THE TIER RESOLVER (port/R2: the sh body is
#   gone). The ticket: it asks the resolver, still in sh, through its command
#   line. The resolver in the sandbox carries a tripwire that logs `$0` each
#   time it is read: a command line runs it as `…/agents.lib.sh` (or through
#   the kit wrapper and the agent dispatcher, which source it themselves);
#   anything else read it into the dispatcher. The reference trips it — the
#   sh tool sources it for the tier names — which proves the wire.
#
# - THE FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh
#   scripts/skill-dispatch.kit.sh` gives what the program run directly gives,
#   on the same cases.
#
# - THE SH FILE IS THE FORWARD (port/R2). The tool's file is its shebang,
#   comments, blanks and the one guarded exec line of docs/specs/port.md's
#   ruling 5; the inventory lists it `4 rust` and holds the tree.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). Each suite that drives the
#   dispatcher — the phase, cascade and vocabulary-policy suites — runs
#   unchanged with the program first on PATH, once the file is the forward.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME and TMPDIR,
# no agent-harness marker, no TRACE_* but what a case sets, the budget
# inherited, fixed git identities and dates, and git held below the scratch
# directory. The program is built here, from this tree, by tests/lib.sh's
# t_build_program: no cargo, or a failed build, FAILS every case naming why —
# never a skip. REF_COMMIT must be reachable: a shallow clone fails the
# reference banner, naming why. Before the replay, the reference replays
# itself in a second sandbox: a case that is not deterministic fails there,
# never as a port defect.
#
# One banner per acceptance test, each named on T-124's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-skill-dispatch.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=dcf68f8b7c64b07c789da8c6c5b2c6434aa2c664
TOOL=skill-dispatch.kit
SUB=skill-dispatch-kit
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
# directory holding an executable <name> taken out: this machine may have one
# installed.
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
NOPROG_PATH=$(path_without agentic-sdlc)
PROGDIR="$SCRATCH/progbin"
mkdir -p "$PROGDIR"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
WITHPROG_PATH="$PROGDIR:$NOPROG_PATH"

# The stand-ins every sandbox shares, first on PATH so they shadow any real
# one: `gh` answers a PR body from a file, and `factory stamp` answers a
# factory ticket's stamp; both log their calls. No policy names a real agent
# CLI, and the inherited budget never reaches systemd-run.
STUBBIN="$SCRATCH/stubbin"
mkdir -p "$STUBBIN"
cat >"$STUBBIN/gh" <<'EOF'
#!/bin/sh
printf 'gh %s\n' "$*" >>"$SB/gh-calls"
[ -f "$SB/pr-body" ] || { echo "HTTP 502: Bad gateway" >&2; exit 1; }
cat "$SB/pr-body"
EOF
cat >"$STUBBIN/factory" <<'EOF'
#!/bin/sh
printf 'factory %s\n' "$*" >>"$SB/gh-calls"
printf 'Tier: planner\nConfidence: high\n'
EOF
# The agent harness: echoes what it was handed; with FIXTURE_COMMIT set and a
# git checkout for its working directory, does the rung's "work" — the model
# it ran on, into work.txt — and commits it; exits FIXTURE_EXIT.
cat >"$STUBBIN/stub-agent-harness" <<'EOF'
#!/bin/sh
echo "ARGV: $*"
model=''
while [ $# -gt 0 ]; do
	[ "$1" = --model ] && model=$2
	shift
done
echo "STDIN-BEGIN"
cat
echo "STDIN-END"
if [ -n "${FIXTURE_COMMIT:-}" ] && git rev-parse --git-dir >/dev/null 2>&1; then
	echo "$model" >work.txt
	git add work.txt && git commit -qm "work by $model"
fi
exit "${FIXTURE_EXIT:-0}"
EOF
# No real agent CLI is ever reached: each name a policy could map is a
# stand-in that refuses, loudly, and logs that it was called.
for _cli in claude codex gemini opencode cursor-agent aider systemd-run; do
	cat >"$STUBBIN/$_cli" <<CLI
#!/bin/sh
echo "x port-skill-dispatch: a real $_cli was called" >&2
echo "$_cli \$*" >>'$SCRATCH/real-cli-calls'
exit 99
CLI
	chmod +x "$STUBBIN/$_cli"
done
chmod +x "$STUBBIN/gh" "$STUBBIN/factory" "$STUBBIN/stub-agent-harness"
CASE_BASE_PATH="$STUBBIN:$NOPROG_PATH"

HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# hermetic <cmd…> — the command with this suite's environment: the program and
# the stand-ins first on PATH, no agent-harness marker, the budget inherited
# (nothing opened), fixed git identities and dates, git never looking above
# the scratch directory. CASE_SELF picks the stand-in policy; CASE_ENV adds
# `NAME=value` words a case sets.
hermetic() {
	# shellcheck disable=SC2086  # CASE_ENV is NAME=value words, by construction
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET -u TRACE_CONFIG \
		-u AGENTIC_SDLC_SCRIPT -u AGENTS_CONFIG -u AGENT_SESSION_MODEL -u AGENT_UNREACHABLE_MODELS \
		-u AGENTS_TIER_QUIET -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u CLAUDE_CODE_ENTRYPOINT \
		-u CODEX_SANDBOX -u CODEX_THREAD_ID -u GEMINI_CLI -u AGENT_HARNESS_SELF \
		-u GH_TOKEN -u GITHUB_TOKEN -u VOCAB_CONFIG -u POLICY_BASE -u GIT_DIR -u GIT_WORK_TREE \
		PATH="$PROGDIR:$CASE_BASE_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		TMPDIR="$SB/tmp" SB="$SB" GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off \
		AGENT_DISPATCH_BUDGET_TASKS=4096 AGENT_DISPATCH_BUDGET_MEMORY_MIB=8192 \
		GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.invalid \
		GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.invalid \
		GIT_AUTHOR_DATE=2026-01-01T00:00:00Z GIT_COMMITTER_DATE=2026-01-01T00:00:00Z \
		AGENT_HARNESS_SELF="${CASE_SELF:-stub}" ${CASE_ENV:-} "$@"
}

# --- the reference: the sh tool before the port ---------------------------------
banner "Extract the sh tool as it was before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts | tar -x -C "$REF"; then
	pass "scripts/ at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
[ -f "$REF/scripts/$TOOL.sh" ] && ! grep -q 'exec agentic-sdlc' "$REF/scripts/$TOOL.sh" &&
	pass "the reference $TOOL.sh is an sh body" || fail "no sh body for $TOOL.sh at REF_COMMIT"

# ================================================================================
# The sandboxes
# ================================================================================
# make_sb <side> <scripts dir> — a sandbox: kit/ (its scripts/, this tree's
# .agents/, the stand-in policies, a factory project), kit-lonely/ (the
# dispatcher with no resolver beside it), proj/ (the fixture repository) and
# tmp/. Built the same way for every side; only the scripts differ.
make_sb() {
	_mk_sb="$SCRATCH/sb-$1"
	_mk_src=$2
	rm -rf "$_mk_sb"
	mkdir -p "$_mk_sb/kit" "$_mk_sb/kit-lonely/scripts" "$_mk_sb/tmp" "$_mk_sb/trace"
	cp -R "$_mk_src" "$_mk_sb/kit/scripts"
	cp -R "$ROOT/.agents" "$_mk_sb/kit/.agents"
	mkdir -p "$_mk_sb/kit/.factory"
	: >"$_mk_sb/kit/.factory/project.yaml"
	cp "$_mk_src/$TOOL.sh" "$_mk_src/agents.kit.sh" "$_mk_src/agents.kit.config.sh" "$_mk_sb/kit-lonely/scripts/"
	printf "TRACE_DIR=''\n" >"$_mk_sb/kit/scripts/trace.kit.config.sh"
	# The tripwire: every read of the resolver logs the name it was read by.
	{
		printf '%s\n' '#!/bin/sh'
		printf '%s\n' 'printf "%s\n" "$0" >>"${SB:-/nonexistent}/resolver-reads" 2>/dev/null || :'
		sed '1{/^#!/d;}' "$_mk_src/agents.lib.sh"
	} >"$_mk_sb/kit/scripts/agents.lib.sh"
	_mk_h="$STUBBIN/stub-agent-harness"
	_mk_p="$_mk_sb/kit/scripts"
	cat >"$_mk_p/agents.kit.stub.config.sh" <<CFG
AGENT_HARNESSES='stub other'
AGENT_HARNESS_STUB_CMD='$_mk_h --flag {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_HARNESS_OTHER_CMD='$_mk_h --other {model_flag} < {prompt_file}'
AGENT_HARNESS_OTHER_MODEL_FLAG='--model {model}'
AGENT_TIER_PLANNER='stub:model-for-planning'
AGENT_TIER_IMPLEMENTER='stub:model-for-building'
AGENT_TIER_IMPLEMENTER_TESTS='stub:model-for-testing'
AGENT_TIER_MECHANICAL='stub:model-mapped'
AGENT_TIER_REVIEWER='stub:model-for-reviewing'
AGENT_KIT_PROVIDER_STUB='provider-a'
AGENT_KIT_PROVIDER_OTHER='provider-b'
AGENT_KIT_VERIFIER_CANDIDATES='other:verifier-model-x'
CFG
	# Every reviewer value names no agent harness: the review is handed back.
	cat >"$_mk_p/agents.kit.insession.config.sh" <<CFG
AGENT_HARNESSES='stub'
AGENT_HARNESS_STUB_CMD='$_mk_h --flag {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_TIER_IMPLEMENTER='stub:model-for-building'
AGENT_TIER_REVIEWER='claude-reviewer-5-5'
AGENT_TIER_MECHANICAL='stub:model-mapped'
CFG
	# Nothing mapped: every spawn inherits.
	printf "AGENT_HARNESSES='stub'\nAGENT_HARNESS_STUB_CMD='%s < {prompt_file}'\n" "$_mk_h" \
		>"$_mk_p/agents.kit.sparse.config.sh"
	# The cascade, on harnessed models; and with an in-session cheap rung.
	cat "$_mk_p/agents.kit.stub.config.sh" >"$_mk_p/agents.kit.cascade.config.sh"
	printf "AGENT_CASCADE_MECHANICAL='stub:model-cheap'\n" >>"$_mk_p/agents.kit.cascade.config.sh"
	cat "$_mk_p/agents.kit.stub.config.sh" >"$_mk_p/agents.kit.handback.config.sh"
	printf "AGENT_CASCADE_MECHANICAL='claude-cheap-5-5'\n" >>"$_mk_p/agents.kit.handback.config.sh"
	# The cascade model is the mechanical tier's own: rung 2 escalates.
	cat "$_mk_p/agents.kit.stub.config.sh" >"$_mk_p/agents.kit.same.config.sh"
	printf "AGENT_CASCADE_MECHANICAL='stub:model-mapped'\n" >>"$_mk_p/agents.kit.same.config.sh"

	# proj/ — the fixture repository, its commits at fixed dates.
	_mk_r="$_mk_sb/proj"
	mkdir -p "$_mk_r/tests" "$_mk_r/scripts" "$_mk_r/docs/specs"
	(
		cd "$_mk_r" || exit 2
		export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
		export GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=fixture@example.invalid
		export GIT_AUTHOR_DATE=2026-01-01T00:00:00Z GIT_COMMITTER_DATE=2026-01-01T00:00:00Z
		git init -q -b main
		git config commit.gpgsign false
		git config core.hooksPath .git/no-such-hooks
		cat >tests/oracle.sh <<'EOF'
[ -n "${FIXTURE_ORACLE_RED:-}" ] && exit 1
[ -n "${FIXTURE_ORACLE_GREEN:-}" ] && exit 0
grep -qx model-mapped work.txt
EOF
		cat >scripts/guards.kit.sh <<'EOF'
[ -n "${FIXTURE_GUARD_RED:-}" ] && exit 1
exit 0
EOF
		printf 'touch pwned\n' >tests/pwn.sh
		printf '# Area\n\nR1. The thing SHALL be done.\n' >docs/specs/area.md
		printf 'base\n' >notes.txt
		git add -A && git commit -qm base
		git checkout -q -b feat
		printf 'base\nchange\n' >notes.txt
		printf 'test\n' >tests/new.test.sh
		git add -A && git commit -qm 'feat: the change under review'
		git checkout -q main
	)
}

# A ticket file per shape.
TK="$SCRATCH/tickets"
mkdir -p "$TK"
printf '## Acceptance\n\nthe oracle: `sh tests/oracle.sh`\n- done\n' >"$TK/oracle.md"
printf 'Tier: mechanical\nConfidence: high\n\n## Acceptance\n\nthe oracle: `sh tests/oracle.sh`\n- done\n' >"$TK/mech-oracle.md"
printf 'Tier: mechanical\n\n## Acceptance\n\n- done, no oracle\n' >"$TK/mech-none.md"
printf 'Tier: mechanical\n\n## Acceptance\n\nthe oracle: `sh tests/pwn.sh; true`\n' >"$TK/mech-evil.md"
printf 'Tier: mechanical\n\n**Acceptance.** the oracle: `sh scripts/check.sh`\n' >"$TK/mech-gate.md"
printf 'Tier: mechanical\n\n## Acceptance\n\nthe oracle: `sh tests/no-such.sh`\n' >"$TK/mech-absent.md"
printf 'Tier: planner\nDomain: content\n\nprose\n' >"$TK/planner.md"
printf 'Just prose, no stamp.\n' >"$TK/nostamp.md"
printf 'Tier: Implementor\n' >"$TK/badstamp.md"
printf 'The whole ticket body, for the spec slot.\nR1 is covered.\n' >"$TK/spec.md"
printf 'the file the caller wrote\n' >"$TK/caller-prompt.md"
# A PR body whose check table holds one pass row with a pin.
cat >"$TK/pr-body.md" <<'EOF'
Summary.

<!-- check-table -->
| Id | Tier | Result | Evidence |
| --- | --- | --- | --- |
| area/R1 | suite | pass | tests/new.test.sh::the thing@0000000 |
EOF

RUN_A=20261007T104205Z-4242-0a1b2c3d
RUN_P=20261007T090000Z-17-deadbeef

# ================================================================================
# The runner
# ================================================================================
# A case runs on one side at a time: SB is that side's sandbox, D runs the
# side's dispatcher, and every step's streams land under CASE_DIR. The case's
# settle step then writes what it left behind beside them, normalised.

# D <args…> — one dispatch, from CWD (or proj/), stdin from RUN_IN.
D() {
	STEP=$((STEP + 1))
	_d_p="$CASE_DIR/s$STEP"
	_d_kit="$SB/${CASE_KIT:-kit}"
	case "$SIDE" in
	prog*)
		(cd "${CWD:-$SB/proj}" && hermetic env AGENTIC_SDLC_SCRIPT="$_d_kit/scripts/$TOOL.sh" "$BIN" "$SUB" "$@") \
			<"${RUN_IN:-/dev/null}" >"$_d_p.out" 2>"$_d_p.err"
		;;
	*)
		(cd "${CWD:-$SB/proj}" && hermetic sh "$_d_kit/scripts/$TOOL.sh" "$@") \
			<"${RUN_IN:-/dev/null}" >"$_d_p.out" 2>"$_d_p.err"
		;;
	esac
	echo $? >"$_d_p.status"
	return 0
}

# trace_on — this side's twin names its trace directory; trace_emit seeds it.
trace_on() { printf "TRACE_DIR='%s'\n" "$SB/trace" >"$SB/kit/scripts/trace.kit.config.sh"; }
trace_emit() {
	(cd "$SB/proj" && hermetic env TRACE_CONFIG="$SB/kit/scripts/trace.kit.config.sh" TRACE_QUIET=1 \
		sh "$SB/kit/scripts/trace.sh" emit "$@") >/dev/null 2>&1
}

# wt <n> — this case's linked worktree n, fresh at the base.
wt() {
	_wt="$SB/wt-$CASE_N-$1"
	[ -d "$_wt" ] || (cd "$SB/proj" && hermetic git worktree add -q "$_wt" -b "t$CASE_N-$1" main) >/dev/null 2>&1
	printf '%s\n' "$_wt"
}

# commit_in <dir> <model> — the rung's work, committed by hand (an in-session
# rung's spawn, which the session runs).
commit_in() {
	(cd "$1" && printf '%s\n' "$2" >work.txt && hermetic git add work.txt && hermetic git commit -qm "work by $2") >/dev/null 2>&1
}

# norm <file> — the sandbox's path as SB, scratch suffixes as XXXXXX, and in
# trace lines the time and the run ids.
norm() {
	sed -e "s#$SB#SB#g" \
		-e 's#\(skill-[a-z-]*\)\.[A-Za-z0-9]\{6\}#\1.XXXXXX#g' \
		-e 's#\(agent-dispatch[a-z-]*\)\.[A-Za-z0-9]\{6\}#\1.XXXXXX#g' \
		-e 's#tmp\.[A-Za-z0-9]\{6,\}#tmp.XXXXXX#g' \
		-e 's#[0-9]\{8\}T[0-9]\{6\}Z-[0-9]\{1,\}-[0-9a-f]\{8\}#RUN#g' \
		-e 's#"ts":"[^"]*"#"ts":"TS"#g' \
		"$1" >"$1.n" && mv "$1.n" "$1"
}

# settle — what the case left: the staged states under proj's git dir (the
# worktrees' included), each worktree's commits and status, the trace's
# events (sorted: their files are named by run), the stand-ins' calls. Then
# every file of the case, normalised.
settle() {
	{
		find "$SB/proj/.git" \( -name 'skill-*' -o -path '*/skill-*/*' \) -type f 2>/dev/null | LC_ALL=C sort |
			while read -r _st_f; do
				printf '== %s\n' "$_st_f"
				cat "$_st_f"
			done
	} >"$CASE_DIR/staged"
	{
		for _st_w in "$SB"/wt-"$CASE_N"-*; do
			[ -d "$_st_w" ] || continue
			printf '== %s\n' "$_st_w"
			git -C "$_st_w" log --format='%H %s' 2>&1
			git -C "$_st_w" status --porcelain --untracked-files=all 2>&1
		done
	} >"$CASE_DIR/tree"
	find "$SB/trace" -name '*.jsonl' -type f -exec cat {} + 2>/dev/null >"$CASE_DIR/trace.raw"
	norm "$CASE_DIR/trace.raw"
	LC_ALL=C sort "$CASE_DIR/trace.raw" >"$CASE_DIR/trace"
	rm -f "$CASE_DIR/trace.raw"
	mv "$SB/gh-calls" "$CASE_DIR/calls" 2>/dev/null || : >"$CASE_DIR/calls"
	for _st_f in "$CASE_DIR"/*; do norm "$_st_f"; done
}

# reset_sb — the state a case starts from: no staged state, no trace, the
# trace twin off, no PR body, an empty tmp.
reset_sb() {
	find "$SB/proj/.git" -maxdepth 3 -name 'skill-*' -exec rm -rf {} + 2>/dev/null
	rm -rf "$SB/trace" "$SB/tmp" "$SB/pr-body" "$SB/gh-calls" "$SB/resolver-reads"
	mkdir -p "$SB/trace" "$SB/tmp"
	printf "TRACE_DIR=''\n" >"$SB/kit/scripts/trace.kit.config.sh"
	# A sandbox serves two passes, and a pass numbers its cases from 1: the
	# worktree and branch an earlier pass left under this number go first.
	for _rs_w in "$SB/wt-$CASE_N"-*; do
		[ -d "$_rs_w" ] || continue
		git -C "$SB/proj" worktree remove --force "$_rs_w"
		git -C "$SB/proj" branch -q -D "t$CASE_N-${_rs_w##*-}"
	done
}

# run_case <side> <dir> <fn> — the case body on one side.
run_case() {
	SIDE=$1
	SB="$SCRATCH/sb-$1"
	CASE_DIR=$2
	rm -rf "$CASE_DIR"
	mkdir -p "$CASE_DIR"
	STEP=0
	reset_sb
	CASE_SELF='' CASE_ENV='' CASE_KIT='' CWD='' RUN_IN=''
	"$3"
	CASE_SELF='' CASE_ENV='' CASE_KIT='' CWD='' RUN_IN=''
	# The resolver's readers belong to their own banner, not to the replay.
	mv "$SB/resolver-reads" "$CASE_DIR.reads" 2>/dev/null || : >"$CASE_DIR.reads"
	settle
}

# show <file> — a file's bytes for a failure message.
show() { sed 's/^/        > /' "$1" | head -14; }

# pair <label> <fn> — one case on PAIR_A and on PAIR_B, every file compared.
CASE_N=0
pair() {
	CASE_N=$((CASE_N + 1))
	_pr_a="$SCRATCH/cases/$CASE_N.a"
	_pr_b="$SCRATCH/cases/$CASE_N.b"
	run_case "$PAIR_A" "$_pr_a" "$2"
	run_case "$PAIR_B" "$_pr_b" "$2"
	if diff -r "$_pr_a" "$_pr_b" >/dev/null 2>&1; then
		pass "$1 ($STEP steps, last exit $(cat "$_pr_a/s$STEP.status" 2>/dev/null || echo '-'))"
	else
		fail "$1: $PAIR_AN and $PAIR_BN differ"
		_pr_shown=0
		for _pr_n in $(cd "$_pr_a" && ls; cd "$_pr_b" && ls); do
			cmp -s "$_pr_a/$_pr_n" "$_pr_b/$_pr_n" 2>/dev/null && continue
			[ "$_pr_shown" -lt 2 ] || break
			_pr_shown=$((_pr_shown + 1))
			echo "        $_pr_n — $PAIR_AN:"
			[ -e "$_pr_a/$_pr_n" ] && show "$_pr_a/$_pr_n"
			echo "        $_pr_n — $PAIR_BN:"
			[ -e "$_pr_b/$_pr_n" ] && show "$_pr_b/$_pr_n"
		done
	fi
	REPLAYED=$((REPLAYED + 1))
}

# ================================================================================
# The cases — each a function, run once per side
# ================================================================================
# Caller errors and the two introspection forms: the argument alone decides.
c_noargs() { D; }
c_phase_tier() { for p in planner implementer tester mechanical reviewer bogus; do D --phase-tier "$p"; done; }
c_phase_tier_arity() { D --phase-tier; D --phase-tier a b; }
c_tier_of() { for s in /review-pr /tdd to-tickets implement /no-such-skill; do D --tier-of "$s"; done; }
c_help() { D --help; D -h; }
c_unknown_opt() { D --frobnicate; }
c_skill_alone() { D /tdd; }
c_tier_trailing() { D /review-pr --prompt x --tier; }
c_tier_unknown() { D /review-pr --tier janitor --prompt x; D /review-pr --tier --prompt x; }
c_domain_alone() { D /review-pr --domain tests --prompt x; }
c_domain_trailing() { D /tdd --tier implementer --prompt x --domain; }
c_ticket_shapes() {
	for t in 0 '#0' 012 1234567 T-7 T-007 T-1234567 abc '' '#12' 12 T-07 T-123456; do
		D /tdd --ticket "$t" --prompt x --dry-run
	done
}
c_ticket_trailing() { D /tdd --prompt x --ticket; }
c_noprompt() { D /tdd --set BRANCH=b; }
c_prompt_trailing() { D /tdd --prompt; }
c_verify_flags_elsewhere() { D /tdd --pr 7 --prompt x; D /review-pr --spawn-failed m --prompt x; D /tdd --pr-body "$TK/pr-body.md" --prompt x; }
c_pr_shapes() { for p in 0 07 x '' '#9'; do D review-pr --tier reviewer --domain cross-provider --pr "$p" --dry-run; done; }
c_pr_body_unreadable() { D review-pr --tier reviewer --domain cross-provider --pr 7 --pr-body "$SB/no-such" --dry-run; }
c_flag_values() { D /tdd --prompt x --ticket-file; D /tdd --prompt x --worktree; D /tdd --prompt x --base; D /tdd --prompt x --pr; }
c_cascade_flags_alone() { D /tdd --prompt x --rung-done; D /tdd --prompt x --deliver; D /tdd --prompt x --restart; }
c_lonely() { CASE_KIT=kit-lonely D --phase-tier reviewer; CASE_KIT=kit-lonely D /tdd --prompt x; }
c_unmapped_skill() { D /no-such-skill --prompt x; }

# Sizing and the dry run: whose tier answered, the agent type, the model.
c_dry_phase() { D /review-pr --prompt x --dry-run; D /tdd --prompt 'write it' --dry-run; D to-tickets --prompt x --dry-run; }
c_dry_tier() { D /review-pr --tier mechanical --prompt x --dry-run; D /review-pr --tier implementer --domain tests --prompt x --dry-run; }
c_dry_sparse() { CASE_SELF=sparse D /tdd --prompt x --dry-run; CASE_SELF=sparse D /review-pr --prompt x --dry-run; }
c_dry_unknown_domain() { D /tdd --tier implementer --domain made-up --prompt x --dry-run; }
c_ticketfile_stamp() {
	D implement --ticket 41 --ticket-file "$TK/planner.md" --prompt x --dry-run
	D implement --ticket 41 --ticket-file "$TK/nostamp.md" --prompt x --dry-run
	D implement --ticket 41 --ticket-file "$TK/badstamp.md" --prompt x --dry-run
	D implement --ticket 41 --ticket-file "$SB/no-such.md" --prompt x --dry-run
	D implement --ticket-file "$TK/planner.md" --prompt x --dry-run
	D implement --tier reviewer --ticket 41 --ticket-file "$TK/planner.md" --prompt x --dry-run
}
c_ticketfile_factory() { D implement --ticket T-07 --ticket-file "$TK/nostamp.md" --prompt x --dry-run; }

# The spawn lines: the run, its parent, the stamp, the ticket.
c_spawn_lines() {
	CASE_ENV="TRACE_RUN=$RUN_A" D /tdd --tier implementer --ticket 587 --prompt 'build it' --dry-run
	CASE_ENV="TRACE_RUN=$RUN_A TRACE_PARENT=$RUN_P" D /tdd --tier implementer --domain tests --prompt 'build it' --dry-run
	CASE_ENV="TRACE_RUN=not-a-run" D /tdd --prompt 'build it' --dry-run
	CASE_ENV="TRACE_RUN=$RUN_A TRACE_PARENT=bogus" D /tdd --ticket T-07 --prompt 'build it' --dry-run
}

# Real dispatches, on the stand-in harness.
c_dispatch_tdd() { CASE_ENV="TRACE_RUN=$RUN_A" D /tdd --ticket 12 --prompt 'write the failing test'; }
c_dispatch_prompt_file() { D /tdd --prompt-file "$TK/caller-prompt.md"; D /review-pr --prompt-file "$TK/caller-prompt.md"; }
c_dispatch_set_space() { D /review-pr --prompt x --set 'TITLE=two words' --set BRANCH=feat --set BASE=main; }
c_dispatch_worker_fails() { CASE_ENV="FIXTURE_EXIT=4" D /tdd --prompt x; CASE_ENV="FIXTURE_EXIT=1" D /tdd --prompt x; }
c_dispatch_traced() { trace_on; CASE_ENV="TRACE_RUN=$RUN_A" D /tdd --ticket 12 --prompt 'traced'; }

# /review-pr: the worker contract, staged or dispatched.
c_review_contract() { D /review-pr --prompt 'review the branch'; }
c_review_markers() { D /review-pr --prompt x --set BRANCH=feat/under-review --set BASE=main; }
c_review_set_file() { D /review-pr --set-file "SPEC=$TK/spec.md" --set BRANCH=feat --set BASE=main; }
c_review_spawn_lines() { CASE_ENV="TRACE_RUN=$RUN_A" D /review-pr --ticket '#587' --prompt 'the spec' --set BRANCH=feat --set BASE=main; }
c_review_dry() { CASE_ENV="TRACE_RUN=$RUN_A" D /review-pr --ticket 587 --prompt 'the spec' --set BRANCH=feat --set BASE=main --dry-run; }
c_review_handback() {
	CASE_SELF=insession CASE_ENV="TRACE_RUN=$RUN_A" D review-pr --ticket 88 --set BRANCH=feat --set BASE=main --set-file "SPEC=$TK/spec.md"
	CASE_SELF=insession D review-pr --prompt 'the spec' --set BRANCH=feat --set BASE=main
}
c_review_handback_wt() {
	_w=$(wt 1)
	commit_in "$_w" model-mapped
	CASE_SELF=insession D review-pr --worktree "$_w" --prompt 'spec' --set BRANCH="t$CASE_N-1" --set BASE=main
}
c_review_handback_errors() {
	CASE_SELF=insession D review-pr --prompt x
	CASE_SELF=insession D review-pr --prompt x --set BRANCH=feat
	CASE_SELF=insession D review-pr --prompt x --set BRANCH=no-such --set BASE=main
	CASE_SELF=insession D review-pr --prompt x --set BRANCH=feat --set BASE=no-such
	CASE_SELF=insession D review-pr --prompt x --set BRANCH=-x --set BASE=main
	CASE_SELF=insession D review-pr --prompt x --set 9BAD=1 --set BRANCH=feat --set BASE=main
	CASE_SELF=insession D review-pr --prompt x --set BRANCH=feat --set BRANCH=feat --set BASE=main
	CASE_SELF=insession D review-pr --set-file "SPEC=$SB/no-such" --set BRANCH=feat --set BASE=main
	CASE_SELF=insession D review-pr --prompt x --set NOEQUALS --set BRANCH=feat --set BASE=main
	CASE_SELF=insession D review-pr --prompt-file "$TK/caller-prompt.md"
	CASE_SELF=insession CWD="$SCRATCH" D review-pr --prompt x --set BRANCH=feat --set BASE=main
}

# The cascade: cheap first, judged by the oracle and the pairing guard.
c_cascade_escalates() {
	_w=$(wt 1)
	CASE_SELF=cascade CASE_ENV=FIXTURE_COMMIT=1 D implement --tier mechanical --ticket 31 --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt 'do the ticket'
}
c_cascade_cheap_passes() {
	_w=$(wt 1)
	CASE_SELF=cascade CASE_ENV="FIXTURE_COMMIT=1 FIXTURE_ORACLE_GREEN=1" D implement --ticket-file "$TK/mech-oracle.md" --ticket 31 --worktree "$_w" --base main --prompt 'do it'
}
c_cascade_both_red() {
	_w=$(wt 1)
	CASE_SELF=cascade CASE_ENV="FIXTURE_COMMIT=1 FIXTURE_ORACLE_RED=1" D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt 'do it'
}
c_cascade_guard_red() {
	_w=$(wt 1)
	CASE_SELF=cascade CASE_ENV="FIXTURE_COMMIT=1 FIXTURE_ORACLE_GREEN=1 FIXTURE_GUARD_RED=1" D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt 'do it'
}
c_cascade_uncommitted() {
	_w=$(wt 1)
	CASE_SELF=cascade CASE_ENV="FIXTURE_ORACLE_GREEN=1" D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt 'do it'
}
c_cascade_same_model() {
	_w=$(wt 1)
	CASE_SELF=same CASE_ENV=FIXTURE_COMMIT=1 D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt 'do it'
}
c_cascade_traced() {
	trace_on
	_w=$(wt 1)
	CASE_SELF=cascade CASE_ENV="FIXTURE_COMMIT=1 TRACE_RUN=$RUN_A" D implement --tier mechanical --ticket T-31 --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt 'do it'
}
c_cascade_refusals() {
	_w=$(wt 1)
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/mech-none.md" --worktree "$_w" --base main --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/mech-evil.md" --worktree "$_w" --base main --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/mech-absent.md" --worktree "$_w" --base main --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$SB/no-such" --base main --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$SB/tmp" --base main --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$SB/proj" --base main --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base no-such --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/mech-gate.md" --worktree "$_w" --base main --prompt x --dry-run
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt x --deliver --rung-done
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt x --restart --deliver
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt x --rung-done
	CASE_SELF=cascade D implement --tier mechanical --ticket-file "$TK/oracle.md" --worktree "$_w" --base main --prompt x --deliver
}
# The in-session rung: handed back, refused while unjudged, restarted, judged,
# delivered, and the review dispatched from the author its verdict recorded.
c_cascade_handback() {
	trace_on
	_w=$(wt 1)
	_c="implement --tier mechanical --ticket 51 --ticket-file $TK/mech-oracle.md --worktree $_w --base main --prompt do-it"
	# shellcheck disable=SC2086  # _c is words, by construction
	{
		CASE_SELF=handback CASE_ENV="TRACE_RUN=$RUN_A" D $_c
		CASE_SELF=handback D $_c --deliver
		CASE_SELF=handback D $_c
		CASE_SELF=handback D implement --tier mechanical --ticket 51 --ticket-file "$TK/mech-oracle.md" --worktree "$_w" --base feat --prompt do-it --rung-done
		CASE_SELF=handback D $_c --restart
		commit_in "$_w" model-cheap
		CASE_SELF=handback CASE_ENV="FIXTURE_ORACLE_GREEN=1" D $_c --rung-done
		CASE_SELF=handback D $_c --deliver
	}
	CASE_SELF=handback D review-pr --ticket 51 --ticket-file "$TK/mech-oracle.md" --worktree "$_w" --prompt spec --set BRANCH="t$CASE_N-1" --set BASE=main --dry-run
	CASE_SELF=handback D review-pr --ticket 52 --ticket-file "$TK/mech-oracle.md" --worktree "$_w" --prompt spec --set BRANCH="t$CASE_N-1" --set BASE=main --dry-run
}
c_cascade_handback_red() {
	_w=$(wt 1)
	_c="implement --tier mechanical --ticket 53 --ticket-file $TK/mech-oracle.md --worktree $_w --base main --prompt do-it"
	# shellcheck disable=SC2086  # _c is words, by construction
	{
		CASE_SELF=handback D $_c
		commit_in "$_w" model-cheap
		CASE_SELF=handback CASE_ENV=FIXTURE_COMMIT=1 D $_c --rung-done
		CASE_SELF=handback D $_c --deliver
	}
}
c_review_no_cascade_record() {
	_w=$(wt 1)
	CASE_SELF=cascade D review-pr --ticket 54 --ticket-file "$TK/mech-oracle.md" --worktree "$_w" --prompt spec --set BRANCH=feat --set BASE=main --dry-run
}

# The verifier: the walk's model, the staged contract, pins and findings, and
# the exit 6 that records unavailable.
c_verify_dry() { CASE_ENV="AGENT_SESSION_MODEL=stub:model-for-building" D review-pr --tier reviewer --domain cross-provider --pr 7 --dry-run; }
c_verify_no_author() { trace_on; D review-pr --tier reviewer --domain cross-provider --pr 7 --set BRANCH=feat --set BASE=main --prompt spec; }
c_verify_no_axis1() {
	trace_on
	CASE_ENV="AGENT_SESSION_MODEL=stub:model-for-building" D review-pr --tier reviewer --domain cross-provider --pr 7 --set BRANCH=feat --set BASE=main --set-file "SPEC=$TK/spec.md" --pr-body "$TK/pr-body.md"
}
c_verify_runs() {
	trace_on
	trace_emit kind=review.verdict subject=pr:#7 outcome=pass data.axis=1 data.agent=coordinator
	trace_emit kind=finding.raise subject=pr:#7 outcome=raised data.id=H-1 data.severity=high data.where=notes.txt:2 data.agent=security 'reason=the change is unchecked'
	trace_emit kind=finding.raise subject=pr:#7 outcome=raised data.id=M-1 data.agent=verifier reason=own
	CASE_ENV="AGENT_SESSION_MODEL=stub:model-for-building" D review-pr --tier reviewer --domain cross-provider --ticket 7 --pr 7 --set BRANCH=feat --set BASE=main --set-file "SPEC=$TK/spec.md" --pr-body "$TK/pr-body.md"
}
c_verify_forge_body() {
	trace_on
	trace_emit kind=review.verdict subject=pr:#7 outcome=pass data.axis=1
	cp "$TK/pr-body.md" "$SB/pr-body"
	CASE_ENV="AGENT_SESSION_MODEL=stub:model-for-building" D review-pr --tier reviewer --domain cross-provider --pr 7 --set BRANCH=feat --set BASE=main --prompt spec
	rm -f "$SB/pr-body"
	CASE_ENV="AGENT_SESSION_MODEL=stub:model-for-building" D review-pr --tier reviewer --domain cross-provider --pr 7 --set BRANCH=feat --set BASE=main --prompt spec
}
c_verify_spawn_failed() {
	trace_on
	trace_emit kind=review.verdict subject=pr:#7 outcome=pass data.axis=1
	CASE_ENV="AGENT_SESSION_MODEL=stub:model-for-building FIXTURE_EXIT=1" D review-pr --tier reviewer --domain cross-provider --pr 7 --set BRANCH=feat --set BASE=main --prompt spec --pr-body "$TK/pr-body.md"
	CASE_ENV="AGENT_SESSION_MODEL=stub:model-for-building" D review-pr --tier reviewer --domain cross-provider --pr 7 --set BRANCH=feat --set BASE=main --prompt spec --pr-body "$TK/pr-body.md" --spawn-failed other:verifier-model-x
}

# all_cases — every case, through PAIR_A and PAIR_B. REPLAYED counts.
all_cases() {
	REPLAYED=0
	CASE_N=0
	pair "no arguments" c_noargs
	pair "--phase-tier, each phase and an unknown one" c_phase_tier
	pair "--phase-tier with no phase, or two" c_phase_tier_arity
	pair "--tier-of, a slash or none, an unknown skill" c_tier_of
	pair "--help and -h" c_help
	pair "an unknown first option" c_unknown_opt
	pair "a skill and nothing else" c_skill_alone
	pair "a trailing --tier" c_tier_trailing
	pair "an unknown tier, and --tier swallowing a flag" c_tier_unknown
	pair "--domain without --tier" c_domain_alone
	pair "a trailing --domain" c_domain_trailing
	pair "--ticket in every shape" c_ticket_shapes
	pair "a trailing --ticket" c_ticket_trailing
	pair "no --prompt" c_noprompt
	pair "a trailing --prompt" c_prompt_trailing
	pair "the verifier's flags on another dispatch" c_verify_flags_elsewhere
	pair "--pr in every shape" c_pr_shapes
	pair "an unreadable --pr-body" c_pr_body_unreadable
	pair "a trailing value flag" c_flag_values
	pair "--rung-done, --deliver and --restart with no cascade" c_cascade_flags_alone
	pair "no tier resolver beside the dispatcher" c_lonely
	pair "a skill that does not exist" c_unmapped_skill
	pair "a dry run sized by the skill's phase" c_dry_phase
	pair "a dry run sized by --tier and --domain" c_dry_tier
	pair "a dry run under a policy that maps nothing" c_dry_sparse
	pair "a dry run with a domain the policy does not map" c_dry_unknown_domain
	pair "a --ticket-file's stamp, read through the stamp reader" c_ticketfile_stamp
	pair "a factory ticket's stamp" c_ticketfile_factory
	pair "the Trace-Run and Trace-Spawn lines" c_spawn_lines
	pair "a dispatch of /tdd on the stand-in harness" c_dispatch_tdd
	pair "a --prompt-file, never rewritten" c_dispatch_prompt_file
	pair "a --set value with a space" c_dispatch_set_space
	pair "a worker that exits non-zero" c_dispatch_worker_fails
	pair "a traced dispatch" c_dispatch_traced
	pair "/review-pr gets the worker contract" c_review_contract
	pair "/review-pr's markers from --set" c_review_markers
	pair "/review-pr's spec from --set-file" c_review_set_file
	pair "/review-pr's contract under the spawn lines" c_review_spawn_lines
	pair "/review-pr dry run" c_review_dry
	pair "the review handed back in-session, staged" c_review_handback
	pair "the review handed back from a worktree" c_review_handback_wt
	pair "the review hand-back's caller errors" c_review_handback_errors
	pair "the cascade escalates a red cheap rung" c_cascade_escalates
	pair "the cascade ends on a green cheap rung" c_cascade_cheap_passes
	pair "the cascade fails when the mapped rung is red too" c_cascade_both_red
	pair "a red pairing guard escalates" c_cascade_guard_red
	pair "uncommitted work counts as a red guard" c_cascade_uncommitted
	pair "the escalation changes the model" c_cascade_same_model
	pair "a traced cascade's run and rungs" c_cascade_traced
	pair "the cascade's refusals and flag conflicts" c_cascade_refusals
	pair "an in-session rung: handed back, refused, restarted, judged, delivered, reviewed" c_cascade_handback
	pair "an in-session rung judged red goes on to rung 2" c_cascade_handback_red
	pair "a mechanical review with no cascade record" c_review_no_cascade_record
	pair "the verifier's dry run" c_verify_dry
	pair "the verifier with no author named: exit 6" c_verify_no_author
	pair "the verifier with no Axis-1 verdict at the head: exit 6" c_verify_no_axis1
	pair "the verifier stages its contract, pins and findings, and runs" c_verify_runs
	pair "the verifier reads the PR body from the forge, or fails" c_verify_forge_body
	pair "the verifier's failed spawn, re-resolved once, then --spawn-failed" c_verify_spawn_failed
}

# Every side's name is four letters: a staged prompt holds the sandbox's path,
# and the trace records the prompt's size in bytes.
make_sb refa "$REF/scripts"
make_sb refb "$REF/scripts"
make_sb prog "$ROOT/scripts"
make_sb fwdx "$ROOT/scripts"

banner "The reference replays itself byte for byte, in a second sandbox"
PAIR_A=refa PAIR_AN="the sh tool" PAIR_B=refb PAIR_BN="the sh tool again"
all_cases
[ "$REPLAYED" -ge 55 ] && pass "$REPLAYED cases replay deterministically" || fail "only $REPLAYED cases replayed"
REF_CASES="$SCRATCH/cases-ref"
rm -rf "$REF_CASES"
mv "$SCRATCH/cases" "$REF_CASES"

# --- R3 ------------------------------------------------------------------------
banner "R3 the-programs-skill-dispatch-kit-prints-the-sh-tools-lines-statuses-and-staged-files"
PAIR_A=prog PAIR_AN="the program" PAIR_B=refa PAIR_BN="the sh tool"
all_cases
[ "$REPLAYED" -ge 55 ] && pass "$REPLAYED cases replayed" || fail "only $REPLAYED cases replayed"
PROG_CASES="$SCRATCH/cases-prog"
rm -rf "$PROG_CASES"
mv "$SCRATCH/cases" "$PROG_CASES"

banner "R3 the-forward-gives-what-the-program-gives"
PAIR_A=prog PAIR_AN="the program" PAIR_B=fwdx PAIR_BN="the forward"
all_cases

# --- R2 ------------------------------------------------------------------------
# forward_line <stem> — the one code line of a ported tool (port.md ruling 5),
# spelled as tests/port-inventory.test.sh spells it.
forward_line() {
	_fl_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_fl_sub \"\$@\""
}

# is_forward — 0 when the tool's file is its shebang, comments, blanks and the
# one forward line.
is_forward() {
	_if_f="$ROOT/scripts/$TOOL.sh"
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	[ "$_if_code" = "$(forward_line "$TOOL")" ]
}

banner "R2 the-tools-file-is-the-forward-and-its-sh-body-is-gone"
if is_forward; then
	pass "scripts/$TOOL.sh is the forward: one code line, the guarded exec of agentic-sdlc $SUB"
else
	fail "scripts/$TOOL.sh is not the forward — its sh body is still there"
fi
# With no program, the forward prints its install line and exits 127. The
# call is one that dispatches nothing — an sh body answers it with the tier —
# and runs this tree's file from the forward's sandbox copy beside its
# stand-in policy, so an sh body never reaches the kit's own mapping.
SB="$SCRATCH/sb-fwdx"
cp "$ROOT/scripts/$TOOL.sh" "$SB/kit/scripts/$TOOL.sh"
(cd "$SB/proj" && env -u CLAUDECODE -u TRACE_RUN -u TRACE_SESSION PATH="$CASE_BASE_PATH" HOME="$HOMEDIR" \
	AGENTIC_SDLC_FEED=off AGENT_HARNESS_SELF=stub TMPDIR="$SB/tmp" SB="$SB" GIT_CEILING_DIRECTORIES="$SCRATCH" \
	sh "$SB/kit/scripts/$TOOL.sh" --phase-tier reviewer) </dev/null >"$SCRATCH/absent.out" 2>"$SCRATCH/absent.err"
st=$?
want="x $TOOL: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
if [ "$st" = 127 ] && [ ! -s "$SCRATCH/absent.out" ] && [ "$(cat "$SCRATCH/absent.err")" = "$want" ]; then
	pass "$TOOL.sh with no program: the one install line, exit 127"
else
	fail "$TOOL.sh with no program: expected exit 127 and the one line '$want' (got exit $st)"
	sed 's/^/        | /' "$SCRATCH/absent.err" | head -3
	sed 's/^/        | /' "$SCRATCH/absent.out" | head -3
fi

banner "R2 the-program-asks-the-tier-resolver-through-its-command-line-never-sources-it"
# The readers the tripwire logged, per case: a command line runs the resolver
# as its own file; the kit wrapper and the agent dispatcher source it
# themselves, as they did before the port. Any other reader read it into the
# dispatcher.
# readers_into <cases dir> <side suffix> — the other readers, one per line.
readers_into() {
	for _ri in "$1"/*."$2".reads; do
		[ -f "$_ri" ] || continue
		grep -v -e '/agents\.lib\.sh$' -e '/agents\.kit\.sh$' -e '/agent-dispatch\.sh$' "$_ri"
	done | LC_ALL=C sort -u
}
ref_into=$(readers_into "$REF_CASES" a)
case "$ref_into" in
*"$TOOL.sh"*) pass "the wire holds: the sh tool read the resolver into itself ($(printf '%s\n' "$ref_into" | sed "s#$SCRATCH/##" | head -1))" ;;
*) fail "the tripwire caught nothing on the sh tool, which sources the resolver for its tier names — the check is blind: $ref_into" ;;
esac
prog_reads=0
for _ri in "$PROG_CASES"/*.a.reads; do [ -s "$_ri" ] && prog_reads=$((prog_reads + 1)); done
[ "$prog_reads" -gt 0 ] && pass "the program asked the resolver in $prog_reads cases" ||
	fail "the program never ran the resolver at all — the tier names and models are the resolver's to answer"
prog_into=$(readers_into "$PROG_CASES" a)
if [ -z "$prog_into" ]; then
	pass "the program never read the resolver into itself: every read was a command line"
else
	fail "the resolver was read, not run, by: $(printf '%s\n' "$prog_into" | sed "s#$SCRATCH/##" | tr '\n' ' ')"
fi

banner "R2 the-inventory-lists-the-tool-rust-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
grep -qx "scripts/$TOOL.sh 4 rust" "$INV" && pass "the inventory lists scripts/$TOOL.sh wave 4 rust" ||
	fail "the inventory does not list scripts/$TOOL.sh as '4 rust': $(grep "^scripts/$TOOL.sh " "$INV")"
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi

# --- R1 ------------------------------------------------------------------------
# suite_against_forward <suite> — the suite, unchanged, with the program first
# on PATH; it judges the program only once the file is the forward.
suite_against_forward() {
	if ! is_forward; then
		fail "tests/$1.test.sh: scripts/$TOOL.sh is not yet the forward, so the suite judges the sh body, not the program"
		return 0
	fi
	if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/$1.test.sh" >"$SCRATCH/suite-$1.log" 2>&1; then
		pass "tests/$1.test.sh passes, unchanged, against the forward"
	else
		fail "tests/$1.test.sh fails against the forward:"
		grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-$1.log" | head -8 | sed 's/^/        | /'
		tail -3 "$SCRATCH/suite-$1.log" | sed 's/^/        | /'
	fi
}

banner "R1 each-suite-that-drives-the-dispatcher-passes-against-the-forward"
# The phase suite (sizing, the contract, the spawn lines, the review hand-back,
# the verifier), the cascade suite (rungs, hand-back, --deliver, --restart)
# and the vocabulary-policy suite (the tier names read from the resolver).
for s in skill-phase skill-cascade vocab-policy; do suite_against_forward "$s"; done

# Whatever the port's state, no case may reach a real agent CLI.
if [ -s "$SCRATCH/real-cli-calls" ]; then
	fail "a real agent CLI was called — a stand-in caught it: $(head -3 "$SCRATCH/real-cli-calls" | tr '\n' ' ')"
fi

t_done
