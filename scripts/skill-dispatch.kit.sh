#!/bin/sh
# skill-dispatch.kit.sh — run a SKILL on the model its phase deserves.
# Kit-authoring only, never shipped (bootstrap.sh's KIT_ONLY deletes it).
#
#   sh scripts/skill-dispatch.kit.sh <skill> --prompt <text>      [--dry-run]
#   sh scripts/skill-dispatch.kit.sh <skill> --prompt-file <path> [--dry-run]
#   sh scripts/skill-dispatch.kit.sh <skill> --tier <tier> [--domain <token>] ...
#   sh scripts/skill-dispatch.kit.sh <skill> --ticket <N|T-nn> ... (the Trace-Spawn line's ticket)
#   sh scripts/skill-dispatch.kit.sh review-pr --set BRANCH=<b> --set BASE=<b> \
#                                     (--prompt <spec> | --set-file SPEC=<path>) [--dry-run]
#   sh scripts/skill-dispatch.kit.sh <skill> --ticket-file <path> ... (the stamp, when no --tier is given)
#   sh scripts/skill-dispatch.kit.sh <skill> --tier mechanical --ticket-file <path> \
#                                     --worktree <dir> --base <ref> --prompt <text> \
#                                     [--rung-done | --deliver | --restart]       (the cascade)
#   sh scripts/skill-dispatch.kit.sh review-pr --tier reviewer --domain cross-provider --pr <N> \
#                                     [--pr-body <file>] [--spawn-failed <model>] \
#                                     --set BRANCH=<commit> --set BASE=<b> ...    (the verifier)
#   sh scripts/skill-dispatch.kit.sh --tier-of <skill>
#   sh scripts/skill-dispatch.kit.sh --phase-tier <phase>
#
# WHY THIS EXISTS. A ticket's `Tier:` says how much judgement THAT TICKET is
# worth. It says nothing about the skill doing the work, so a session running
# `/review-pr` and one running `/to-tickets` resolved the same model even
# though the two are opposite kinds of work — one reads a finished diff
# adversarially, the other decides a whole wave's shape. The missing fact is
# the PHASE of work a skill is, and it belongs to the skill: a claim about
# the work, not about a vendor's roster. So each SKILL.md declares it in the
# `metadata` block the Agent Skills specification already defines, it ships
# with the skill, and every project maps it onto their own models.
#
# THE ONE THING THIS ADDS over scripts/agent-dispatch.sh: that script takes a
# tier and a prompt. This one takes a SKILL NAME, reads the phase the skill
# declares, maps it to the tier (and, for `tester`, the domain), and hands the
# rest over. Nothing here resolves a model itself — scripts/agents.lib.sh is
# still the only thing that does, reached through scripts/agents.kit.sh's
# policy choice.
#
# WHOSE SIZING WINS (#229). Two sizings exist and they answer different
# questions. A skill's PHASE says what kind of work that skill is, and it is
# all there is when nobody wrote a ticket — an operator running /review-pr by
# hand. A ticket's `Tier:` is decided when the ticket is written, by the only
# actor with a view of the whole wave, and the root manual is explicit that
# the call is not the spawning agent's to make. So the phase is the DEFAULT
# and `--tier` (with optional `--domain`) OVERRIDES it. A dispatcher that
# ignored the stamp would quietly replace a decomposer's decision with a skill
# author's, which is the same failure in the opposite direction from an agent
# sizing itself. `--dry-run` names which of the two answered. With no
# `--tier`, a `--ticket-file`'s own stamp is that override (#672), read
# through scripts/stamp.sh; a file with none leaves the phase answering.
#
# WHY `tester` IS NOT A TIER. The four tier names are a CLOSED vocabulary (an
# unknown one is exit 2, and widening it is a resolver change, a manual change
# and a release). Writing the failing test is implementer work by tier — one
# behaviour, test-first, through a seam — whose MEDIUM is different, which is
# exactly what the open domain axis is for. So the phase `tester` maps to the
# tier `implementer` with the domain `tests`, and the policy files map that
# pair to whichever model should be reading specifications that day.
#
# WHY /review-pr IS SENT A CONTRACT, NOT "Run /review-pr." (#266, PRD #261).
# A dispatched worker runs under its agent harness's default sandbox: a
# read-only tree and no network — and it must, because with network it would
# hold a writable tree, the operator's forge token and an untrusted diff at
# once. `/review-pr` needs a `git fetch`, a forge call and a human at its last
# prompt, so a worker told to run it came back every time with the same "no
# network" line and the session relayed the findings by hand. So for that one
# skill this script stages .agents/prompts/review-worker.md — the same two
# axes, returned on stdout, opening by telling the worker it is offline — and
# the caller's --prompt fills the contract's %%SPEC%% slot; %%BRANCH%% and
# %%BASE%% travel as the dispatcher's own `--set`. A --prompt-file is still the
# caller's own document and is never swapped. Every other skill keeps the
# prefix: their dispatched session has the same tree and the same rules, and
# "run this skill" is the right instruction for it.
#
# THE CASCADE, a rung handed back in-session and the refusals around it are
# src/skill_dispatch/cascade.rs; the in-session review, review.rs; the
# verifier, its role and its staged files, verify.rs. Exits: 2 a caller error,
# 3 the calling session spawns what was staged, 6 no verifier ran, 78 a tier
# policy the program does not read, 127 no program; any other is
# agent-dispatch's, or the cascade's own 1 for a rung 2 that is red too.
#
# KIT-ONLY FOR NOW. scripts/agent-dispatch.sh below it is shared layer, and
# adding a second shared script is a release action (root AGENTS.md hard rule
# 3). A later release carries the promotion — #226 — and until then the
# phases ship with every skill while this runner does not.
#
# THE FORWARD (PRD-18, T-124; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `skill-dispatch-kit`, which this file runs with the
# same arguments and streams. It asks scripts/agents.lib.sh, a forward too, through
# its command line, and runs agents.kit.sh, agent-dispatch.sh, trace.sh,
# stamp.sh and check-table.sh from beside this file. With no program on PATH it
# prints one line naming the install command and exits 127, dispatching nothing.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x skill-dispatch.kit: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc skill-dispatch-kit "$@"
