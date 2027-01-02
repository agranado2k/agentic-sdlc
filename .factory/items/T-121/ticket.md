---
id: T-121
type: ticket
title: Port land.kit.sh to the program, with the lane's policy reading
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2027-01-02
deps: [T-115]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-31T20:49Z}
  - {stage: review, at: 2026-12-31T21:27Z}
  - {stage: qa, at: 2027-01-02T00:50Z}
  - {stage: done, at: 2027-01-02T00:50Z}
tests:
  commit: "d5abd961c83e25210da6eb8f10b59db97507ab00"
  by: "agranado"
  at: 2027-01-01T13:41Z
links:
  pr: "#1167"
review:
  outcome: approved
  commit: "9e9d909a1f49b42eeb2ca4f1287da8d5544ae277"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1167)"
  at: 2027-01-02T00:50Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1167 landed, QA suites green on main"
  at: 2027-01-02T00:50Z
---

# T-121 · Port land.kit.sh to the program, with the lane's policy reading

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- `agentic-sdlc land` is the landing script: the same flags, refusals, holds and exits (2 refused, 4 a lane hold), the same merge, tag, wait for the base's workflows, trace events and fast-forward of the root checkout, and the same `lane:` lines.
- The lane's policy, and the kit's twin, are read through the policy-file parser at the base, as the lane did.
- The merge nudge the landing script gained with the program keeps running after a landing.
- This closes wave 3. The landing script is kit-only, but it is a gate and ships in the program, so it rides its wave's release like the others.
- Each tool's sh file becomes the forward with the same command line, its sh body is removed, and the inventory lists it `rust`.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-121.md`, names each listed path it moves; wave B's release ticket, T-187, bumps `VERSION`, writes the `UPDATING.md` entry, carries the migration in the program, re-captures the pinned transcripts and is tagged.

## Acceptance

- Every existing suite that drives these tools passes with no file under the suite directory changed in the porting diff, which the PR's check table states.
- The landing script's suite passes unchanged, every lane case and every escape case among them.
- The inventory suite passes with these tools listed `rust`, and the self-host suite is green, reporting each shared-layer file it moves `unreleased:` under its fragment.

Blocked by: T-115
Covers: R1, R2, R3
Test-tier: R1 suite
Test-tier: R2 suite
Test-tier: R3 suite
Accept-test: R1 tests/port-land.test.sh::R1 the-landing-scripts-suite-passes-against-the-forward-but-for-its-checks-on-the-sh-text
Accept-test: R1 tests/port-land.test.sh::R1 the-risk-rules-suite-passes-against-the-forward
Accept-test: R2 tests/port-land.test.sh::R2 the-landing-scripts-file-is-the-forward-and-its-sh-body-is-gone
Accept-test: R2 tests/port-land.test.sh::R2 the-inventory-lists-it-rust-closes-wave-3-and-holds-the-tree
Accept-test: R2 tests/port-land.test.sh::R2 the-landing-script-is-kit-only-so-any-fragment-names-only-listed-paths-and-self-host-is-green
Accept-test: R3 tests/port-land.test.sh::R3 the-programs-landing-script-refuses-as-the-sh-tool-does
Accept-test: R3 tests/port-land.test.sh::R3 the-programs-landing-script-lands-tags-waits-and-records-as-the-sh-tool-does
Accept-test: R3 tests/port-land.test.sh::R3 the-programs-lane-holds-lands-and-handles-escapes-as-the-sh-tool-does
Accept-test: R3 tests/port-land.test.sh::R3 the-programs-lane-reads-its-policy-through-the-parser-at-the-base
Accept-test: R3 tests/port-land.test.sh::R3 the-landing-scripts-forward-gives-what-the-program-gives
Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
