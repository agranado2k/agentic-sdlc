#!/bin/sh
# tests/port-hooks.test.sh — wave 5 opens: the root guard, the pre-commit hook
# and the pre-push hook, moved into the program (PRD-18, T-127; port/R1,
# port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM PRINTS THE SH HOOKS' LINES (port/R3). `agentic-sdlc
#   root-guard`, `agentic-sdlc pre-commit` and `agentic-sdlc pre-push` take the
#   sh hooks' standard input, arguments and environment and give their stdout,
#   stderr, exit status and side effects byte for byte. THE REFERENCE is each
#   hook as it was before the port: `.githooks/` and the adapter's `hooks/` at
#   REF_COMMIT (main, T-115 landed, before T-127), extracted with git into a
#   scratch directory.
#
#   Each hook finds the repository it guards from where it runs: the root
#   guard from where ITS FILE lives (hook.lib.sh's hook_root), the git hooks
#   from the working directory. So each side runs from a THROWAWAY fixture
#   repository of its own — two copies of one repository, the same commits,
#   the same ids — one holding the reference's hooks, the other this tree's,
#   untracked (and excluded) at `.githooks/` and `adapters/<harness>/hooks/`.
#   Neither this checkout's hooks nor its `core.hooksPath` is ever used: the
#   fixtures set `core.hooksPath` to a directory that does not exist, and the
#   hooks are run as files, or by git in a fixture whose hooks path names the
#   side's copy. The program is run directly, AGENTIC_SDLC_SCRIPT naming the
#   hook's file in its copy, as the forward sets it. Each copy's own path is
#   written `REPO` in every stream before they are compared.
#
#   The helpers the git hooks call — the docs gate `scripts/check.sh`, the
#   trace `scripts/trace.sh`, the pairing guard and its kit wrapper, and the
#   acceptance guard the held-file tripwire reads from git's objects — are
#   STUBS the fixture commits: each answers as the case's STUB_* variables say
#   and appends its arguments to the case's STUB_LOG, which is the side effect
#   compared beside the streams (which helper ran, with what, how often).
#
# - EACH FORWARD PASSES THE PROGRAM THROUGH (port/R3), and git runs each
#   forward as its hook: a real `git commit` and `git push` in throwaway
#   repositories whose hooks path is each side's copy give the same streams,
#   statuses and resulting refs.
#
# - EACH FILE IS THE FORWARD (port/R2). Each hook is its shebang, comments,
#   blanks and the one guarded exec line of docs/specs/port.md's ruling 5 —
#   save the ONE allowance this suite reads into the ticket (see THE MARKER
#   LIST below) — still executable; the inventory lists the three `5 rust` and
#   holds the tree; hook.lib.sh stays `5 sh` for the trace hooks that still
#   source it; the agent harness settings call the root guard with the same
#   command; the ticket's fragment names each moved hook on a `Non-manifest:`
#   line (none of the three is VERSION-listed), and the self-host suite stays
#   green.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). The root guard's suite, the
#   acceptance tripwires' suite, and every other suite that drives or reads
#   these hooks run, unchanged, with the program first on PATH, once the three
#   files are the forward — so it is the program those suites judge.
#
# THE MARKER LIST. tests/root-guard.test.sh and tests/ruling.test.sh — R1's
# suites, which the port may not change — read the line
# `agent_markers='<the agent-harness variables>'` out of `.githooks/pre-commit`
# and the root guard's file and hold it equal to tests/lib.sh's list. A plain
# tool forward is ONE code line (ruling 5; tests/port-inventory.test.sh holds
# that "assignment lines are a library's allowance, never a tool's"), so the
# two cannot both hold as written. The narrowest reading that passes both:
# these two hooks' forwards keep that one assignment — a line that runs no
# command — above the exec line, and the inventory checker allows a hook (a
# file under `.githooks/` or an adapter's `hooks/`) what ruling 3 allows a
# library. That is an operator ruling, not this suite's to make; R2's first
# banner states it.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, every
# agent-harness marker, bypass variable and policy seam unset but the case's
# own, and git held below the scratch directory. The program is built here,
# from this tree, by tests/lib.sh's t_build_program: no cargo, or a failed
# build, FAILS every case naming why — never a skip. REF_COMMIT must be
# reachable: a shallow clone fails the reference banner, naming why. No
# network: the forge is never asked, and the push goes to a local bare
# repository.
#
# One banner per acceptance test, each named on T-127's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-hooks.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=c1931d57a216301a5898778f9afe3dee4987893d
HOOKS_REL="adapters/claude-code/hooks"
# <path> <stem>, one per ported hook.
HOOKS="$HOOKS_REL/root-guard.sh:root-guard .githooks/pre-commit:pre-commit .githooks/pre-push:pre-push"
MARKERS=$T_AGENT_MARKERS
BASE_PATH=$PATH

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi

# path_without_program — BASE_PATH with every directory holding an executable
# agentic-sdlc taken out: this machine may have one installed.
path_without_program() {
	_pw_out=
	_pw_ifs=$IFS
	IFS=:
	for _pw_d in $BASE_PATH; do
		[ -n "$_pw_d" ] || continue
		[ -x "$_pw_d/agentic-sdlc" ] && continue
		_pw_out="${_pw_out:+$_pw_out:}$_pw_d"
	done
	IFS=$_pw_ifs
	printf '%s\n' "$_pw_out"
}
NOPROG_PATH=$(path_without_program)
PROGDIR="$SCRATCH/progbin"
mkdir -p "$PROGDIR"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
WITHPROG_PATH="$PROGDIR:$NOPROG_PATH"

HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# The variables a case may set, all unset first.
CASE_VARS="COMMIT_WITHOUT_WORKTREE PUSH_WITHOUT_DOCS PUSH_WITHOUT_TESTS PUSH_WITHOUT_TRACE TRACE_CONFIG GUARDS_CONFIG TDD_PAIRING_GUARD_QUIET STUB_GUARD_MODE STUB_CHECK_STATUS STUB_PAIR_STATUS STUB_TRACE_DIR STUB_TRACE_SHOW"

# hermetic <cmd…> — the command with this suite's environment: the program
# first on PATH, git never looking above the scratch directory, no agent
# marker, bypass or seam but the case's own (CASE_ENV, `NAME=value` words).
hermetic() {
	_hm_u=
	for _hm_v in $MARKERS $CASE_VARS; do _hm_u="$_hm_u -u $_hm_v"; done
	# shellcheck disable=SC2086
	eval "set -- ${CASE_ENV:-} ${RUN_LOG:+STUB_LOG=\"\$RUN_LOG\"} \"\$@\""
	# shellcheck disable=SC2086
	env $_hm_u -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u AGENTIC_SDLC_SCRIPT -u POLICY_BASE -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
		-u GITHUB_ACTIONS -u CLAUDE_PROJECT_DIR \
		PATH="$WITHPROG_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" GIT_CONFIG_NOSYSTEM=1 AGENTIC_SDLC_FEED=off \
		GIT_AUTHOR_NAME="Port Fixture" GIT_AUTHOR_EMAIL=fixture@example.invalid \
		GIT_COMMITTER_NAME="Port Fixture" GIT_COMMITTER_EMAIL=fixture@example.invalid \
		GIT_AUTHOR_DATE="2026-11-01T00:00:00Z" GIT_COMMITTER_DATE="2026-11-01T00:00:00Z" \
		"$@"
}

