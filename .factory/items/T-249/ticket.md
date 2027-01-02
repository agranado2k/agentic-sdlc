---
id: T-249
type: ticket
title: The agent dispatcher gives the worker no copy of its prompt values
parent: agentic-sdlc
class: toil
stage: review
created: 2027-01-01
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T02:16Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
  - {stage: build, at: 2027-01-02T06:46Z}
  - {stage: review, at: 2027-01-02T06:56Z}
links:
  pr: "#1212"
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
---

# T-249 · The agent dispatcher gives the worker no copy of its prompt values

## Behaviour

Found by T-125's review (PR 1173). Each value handed to the dispatcher with `--set` is exported to the worker in an environment variable named `PD_*`, and so is the path, not the text, of each `--set-file`. The kit's skill dispatcher passes a review's spec text with `--set` when it is given inline. The sh tool filled the prompt from these variables; the port kept the export, and the program reads none of them. Untrusted text in an environment reaches every command the worker starts.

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
