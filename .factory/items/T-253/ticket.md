---
id: T-253
type: ticket
title: The root guard finds the root checkout itself, and the adapter hook library goes
parent: agentic-sdlc
class: toil
stage: ready
created: 2027-01-01
updated: 2027-01-01
deps: [T-128, T-139]
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T06:06Z}
  - {stage: ready, at: 2027-01-01T13:42Z}
approved_by: "agranado"
approved_at: 2027-01-01T13:42Z
---

# T-253 · The root guard finds the root checkout itself, and the adapter hook library goes

## Behaviour

Found while drafting T-128's tests. Once the adapter's hooks are ported, the hook library has one reader in the program, the root guard, which asks it for the root checkout. With the library gone the guard lets every edit through and says nothing, so it cannot simply be deleted. Several suites also read the library's sh rules, which the program then holds as well.

T-128 as filed removes the library. This ticket assumes the amendment that waits for the operator's approval with T-128's tests, under which T-128 keeps it.

- The root guard finds the root checkout in the program, giving the same answer the library gave.
- The suites that read or copy the library drive the program instead, each keeping what it checks. The checks of a library that is missing or does not parse go with the library.
- The acceptance tests of T-128 and T-139 may name the library too. Once approved they are held, so the operator approves any change to them before the build.
- PRD-19's R16 names a library the guard cannot load as a fail-open case. With no library there is no such case, so the requirement and the root guard's gate, `root-guard-open`, drop it with its reason `unloaded`, which T-139 adds, recorded as a change to the spec.
- The library is removed from the kit and from the shared-layer list.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-253.md`, names each listed path it moves.

## Acceptance

- The root guard's suite passes with no library beside the guard, including from a linked worktree and from outside any repository.
- No suite names the library, and the self-host suite is green.

Blocked by: T-128, T-139
Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: high