# --- the reference: the sh hooks before the port ---------------------------------
banner "Extract the sh hooks as they were before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" .githooks "$HOOKS_REL" .claude/settings.json | tar -x -C "$REF"; then
	pass ".githooks/ and $HOOKS_REL/ at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for h in $HOOKS; do
	p=${h%%:*}
	[ -f "$REF/$p" ] && ! grep -q 'exec agentic-sdlc' "$REF/$p" &&
		pass "the reference $p is an sh body" || fail "no sh body for $p at REF_COMMIT"
done

WORK="$SCRATCH/work"
mkdir -p "$WORK"

# ================================================================================
# The fixture: one throwaway repository, its branches the cases' states
# ================================================================================
FX="$SCRATCH/fx"
mkdir -p "$FX"
git -C "$FX" init -q -b main
git -C "$FX" config user.name "Port Fixture"
git -C "$FX" config user.email "fixture@example.invalid"
git -C "$FX" config commit.gpgsign false
git -C "$FX" config tag.gpgsign false
git -C "$FX" config core.hooksPath .git/no-such-hooks
fcommit() { git -C "$FX" add -A && git -C "$FX" commit -q --allow-empty -m "$1"; }
fwrite() {
	mkdir -p "$(dirname "$FX/$1")"
	printf '%s' "$2" >"$FX/$1"
}

# The stubs: each logs its call to STUB_LOG when set, and answers as told.
fwrite scripts/acceptance-guard.sh '#!/bin/sh
[ -z "${STUB_LOG:-}" ] || echo "acceptance-guard $*" >>"$STUB_LOG"
case ${STUB_GUARD_MODE:-ok} in
error) echo "stub guard broke" >&2; exit 2 ;;
failclosed) echo "fail-closed invalid .factory/items/T-60/ticket.md"; exit 3 ;;
esac
case $1 in
held) echo "T-60 tests/held.test.sh" ;;
tests) printf "approved %s\n" "$(git rev-parse -q --verify refs/tags/approved)"; echo "Accept-test: R1 tests/held.test.sh::held case" ;;
esac
exit 0
'
fwrite scripts/check.sh '#!/bin/sh
[ -z "${STUB_LOG:-}" ] || echo "check.sh $*" >>"$STUB_LOG"
echo "stub docs gate: status ${STUB_CHECK_STATUS:-0}"
exit "${STUB_CHECK_STATUS:-0}"
'
fwrite scripts/trace.sh '#!/bin/sh
[ -z "${STUB_LOG:-}" ] || echo "trace.sh $* config=${TRACE_CONFIG:-} quiet=${TRACE_QUIET:-}" >>"$STUB_LOG"
case $1 in
dir) [ -z "${STUB_TRACE_DIR:-}" ] || echo "$STUB_TRACE_DIR" ;;
show) [ -z "${STUB_TRACE_SHOW:-}" ] || printf "%s\n" "$STUB_TRACE_SHOW" ;;
esac
exit 0
'
fwrite scripts/trace.kit.config.sh '# the kit-only trace policy, present: the hook picks the kit wrapper
TRACE_DIR_NAME=.trace
'
fwrite scripts/tdd-pairing-guard.sh '#!/bin/sh
[ -z "${STUB_LOG:-}" ] || echo "tdd-pairing-guard.sh $* quiet=${TDD_PAIRING_GUARD_QUIET:-} gc=${GUARDS_CONFIG:-}" >>"$STUB_LOG"
echo "stub pairing guard: status ${STUB_PAIR_STATUS:-0}" >&2
exit "${STUB_PAIR_STATUS:-0}"
'
fwrite scripts/guards.kit.sh '#!/bin/sh
[ -z "${STUB_LOG:-}" ] || echo "guards.kit.sh $* quiet=${TDD_PAIRING_GUARD_QUIET:-} gc=${GUARDS_CONFIG:-}" >>"$STUB_LOG"
echo "stub kit pairing guard: status ${STUB_PAIR_STATUS:-0}" >&2
exit "${STUB_PAIR_STATUS:-0}"
'
# The root guard reads its gate's mode at main (T-139). The sh hook it is
# compared to had no gate, so the gate is off: a call it cannot judge goes
# through silently, as it did there.
fwrite scripts/gates.config.sh 'GATE_ROOT_GUARD_OPEN=off
'
fwrite scripts/policy.sh "$(cat "$ROOT/scripts/policy.sh")
"
fwrite README.md 'readme
'
fwrite AGENTS.md 'manual
'
fwrite .gitignore 'worktree/
.trace/
.retro/
'
fwrite tests/x.sh 'echo hi
'
fwrite tests/held.test.sh 'approved
'
fwrite .factory/project.yaml 'id: fixture
stages:
  ticket: [proposed, ready, build, review, qa, done]
acceptance_tests_since: 2026-11-01
'
fwrite .factory/items/T-50/ticket.md '---
id: T-50
type: ticket
title: a record origin/main supersedes
stage: ready
updated: 2026-11-01
stages:
  - {stage: ready, at: 2026-11-01T00:00Z}
---

# T-50
'
fwrite .factory/items/T-51/ticket.md '---
id: T-51
type: ticket
title: a record origin/main does not supersede
stage: ready
updated: 2026-11-01
stages:
  - {stage: ready, at: 2026-11-01T00:00Z}
---

# T-51
'
fwrite .factory/items/T-60/ticket.md '---
id: T-60
type: ticket
title: a ticket whose test is held
stage: build
created: 2026-11-02
---

Covers: R1
Test-tier: R1 suite
Accept-test: R1 tests/held.test.sh::held case
'
chmod +x "$FX/scripts/"*.sh
fcommit "chore: the fixture"
git -C "$FX" tag approved
MAIN=$(git -C "$FX" rev-parse main)

# origin/main: one commit ahead, T-50's record updated later.
git -C "$FX" checkout -q -b upstream
sed 's/^updated: 2026-11-01$/updated: 2026-12-01/' "$FX/.factory/items/T-50/ticket.md" >"$FX/t50" &&
	mv "$FX/t50" "$FX/.factory/items/T-50/ticket.md"
fcommit "chore: T-50 moves on upstream"
git -C "$FX" update-ref refs/remotes/origin/main upstream
git -C "$FX" checkout -q main

