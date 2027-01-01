---
id: T-242
type: ticket
title: The commit gate reads an empty message as git does
parent: agentic-sdlc
class: toil
stage: proposed
created: 2026-12-31
updated: 2026-12-31
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-31T23:28Z}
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
