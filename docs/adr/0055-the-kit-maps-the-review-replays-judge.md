# ADR-0055: The kit maps the review replay's judge, pinned, in its own tier policy

- **Status**: Accepted
- **Date**: 2026-12-14
- **Deciders**: the operator (factory ticket T-103, PRD-16: "the kit's tier policy maps the judge", and the decision of 2026-12-14 that this reversal is its own record); written by the implementer session for T-103; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: supersedes ADR-0010 clause 6 for one caller, the review replay's judge: the kit-only policies map `AGENT_TIER_MECHANICAL_JUDGE` instead of declining it; ADR-0010's other clauses stand, and the shipped `scripts/agents.config.sh` still assigns nothing
- **Superseded by**: —

## Context and problem statement

ADR-0010 named the `judge` task domain on the `mechanical` tier and, in
clause 6, had both kit-only tier policies decline it: a comment naming
`AGENT_TIER_MECHANICAL_JUDGE`, saying the kit names no model, and no
assignment. Nothing in the kit spawned a judge, so the decline cost nothing.

PRD-16's review replay is the first caller. Its `report` step needs a judge
that decides whether a reviewer's finding names the defect a past fix
repaired — one candidate verified against one answer key, the
rank-or-verify shape. PRD-16 makes the judge's matches count only after
`replay.kit.sh judge --check` agrees with the operator's own labels on at
least 90% of them, and only while the judge's prompt and model are the ones
that check ran on (R14 to R16). That check has to record a model. With the
domain unmapped, `mechanical judge` falls back to the mechanical tier's
`sonnet`, a family word: the model behind it moves with no change to the
recorded string, so a check would keep reading valid on a model nobody
checked.

## Decision drivers

- PRD-16 R16: a judge whose model differs from the last passing check reads
  `unchecked`. That holds only if the recorded model names one model.
- ADR-0010 clause 4: a decider is never handed a verification. The replay's
  judge is a verification, so its mapping must say it answers that shape.
- ADR-0003: the kit names a model only to itself. The shipped policy stays
  empty.
- One judge for both sessions: the kit is driven from Claude Code and from
  Codex, and a check recorded from one should hold in the other.

## Considered options

1. **Map `AGENT_TIER_MECHANICAL_JUDGE` in both kit-only policies to one
   pinned Sonnet id, the Codex twin crossing to it** *(chosen)*.
2. **Keep the decline; the replay resolves `mechanical judge` to the
   mechanical tier** — rejected: the tier follows the Sonnet family by word
   (ADR-0018), so the check's recorded model could not tell a moved model
   from the checked one, which is R16's whole point.
3. **A replay-only variable outside the tier policy** — rejected: a second
   place a model is named, read by nothing else, beside a domain ADR-0010
   already reserved for exactly this.
4. **A family word for the judge** — rejected for the reason under option 2.

## Decision outcome

Chosen: **option 1**.

1. `scripts/agents.kit.config.sh` maps `AGENT_TIER_MECHANICAL_JUDGE` to a
   pinned Sonnet id; `scripts/agents.kit.codex.config.sh` maps the same
   model, crossing to the Claude Code agent harness. The comment above each
   assignment names this record, and the Claude Code policy's says the judge
   answers the rank-or-verify shape.
2. The only caller is the review replay (`scripts/replay.kit.sh judge`). It
   hands the judge one finding and one answer key per spawn as state, files
   in a directory the question names, never spliced into the question (R17).
   Its question is the kit file `scripts/replay-judge.kit.md`, and the
   question's hash and the judge's `<harness>:<model>` are recorded with
   every check.
3. Any other caller that wants a typed judge still faces ADR-0010 as
   written: say which shape it needs, and never hand a decider a
   verification. The replay's mapping is not a general one.
4. The shipped `scripts/agents.config.sh` assigns nothing, as before.

## Consequences

- **Good**: a judge check is bound to one model and one question, so a
  changed model or reworded prompt reads `unchecked` until checked again; a
  check from either session holds in the other.
- **Bad / trade-off**: a pinned id rots — when that Sonnet is retired, the
  mapping must move, and every check before it reads `unchecked` until the
  operator re-runs `judge --check`. That is the intended cost of binding.
- **Neutral**: every other `mechanical judge` resolution in this repo now
  answers the pinned id, but nothing else spawns one.
- **Honest limitation**: the resolver still cannot tell a decider from a
  ranker. The model mapped is a general model asked a typed question, not a
  purpose-built ranker; the label check is what earns its matches, not the
  shape's name.

## More information

- Implemented in: factory T-103 (PRD-16, R14 to R17), which adds
  `judge --label`, `judge --check` and `judge --status` to
  `scripts/replay.kit.sh`, held by `tests/replay-judge.test.sh`; the
  mapping is held by `tests/agents-tiers.test.sh`.
- Related: ADR-0010 (the judge domain), ADR-0003 (the kit-only mapping),
  ADR-0018 (the mechanical tier follows the Sonnet family by word),
  `docs/specs/replay.md`.
