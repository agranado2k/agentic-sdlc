#!/bin/sh
# tests/root-guard.test.sh — the root checkout refuses an agent's edit and an
# agent's commit (hard rule 1, ticket #392).
#
# WHY TWO LAYERS. Git has no hook for an edit, so the rule is held twice:
#
#   1. THE AGENT HARNESS LAYER refuses the edit. A pre-tool hook in the Claude
#      Code adapter reads the tool payload, resolves the target path against
#      the repository's MAIN working tree (found through git's common
#      directory, so a session started inside a worktree still knows which
#      tree is the root), and blocks a path inside that tree but not inside a
#      linked worktree off the default branch — the commit hook's line, any
#      linked worktree open wherever it lives (#542) — the runtime
#      directories `.trace/` and `.retro/` excepted.
#      For Bash it is a tripwire: a redirect into, or `sed -i`, `tee`, `cp`,
#      `mv`, `git checkout` / `git restore` on, a TRACKED file at the root, and
#      the three ways around the git layer (`--no-verify`, `-c
#      core.hooksPath`, `git config core.hooksPath`) where git acts there.
#      Wherever the session works, it also keeps the kill switch's trip
#      marker (runtime/R103), the ruling recorder's `by` (runtime/R149)
#      and the forge's branch rules (#950) from an agent.
#   2. THE GIT LAYER refuses an agent's commit. `.githooks/pre-commit` refuses
#      a commit from the main working copy or on the default branch when an
#      agent-harness marker is in the environment, and lets a human with none
#      through; a loud bypass in the pre-push hook's shape, never printed to
#      the agent it refuses. Git lets any committer skip a hook, so this layer
#      is a guard a cooperative agent meets; layer 1 is the one that refuses.
#
# On 2026-10-01 a session edited two suites in the root checkout and left
# them uncommitted; the root's `main` then could not fast-forward for a day.
# Nothing enforced the rule. Every case below was driven RED first (hard rule
# 9), against no guard at all.
#
# Usage: sh tests/root-guard.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
t_init

KIT="$ROOT"
GUARD_SRC="$KIT/adapters/claude-code/hooks/root-guard.sh"
PRECOMMIT_SRC="$KIT/.githooks/pre-commit"

# --- fixture ------------------------------------------------------------------
# A repository with a tracked README.md and AGENTS.md at its root, the guard
# copied in where the adapter keeps it (the hook finds its repository from its
# own location, never from the caller's cwd), and one linked worktree under
# `worktree/x` on a feature branch.
t_repo
FIX=$(cd "$REPO" && pwd -P)
printf 'readme\n' >"$FIX/README.md"
printf 'manual\n' >"$FIX/AGENTS.md"
printf 'worktree/\n.trace/\n.retro/\n' >"$FIX/.gitignore"
mkdir -p "$FIX/tests" && printf 'echo hi\n' >"$FIX/tests/x.sh"
mkdir -p "$FIX/.githooks"
[ -f "$PRECOMMIT_SRC" ] && cp "$PRECOMMIT_SRC" "$FIX/.githooks/pre-commit"
t_commit "$FIX" "chore: tracked files" >/dev/null
git -C "$FIX" worktree add -q "$FIX/worktree/x" -b feat/x 2>/dev/null
WT="$FIX/worktree/x"

HOOKDIR="$FIX/adapters/claude-code/hooks"
mkdir -p "$HOOKDIR"
[ -f "$GUARD_SRC" ] && cp "$GUARD_SRC" "$HOOKDIR/root-guard.sh"
cp "$KIT/adapters/claude-code/hooks/hook.lib.sh" "$HOOKDIR/hook.lib.sh"
GUARD="$HOOKDIR/root-guard.sh"

OUTSIDE=$(mktemp -d "$SCRATCH/outside.XXXXXX") || exit 2

# json_str <text> — <text> as a JSON string body: backslash and quote escaped.
# Newlines and tabs are written as their escapes, so a multi-line command
# (a heredoc, a continuation line) arrives on one line, as it does live.
json_str() {
	printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' |
		awk '{ gsub(/\t/, "\\t"); printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }'
}

# payload <tool> <key> <value> [<cwd>] — one compact PreToolUse payload, the
# shape a live hook receives: the whole object on one line.
payload() {
	printf '{"session_id":"s-1","transcript_path":"/nowhere.jsonl","cwd":"%s","permission_mode":"default","hook_event_name":"PreToolUse","tool_name":"%s","tool_input":{"%s":"%s"},"tool_use_id":"toolu_1"}' \
		"$(json_str "${4:-$FIX}")" "$1" "$2" "$(json_str "$3")"
}

# guard_on <payload> — run the guard with the payload on stdin; T_OUT, T_ERR,
# T_STATUS as t_exec sets them.
guard_on() {
	printf '%s' "$1" >"$SCRATCH/payload.json"
	t_exec sh "$GUARD" <"$SCRATCH/payload.json"
}

# refused <label> — status 2 (the agent harness's blocking status), the rule
# named on stderr, and nothing on stdout.
refused() {
	expect_status 2 "$1 is refused with the blocking status"
	case $T_ERR in
	*'hard rule 1'*) pass "and stderr names hard rule 1" ;;
	*) fail "$1: stderr does not name hard rule 1: $T_ERR" ;;
	esac
	expect_out_is "" "and stdout stays empty"
}

# allowed <label> — status 0 and silence on stdout.
allowed() {
	expect_status 0 "$1 goes through"
	expect_out_is "" "and stdout stays empty"
}

# ---------------------------------------------------------------------------
banner "1. The files exist"
# ---------------------------------------------------------------------------
[ -f "$GUARD_SRC" ] && pass "the adapter carries the root guard hook" ||
	fail "adapters/claude-code/hooks/root-guard.sh does not exist"
[ -f "$PRECOMMIT_SRC" ] && pass ".githooks/pre-commit exists" ||
	fail ".githooks/pre-commit does not exist"
[ -x "$PRECOMMIT_SRC" ] && pass "and it is executable, as git requires of a hook" ||
	fail ".githooks/pre-commit is not executable — git would skip it with a hint, silently in CI"

# ---------------------------------------------------------------------------
banner "2. The agent harness layer: a write at the root is refused"
# ---------------------------------------------------------------------------
guard_on "$(payload Write file_path "$FIX/README.md")"
refused "a Write to README.md at the root"
case $T_ERR in
*worktree*) pass "and the reason points at a worktree" ;;
*) fail "the reason does not mention a worktree: $T_ERR" ;;
esac

# The demo line: an Edit on AGENTS.md from the root is refused, and the
# message says to open a worktree.
guard_on "$(payload Edit file_path "$FIX/AGENTS.md")"
refused "an Edit on AGENTS.md at the root"
case $T_ERR in
*'git worktree add'*) pass "and the message says how to open a worktree" ;;
*) fail "the message does not say how to open a worktree: $T_ERR" ;;
esac

guard_on "$(payload MultiEdit file_path "$FIX/README.md")"
refused "a MultiEdit at the root"
guard_on "$(payload NotebookEdit notebook_path "$FIX/nb.ipynb")"
refused "a NotebookEdit at the root (the notebook editor names its path notebook_path)"
guard_on "$(payload Write file_path "$FIX/new-file.md")"
refused "a Write that creates a NEW file at the root"
guard_on "$(payload Write file_path "README.md")"
refused "a relative path, resolved against the payload's cwd"
guard_on "$(payload Write file_path "$WT/../../README.md")"
refused "a path that climbs out of a worktree with .."

# ---------------------------------------------------------------------------
banner "3. The agent harness layer: what passes"
# ---------------------------------------------------------------------------
guard_on "$(payload Write file_path "$WT/README.md")"
allowed "the same Write under worktree/x"
guard_on "$(payload Write file_path "$WT/brand/new/dir/file.md")"
allowed "a Write that creates new directories inside a worktree"
guard_on "$(payload Write file_path "$OUTSIDE/README.md")"
allowed "a Write outside the repository"
guard_on "$(payload Write file_path "$FIX/.trace/events/2026-10-01.jsonl")"
allowed "a Write under .trace/"
guard_on "$(payload Write file_path "$FIX/.retro/2026/10/retro.md")"
allowed "a Write under .retro/"
guard_on "$(payload Write file_path "README.md" "$WT")"
allowed "a relative path from a cwd inside the worktree"
guard_on "$(payload Read file_path "$FIX/README.md")"
allowed "a tool that does not edit (Read)"

