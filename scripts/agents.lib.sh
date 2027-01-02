#!/bin/sh
# agents.lib.sh — THE capability-tier resolver. One implementation, many callers.
#
# Answers one question: "which execution model does this tier run on?"
#
#   sh scripts/agents.lib.sh [--model|--harness] <tier> [domain]
#       --model (the default) -> the mapped model id, or nothing when unmapped
#       --harness             -> the agent harness that runs it, or nothing,
#                                which means the caller's own
#   sh scripts/agents.lib.sh --ids
#       -> every model id the policy maps, one per line, sorted, in --model's
#          form — the one form a spawn records (scripts/trace.sh holds it)
#   sh scripts/agents.lib.sh --session-cap <n>
#       -> n, the session cap the host's subagent limit gave, held to the
#          policy's AGENT_WINDOW_SESSIONS: the lower of the two, or n when
#          the policy states no window (/to-tickets' hand-off)
#   . scripts/agents.lib.sh; resolve_tier …    -> the same, as a shell function;
#      set AGENTS_CONFIG=<file> or _agents_here=<dir> on its own line first
#      (bash and zsh drop a prefix assignment on `.`)
#
# THE FORWARD (PRD-18, T-126; docs/specs/port.md, rulings 2 and 14). The
# resolver runs in the agentic-sdlc program as `agentic-sdlc agents-lib`. This
# file is both run and sourced: run, its last line hands over; sourced, it
# defines three functions, each one line asking the program, and runs nothing.
# With no program on PATH each prints one line naming the install command,
# status 127.
#
# A policy file is READ, never run: comments, blanks and assignments only. Any
# other line is one `x <file>:<line>:` line on stderr and status 78.
#
# tier    CLOSED: the four names agents_tier_names spells. Unknown: exit 2.
# domain  OPEN local policy, shape `[a-z][a-z0-9-]*`; hyphens fold to `_` in
#         the variable name. Unmapped: falls back to the tier, silently.
#
# Config resolution, first hit wins: 1. $AGENTS_CONFIG (set but missing is
# exit 2) · 2. <this file's repo root>/scripts/agents.config.sh · 3. <this
# file's dir>/agents.config.sh. Orders 2–3 anchor on THIS file, never on the
# caller's cwd; a sourcing caller that set neither variable gets nothing.
# Variable resolution, first NON-EMPTY wins: AGENT_TIER_<TIER>_<DOMAIN> (only
# with a domain) · AGENT_TIER_<TIER>.
# Reviewer tier only: a walk past that answer — the plain tier, then the
# policy's ordered AGENT_TIER_REVIEWER_FALLBACK — skipping the caller's
# $AGENT_SESSION_MODEL and every name in $AGENT_UNREACHABLE_MODELS (the kit's ADR-0007,
# the kit's ADR-0013; described where resolve_tier does it).
#
# Exit: 0 resolved (a value, or deliberately nothing — an unmapped tier warns
# once per process, AGENTS_TIER_QUIET=1 silences it, the caller spawns with no
# model) · 2 usage error, unknown tier, bad domain, or a missing named config ·
# 78 a policy file with a line that is no assignment · 127 no program.
#
# Shared layer (see VERSION): this file is copied verbatim; the mapping in
# scripts/agents.config.sh is yours, never overwritten by an update; the kit
# names no model (the root manual's "Capability tiers" says why). History:
# the agentic-sdlc repository's diary, 2026-09-03.

# THE SOURCED FORM. A child sees only what it is handed and sets nothing in its
# caller, so each function passes on the command line what a caller may have set
# without exporting: the policy's place, the walk's two inputs, the quiet
# switch and, for the split, the declaration. Any other policy name set in a
# shell variable and not exported is not seen. AGENTIC_SDLC_SCRIPT is passed
# empty, which is how the program knows a function asked. The program answers
# with the warnings said so far, a blank, then the answer: $_agents_said keeps
# the first here, so a warning is said once a process however many tiers it
# resolves.
#
# $_agents_here empty anchors orders 2 and 3 on nothing, so a caller that set
# neither variable gets no policy, never one from the current directory.
_agents_here=${_agents_here-}
_agents_said=

# agents_tier_names — the CLOSED tier vocabulary, on one line, in the manual's
# order.
agents_tier_names() { command -v agentic-sdlc >/dev/null 2>&1 || { echo "x agents.lib: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; return 127; }; AGENTIC_SDLC_SCRIPT= agentic-sdlc agents-lib agents_tier_names; }

# agents_split_harness <value> — a mapped value taken apart: sets _ah_harness,
# empty for the caller's own agent harness, and _ah_model. A prefix is an agent
# harness only when $AGENT_HARNESSES declares it: a colon is legal inside a
# model id.
agents_split_harness() { command -v agentic-sdlc >/dev/null 2>&1 || { echo "x agents.lib: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; return 127; }; _ah_harness= _ah_model=${1-}; _agents_out=$(_agents_said=$_agents_said AGENTS_TIER_QUIET=${AGENTS_TIER_QUIET-} AGENT_HARNESSES=${AGENT_HARNESSES-} AGENTIC_SDLC_SCRIPT= agentic-sdlc agents-lib agents_split_harness "${1-}") || return; _agents_said=${_agents_out%% *} _ah_harness=${_agents_out#* }; [ -z "$_ah_harness" ] || _ah_model=${1#*:}; }

# resolve_tier [--model|--harness] <tier> [domain] — the run form's answer on
# stdout, its status returned.
resolve_tier() { command -v agentic-sdlc >/dev/null 2>&1 || { echo "x agents.lib: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; return 127; }; _agents_out=$(_agents_said=$_agents_said _agents_here=${_agents_here-} AGENTS_CONFIG=${AGENTS_CONFIG-} AGENTS_TIER_QUIET=${AGENTS_TIER_QUIET-} AGENT_SESSION_MODEL=${AGENT_SESSION_MODEL-} AGENT_UNREACHABLE_MODELS=${AGENT_UNREACHABLE_MODELS-} AGENTIC_SDLC_SCRIPT= agentic-sdlc agents-lib resolve_tier "$@") && set -- 0 || set -- $?; _agents_said=${_agents_out%% *} _agents_out=${_agents_out#* }; [ -z "$_agents_out" ] || printf '%s\n' "$_agents_out"; return "$1"; }

# THE RUN FORM. zsh gives a sourced file its own path as $0, and a `file`
# component in $ZSH_EVAL_CONTEXT; every other shell leaves $0 the caller's.
case ${ZSH_EVAL_CONTEXT-} in *:file | *:file:*) ;; *) case $0 in */agents.lib.sh | agents.lib.sh) command -v agentic-sdlc >/dev/null 2>&1 || { echo "x agents.lib: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc agents-lib "$@" ;; esac ;; esac
