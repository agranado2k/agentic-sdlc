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

- `trace emit` refuses a `ruling` or a `gate.ruling` when any `data.by` it is given is `operator` and it runs under an agent-harness marker: nothing is written, exit 2, and the line names the recorder to use instead, `scripts/ruling.sh` or `agentic-sdlc gate rule`. A dry run is refused the same way. The markers are the list the ruling recorder reads, not a second one.
- The same event with `data.by=session`, a `ruling` with `data.by=default`, and a `gate.ruling` with no `data.by` are taken as today. So is the operator's from a shell with no marker. A `feedback` with `data.by=operator` is no ruling and is taken as today: `/pr-iterate` and `/merge-train` write it from a session.
- The ruling recorder and `gate rule` record as they do today, in both kinds of session.
- The root guard refuses `trace emit` of either kind while the call clears or overrides a marker, as T-272 has it refuse the commands that rule, and in the same forms: through `scripts/trace.sh`, through `scripts/trace.kit.sh`, and as the program's own `agentic-sdlc trace emit`. `kind=` is found wherever it stands among the arguments.
- `docs/specs/gates.md` and `docs/specs/runtime.md` say so, R140 and R149 included. It stays a tripwire: a process that can write the trace's files can still write a line into them, and the specs say that too.

Out of scope: a `ruling` with `data.by=default`. The recorder's `--defaults` writes it from an agent's session by design, so the markers cannot tell a forged one, though the risk rule counts it as it counts the operator's `keep`.

This lands before any gate is set to `enforce`; the operator holds the order.

## Acceptance

- In the trace's suite: under a marker, each of the two kinds with `data.by=operator` is refused, with and without `--dry-run`, and so is a `gate.ruling` given `data.by` twice with `operator` in either place. The line names that kind's recorder and the trace is unchanged. It goes red on today's program.
- The same calls with no marker, with `data.by=session`, a `ruling` with `data.by=default`, a `gate.ruling` with no `data.by`, and a `feedback` with `data.by=operator` under a marker are recorded.
- In the root guard's suite: `trace emit` of either kind, through each of the three commands and in each form T-272 holds, is refused with a marker cleared, with one overridden and under an emptied environment, and the refusal names it. It goes red on today's guard. With the markers left alone the guard lets the same call through, and it lets `trace emit` of any other kind through with a marker cleared.
- `tests/trace.test.sh` emits the operator's ruling today without clearing the markers, in its outcome-table cases and its `ruling` cases, so it would go red in an agent's session and stay green in CI. Those cases run with the markers cleared, as `t_as_human` clears them, their assertions unchanged, and the suite passes with a marker set and with none.
- The existing cases of every other suite pass unchanged, with a marker set and with none.

Blocked by: T-272
Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high security
Risk-confidence: high