# The pre-push states: helpers taken away on a branch each.
for b in no-kit no-trace no-guard no-acceptance-guard; do
	git -C "$FX" checkout -q -b "$b" main
	case $b in
	no-kit) git -C "$FX" rm -q scripts/trace.kit.config.sh scripts/guards.kit.sh ;;
	no-trace) git -C "$FX" rm -q scripts/trace.sh ;;
	no-guard) git -C "$FX" rm -q scripts/tdd-pairing-guard.sh scripts/guards.kit.sh ;;
	no-acceptance-guard) git -C "$FX" rm -q scripts/acceptance-guard.sh ;;
	esac
	fcommit "chore: $b"
done
git -C "$FX" checkout -q -b feat/x main
fwrite src.txt 'feature
'
fcommit "feat: the worktree's branch"
FEAT=$(git -C "$FX" rev-parse feat/x)
git -C "$FX" checkout -q main
git -C "$FX" branch -q feat/t-127-x feat/x

# The two copies: the same objects, each with one side's hooks untracked and
# excluded, and a linked worktree cut after the copy.
for side in ref prog; do
	d="$SCRATCH/repo-$side"
	cp -R "$FX" "$d"
	if [ "$side" = ref ]; then src=$REF; else src=$ROOT; fi
	mkdir -p "$d/.githooks" "$d/$HOOKS_REL"
	cp "$src/.githooks/pre-commit" "$src/.githooks/pre-push" "$d/.githooks/"
	cp "$src/$HOOKS_REL/root-guard.sh" "$src/$HOOKS_REL/hook.lib.sh" "$d/$HOOKS_REL/"
	printf '.githooks/\nadapters/\n' >>"$d/.git/info/exclude"
	git -C "$d" worktree add -q "$d/worktree/x" feat/x 2>/dev/null
	ln -s ../../README.md "$d/worktree/x/link-to-root"
done
REPO_REF="$SCRATCH/repo-ref"
REPO_PROG="$SCRATCH/repo-prog"
NOREPO="$SCRATCH/norepo"
mkdir -p "$NOREPO"
OUTSIDE="$SCRATCH/outside"
mkdir -p "$OUTSIDE"

# run_to <prefix> <cwd> <stdin file> <cmd…> — run it in <cwd>, its streams
# kept byte for byte in <prefix>.out and <prefix>.err, its status in
# <prefix>.status. Always returns 0.
run_to() {
	_rt_p=$1
	_rt_c=$2
	_rt_i=$3
	shift 3
	(cd "$_rt_c" && "$@") <"$_rt_i" >"$_rt_p.out" 2>"$_rt_p.err"
	echo $? >"$_rt_p.status"
	return 0
}

# side_run <prefix> <ref|prog|fwd> <stem> — one run of the hook in its side's
# copy. CASE_BRANCH (main) is checked out at the root, CASE_PRE run at the
# copy's root first and CASE_POST after (both with `@R@` the copy's path);
# the cwd is CASE_CWD (root, wt, outside or norepo); stdin is CASE_STDIN, or
# CASE_JSON, with `@R@` written as the copy's path. The copy's path is then
# written REPO in the streams and in the stub log, <prefix>.log.
side_run() {
	_sd_p=$1
	_sd_side=$2
	_sd_stem=$3
	case $_sd_side in ref) _sd_r=$REPO_REF ;; *) _sd_r=$REPO_PROG ;; esac
	git -C "$_sd_r" checkout -q -f "${CASE_BRANCH:-main}"
	git -C "$_sd_r/worktree/x" reset -q --hard
	: >"$_sd_p.log"
	[ -z "${CASE_PRE:-}" ] || (cd "$_sd_r" && R=$_sd_r sh -c "$(printf '%s' "$CASE_PRE" | sed "s#@R@#$_sd_r#g")") >/dev/null 2>&1
	case ${CASE_CWD:-root} in
	root) _sd_c=$_sd_r ;;
	wt) _sd_c=$_sd_r/worktree/x ;;
	outside) _sd_c=$OUTSIDE ;;
	norepo) _sd_c=$NOREPO ;;
	esac
	if [ -n "${CASE_JSON:-}" ]; then
		printf '%s' "$CASE_JSON" | sed "s#@R@#$_sd_r#g" >"$_sd_p.in"
	else
		printf '%s' "${CASE_STDIN:-}" | sed "s#@R@#$_sd_r#g" >"$_sd_p.in"
	fi
	case $_sd_stem in
	root-guard) _sd_f="$_sd_r/$HOOKS_REL/root-guard.sh" ;;
	*) _sd_f="$_sd_r/.githooks/$_sd_stem" ;;
	esac
	RUN_LOG=$_sd_p.log
	case $_sd_side in
	prog) run_to "$_sd_p" "$_sd_c" "$_sd_p.in" hermetic env AGENTIC_SDLC_SCRIPT="$_sd_f" "$BIN" "$_sd_stem" ;;
	*) run_to "$_sd_p" "$_sd_c" "$_sd_p.in" hermetic sh "$_sd_f" ;;
	esac
	unset RUN_LOG
	[ -z "${CASE_POST:-}" ] || (cd "$_sd_r" && sh -c "$(printf '%s' "$CASE_POST" | sed "s#@R@#$_sd_r#g")") >/dev/null 2>&1
	for _sd_x in "$_sd_p.out" "$_sd_p.err" "$_sd_p.log"; do
		sed "s#$_sd_r#REPO#g; s#$SCRATCH#SCRATCH#g" "$_sd_x" >"$_sd_x.n" && mv "$_sd_x.n" "$_sd_x"
	done
}

show() { sed 's/^/        > /' "$1" | head -12; }

# same_run <a> <b> — 0 when the two runs gave the same stdout, stderr, status
# and stub log.
same_run() {
	cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.status" "$2.status" &&
		cmp -s "$1.log" "$2.log"
}

differ() {
	fail "$1: $2 and $4 differ (status $(cat "$3.status") vs $(cat "$5.status"))"
	for _df_s in out err log; do
		cmp -s "$3.$_df_s" "$5.$_df_s" && continue
		echo "        $2 $_df_s:"
		show "$3.$_df_s"
		echo "        $4 $_df_s:"
		show "$5.$_df_s"
	done
}

# pair <label> <stem> — the case through PAIR_A and PAIR_B, compared.
CASE_N=0
pair() {
	CASE_N=$((CASE_N + 1))
	side_run "$SCRATCH/case$CASE_N.a" "$PAIR_A" "$2"
	side_run "$SCRATCH/case$CASE_N.b" "$PAIR_B" "$2"
	if same_run "$SCRATCH/case$CASE_N.a" "$SCRATCH/case$CASE_N.b"; then
		pass "$2: $1 (status $(cat "$SCRATCH/case$CASE_N.a.status"))"
	else
		differ "$2: $1" "$PAIR_AN" "$SCRATCH/case$CASE_N.a" "$PAIR_BN" "$SCRATCH/case$CASE_N.b"
	fi
	REPLAYED=$((REPLAYED + 1))
}

