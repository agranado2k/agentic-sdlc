---
id: T-263
type: ticket
title: The list of files the program is built from is written once
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T00:50Z}
---

# T-263 · The list of files the program is built from is written once

## Behaviour

The low-risk lane holds with `drift` when the installed program was not built from the base branch's sources. The build writes down the list of files that make the program, and the lane asks git for the same list at the base. Each spells the paths for itself, and no test compares the two: the landing suite holds the build's list to a third copy of its own. Found in T-121's review.

They agree today. A path added to one alone would hold every lane landing with `drift` once the repository holds a file there.

- The paths are declared once, and the build and the lane both read that declaration.
- What the lane holds on does not change.
- The landing suite keeps its own copy, as the independent check.

## Acceptance

- Across `build.rs` and the program's sources, tests left out, `rust-toolchain.toml` is spelled once. Today it is spelled twice.
- A unit test commits a file under each declared path and a near-miss beside each, such as `build.rs.bak`. The build's choice and the lane's listing at that commit name the same files, and no near-miss.
- The landing script's suite and T-121's approved one pass unchanged.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
