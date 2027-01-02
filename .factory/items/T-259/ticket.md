---
id: T-259
type: ticket
title: The root guard's gate no longer reads the whole trace on every call
parent: agentic-sdlc
class: toil
stage: done
created: 2027-01-01
updated: 2027-01-02
deps: []
links:
  pr: "#1203"
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T19:21Z}
  - {stage: ready, at: 2027-01-01T20:51Z}
  - {stage: build, at: 2027-01-02T02:19Z}
  - {stage: review, at: 2027-01-02T02:41Z}
  - {stage: qa, at: 2027-01-02T04:00Z}
  - {stage: done, at: 2027-01-02T04:00Z}
approved_by: "agranado"
approved_at: 2027-01-01T20:51Z
review:
  outcome: approved
  commit: "659fceaf318accc687fe04486e69d3d9fdcc164b"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1203)"
  at: 2027-01-02T04:00Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1203 landed, QA suites green on main"
  at: 2027-01-02T04:00Z
---

# T-259 · The root guard's gate no longer reads the whole trace on every call

## Behaviour

T-139 gave the root guard a gate, `root-guard-open`, for the calls it cannot judge. The guard runs before every edit and every shell command. In `observe` and `enforce` a call it can judge ends a run of blocks, and to learn whether there is one the guard reads every event file of the trace.

Measured at pr:#1188 on the operator's machine, 40 calls a row, with 37 MB of trace: 14 ms at the median before T-139, 36 ms with the gate `off`, 130 ms in `observe`, and 40 ms in `observe` on an empty trace. So about 90 ms of each call is the read, and it grows with the trace.

- In `observe` and `enforce`, a call the guard can judge costs the same however long the trace is.
- The gate's verdicts, events, escape count and statuses stay as they are, and the commit gate's with them, whose blocks the same code counts.
- A count that cannot be read never turns into an escape.

## Acceptance

- The approved suites of the root guard's gate and of the gate escape pass unchanged.
- A unit test of the program counts the event files a judged call opens, in `observe` and in `enforce`: as many over a trace of several event files, holding an earlier run of the gate's blocks that a pass has ended, as over an empty one. It counts reads, not milliseconds, so a loaded machine cannot turn it red.
- The pull request reports the median time of 20 calls over an empty trace and over one of at least 30 MB.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: medium
