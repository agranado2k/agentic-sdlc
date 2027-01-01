---
id: T-249
type: ticket
title: The agent dispatcher gives the worker no copy of its prompt values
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

# T-249 · The agent dispatcher gives the worker no copy of its prompt values

## Behaviour

Found by T-125's review (PR 1173). Each value handed to the dispatcher with `--set` is exported to the worker as an environment variable named `PD_*`, ticket text included. The program reads none of them; the sh tool did the same and the port kept it. Untrusted text in an environment reaches every command the worker starts.

- The worker's environment holds no `PD_*` variable, whatever `--set` and `--set-file` were given.
- The prompt the worker receives does not change.

## Acceptance

- `tests/agent-dispatch.test.sh` holds a worker's environment to no `PD_*` variable and its prompt to the same text.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high security
Risk-confidence: medium