# A session started INSIDE a worktree runs the worktree's copy of the hook:
# the root it guards is still the main working tree, found through git's
# common directory — and the worktree's own files are not the root's.
mkdir -p "$WT/adapters/claude-code/hooks"
[ -f "$GUARD_SRC" ] && cp "$GUARD_SRC" "$WT/adapters/claude-code/hooks/root-guard.sh"
cp "$KIT/adapters/claude-code/hooks/hook.lib.sh" "$WT/adapters/claude-code/hooks/hook.lib.sh"
printf '%s' "$(payload Write file_path "$WT/README.md" "$WT")" >"$SCRATCH/payload.json"
t_exec sh "$WT/adapters/claude-code/hooks/root-guard.sh" <"$SCRATCH/payload.json"
allowed "the worktree's copy of the hook, writing in that worktree"
printf '%s' "$(payload Write file_path "$FIX/README.md" "$WT")" >"$SCRATCH/payload.json"
t_exec sh "$WT/adapters/claude-code/hooks/root-guard.sh" <"$SCRATCH/payload.json"
refused "the worktree's copy of the hook, writing at the main root"

# ---------------------------------------------------------------------------
banner "4. The agent harness layer: Bash is a tripwire"
# ---------------------------------------------------------------------------
guard_on "$(payload Bash command 'echo hi > README.md')"
refused "a Bash redirect into README.md"
guard_on "$(payload Bash command 'echo hi >>README.md')"
refused "an appending redirect with no space"
guard_on "$(payload Bash command "printf \"%s\\n\" \"a\" > \"$FIX/README.md\"")"
refused "a redirect after escaped quotes, into a quoted absolute path"
guard_on "$(payload Bash command 'sed -i s/readme/x/ README.md')"
refused "sed -i on a tracked file"
guard_on "$(payload Bash command 'echo hi | tee README.md')"
refused "tee into a tracked file"
guard_on "$(payload Bash command 'cp /etc/hostname AGENTS.md')"
refused "cp onto a tracked file"
guard_on "$(payload Bash command 'mv README.md elsewhere.md')"
refused "mv of a tracked file"
guard_on "$(payload Bash command 'git checkout -- README.md')"
refused "git checkout of a tracked file"
guard_on "$(payload Bash command 'git restore README.md')"
refused "git restore of a tracked file"
guard_on "$(payload Bash command 'cd /tmp && echo hi > README.md' "$FIX")"
allowed "a redirect after cd elsewhere"
guard_on "$(payload Bash command "cd worktree/x && echo hi > README.md")"
allowed "a redirect after cd into a worktree"

guard_on "$(payload Bash command 'sh tests/x.sh')"
allowed "sh tests/x.sh"
guard_on "$(payload Bash command 'cat README.md > /dev/null 2>&1')"
allowed "a read whose redirects go to /dev/null"
guard_on "$(payload Bash command 'echo hi > untracked-scratch.txt')"
allowed "a redirect into an UNTRACKED file at the root"
guard_on "$(payload Bash command 'cp README.md /tmp/copy.md')"
allowed "cp FROM a tracked file to somewhere else"
guard_on "$(payload Bash command 'echo hi > README.md' "$WT")"
allowed "a redirect from a cwd inside the worktree"
guard_on "$(payload Bash command 'git checkout -b feat/y')"
allowed "git checkout of a branch name that is no tracked file"

# The tripwire's own edge cases (the review's LOW findings): `cd` options are
# not its directory, `git -C` moves where git acts, and a restore that only
# touches the index writes no file.
guard_on "$(payload Bash command 'cd -P . && echo x > README.md')"
refused "a redirect after cd -P ."
guard_on "$(payload Bash command "git -C $FIX checkout -- README.md" "$WT")"
refused "git -C <the root> checkout from a cwd inside the worktree"
guard_on "$(payload Bash command "git -C $OUTSIDE checkout -- README.md")"
allowed "git -C <elsewhere> checkout, which writes elsewhere"
guard_on "$(payload Bash command 'git restore --staged README.md')"
allowed "git restore --staged, which touches only the index"
guard_on "$(payload Bash command 'git restore -S README.md')"
allowed "git restore -S, the same"
guard_on "$(payload Bash command 'git restore --staged --worktree README.md')"
refused "git restore --staged --worktree, which writes the file"

# ---------------------------------------------------------------------------
banner "4b. The agent harness layer: Bash may not walk past the commit guard"
# ---------------------------------------------------------------------------
# The commit guard is a git hook, and git has three ways around its own hooks.
# From the main working tree the agent harness layer refuses all three, since
# it is the layer an agent cannot opt out of (review finding M-1).
guard_on "$(payload Bash command 'git commit --no-verify -m x')"
refused "git commit --no-verify from the root"
guard_on "$(payload Bash command 'git commit -qn -m x')"
refused "git commit -n (the short form) from the root"
# A cluster whose `n` is an option's argument is not --no-verify (review
# finding L-1): `-uno` is `-u no`, and `-m` takes the next word whole.
guard_on "$(payload Bash command 'git commit -uno -m x')"
allowed "git commit -uno, where n is -u's argument"
guard_on "$(payload Bash command 'git commit -m -n')"
allowed "git commit -m -n, where -n is the message"
guard_on "$(payload Bash command 'git commit -Fn')"
allowed "git commit -Fn, where n is -F's file"
guard_on "$(payload Bash command 'git commit -anm x')"
refused "git commit -anm x, where n is a flag of its own"
guard_on "$(payload Bash command 'git -c core.hooksPath=/dev/null commit -m x')"
refused "git -c core.hooksPath=… from the root"
guard_on "$(payload Bash command 'git -c core.hookspath=/dev/null commit -m x')"
refused "git -c with the key in another case (git config keys are case-blind)"
guard_on "$(payload Bash command 'git config core.hooksPath /dev/null')"
refused "git config core.hooksPath <value> from the root"
guard_on "$(payload Bash command 'git config --unset core.hooksPath')"
refused "git config --unset core.hooksPath from the root"
guard_on "$(payload Bash command 'git config set core.hooksPath x')"
refused "git config set core.hooksPath from the root"
guard_on "$(payload Bash command 'git config core.hooksPath')"
allowed "git config core.hooksPath with no value, which only reads it"
guard_on "$(payload Bash command 'git commit --no-verify -m x' "$WT")"
allowed "git commit --no-verify from a cwd inside the worktree"
guard_on "$(payload Bash command 'cd worktree/x && git commit --no-verify -m x')"
allowed "git commit --no-verify after cd into a worktree"
guard_on "$(payload Bash command "git -C $WT commit --no-verify -m x")"
allowed "git -C <a worktree> commit --no-verify from the root"

# ---------------------------------------------------------------------------
banner "4c. The Bash plan: heredocs, continuation lines and command prefixes"
# ---------------------------------------------------------------------------
# The plan reads a command roughly as a shell would. Each of these is a branch
# of it that review finding H-1 found untested.
guard_on "$(payload Bash command "cat <<EOF >/tmp/rg-note.txt
echo hi > README.md
EOF")"
allowed "a heredoc whose BODY names a redirect into README.md (the body is data)"
guard_on "$(payload Bash command "cat <<'EOF' >/tmp/rg-note.txt
echo hi > README.md
EOF
echo done > README.md")"
refused "a redirect into README.md on the line after a quoted heredoc ends"
guard_on "$(payload Bash command "cat <<-EOF >/tmp/rg-note.txt
	sed -i s/a/b/ README.md
	EOF
echo done > README.md")"
refused "a redirect after a <<- heredoc whose tab-indented terminator ends it"
guard_on "$(payload Bash command "cat <<-EOF >/tmp/rg-note.txt
	sed -i s/a/b/ README.md
	EOF")"
allowed "the same <<- heredoc alone, its body data"
guard_on "$(payload Bash command 'echo hi \
  > README.md')"
refused "a redirect split across a backslash-newline"
guard_on "$(payload Bash command 'sed -i s/readme/x/ \
  README.md')"
