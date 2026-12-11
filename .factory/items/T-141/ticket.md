---
id: T-141
type: ticket
title: "Settle three questions the PRD leaves open: when an endpoint is met, where a retry-budget stop is filed, and whether the landing script's re-runs are retries"
parent: PRD-21
stage: done
created: 2026-12-05
updated: 2026-12-06
deps: []
priority: 3
links:
  pr: "#1051"
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
  - {stage: build, at: 2026-12-05T21:13Z}
  - {stage: review, at: 2026-12-05T21:14Z}
  - {stage: qa, at: 2026-12-06T19:54Z}
  - {stage: done, at: 2026-12-06T19:54Z}
review:
  outcome: approved
  commit: "924a379"
  by: "agranado"
  at: 2026-12-06T19:54Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-06T19:54Z
---

# T-141 · Settle three questions the PRD leaves open: when an endpoint is met, where a retry-budget stop is filed, and whether the landing script's re-runs are retries

Part of PRD-21 (Run reliability and cost): Make the kit's agent runs safe to retry and honest about what they cost: an outward action checked before it is retried, one retry layer with a budget of 5 per run, a skill hash on every spawn, missing usage counted instead of read as zero, per-run token and time budgets, and a completion gate when an agent stops, so that a failed step is never done twice and a cost figure is never quietly wrong (D-05, operator, 2026-12-02 and 2026-12-04).

## Behaviour

- A recorded answer, from the operator, to each of three questions the PRD does not settle and three later tickets turn on:
  - **When is each task-contract endpoint met?** The PRD's scenario gives `reviewed-pr` (a pull request open and an independent review requested); `tickets`, `artifact` and `local-worktree` have no stated evidence the completion gate could check. The answer names, per endpoint, what the gate reads to call it met.
  - **Where does a retry-budget stop file its one item outside a factory project?** The PRD says "one inbox item"; a consumer project with no factory has no inbox. The answer names the filing in each kind of project (the factory's inbox, a forge issue, or nothing filed and the stop said on stderr).
  - **Are the landing script's own re-runs retries under the one-layer rule?** It re-runs a release's failed workflows once and a job stuck in progress once (ADR-0015, #850). The answer says whether these stay, as recovery the script owns, or move to the outermost caller.
- The answers are recorded where the PRD's decisions live (the D-05 decisions and, where a decision record is owed, a new one), and the PRD's Implementation Decisions gain one line each.

## Acceptance

- Each question has a dated answer naming who gave it, and the three tickets it shapes can be restated from it without asking.
- The docs gate passes.

Covers: none (open-issue)
Tier: planner
Confidence: high
Label: none
Risk: low
Risk-confidence: high
