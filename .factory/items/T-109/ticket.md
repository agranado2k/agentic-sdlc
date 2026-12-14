---
id: T-109
type: ticket
title: The program nudges once a day, and after each merge, when a newer release exists
parent: PRD-17
stage: done
created: 2026-12-05
updated: 2026-12-14
deps: [T-106]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:51Z}
  - {stage: build, at: 2026-12-06T19:31Z}
  - {stage: review, at: 2026-12-06T20:42Z}
  - {stage: qa, at: 2026-12-14T16:51Z}
  - {stage: done, at: 2026-12-14T16:51Z}
links:
  pr: "#1064"
tests:
  commit: "58a87320cc8d9e3f7f3ffc8bd615b90357ac8ed0"
  by: "agranado"
  at: 2026-12-11T19:19Z
review:
  outcome: approved
  commit: "235e259300e43e8ecccee5ddedb498a44cf516d1"
  by: "agranado"
  at: 2026-12-14T16:51Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-14T16:51Z
---

# T-109 · The program nudges once a day, and after each merge, when a newer release exists

Part of PRD-17 (The kit ships as one Rust program that installs and updates itself): one `agentic-sdlc` program per release carries the kit, installs and updates itself on a person's yes, and runs its first ported tool, the trace writer.

## Behaviour

- When a kit command runs and the program has not checked the release feed that calendar day, it checks, and on a newer release prints one line on stderr naming both versions and `agentic-sdlc update`.
- At most one check per calendar day; a second command the same day prints no nudge.
- An unreachable feed prints nothing about releases, and the command's output and exit status are unchanged.
- A project whose shared-layer version is newer than the program's gets one warning naming both versions.
- After a merge lands on the project's default branch (a shipped post-merge hook, and the landing script), the program checks the feed whatever the day and offers `agentic-sdlc update`, changing nothing.
- The feed check downloads release metadata only, never code.

## Acceptance

- With an injectable clock and a fake local feed: one nudge a day, none offline, the command's output and exit unchanged either way, the newer-shared-layer warning, and an offer after a fixture merge on the default branch with nothing changed.

Blocked by: T-106
Covers: R12, R13, R14, R15, R24
Test-tier: R12 suite
Test-tier: R13 suite
Test-tier: R14 suite
Test-tier: R15 suite
Test-tier: R24 suite
Accept-test: R12 tests/nudge.test.sh::R12 nudges-once-on-a-newer-release-naming-both-versions
Accept-test: R13 tests/nudge.test.sh::R13 checks-the-feed-at-most-once-a-calendar-day
Accept-test: R14 tests/nudge.test.sh::R14 an-unreachable-feed-prints-nothing-and-changes-nothing
Accept-test: R15 tests/nudge.test.sh::R15 warns-once-when-the-project-shared-layer-is-newer
Accept-test: R24 tests/nudge.test.sh::R24 after-a-merge-on-the-default-branch-the-hook-offers-update
Accept-test: R24 tests/land.test.sh::R24 the-landing-script-offers-update-after-a-landing
Tier: implementer
Confidence: high
Label: ready-for-agent
Risk: low
Risk-confidence: medium