# with <NAME=value…> -- <label> <stem> — one case with CASE_* set for it alone.
with() {
	while [ $# -gt 0 ] && [ "$1" != -- ]; do
		_w_n=${1%%=*}
		_w_v=${1#*=}
		eval "$_w_n=\$_w_v"
		shift
	done
	shift
	pair "$@"
	unset CASE_ENV CASE_PRE CASE_POST CASE_CWD CASE_STDIN CASE_JSON CASE_BRANCH
}

# json_str <text> — <text> as a JSON string body, as tests/root-guard.test.sh
# writes it: backslash and quote escaped, newlines and tabs as escapes.
json_str() {
	printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' |
		awk '{ gsub(/\t/, "\\t"); printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }'
}

# payload <tool> <key> <value> [<cwd>] — one compact PreToolUse payload, the
# shape a live hook receives; `@R@` stands for the copy's path.
payload() {
	printf '{"session_id":"s-1","transcript_path":"/nowhere.jsonl","cwd":"%s","permission_mode":"default","hook_event_name":"PreToolUse","tool_name":"%s","tool_input":{"%s":"%s"},"tool_use_id":"toolu_1"}' \
		"$(json_str "${4:-@R@}")" "$1" "$2" "$(json_str "$3")"
}

# rg <label> <env words> <tool> <key> <value> [<cwd>] — a root-guard case.
rg() {
	_rg_l=$1
	_rg_e=$2
	shift 2
	with CASE_ENV="$_rg_e" CASE_JSON="$(payload "$@")" -- "$_rg_l" root-guard
}
# bash <label> <env words> <command> [<cwd>] — a root-guard Bash case.
bash_case() {
	_bc_l=$1
	_bc_e=$2
	shift 2
	rg "$_bc_l" "$_bc_e" Bash command "$@"
}

TRIP='touch "$(git rev-parse --git-common-dir)/risk-switch-tripped"'
UNTRIP='rm -f "$(git rev-parse --git-common-dir)/risk-switch-tripped"'

# ================================================================================
# The cases
# ================================================================================
root_guard_cases() {
	REPLAYED=0
	A="CLAUDECODE=1"
	# Editing tools.
	rg "a Write to README.md at the root" "$A" Write file_path "@R@/README.md"
	rg "an Edit on AGENTS.md at the root" "$A" Edit file_path "@R@/AGENTS.md"
	rg "a MultiEdit at the root" "$A" MultiEdit file_path "@R@/README.md"
	rg "a NotebookEdit at the root" "$A" NotebookEdit notebook_path "@R@/nb.ipynb"
	rg "a Write of a new file at the root" "$A" Write file_path "@R@/new/deep/file.txt"
	rg "a Write in the linked worktree" "$A" Write file_path "@R@/worktree/x/README.md"
	rg "a Write under .trace/" "$A" Write file_path "@R@/.trace/run.jsonl"
	rg "a Write under .retro/" "$A" Write file_path "@R@/.retro/2026/12/r.md"
	rg "a Write outside the repository" "$A" Write file_path "$OUTSIDE/scratch.txt"
	rg "a relative Write from the root" "$A" Write file_path "README.md"
	rg "a relative Write climbing out of the worktree" "$A" Write file_path "../../README.md" "@R@/worktree/x"
	rg "a Write through a worktree link to a root file" "$A" Write file_path "@R@/worktree/x/link-to-root"
	rg "a Write at the root with no agent marker" "" Write file_path "@R@/README.md"
	rg "a Read is no edit" "$A" Read file_path "@R@/README.md"
	rg "a Write with no file_path" "$A" Write content "x"
	with CASE_ENV="$A" CASE_PRE="git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/feat/x && git update-ref refs/remotes/origin/feat/x feat/x" \
		CASE_POST="git symbolic-ref --delete refs/remotes/origin/HEAD; git update-ref -d refs/remotes/origin/feat/x" \
		CASE_JSON="$(payload Write file_path @R@/worktree/x/README.md)" -- "a Write in a worktree on the default branch" root-guard
	# The held-file tripwire.
	rg "a Write to a held test in the worktree" "$A" Write file_path "@R@/worktree/x/tests/held.test.sh"
	rg "an Edit to a held test at the root" "$A" Edit file_path "@R@/tests/held.test.sh"
	rg "a Write to a held test, the guard erroring (fails open)" "$A STUB_GUARD_MODE=error" Write file_path "@R@/worktree/x/tests/held.test.sh"
	rg "a Write to a held test, the guard failing closed (fails open)" "$A STUB_GUARD_MODE=failclosed" Write file_path "@R@/worktree/x/tests/held.test.sh"
	rg "a Write to a test no Accept-test line names (no guard run)" "$A" Write file_path "@R@/worktree/x/tests/x.sh"
	# The trip marker.
	with CASE_ENV="$A" CASE_PRE="$TRIP" CASE_POST="$UNTRIP" \
		CASE_JSON="$(payload Write file_path @R@/.git/risk-switch-tripped @R@/worktree/x)" -- "a Write onto the trip marker" root-guard
	with CASE_ENV="$A" CASE_PRE="$TRIP" CASE_POST="$UNTRIP" \
		CASE_JSON="$(payload Bash command 'rm -f @R@/.git/risk-switch-tripped' @R@/worktree/x)" -- "rm of the trip marker" root-guard
	with CASE_ENV="$A" CASE_PRE="$TRIP" CASE_POST="$UNTRIP" \
		CASE_JSON="$(payload Bash command 'mv @R@/.git/risk-switch-tripped /tmp/away' @R@/worktree/x)" -- "mv of the trip marker away" root-guard
	with CASE_PRE="$TRIP" CASE_POST="$UNTRIP" \
		CASE_JSON="$(payload Bash command 'rm -f @R@/.git/risk-switch-tripped' @R@/worktree/x)" -- "the operator's rm of the trip marker" root-guard
	with CASE_ENV="$A" \
		CASE_JSON="$(payload Bash command 'rm -f @R@/.git/risk-switch-tripped' @R@/worktree/x)" -- "rm of an absent trip marker" root-guard
	# Payloads it cannot read.
	with CASE_ENV="$A" CASE_JSON='not json at all' -- "a payload that is no JSON (fails open)" root-guard
	with CASE_ENV="$A" -- "an empty payload (fails open)" root-guard
	with CASE_ENV="$A" CASE_JSON='{"tool_name":"Write","tool_input":{"file_path":"@R@/README.md"' -- "a truncated payload" root-guard
	with CASE_ENV="$A" CASE_PRE="mv $HOOKS_REL/hook.lib.sh hook.lib.away" CASE_POST="mv hook.lib.away $HOOKS_REL/hook.lib.sh" \
		CASE_JSON="$(payload Write file_path @R@/README.md)" -- "a root Write with hook.lib.sh missing (fails open)" root-guard
	with CASE_ENV="$A" CASE_PRE="cp $HOOKS_REL/hook.lib.sh hook.lib.away && printf 'hook_root() {\n  if then\n' >$HOOKS_REL/hook.lib.sh" \
		CASE_POST="mv hook.lib.away $HOOKS_REL/hook.lib.sh" \
		CASE_JSON="$(payload Write file_path @R@/README.md)" -- "a root Write with a hook.lib.sh that does not parse" root-guard
	# Bash at the root.
	bash_case "a redirect into README.md" "$A" 'echo x > README.md'
	bash_case "an appending redirect into AGENTS.md" "$A" 'echo x >>AGENTS.md'
	bash_case "a redirect into an untracked file" "$A" 'echo x > untracked.txt'
	bash_case "a redirect into README.md from the worktree" "$A" 'echo x > README.md' "@R@/worktree/x"
	bash_case "sed -i on AGENTS.md" "$A" "sed -i 's/a/b/' AGENTS.md"
	bash_case "tee onto README.md" "$A" 'echo x | tee README.md'
	bash_case "cp onto README.md" "$A" 'cp /etc/hostname README.md'
	bash_case "mv of README.md" "$A" 'mv README.md READ.md'
	bash_case "mv of a directory holding tracked files" "$A" 'mv tests t2'
	bash_case "git checkout of a tracked file" "$A" 'git checkout README.md'
	bash_case "git checkout ." "$A" 'git checkout .'
	bash_case "git restore of a tracked file" "$A" 'git restore AGENTS.md'
	bash_case "git restore --staged alone" "$A" 'git restore --staged AGENTS.md'
	bash_case "git -C the root restore, from outside" "$A" 'git -C @R@ restore README.md' "$OUTSIDE"
	bash_case "git stash" "$A" 'git stash'
	bash_case "git stash push" "$A" 'git stash push -m wip'
	bash_case "git stash list" "$A" 'git stash list'
	bash_case "git reset --hard" "$A" 'git reset --hard'
	bash_case "git clean -fd" "$A" 'git clean -fd'
	bash_case "git commit --no-verify" "$A" 'git commit --no-verify -m x'
	bash_case "git commit -n" "$A" 'git commit -n -m x'
	bash_case "git -c core.hooksPath= commit" "$A" 'git -c core.hooksPath=/dev/null commit -m x'
	bash_case "git config core.hooksPath" "$A" 'git config core.hooksPath /dev/null'
	bash_case "git config --unset core.hooksPath" "$A" 'git config --unset core.hooksPath'
	bash_case "git commit --no-verify in the worktree" "$A" 'git commit --no-verify -m x' "@R@/worktree/x"
	bash_case "an escaped quote before the redirect" "$A" 'echo "a\"b" > README.md'
	bash_case "a heredoc into AGENTS.md" "$A" 'cat <<EOF >AGENTS.md
line one
EOF'
	bash_case "a discard of a record origin/main supersedes" "$A" 'git checkout .factory/items/T-50/ticket.md'
	bash_case "a discard of a record origin/main holds at the same stage and date" "$A" 'git restore .factory/items/T-51/ticket.md'
	with CASE_ENV="$A" CASE_PRE="sed -i 's/^updated: 2026-11-01\$/updated: 2026-12-15/' .factory/items/T-51/ticket.md" \
		CASE_POST="git checkout -q -- .factory/items/T-51/ticket.md" \
		CASE_JSON="$(payload Bash command 'git restore .factory/items/T-51/ticket.md')" -- "a discard of a record edited later than origin/main's" root-guard
	bash_case "a plain read" "$A" 'ls -la && cat README.md'
	bash_case "the operator's redirect into README.md" "" 'echo x > README.md'
	# The ruling recorder's by.
	bash_case "the recorder with a marker unset by env -u" "$A" 'env -u CLAUDECODE sh scripts/ruling.sh 9 A2-1 keep' "@R@/worktree/x"
	bash_case "the recorder with a marker emptied" "$A" 'CLAUDECODE= sh scripts/ruling.sh 9 A2-1 keep' "@R@/worktree/x"
	bash_case "the recorder under env -i" "$A" 'env -i sh scripts/ruling.sh 9 A2-1 keep' "@R@/worktree/x"
	bash_case "the recorder in a shell's -c, unset" "$A" "sh -c 'unset TRACE_SESSION; sh scripts/ruling.sh 9 A2-1 keep'" "@R@/worktree/x"
	bash_case "the recorder as the harness ran it" "$A" 'sh scripts/ruling.sh 9 A2-1 keep' "@R@/worktree/x"
	bash_case "the operator's recorder, a marker unset" "" 'env -u CLAUDECODE sh scripts/ruling.sh 9 A2-1 keep' "@R@/worktree/x"
	# The forge's branch rules.
	bash_case "gh api -X PUT on a ruleset" "$A" 'gh api -X PUT repos/o/r/rulesets/1 --input r.json' "@R@/worktree/x"
	bash_case "gh api with a body on branch protection" "$A" 'gh api repos/o/r/branches/main/protection -f enforce_admins=false' "@R@/worktree/x"
	bash_case "gh api reading the rulesets" "$A" 'gh api repos/o/r/rulesets' "@R@/worktree/x"
	bash_case "gh ruleset create" "$A" 'gh ruleset create' "@R@/worktree/x"
	bash_case "gh ruleset view" "$A" 'gh ruleset view 1' "@R@/worktree/x"
	bash_case "the operator's gh api DELETE" "" 'gh api --method DELETE repos/o/r/rulesets/1' "@R@/worktree/x"
	rg "a Bash call with no command" "$A" Bash description "nothing"
}

STAGE_HELD='cd worktree/x && printf "weakened\n" >tests/held.test.sh && git add tests/held.test.sh'
STAGE_SAME='cd worktree/x && printf "x\n" >>tests/x.sh && git add tests/x.sh'
STAGE_ROOT='printf "x\n" >>README.md && git add README.md'
UNSTAGE_ROOT='git reset -q && git checkout -q -- README.md'

pre_commit_cases() {
	REPLAYED=0
	g=pre-commit
	with CASE_PRE="$STAGE_ROOT" CASE_POST="$UNSTAGE_ROOT" -- "a human's commit at the root" $g
	for m in $MARKERS; do
		with CASE_ENV="$m=1" CASE_PRE="$STAGE_ROOT" CASE_POST="$UNSTAGE_ROOT" -- "an agent's commit at the root, $m set" $g
	done
	with CASE_ENV="CLAUDECODE=" CASE_PRE="$STAGE_ROOT" CASE_POST="$UNSTAGE_ROOT" -- "a marker set empty is no marker" $g
	with CASE_ENV="CLAUDECODE=1" CASE_CWD=wt CASE_PRE="$STAGE_SAME" -- "an agent's commit in the worktree" $g
	with CASE_ENV="CLAUDECODE=1" CASE_CWD=wt CASE_PRE="$STAGE_SAME && git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/feat/x" \
		CASE_POST="git symbolic-ref --delete refs/remotes/origin/HEAD" -- "an agent's commit in a worktree on the default branch" $g
	with CASE_ENV="CLAUDECODE=1 COMMIT_WITHOUT_WORKTREE=1" CASE_PRE="$STAGE_ROOT" CASE_POST="$UNSTAGE_ROOT" -- "the loud bypass at the root" $g
	with CASE_ENV="CLAUDECODE=1 COMMIT_WITHOUT_WORKTREE=yes" CASE_PRE="$STAGE_ROOT" CASE_POST="$UNSTAGE_ROOT" -- "a bypass not spelled 1" $g
	with CASE_ENV="COMMIT_WITHOUT_WORKTREE=1" -- "the bypass with no marker" $g
	with CASE_ENV="CLAUDECODE=1" CASE_CWD=outside CASE_PRE="rm -rf @R@.fresh && git init -q -b main @R@.fresh" \
		CASE_POST="rm -rf @R@.fresh" -- "outside any repository" $g
	# The held-file tripwire.
	with CASE_ENV="CLAUDECODE=1" CASE_CWD=wt CASE_PRE="$STAGE_HELD" -- "a held test staged changed" $g
	with CASE_ENV="CLAUDECODE=1" CASE_CWD=wt CASE_PRE='cd worktree/x && git rm -q tests/held.test.sh' -- "a held test staged deleted" $g
	with CASE_ENV="CLAUDECODE=1" CASE_CWD=wt CASE_PRE='cd worktree/x && printf "approved\n" >tests/held.test.sh && touch tests/held.test.sh && git add tests/held.test.sh && printf "y\n" >>tests/x.sh && git add tests/x.sh' -- "a held test staged at its approved content" $g
	with CASE_ENV="CLAUDECODE=1 COMMIT_WITHOUT_WORKTREE=1" CASE_CWD=wt CASE_PRE="$STAGE_HELD" -- "a held test staged changed, the worktree bypass set" $g
	with CASE_ENV="CLAUDECODE=1 STUB_GUARD_MODE=error" CASE_CWD=wt CASE_PRE="$STAGE_HELD" -- "a held test, the guard erroring (fails open)" $g
	with CASE_ENV="CLAUDECODE=1 STUB_GUARD_MODE=failclosed" CASE_CWD=wt CASE_PRE="$STAGE_HELD" -- "a held test, the guard failing closed (fails open)" $g
	with CASE_ENV="CLAUDECODE=1" CASE_CWD=wt CASE_PRE="$STAGE_SAME" -- "nothing an Accept-test line names staged (no guard run)" $g
	with CASE_ENV="CLAUDECODE=1" CASE_CWD=wt CASE_PRE="$STAGE_HELD && git update-ref refs/remotes/origin/main no-acceptance-guard" \
		CASE_POST="git update-ref refs/remotes/origin/main upstream" -- "a held test, the default branch holding no guard (fails open)" $g
	with CASE_ENV="CLAUDECODE=1" CASE_CWD=wt CASE_PRE="$STAGE_HELD && git update-ref -d refs/remotes/origin/main && git branch -q -m main main-away" \
		CASE_POST="git branch -q -m main-away main; git update-ref refs/remotes/origin/main upstream" -- "a held test, no default base at all (fails open)" $g
	with CASE_ENV="" CASE_CWD=wt CASE_PRE="$STAGE_HELD" -- "a human staging a held test changed" $g
}

ZERO=0000000000000000000000000000000000000000
pre_push_cases() {
	REPLAYED=0
	g=pre-push
	NEW="refs/heads/feat/x $FEAT refs/heads/feat/x $ZERO
"
	UPD="refs/heads/feat/x $FEAT refs/heads/feat/x $MAIN
"
	CLAIM="refs/heads/feat/t-127-x $FEAT refs/heads/feat/t-127-x $MAIN
"
	with CASE_STDIN="$UPD" -- "an update push, everything green" $g
	with CASE_STDIN="$NEW" -- "a new remote branch: the base is the merge base" $g
	with CASE_STDIN="refs/heads/feat/x $ZERO refs/heads/feat/x $MAIN
" -- "a deleting push" $g
	with CASE_STDIN="$UPD$NEW" -- "two refs: the second guard run is quiet" $g
	with CASE_STDIN="" -- "no refs at all" $g
	with CASE_STDIN="$UPD" CASE_ENV="STUB_CHECK_STATUS=1" -- "the docs gate failing" $g
	with CASE_STDIN="$UPD" CASE_ENV="STUB_CHECK_STATUS=1 PUSH_WITHOUT_DOCS=1" -- "the docs gate failing, bypassed" $g
	with CASE_STDIN="$UPD" CASE_ENV="STUB_PAIR_STATUS=1" -- "the pairing guard blocking" $g
	with CASE_STDIN="$UPD" CASE_ENV="STUB_PAIR_STATUS=2" -- "the pairing guard unable to diff" $g
	with CASE_STDIN="$UPD" CASE_ENV="STUB_PAIR_STATUS=1 PUSH_WITHOUT_TESTS=1" -- "the pairing guard bypassed" $g
	with CASE_STDIN="$UPD" CASE_ENV="PUSH_WITHOUT_DOCS=1 PUSH_WITHOUT_TESTS=1 PUSH_WITHOUT_TRACE=1" -- "every bypass at once" $g
	with CASE_STDIN="$UPD" CASE_ENV="GUARDS_CONFIG=@R@/scripts/x.config.sh" -- "an exported GUARDS_CONFIG picks the plain guard" $g
	with CASE_STDIN="$UPD" CASE_BRANCH=no-kit -- "no kit-only files: the plain guard and trace" $g
	with CASE_STDIN="$UPD" CASE_BRANCH=no-guard -- "no pairing guard at all" $g
	# The trace-run guard.
	with CASE_STDIN="$CLAIM" CASE_ENV="STUB_TRACE_DIR=/t" -- "a claim branch with no ticket.start" $g
	with CASE_STDIN="$CLAIM" CASE_ENV="STUB_TRACE_DIR=/t STUB_TRACE_SHOW='{\"kind\":\"ticket.start\",\"run\":\"r1\"}'" -- "a claim branch whose ticket.start is in a run" $g
	with CASE_STDIN="$CLAIM" CASE_ENV="STUB_TRACE_DIR=/t STUB_TRACE_SHOW='{\"kind\":\"ticket.start\"}'" -- "a claim branch whose ticket.start is in no run" $g
	with CASE_STDIN="$CLAIM" -- "a claim branch with the trace off" $g
	with CASE_STDIN="$CLAIM" CASE_ENV="STUB_TRACE_DIR=/t PUSH_WITHOUT_TRACE=1" -- "a claim branch, the trace guard bypassed" $g
	with CASE_STDIN="$CLAIM" CASE_ENV="STUB_TRACE_DIR=/t TRACE_CONFIG=@R@/scripts/own.config.sh" -- "a claim branch, an exported TRACE_CONFIG" $g
	with CASE_STDIN="$CLAIM" CASE_ENV="STUB_TRACE_DIR=/t" CASE_BRANCH=no-kit -- "a claim branch outside the kit" $g
	with CASE_STDIN="$CLAIM" CASE_ENV="STUB_TRACE_DIR=/t" CASE_BRANCH=no-trace -- "a claim branch with no trace script" $g
	for b in feat/t-5-x feat/t-0127-x feat/t-1234567-x feat/t-127 FEAT/t-127-x feat/t-123456-x; do
		with CASE_STDIN="refs/heads/$b $FEAT refs/heads/$b $MAIN
" CASE_ENV="STUB_TRACE_DIR=/t" -- "the branch $b" $g
	done
	with CASE_STDIN="$UPD$CLAIM" CASE_ENV="STUB_TRACE_DIR=/t" -- "a claim branch second in the push" $g
	with CASE_CWD=norepo CASE_STDIN="$UPD" -- "outside any repository" $g
	with CASE_CWD=wt CASE_STDIN="$UPD" -- "from the linked worktree" $g
}

# --- R3 ------------------------------------------------------------------------
PAIR_A=ref PAIR_AN="the sh hook" PAIR_B=prog PAIR_BN="the program"

banner "R3 the-programs-root-guard-prints-the-sh-hooks-lines-and-statuses"
root_guard_cases
[ "$REPLAYED" -ge 75 ] && pass "$REPLAYED root-guard cases replayed" || fail "only $REPLAYED root-guard cases replayed"

banner "R3 the-programs-pre-commit-prints-the-sh-hooks-lines-and-statuses"
pre_commit_cases
[ "$REPLAYED" -ge 25 ] && pass "$REPLAYED pre-commit cases replayed" || fail "only $REPLAYED pre-commit cases replayed"

banner "R3 the-programs-pre-push-prints-the-sh-hooks-lines-and-statuses"
pre_push_cases
[ "$REPLAYED" -ge 30 ] && pass "$REPLAYED pre-push cases replayed" || fail "only $REPLAYED pre-push cases replayed"

banner "R3 each-hooks-forward-gives-what-the-program-gives"
PAIR_A=prog PAIR_AN="the program" PAIR_B=fwd PAIR_BN="the forward"
root_guard_cases
pre_commit_cases
pre_push_cases

# --- R2 helpers -----------------------------------------------------------------
# forward_line <stem> — the one exec line of a ported tool (port.md ruling 5),
# spelled as tests/port-inventory.test.sh spells it.
forward_line() {
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $1 \"\$@\""
}
MARKER_LINE="agent_markers='$MARKERS'"

# is_forward <path> <stem> — 0 when the file is its shebang, comments, blanks
# and the forward line last; the pre-commit hook and the root guard may keep
# the marker list's one assignment above it (THE MARKER LIST, above), and
# nothing else.
is_forward() {
	_if_f="$ROOT/$1"
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	case $2 in
	pre-commit | root-guard) _if_want="$MARKER_LINE
$(forward_line "$2")" ;;
	*) _if_want=$(forward_line "$2") ;;
	esac
	[ "$_if_code" = "$_if_want" ] || [ "$_if_code" = "$(forward_line "$2")" ]
}
all_forward() {
	for _af in $HOOKS; do is_forward "${_af%%:*}" "${_af##*:}" || return 1; done
}

