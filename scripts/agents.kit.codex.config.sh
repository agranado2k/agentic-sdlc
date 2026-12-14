#!/bin/sh
# agents.kit.codex.config.sh — the KIT'S OWN tier -> model mapping, for a
# session running in the CODEX agent harness. Not shipped.
#
# scripts/agents.kit.config.sh beside this file is the same document for a
# Claude Code session, and its header carries the reasoning both share: why
# the kit maps its own tiers at all, why neither file reaches a consumer
# (bootstrap.sh's KIT_ONLY deletes both), and what the four tier words mean.
# Read that one first; this file records only what differs.
#
# WHAT DIFFERS, AND WHY THERE ARE TWO FILES. A tier's value answers "which
# model, on which agent harness" — and "which agent harness" is relative to
# the session asking. The planner is a local spawn from a Codex session and a
# crossing from a Claude Code one; the reviewer is the reverse. One file with
# both answers could not say which, so there are two, and
# scripts/agents.kit.sh picks by $AGENT_HARNESS_SELF. A session that does not
# say falls back to the Claude Code policy, which is how this repo is usually
# driven.
#
# THE SHAPE IS DELIBERATELY SYMMETRIC with the other file: each policy runs
# the work it is good at locally, and crosses to the other vendor for the two
# jobs where sharing the author's blind spots is the failure — reviewing a
# diff, and writing the test that is supposed to constrain it.
#
# ---------------------------------------------------------------------------
# THESE IDS ROT. The OpenAI ids below are this harness's own and rot on its
# schedule; the `claude-code:` values rot on Anthropic's.
#
# The OpenAI half was checked on 2026-09-22 against the roster the CLI itself
# fetched for this account (`~/.codex/models_cache.json`, fetched 2026-09-21)
# — the list that `--model` will actually accept here, which is a stronger
# claim than a docs page makes. It held seven: gpt-6-astra ("most capable,
# for complex demanding work"), gpt-5.6-sol ("reliable agentic workhorse"),
# gpt-5.6-terra ("balanced agentic coding"), gpt-5.6-luna and gpt-reserve
# (both "fast and affordable agentic coding"), gpt-5.5, and codex-auto-review.
# Re-check by reading that file, or `codex exec --help` for the flag. Both halves are
# PINNED — a floating alias would make a model change with no diff and no
# decision, which is the opposite of what a recorded policy is for — except
# the reviewer and its first fallback, which follow a family by recorded
# decision (ADR-0020, ADR-0022): there the floating is the decision.
# Every Claude value here crosses to the other agent harness and so reaches a
# CLI, which takes a full id or a family word alike.
# ---------------------------------------------------------------------------

# The other agent harness, declared so `<harness>:<model>` is a crossing
# rather than a malformed id (ADR-0005), with what scripts/agent-dispatch.sh
# runs to reach it.
# VERIFIED against the installed CLI on 2026-09-22, not guessed: `-p/--print`
# is the non-interactive form, `--model <model>` takes "an alias for the
# latest model (e.g. 'fable', 'opus', or 'sonnet') or a model's full name
# (e.g. 'claude-fable-5')" — so both the PINNED ids and the reviewer's family
# words below are what it wants; the in-session spawn word the other policy
# documents is a different question, which this path never touches. Re-check with
# `claude --help` when that CLI moves.
AGENT_HARNESSES='claude-code'
AGENT_HARNESS_CLAUDE_CODE_CMD='claude -p {model_flag} < {prompt_file}'
AGENT_HARNESS_CLAUDE_CODE_MODEL_FLAG='--model {model}'

# ---------------------------------------------------------------------------
# THE VERIFIER (ADR-0044, PRD-13). Kit policy only: scripts/agents.kit.sh
# answers `reviewer cross-provider` from these, and no consumer's resolver
# reads an AGENT_KIT_ name. A model's PROVIDER is its agent harness's,
# declared here per harness; an unprefixed model runs on this file's own
# harness. The verifier is the first candidate, in order, whose provider
# differs from the diff's author's; when none is left, the reviewer tier's
# ordered walk answers with a model of another family (the walk's second
# rung, named `same-provider`). tests/agents-verifier.test.sh pins both.
# ---------------------------------------------------------------------------
AGENT_KIT_PROVIDER_CLAUDE_CODE='anthropic'
AGENT_KIT_PROVIDER_CODEX='openai'
AGENT_KIT_VERIFIER_CANDIDATES='claude-code:sonnet gpt-5.6-sol'

# ---------------------------------------------------------------------------
# 1. PLANNER — strongest reasoning available, and local here.
# ---------------------------------------------------------------------------
AGENT_TIER_PLANNER='gpt-6-astra'

