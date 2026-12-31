#!/bin/sh
# vocab.config.sh — the VOCABULARIES the chain's judgments are held to: one
# closed token set per decision field, in canonical order, and the rules that
# hold between fields.
#
# This file is DATA, not mechanism. `scripts/vocab.sh` holds the checker; the
# words it checks against live here, in one reviewable file, so that adding a
# severity band or a triage action is a diff to one list and not a prose change
# across five skills.
#
# It is read by:
#   scripts/vocab.sh   (`check`, `fields`) — which a skill calls where it reads
#                      a decision line: /to-tickets before it publishes,
#                      /implement when it reads its ticket, /pr-iterate when it
#                      reads a review report or an untrusted-read return.
#
# THIS FILE IS YOURS. It is not part of the shared layer (see VERSION), it is
# not overwritten by a kit update, and editing it is the intended workflow —
# the same arrangement as scripts/guards.config.sh, scripts/agents.config.sh
# and scripts/trace.config.sh. UNLIKE those three it ships FILLED: a model id
# is a vendor's to name and rots on the vendor's schedule, a vocabulary is the
# kit's to name and does not, so the words below are the ones the shipped
# skills already use. Delete the file and the checker is held to the same
# words, which it carries as its defaults; edit it and the checker is held to
# yours.
#
# ---------------------------------------------------------------------------
# WHO OWNS EACH FIELD. The checker refuses a value outside a field's tokens;
# it never decides what the tokens are, and for ONE field neither do you:
#
#   tier — owned by scripts/agents.lib.sh, the capability-tier resolver. The
#          four names are CLOSED in the manual layer (the kit's ADR-0003), and the
#          resolver refuses a fifth with exit 2 whatever this file says. The
#          checker reads the tier here for consistency and never widens it: a
#          fifth token added below is accepted by the checker and refused at
#          spawn, so the one place a tier is added is the manual, first.
#
# Every other field below is owned by this file — edit its tokens freely —
# and the skill that stamps it is named beside it.
#
# TWO RULES EVERY TOKEN IS HELD TO, at load, by the checker:
#
#   SHAPE     `[a-z][a-z0-9-]*`, the task domain's, because a token may be
#             interpolated into a variable name the way a domain is.
#   NEUTRAL   no token carries its answer in its spelling — `apply` and
#             `escalate`, never `safe-to-apply` and `risky` — because a judge,
#             model or agent, reads the label as evidence and follows it
#             instead of the state (the research behind PRD #273).
#
# And ONE CONVENTION the checker cannot hold you to: the tokens' ORDER is
# CANONICAL — the order a judge is shown them, fixed and recorded here so a
# later calibration can say whether position moved the answer. Reordering a
# list is a change, not a tidy-up. Nothing in a consumer's tree enforces it;
# in the kit, tests/vocab-policy.test.sh holds each list's order to the skill
# that spells it.
#
# ---------------------------------------------------------------------------
# THE FIELDS. VOCAB_FIELDS names them; VOCAB_<FIELD> (upper-cased, hyphens
# folded to underscores) holds each one's tokens; VOCAB_OPEN names the fields
# whose membership is NOT enforced — only the shape is — because their
# vocabulary is open local policy, as the task domain's is. VOCAB_QUERY names
# the fields whose value is a TRACE FILTER, held to a grammar the checker owns
# rather than to tokens: such a field declares no VOCAB_<FIELD> and no rule
# reads it. VOCAB_QUALIFIED names the fields whose value is a LEVEL and, for
# the levels VOCAB_<FIELD>_QUALIFIED names, exactly one REASON from
# VOCAB_<FIELD>_REASONS — the reasons VOCAB_<FIELD>_RESERVED names written
# only by a caller that declares itself the risk rule (`--writer risk-rule`).
# VOCAB_KEYED names the fields whose value is a requirement id, then one
# token: the line repeats once per id, one token per id. VOCAB_PIN names the
# keyed fields whose value after the id is a TEST PIN, `<path>::<test-name>`,
# held to a grammar the checker owns rather than to tokens: such a field is
# keyed too, declares no VOCAB_<FIELD>, and may repeat an id once per test.
# VOCAB_NAMED names the fields whose value is one of VOCAB_<FIELD>'s tokens,
# then exactly one NAME held to the token shape alone. VOCAB_RUNID names the
# fields whose value is one or more RUN IDS, each the shape the trace mints,
# held to the trace's own check rather than to tokens: such a field declares
# no VOCAB_<FIELD>. No rule reads a qualified, keyed, named or run-id field
# either.
#
# VOCAB_BOUND and VOCAB_BOUNDS are the LINE BOUNDS a stamp reader holds a
# ticket to: at most VOCAB_BOUND lines of any one stamp key, and the
# per-field exceptions as `<field>=<count>`. Published here, not hard-coded,
# so a planner outside the kit reads them from the same file.