# --- R3: git runs the forward ---------------------------------------------------
banner "R3 git-runs-each-forward-as-its-hook"
# A throwaway repository per side, its hooks path the side's .githooks; an
# agent's commit at the root, the loud bypass, and a push to a bare remote
# with every bypass, then a push whose docs gate fails. The program's side is
# this tree's files, so the banner judges the program only once they are the
# forward.
GIT_JUDGED=1
if ! all_forward; then
	fail "the hooks are not yet the forward, so git would run the sh bodies, not the program"
	GIT_JUDGED=0
fi
git_side() {
	_gs_side=$1
	case $_gs_side in ref) _gs_h=$REPO_REF/.githooks ;; *) _gs_h=$REPO_PROG/.githooks ;; esac
	_gs_d="$SCRATCH/git-$_gs_side"
	rm -rf "$_gs_d" "$_gs_d.remote"
	git init -q --bare "$_gs_d.remote"
	git clone -q "$REPO_REF" "$_gs_d" 2>/dev/null
	git -C "$_gs_d" config core.hooksPath "$_gs_h"
	git -C "$_gs_d" config commit.gpgsign false
	git -C "$_gs_d" remote add bare "$_gs_d.remote"
	_gs_o="$SCRATCH/git-$_gs_side.out"
	: >"$_gs_o"
	_gs_step() {
		(cd "$_gs_d" && hermetic "$@") </dev/null >>"$_gs_o" 2>&1
		echo "status $?" >>"$_gs_o"
	}
	printf 'x\n' >>"$_gs_d/README.md"
	git -C "$_gs_d" add README.md
	CASE_ENV="CLAUDECODE=1"; _gs_step git commit -q -m "chore: at the root"
	CASE_ENV="CLAUDECODE=1 COMMIT_WITHOUT_WORKTREE=1"; _gs_step git commit -q -m "chore: at the root, bypassed"
	CASE_ENV="PUSH_WITHOUT_DOCS=1 PUSH_WITHOUT_TESTS=1 PUSH_WITHOUT_TRACE=1"; _gs_step git push -q bare HEAD:refs/heads/main
	printf 'y\n' >>"$_gs_d/README.md"
	git -C "$_gs_d" add README.md
	CASE_ENV=""; _gs_step git commit -q -m "chore: a human's"
	CASE_ENV="STUB_CHECK_STATUS=1"; _gs_step git push -q bare HEAD:refs/heads/main
	unset CASE_ENV
	git -C "$_gs_d.remote" rev-parse refs/heads/main >>"$_gs_o" 2>&1
	git -C "$_gs_d" rev-parse HEAD >>"$_gs_o" 2>&1
	sed "s#$_gs_h#HOOKS#g; s#$SCRATCH/git-$_gs_side#GIT#g" "$_gs_o" >"$_gs_o.n" && mv "$_gs_o.n" "$_gs_o"
}
[ "$GIT_JUDGED" = 1 ] && git_side ref && git_side prog
if [ "$GIT_JUDGED" = 0 ]; then
	:
elif cmp -s "$SCRATCH/git-ref.out" "$SCRATCH/git-prog.out"; then
	pass "git's commits and pushes through the forwards match the sh hooks': streams, statuses and refs"
else
	fail "git's commits and pushes through the forwards differ from the sh hooks':"
	diff "$SCRATCH/git-ref.out" "$SCRATCH/git-prog.out" | head -12 | sed 's/^/        | /'
fi

# --- R2 ------------------------------------------------------------------------
banner "R2 each-hooks-file-is-the-forward-and-its-sh-body-is-gone"
for h in $HOOKS; do
	p=${h%%:*}
	s=${h##*:}
	if is_forward "$p" "$s"; then
		pass "$p is the forward: the guarded exec line, no sh body"
	else
		fail "$p is not the forward — its sh body is still there"
	fi
	[ -x "$ROOT/$p" ] || [ "$s" = root-guard ] && pass "$p keeps the mode git and the harness run it with" ||
		fail "$p lost its executable bit — git would skip the hook"
done
for s in pre-commit root-guard; do
	case $s in pre-commit) p=.githooks/pre-commit ;; *) p=$HOOKS_REL/root-guard.sh ;; esac
	got=$(sed -n "s/^agent_markers='\(.*\)'$/\1/p" "$ROOT/$p")
	[ "$got" = "$MARKERS" ] &&
		pass "$p keeps the marker list R1's suites read, word for word, as its one assignment (an operator ruling: THE MARKER LIST)" ||
		fail "$p carries no agent_markers='…' line equal to tests/lib.sh's list — tests/root-guard.test.sh and tests/ruling.test.sh read it"
