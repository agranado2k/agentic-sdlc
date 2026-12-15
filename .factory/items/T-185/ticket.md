---
id: T-185
type: ticket
title: Shared-layer tickets land unreleased with a fragment, and a release folds every fragment
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-11
updated: 2026-12-15
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-11T23:30Z}
  - {stage: ready, at: 2026-12-15T19:44Z}
  - {stage: build, at: 2026-12-15T21:58Z}
  - {stage: review, at: 2026-12-15T21:58Z}
  - {stage: qa, at: 2026-12-15T21:58Z}
  - {stage: done, at: 2026-12-15T21:58Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:44Z
links:
  pr: "#1087"
review:
  outcome: approved
  commit: "119bb73109592daae39cadd05244a695f00e29b1"
  by: "agranado"
  at: 2026-12-15T21:58Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-15T21:58Z
---

# T-185 · Shared-layer tickets land unreleased with a fragment, and a release folds every fragment

## Behaviour

ADR-0053 (operator, 2026-12-11) batches shared-layer releases per wave. None of it is true until this ticket lands, and every ticket of a batched wave depends on it, directly or through another. Until it lands, ADR-0033's chain holds.

- A **fragment** is one file, `.unreleased/<ticket id>.md` (a branch slug where there is no ticket), carrying one `Moves: <path>` line per `VERSION`-listed path its pull request moves, `Non-manifest: <item>` lines, and prose saying what moved and how a consumer takes it. `.unreleased/` is kit-only: bootstrap strips it, and the self-host suite holds that.
- The landing script (ADR-0025 clause 4, amended by ADR-0053 clause 2) accepts a pull request that moves listed paths with no bump when every moved listed path is on a `Moves:` line of a fragment the pull request's own diff adds or changes, read with git at the head. A moved listed path no such fragment names is refused as today, naming each unnamed path; an unreadable fragment, or a `Moves:` line naming a path that is not listed, refuses the same way. No override flag.
- The landing script refuses a pull request that bumps `shared-layer:` while its head still holds any fragment under `.unreleased/` (ADR-0053 clause 3), naming each fragment left.
- `tests/self-host.test.sh` F3 leg (ii) reports a listed file that drifts from the declared version's tag as `unreleased: <path> (<fragment>)`, not red, when a fragment in the tree names it; drift no fragment names stays red and `release-bound:`.
- The root manual's hard rule 3 and `/to-tickets` rule 16 are rewritten as ADR-0053 clauses 7 and 8 word them; `/to-tickets` step 5's hand-off keeps ADR-0033 clause 3 for release tickets only; every skill line that tells a shared-layer ticket to bump in its own pull request (`/implement`, `/pr-iterate`'s release-bound handling, `/merge-train`) is brought to the fragment form.
- The glossary gains **fragment** and **release ticket**.
- This ticket writes its own fragment, `.unreleased/T-185.md`, with a `Non-manifest:` line for the `/to-tickets` rule change (a shipped skill), so the next release carries it.

## Acceptance

- `tests/land.test.sh` section 16 drives each case red, then green, against its stub forge and git: a move with no fragment refused; a fragment naming every moved path accepted; a fragment naming some refused, naming the rest; an unreadable fragment refused; a `Moves:` line naming an unlisted path refused; a bump with a fragment left refused; a bump with none accepted.
- `tests/self-host.test.sh` drives F3 (ii) red on drift no fragment names and reports `unreleased:` for drift one names; it holds `.unreleased/` stripped from a bootstrapped project.
- `tests/spec-skills.test.sh`'s "The release frontier" banner holds the new rule 16 and fails on the old wording.
- The docs gate passes.

Covers: none (prefactor)
Tier: implementer
Confidence: medium
Label: none
Risk: high invisible
Risk-confidence: medium