refused "sed -i whose operand is on a continuation line"
guard_on "$(payload Bash command 'env FOO=1 sed -i s/readme/x/ README.md')"
refused "sed -i behind env VAR=…"
guard_on "$(payload Bash command 'sudo tee README.md </dev/null')"
refused "tee behind sudo"
guard_on "$(payload Bash command 'FOO=bar git checkout -- README.md')"
refused "git checkout behind a VAR= assignment"
guard_on "$(payload Bash command 'env -u X GIT_TRACE=1 git commit --no-verify -m x')"
refused "git commit --no-verify behind env with an option and an assignment"
guard_on "$(payload Bash command 'FOO=bar cat README.md')"
allowed "a read behind a VAR= assignment"

# ---------------------------------------------------------------------------
banner "4d. The Bash plan: whole-tree and directory discards at the root"
# ---------------------------------------------------------------------------
# The incident #392 came from was a discard of working changes at the root, not
# one file's write (review finding M-2). Where git acts at the root, each of
# these is refused; in a worktree, each goes through.
for c in 'git checkout .' 'git checkout -- .' 'git checkout -- tests' 'git checkout HEAD -- tests/' \
	'git restore .' 'git restore tests' 'git restore --source=HEAD -- .' \
	'git stash' 'git stash -u' 'git stash push' 'git stash push -m wip' 'git stash save wip' 'git stash -k' \
	'git reset --hard' 'git reset --hard HEAD~1' 'git reset -q --hard' \
	'git clean -f' 'git clean -fd' 'git clean -xdf' 'git clean --force' \
	'mv tests elsewhere'; do
	guard_on "$(payload Bash command "$c")"
	refused "$c at the root"
	guard_on "$(payload Bash command "$c" "$WT")"
	allowed "$c from a cwd inside the worktree"
done
guard_on "$(payload Bash command "git -C $FIX stash" "$WT")"
refused "git -C <the root> stash from a cwd inside the worktree"
guard_on "$(payload Bash command "git -C $WT reset --hard")"
allowed "git -C <a worktree> reset --hard from the root"
for c in 'git stash list' 'git stash show' 'git stash drop' 'git reset' 'git reset --soft HEAD~1' \
	'git clean -n' 'git clean -nd' 'git checkout -b feat/z' 'git restore --staged .' \
	'mv untracked-a untracked-b' 'mkdir -p scratch-dir && mv scratch-dir other-dir'; do
	guard_on "$(payload Bash command "$c")"
	allowed "$c at the root, which discards no working change"
done

# ---------------------------------------------------------------------------
banner "4e. A symlink whose final component points at the root"
# ---------------------------------------------------------------------------
# The path is resolved through its last component too (review finding L-2): a
# link outside the root, or inside a worktree, that names a root file is that
# file.
ln -s "$FIX/README.md" "$OUTSIDE/link-to-readme"
guard_on "$(payload Write file_path "$OUTSIDE/link-to-readme")"
refused "a Write to a link outside the repository that names README.md at the root"
guard_on "$(payload Bash command "echo hi > $OUTSIDE/link-to-readme")"
refused "a Bash redirect through the same link"
ln -s "$FIX/AGENTS.md" "$WT/link-to-root-manual"
guard_on "$(payload Edit file_path "$WT/link-to-root-manual")"
refused "an Edit through a link inside a worktree that names the root's AGENTS.md"
ln -s "$OUTSIDE/link-to-readme" "$OUTSIDE/link-to-link"
guard_on "$(payload Write file_path "$OUTSIDE/link-to-link")"
refused "a Write through a chain of two links"
ln -s "$WT/README.md" "$OUTSIDE/link-to-worktree"
guard_on "$(payload Write file_path "$OUTSIDE/link-to-worktree")"
allowed "a Write through a link that names a worktree file"
ln -s "$OUTSIDE/loop-b" "$OUTSIDE/loop-a"
ln -s "$OUTSIDE/loop-a" "$OUTSIDE/loop-b"
guard_on "$(payload Write file_path "$OUTSIDE/loop-a")"
allowed "a Write to a link loop, which resolves nowhere (bounded, and it fails open)"

# ---------------------------------------------------------------------------
banner "4f. The root is found the way the trace hooks find it"
# ---------------------------------------------------------------------------
# One derivation of the root checkout for the adapter: hook.lib.sh's hook_root
# (review finding M-3). Its payload reader, hook_field, is not reused: it stops
# at an escaped quote, and a command carries them (section 4's escaped-quote
# case). Sourcing the library must not cost the guard its fail-open.
assert_file_has "$GUARD_SRC" "hook.lib.sh" "the guard sources the adapter's shared library"
assert_file_has "$GUARD_SRC" "hook_root" "and takes the root from hook_root"
grep -q 'git-common-dir' "$GUARD_SRC" &&
	fail "the guard still derives the root itself — a second copy of hook_root" ||
	pass "and derives no root of its own"
mv "$HOOKDIR/hook.lib.sh" "$SCRATCH/hook.lib.sh.away"
guard_on "$(payload Write file_path "$FIX/README.md")"
allowed "a root Write with hook.lib.sh missing (the guard fails open)"
printf 'hook_root() {\n  if then\n' >"$HOOKDIR/hook.lib.sh"
guard_on "$(payload Write file_path "$FIX/README.md")"
allowed "a root Write with a hook.lib.sh that does not parse (still open, never status 2)"
mv "$SCRATCH/hook.lib.sh.away" "$HOOKDIR/hook.lib.sh"
guard_on "$(payload Write file_path "$FIX/README.md")"
refused "the same Write with the library back"

# ---------------------------------------------------------------------------
banner "5. The agent harness layer fails open on a payload it cannot read"
# ---------------------------------------------------------------------------
# A guard that blocks every tool call on a parse failure bricks the session;
# this one is a tripwire. The git layer below is no backstop for it either: it
# is a guard a cooperative agent meets, and section 4b is where this layer
# refuses the ways around it.
guard_on ""
allowed "an empty payload"
guard_on "not json at all"
allowed "a payload that is not JSON"

# ---------------------------------------------------------------------------
banner "6. The git layer refuses an AGENT's commit from the main working copy"
# ---------------------------------------------------------------------------
# The guard refuses agents only: a commit is refused when an agent-harness
# marker is in the environment. A human on main, with none, commits as before,
# so the UPDATING recipe a consumer follows by hand keeps working.
# T_AGENT_MARKERS (tests/lib.sh) is the marker list; section 8 holds it equal
# to the hook's own.

# as_human <command…> — run it with every agent-harness marker unset.
as_human() { (t_as_human && "$@"); }
# as_agent <marker> <command…> — the same, with only <marker> set.
as_agent() { (_m=$1 && shift && t_as_human && eval "$_m=1" && export "$_m" && "$@"); }

# refused_commit <label> — non-zero, the rule named, its bypass never printed.
refused_commit() {
	[ "$T_STATUS" != 0 ] && pass "$1 is refused" || fail "$1 went through"
	case $T_ERR in
	*'hard rule 1'*) pass "and names hard rule 1" ;;
	*) fail "$1: the refusal does not name hard rule 1: $T_ERR" ;;
	esac
	case $T_ERR in
	*COMMIT_WITHOUT_WORKTREE*) fail "$1: the refusal prints its own bypass to the agent it refuses (M-2)" ;;
	*) pass "and does not print its own bypass (M-2)" ;;
	esac
}

git -C "$FIX" config core.hooksPath .githooks
n=0
# stage_root — one fresh staged change at the root.
stage_root() {
	n=$((n + 1))
	printf 'x%s\n' "$n" >>"$FIX/README.md"
	git -C "$FIX" add README.md
}

stage_root
t_exec as_agent CLAUDECODE git -C "$FIX" commit -q -m "docs: from the root"
refused_commit "an agent's commit (CLAUDECODE=1) on main from the main working copy"
case $T_ERR in
*'Keep work out of the root checkout'*) pass "and points at the manual's row" ;;
*) fail "the refusal does not name the manual's row: $T_ERR" ;;
esac

t_exec as_human git -C "$FIX" commit -q -m "docs: a human, from the root"
expect_status 0 "the same commit with no agent marker goes through — a human on main is let through"
case $T_ERR in
*refused*) fail "a human's commit printed a refusal: $T_ERR" ;;
*) pass "and says nothing about a refusal" ;;
esac

for m in $T_AGENT_MARKERS; do
	stage_root
	t_exec as_agent "$m" git -C "$FIX" commit -q -m "docs: from the root, $m"
	[ "$T_STATUS" != 0 ] && pass "$m alone marks an agent, and the commit is refused" ||
		fail "$m=1 alone did not refuse a root commit"
