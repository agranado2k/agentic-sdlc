---
id: T-261
type: ticket
title: The skill dispatcher's leftover duplicates go
parent: agentic-sdlc
class: toil
stage: review
created: 2027-01-01
updated: 2027-01-02
deps: []
links:
  pr: "#1206"
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T19:21Z}
  - {stage: ready, at: 2027-01-01T20:51Z}
  - {stage: build, at: 2027-01-02T04:02Z}
  - {stage: review, at: 2027-01-02T04:21Z}
approved_by: "agranado"
approved_at: 2027-01-01T20:51Z
---

# T-261 · The skill dispatcher's leftover duplicates go

## Behaviour

Left by T-124's review and verifier, which found each and blocked on none. No behaviour changes.

- The checks of a contract's markers are written twice in the program, in the skill dispatcher and in the agent dispatcher. They become one, each dispatcher keeping its own message prefix.
- The opening words of a ticket's oracle line are declared twice in the cascade. They become one.
- The dispatcher's forward lists in its header the cascade and verifier flags it lost in the port.

## Acceptance

- The dispatchers' suites, the cascade's and the port's approved one pass unchanged.
- Each of the two refusals, a bad marker name and a marker set twice, and the oracle line's opening words are declared once in the program's sources outside its tests.
- The header of `scripts/skill-dispatch.kit.sh` names every cascade and verifier flag the program takes.

Tier: implementer
Confidence: high
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: high
