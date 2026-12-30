#!/bin/sh
# risk.sh — the RISK RULE: a pull request's effective risk, judged from the
# planner's `Risk:` stamp and the earned records of the review areas its diff
# touches, printed as closed tokens and recorded once as a `risk.judge` event.
#
#   sh scripts/risk.sh <base> <head> --pr <N> [--ticket <N>|T-<n>] [--ticket-file <path>]
#
# REPORT-ONLY. What it prints changes no exit code and no action of any skill
# or script; /pr-iterate puts the effective line at the top of its report,
# marked reported only (the kit's PRD-09; the decision record that lets a chain
# skill run it amends the kit's ADR-0024 clauses 7 and 9).
#
# WHAT IT PRINTS, on stdout, in this order and nothing else (runtime/R53):
#   effective: <risk>
#   planner: <risk>
#   rule: <risk>
#   area: <review area> earned|unlearned     one per area the diff touches,
#                                            in the lens roster's order, then
#                                            `area: none unlearned` when a
#                                            changed path is in no area
#   switch: on|tripped
# A <risk> is `low` or `high <reason>`, each checked by the vocabulary checker
# as the risk rule (`--writer risk-rule`); a refusal prints nothing, exit 2.
#
# THE PLANNER'S RISK is the ticket's `Risk:` line and nothing else, lifted by
# the stamp reader (scripts/stamp.sh) from `--ticket` — an issue number, or a
# factory ticket id — or from `--ticket-file`, a body the stamp reader reads
# through a stand-in tracker, as the skill dispatcher reads one. No ticket, no
# `Risk:` line, or any stamp-reader exit but 0 reads `high unclear`
# (the kit's ADR-0037 clause 3); nothing is written into the ticket.
#
# THE RULE'S RISK. Each review area the diff (merge-base(<base>, <head>) to
# <head>) touches is EARNED when the trace's record reader, in its settled form
# (`trace.sh record --settled`), shows 20 settled landings, a miss rate below
# the risk policy's `miss-rate-below`, a precision at or above its
# `precision-floor`, and no missed mistake on a landing still inside the fix
# window (runtime/R55); any other area is UNLEARNED, and so is a path in no
# area (`none`). The thresholds are read through the policy reader at <base>
# (`policy.sh thresholds --base`), never the pull request's tree.
#
# THE REVIEW AT THE HEAD. The rule reads the latest Axis-2 `review.verdict`
# on the PR stamped at or after the head commit's committer date (UTC), as
# the landing script reads "at the head". Its `data.outward` of 1 or more —
# something outside the PR relies on an unspecified change
# (the kit's ADR-0038) — makes the rule's risk `high outward` while it counts
# more outward items than are ruled `keep` at that head, as the ruling
# recorder (scripts/ruling.sh) reads it: the latest `operator` or `default`
# ruling of the item at the head reads keep, and a `session` ruling never
# counts (runtime/R59). A verdict that names no outward items is lifted by no
# ruling, and neither is one the recorder cannot read. No such verdict, one
# only at an older commit, or one that carries no outward count in digits
# makes it `high unclear`: the rule cannot rule out an outward item
# it has not seen (runtime/R60).
#
# The reason, in order: `outward`, then `unlearned` (any unlearned area),
# then `unclear`; else `low`. Unlearned areas keep their `area:` lines and
# `data.unlearned` whichever reason prints.
#
# FAILING CLOSED. A policy reader exit other than 0 (thresholds it cannot
# give), an unconfigured trace, a trace whose SCHEMA the reader cannot judge,
# or a record reader exit other than 0 makes every area unlearned; the cause is
# said on stderr, the lines are printed, and the exit is 0. An unconfigured or
# unjudgeable trace records nothing.
#
# THE EFFECTIVE RISK is the higher of the two, `high` above `low`; on high it
# carries the rule's reason when the rule says high, the planner's otherwise
# (runtime/R61). The two DISAGREE when their levels differ.
#
# THE KILL SWITCH is TRIPPED when the risk policy at <base> sets
# `RISK_KILL_SWITCH=tripped`, when that value cannot be read there (the policy
# reader's `read` fails closed, or the value is unset or neither `on` nor
# `tripped`), or when the TRIP MARKER, a file named `risk-switch-tripped` in
# the clone's git directory (`git rev-parse --git-common-dir`, so every
# worktree of the clone shares it), exists; it is `on` otherwise (runtime/R66).
# While it is tripped, a rule's `low` becomes `high unlearned`; a rule already
# high keeps its reason (runtime/R65). The value is read only from the base's
# copy of the policy, read by the program's policy parser and never run (a
# copy it cannot parse reads tripped) — never the environment, never the pull
# request's tree (runtime/R67). Anyone may
# trip it; resetting is the operator's: delete the marker, or land the value.
#
# THE EVENT. One `risk.judge`, subject `pr:#<N>`, `related` the ticket when a
# `--ticket` names one, outcome `agreed` or `disagreed`, and in data the head
# commit, the planner's, rule's and effective risks, the unlearned areas and
# the switch (runtime/R63). When the trace already holds a `risk.judge` for
# that PR and head with the same risks and switch, nothing is recorded
# (runtime/R64). Nothing else is written (runtime/R68).
#
# WHAT LEAVES IT: risk tokens, review area names from the lens-slice policy,
# `none`, the switch words, digits and commit shas — never text from a ticket
# body, a pull request body or a commit message (runtime/R69).
#
# Exit: 0 whatever risk it prints; 2 a caller error, or a value the
# vocabulary checker refused — nothing on stdout, nothing recorded.
#
# Shared layer (see VERSION): copied verbatim, not edited downstream. The
# thresholds are yours, in scripts/risk.config.sh; the review areas in
# scripts/lens-slice.config.sh.
#
# THE FORWARD (PRD-18, T-120; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `risk`, which this file runs with the same arguments
# and streams; it still runs scripts/stamp.sh, lens-slice.sh, policy.sh,
# trace.sh and vocab.sh from beside this file. With no program on PATH it
# prints one line naming the install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x risk: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc risk "$@"