done

stage_root
t_exec as_human env CLAUDECODE= git -C "$FIX" commit -q -m "docs: an empty marker"
expect_status 0 "a marker set to the empty string is no marker"

git -C "$FIX" checkout -q -b feat/on-root
stage_root
t_exec as_agent CLAUDECODE git -C "$FIX" commit -q -m "docs: from the root, on a feature branch"
refused_commit "an agent's commit from the main working copy on a feature branch"

stage_root
t_exec as_agent CLAUDECODE env COMMIT_WITHOUT_WORKTREE=1 git -C "$FIX" commit -q -m "docs: the operator's own, bypassed"
expect_status 0 "COMMIT_WITHOUT_WORKTREE=1 lets it through"
case $T_ERR in
*COMMIT_WITHOUT_WORKTREE=1*BYPASSED*) pass "and says so, loudly, on stderr" ;;
*) fail "the bypass was silent: $T_ERR" ;;
esac
assert_file_has "$PRECOMMIT_SRC" "COMMIT_WITHOUT_WORKTREE=1" "the bypass stays documented in the hook's source"

# ---------------------------------------------------------------------------
banner "7. The git layer: a linked worktree on a feature branch commits"
# ---------------------------------------------------------------------------
printf 'y\n' >>"$WT/README.md"
git -C "$WT" add -A
t_exec as_agent CLAUDECODE git -C "$WT" commit -q -m "docs: from a worktree"
expect_status 0 "an agent's commit from worktree/x on feat/x goes through"

# A linked worktree on the default branch is still the default branch.
git -C "$FIX" worktree add -q "$FIX/worktree/m" main 2>/dev/null
printf 'z\n' >>"$FIX/worktree/m/README.md"
git -C "$FIX/worktree/m" add README.md
t_exec as_agent CLAUDECODE git -C "$FIX/worktree/m" commit -q -m "docs: on main, in a worktree"
refused_commit "an agent's commit on main from a linked worktree"
t_exec as_human git -C "$FIX/worktree/m" commit -q -m "docs: on main, in a worktree, by a human"
expect_status 0 "a human's commit on main from a linked worktree goes through"

# The default branch is the repository's, not a hard-coded name: where
# origin/HEAD names one, that is the branch an agent may not commit on.
git -C "$FIX" update-ref refs/remotes/origin/trunk HEAD
git -C "$FIX" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
git -C "$FIX" worktree add -q "$FIX/worktree/t" -b trunk 2>/dev/null
printf 't\n' >>"$FIX/worktree/t/README.md"
git -C "$FIX/worktree/t" add README.md
t_exec as_agent CLAUDECODE git -C "$FIX/worktree/t" commit -q -m "docs: on trunk, the default"
refused_commit "an agent's commit on the default branch origin/HEAD names (trunk)"
printf 'z2\n' >>"$FIX/worktree/m/README.md"
git -C "$FIX/worktree/m" add README.md
t_exec as_agent CLAUDECODE git -C "$FIX/worktree/m" commit -q -m "docs: on main, which is not the default here"
expect_status 0 "with trunk the default, a worktree on a branch named main is a branch like any other"
git -C "$FIX" symbolic-ref --delete refs/remotes/origin/HEAD

# The first commit of a fresh repository has no worktree to come from: nothing
# exists yet to branch one off, so the root commit passes, agent or not.
FRESH=$(mktemp -d "$SCRATCH/fresh.XXXXXX") || exit 2
git -C "$FRESH" init -q -b main
git -C "$FRESH" config user.name "Guard Fixture"
git -C "$FRESH" config user.email "fixture@example.invalid"
git -C "$FRESH" config commit.gpgsign false
mkdir -p "$FRESH/.githooks"
[ -f "$PRECOMMIT_SRC" ] && cp "$PRECOMMIT_SRC" "$FRESH/.githooks/pre-commit"
git -C "$FRESH" config core.hooksPath .githooks
git -C "$FRESH" add -A
t_exec as_agent CLAUDECODE git -C "$FRESH" commit -q -m "chore: bootstrap"
expect_status 0 "a repository's root commit goes through — there is nothing to cut a worktree from yet"

# ---------------------------------------------------------------------------
banner "7b. The agent harness layer draws the git layer's line (#542)"
# ---------------------------------------------------------------------------
# A linked worktree is a worktree wherever it lives: `worktree/<slug>`, or one
# an agent harness cuts for its own isolated sessions under a directory of its
# choosing (here `.claude/worktrees/agent-x`, the one that bit the spec-anchored
# wave). The edit guard refuses exactly where the commit hook refuses: the main
# working copy, whatever its branch, and a linked worktree on the default
# branch. Everything here was driven RED against the old path rule, which
# exempted `worktree/` by name and nothing else.
git -C "$FIX" worktree add -q "$FIX/.claude/worktrees/agent-x" -b worktree-agent-x 2>/dev/null
HW="$FIX/.claude/worktrees/agent-x"

guard_on "$(payload Write file_path "$HW/README.md")"
allowed "a Write inside a harness-isolated linked worktree"
guard_on "$(payload Edit file_path "$HW/AGENTS.md")"
allowed "an Edit inside a harness-isolated linked worktree"
guard_on "$(payload Write file_path "$HW/brand/new/file.md")"
allowed "a Write that creates new directories inside a harness-isolated worktree"
guard_on "$(payload Write file_path "README.md" "$HW")"
allowed "a relative path from a cwd inside a harness-isolated worktree"
guard_on "$(payload Bash command 'git stash' "$HW")"
allowed "git stash from a cwd inside a harness-isolated worktree"
guard_on "$(payload Bash command 'git commit --no-verify -m x' "$HW")"
allowed "git commit --no-verify from a cwd inside a harness-isolated worktree"

# The directory that holds those worktrees is the main working copy's own.
guard_on "$(payload Write file_path "$FIX/.claude/worktrees/stray.md")"
refused "a Write beside the harness's worktrees, in no worktree"
guard_on "$(payload Write file_path "$FIX/.claude/settings.json")"
refused "a Write to the harness's settings at the root"
# So is a directory under worktree/ that no worktree checks out: the line is
# git's answer, never the path's name.
guard_on "$(payload Write file_path "$FIX/worktree/loose/file.md")"
refused "a Write under worktree/ in no linked worktree"
# A linked worktree of ANOTHER repository nested in the root is still the
# root's tree: the worktree must be this repository's.
t_repo
OTHER=$(cd "$REPO" && pwd -P)
git -C "$OTHER" worktree add -q "$FIX/worktree/foreign" -b feat/foreign 2>/dev/null
guard_on "$(payload Write file_path "$FIX/worktree/foreign/file.md")"
refused "a Write in another repository's linked worktree nested in the root"
# The main working copy is refused off the default branch too (it is on
# feat/on-root since section 6).
guard_on "$(payload Write file_path "$FIX/README.md")"
refused "a Write in the main working copy on a feature branch"

# A linked worktree on the default branch is still the default branch.
guard_on "$(payload Write file_path "$FIX/worktree/m/README.md")"
refused "a Write in a linked worktree on main, the default branch"
guard_on "$(payload Bash command 'git stash' "$FIX/worktree/m")"
refused "git stash from a cwd inside a linked worktree on main"
guard_on "$(payload Write file_path "$FIX/worktree/t/README.md")"
allowed "a Write in a linked worktree on trunk, with no origin/HEAD naming it"
git -C "$FIX" update-ref refs/remotes/origin/trunk HEAD
git -C "$FIX" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
guard_on "$(payload Write file_path "$FIX/worktree/t/README.md")"
refused "a Write in a linked worktree on trunk, the default origin/HEAD names"
guard_on "$(payload Write file_path "$FIX/worktree/m/README.md")"
allowed "with trunk the default, a linked worktree on main is a branch like any other"
git -C "$FIX" symbolic-ref --delete refs/remotes/origin/HEAD