# ---------------------------------------------------------------------------
# 2. IMPLEMENTER — the builder; best cost/capability for real coding work in
#    this session, so also local.
# ---------------------------------------------------------------------------
AGENT_TIER_IMPLEMENTER='gpt-5.6-sol'

# ---------------------------------------------------------------------------
# 3. MECHANICAL — cheapest capable model; the suite is the oracle, and
#    capability past "can follow the pattern" buys nothing. Local: a codemod
#    is not worth the latency of a crossing.
#
#    gpt-5.6-luna over gpt-reserve, which the roster describes identically
#    ("fast and affordable agentic coding"): luna is the one this account has
#    actually run, so it is the choice with evidence behind it rather than a
#    coin toss between two descriptions.
# ---------------------------------------------------------------------------
AGENT_TIER_MECHANICAL='gpt-5.6-luna'

# ---------------------------------------------------------------------------
# 4. REVIEWER — a DIFFERENT VENDOR, not merely a different model, for the
#    reason the other policy states in full: a reviewer that shares the
#    author's training shares the author's blind spots.
#
#    WHICH CLAUDE MODEL: THE SONNET FAMILY, as in the other policy (ADR-0022,
#    which extends ADR-0020 to this policy, #691). The operator's ruling — "always use
#    the Sonnet family to review" — names the review, not the session it is
#    asked from, so this policy follows it rather than keeping the pinned
#    Fable id it held until then. The bare family word is what the crossing
#    CLI's `--model` takes (verified above: "an alias for the latest model"),
#    so a new Sonnet reaches review here with no re-pin, as it does there.
#
#    The ordered fallback is the other policy's too: EMPTY, by the
#    operator's ruling of 2026-10-10 (ADR-0020's amendment, #724) — reviews
#    run on the Sonnet family only, with no Opus fallback. It was
#    `claude-code:opus claude-code:claude-fable-5-1`. A caller that saw
#    Sonnet refuse names `sonnet` in AGENT_UNREACHABLE_MODELS and is handed
#    nothing: the review waits, never an Opus or Fable one.
#    No `self-implemented` mapping, for ADR-0020's reason: it would name the
#    plain tier's word again, and a Codex session cannot have written the
#    diff on a Claude model anyway — ADR-0007's refusal, in
#    scripts/agents.lib.sh, is the net if a session ever names one. Name a
#    session in this file's words (`sonnet`, `opus`) — ADR-0022 clause 4.
# ---------------------------------------------------------------------------
AGENT_TIER_REVIEWER='claude-code:sonnet'
AGENT_TIER_REVIEWER_FALLBACK=''

# ---------------------------------------------------------------------------
# THE USAGE WINDOW (ADR-0029, #776). The operator's working rule since PRD
# #742's wave, where the vendor's usage window stopped every parallel
# session at once five times: at most three review-bearing sessions ran
# together, each review on one reviewer. /to-tickets' hand-off holds its
# session cap to it through `sh scripts/agents.kit.sh --session-cap <n>`.
# ADR-0052 (2026-12-11) raised it to six, with shared-layer releases batched
# per wave so the frontier is that wide.
# ---------------------------------------------------------------------------
AGENT_WINDOW_SESSIONS='6'

# ---------------------------------------------------------------------------
# OPTIONAL SECOND AXIS: TASK DOMAIN — same rules as the other policy. The
# vocabulary is open and local; an unmapped domain falls back to its tier
# silently and correctly.
# ---------------------------------------------------------------------------

# The tester. A domain rather than a fifth tier because the tier vocabulary is
# closed. It crosses for the same reason the reviewer does: the model that
# wrote the code is the worst reader of whether its test constrains anything.
AGENT_TIER_IMPLEMENTER_TESTS='claude-code:claude-opus-5-5'

# No AGENT_TIER_IMPLEMENTER_CONTENT here. The kit's prose is written from the
# Claude Code session, where that domain is mapped; a Codex session that ends
# up writing an article falls back to its implementer, which is the honest
# answer rather than a value copied across to look symmetric.
#
# No AGENT_TIER_IMPLEMENTER_CODE, for the reason the other file gives: the
# plain tier already resolves code work, and repeating the value under a
# domain name records a non-decision.
#
# The review replay's judge (ADR-0055, reversing ADR-0010 clause 6 for that
# one caller): the other file gives the reasons. It is the same judge as the
# Claude Code session's, crossing, so a `judge --check` recorded from one
# session holds in the other: the check is bound to the model it ran on.
AGENT_TIER_MECHANICAL_JUDGE='claude-code:claude-sonnet-5-5'
