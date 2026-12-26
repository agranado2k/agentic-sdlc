---
id: T-205
type: ticket
title: Suites that copy the checkout leave out ignored build output
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-15
updated: 2026-12-26
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T22:41Z}
  - {stage: ready, at: 2026-12-20T16:13Z}
  - {stage: build, at: 2026-12-21T02:08Z}
  - {stage: review, at: 2026-12-21T02:15Z}
  - {stage: qa, at: 2026-12-26T17:31Z}
  - {stage: done, at: 2026-12-26T17:31Z}
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
links:
  pr: "#1115"
review:
  outcome: approved
  commit: "83f9b758b3888be3ffaff308731da867f5c9ef09"
  by: "agranado"
  at: 2026-12-26T17:31Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-26T17:31Z
---

# T-205 · Suites that copy the checkout leave out ignored build output

## Behaviour

Several suites still copy the whole checkout, an untracked cargo build directory included: kit-demo, manifest, guards-demo, adapters-demo, ai-review-template, docs-gate-advisory, adopt-demo and mutation-kit. The copy is slow and can carry stale build output into a fixture. T-195 moved dogfood-optin to the shared kit-tree helper; this ticket applies the same pattern to the rest.

- Each named suite builds its fixture with the shared kit-tree helper, which leaves out ignored build output.
- Every assertion in each suite is unchanged.

## Acceptance

- Oracle: `sh tests/kit-demo.sh && sh tests/manifest.test.sh && sh tests/guards-demo.sh && sh tests/adapters-demo.sh && sh tests/ai-review-template.test.sh && sh tests/docs-gate-advisory.test.sh && sh tests/adopt-demo.sh && sh tests/mutation-kit.test.sh` exits 0.
- No named suite copies the whole checkout.

Tier: mechanical
Confidence: high
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: high