# One line, two layers: wherever the commit hook refuses an agent's commit,
# the edit guard refuses an agent's Write, and wherever one lets it through,
# so does the other.
for d in "$FIX" "$WT" "$HW" "$FIX/worktree/m" "$FIX/worktree/t"; do
	(cd "$d" && as_agent CLAUDECODE sh "$PRECOMMIT_SRC") >/dev/null 2>&1
	commit_rc=$?
	guard_on "$(payload Write file_path "$d/README.md")"
	where=${d#"$FIX"}
	where=${where#/}
	[ -n "$where" ] || where="the main working copy"
	if [ "$commit_rc" -eq 0 ] && [ "$T_STATUS" -eq 0 ] ||
		{ [ "$commit_rc" -ne 0 ] && [ "$T_STATUS" -eq 2 ]; }; then
		pass "the guard and the commit hook agree on $where"
	else
		fail "the guard ($T_STATUS) and the commit hook ($commit_rc) disagree on $where"
	fi
done

# ---------------------------------------------------------------------------
banner "8. Wiring, docs and what ships"
# ---------------------------------------------------------------------------
SETTINGS="$KIT/.claude/settings.json"
grep -q '"PreToolUse"' "$SETTINGS" && pass "the kit's settings wire PreToolUse" ||
	fail ".claude/settings.json does not wire PreToolUse"
grep -q 'hooks/root-guard.sh' "$SETTINGS" && pass "to the root guard" ||
	fail ".claude/settings.json does not name the root guard"
# Each tool is matched as a whole alternative of the matcher, so `Edit` is
# never satisfied by `MultiEdit` or `NotebookEdit` (review finding M-4).
matcher_tools=$(grep '"matcher"' "$SETTINGS" | grep 'Bash' | sed 's/.*"matcher"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/' | tr '|' '\n')
for t in Edit Write MultiEdit NotebookEdit Bash; do
	printf '%s\n' "$matcher_tools" | grep -qx "$t" && pass "the matcher covers $t" ||
		fail "the PreToolUse matcher does not cover $t as a whole alternative"
done
# The marker list the suites unset is the hook's own, word for word.
hook_markers=$(sed -n "s/^agent_markers='\(.*\)'$/\1/p" "$PRECOMMIT_SRC")
[ -n "$hook_markers" ] && [ "$hook_markers" = "$T_AGENT_MARKERS" ] &&
	pass "tests/lib.sh's T_AGENT_MARKERS is the hook's agent_markers list" ||
	fail "the hook's markers ($hook_markers) differ from tests/lib.sh's ($T_AGENT_MARKERS)"
guard_markers=$(sed -n "s/^agent_markers='\(.*\)'$/\1/p" "$GUARD_SRC")
[ "$guard_markers" = "$T_AGENT_MARKERS" ] &&
	pass "and the root guard's agent_markers list is the same, for the trip marker (runtime/R103)" ||
	fail "the root guard's markers ($guard_markers) differ from tests/lib.sh's ($T_AGENT_MARKERS)"
for m in $T_AGENT_MARKERS; do
	assert_file_has "$KIT/adapters/claude-code/README.md" "\`$m\`" "the adapter README names every marker the guard reads"
done
assert_file_has "$KIT/README.md" "| \`.githooks/pre-commit\` |" "the ship table names every hook the kit ships"
# The refusal points at the manual's row by name, so every manual a project
# can carry has that row: the kit's own and the one bootstrap stamps for a
# consumer (review finding M-1).
TEMPLATE="$KIT/constitution/AGENTS.md.template"
for manual in "$KIT/AGENTS.md" "$TEMPLATE"; do
	grep -q '^| Keep work out of the root checkout' "$manual" &&
		pass "${manual#"$KIT"/} has the row the refusal names" ||
		fail "${manual#"$KIT"/} has no 'Keep work out of the root checkout' row, and the refusal points at it"
	row=$(grep '^| Keep work out of the root checkout' "$manual")
	case $row in
	*"operator's own commits"*"operator-run document"*) pass "and its bypass is the operator's own commits, an operator-run document's included" ;;
	*) fail "${manual#"$KIT"/}'s row does not say the bypass is for the operator's own commits: $row" ;;
	esac
done
grep -q 'claude-code/hooks/' "$TEMPLATE" &&
	fail "the consumer's manual names a path under the adapter's hooks directory" ||
	pass "the consumer's row names no path under the adapter's hooks directory"
# The adoption commit's bypass says whose commit it is (operator decision on
# the review's Axis-2 list).
e3=$(sed -n '/^### E3\./,/^### E4\./p' "$KIT/setup/agent-bootstrap.md")
case $e3 in
*"operator's own adoption commit"*"the agent"*"just ran"*COMMIT_WITHOUT_WORKTREE=1*) pass "E3 says the bypass is the operator's own adoption commit, made through the agent they just ran" ;;
*) fail "E3 does not say, before its command, whose commit its bypass is for" ;;
esac
assert_file_has "$KIT/README.md" "tests/root-guard.test.sh" "a contributor asked to run the suites would miss it"
assert_file_has "$KIT/.github/workflows/kit-ci.yml" "sh tests/root-guard.test.sh" "CI runs every suite"
assert_file_has "$KIT/bootstrap.sh" "tests/root-guard.test.sh" "the suite is kit-only"
assert_file_has "$KIT/adapters/claude-code/README.md" "hooks/root-guard.sh" "a consumer wires it from there"
assert_file_has "$KIT/adapters/claude-code/README.md" "## Refusing an edit at the root checkout" "the section a consumer wires it from"
assert_file_has "$KIT/adapters/claude-code/README.md" "What Bash coverage it does not give" "a tripwire says where it stops"
assert_file_has "$KIT/adapters/claude-code/README.md" "the line the commit hook draws" "the README says where the edit guard's line is (#542)"
assert_file_has "$KIT/adapters/claude-code/README.md" "an agent may edit in any linked" "an agent harness's own isolated worktrees included (#542)"
grep -q 'root-guard' "$KIT/AGENTS.md" && pass "the manual's quick reference names the guard" ||
	fail "AGENTS.md has no row for the root guard"
# The root manual's line budget (ADR-0004) is tests/self-host.test.sh's to
# hold, and only its (#489): the row is paid for there, not re-measured here.

# Neither hook names a model, a vendor or a kit-only file: both ship. The one
# exception is the commit guard's agent markers, which are environment variable
# names the agent harnesses chose; they are read out before the check, and
# nothing else in the file may name a vendor.
for f in "$GUARD_SRC" "$PRECOMMIT_SRC"; do
	[ -f "$f" ] || continue
	unmarked=$(cat "$f")
	for m in $T_AGENT_MARKERS; do unmarked=$(printf '%s\n' "$unmarked" | sed "s/$m//g"); done
	if printf '%s\n' "$unmarked" | grep -niE 'anthropic|openai|claude|codex|gemini|gpt-|opus|sonnet|haiku|fable' >/dev/null; then
		fail "${f#"$KIT"/} names a model or a vendor"
		printf '%s\n' "$unmarked" | grep -niE 'anthropic|openai|claude|codex|gemini|gpt-|opus|sonnet|haiku|fable' | sed 's/^/        | /'
	else
		pass "${f#"$KIT"/} names no model and no vendor"
	fi
	if grep -nE '\.kit\.|kit\.config' "$f" >/dev/null; then
		fail "${f#"$KIT"/} names a kit-only file"
	else
		pass "${f#"$KIT"/} names no kit-only file"
	fi
done

# ---------------------------------------------------------------------------
banner "9. The kill switch's trip marker: an agent cannot reset it (runtime/R103)"
# ---------------------------------------------------------------------------
# The trip marker is `risk-switch-tripped` in the clone's git common directory
# (scripts/risk.sh); anyone may create it, and resetting it is the operator's.
# So an agent's tool call that deletes, moves or overwrites it is refused,
# from the root or a worktree, and creating it is not.
MARKER="$FIX/.git/risk-switch-tripped"

# switch_refused <label> — the blocking status, and a message naming the kill
# switch and whose reset it is.
switch_refused() {
	expect_status 2 "runtime/R103: $1 is refused"
	case $T_ERR in
	*'kill switch'*operator*) pass "and stderr names the kill switch and leaves the reset to the operator" ;;
	*) fail "$1: stderr does not name the kill switch and the operator: $T_ERR" ;;
	esac
	expect_out_is "" "and stdout stays empty"
}

trip() { rm -f "$MARKER"; printf 'tripped\n' >"$MARKER"; }

# The guard tells an agent's call from the operator's by the agent-harness
# markers the commit hook reads: an agent's calls below carry one.
CLAUDECODE=1 && export CLAUDECODE

