---
id: T-250
type: ticket
title: The trace suite checks the outcome words the agent dispatcher's program writes
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-01
updated: 2027-01-01
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T02:16Z}
---

# T-250 · The trace suite checks the outcome words the agent dispatcher's program writes

## Behaviour

Found after T-125 landed (PR 1173). The trace suite checks that every outcome word a tool records is one the trace knows, by reading the tool's source. For the agent dispatcher it still reads the sh file, which is now a forward: the only outcome words in it are in its comments, so a wrong word in the program would pass that check. Today a unit test of the program holds its `spawn` and `spawn.end` words to the trace's own list, and the dispatcher's suite sees the words in the cases it runs; no unit test holds the `run.end` words.

- The trace suite's outcome-word check covers the words the dispatcher's program records.
- The comment lines kept in the forward only for that check are removed. The forward, `scripts/agent-dispatch.sh`, is a shared-layer file, so the change lands with a fragment under `.unreleased/`.

## Acceptance

- `tests/trace.test.sh` goes red on an unknown outcome word written by the dispatcher's program, and green without one.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
