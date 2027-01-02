---
id: T-267
type: ticket
title: A retried landing records the notice and the tag it finds
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T04:25Z}
---

# T-267 · A retried landing records the notice and the tag it finds

## Behaviour

Since T-143 a landing run again in the same run finishes a merge its first attempt made. When the trace already holds that landing, the retry records nothing. So where the first attempt recorded the landing with its red-base notice unfiled, or its release's tag unpushed, and the retry then files the notice or pushes the tag, the trace keeps saying neither happened. PRD-21 asks that a reused or finished result be recorded once. Found by T-143's verifier.

- A retry that files or finds the notice, or pushes the tag, that the recorded landing lacks records it once, in an event of its own that names the landing. The landing's own event is never rewritten and never written twice.
- A further retry records nothing more.
- A retry that finds nothing new records nothing, as today.

## Acceptance

- In the landing script's edges suite, a first attempt whose notice the forge refused, and one whose tag push failed, are each run again: the trace holds one landing and one follow-up naming the notice's number or the tag. A third attempt adds nothing. Both cases go red on today's program.
- T-143's approved suite passes unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
