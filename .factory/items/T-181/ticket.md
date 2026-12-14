---
id: T-181
type: ticket
title: A consumer's /retro with its local store off says the trace is central
parent: PRD-25
stage: ready
created: 2026-12-05
updated: 2026-12-11
deps: [T-180]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-181 · A consumer's /retro with its local store off says the trace is central

Part of PRD-25 (Cross-project retro over the central trace): Let the owners of the factory and the kit run `/retro` over the central trace, across every project or for one, with each finding marked by the projects and kit versions that showed it and routed to the factory's or the kit's own tickets, and switch the kit's own local trace off, so that what every project teaches improves the factory and the kit (D-05, operator, 2026-12-02 and 2026-12-05).

## Behaviour

- WHILE a project's local store switch reads `off` and it holds no owner's token, `/retro` prints `retro: this project's trace is central and read by the kit's owners; nothing to read here`, writes no report and no CSV, and exits 0.
- WHILE the switch reads `off` and an owner's token is held, `/retro` with no `--central` reads the central store as `--central` does; with the switch at `keep`, it reads the local trace as today.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-181.md`, names each listed path it moves, with a `Non-manifest:` line for the retro skill's central mode; wave G's release ticket, T-192, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- In a bootstrapped fixture consumer with the switch `off` and no owner's token: `/retro` prints the one line, writes nothing under the retro folder, and exits 0.
- With the switch `off` and an owner's fixture token against PRD-23's local server, `/retro` produces the central report; with `keep`, the local report as today.
- The self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-180
Covers: R11
Test-tier: R11 suite
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
