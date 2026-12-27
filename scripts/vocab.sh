#!/bin/sh
# vocab.sh — THE vocabulary checker. One implementation, every caller.
#
#   sh scripts/vocab.sh [check] [--writer <w>] [<line> …]
#                                   lines as arguments, or on stdin when none
#                                   are given; <w> is planner (the default)
#                                   or risk-rule
#   sh scripts/vocab.sh fields      print the effective vocabularies
#
# WHAT IT ANSWERS. One question: "is this value legal for this field, given the
# other fields?" The chain makes a closed-set judgment at every hand-off — a
# ticket's tier, its autonomy label, a finding's severity, a behavior delta's
# status, a triage action — and until this script only the tier had a closed
# vocabulary, and only at the resolver. A body saying `Tier: Implementor` or a
# report saying `Severity: Medium-High` passed everything and broke the reader
# downstream. This script refuses the value where it is read. PRD #273.
#
# THE INPUT is LINES, never a document: a calling skill lifts the decision
# lines out of the ticket body, the review report or a subagent's return and
# hands them over — this script never reads the tracker or a PR. A line is
# `<Field>: <value>`; the field name is matched without regard to case, with
# spaces and underscores read as hyphens (`Tier:`, `tier:`, `Command shaped:`
# and `command_shaped:` all name a field), and a line whose key is not a
# declared field is not a decision line and is ignored. The VALUE is matched
# exactly, one token whole — a QUERY field's value against its grammar
# instead (vocab_query_ok). A field that appears twice with two different
# values is refused — a body with two answers has none, and a line appended
# to it cannot withdraw a rule — while the same value repeated is one answer.
#
# FOUR KINDS OF FIELD beside the closed one, each named by a policy list:
#   OPEN       (VOCAB_OPEN) — the shape alone is held, never membership.
#   QUERY      (VOCAB_QUERY) — a trace filter, held to vocab_query_ok.
#   QUALIFIED  (VOCAB_QUALIFIED) — a LEVEL token, then, for the levels
#              VOCAB_<FIELD>_QUALIFIED names, exactly one REASON token from
#              VOCAB_<FIELD>_REASONS; a level not named takes none. The
#              reasons VOCAB_<FIELD>_RESERVED names have ONE WRITER, the risk
#              rule: refused unless the caller declares itself so with
#              `--writer risk-rule`. The default writer is the planner, so a
#              ticket, a stamp or a factory line can never name one — and the
#              writer is a flag, never the environment, so no caller inherits
#              it. `Risk: high shared-layer` is one.
#   KEYED      (VOCAB_KEYED) — a requirement KEY, then one token: `Test-tier:
#              process/R41 suite`. The key is held to the requirement
#              library's bounded id (scripts/requirement.lib.sh beside this
#              file, read only when a keyed line is checked, refused without
#              it); the checker holds the token and never the id's meaning.
#              The field repeats once per key: the same key with two tokens
#              is refused, the same key with the same token is one answer.
#   PIN        (VOCAB_PIN) — a KEYED field whose value after the id is a
#              TEST PIN, `<path>::<test-name>`, held to vocab_pin_ok rather
#              than to tokens: `Accept-test: report/R3 tests/r.test.sh::totals`.
#              It is in VOCAB_KEYED too and declares no tokens; the same key
#              may name several pins, and the same line twice is one answer.
#   NAMED      (VOCAB_NAMED) — one of the field's tokens, then exactly one
#              NAME, held to the token shape and never to membership:
#              `Edits: check self-host`. The kind is closed, the name is open.
#   RUN-ID     (VOCAB_RUNID) — one to VOCAB_RUNID_MAX run ids, blank
#              separated, each the shape the trace mints, asked of
#              scripts/trace.sh beside this file (`id --check`, its one
#              spelling of the shape; refused without it): `Runs:
#              20261011T000000Z-2-0000dead`. It declares no tokens.
# A rule reads one token, so no rule may name a query, qualified, keyed,
# named or run-id field. The kit's ADR-0037 fixes the ticket contract these serve.
#
# LINE BOUNDS are policy too, PUBLISHED here for every reader of a stamp:
# VOCAB_BOUND is how many lines of one stamp key a reader lifts, VOCAB_BOUNDS
# its per-field exceptions (`test-tier=32 accept-test=32`). The checker validates them and
# prints them under `fields`; scripts/stamp.sh enforces them. A policy that
# declares none prints none, and that reader keeps its own bound of 8.
#
# The caller hands it BARE `Field: value` lines. A markdown-wrapped line —
# `- Tier: implementer`, `**Tier:** implementer` — is not a decision line to
# it: the key it reads is `- Tier` or `**Tier`, no declared field, so the line
# is ignored like any other prose and its value is never checked. Lifting a
# line out of its markup is the caller's job, and so is refusing a return
# that should have been nothing but decision lines and was not.
#
# STREAMS AND EXIT CODES. stdout carries the answer and nothing else: `check`
# prints nothing, `fields` prints one field per line, an open one marked
# `(open)`, a query one marked `(query)` with no tokens (its value is a trace
# filter held to a grammar, VOCAB_QUERY), a qualified one marked
# `(qualified)` with its levels, the reasons and the reserved reasons, a
# keyed one marked `(keyed)` with its tokens, a pin one `(keyed pin)` with
# none, a named one `(named)` with its tokens, a run-id one `(run ids)` with
# none, then a `bound:` line and a
# `bound <field>:` line per exception, then one line per rule. Every reason is on
# stderr, prefixed `x vocab:`, one line per violation naming the field, the
# value and the vocabulary. Exit 0 is legal; exit 2 is a refused value, a
# usage error, a policy file named explicitly and missing, or a policy file
# that is itself malformed — including a rule set no combination of values can
# satisfy, which is reported as a POLICY CONTRADICTION, in those words, so it
# is never mistaken for a bad value.
#
# THE VOCABULARIES ARE DATA in scripts/vocab.config.sh, one entry per field,
# tokens in a fixed CANONICAL ORDER (the order a judge is shown them, recorded
# so position bias can be measured later), and cross-field RULES as entries of
# their own. Unlike the tier mapping the kit ships that file FILLED: a model id
# is a vendor's to name and rots, a vocabulary is the kit's to name and does
# not. The same vocabularies are the defaults below, so a project with no
# policy file at all is held to the shipped words — an absent default file is
# a working state, a named and missing one is exit 2. A file that IS found is
# the whole policy: nothing of the defaults is read underneath it.
#
# TWO RULES EVERY TOKEN IS HELD TO, in the policy file as much as on the
# command line. Its SHAPE is the task domain's, `[a-z][a-z0-9-]*`, because a
# token may be interpolated into a variable name the way a domain is. And the
# NEUTRAL-NAME rule: a token never carries its answer in its spelling — `apply`
# and `escalate`, never `safe-to-apply` and `risky` — because a judge, model or
# agent, reads the label as evidence and follows it instead of the state.
#
# POLICY DISCOVERY, first hit wins — anchored on where THIS FILE lives, never
# on the caller's cwd, for the reason scripts/agents.lib.sh gives: standing in
# a foreign clone must never hand you its policy. The file is READ, never run:
# comments, blanks and assignments only, through the program's policy-file
# parser; any other line is one `x <file>:<line>:` stderr line and exit 78
# (docs/specs/port.md, rulings 6 to 8).
#   1. $VOCAB_CONFIG            — explicit; set and missing is exit 2.
#   2. <this file's repo root>/scripts/vocab.config.sh
#   3. <this file's directory>/vocab.config.sh
#
# POLICY_BASE (the kit's ADR-0039): set to a ref, the policy is read as that
# ref has it, through scripts/policy.sh — order 2's file, or a $VOCAB_CONFIG
# naming a judging file in this file's repository; an override outside the
# judging set is read as given. A policy the base cannot give FAILS CLOSED:
# the reader's `fail-closed <reason> <path>` line on stdout, and exit 3 —
# never the working tree's file, never the shipped defaults below. The ref is
# the caller's repository's: a checker of another repository reads its own
# policy as discovery finds it, and one outside any git repository (extracted
# from a commit) reads the policy beside it, failing closed when there is none.
#
# THE FORWARD (PRD-18, T-117; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `vocab`, which this file runs with the same
# arguments and standard input, streaming its output and exit status. It
# still reads the requirement grammar (scripts/requirement.lib.sh), the trace
# (scripts/trace.sh) and the policy reader (scripts/policy.sh, with
# scripts/guards.lib.sh) from beside this file. With no program on PATH it
# prints one line naming the install command and exits 127.
#
# Shared layer (see VERSION): this file is copied verbatim; the vocabularies
# in scripts/vocab.config.sh are yours, never overwritten by an update.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x vocab: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc vocab "$@"
