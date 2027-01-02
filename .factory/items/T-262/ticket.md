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

The subagent-stop hook polls a transcript until it ends, and records the milliseconds waited as `data.waited_ms`. The figure is read before each nap and never after the last one, so where the host has a millisecond clock it misses that nap: a hook that napped once and then found the transcript ended can record 0. The sh hook counted the same way; its slower first look probably kept the figure above 0. Found in T-128's QA, where the trace-hook suite's check "and it really polled" failed once and passed when run again.

- A wait that ends on a final message records at least the naps it took.
- A transcript already ended at the first look still records 0.
- The wait itself, its bound and the tokens read stay as they are, and so does a wait that runs out.
- Only the program changes. The adapter hook library's copy of this wait has no caller left, and T-253 removes it.

## Acceptance

- A case in the trace-hook suite puts first on PATH a `date` that answers the same millisecond on every read. The last turn lands after the first nap, and the event's `data.waited_ms` is at least 50 ms for each nap the hook took. Today's code records one nap less.
- The trace-hook suite's existing checks and T-128's approved suite pass unchanged.

Tier: implementer
Confidence: high
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
