---
id: T-262
type: ticket
title: The subagent stop records the wait it really took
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

# T-262 · The subagent stop records the wait it really took

## Behaviour

The subagent-stop hook polls a transcript until it ends, and records the milliseconds waited as `data.waited_ms`. The figure is read before each nap and never after the last one, so it misses that nap: a hook that napped once and then found the transcript ended can record 0. The sh hook counted the same way, but was slow enough that the figure was never 0. Found in T-128's QA, where the trace-hook suite's check "and it really polled" failed once and passed when run again.

- A wait that ends on a final message records at least the naps it took.
- The wait itself, its bound and the tokens read stay as they are, and so does a wait that runs out.

## Acceptance

- A unit test, with a clock that answers the same millisecond on every read, takes one nap and sees a wait of at least that nap. It fails on today's code.
- The trace-hook suite and T-128's approved suite pass unchanged.

Tier: implementer
Confidence: high
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: high