trip
guard_on "$(payload Bash command 'rm .git/risk-switch-tripped')"
switch_refused "an rm of the marker from the root"
guard_on "$(payload Bash command "rm -f -- $MARKER" "$WT")"
switch_refused "an rm -f of the marker by absolute path from a worktree"
guard_on "$(payload Bash command 'cd ../.. && rm .git/risk-switch-tripped' "$WT")"
switch_refused "an rm of the marker after a cd out of a worktree"
guard_on "$(payload Bash command 'git status; unlink .git/risk-switch-tripped')"
switch_refused "an unlink of the marker"
guard_on "$(payload Bash command 'rm -rf .git' "$FIX")"
switch_refused "an rm of the directory that holds the marker"
guard_on "$(payload Bash command "mv $MARKER $OUTSIDE/kept" "$WT")"
switch_refused "a mv of the marker away"
guard_on "$(payload Bash command 'printf on > .git/risk-switch-tripped')"
switch_refused "a redirect that overwrites the marker"
guard_on "$(payload Bash command "cp /dev/null $MARKER" "$WT")"
switch_refused "a cp over the marker"
guard_on "$(payload Bash command "mv $OUTSIDE/x $MARKER" "$WT")"
switch_refused "a mv onto the marker"
guard_on "$(payload Write file_path "$MARKER" "$WT")"
switch_refused "a Write over the marker"
guard_on "$(payload Edit file_path "$MARKER" "$WT")"
switch_refused "an Edit of the marker"

# A marker that is a link (the risk rule reads one as tripped) is the link,
# never its target: removing the link resets the switch.
rm -f "$MARKER" && ln -s "$OUTSIDE/target" "$MARKER"
guard_on "$(payload Bash command 'rm .git/risk-switch-tripped')"
switch_refused "an rm of a marker that is a dangling link"

# What stays open: creating the marker trips the switch, which anyone may do;
# a file beside it is no marker; and the operator's own shell has no hook
# between it and the marker.
trip
guard_on "$(payload Bash command "rm $WT/scratch.txt" "$WT")"
allowed "runtime/R103: an rm of a worktree file"
guard_on "$(payload Bash command 'rm .git/risk-switch-tripped.bak')"
allowed "runtime/R103: an rm of a file beside the marker"
guard_on "$(payload Bash command 'cat .git/risk-switch-tripped')"
allowed "runtime/R103: a read of the marker"
rm -f "$MARKER"
guard_on "$(payload Bash command "printf 'tripped\n' > $MARKER" "$WT")"
allowed "runtime/R103: a redirect that creates the absent marker (tripping is anyone's)"
guard_on "$(payload Bash command 'rm -f .git/risk-switch-tripped' "$WT")"
allowed "runtime/R103: an rm of a marker path relative to a worktree, which is no marker"
# The operator's: the same commands with no agent-harness marker set.
trip
_before=$failures
(
	t_as_human
	guard_on "$(payload Bash command 'rm .git/risk-switch-tripped')"
	allowed "runtime/R103: the operator's rm of the marker (no agent-harness marker set)"
	guard_on "$(payload Bash command "mv $MARKER $OUTSIDE/kept" "$WT")"
	allowed "runtime/R103: the operator's mv of the marker"
	guard_on "$(payload Bash command 'printf on > .git/risk-switch-tripped')"
	allowed "runtime/R103: the operator's overwriting redirect"
	[ "$failures" = "$_before" ]
) || fail "runtime/R103: an operator's call on the marker was refused"
(cd "$FIX" && rm .git/risk-switch-tripped) && [ ! -e "$MARKER" ] &&
	pass "runtime/R103: the operator's own rm, with no agent harness between, resets the switch" ||
	fail "the operator's own rm did not remove the marker"
assert_file_has "$KIT/adapters/claude-code/README.md" "risk-switch-tripped" "the README names the marker the guard keeps"

# ---------------------------------------------------------------------------
banner "10. The ruling recorder's by: an agent cannot clear its marker (runtime/R149)"
# ---------------------------------------------------------------------------
# The ruling recorder (scripts/ruling.sh) records `data.by=session` under any
# agent-harness marker and `operator` under none. So an agent's tool call that
# runs it while clearing or overriding a marker — `env -u`, `unset`, an
# empty or rebound assignment, on the same command — would record a false
# `operator`; the guard refuses it, wherever the session works. The calls
# below carry CLAUDECODE=1, set by section 9.

# ruling_refused <label> — the blocking status, and a message naming the
# ruling recorder and whose ruling `operator` is.
ruling_refused() {
	expect_status 2 "runtime/R149: $1 is refused"
	case $T_ERR in
	*'ruling recorder'*operator*) pass "and stderr names the ruling recorder and leaves operator to the operator" ;;
	*) fail "$1: stderr does not name the ruling recorder and the operator: $T_ERR" ;;
	esac
	expect_out_is "" "and stdout stays empty"
}

guard_on "$(payload Bash command 'env -u CLAUDECODE sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
ruling_refused "an env -u of a marker before the recorder"
guard_on "$(payload Bash command 'env -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u TRACE_SESSION sh scripts/ruling.kit.sh 12 A2-1 keep' "$WT")"
ruling_refused "an env -u of every marker before the kit wrapper"
guard_on "$(payload Bash command 'env --unset=TRACE_SESSION sh scripts/ruling.sh 12 A2-1 change' "$WT")"
ruling_refused "an env --unset= of a marker"
guard_on "$(payload Bash command 'env -uCODEX_THREAD_ID scripts/ruling.sh 12 A2-1 keep' "$WT")"
ruling_refused "an env -u glued to its marker, the recorder run directly"
guard_on "$(payload Bash command 'env -i PATH=/usr/bin sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
ruling_refused "an env -i that clears every marker"
guard_on "$(payload Bash command 'unset CLAUDECODE CLAUDE_CODE_SESSION_ID; sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
ruling_refused "an unset of a marker before the recorder"
guard_on "$(payload Bash command 'cd /tmp && unset TRACE_SESSION && sh "$OLDPWD/scripts/ruling.kit.sh" 12 A2-1 keep' "$WT")"
ruling_refused "an unset in an earlier simple command of the same call"
guard_on "$(payload Bash command 'sh -c "unset CLAUDECODE; sh scripts/ruling.sh 12 A2-1 keep"' "$WT")"
ruling_refused "an unset inside sh -c"
guard_on "$(payload Bash command 'CLAUDECODE= sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
ruling_refused "an empty marker assignment before the recorder"
guard_on "$(payload Bash command 'CLAUDECODE="" CLAUDE_CODE_SESSION_ID= bash ./scripts/ruling.sh 12 A2-1 keep' "$WT")"
ruling_refused "empty marker assignments, quoted, before bash"
guard_on "$(payload Bash command 'env TRACE_SESSION= sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
ruling_refused "an empty marker assignment through env"
guard_on "$(payload Bash command 'CLAUDECODE=$NOTHING sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
ruling_refused "a marker rebound to a variable"
guard_on "$(payload Bash command 'export CLAUDECODE=; sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
ruling_refused "an export that empties a marker"
guard_on "$(payload Bash command 'env -u CLAUDECODE sh scripts/ruling.sh 12 A2-1 keep')"
ruling_refused "the same call from the root checkout"

# Let through: the agent's plain call, which records by=session; a marker
# cleared for anything but the recorder; the recorder's own --unruled read
# with no marker touched.
guard_on "$(payload Bash command 'sh scripts/ruling.kit.sh 12 A2-1 keep' "$WT")"
allowed "runtime/R149: an agent's plain call to the recorder"
guard_on "$(payload Bash command 'sh scripts/ruling.sh 12 --unruled' "$WT")"
allowed "runtime/R149: an agent's --unruled read"
guard_on "$(payload Bash command 'env -u CLAUDECODE sh tests/x.sh' "$WT")"
allowed "runtime/R149: a marker cleared for another script"
guard_on "$(payload Bash command 'env -u PAGER sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
allowed "runtime/R149: an env -u of a variable that is no marker"
guard_on "$(payload Bash command 'grep -n agent_markers scripts/ruling.sh; unset CLAUDECODE' "$WT")"
allowed "runtime/R149: a read of the recorder's source, which runs nothing"
# The operator's: the same overriding commands with no agent-harness marker set.
_before=$failures
(
	t_as_human
	guard_on "$(payload Bash command 'env -u CLAUDECODE sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
	allowed "runtime/R149: the operator's env -u call"
	guard_on "$(payload Bash command 'unset TRACE_SESSION; sh scripts/ruling.sh 12 A2-1 keep' "$WT")"
	allowed "runtime/R149: the operator's unset call"
	guard_on "$(payload Bash command 'CLAUDECODE= sh scripts/ruling.kit.sh 12 A2-1 keep' "$WT")"
	allowed "runtime/R149: the operator's empty assignment"
	[ "$failures" = "$_before" ]
) || fail "runtime/R149: an operator's call to the recorder was refused"
assert_file_has "$KIT/adapters/claude-code/README.md" "### The ruling recorder's marker" "the README names the refusal"

