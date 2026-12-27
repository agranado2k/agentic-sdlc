---
id: T-213
type: ticket
title: A program built from a tag carries the release history it migrates from
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-15
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-15T22:44Z}
  - {stage: ready, at: 2026-12-20T16:13Z}
  - {stage: build, at: 2026-12-26T21:09Z}
  - {stage: review, at: 2026-12-26T21:18Z}
  - {stage: qa, at: 2026-12-27T14:47Z}
  - {stage: done, at: 2026-12-27T14:47Z}
approved_by: "agranado"
approved_at: 2026-12-20T16:13Z
links:
  pr: "#1138"
review:
  outcome: approved
  commit: "d2aaac4c0f55abbedf8ddab300b978834c28e1e8"
  by: "agranado"
  at: 2026-12-27T14:47Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-27T14:47Z
---

# T-213 · A program built from a tag carries the release history it migrates from

## Behaviour

A program built with `cargo install --git … --tag` checks out that one tag and no other, so the build carries only its own release's shared layer, and `agentic-sdlc update` can migrate a project only from that release. Where the build requires the history, it fails instead.

The ticket weighs three answers and records the one it picks, with the reason, in a decision record:

- the build fetches the release tags it needs;
- the install docs state the limit, and the program says it when asked to migrate from a release it does not carry;
- the build or the program refuses with a clear message naming the missing history.

- WHEN a program is built from a tag alone, it either carries the history it migrates from or says plainly that it does not.

## Acceptance

- A suite builds from a checkout holding one tag and drives the chosen behaviour red, then green.
- A decision record names the chosen answer and why the other two were not taken, and the decision index lists it.
- The program's other suites pass unchanged.

Tier: planner
Confidence: low
Class: toil
Label: none
Risk: high unclear
Risk-confidence: low