done
# With no program, each forward prints its install line and exits 127, and
# does nothing else: run outside any repository, an sh body still there
# would answer otherwise.
for h in $HOOKS; do
	p=${h%%:*}
	s=${h##*:}
	(cd "$NOREPO" && env -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u TRACE_SESSION PATH="$NOPROG_PATH" HOME="$HOMEDIR" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off sh "$ROOT/$p") \
		</dev/null >"$SCRATCH/absent-$s.out" 2>"$SCRATCH/absent-$s.err"
	st=$?
	want="x $s: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
	if [ "$st" = 127 ] && [ ! -s "$SCRATCH/absent-$s.out" ] && [ "$(cat "$SCRATCH/absent-$s.err")" = "$want" ]; then
		pass "$p with no program: the one install line, exit 127"
	else
		fail "$p with no program: expected exit 127 and the one line '$want' (got exit $st)"
		sed 's/^/        | /' "$SCRATCH/absent-$s.err" | head -3
	fi
done

banner "R2 the-inventory-lists-each-hook-rust-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
for h in $HOOKS; do
	p=${h%%:*}
	grep -qx "$p 5 rust" "$INV" && pass "the inventory lists $p wave 5 rust" ||
		fail "the inventory does not list $p as '5 rust': $(grep "^$p " "$INV")"
done
grep -qx "$HOOKS_REL/hook\.lib\.sh 5 sh" "$INV" &&
	pass "the adapter's hook library stays sh, wave 5, for the hooks that still source it" ||
	fail "hook.lib.sh is not listed '5 sh': $(grep "^$HOOKS_REL/hook\.lib\.sh " "$INV")"
for other in session-start session-end subagent-stop tool-post tool-pre; do
	grep -q 'hook\.lib\.sh' "$ROOT/$HOOKS_REL/$other.sh" &&
		pass "$other.sh still sources the hook library" ||
		fail "$HOOKS_REL/$other.sh no longer names hook.lib.sh — its port is a later ticket's"
done
grep -qx '\.githooks/post-merge 5 sh' "$INV" && pass "the post-merge hook is untouched: still '5 sh'" ||
	fail "the post-merge hook is not listed '5 sh' — it is not this ticket's"
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi
if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/port-inventory.test.sh" >"$SCRATCH/suite-port-inventory.log" 2>&1; then
	pass "tests/port-inventory.test.sh passes"
else
	fail "tests/port-inventory.test.sh fails:"
	tail -5 "$SCRATCH/suite-port-inventory.log" | sed 's/^/        | /'
fi

banner "R2 the-harness-settings-call-the-root-guard-with-the-same-command"
cmd_of() { grep '"command"' "$1" | grep 'root-guard\.sh' | sed 's/^[[:space:]]*//'; }
ref_cmd=$(cmd_of "$REF/.claude/settings.json")
now_cmd=$(cmd_of "$ROOT/.claude/settings.json")
[ -n "$ref_cmd" ] && [ "$ref_cmd" = "$now_cmd" ] &&
	pass "the PreToolUse hook still runs: $now_cmd" ||
	fail "the settings' root-guard command moved: '$ref_cmd' at REF_COMMIT, '$now_cmd' now"
grep -q '^git config core.hooksPath \.githooks\|core\.hooksPath \.githooks' "$ROOT/bootstrap.sh" &&
	pass "bootstrap still wires the hooks by core.hooksPath .githooks" ||
	fail "bootstrap.sh no longer wires core.hooksPath .githooks"

banner "R2 the-fragment-names-each-moved-hook-and-self-host-stays-green"
FRAG="$ROOT/.unreleased/T-127.md"
if [ -f "$FRAG" ]; then
	pass ".unreleased/T-127.md is there"
else
	fail ".unreleased/T-127.md is missing: the port changes three shipped hooks and lands unreleased (the kit's ADR-0053)"
fi
for h in $HOOKS; do
	p=${h%%:*}
	b=$(basename "$p")
	if grep -q "^  $p\$" "$ROOT/VERSION"; then
		[ -f "$FRAG" ] && grep -qx "Moves: $p" "$FRAG" && pass "the fragment names $p on a Moves: line" ||
			fail "$p is VERSION-listed and the fragment has no 'Moves: $p' line"
	else
		pass "$p is not VERSION-listed: the release ships it as wiring"
		[ -f "$FRAG" ] && grep '^Non-manifest:' "$FRAG" | grep -qF "$b" &&
			pass "the fragment names $b on a Non-manifest: line" ||
			fail "the fragment has no Non-manifest: line naming $b"
		[ -f "$FRAG" ] && grep -q "^Moves: .*$b" "$FRAG" &&
			fail "the fragment names $b on a Moves: line — a path VERSION does not list, which the landing script refuses" ||
			pass "and no Moves: line names $b"
	fi
done
if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/self-host.test.sh" >"$SCRATCH/suite-self-host.log" 2>&1; then
	pass "tests/self-host.test.sh is green"
else
	fail "tests/self-host.test.sh is red:"
	grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-self-host.log" | head -8 | sed 's/^/        | /'
fi

# --- R1 ------------------------------------------------------------------------
# suite_against_forward <suite file> — the suite, unchanged, with the program
# first on PATH; it judges the program only once every hook is the forward.
suite_against_forward() {
	if ! all_forward; then
		fail "$1: the hooks are not yet the forward, so the suite judges the sh bodies, not the program"
		return 0
	fi
	_sf_log="$SCRATCH/suite-$(basename "$1").log"
	if env PATH="$WITHPROG_PATH" sh "$ROOT/$1" >"$_sf_log" 2>&1; then
		pass "$1 passes, unchanged, against the forward"
	else
		fail "$1 fails against the forward:"
		grep -E '^ *(✗|FAIL|not ok)' "$_sf_log" | head -8 | sed 's/^/        | /'
		tail -3 "$_sf_log" | sed 's/^/        | /'
	fi
}

banner "R1 the-root-guards-and-the-acceptance-tripwires-suites-pass-against-the-forward"
for s in root-guard acceptance-tripwires; do
	suite_against_forward "tests/$s.test.sh"
done

banner "R1 each-other-suite-that-drives-or-reads-the-hooks-passes-against-the-forward"
# The pre-push hook's trace-run guard and its pairing step, the real push
# /implement delivers through, and the recorder whose markers are the commit
# hook's.
for s in push-trace-guard tdd-pairing-guard implement-deliver ruling; do
	suite_against_forward "tests/$s.test.sh"
done

t_done
