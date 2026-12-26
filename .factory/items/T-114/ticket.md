---
id: T-114
type: ticket
title: The program reads policy files as sh does, and a forward runs it or names the install command
parent: PRD-18
stage: done
created: 2026-12-05
updated: 2026-12-26
deps: [T-113]
priority: 3
links:
  pr: "#1112"
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-20T22:43Z}
  - {stage: review, at: 2026-12-21T01:44Z}
  - {stage: qa, at: 2026-12-26T17:31Z}
  - {stage: done, at: 2026-12-26T17:31Z}
tests:
  commit: "6a2974b8a3c82376aef4243a66e676620308a173"
  by: "agranado"
  at: 2026-12-21T00:54Z
review:
  outcome: approved
  commit: "26276dc2ba4cb06c77a1799e600cccb3fc72d06f"
  by: "agranado"
  at: 2026-12-26T17:31Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-26T17:31Z
---

# T-114 · The program reads policy files as sh does, and a forward runs it or names the install command

Part of PRD-18 (Port the remaining kit tools to the Rust program, wave by wave): Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## Behaviour

- The program gains the policy-file parser: it reads a policy file's comments, blank lines and variable assignments, with the shell's rules for single and double quotes (including quoted values spanning several lines, as the lens slicer's policy has) and no expansion beyond what the file's own values need, to the values sourcing the file in sh gives.
- Any other line in a policy file (a function, a command, an `if`, a command substitution) makes the reading tool fail closed with one line naming the file and the line number. Policy files stop being executed as code, which is the trust change this ticket carries.
- The forward's form, settled by the inventory ticket, is built once: it passes its arguments and standard input to the program's subcommand, prints the program's streams unchanged and exits with its status. With no program installed it prints one line naming the install command and exits non-zero, doing nothing else. The trace writer's forward from the program's first release is brought to this form.
- No tool is ported here, and no shared-layer file changes.

## Acceptance

- A new suite for the forward and the parser: every policy file the kit ships, and the kit's own twins, read to the same values in the program as when sourced by sh; a fixture policy file holding a command fails closed naming that line; a fixture forward passes arguments, standard input and a non-zero exit status through unchanged; with the program absent it prints the one install line and exits non-zero, writing nothing.
- The trace writer's suites still pass unchanged.

Blocked by: T-113
Covers: R3, R4, R5, R6
Test-tier: R3 suite
Test-tier: R4 suite
Test-tier: R5 suite
Test-tier: R6 suite
Accept-test: R3 tests/policy-forward.test.sh::R3 a-forward-passes-arguments-through-unchanged
Accept-test: R3 tests/policy-forward.test.sh::R3 a-forward-passes-standard-input-through-unchanged
Accept-test: R3 tests/policy-forward.test.sh::R3 a-forward-prints-the-programs-streams-and-exits-with-its-status
Accept-test: R4 tests/policy-forward.test.sh::R4 a-forward-with-no-program-prints-the-install-line-and-exits-127
Accept-test: R4 tests/policy-forward.test.sh::R4 the-trace-writers-forward-says-the-same-install-line
Accept-test: R5 tests/policy-forward.test.sh::R5 every-policy-file-the-kit-ships-reads-to-the-values-sh-sourcing-gives
Accept-test: R5 tests/policy-forward.test.sh::R5 the-shells-quoting-rules-give-the-values-sh-gives
Accept-test: R5 tests/policy-forward.test.sh::R5 standard-input-is-the-file-named-dash
Accept-test: R5 tests/policy-forward.test.sh::R5 a-name-the-environment-holds-and-the-file-does-not-assign-is-not-read
Accept-test: R6 tests/policy-forward.test.sh::R6 a-policy-file-holding-a-command-fails-closed-naming-that-line
Accept-test: R6 tests/policy-forward.test.sh::R6 every-other-kind-of-line-fails-closed-naming-its-line
Accept-test: R6 tests/policy-forward.test.sh::R6 a-refused-file-on-standard-input-is-named-dash
Tier: planner
Confidence: medium
Label: none
Risk: high security
Risk-confidence: medium
