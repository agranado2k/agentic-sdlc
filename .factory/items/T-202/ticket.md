---
id: T-202
type: ticket
title: The macOS CI jobs do not block the train on a runner shortage
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-14
updated: 2026-12-15
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-14T20:09Z}
  - {stage: ready, at: 2026-12-15T19:45Z}
  - {stage: build, at: 2026-12-15T20:19Z}
  - {stage: review, at: 2026-12-15T20:19Z}
  - {stage: qa, at: 2026-12-15T21:58Z}
  - {stage: done, at: 2026-12-15T21:58Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:45Z
links:
  pr: "#1086"
review:
  outcome: approved
  commit: "2a8bb4738e47ed678c2f5f45f5b1efd6043e9192"
  by: "agranado"
  at: 2026-12-15T21:58Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-15T21:58Z
---

# T-202 · The macOS CI jobs do not block the train on a runner shortage

## Behaviour

The kit CI's shell-parse job runs on a macOS runner, because only macOS carries bash 3.2 and dash together. On 2026-12-14 it was cancelled with no runner assigned five times. Each cancellation turned main red and stopped the merge train, though no shell file had failed to parse. The release workflow's macOS builds were already merged into one job (#1077), so this ticket covers the kit CI job.

The ticket weighs three answers and records the one it picks, with the reason, in a decision record:

- a longer queue allowance for the job, so a short shortage waits instead of cancelling;
- running the job only on main and on PRs that change a shell file;
- the landing script reading a job cancelled with no runner as neutral, while still refusing a job that ran and failed or was cancelled after it started.

- WHEN the chosen answer is in place, a macOS job cancelled with no runner does not by itself stop a landing or the train.
- A shell file that fails to parse under bash 3.2 or dash still turns the job, and the landing, red.

## Acceptance

- A suite drives the chosen rule red, then green: a cancelled-with-no-runner job does not stop the landing; a job that ran and failed still does.
- A decision record names the chosen answer and why the other two were not taken, and the decision index lists it.
- The shell-parse suite and the landing script's suites pass unchanged.

Tier: implementer
Confidence: low
Label: none
Risk: high invisible
Risk-confidence: medium
