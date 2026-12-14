---
id: T-108
type: ticket
title: install.sh installs the program on a person's yes, checking its checksum
parent: PRD-17
stage: done
created: 2026-12-05
updated: 2026-12-14
deps: [T-106]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:51Z}
  - {stage: build, at: 2026-12-06T19:20Z}
  - {stage: review, at: 2026-12-06T20:23Z}
  - {stage: qa, at: 2026-12-14T16:51Z}
  - {stage: done, at: 2026-12-14T16:51Z}
links:
  pr: "#1062"
tests:
  commit: "1270c3fd9cc0dd2090a261069371967b1db03398"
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

# T-108 · install.sh installs the program on a person's yes, checking its checksum

Part of PRD-17 (The kit ships as one Rust program that installs and updates itself): one `agentic-sdlc` program per release carries the kit, installs and updates itself on a person's yes, and runs its first ported tool, the trace writer.

## Behaviour

- `install.sh` detects the platform, resolves the newest release, and prints the platform, the release, the file it will download and the install directory, downloading nothing before the person answers `yes`.
- Any answer but `yes`: nothing downloaded, non-zero exit.
- An unsupported platform: it prints the four supported platforms and the `cargo install` command, and exits non-zero having downloaded nothing.
- It downloads the file and `SHA256SUMS` and checks the checksum; a mismatch deletes the download, installs nothing and exits non-zero naming the file.
- On a match it installs the program and runs `agentic-sdlc bootstrap`; when the install directory is not on `PATH`, it prints the line that adds it.
- The kit's agent setup page names the install command; the frozen setup entry page does not grow. An agent following the page stops at the question for its human.

## Acceptance

- Against a fake local release of four platform files and `SHA256SUMS`, with the platform probe stubbed: the right file is chosen; an unknown platform, a `no` and a corrupted file each install nothing; a prefix off `PATH` prints the line; a `yes` bootstraps a project identical, file for file, to `sh bootstrap.sh`'s. No case reaches the network.
- The setup suite still passes, with the entry page unchanged.

Blocked by: T-106
Covers: R6, R7, R8, R9, R10, R11
Test-tier: R6 suite
Test-tier: R7 suite
Test-tier: R8 suite
Test-tier: R9 suite
Test-tier: R10 suite
Test-tier: R11 suite
Accept-test: R6 tests/install.test.sh::R6 install-sh-says-what-and-where-before-a-yes
Accept-test: R7 tests/install.test.sh::R7 install-sh-any-answer-but-yes-downloads-nothing
Accept-test: R8 tests/install.test.sh::R8 install-sh-refuses-an-unsupported-platform
Accept-test: R9 tests/install.test.sh::R9 install-sh-refuses-a-checksum-mismatch
Accept-test: R10 tests/install.test.sh::R10 install-sh-installs-and-bootstraps-on-a-yes
Accept-test: R11 tests/install.test.sh::R11 install-sh-prints-the-path-line-off-path
Tier: implementer
Confidence: high
Label: none
Risk: high security
Risk-confidence: high
