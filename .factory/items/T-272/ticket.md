---
id: T-272
type: ticket
title: The root guard holds every command that reads who ruled from the markers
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

# T-272 · The root guard holds every command that reads who ruled from the markers

## Behaviour

The root guard refuses an agent's call that runs the ruling recorder while it clears or overrides an agent-harness marker, since the ruling would then be recorded as the operator's (runtime/R149). It knows the recorder only by its two scripts' names, `ruling.sh` and `ruling.kit.sh`. Two other commands record a ruling and decide who ruled from the same markers, and the guard lets both through: the program's own `agentic-sdlc ruling`, which those scripts forward to and which also runs when typed with `AGENTIC_SDLC_SCRIPT` naming one of them, and `agentic-sdlc gate rule`. Since T-247 the operator's `right` is what lets a gate's report read `ready: enforce`, so a ruling forged this way could help turn a gate on. Found by T-247's review (PR 1220), and widened to the first command when this ticket was written.

- The guard refuses a call that runs either command with a marker cleared or overridden, in the forms it already reads for the scripts that a program can take: as the command, by a path, and inside a shell's `-c`. It refuses `agentic-sdlc ruling` whether or not the call sets `AGENTIC_SDLC_SCRIPT`, which may be set already.
- `gate check`, `gate pass` and `gate report` record no ruling and are not refused, whatever the markers.
- Run with the markers as the agent harness set them, each command works as today and records `session`.
- The refusal names the command it refused.
- `docs/specs/runtime.md`'s R149, `docs/specs/gates.md` and the adapter README's section on the recorder's marker say what the guard now covers. It stays a tripwire: a form it does not recognise, such as a variable or an `eval`, goes through. Only a call it cannot judge at all, such as a payload it cannot parse, is the gate `root-guard-open`'s.

Out of scope: a ruling written straight into the trace with `trace emit`. That call states its own `data.by` and clears no marker, so this rule cannot see it.

This lands before any gate is set to `enforce`; the operator holds the order.

## Acceptance

- In the root guard's suite: each of the two commands, with a marker unset, with one overridden, and under an emptied environment, is refused in each form above, and the refusal names it. `agentic-sdlc ruling` is refused both with `AGENTIC_SDLC_SCRIPT` set in the call and without. These go red on today's guard.
- The same commands with the markers left alone are let through. So are the three `gate` commands that rule nothing, with the markers left alone, cleared or overridden.
- The existing cases of the guard's suites pass unchanged.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high security
Risk-confidence: high
