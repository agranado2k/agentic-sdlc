#!/bin/sh
# root-guard.sh — the PreToolUse hook: the root checkout refuses an agent's edit.
#
# THE RULE IS THE MANUAL'S, hard rule 1: "Worktree, always. Never edit the root
# checkout for in-progress work." Git has no hook for an edit, so this is the
# half of that rule the agent harness can hold; `.githooks/pre-commit` holds the
# other half, at the commit.
#
# WHAT IT REFUSES. A call to an editing tool (Edit, Write, MultiEdit,
# NotebookEdit) whose target resolves inside the repository's MAIN working tree
# and not inside a linked worktree off the default branch — the line the commit
# hook draws, with its test (open_worktree below), so any linked worktree is
# open, `worktree/<slug>` or one an agent harness cuts for its own isolated
# sessions, and the default branch is closed in either. The runtime
# directories sessions legitimately write at the root — `.trace/` and
# `.retro/` — pass, and so does every path
# outside the repository (a dispatch's scratch lives under $TMPDIR). For Bash
# it is a TRIPWIRE, not a proof: a command that redirects into, or runs
# `sed -i`, `tee`, `cp` or `mv` on, a path that resolves to a TRACKED file at
# the root; `mv` of a directory holding tracked files, and `git checkout` or
# `git restore` (not `--staged` alone, which touches only the index) on a
# tracked file, a directory holding one, or `.`, `git -C` followed; and, where
# git acts at the root, the discards of working changes — `git stash` (bare,
# push or save), `git reset --hard`, `git clean -f` — and the three ways
# around the commit guard — `git commit --no-verify` (or `-n`), `git -c
# core.hooksPath=…`, and setting or unsetting `core.hooksPath` with `git
# config`. ONE discard is let through (T-196, the kit's ADR-0060): `git checkout` or
# `git restore` whose one operand is a factory item record at the root that
# the local origin/main supersedes — see superseded below. Everything else a shell can do — a script, an interpreter, `rm`, a
# variable or a glob it never expands, a `cd` inside a subshell — goes
# through. ../README.md says so too.
#
# AND THE KILL SWITCH'S TRIP MARKER, wherever the session works. While the
# marker — `risk-switch-tripped` in git's common directory, the file the risk
# rule reads — exists, an agent's call that deletes, moves or overwrites it is
# refused, from the root or from any worktree: an editing tool on it, and in
# Bash `rm` or `unlink` of it or of a directory holding it, `mv` of it away or
# onto it, and a redirect, `tee`, `sed -i` or `cp` onto it. Creating it trips
# the switch, which anyone may do, so an absent marker is never guarded; and
# resetting it is the operator's: a call made with none of the agent-harness
# markers `.githooks/pre-commit` reads set is the operator's, let through. The path
# is compared as written, its last component unresolved, so a marker that is a
# link is the link. The same tripwire limits hold.
#
# AND AN APPROVED ACCEPTANCE TEST, in any checkout of the repository. In a
# factory project an editing tool's call on a file the acceptance guard lists
# as held — `scripts/acceptance-guard.sh held --base <the default branch>`,
# the guard run as the default branch holds it, read from git's objects — is
# refused with the guard's line, `held: <ticket> <path>` (PRD-14 acceptance/
# R38). It is a TRIPWIRE for an honest build, never the judge: Bash writes the
# file unasked, and CI's `check` is what keeps a changed approved test off the
# default branch. It fails open when the default branch holds no guard, or the
# guard errors or fails closed — CI fails closed behind it. A path no
# `Accept-test:` line at the default branch names is let through without
# running the guard, so an ordinary edit pays one `git grep`.
#
# AND THE RULING RECORDER'S `by`, wherever the session works. The recorder
# (scripts/ruling.sh) records `by=session` under any agent-harness marker and
# `operator` under none, so an agent's Bash call that runs it while clearing
# or overriding a marker anywhere in the same command — `env -u` or
# `--unset` of one, `env -i`, `unset` or `export -n` of one, or any assignment
# to one, empty or rebound — is refused (runtime/R149). It runs the recorder
# as the command, through a shell, or inside a shell's `-c`. The operator's
# call, with no marker set, goes through. The same tripwire limits hold: a
# process outside the adapter can still claim `operator`.
#
# AND THE FORGE'S BRANCH RULES, wherever the session works (#950). An agent's
# Bash call that runs `gh api` with a writing method — `-X`/`--method` PUT,
# POST, PATCH or DELETE, or with none named a `-f`/`-F`/`--input` body, which
# implies POST — on a rulesets or branch protection path, or a `gh ruleset`
# subcommand other than `list`, `view` and `check`, is refused: changing the
# rules is the operator's act. Reads pass, and the operator's call, with no
# marker set. The real lock is the agent's token, which carries no
# administration permission; `curl` with a token, a GraphQL mutation or a
# command assembled from variables gets past this tripwire.
#
# THE ROOT IS FOUND FROM THIS FILE, never from the caller's cwd, through git's
# common directory (hook.lib.sh's hook_root): a session started inside a
# worktree runs the worktree's copy of this hook, and the tree it guards is
# still the main one.
#
# HOW IT ANSWERS — the agent harness's PreToolUse contract: exit 2 blocks the
# call and stderr is shown to the model, exit 0 lets it through. Nothing is
# ever written to stdout, which the agent harness parses.
#
# A CALL IT CANNOT JUDGE IS THE GATE `root-guard-open` (the kit's ADR-0058,
# T-139): a payload it cannot parse (`unparsed`), a root it cannot resolve
# (`unresolved`) or a hook.lib.sh it cannot load (`unloaded`). The gate's mode
# is its line in scripts/gates.config.sh AT THE BASE BRANCH, read with the
# scripts of the checkout that holds this file, never with those of the worktree
# or the repository the caller stands in (a session started inside a worktree
# runs that worktree's copy of this file, and so its scripts). A hook that lies
# in no repository has only the caller's checkout to read it with, and refuses
# every call where the caller stands in none either. The modes: `observe`, as
# shipped, lets the call through with one gate.observe in the trace; `enforce`
# refuses it, exit 2, with one gate.block, and lets the third in a row on a
# branch through; `off`, or no line, lets it through in silence. With no gates
# policy at the base the gate is `enforce` and stderr says so, so land that file
# before the program that has this gate; only a caller in another repository
# then goes through, unrecorded. What the guard refuses by its rules above it
# refuses in every mode, and a tool it does not know is exit 0. The commit hook
# is no fail-closed backstop for any of it — git lets any committer skip a hook,
# which is why this one refuses the ways around it. Of the two, this is the
# layer that refuses; the commit hook is a guard a cooperative agent meets.
#
# NOT hook.lib.sh's rule 1. The trace hooks beside this file exit 0 always,
# because observability must never change a session; this hook exists to
# change one. It asks their library for one thing, hook_root, before it reads
# the payload: in `enforce` a broken library therefore refuses every edit and
# Bash call, but each third with a trace configured, until it is repaired from
# the operator's shell.
#
# THE FORWARD (PRD-18, T-127): the guard is the agentic-sdlc program's
# `root-guard`, and the last line of this file runs it. The marker list above
# the line is a copy of the program's own (AGENT_MARKERS, src/ruling.rs), kept
# here for the suites that hold the kit's lists equal: editing it changes
# nothing the hook does. WITH NO PROGRAM ON PATH NOTHING IS
# REFUSED: one line names the installer, exit 127, which the agent harness
# shows and lets the call through. A program older than this hook answers its
# usage with exit 2, which BLOCKS every edit and Bash call until it is updated
# (`agentic-sdlc update`, or the kit's install.sh, from the operator's shell).

agent_markers='CLAUDECODE CLAUDE_CODE_SESSION_ID TRACE_SESSION GEMINI_CLI CODEX_SANDBOX CODEX_SANDBOX_NETWORK_DISABLED CODEX_THREAD_ID'
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x root-guard: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc root-guard "$@"
