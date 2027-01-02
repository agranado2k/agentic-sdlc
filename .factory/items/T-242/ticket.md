---
id: T-242
type: ticket
title: The commit gate reads an empty message as git does
parent: agentic-sdlc
class: toil
stage: review
created: 2026-12-31
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-31T23:28Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
  - {stage: build, at: 2027-01-02T05:56Z}
  - {stage: review, at: 2027-01-02T06:03Z}
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
links:
  pr: "#1211"
---

# T-242 · The commit gate reads an empty message as git does

## Behaviour

T-134's review found the gate's empty-message test differs from git's for `git commit -s` and for `--cleanup=verbatim`. It is harmless in `observe`; in `enforce` it could refuse or record a commit git judges differently.

- The gate treats a message as empty exactly when git does, for both cases.

## Acceptance

- The commit gate's edge suite holds both cases, with and without a trailer.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
