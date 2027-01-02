#!/bin/sh
# agents.kit.sh — the kit's own tier resolver. Kit-authoring only, never
# shipped (bootstrap.sh's KIT_ONLY list deletes it, the same as tests/ and
# scripts/agents.kit.config.sh beside it).
#
# THE FORWARD (PRD-18, T-126; docs/specs/port.md, ruling 5). The wrapper runs
# in the agentic-sdlc program as `agentic-sdlc agents-kit`; this file is its
# header and one line. With no program on PATH it prints one line naming the
# install command and exits 127.
#
# WHY THIS EXISTS
# ---------------------------------------------------------------------------
# Every SKILL.md that spawns a subagent instructs the plain
# `sh scripts/agents.lib.sh <tier>`, and it has to: skills ship unstamped to
# every consumer (AGENTS.md, "The chain"), so none of them may name a
# kit-only file. That plain command is correct for a consumer project.
#
# Typed literally in THIS repo, it is not: scripts/agents.config.sh — the
# file the resolver falls back to — ships EMPTY here too, by principle (see
# that file's own comments), so the command resolves nothing and the spawn
# silently inherits the session's own model regardless of the ticket's tier.
# The kit's real mapping lives in scripts/agents.kit.config.sh, reached
# through the resolver's $AGENTS_CONFIG seam. This wrapper is that
# environment prefix as one name, in place of scripts/agents.lib.sh, with the
# same arguments. AGENTS.md hard rule 10 is what makes that substitution the
# one this repo's sessions actually make.
#
# Usage, from the kit's root:
#   sh scripts/agents.kit.sh <tier> [domain]      # and every other form the
#                                                 # resolver takes
#   AGENT_SESSION_MODEL=<model> sh scripts/agents.kit.sh reviewer [domain]
#   AGENT_UNREACHABLE_MODELS='<id or spawn word> …' sh scripts/agents.kit.sh reviewer [domain]
#   AGENT_HARNESS_SELF=codex sh scripts/agents.kit.sh <tier> [domain]
#   sh scripts/agents.kit.sh --policy        # which policy file this session uses
#   sh scripts/agents.kit.sh --alias <tier> [domain]   # the in-session spawn word
#   AGENT_SESSION_MODEL=<author> sh scripts/agents.kit.sh [--model|--harness|--alias|--rung] reviewer cross-provider
#
# WHICH POLICY. The operator drives this repo from two agent harnesses and
# each has its own tier policy — what is a local spawn in one is a crossing in
# the other. $AGENT_HARNESS_SELF names the session's own harness and picks
# scripts/agents.kit.<harness>.config.sh, overriding whatever $AGENTS_CONFIG
# the caller's environment carried; unset, `claude-code`, or a harness with no
# file of its own reads scripts/agents.kit.config.sh, so a missing file never
# turns every tier into a silent inherit. To resolve some OTHER policy
# deliberately, call the resolver directly with $AGENTS_CONFIG. Either file is
# read, never run: a line that is no assignment is exit 78.
#
# WHAT IT ADDS, for the reviewer tier only (ADR-0018, ADR-0020, ADR-0027):
#
#   the bridge  a session names itself, and a failed spawn its model, by the
#               spawn WORD, and the resolver compares pinned ids exactly. Each
#               such name is widened to the reviewer candidates of its family:
#               a family word the policy maps, and any id that folds to it,
#               stands for the whole family; an unmapped word, named
#               unreachable, for the ids that fold to it (ADR-0013 clause 2);
#               anything else is itself. A value that crosses to a declared
#               agent harness has no spawn word and is left out.
#   the fence   the fallback reviews a diff the reviewer's own family wrote,
#               and no other. The policy asks for it with
#               AGENT_KIT_REVIEWER_FALLBACK_SERVES='own-family'; empty or `any`
#               is no fence, and any other value is refused, exit 2.
#
# THE VERIFIER (ADR-0044 clause 2; PRD-13 runtime/R203-R205, R224-R226).
# `reviewer cross-provider`, the diff's author in $AGENT_SESSION_MODEL, walks
# two rungs, in this order, skipping a name in $AGENT_UNREACHABLE_MODELS:
#
#   cross-provider  the first of AGENT_KIT_VERIFIER_CANDIDATES whose provider
#                   differs from the author's;
#   same-provider   else the first of AGENT_TIER_REVIEWER, then
#                   AGENT_TIER_REVIEWER_FALLBACK, whose family differs.
#
# A model's provider is its agent harness's, AGENT_KIT_PROVIDER_<HARNESS>; an
# unprefixed model runs on the session's own. An author with no declared
# provider, or a walk spent on both rungs, prints nothing, warns, and exits 0
# — the caller records `unavailable`, never inherits. Every form names the
# rung on stderr too; `--rung` prints it alone.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x agents.kit: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc agents-kit "$@"
