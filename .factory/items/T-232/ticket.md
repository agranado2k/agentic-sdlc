---
id: T-232
type: ticket
title: The manual layer uses no banned word
parent: agentic-sdlc
class: toil
stage: proposed
created: 2026-12-27
updated: 2026-12-27
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-27T15:11Z}
---

# T-232 · The manual layer uses no banned word

## Behaviour

The docs gate reports banned-word advisories in the manual layer: 'install' twice in the root manual's quick reference and bare 'harness' twice in the housekeeping checklist. Found by housekeeping on 2026-12-27.

- Each sentence is rephrased with the glossary's word, or the glossary gains an Except span for a phrase that is a legitimate sense, such as the program's install line.

## Acceptance

- the oracle: `out=$(sh scripts/check.sh 2>&1) && ! printf '%s\n' "$out" | grep -qE 'AGENTS\.md \[banned-word\]|CHECKLIST\.md \[banned-word\]'` (the banned-words hits are advisories, so the gate's exit alone stays 0)
- The gate prints no banned-words advisory for the manual layer.

Tier: mechanical
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
