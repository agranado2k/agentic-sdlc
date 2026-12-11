---
id: T-107
type: ticket
title: A release tag publishes the program for four platforms with SHA256SUMS
parent: PRD-17
stage: done
created: 2026-12-05
updated: 2026-12-11
deps: [T-106]
priority: 3
links:
  pr: "#1063"
stages:
  - {stage: ready, at: 2026-12-05T20:51Z}
  - {stage: build, at: 2026-12-06T19:20Z}
  - {stage: review, at: 2026-12-06T20:32Z}
  - {stage: qa, at: 2026-12-11T19:19Z}
  - {stage: done, at: 2026-12-11T19:19Z}
tests:
  commit: "7f149c08"
  by: "agranado"
  at: 2026-12-11T16:05Z
review:
  outcome: approved
  commit: "e9db6bdad941192bc4a3556032570d4e41ae8fff"
  by: "agranado"
  at: 2026-12-11T19:19Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-11T19:19Z
---

# T-107 · A release tag publishes the program for four platforms with SHA256SUMS

Part of PRD-17 (The kit ships as one Rust program that installs and updates itself): one `agentic-sdlc` program per release carries the kit, installs and updates itself on a person's yes, and runs its first ported tool, the trace writer.

## Behaviour

- A release workflow, triggered by a version tag, builds the program for linux-x86_64 and linux-aarch64 (statically linked) and macos-x86_64 and macos-aarch64, with the kit's files for that tag inside.
- It attaches the four files and one `SHA256SUMS` covering them to the tag's release.
- The ready-built program runs with no Rust toolchain and no language runtime.
- `cargo install --git <the kit> --tag <version>` builds the same program, reporting the same version and carrying the same kit files.

## Acceptance

- A suite reads the workflow definition and asserts the four targets, the tag trigger, the static linking on Linux, the kit files built in and the `SHA256SUMS` attachment, after the prior art that asserts on workflow definitions.
- A suite builds the program with `cargo install` from the working tree at a tag fixture and asserts its version and embedded kit files match.
- The first real tag's release page showing the five files is a manual demo, recorded in the diary.

Blocked by: T-106
Covers: R1, R2, R4
Test-tier: R1 suite
Test-tier: R2 manual
Test-tier: R4 suite
Tier: implementer
Confidence: high
Label: none
Risk: high irreversible
Risk-confidence: medium
Accept-test: R1 tests/release.test.sh::R1 release-workflow-publishes-four-platforms-with-sha256sums
Accept-test: R4 tests/release.test.sh::R4 cargo-install-at-a-tag-carries-that-tag
