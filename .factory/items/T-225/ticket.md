---
id: T-225
type: ticket
title: The update notes printer strips every Unicode format character
parent: agentic-sdlc
class: toil
stage: proposed
created: 2026-12-26
updated: 2026-12-26
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
---

# T-225 · The update notes printer strips every Unicode format character

## Behaviour

The update notes printer strips a fixed list of invisible characters (zero-width, bidi, tag block), but other Unicode format characters still print: the soft hyphen, the combining grapheme joiner, the Mongolian vowel separator, the deprecated format controls and the variation selectors. Found by the security lens on T-198.

- The printer drops every character of Unicode general category Cf, plus the variation selectors, and prints every other character as today.

## Acceptance

- A unit test feeds one character of each named class and its neighbours just outside, and only the Cf and selector characters are dropped.
- The update suite passes unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high security
Risk-confidence: medium