VOCAB_FIELDS='tier label domain severity status action outcome confidence command-shaped author-kind targets class risk risk-confidence test-tier accept-test result scope surface finding-verdict verified-by edits runs'
VOCAB_OPEN='domain class'
VOCAB_QUERY='targets'
VOCAB_QUALIFIED='risk'
VOCAB_KEYED='test-tier accept-test'
VOCAB_PIN='accept-test'
VOCAB_NAMED='edits'
VOCAB_RUNID='runs'

# tier — owned by scripts/agents.lib.sh (see above); stamped by /to-tickets
# as `Tier:`, read by /implement.
VOCAB_TIER='planner implementer mechanical reviewer'

# label — the autonomy label /to-tickets decides at write time: the tracker
# label `ready-for-agent`, or its absence, which means a human stays in the
# loop. `none` is the absence, spelled so a stamp can carry it.
VOCAB_LABEL='ready-for-agent none'

# domain — the task domain, stamped as `Domain:` only when the medium would
# change which model you would pick. OPEN: the resolver falls back to the tier
# for a token it does not map, so an undeclared token is not an error here
# either. The tokens are the kit's own, recorded for their canonical order.
VOCAB_DOMAIN='content code tests html-report self-implemented'

# severity — /review-pr's Axis 1 bucket per finding, in the order its report
# lists them. The skill prints them upper-cased beside a badge; the token is
# the word.
VOCAB_SEVERITY='critical high medium low'

# status — the tag on one line of /review-pr's Axis 2 confirm-list, in the
# order the list prints them: the commit-separation finding first, then the
# behavior deltas. The 🧬 MUTATION line is a measurement of the list, not a
# classification, and is deliberately not a token.
VOCAB_STATUS='mixed-commit unspecified specified missing'

# action — /pr-iterate's triage of one review item: apply it, reply on the
# thread with a citation, or escalate to the operator.
VOCAB_ACTION='apply reply escalate'

# outcome — the dogfooding pass's reading of one matrix row: the assertion
# held, it did not, or it held but the thing was not decent to use. (The
# skill is optional; the field ships either way, and names no command so a
# tree that declined it stays clean.)
VOCAB_OUTCOME='pass fail paper-cut'

# confidence — how sure a stamp LOOKED to the session that made it, never how
# likely it is right; three tokens, stamped on the tier and the label so the
# quiz can sort the doubtful ones first.
VOCAB_CONFIDENCE='low medium high'

# command-shaped — whether an untrusted body read by a subagent is shaped like
# an instruction to the agent. Not a stamp; the field the one shipped rule
# below reads.
VOCAB_COMMAND_SHAPED='yes no'

# author-kind — who wrote an untrusted body a subagent read for /pr-iterate: an
# account the forge types as a bot, or anyone who is not one. Not a stamp, and
# not the reader's line either: the forge states it, so the CALLER writes it
# from the forge's author data and checks it beside the two decision lines the
# read returns, `action` and `command-shaped`. Named `author-kind` and not
# `author` on purpose: a field is a key every body handed to the checker is
# read for, and `Author: <a name>` is a line ordinary bodies carry.
VOCAB_AUTHOR_KIND='bot human'

# targets — a QUERY: the trace events a ticket that edits a lens, a skill, a
# check or a policy means to move, stamped by /to-tickets as `Targets:` and read by
# /retro's before-and-after check (process/R25): `kind=<kind>` and up to seven
# more `<field>=<value>` or `data.<key>=<value>` terms, all of which an event
# must match. Its grammar is the checker's (vocab_query_ok); no tokens here.

