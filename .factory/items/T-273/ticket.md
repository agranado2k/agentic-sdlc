---
id: T-273
type: ticket
title: An agent cannot write the operator's ruling straight into the trace
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: [T-272]
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T10:48Z}
---

# T-273 · An agent cannot write the operator's ruling straight into the trace

## Behaviour

A ruling says who made it in `data.by`. The ruling recorder and `gate rule` decide that word from the agent-harness markers and take it from no argument. `trace emit`, the trace's general writer, takes any field its caller gives. So `trace emit kind=gate.ruling … data.by=operator`, or the same with `kind=ruling`, records the operator's ruling from an agent's session with no marker cleared, and neither the trace nor the root guard objects. Since T-247 the operator's `right` is what lets a gate's report read `ready: enforce`. Found by the review of T-272 (PR 1222), which leaves this case out.

- `trace emit` refuses a `ruling` or a `gate.ruling` whose `data.by` is `operator` when it runs under an agent-harness marker: nothing is written, exit 2, and the line names the recorder to use instead. The markers are the list the ruling recorder reads, not a second one.
- The same event with `data.by=session`, and a `gate.ruling` with no `data.by`, are taken as today. So is the operator's from a shell with no marker.
- The ruling recorder and `gate rule` record as they do today, in both kinds of session.
- The root guard refuses `trace emit` of either kind while the call clears or overrides a marker, as T-272 has it refuse the commands that rule.
- `docs/specs/gates.md` and `docs/specs/runtime.md` say so. It stays a tripwire: a process that can write the trace's files can still write a line into them, and the specs say that too.

This lands before any gate is set to `enforce`; the operator holds the order.

## Acceptance

- In the trace's suite: under a marker, each of the two kinds with `data.by=operator` is refused and the trace is unchanged. It goes red on today's program.
- The same calls with no marker, with `data.by=session`, and a `gate.ruling` with no `data.by` are recorded.
- In the root guard's suite: `trace emit` of either kind with a marker cleared is refused, and of any other kind is let through.
- The existing suites that emit a ruling pass unchanged, held ones included.

Blocked by: T-272
Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high security
Risk-confidence: high
