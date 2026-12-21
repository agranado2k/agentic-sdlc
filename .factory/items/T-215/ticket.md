---
id: T-215
type: ticket
title: Suites ignore the user's global git config
parent: agentic-sdlc
class: toil
stage: review
created: 2026-12-21
updated: 2026-12-21
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-21T00:11Z}
  - {stage: ready, at: 2026-12-21T00:54Z}
  - {stage: build, at: 2026-12-21T01:45Z}
  - {stage: review, at: 2026-12-21T01:46Z}
approved_by: "agranado"
approved_at: 2026-12-21T00:54Z
links:
  pr: "#1113"
---

# T-215 · Suites ignore the user's global git config

## Behaviour

The suites inherit the running user's global git config. On a machine with `tag.gpgsign true`, a plain `git tag` in a fixture becomes a signed tag that needs a message, git opens the editor, and the suite hangs with no output (the T-133 QA run hung in `tests/gate-mode.test.sh` this way). CI never sees it, because its runners carry no global config.

- Every suite runs git against a config that ignores the user's global and system files (for example the shared test harness exporting `GIT_CONFIG_GLOBAL` and `GIT_CONFIG_NOSYSTEM` for the suite's own git calls), and no git call in a suite can open an editor.
- The held tests that call git directly are re-approved by the operator once they pick the isolation up.

## Acceptance

- A suite run under a global config with `tag.gpgsign true` and `commit.gpgsign true` finishes and passes, with no terminal attached and no editor opened.
- A check fails a suite that tags or commits without the isolation.
- Every other suite passes unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: high
