#!/bin/sh
# worktree-cleanup.sh — prune merged feature worktrees and sync the root checkout.
#
# The root agent manual's first hard rule is "worktree, always": feature work
# happens in `worktree/<slug>` on a `<type>/<slug>` branch. That rule opens a
# lifecycle nothing was closing — after the pull request lands, the worktree,
# its local branch, and the diary's "Active worktrees" row are all still there,
# and the root checkout's default branch has gone stale, so the NEXT worktree
# branches from an old base and pays a merge-reconciliation tax later.
#
# This script closes it, conservatively. For each worktree under `worktree/`,
# the worktree and its local branch are removed ONLY when the branch is merged
# into the base ref AND the worktree has no uncommitted changes. Everything else
# is kept and reported with the reason — including a FRESH branch, one with no
# commits of its own yet, which ancestry alone would misread as merged, and a
# LIVE one, merged and clean but still held by a session: an open run on its
# run stack, or a process working in it (below). Nothing
# is ever force-removed: the whole value of the script is that a human can run
# it without reading it first.
#
# `/worktree-cleanup` is the skill that runs this and then updates the diary —
# the one step a script should not be doing on a human's behalf.
#
# Usage:
#   sh scripts/worktree-cleanup.sh [--dry-run]
#
# Configuration (environment, both optional):
#   WORKTREE_CLEANUP_BASE       the merge target. Default: origin's HEAD branch
#                               (falls back to origin/main if origin has no HEAD
#                               symref — e.g. a bare fixture remote).
#   WORKTREE_CLEANUP_POST_SYNC  a command to run when the base branch moved,
#                               typically a dependency install. EMPTY BY
#                               DEFAULT and deliberately so: the kit does not
#                               know your toolchain, and a guessed install
#                               command that runs after every sync is worse than
#                               a printed reminder. Set it once in your shell
#                               profile or your local workflow article.
#   TRACE_CONFIG                the trace's own policy seam, read by the
#                               scripts/trace.sh this script asks whether a
#                               session still holds a worktree. Unset, that
#                               script reads scripts/trace.config.sh.
#
# WHAT IT ASKS, in order, of each worktree but the root checkout, which it
# resolves with `git rev-parse --path-format=absolute --git-common-dir`, so it
# runs from inside a linked worktree too. The first that answers keeps it:
#
#   outside     not under worktree/;
#   detached    no branch checked out;
#   dirty       uncommitted or untracked changes;
#   fresh       the branch has not moved since it was created — its tip is
#               still the oldest entry of its own reflog;
#   unmerged    neither an ancestor of the base nor, by the forge's answer, the
#               head of a merged pull request (a squash merge is no ancestor);
#   live        an open run on that checkout's run stack, any session's, asked
#               of `scripts/trace.sh stack <dir> --all` in the root checkout —
#               a trace that refuses to answer is doubt, and doubt keeps — or a
#               process standing inside it, read from /proc where it exists. A
#               run a crashed session left open keeps its worktree until it is
#               closed: the reason names the run.
#
# The root checkout fast-forwards first, and only when it is on the base branch
# with no tracked change. The post-sync command runs when it moved.
#
# THIS FILE IS YOURS. It is not part of the shared layer (see VERSION): it
# encodes one worktree convention, and a project that arranges branches
# differently is expected to replace it rather than diff it against the kit.
#
# `gh` is used opportunistically for squash-merge detection and is not
# required.
#
# Exit: 0 on success (including "nothing to do"), 2 on a caller error, git's
# own status if git itself fails.
#
# THE FORWARD (PRD-18, T-129; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `worktree-cleanup`, which this file runs with the same
# arguments and streams. With no program on PATH it prints one line naming the
# install command and exits 127, having pruned nothing.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x worktree-cleanup: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc worktree-cleanup "$@"