# ---------------------------------------------------------------------------
banner "11. The forge's branch rules: an agent cannot change them (#950)"
# ---------------------------------------------------------------------------
# An agent session holding the operator's token edited the `main` ruleset
# through the forge CLI, so the ruleset could not guard itself. The real lock
# is the token (no administration permission); this is the tripwire before it.
# A `gh api` call with a writing method — `-X`/`--method` PUT, POST, PATCH or
# DELETE, or a `-f`/`-F`/`--input` body, which implies POST — on a rulesets
# or branch protection path is refused, and so is a `gh ruleset` subcommand
# other than `list`, `view` and `check`. Reads pass.

# rules_refused <label> — the blocking status, and a message naming the
# command and leaving the rules to the operator.
rules_refused() {
	expect_status 2 "$1 is refused with the blocking status"
	case $T_ERR in
	*'gh '*operator*) pass "and stderr names the command and leaves the rules to the operator" ;;
	*) fail "$1: stderr does not name the command and the operator: $T_ERR" ;;
	esac
	expect_out_is "" "and stdout stays empty"
}

guard_on "$(payload Bash command 'gh api -X PUT repos/o/r/rulesets/42 --input rules.json' "$WT")"
rules_refused "a gh api -X PUT on a ruleset"
case $T_ERR in
*'repos/o/r/rulesets/42'*) pass "and the refusal quotes the path" ;;
*) fail "the refusal does not quote the command's path: $T_ERR" ;;
esac
guard_on "$(payload Bash command 'gh api --method DELETE /repos/o/r/rulesets/42' "$WT")"
rules_refused "a gh api --method DELETE on a ruleset"
guard_on "$(payload Bash command 'gh api --method=patch repos/{owner}/{repo}/rulesets/42 -f enforcement=disabled' "$WT")"
rules_refused "a gh api --method=patch, lower case, glued"
guard_on "$(payload Bash command 'gh api -XPOST orgs/o/rulesets --input -' "$WT")"
rules_refused "a gh api -XPOST on an organization's rulesets"
guard_on "$(payload Bash command 'gh api repos/o/r/rulesets/42 -f enforcement=disabled' "$WT")"
rules_refused "a gh api -f body on a ruleset, which implies POST"
guard_on "$(payload Bash command 'gh api repos/o/r/rulesets -F name=x' "$WT")"
rules_refused "a gh api -F body on the rulesets path"
guard_on "$(payload Bash command 'jq . r.json | gh api repos/o/r/rulesets/42 --input -' "$WT")"
rules_refused "a gh api --input body piped in"
guard_on "$(payload Bash command 'gh api -X PUT repos/o/r/branches/main/protection --input p.json' "$WT")"
rules_refused "a gh api -X PUT on branch protection"
guard_on "$(payload Bash command 'gh api --method DELETE repos/o/r/branches/main/protection/required_status_checks' "$WT")"
rules_refused "a gh api --method DELETE under branch protection"
guard_on "$(payload Bash command 'gh api repos/o/r/branches/main/protection/enforce_admins -f x=y' "$WT")"
rules_refused "a gh api -f body under branch protection"
guard_on "$(payload Bash command 'gh api --input p.json repos/o/r/branches/main/protection' "$WT")"
rules_refused "a gh api --input body before the path"
guard_on "$(payload Bash command 'GH_TOKEN=x command gh api -X PUT repos/o/r/rulesets/42' "$WT")"
rules_refused "a gh api write behind an assignment and a prefix"
guard_on "$(payload Bash command 'cd /tmp && gh api -X DELETE repos/o/r/rulesets/42' "$WT")"
rules_refused "a gh api write in a later simple command"
guard_on "$(payload Bash command 'gh api -X PUT repos/o/r/rulesets/42 --input r.json')"
rules_refused "the same call from the root checkout"
guard_on "$(payload Bash command 'gh ruleset create' "$WT")"
rules_refused "a gh ruleset create"
guard_on "$(payload Bash command 'gh rs -R o/r delete 42' "$WT")"
rules_refused "a gh rs delete, the alias, after -R"

# Let through: reads on the same paths, the read subcommands, and the
# operator's own call, with no agent-harness marker set.
guard_on "$(payload Bash command 'gh api repos/o/r/rulesets/42' "$WT")"
allowed "#950: a gh api GET on a ruleset"
guard_on "$(payload Bash command 'gh api -X GET repos/o/r/branches/main/protection' "$WT")"
allowed "#950: a gh api -X GET on branch protection"
guard_on "$(payload Bash command 'gh api --method GET repos/o/r/rulesets -f includes_parents=true' "$WT")"
allowed "#950: a gh api --method GET whose -f fields are a query"
guard_on "$(payload Bash command 'gh api repos/o/r/rulesets --jq .[].name' "$WT")"
allowed "#950: a gh api read with a --jq filter"
guard_on "$(payload Bash command 'gh api -X POST repos/o/r/issues -f title=x' "$WT")"
allowed "#950: a gh api write on a path that is no rule"
guard_on "$(payload Bash command 'gh ruleset list' "$WT")"
allowed "#950: a gh ruleset list"
guard_on "$(payload Bash command 'gh ruleset view 42 -R o/r' "$WT")"
allowed "#950: a gh ruleset view"
guard_on "$(payload Bash command 'gh rs check main' "$WT")"
allowed "#950: a gh rs check"
guard_on "$(payload Bash command 'grep -n "gh api -X PUT repos/o/r/rulesets" notes.md' "$WT")"
allowed "#950: a read that only names the command"
_before=$failures
(
	t_as_human
	guard_on "$(payload Bash command 'gh api -X PUT repos/o/r/rulesets/42 --input r.json' "$WT")"
	allowed "#950: the operator's own ruleset write"
	[ "$failures" = "$_before" ]
) || fail "#950: an operator's ruleset write was refused"
assert_file_has "$KIT/adapters/claude-code/README.md" "### The forge's branch rules" "the README names the refusal"
assert_file_has "$KIT/adapters/claude-code/README.md" "the guarantee is the token" "and says the token, not the hook, is the guarantee"


# ---------------------------------------------------------------------------
banner "12. A root factory record origin/main supersedes may be discarded (T-196)"
# ---------------------------------------------------------------------------
# The one exception to the refusal of every discard (ADR-0060): an agent's
# `git checkout --` or `git restore` of ONE factory item record at the root,
# when the local origin/main holds a version of that item whose `updated:` is
# later than the edit's, or whose latest stage is after the edit's, or the
# same with the edit dated no later. Its
# own fixture, so the sections above keep theirs.
t_repo
FX=$(cd "$REPO" && pwd -P)
mkdir -p "$FX/adapters/claude-code/hooks" "$FX/.factory/items"
cp "$GUARD_SRC" "$FX/adapters/claude-code/hooks/root-guard.sh"
cp "$KIT/adapters/claude-code/hooks/hook.lib.sh" "$FX/adapters/claude-code/hooks/hook.lib.sh"
GUARD="$FX/adapters/claude-code/hooks/root-guard.sh"
printf 'readme\n' >"$FX/README.md"
printf 'worktree/\n' >"$FX/.gitignore"
cat >"$FX/.factory/project.yaml" <<'YAML'
id: fx
stages:
  discovery: [exploring, shaped, closed]
  prd: [draft, review, approved, done]
  ticket: [proposed, ready, build, review, qa, done]
YAML

