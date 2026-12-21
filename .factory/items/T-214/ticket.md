---
id: T-214
type: ticket
title: The check-table pin splice keeps the whole test name
parent: agentic-sdlc
class: toil
stage: review
created: 2026-12-15
updated: 2026-12-21
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T22:44Z}
  - {stage: ready, at: 2026-12-20T16:13Z}
  - {stage: build, at: 2026-12-21T02:08Z}
  - {stage: review, at: 2026-12-21T02:17Z}
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
links:
  pr: "#1116"
---

# T-214 · The check-table pin splice keeps the whole test name

## Behaviour

`/pr-iterate` rewrites the check table's pins to the PR's new head after a push. The splice keeps only a pin's third word, so an `Accept-test:` name that holds a space is cut short and the row no longer names its test. Seen on #1096.

- WHEN a pin's test name holds spaces, the rewritten row keeps the whole name.
- Every other column of the row is rewritten as today.

## Acceptance

- A suite drives a pin whose test name holds a space red, then green: the rewritten row carries the whole name.
- This moves a shipped skill, so it ships with the wave's release: a fragment naming what it moved.

Tier: implementer
Confidence: high
Class: toil
Label: ready-for-agent
Risk: high shared-layer
Risk-confidence: high