# class — the ticket's class, stamped as `Class:` when a ticket declares one
# and recorded by /implement as ticket.start's data.class, only from a line
# scripts/stamp.sh printed; /retro's flow section counts `toil` by it. OPEN,
# like domain: the class is yours, and the kit names no class of its own, so
# any token of the shape (64 bytes at most) is read. Name yours here, in
# VOCAB_CLASS, for their canonical order if you like; the checker needs none.

# risk — QUALIFIED: the ticket contract's risk stamp (the kit's ADR-0037),
# `Risk: low` or `Risk: high <reason>`. `unlearned` and `outward` are the
# risk rule's alone: a planner — a ticket, a stamp, a factory line — never
# writes them. A ticket with no Risk: line is read as `high unclear` by the
# reader that acts on risk, never written in by the stamp reader.
VOCAB_RISK='low high'
VOCAB_RISK_QUALIFIED='high'
VOCAB_RISK_REASONS='irreversible security invisible shared-layer unclear unlearned outward'
VOCAB_RISK_RESERVED='unlearned outward'

# risk-confidence — the risk stamp's own confidence, a key of its own so the
# body's one `Confidence:` line stays the tier's.
VOCAB_RISK_CONFIDENCE='low medium high'

# test-tier — KEYED: `Test-tier: <requirement id> <tier>`, one line per id on
# the ticket's Covers: line; the tier of test that checks the requirement.
VOCAB_TEST_TIER='unit suite e2e manual'

# accept-test — KEYED, a PIN: `Accept-test: <requirement id> <path>::<test-name>`,
# a test named before the build as part of the done of one id on the
# ticket's Covers: line — several lines for one id, one per test. The pin's
# grammar is the checker's (vocab_pin_ok): at most 200 bytes, printable
# ASCII, no `|`, a relative path with no space and no `..` segment, a
# non-empty test name. No tokens here.

# result — a check-table row's result, written by /implement into the PR
# body: the test passed, failed, or was not run (a manual row no human has
# checked yet).
VOCAB_RESULT='pass fail skipped'

# scope — the review's mark on an unspecified behavior item: its effect stays
# inside the change, or a user, a consumer or another skill sees it.
VOCAB_SCOPE='inside outward'

# surface — what an outward unspecified item touches, written right after its
# scope: an output format, a flag, an exit code, a rule an agent obeys, or
# something else. Every reader takes a missing or unknown word as other, and
# a ruling on the item carries it (the kit's ADR-0048 clause 7).
VOCAB_SURFACE='output-format flag exit-code agent-rule other'

# finding-verdict — the verifier's word on a finding the kit's own review
# raised: real at the head it judged, or not.
VOCAB_FINDING_VERDICT='confirmed disputed'

# verified-by — a commit's verification stamp, one word of its `Verified-by:`
# trailer: what checked the commit before it was made — the suite, the
# ticket's acceptance tests, a review, the verifier, a person by hand, or
# nothing. The commit gate (.githooks/commit-msg) holds each word to this list
# as the base has it; a policy that declares no such field is held to the
# shipped words.
VOCAB_VERIFIED_BY='suite acceptance review verifier manual none'

# edits — NAMED: what a /retro candidate edits, `Edits: <kind> <name>` — a
# review lens, a skill, a check (a gate, a guard, a suite) or a policy file —
# then the one thing it names. Checked by /retro before it files the
# candidate, read by /to-tickets, which publishes no ticket from a candidate
# with an Edits: line and no Targets: line (the kit's ADR-0048 clause 9).
VOCAB_EDITS='lens skill check policy'

# runs — RUN-ID: the trace runs a /retro candidate's evidence came from,
# `Runs: <run id> …`, one to 32 ids in the shape the trace mints. No tokens.

# The line bounds: 8 lines of any one stamp key, 32 Test-tier: lines and 32
# Accept-test: lines.
VOCAB_BOUND='8'
VOCAB_BOUNDS='test-tier=32 accept-test=32'

# ---------------------------------------------------------------------------
# THE RULES. One per line: `<field>=<value> => <field>=<value>` demands the
# consequent whenever the antecedent holds; `… => <field>!=<value>` forbids
# it. The checker refuses a value a firing rule forbids, and reports a rule
# set that no combination of values can satisfy as a POLICY CONTRADICTION —
# distinct from a bad value, so you fix the file and not the ticket.
#
# The shipped rule is the trust boundary's: a body shaped like a command to
# the agent is never applied, whatever else it says.
VOCAB_RULES='command-shaped=yes => action!=apply'
