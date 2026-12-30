---
id: T-225
type: ticket
title: The update notes printer strips every Unicode format character
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-26
updated: 2026-12-30
deps: [T-198]
priority: 3
stages:
  - {stage: proposed, at: 2026-12-26T21:34Z}
  - {stage: ready, at: 2026-12-27T14:47Z}
  - {stage: build, at: 2026-12-27T16:06Z}
  - {stage: review, at: 2026-12-27T16:09Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
approved_by: "agranado"
approved_at: 2026-12-27T14:47Z
links:
  pr: "#1151"
review:
  outcome: approved
  commit: "9d6e56184f496317639f4bb80180756434e480ad"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-225 · The update notes printer strips every Unicode format character

## Behaviour

Once T-198 lands, the update notes printer strips a fixed list of invisible characters (controls, bidi marks, line separators, and T-198's zero-width and tag-block ranges), but other Unicode format characters still print: the soft hyphen, the combining grapheme joiner, the Mongolian vowel separator, the deprecated format controls and the variation selectors. Found by the security lens on T-198.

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