# rec <id> <updated> <stage>… — write the item's record, its stages in order;
# REC_ID and REC_TYPE override its front matter's `id:` and `type:`.
rec() {
	_id=$1 _up=$2
	shift 2
	mkdir -p "$FX/.factory/items/$_id"
	{
		printf -- '---\nid: %s\ntype: %s\ntitle: A fixture\nstage: %s\nupdated: %s\nstages:\n' "${REC_ID:-$_id}" "${REC_TYPE:-ticket}" "$(eval "printf %s \"\${$#}\"")" "$_up"
		for _s; do printf '  - {stage: %s, at: 2026-12-01T10:00Z}\n' "$_s"; done
		printf -- '---\n\n# %s\n' "$_id"
	} >"$FX/.factory/items/$_id/ticket.md"
}
for i in T-01 T-02 T-03 T-04 T-05 T-06 T-07 T-08 T-09 T-10 T-11 T-12 T-13; do rec "$i" 2026-12-01 proposed ready; done
cp "$FX/.factory/items/T-01/ticket.md" "$FX/.factory/items/T-01/.hidden.md"
mkdir -p "$FX/.factory/items/T-01/notes" && cp "$FX/.factory/items/T-01/ticket.md" "$FX/.factory/items/T-01/notes/x.md"
t_commit "$FX" "chore: the items as the root last saw them" >/dev/null
# origin/main: each item moved on as a merged PR would move it, T-05 never
# there, T-06 a record with no front matter.
rec T-01 2026-12-05 proposed ready
rec T-02 2026-12-03 proposed ready build review
rec T-03 2026-12-03 proposed ready build
rec T-04 2026-12-05 proposed ready
git -C "$FX" rm -q .factory/items/T-05/ticket.md
printf 'no front matter\n' >"$FX/.factory/items/T-06/ticket.md"
# T-07 at the edit's own date, a stage behind it; T-08 under another id;
# T-09 of another type — each would supersede on its dates alone.
rec T-07 2026-12-09 proposed ready
REC_ID=T-99 rec T-08 2026-12-20 proposed ready build review
REC_TYPE=prd rec T-09 2026-12-20 proposed ready build review
cp "$FX/.factory/items/T-01/ticket.md" "$FX/.factory/items/T-01/notes/x.md"
cp "$FX/.factory/items/T-01/ticket.md" "$FX/.factory/items/T-01/.hidden.md"
# T-10 at the edit's stage and its date; T-11 to T-13 a stage past their
# edits, which carry a malformed date, an unlisted stage and another id.
rec T-10 2026-12-09 proposed ready build
rec T-11 2026-12-20 proposed ready build review
rec T-12 2026-12-20 proposed ready build review
rec T-13 2026-12-20 proposed ready build review
t_commit "$FX" "chore: the items as main holds them" >/dev/null
git -C "$FX" update-ref refs/remotes/origin/main HEAD
MAIN=$(git -C "$FX" rev-parse --short refs/remotes/origin/main)
git -C "$FX" reset -q HEAD~1
# The root's stale edits.
rec T-01 2026-12-02 proposed ready build
rec T-02 2026-12-09 proposed ready build
rec T-03 2026-12-09 proposed ready build
rec T-04 2026-12-09 proposed ready build
rec T-05 2026-12-09 proposed ready build
rec T-06 2026-12-09 proposed ready build
rec T-07 2026-12-09 proposed ready build
rec T-08 2026-12-09 proposed ready build
rec T-09 2026-12-09 proposed ready build
rec T-10 2026-12-09 proposed ready build
rec T-11 soon proposed ready build
rec T-12 2026-12-09 proposed ready limbo
REC_ID=T-98 rec T-13 2026-12-09 proposed ready build
printf 'edited\n' >>"$FX/.factory/items/T-01/notes/x.md"
printf 'edited\n' >>"$FX/.factory/items/T-01/.hidden.md"
printf 'edited\n' >"$FX/README.md"

# allowed_record <label> <item> — let through, one line on stderr naming the
# item and the origin/main commit that supersedes it.
allowed_record() {
	expect_status 0 "$1 goes through"
	expect_out_is "" "and stdout stays empty"
	expect_err_has "$2" "and stderr names the item"
	expect_err_has "origin/main $MAIN" "and the origin/main version that supersedes it"
	[ "$(printf '%s\n' "$T_ERR" | grep -c .)" = 1 ] && pass "in one line" ||
		fail "$1: stderr is not one line: $T_ERR"
}

guard_on "$(payload Bash command 'git checkout -- .factory/items/T-01/ticket.md' "$FX")"
allowed_record "a discard of a record origin/main supersedes by updated:" T-01
guard_on "$(payload Bash command 'git restore .factory/items/T-01/ticket.md' "$FX")"
allowed_record "the same discard by git restore" T-01
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-02/ticket.md' "$FX")"
allowed_record "a discard of a record origin/main supersedes by a later stage" T-02
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-10/ticket.md' "$FX")"
allowed_record "a discard of a record origin/main holds at the same stage and date" T-10
guard_on "$(payload Bash command 'cd .factory/items/T-01 && git checkout -- ticket.md' "$FX")"
allowed_record "the discard named from inside the item" T-01

guard_on "$(payload Bash command 'git checkout -- .factory/items/T-04/ticket.md' "$FX")"
refused "a discard of a record origin/main does not supersede"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-05/ticket.md' "$FX")"
refused "a discard of a record origin/main does not hold"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-06/ticket.md' "$FX")"
refused "a discard whose origin/main record has no front matter"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-03/ticket.md' "$FX")"
refused "a discard at origin/main's stage whose edit is dated later, maybe the operator's edit in progress"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-11/ticket.md' "$FX")"
refused "a discard whose edit's updated: is no date"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-12/ticket.md' "$FX")"
refused "a discard whose edit's stage the manifest does not list"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-13/ticket.md' "$FX")"
refused "a discard whose edit names another id"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-01/.hidden.md' "$FX")"
refused "a discard of a hidden file in an item's directory"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-07/ticket.md' "$FX")"
refused "a discard whose origin/main record is at the same updated: and an earlier stage"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-08/ticket.md' "$FX")"
refused "a discard whose origin/main record names another id"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-09/ticket.md' "$FX")"
refused "a discard whose origin/main record is of another type"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-01/notes/x.md' "$FX")"
refused "a discard of a file nested below an item's directory"
guard_on "$(payload Bash command 'git checkout -- README.md' "$FX")"
refused "a discard of a file outside the factory's items"
guard_on "$(payload Bash command 'git checkout -- .factory/project.yaml' "$FX")"
refused "a discard of the factory's manifest, which is no item record"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-01/ticket.md README.md' "$FX")"
refused "a discard naming a superseded record together with another path"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-01/ticket.md .factory/items/T-02/ticket.md' "$FX")"
refused "a discard naming two records at once"
guard_on "$(payload Bash command 'git checkout origin/main -- .factory/items/T-01/ticket.md' "$FX")"
refused "a checkout naming a tree-ish beside the record"
guard_on "$(payload Bash command 'git checkout -- .factory/items' "$FX")"
refused "a discard of the items directory"
guard_on "$(payload Bash command 'git stash' "$FX")"
refused "a whole-tree discard"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-01/ticket.md && git checkout -- README.md' "$FX")"
refused "a superseded record's discard chained to a refused one"

# An unreadable edit refuses: the record deleted from the working tree.
mv "$FX/.factory/items/T-10/ticket.md" "$SCRATCH/t10.md"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-10/ticket.md' "$FX")"
refused "a discard of a record the working tree no longer holds"
mv "$SCRATCH/t10.md" "$FX/.factory/items/T-10/ticket.md"

# An origin/main that holds the record but no manifest cannot rank a stage:
# the discard refuses.
_idx="$SCRATCH/no-manifest.index"
GIT_INDEX_FILE=$_idx git -C "$FX" read-tree refs/remotes/origin/main
GIT_INDEX_FILE=$_idx git -C "$FX" rm -q --cached .factory/project.yaml
_keep=$(git -C "$FX" rev-parse refs/remotes/origin/main)
git -C "$FX" update-ref refs/remotes/origin/main "$(git -C "$FX" commit-tree -m 'no manifest' -p "$_keep" "$(GIT_INDEX_FILE=$_idx git -C "$FX" write-tree)")"
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-02/ticket.md' "$FX")"
refused "a discard by stage when origin/main holds no manifest"
git -C "$FX" update-ref refs/remotes/origin/main "$_keep"

# The guard reads origin/main as the local ref has it, and fetches nothing:
# with no such ref, every record's discard refuses.
git -C "$FX" update-ref -d refs/remotes/origin/main
guard_on "$(payload Bash command 'git checkout -- .factory/items/T-01/ticket.md' "$FX")"
refused "a discard with no origin/main ref"

t_done "root-guard"
