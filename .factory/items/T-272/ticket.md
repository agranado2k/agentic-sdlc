---
id: T-272
type: ticket
title: The root guard holds every command that records a ruling
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T10:01Z}
---

# T-272 · The root guard holds every command that records a ruling

## Behaviour

The root guard refuses an agent's call that runs the ruling recorder while it clears or overrides an agent-harness marker, since the ruling would then be recorded as the operator's (runtime/R149). It knows the recorder only by its two scripts' names, `ruling.sh` and `ruling.kit.sh`. Two other commands record a ruling and decide who ruled from the same markers, and the guard lets both through: the program's own `agentic-sdlc ruling`, which those scripts forward to, and `agentic-sdlc gate rule`. Since T-247 the operator's `right` is what lets a gate's report read `ready: enforce`, so a ruling forged this way could help turn a gate on. Found by T-247's review (PR 1220), and widened to the first command when this ticket was written.

- The guard refuses a call that runs either command with a marker cleared or overridden, in every form it already reads for the scripts: as the command, by a path, through a shell, and inside the `-c` of one.
- `gate check`, `gate pass` and `gate report` record no ruling and are not refused, whatever the markers.
- Run with the markers as the agent harness set them, each command works as today and records `session`.
- The refusal names the command it refused.
- `docs/specs/runtime.md`'s R149 and `docs/specs/gates.md` say what the guard now covers. It stays a tripwire: a call it cannot read is the gate `root-guard-open`'s.

This lands before any gate is set to `enforce`; the operator holds the order.

## Acceptance

- In the root guard's suite: each of the two commands, with a marker unset, with one overridden, and under an emptied environment, is refused in each form above. These go red on today's guard.
- The same commands with the markers left alone, and the three `gate` commands that rule nothing, are let through.
- The guard's existing suites, held and not, pass unchanged.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high security
Risk-confidence: high
