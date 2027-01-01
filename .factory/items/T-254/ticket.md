---
id: T-254
type: ticket
title: The landing wait keeps reading the run when the forge refuses a stuck job's re-run
parent: agentic-sdlc
class: toil
stage: ready
created: 2027-01-01
updated: 2027-01-01
deps: [T-121]
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T13:43Z}
  - {stage: ready, at: 2027-01-01T20:51Z}
approved_by: "agranado"
approved_at: 2027-01-01T20:51Z
---

# T-254 · The landing wait keeps reading the run when the forge refuses a stuck job's re-run

## Behaviour

Found at pr:#1182's landing on 2027-01-01. The forge listed a job of the base branch's run as in progress although its conclusion was already set, a success. The landing's wait read it as stuck and asked for its one re-run, and the forge refused. The wait judged that refusal a failure, and the landing exited 1. The run then completed on its own with all 94 jobs passed. A false failure stops a whole train and leaves a wrong `merge.land` in the trace.

- When the forge refuses the re-run of a stuck job, the wait does not judge at once. It reads the run and the job again, as often and as far apart as it already does after a re-run the forge accepted.
- As soon as the records close, the wait judges the run by its own conclusion, as it does for a run that was never stuck.
- If the job is still stuck after the last read, the landing stops and is judged a failure, as today. Its line says the forge refused the re-run.
- A stuck job's own conclusion alone never makes the landing a success: only the completed run's does.
- Nothing else of the wait changes: a job is re-run at most once, and a job stuck again after an accepted re-run is still a stop.

The rule lives in the landing script, which T-121 ports to the program, so it is changed once, after that port.

## Acceptance

- In the landing suite, the stubbed forge refuses the re-run of a stuck job and then reports the run completed and successful: the landing exits 0 and its `merge.land` records `workflows=success`.
- The same refusal, then a run completed as failed: the landing exits 1.
- The same refusal, and the job never leaves that state: the landing exits 1 after the last read, and names the job and the refusal.
- The existing cases for stuck jobs pass unchanged, save any that asserts an immediate failure on a refused re-run, which this ticket changes and names in its PR.

Blocked by: T-121
Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
